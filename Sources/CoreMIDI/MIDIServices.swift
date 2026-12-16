import MIDI
import Foundation

public typealias MIDIClientRef = MIDIObjectRef
public typealias MIDIPortRef = MIDIObjectRef
public typealias MIDIUniqueID = Int32
public let kMIDIInvalidClient: Int32 = -10830
public let kMIDIInvalidPort: Int32 = -10831
public let kMIDIWrongEndpointType: Int32 = -10832
public let kMIDINoConnection: Int32 = -10833
public let kMIDIUnknownEndpoint: Int32 = -10834
public let kMIDIObjectNotFound: Int32 = -10842

public struct MIDINotification: Sendable {
    public var messageID: Int32
    public var messageSize: UInt32
}
public typealias MIDINotifyProc = @Sendable (UnsafePointer<MIDINotification>, UnsafeMutableRawPointer?) -> Void
public typealias MIDIReadProc = @Sendable (UnsafePointer<MIDIPacketList>, UnsafeMutableRawPointer?, UnsafeMutableRawPointer?) -> Void

/// Only the compatibility layer owns numeric handles. The MIDI library
/// owns routing, endpoint lifetime and callback delivery.
private final class Registry: @unchecked Sendable {
    enum Kind { case client, input, output, source, destination }

    private final class Entry: @unchecked Sendable {
        let owner: MIDIClientRef
        let kind: Kind
        let name: String
        let context: UInt
        let notify: MIDINotifyProc?
        let read: MIDIReadProc?
        let eventProtocol: MIDIProtocolVersion?
        let readEvents: MIDIReceiveBlock?
        var object: AnyObject?
        var connections: [MIDIEndpointRef: UInt] = [:]

        init(_ owner: MIDIClientRef, _ kind: Kind, _ name: NSString, _ context: UnsafeMutableRawPointer?,
             _ notify: MIDINotifyProc?, _ read: MIDIReadProc?, _ eventProtocol: MIDIProtocolVersion?, _ readEvents: MIDIReceiveBlock?) {
            self.owner = owner
            self.kind = kind
            self.name = name as String
            self.context = UInt(bitPattern: context)
            self.notify = notify
            self.read = read
            self.eventProtocol = eventProtocol
            self.readEvents = readEvents
        }

        func deliver(_ messages: [MIDIMessage], _ connection: UInt) {
            guard let read else { return }
            let capacity = messages.reduce(4) { $0 + ((10 + $1.bytes.count + 3) & ~3) }
            let bytes = UnsafeMutableRawPointer.allocate(byteCount: max(capacity, MemoryLayout<MIDIPacketList>.stride), alignment: 8)
            defer { bytes.deallocate() }
            let list = bytes.bindMemory(to: MIDIPacketList.self, capacity: 1)
            list.initialize(to: MIDIPacketList())
            var current = MIDIPacketListInit(list)
            for message in messages {
                let raw = UnsafeMutableRawPointer(current)
                raw.storeBytes(of: message.timeStamp, as: UInt64.self)
                raw.storeBytes(of: UInt16(message.bytes.count), toByteOffset: 8, as: UInt16.self)
                message.bytes.withUnsafeBytes { (UnsafeMutableRawPointer(current) + 10).copyMemory(from: $0.baseAddress!, byteCount: $0.count) }
                list.pointee.numPackets += 1
                current = MIDIPacketNext(current)
            }
            read(UnsafePointer(list), UnsafeMutableRawPointer(bitPattern: context), UnsafeMutableRawPointer(bitPattern: connection))
        }

        func close() {
            switch object {
            case let client as MIDIClient: client.close()
            case let input as MIDIInputPort: input.close()
            case let output as MIDIOutputPort: output.close()
            case let source as MIDISource: source.close()
            case let destination as MIDIDestination: destination.close()
            default: break
            }
        }
    }

    private let lock = NSLock()
    private var objects: [MIDIObjectRef: Entry] = [:]
    private var next: MIDIObjectRef = 0x4000_0000

    func create(_ owner: MIDIClientRef, _ kind: Kind, _ name: NSString, _ context: UnsafeMutableRawPointer?,
                _ notify: MIDINotifyProc?, _ read: MIDIReadProc?, _ result: UnsafeMutablePointer<MIDIObjectRef>,
                eventProtocol: MIDIProtocolVersion? = nil, readEvents: MIDIReceiveBlock? = nil) -> Int32 {
        result.pointee = 0
        let entry = Entry(owner, kind, name, context, notify, read, eventProtocol, readEvents)
        let status: Int32 = lock.withLock {
            guard next < UInt32.max else { return -10844 }
            if kind == .client {
                entry.object = MIDIClient(name: entry.name)
            } else {
                guard let client = objects[owner]?.object as? MIDIClient else { return kMIDIInvalidClient }
                do {
                    if let version = eventProtocol {
                        switch kind {
                        case .source:
                            entry.object = try client.makeEventSource(name: entry.name, protocol: version)
                        case .destination:
                            entry.object = try client.makeEventDestination(name: entry.name, protocol: version) { [weak entry] packets in
                                guard let read = entry?.readEvents else { return }
                                withEventList(version, packets) { read($0, nil) }
                            }
                        case .input:
                            entry.object = try client.makeEventInputPort(name: entry.name, protocol: version) { [weak entry, weak self] source, packets in
                                guard let self, let entry, let read = entry.readEvents,
                                      let data = self.connectionContext(entry, source) else { return }
                                withEventList(version, packets) { read($0, UnsafeMutableRawPointer(bitPattern: data)) }
                            }
                        default: return -50
                        }
                    } else {
                        switch kind {
                        case .client: return kMIDIInvalidClient
                        case .source: entry.object = try client.makeSource(name: entry.name)
                        case .destination:
                            entry.object = try client.makeDestination(name: entry.name) { [weak entry] in entry?.deliver($0, 0) }
                        case .output: entry.object = try client.makeOutputPort(name: entry.name)
                        case .input:
                            entry.object = try client.makeInputPort(name: entry.name) { [weak entry, weak self] source, messages in
                                guard let self, let entry else { return }
                                let data = self.connectionContext(entry, source)
                                if let data { entry.deliver(messages, data) }
                            }
                        }
                    }
                } catch { return kMIDIInvalidClient }
            }
            result.pointee = next
            objects[next] = entry
            next += 1
            return 0
        }
        if status == 0 && (kind == .source || kind == .destination) { changed() }
        return status
    }

    private func connectionContext(_ entry: Entry, _ source: MIDISource) -> UInt? {
        lock.withLock { entry.connections.first { objects[$0.key]?.object === source }?.value }
    }

    private func changed() {
        let clients = lock.withLock { objects.compactMap { $0.value.notify == nil ? nil : $0.key } }
        var notification = MIDINotification(messageID: 1, messageSize: 8)
        for ref in clients {
            if let client = lock.withLock({ objects[ref] }) {
                client.notify?(&notification, UnsafeMutableRawPointer(bitPattern: client.context))
            }
        }
    }

    func dispose(_ ref: MIDIObjectRef, _ kinds: [Kind], _ error: Int32) -> Int32 {
        let removed: [Entry] = lock.withLock {
            guard let entry = objects[ref], kinds.contains(entry.kind) else { return [] }
            let keys = objects.compactMap { key, value in key == ref || value.owner == ref ? key : nil }
            let entries = keys.compactMap { objects.removeValue(forKey: $0) }
            for item in objects.values where item.kind == .input {
                for key in keys { item.connections[key] = nil }
            }
            return entries
        }
        guard !removed.isEmpty else { return error }
        for entry in removed { entry.close() }
        if removed.contains(where: { $0.kind == .source || $0.kind == .destination }) { changed() }
        return 0
    }

    func connect(_ port: MIDIPortRef, _ source: MIDIEndpointRef, _ data: UnsafeMutableRawPointer?, remove: Bool) -> Int32 {
        lock.withLock {
            guard let entry = objects[port], let input = entry.object as? MIDIInputPort else { return kMIDIInvalidPort }
            guard let endpoint = objects[source] else { return kMIDIUnknownEndpoint }
            guard let sender = endpoint.object as? MIDISource else { return kMIDIWrongEndpointType }
            do {
                if remove {
                    try input.disconnect(from: sender)
                    entry.connections[source] = nil
                } else if entry.connections[source] == nil {
                    try input.connect(to: sender)
                    entry.connections[source] = UInt(bitPattern: data)
                }
                return 0
            } catch { return kMIDINoConnection }
        }
    }

    private func decode(_ packets: UnsafePointer<MIDIPacketList>) throws -> [MIDIMessage] {
        var result: [MIDIMessage] = []
        var packet = (UnsafeRawPointer(packets) + 4).assumingMemoryBound(to: MIDIPacket.self)
        for _ in 0..<packets.pointee.numPackets {
            let raw = UnsafeRawPointer(packet)
            let length = raw.loadUnaligned(fromByteOffset: 8, as: UInt16.self)
            let bytes = UnsafeRawBufferPointer(start: raw + 10, count: Int(length))
            result.append(try MIDIMessage(bytes: Array(bytes), timeStamp: raw.loadUnaligned(as: UInt64.self)))
            packet = UnsafePointer(MIDIPacketNext(packet))
        }
        return result
    }

    func send(_ port: MIDIPortRef?, _ destination: MIDIEndpointRef, _ packets: UnsafePointer<MIDIPacketList>) -> Int32 {
        let (output, entry) = lock.withLock { (port.flatMap { objects[$0]?.object as? MIDIOutputPort }, objects[destination]) }
        guard port == nil || output != nil else { return kMIDIInvalidPort }
        guard let entry else { return kMIDIUnknownEndpoint }
        guard let target = entry.object as? MIDIDestination else { return kMIDIWrongEndpointType }
        do {
            let messages = try decode(packets)
            if let output { try output.send(messages, to: target) }
            else { try target.send(messages) }
            return 0
        } catch { return -50 }
    }

    func receive(_ source: MIDIEndpointRef, _ packets: UnsafePointer<MIDIPacketList>) -> Int32 {
        guard let entry = lock.withLock({ objects[source] }) else { return kMIDIUnknownEndpoint }
        guard let sender = entry.object as? MIDISource else { return kMIDIWrongEndpointType }
        do { try sender.publish(decode(packets)); return 0 } catch { return -50 }
    }

    func sendEvents(_ port: MIDIPortRef, _ destination: MIDIEndpointRef, _ list: UnsafePointer<MIDIEventList>) -> Int32 {
        let (output, endpoint) = lock.withLock { (objects[port]?.object as? MIDIOutputPort, objects[destination]) }
        guard let output else { return kMIDIInvalidPort }
        guard let endpoint else { return kMIDIUnknownEndpoint }
        guard let target = endpoint.object as? MIDIDestination, let expected = target.eventProtocol else {
            return kMIDIWrongEndpointType
        }
        do {
            let (version, packets) = try decodeEvents(list)
            guard expected == version else { return -50 }
            try output.sendEvents(packets, to: target)
            return 0
        } catch { return -50 }
    }

    func receiveEvents(_ source: MIDIEndpointRef, _ list: UnsafePointer<MIDIEventList>) -> Int32 {
        guard let entry = lock.withLock({ objects[source] }) else { return kMIDIUnknownEndpoint }
        guard let sender = entry.object as? MIDISource, let expected = sender.eventProtocol else {
            return kMIDIWrongEndpointType
        }
        do {
            let (version, packets) = try decodeEvents(list)
            guard expected == version else { return -50 }
            try sender.publishEvents(packets)
            return 0
        } catch { return -50 }
    }

    func endpoints(_ kind: Kind) -> [MIDIEndpointRef] {
        lock.withLock { objects.compactMap { $0.value.kind == kind ? $0.key : nil }.sorted() }
    }

    func eventProtocol(_ ref: MIDIObjectRef) -> MIDIProtocolVersion? { lock.withLock { objects[ref]?.eventProtocol } }

    func name(_ ref: MIDIObjectRef) -> String? { lock.withLock { objects[ref]?.name } }
}

private let registry = Registry()

@discardableResult
public func MIDIClientCreate(_ name: NSString, _ notify: MIDINotifyProc?, _ context: UnsafeMutableRawPointer?,
                             _ result: UnsafeMutablePointer<MIDIClientRef>) -> Int32 {
    registry.create(0, .client, name, context, notify, nil, result)
}

@discardableResult
public func MIDIClientDispose(_ client: MIDIClientRef) -> Int32 {
    registry.dispose(client, [.client], kMIDIInvalidClient)
}

@discardableResult
public func MIDIInputPortCreate(_ client: MIDIClientRef, _ name: NSString, _ read: @escaping MIDIReadProc,
                                _ context: UnsafeMutableRawPointer?, _ result: UnsafeMutablePointer<MIDIPortRef>) -> Int32 {
    registry.create(client, .input, name, context, nil, read, result)
}

@discardableResult
public func MIDIOutputPortCreate(_ client: MIDIClientRef, _ name: NSString, _ result: UnsafeMutablePointer<MIDIPortRef>) -> Int32 {
    registry.create(client, .output, name, nil, nil, nil, result)
}

@discardableResult
public func MIDIPortDispose(_ port: MIDIPortRef) -> Int32 {
    registry.dispose(port, [.input, .output], kMIDIInvalidPort)
}

@discardableResult
public func MIDISourceCreate(_ client: MIDIClientRef, _ name: NSString, _ result: UnsafeMutablePointer<MIDIEndpointRef>) -> Int32 {
    registry.create(client, .source, name, nil, nil, nil, result)
}

@discardableResult
public func MIDIDestinationCreate(_ client: MIDIClientRef, _ name: NSString, _ read: @escaping MIDIReadProc,
                                  _ context: UnsafeMutableRawPointer?, _ result: UnsafeMutablePointer<MIDIEndpointRef>) -> Int32 {
    registry.create(client, .destination, name, context, nil, read, result)
}

@discardableResult
public func MIDIEndpointDispose(_ endpoint: MIDIEndpointRef) -> Int32 {
    registry.dispose(endpoint, [.source, .destination], kMIDIUnknownEndpoint)
}

@discardableResult
public func MIDIPortConnectSource(_ port: MIDIPortRef, _ source: MIDIEndpointRef, _ context: UnsafeMutableRawPointer?) -> Int32 {
    registry.connect(port, source, context, remove: false)
}

@discardableResult
public func MIDIPortDisconnectSource(_ port: MIDIPortRef, _ source: MIDIEndpointRef) -> Int32 {
    registry.connect(port, source, nil, remove: true)
}

@discardableResult
public func MIDISend(_ port: MIDIPortRef, _ destination: MIDIEndpointRef, _ packets: UnsafePointer<MIDIPacketList>) -> Int32 {
    registry.send(port, destination, packets)
}

@discardableResult
public func MIDIReceived(_ source: MIDIEndpointRef, _ packets: UnsafePointer<MIDIPacketList>) -> Int32 {
    registry.receive(source, packets)
}

public func MIDIGetNumberOfSources() -> Int { registry.endpoints(.source).count }
public func MIDIGetNumberOfDestinations() -> Int { registry.endpoints(.destination).count }
public func MIDIGetSource(_ index: Int) -> MIDIEndpointRef {
    let values = registry.endpoints(.source)
    return values.indices.contains(index) ? values[index] : 0
}
public func MIDIGetDestination(_ index: Int) -> MIDIEndpointRef {
    let values = registry.endpoints(.destination)
    return values.indices.contains(index) ? values[index] : 0
}

@_spi(MIDIHost)
public func MIDIObjectName(_ ref: MIDIObjectRef) -> String? { registry.name(ref) }

/// A sequencer already owns the output, so no application port is required.
@_spi(MIDIHost)
@discardableResult
public func MIDISendToEndpoint(_ destination: MIDIEndpointRef, _ packets: UnsafePointer<MIDIPacketList>) -> Int32 {
    registry.send(nil, destination, packets)
}

public func MIDIInputPortCreateWithProtocol(_ client: MIDIClientRef, _ name: NSString, _ version: MIDIProtocolID,
                                            _ result: UnsafeMutablePointer<MIDIPortRef>, _ read: @escaping MIDIReceiveBlock) -> Int32 {
    registry.create(client, .input, name, nil, nil, nil, result, eventProtocol: version.version, readEvents: read)
}

public func MIDISourceCreateWithProtocol(_ client: MIDIClientRef, _ name: NSString, _ version: MIDIProtocolID,
                                         _ result: UnsafeMutablePointer<MIDIEndpointRef>) -> Int32 {
    registry.create(client, .source, name, nil, nil, nil, result, eventProtocol: version.version)
}

public func MIDIDestinationCreateWithProtocol(_ client: MIDIClientRef, _ name: NSString, _ version: MIDIProtocolID,
                                              _ result: UnsafeMutablePointer<MIDIEndpointRef>, _ read: @escaping MIDIReceiveBlock) -> Int32 {
    registry.create(client, .destination, name, nil, nil, nil, result, eventProtocol: version.version, readEvents: read)
}

public func MIDISendEventList(_ port: MIDIPortRef, _ destination: MIDIEndpointRef, _ list: UnsafePointer<MIDIEventList>) -> Int32 {
    registry.sendEvents(port, destination, list)
}

public func MIDIReceivedEventList(_ source: MIDIEndpointRef, _ list: UnsafePointer<MIDIEventList>) -> Int32 {
    registry.receiveEvents(source, list)
}

@_spi(MIDIHost)
public func MIDIObjectProtocol(_ ref: MIDIObjectRef) -> MIDIProtocolID? {
    switch registry.eventProtocol(ref) {
    case .midi1: return ._1_0
    case .midi2: return ._2_0
    case nil: return nil
    }
}
