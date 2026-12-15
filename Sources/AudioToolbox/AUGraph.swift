import CoreAudioTypes
import Foundation

/// Units connected to one another, opened, initialized and started as one:
/// its nodes are kept by description, and are units once it's open.
final class AudioUnitGraph: @unchecked Sendable {

    final class Node {
        let id: AUNode
        let description: AudioComponentDescription
        let subGraph: AudioUnitGraph?
        var unit: AudioUnit?

        init(id: AUNode, description: AudioComponentDescription, subGraph: AudioUnitGraph? = nil) {
            self.id = id
            self.description = description
            self.subGraph = subGraph
        }

        var isOutput: Bool { description.componentType == kAudioUnitType_Output }
    }

    private struct Notify {
        let callback: AURenderCallback
        let refCon: UnsafeMutableRawPointer?
    }

    private let lock = NSRecursiveLock()
    private var nextID: AUNode = 1
    private(set) var nodes: [Node] = []
    private(set) var interactions: [AUNodeInteraction] = []
    private var notifies: [Notify] = []
    private(set) var isOpen = false
    private(set) var isInitialized = false
    private(set) var isRunning = false

    private var renderStart: UInt64 = 0
    private var load: Float32 = 0
    private var maximumLoad: Float32 = 0

    var reference: AUGraph { AUGraph(Unmanaged.passUnretained(self).toOpaque()) }

    static func from(_ reference: AUGraph) -> AudioUnitGraph {
        Unmanaged<AudioUnitGraph>.fromOpaque(UnsafeRawPointer(reference)).takeUnretainedValue()
    }

    func withLock<T>(_ body: () throws -> T) rethrows -> T { try lock.withLock(body) }

    func node(_ id: AUNode) -> Node? { nodes.first { $0.id == id } }

    /// The unit that pulls the others.
    var output: Node? { nodes.first { $0.isOutput } }

    // MARK: Nodes

    func add(_ description: AudioComponentDescription, _ outNode: UnsafeMutablePointer<AUNode>) -> OSStatus {
        withLock {
            // One output is what pulls the graph.
            guard description.componentType != kAudioUnitType_Output || output == nil else { return kAUGraphErr_OutputNodeErr }
            let node = Node(id: nextID, description: description)
            if isOpen {
                let status = open(node)
                guard status == noErr else { return status }
                if isInitialized, let unit = node.unit {
                    let status = AudioUnitInitialize(unit)
                    guard status == noErr else {
                        AudioComponentInstanceDispose(unit)
                        return status
                    }
                }
            }
            nextID += 1
            nodes.append(node)
            outNode.pointee = node.id
            return noErr
        }
    }

    func addSubGraph(_ outNode: UnsafeMutablePointer<AUNode>) -> OSStatus {
        withLock {
            let node = Node(id: nextID, description: AudioComponentDescription(), subGraph: AudioUnitGraph())
            nextID += 1
            nodes.append(node)
            outNode.pointee = node.id
            return noErr
        }
    }

    func remove(_ id: AUNode) -> OSStatus {
        withLock {
            guard let node = node(id) else { return kAudio_ParamError }
            for interaction in interactions where Self.destination(interaction).node == id || Self.source(interaction) == id {
                detach(interaction)
            }
            interactions.removeAll { Self.destination($0).node == id || Self.source($0) == id }
            nodes.removeAll { $0 === node }
            if let unit = node.unit { AudioComponentInstanceDispose(unit) }
            return noErr
        }
    }

    private func open(_ node: Node) -> OSStatus {
        if let subGraph = node.subGraph { return subGraph.open() }
        var description = node.description
        // Apple's error for a component there isn't, found only now.
        guard let component = AudioComponentFindNext(nil, &description) else { return -2005 }
        return AudioComponentInstanceNew(component, &node.unit)
    }

    /// The unit of a node: for a graph's, that graph's output.
    private func unit(_ id: AUNode) -> AudioUnit? {
        guard let node = node(id) else { return nil }
        return node.subGraph?.output?.unit ?? node.unit
    }

    // MARK: Interactions

    private static func destination(_ interaction: AUNodeInteraction) -> (node: AUNode, input: UInt32) {
        if interaction.nodeInteractionType == kAUNodeInteraction_Connection {
            let connection = interaction.nodeInteraction.connection
            return (connection.destNode, connection.destInputNumber)
        }
        let callback = interaction.nodeInteraction.inputCallback
        return (callback.destNode, callback.destInputNumber)
    }

    private static func source(_ interaction: AUNodeInteraction) -> AUNode? {
        interaction.nodeInteractionType == kAUNodeInteraction_Connection ? interaction.nodeInteraction.connection.sourceNode : nil
    }

    func connect(_ source: AUNode, _ output: UInt32, _ destination: AUNode, _ input: UInt32) -> OSStatus {
        withLock {
            guard source != destination, node(source) != nil, node(destination) != nil, !isTaken(destination, input),
                  !reaches(source, from: destination) else { return kAUGraphErr_InvalidConnection }
            var interaction = AUNodeInteraction()
            interaction.nodeInteractionType = kAUNodeInteraction_Connection
            interaction.nodeInteraction = .init(connection: AUNodeConnection(
                sourceNode: source, sourceOutputNumber: output, destNode: destination, destInputNumber: input))
            return add(interaction)
        }
    }

    func setCallback(_ destination: AUNode, _ input: UInt32, _ callback: AURenderCallbackStruct) -> OSStatus {
        withLock {
            guard node(destination) != nil else { return kAUGraphErr_NodeNotFound }
            // A callback takes the place of another, but not of a
            // connection.
            if let index = interactions.firstIndex(where: { Self.destination($0) == (destination, input) }) {
                guard interactions[index].nodeInteractionType == kAUNodeInteraction_InputCallback else {
                    return kAUGraphErr_InvalidConnection
                }
                interactions.remove(at: index)
            }
            var interaction = AUNodeInteraction()
            interaction.nodeInteractionType = kAUNodeInteraction_InputCallback
            interaction.nodeInteraction = .init(inputCallback: AUNodeRenderCallback(
                destNode: destination, destInputNumber: input, cback: callback))
            return add(interaction)
        }
    }

    private func add(_ interaction: AUNodeInteraction) -> OSStatus {
        if isOpen {
            let status = attach(interaction)
            guard status == noErr else { return status }
        }
        interactions.append(interaction)
        return noErr
    }

    private func isTaken(_ node: AUNode, _ input: UInt32) -> Bool {
        interactions.contains { Self.destination($0) == (node, input) }
    }

    /// Whether `node`'s output gets to another's input already.
    private func reaches(_ other: AUNode, from node: AUNode) -> Bool {
        interactions.contains { interaction in
            guard Self.source(interaction) == node else { return false }
            let next = Self.destination(interaction).node
            return next == other || reaches(other, from: next)
        }
    }

    func disconnect(_ destination: AUNode, _ input: UInt32) -> OSStatus {
        withLock {
            guard let index = interactions.firstIndex(where: { Self.destination($0) == (destination, input) }) else {
                return kAUGraphErr_NodeNotFound
            }
            detach(interactions.remove(at: index))
            return noErr
        }
    }

    func clearConnections() -> OSStatus {
        withLock {
            for interaction in interactions { detach(interaction) }
            interactions = []
            return noErr
        }
    }

    /// Connects the units an interaction is of.
    private func attach(_ interaction: AUNodeInteraction) -> OSStatus {
        let (node, input) = Self.destination(interaction)
        guard let unit = unit(node) else { return noErr }
        if interaction.nodeInteractionType == kAUNodeInteraction_Connection {
            let connection = interaction.nodeInteraction.connection
            guard let source = self.unit(connection.sourceNode) else { return noErr }
            var made = AudioUnitConnection(
                sourceAudioUnit: source, sourceOutputNumber: connection.sourceOutputNumber, destInputNumber: input)
            return AudioUnitSetProperty(unit, kAudioUnitProperty_MakeConnection, kAudioUnitScope_Input, input, &made,
                                        UInt32(MemoryLayout<AudioUnitConnection>.size))
        }
        return setCallback(unit, input, interaction.nodeInteraction.inputCallback.cback)
    }

    private func detach(_ interaction: AUNodeInteraction) {
        let (node, input) = Self.destination(interaction)
        guard let unit = unit(node) else { return }
        if interaction.nodeInteractionType == kAUNodeInteraction_Connection {
            var none = AudioUnitConnection(sourceAudioUnit: nil, sourceOutputNumber: 0, destInputNumber: input)
            AudioUnitSetProperty(unit, kAudioUnitProperty_MakeConnection, kAudioUnitScope_Input, input, &none,
                                 UInt32(MemoryLayout<AudioUnitConnection>.size))
        } else {
            _ = setCallback(unit, input, AURenderCallbackStruct())
        }
    }

    private func setCallback(_ unit: AudioUnit, _ input: UInt32, _ callback: AURenderCallbackStruct) -> OSStatus {
        var callback = callback
        return withUnsafeBytes(of: &callback) {
            AudioUnitSetProperty(unit, kAudioUnitProperty_SetRenderCallback, kAudioUnitScope_Input, input, $0.baseAddress!, UInt32($0.count))
        }
    }

    /// Those in order from what's pulled last to what pulls.
    private func inRenderOrder() -> [Node] {
        var ordered: [Node] = []
        func visit(_ node: Node) {
            guard !ordered.contains(where: { $0 === node }) else { return }
            for interaction in interactions where Self.destination(interaction).node == node.id {
                if let source = Self.source(interaction), let source = self.node(source) { visit(source) }
            }
            ordered.append(node)
        }
        for node in nodes { visit(node) }
        return ordered
    }

    // MARK: State

    func open() -> OSStatus {
        withLock {
            guard !isOpen else { return noErr }
            for node in nodes {
                let status = open(node)
                guard status == noErr else {
                    closeUnits()
                    return status
                }
            }
            isOpen = true
            if let output = output?.unit {
                AudioUnitAddRenderNotify(output, { refCon, flags, time, bus, frames, data in
                    Unmanaged<AudioUnitGraph>.fromOpaque(refCon).takeUnretainedValue().rendered(flags, time, bus, frames, data)
                    return noErr
                }, Unmanaged.passUnretained(self).toOpaque())
            }
            for interaction in inRenderOrder().flatMap({ node in interactions.filter { Self.destination($0).node == node.id } }) {
                let status = attach(interaction)
                guard status == noErr else {
                    closeUnits()
                    return status
                }
            }
            return noErr
        }
    }

    private func closeUnits() {
        for node in nodes {
            if let unit = node.unit { AudioComponentInstanceDispose(unit) }
            node.unit = nil
            _ = node.subGraph?.close()
        }
        isOpen = false
    }

    func close() -> OSStatus {
        _ = uninitialize()
        return withLock {
            closeUnits()
            return noErr
        }
    }

    func initialize() -> OSStatus {
        withLock {
            // One with nothing in it needn't be open.
            guard isOpen || nodes.isEmpty else { return kAudio_ParamError }
            guard !isInitialized else { return noErr }
            for node in inRenderOrder() {
                // What an earlier node's format came to is this one's input.
                for interaction in interactions where Self.destination(interaction).node == node.id
                    && interaction.nodeInteractionType == kAUNodeInteraction_Connection {
                    _ = attach(interaction)
                }
                let status = node.subGraph?.initialize() ?? node.unit.map { AudioUnitInitialize($0) } ?? noErr
                guard status == noErr else { return status }
            }
            isInitialized = true
            return noErr
        }
    }

    func uninitialize() -> OSStatus {
        _ = stop()
        return withLock {
            for node in nodes {
                _ = node.subGraph?.uninitialize()
                if let unit = node.unit { AudioUnitUninitialize(unit) }
            }
            isInitialized = false
            return noErr
        }
    }

    func start() -> OSStatus {
        guard withLock({ !nodes.isEmpty }) else { return kAUGraphErr_NodeNotFound }
        guard withLock({ isInitialized }) else { return kAUGraphErr_CannotDoInCurrentContext }
        guard let unit = withLock({ output?.unit }) else { return kAUGraphErr_OutputNodeErr }
        guard !withLock({ isRunning }) else { return noErr }
        let status = AudioOutputUnitStart(unit)
        if status == noErr { withLock { isRunning = true } }
        return status
    }

    func stop() -> OSStatus {
        guard withLock({ isRunning }), let unit = withLock({ output?.unit }) else { return noErr }
        let status = AudioOutputUnitStop(unit)
        withLock { isRunning = false }
        return status
    }

    // MARK: Rendering

    func addNotify(_ callback: @escaping AURenderCallback, _ refCon: UnsafeMutableRawPointer?) {
        withLock { notifies.append(Notify(callback: callback, refCon: refCon)) }
    }

    /// Apple's matches the function as well, which can't be compared here.
    func removeNotify(_ refCon: UnsafeMutableRawPointer?) {
        withLock { notifies.removeAll { $0.refCon == refCon } }
    }

    /// Tells of a render of the graph's, and measures it, while it runs.
    private func rendered(_ flags: UnsafeMutablePointer<AudioUnitRenderActionFlags>, _ time: UnsafePointer<AudioTimeStamp>, _ bus: UInt32,
                          _ frames: UInt32, _ data: UnsafeMutablePointer<AudioBufferList>?) {
        guard isRunning else { return }
        if flags.pointee.contains(.unitRenderAction_PreRender) {
            renderStart = AudioQueue.hostTime()
        } else if let unit = output?.unit {
            var rate: Float64 = 0
            var size: UInt32 = 8
            AudioUnitGetProperty(unit, kAudioUnitProperty_SampleRate, kAudioUnitScope_Output, 0, &rate, &size)
            let taken = Double(AudioQueue.hostTime() - renderStart) / 1e9
            let portion = Float32(taken * rate / Double(max(frames, 1)))
            load = load * 0.9 + portion * 0.1
            maximumLoad = max(maximumLoad, portion)
        }
        for notify in withLock({ notifies }) {
            _ = notify.callback(notify.refCon ?? UnsafeMutableRawPointer(bitPattern: 1)!, flags, time, bus, frames, data)
        }
    }

    /// The part of the time it has to render in that it took lately.
    var averageLoad: Float32 { isRunning ? load : 0 }

    /// The most it took since last asked.
    func takeMaximumLoad() -> Float32 {
        defer { maximumLoad = 0 }
        return maximumLoad
    }
}

// MARK: - Functions

private func graph(_ reference: AUGraph) -> AudioUnitGraph { .from(reference) }

@discardableResult
public func NewAUGraph(_ outGraph: UnsafeMutablePointer<AUGraph?>) -> OSStatus {
    outGraph.pointee = AUGraph(Unmanaged.passRetained(AudioUnitGraph()).toOpaque())
    return noErr
}

/// Ends a graph, stopping and closing it first.
@discardableResult
public func DisposeAUGraph(_ inGraph: AUGraph) -> OSStatus {
    _ = graph(inGraph).close()
    Unmanaged.passUnretained(graph(inGraph)).release()
    return noErr
}

/// Adds a unit, made once the graph is open. `kAUGraphErr_OutputNodeErr`
/// for a second output.
@discardableResult
public func AUGraphAddNode(
    _ inGraph: AUGraph,
    _ inDescription: UnsafePointer<AudioComponentDescription>,
    _ outNode: UnsafeMutablePointer<AUNode>
) -> OSStatus {
    graph(inGraph).add(inDescription.pointee, outNode)
}

/// Takes out a node and what's connected to it.
@discardableResult
public func AUGraphRemoveNode(_ inGraph: AUGraph, _ inNode: AUNode) -> OSStatus {
    graph(inGraph).remove(inNode)
}

@discardableResult
public func AUGraphGetNodeCount(_ inGraph: AUGraph, _ outNumberOfNodes: UnsafeMutablePointer<UInt32>) -> OSStatus {
    outNumberOfNodes.pointee = UInt32(graph(inGraph).nodes.count)
    return noErr
}

@discardableResult
public func AUGraphGetIndNode(_ inGraph: AUGraph, _ inIndex: UInt32, _ outNode: UnsafeMutablePointer<AUNode>) -> OSStatus {
    let nodes = graph(inGraph).nodes
    guard Int(inIndex) < nodes.count else { return kAUGraphErr_NodeNotFound }
    outNode.pointee = nodes[Int(inIndex)].id
    return noErr
}

/// What a node is of, and its unit if the graph is open.
@discardableResult
public func AUGraphNodeInfo(
    _ inGraph: AUGraph,
    _ inNode: AUNode,
    _ outDescription: UnsafeMutablePointer<AudioComponentDescription>?,
    _ outAudioUnit: UnsafeMutablePointer<AudioUnit?>?
) -> OSStatus {
    guard let node = graph(inGraph).node(inNode) else { return kAudio_ParamError }
    outDescription?.pointee = node.description
    outAudioUnit?.pointee = node.unit
    return noErr
}

/// Adds a node that's a graph of its own.
@discardableResult
public func AUGraphNewNodeSubGraph(_ inGraph: AUGraph, _ outNode: UnsafeMutablePointer<AUNode>) -> OSStatus {
    graph(inGraph).addSubGraph(outNode)
}

@discardableResult
public func AUGraphGetNodeInfoSubGraph(_ inGraph: AUGraph, _ inNode: AUNode, _ outSubGraph: UnsafeMutablePointer<AUGraph?>) -> OSStatus {
    guard let subGraph = graph(inGraph).node(inNode)?.subGraph else { return kAudio_ParamError }
    outSubGraph.pointee = subGraph.reference
    return noErr
}

@discardableResult
public func AUGraphIsNodeSubGraph(_ inGraph: AUGraph, _ inNode: AUNode, _ outFlag: UnsafeMutablePointer<DarwinBoolean>) -> OSStatus {
    guard let node = graph(inGraph).node(inNode) else { return kAudio_ParamError }
    outFlag.pointee = DarwinBoolean(node.subGraph != nil)
    return noErr
}

/// Takes a node's input from another's output.
/// `kAUGraphErr_InvalidConnection` if it has one.
@discardableResult
public func AUGraphConnectNodeInput(
    _ inGraph: AUGraph,
    _ inSourceNode: AUNode,
    _ inSourceOutputNumber: UInt32,
    _ inDestNode: AUNode,
    _ inDestInputNumber: UInt32
) -> OSStatus {
    graph(inGraph).connect(inSourceNode, inSourceOutputNumber, inDestNode, inDestInputNumber)
}

/// Takes a node's input from a callback.
@discardableResult
public func AUGraphSetNodeInputCallback(
    _ inGraph: AUGraph,
    _ inDestNode: AUNode,
    _ inDestInputNumber: UInt32,
    _ inInputCallback: UnsafePointer<AURenderCallbackStruct>
) -> OSStatus {
    graph(inGraph).setCallback(inDestNode, inDestInputNumber, inInputCallback.pointee)
}

@discardableResult
public func AUGraphDisconnectNodeInput(_ inGraph: AUGraph, _ inDestNode: AUNode, _ inDestInputNumber: UInt32) -> OSStatus {
    graph(inGraph).disconnect(inDestNode, inDestInputNumber)
}

@discardableResult
public func AUGraphClearConnections(_ inGraph: AUGraph) -> OSStatus {
    graph(inGraph).clearConnections()
}

/// How many connections and callbacks there are.
@discardableResult
public func AUGraphGetNumberOfInteractions(_ inGraph: AUGraph, _ outNumInteractions: UnsafeMutablePointer<UInt32>) -> OSStatus {
    outNumInteractions.pointee = UInt32(graph(inGraph).interactions.count)
    return noErr
}

@discardableResult
public func AUGraphGetInteractionInfo(
    _ inGraph: AUGraph,
    _ inInteractionIndex: UInt32,
    _ outInteraction: UnsafeMutablePointer<AUNodeInteraction>
) -> OSStatus {
    let interactions = graph(inGraph).interactions
    guard Int(inInteractionIndex) < interactions.count else { return kAudio_ParamError }
    outInteraction.pointee = interactions[Int(inInteractionIndex)]
    return noErr
}

private func interactions(_ inGraph: AUGraph, of node: AUNode) -> [AUNodeInteraction] {
    graph(inGraph).interactions.filter {
        if $0.nodeInteractionType == kAUNodeInteraction_Connection {
            return $0.nodeInteraction.connection.sourceNode == node || $0.nodeInteraction.connection.destNode == node
        }
        return $0.nodeInteraction.inputCallback.destNode == node
    }
}

@discardableResult
public func AUGraphCountNodeInteractions(_ inGraph: AUGraph, _ inNode: AUNode, _ outNumInteractions: UnsafeMutablePointer<UInt32>) -> OSStatus {
    guard graph(inGraph).node(inNode) != nil else { return kAudio_ParamError }
    outNumInteractions.pointee = UInt32(interactions(inGraph, of: inNode).count)
    return noErr
}

/// What a node's connected to: as many as there's room for, and how many
/// that was.
@discardableResult
public func AUGraphGetNodeInteractions(
    _ inGraph: AUGraph,
    _ inNode: AUNode,
    _ ioNumInteractions: UnsafeMutablePointer<UInt32>,
    _ outInteractions: UnsafeMutablePointer<AUNodeInteraction>
) -> OSStatus {
    guard graph(inGraph).node(inNode) != nil else { return kAudio_ParamError }
    let found = interactions(inGraph, of: inNode).prefix(Int(ioNumInteractions.pointee))
    for (index, interaction) in found.enumerated() { outInteractions[index] = interaction }
    ioNumInteractions.pointee = UInt32(found.count)
    return noErr
}

/// Makes the changes since the last, which are already made here.
@discardableResult
public func AUGraphUpdate(_ inGraph: AUGraph, _ outIsUpdated: UnsafeMutablePointer<DarwinBoolean>?) -> OSStatus {
    outIsUpdated?.pointee = true
    return noErr
}

/// Makes the nodes' units and connects them.
@discardableResult
public func AUGraphOpen(_ inGraph: AUGraph) -> OSStatus {
    graph(inGraph).open()
}

@discardableResult
public func AUGraphClose(_ inGraph: AUGraph) -> OSStatus {
    graph(inGraph).close()
}

/// Initializes the units, each after those it takes input from.
@discardableResult
public func AUGraphInitialize(_ inGraph: AUGraph) -> OSStatus {
    graph(inGraph).initialize()
}

@discardableResult
public func AUGraphUninitialize(_ inGraph: AUGraph) -> OSStatus {
    graph(inGraph).uninitialize()
}

/// Starts the output, which pulls the others.
@discardableResult
public func AUGraphStart(_ inGraph: AUGraph) -> OSStatus {
    graph(inGraph).start()
}

@discardableResult
public func AUGraphStop(_ inGraph: AUGraph) -> OSStatus {
    graph(inGraph).stop()
}

@discardableResult
public func AUGraphIsOpen(_ inGraph: AUGraph, _ outIsOpen: UnsafeMutablePointer<DarwinBoolean>) -> OSStatus {
    outIsOpen.pointee = DarwinBoolean(graph(inGraph).isOpen)
    return noErr
}

@discardableResult
public func AUGraphIsInitialized(_ inGraph: AUGraph, _ outIsInitialized: UnsafeMutablePointer<DarwinBoolean>) -> OSStatus {
    outIsInitialized.pointee = DarwinBoolean(graph(inGraph).isInitialized)
    return noErr
}

@discardableResult
public func AUGraphIsRunning(_ inGraph: AUGraph, _ outIsRunning: UnsafeMutablePointer<DarwinBoolean>) -> OSStatus {
    outIsRunning.pointee = DarwinBoolean(graph(inGraph).isRunning)
    return noErr
}

/// The part of the time it has that the graph's rendering takes.
@discardableResult
public func AUGraphGetCPULoad(_ inGraph: AUGraph, _ outAverageCPULoad: UnsafeMutablePointer<Float32>) -> OSStatus {
    outAverageCPULoad.pointee = graph(inGraph).averageLoad
    return noErr
}

/// The most it's taken since this was last asked.
@discardableResult
public func AUGraphGetMaxCPULoad(_ inGraph: AUGraph, _ outMaxLoad: UnsafeMutablePointer<Float32>) -> OSStatus {
    outMaxLoad.pointee = graph(inGraph).takeMaximumLoad()
    return noErr
}

/// Calls `inCallback` before and after each render while the graph runs.
@discardableResult
public func AUGraphAddRenderNotify(
    _ inGraph: AUGraph,
    _ inCallback: @escaping AURenderCallback,
    _ inRefCon: UnsafeMutableRawPointer?
) -> OSStatus {
    graph(inGraph).addNotify(inCallback, inRefCon)
    return noErr
}

@discardableResult
public func AUGraphRemoveRenderNotify(
    _ inGraph: AUGraph,
    _ inCallback: @escaping AURenderCallback,
    _ inRefCon: UnsafeMutableRawPointer?
) -> OSStatus {
    graph(inGraph).removeNotify(inRefCon)
    return noErr
}
