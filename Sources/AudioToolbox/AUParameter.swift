import CoreAudioTypes
import Foundation

/// What a node's made of: a parameter, or a group of them.
///
/// Those who implement an audio unit set its callbacks, on the tree as a
/// rule: a node with none has those of the group it's in.
public class AUParameterNode: NSObject, @unchecked Sendable {

    public let identifier: String

    public let displayName: String

    /// The group the node is in, which keeps it.
    fileprivate(set) weak var parent: AUParameterGroup?

    fileprivate struct Callbacks {
        var valueObserver: AUImplementorValueObserver?
        var valueProvider: AUImplementorValueProvider?
        var stringFromValue: AUImplementorStringFromValueCallback?
        var valueFromString: AUImplementorValueFromStringCallback?
        var displayName: AUImplementorDisplayNameWithLengthCallback?
    }

    private let lock = NSLock()
    private var callbacks = Callbacks()
    private var observers: [AUParameterObservers.Observer] = []

    fileprivate init(identifier: String, name: String) {
        self.identifier = identifier
        displayName = name
    }

    /// The identifiers of the groups it's in and its own, with a dot
    /// between: without the tree's.
    public var keyPath: String {
        guard let parent, !parent.keyPath.isEmpty else { return identifier }
        return parent.keyPath + "." + identifier
    }

    /// The name in about `maximumLength` characters, if the audio unit
    /// shortens it; the whole name if it doesn't.
    public func displayName(withLength maximumLength: Int) -> String {
        inherited(\.displayName)?(self, maximumLength) ?? displayName
    }

    // MARK: Observers

    /// Calls `observer` with changes of the parameters there are from here
    /// down, some time after they're made and on another thread: the last
    /// of those made close together.
    public func token(byAddingParameterObserver observer: @escaping AUParameterObserver) -> AUParameterObserverToken {
        add(.value(observer))
    }

    /// As `token(byAddingParameterObserver:)`, with every change and when it
    /// was made.
    public func token(byAddingParameterRecordingObserver observer: @escaping AUParameterRecordingObserver) -> AUParameterObserverToken {
        add(.recording(observer))
    }

    /// As `token(byAddingParameterRecordingObserver:)`, with whether the
    /// parameter's control was touched or let go.
    public func token(byAddingParameterAutomationObserver observer: @escaping AUParameterAutomationObserver) -> AUParameterObserverToken {
        add(.automation(observer))
    }

    private func add(_ kind: AUParameterObservers.Kind) -> AUParameterObserverToken {
        let token = AUParameterObservers.makeToken()
        lock.withLock { observers.append(.init(token: token, kind: kind)) }
        return token
    }

    /// Ends the observing that gave `token`.
    public func removeParameterObserver(_ token: AUParameterObserverToken) {
        lock.withLock { observers.removeAll { $0.token == token } }
    }

    /// Those that observe the node: its own, then those of the groups it's
    /// in.
    fileprivate var allObservers: [AUParameterObservers.Observer] {
        lock.withLock { observers } + (parent?.allObservers ?? [])
    }

    fileprivate var hasObservers: Bool { lock.withLock { !observers.isEmpty } || parent?.hasObservers ?? false }

    // MARK: Implementors

    private func own<T>(_ callback: KeyPath<Callbacks, T?>) -> T? { lock.withLock { callbacks[keyPath: callback] } }

    /// The node's callback, or that of the nearest group with one.
    fileprivate func inherited<T>(_ callback: KeyPath<Callbacks, T?>) -> T? { own(callback) ?? parent?.inherited(callback) }

    /// Told a parameter's value as it's set, for the audio unit to use.
    public var implementorValueObserver: AUImplementorValueObserver {
        get { inherited(\.valueObserver) ?? { _, _ in } }
        set { lock.withLock { callbacks.valueObserver = newValue } }
    }

    /// Gives a parameter's value when it's read, if the audio unit changes
    /// it itself.
    public var implementorValueProvider: AUImplementorValueProvider {
        get { inherited(\.valueProvider) ?? { $0.storedValue } }
        set { lock.withLock { callbacks.valueProvider = newValue } }
    }

    /// Gives a value as text. Its value is the parameter's own if it's nil.
    public var implementorStringFromValueCallback: AUImplementorStringFromValueCallback {
        get { inherited(\.stringFromValue) ?? { AUParameter.text($1?.pointee ?? $0.value) } }
        set { lock.withLock { callbacks.stringFromValue = newValue } }
    }

    /// Gives the value of some text.
    public var implementorValueFromStringCallback: AUImplementorValueFromStringCallback {
        get { inherited(\.valueFromString) ?? { _, _ in 0 } }
        set { lock.withLock { callbacks.valueFromString = newValue } }
    }

    /// Gives a node's name in so many characters.
    public var implementorDisplayNameWithLengthCallback: AUImplementorDisplayNameWithLengthCallback {
        get { inherited(\.displayName) ?? { node, _ in node.displayName } }
        set { lock.withLock { callbacks.displayName = newValue } }
    }

    /// The same node with another place in a tree: a template's.
    fileprivate func copy(identifier: String, name: String, offset: AUParameterAddress) -> AUParameterNode { self }
}

/// The changes of parameters on their way to those who observe them.
private enum AUParameterObservers {

    enum Kind {
        case value(AUParameterObserver)
        case recording(AUParameterRecordingObserver)
        case automation(AUParameterAutomationObserver)
    }

    struct Observer {
        let token: AUParameterObserverToken
        let kind: Kind
    }

    struct Change {
        let event: AUParameterAutomationEvent
        let originator: AUParameterObserverToken?
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var lastToken: UInt = 0
    /// The parameters that changed and how, in the order they first did.
    nonisolated(unsafe) private static var pending: [(parameter: AUParameter, changes: [Change])] = []
    private static let queue = DispatchQueue(label: "AUParameterObservers")

    static func makeToken() -> AUParameterObserverToken {
        lock.withLock {
            lastToken += 16
            return AUParameterObserverToken(bitPattern: lastToken)!
        }
    }

    static func changed(_ parameter: AUParameter, _ change: Change) {
        lock.withLock {
            // Those made before the observers are told go together.
            if pending.isEmpty { queue.asyncAfter(deadline: .now() + .milliseconds(10)) { tell() } }
            if let index = pending.firstIndex(where: { $0.parameter === parameter }) {
                pending[index].changes.append(change)
            } else {
                pending.append((parameter, [change]))
            }
        }
    }

    private static func tell() {
        let all = lock.withLock {
            defer { pending = [] }
            return pending
        }
        for (parameter, changes) in all {
            let observers = parameter.allObservers
            let last = changes[changes.count - 1]
            for observer in observers where observer.token != last.originator {
                if case .value(let tell) = observer.kind { tell(parameter.address, last.event.value) }
            }
            // Those whose values follow from this one's may have changed.
            for address in parameter.dependentParameters ?? [] {
                guard let dependent = parameter.root?.parameter(withAddress: address.uint64Value) else { continue }
                for observer in dependent.allObservers {
                    if case .value(let tell) = observer.kind { tell(dependent.address, dependent.storedValue) }
                }
            }
        }
        for (parameter, changes) in all {
            let observers = parameter.allObservers
            for observer in observers {
                let events = changes.filter { $0.originator != observer.token }.map(\.event)
                guard !events.isEmpty else { continue }
                if case .recording(let tell) = observer.kind {
                    let recorded = events.map { AURecordedParameterEvent(hostTime: $0.hostTime, address: $0.address, value: $0.value) }
                    recorded.withUnsafeBufferPointer { tell($0.count, $0.baseAddress!) }
                }
            }
            for observer in observers {
                let events = changes.filter { $0.originator != observer.token }.map(\.event)
                guard !events.isEmpty else { continue }
                if case .automation(let tell) = observer.kind { events.withUnsafeBufferPointer { tell($0.count, $0.baseAddress!) } }
            }
        }
    }
}

/// One of an audio unit's parameters.
public class AUParameter: AUParameterNode, NSSecureCoding, @unchecked Sendable {

    public static var supportsSecureCoding: Bool { true }

    public let minValue: AUValue

    public let maxValue: AUValue

    public let unit: AudioUnitParameterUnit

    /// What the unit's called, as "Hz" or the name a custom unit was given.
    public let unitName: String?

    public let flags: AudioUnitParameterOptions

    /// The address it's scheduled and observed by.
    public let address: AUParameterAddress

    /// The names of the values of an indexed parameter.
    public let valueStrings: [String]?

    /// The addresses of the parameters whose values follow from this one's.
    public let dependentParameters: [NSNumber]?

    private let valueLock = NSLock()
    private var current: AUValue = 0

    fileprivate init(
        identifier: String, name: String, address: AUParameterAddress, min: AUValue, max: AUValue, unit: AudioUnitParameterUnit,
        unitName: String?, flags: AudioUnitParameterOptions, valueStrings: [String]?, dependentParameters: [NSNumber]?
    ) {
        self.address = address
        minValue = min
        maxValue = max
        self.unit = unit
        self.unitName = unit == .customUnit ? unitName : Self.name(of: unit)
        self.flags = flags
        self.valueStrings = valueStrings
        self.dependentParameters = dependentParameters
        super.init(identifier: identifier, name: name)
    }

    private static func name(of unit: AudioUnitParameterUnit) -> String {
        switch unit {
        case .boolean: "T/F"
        case .percent: "%"
        case .seconds: "Secs"
        case .sampleFrames: "Samps"
        case .phase, .degrees: "\u{B0}"
        case .hertz: "Hz"
        case .cents, .absoluteCents: "Cents"
        case .relativeSemiTones: "S-T"
        case .midiNoteNumber, .midiController: "MIDI"
        case .decibels: "dB"
        case .linearGain: "Gain"
        case .pan: "L/R"
        case .meters: "Mtrs"
        case .octaves: "8ve"
        case .BPM: "BPM"
        case .beats: "Beats"
        case .milliseconds: "msecs"
        default: ""
        }
    }

    // MARK: Value

    var storedValue: AUValue { valueLock.withLock { current } }

    /// The value there is, from the audio unit if it gives one. It's not
    /// kept between the least and the most.
    public var value: AUValue {
        get {
            guard let given = inherited(\.valueProvider)?(self) else { return storedValue }
            // The last one given is the one kept.
            valueLock.withLock { current = given }
            return given
        }
        set { setValue(newValue, originator: nil) }
    }

    /// Sets the value, and tells everyone but `originator`.
    public func setValue(_ value: AUValue, originator: AUParameterObserverToken?) {
        setValue(value, originator: originator, atHostTime: 0)
    }

    /// Sets the value as of a host time; 0 is now.
    public func setValue(_ value: AUValue, originator: AUParameterObserverToken?, atHostTime hostTime: UInt64) {
        setValue(value, originator: originator, atHostTime: hostTime, eventType: .value)
    }

    /// Sets the value, with whether the parameter's control was touched or
    /// let go.
    public func setValue(_ value: AUValue, originator: AUParameterObserverToken?, atHostTime hostTime: UInt64,
                         eventType: AUParameterAutomationEventType) {
        valueLock.withLock { current = value }
        inherited(\.valueObserver)?(self, value)
        guard hasObservers else { return }
        var event = AUParameterAutomationEvent()
        event.hostTime = hostTime == 0 ? AudioQueue.hostTime() : hostTime
        event.address = address
        event.value = self.value
        event.eventType = eventType
        AUParameterObservers.changed(self, .init(event: event, originator: originator))
    }

    // MARK: Text

    static func text(_ value: AUValue) -> String { String(format: "%g", Double(value)) }

    /// A value as text: the parameter's own if it's nil.
    public func string(fromValue value: UnsafePointer<AUValue>?) -> String {
        if let value { return implementorStringFromValueCallback(self, value) }
        var value = storedValue
        return implementorStringFromValueCallback(self, &value)
    }

    /// The value of some text, as the audio unit reads it: 0 if it
    /// doesn't.
    public func value(from string: String) -> AUValue { implementorValueFromStringCallback(self, string) }

    fileprivate var root: AUParameterTree? {
        var node = parent
        while let next = node?.parent { node = next }
        return node as? AUParameterTree
    }

    /// As with Apple's, a copy has no dependent parameters.
    fileprivate override func copy(identifier: String, name: String, offset: AUParameterAddress) -> AUParameterNode {
        let copy = AUParameter(identifier: identifier, name: name, address: address &+ offset, min: minValue, max: maxValue, unit: unit,
                               unitName: unitName, flags: flags, valueStrings: valueStrings, dependentParameters: nil)
        copy.current = storedValue
        return copy
    }

    public override var description: String {
        let place = String(UInt(bitPattern: Unmanaged.passUnretained(self).toOpaque()), radix: 16)
        return "<AUParameter: 0x\(place), \"\(identifier)\", \"\(displayName)\", addr 0x\(String(address, radix: 16)), val "
            + String(format: "%.3f", Double(value)) + ">"
    }

    // MARK: Coding

    public func encode(with coder: NSCoder) {
        coder.encode(identifier as NSString, forKey: "identifier")
        coder.encode(displayName as NSString, forKey: "displayName")
        coder.encode(Int64(bitPattern: address), forKey: "address")
        coder.encode(minValue, forKey: "minValue")
        coder.encode(maxValue, forKey: "maxValue")
        coder.encode(Int64(unit.rawValue), forKey: "unit")
        if let unitName { coder.encode(unitName as NSString, forKey: "unitName") }
        coder.encode(Int64(flags.rawValue), forKey: "flags")
        if let valueStrings { coder.encode(valueStrings.map { $0 as NSString } as NSArray, forKey: "valueStrings") }
        if let dependentParameters { coder.encode(dependentParameters as NSArray, forKey: "dependentParameters") }
        coder.encode(value, forKey: "value")
    }

    public required init?(coder: NSCoder) {
        guard let identifier = coder.decodeObject(of: NSString.self, forKey: "identifier"),
              let name = coder.decodeObject(of: NSString.self, forKey: "displayName") else { return nil }
        address = UInt64(bitPattern: coder.decodeInt64(forKey: "address"))
        minValue = coder.decodeFloat(forKey: "minValue")
        maxValue = coder.decodeFloat(forKey: "maxValue")
        unit = AudioUnitParameterUnit(rawValue: UInt32(truncatingIfNeeded: coder.decodeInt64(forKey: "unit"))) ?? .generic
        // Asking for what isn't there is an error.
        unitName = coder.containsValue(forKey: "unitName") ? coder.decodeObject(of: NSString.self, forKey: "unitName") as String? : nil
        flags = AudioUnitParameterOptions(rawValue: UInt32(truncatingIfNeeded: coder.decodeInt64(forKey: "flags")))
        valueStrings = !coder.containsValue(forKey: "valueStrings") ? nil : (coder.decodeObject(of: [NSArray.self, NSString.self], forKey: "valueStrings") as? NSArray)?
            .compactMap { ($0 as? NSString).map { $0 as String } ?? $0 as? String }
        dependentParameters = !coder.containsValue(forKey: "dependentParameters") ? nil : (coder.decodeObject(of: [NSArray.self, NSNumber.self], forKey: "dependentParameters") as? NSArray)?
            .compactMap { $0 as? NSNumber }
        current = coder.decodeFloat(forKey: "value")
        super.init(identifier: identifier as String, name: name as String)
    }
}

/// Parameters that go together, and groups of them.
public class AUParameterGroup: AUParameterNode, NSSecureCoding, @unchecked Sendable {

    public class var supportsSecureCoding: Bool { true }

    public let children: [AUParameterNode]

    /// The parameters there are from here down, in order.
    public var allParameters: [AUParameter] {
        children.flatMap { child -> [AUParameter] in
            if let group = child as? AUParameterGroup { return group.allParameters }
            return (child as? AUParameter).map { [$0] } ?? []
        }
    }

    fileprivate init(identifier: String, name: String, children: [AUParameterNode]) {
        self.children = children
        super.init(identifier: identifier, name: name)
        for child in children { child.parent = self }
    }

    fileprivate override func copy(identifier: String, name: String, offset: AUParameterAddress) -> AUParameterNode {
        AUParameterGroup(identifier: identifier, name: name, children: copies(offset))
    }

    fileprivate func copies(_ offset: AUParameterAddress) -> [AUParameterNode] {
        children.map { $0.copy(identifier: $0.identifier, name: $0.displayName, offset: offset) }
    }

    public func encode(with coder: NSCoder) {
        coder.encode(identifier as NSString, forKey: "identifier")
        coder.encode(displayName as NSString, forKey: "displayName")
        coder.encode(children as NSArray, forKey: "children")
    }

    public required init?(coder: NSCoder) {
        guard let identifier = coder.decodeObject(of: NSString.self, forKey: "identifier"),
              let name = coder.decodeObject(of: NSString.self, forKey: "displayName"),
              let children = coder.decodeObject(of: [NSArray.self, AUParameter.self, AUParameterGroup.self], forKey: "children") as? NSArray else {
            return nil
        }
        self.children = children.compactMap { $0 as? AUParameterNode }
        super.init(identifier: identifier as String, name: name as String)
        for child in self.children { child.parent = self }
    }
}

/// All of an audio unit's parameters, and what makes them.
public class AUParameterTree: AUParameterGroup, @unchecked Sendable {

    private lazy var byAddress: [AUParameterAddress: AUParameter] = Dictionary(
        allParameters.map { ($0.address, $0) }, uniquingKeysWith: { first, _ in first })
    private let addressLock = NSLock()

    public class func createParameter(
        withIdentifier identifier: String, name: String, address: AUParameterAddress, min: AUValue, max: AUValue,
        unit: AudioUnitParameterUnit, unitName: String?, flags: AudioUnitParameterOptions = [], valueStrings: [String]?,
        dependentParameters: [NSNumber]?
    ) -> AUParameter {
        AUParameter(identifier: identifier, name: name, address: address, min: min, max: max, unit: unit, unitName: unitName,
                    flags: flags, valueStrings: valueStrings, dependentParameters: dependentParameters)
    }

    public class func createGroup(withIdentifier identifier: String, name: String, children: [AUParameterNode]) -> AUParameterGroup {
        AUParameterGroup(identifier: identifier, name: name, children: children)
    }

    /// A group to make others like, as for each of a mixer's inputs.
    public class func createGroupTemplate(_ children: [AUParameterNode]) -> AUParameterGroup {
        AUParameterGroup(identifier: "", name: "", children: children)
    }

    /// A group like the template, its parameters' addresses `addressOffset`
    /// further on.
    public class func createGroup(
        fromTemplate templateGroup: AUParameterGroup, identifier: String, name: String, addressOffset: AUParameterAddress
    ) -> AUParameterGroup {
        AUParameterGroup(identifier: identifier, name: name, children: templateGroup.copies(addressOffset))
    }

    public class func createTree(withChildren children: [AUParameterNode]) -> AUParameterTree {
        AUParameterTree(identifier: "", name: "", children: children)
    }

    public func parameter(withAddress address: AUParameterAddress) -> AUParameter? {
        addressLock.withLock { byAddress[address] }
    }

    /// Whether it's the tree of a version 2 unit.
    var isBridge = false

    /// The parameter a version 2 audio unit knows by its ID: nil in the
    /// tree of any other.
    public func parameter(withID paramID: AudioUnitParameterID, scope: AudioUnitScope, element: AudioUnitElement) -> AUParameter? {
        isBridge ? parameter(withAddress: Self.address(paramID, scope, element)) : nil
    }

    /// Where Apple's put a version 2 unit's parameter: its scope in the top
    /// three bits, then the element, then the ID.
    static func address(_ id: AudioUnitParameterID, _ scope: AudioUnitScope, _ element: AudioUnitElement) -> AUParameterAddress {
        AUParameterAddress(scope) << 61 | AUParameterAddress(element) << 32 | AUParameterAddress(id)
    }
}
