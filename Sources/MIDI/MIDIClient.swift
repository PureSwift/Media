import Foundation

/// A MIDI client. Keep the ports and virtual endpoints you create alive.
/// Virtual deliveries run on the sender's thread. ALSA deliveries run on a receive thread.
public final class MIDIClient: Sendable {
    public let name: String
    private let state = ClientState()

    public init(name: String) { self.name = name }
    deinit { close() }

    /// Disconnect all resources belonging to this client. Safe to repeat.
    public func close() { state.close() }

    public var isClosed: Bool { state.isClosed }

    public static var sources: [MIDISource] { directory.live().compactMap { $0 as? MIDISource } + devices.flatMap(\.sources) }
    public static var destinations: [MIDIDestination] { directory.live().compactMap { $0 as? MIDIDestination } + devices.flatMap(\.destinations) }

    public func makeSource(name: String) throws -> MIDISource {
        try state.add(MIDISource(name: name))
    }

    public func makeDestination(name: String, receive: @escaping @Sendable ([MIDIMessage]) -> Void) throws -> MIDIDestination {
        try state.add(MIDIDestination(name: name, receive: receive))
    }

    public func makeInputPort(name: String,
        receive: @escaping @Sendable (MIDISource, [MIDIMessage]) -> Void
    ) throws -> MIDIInputPort {
        try state.add(MIDIInputPort(name: name, receive: receive))
    }

    public func makeOutputPort(name: String) throws -> MIDIOutputPort {
        try state.add(MIDIOutputPort(name: name))
    }
}

private protocol Resource: AnyObject {
    var isClosed: Bool { get }
    func close()
}

private final class WeakResource {
    weak var value: (any Resource)?
    init(_ value: any Resource) { self.value = value }
}

private final class Directory: @unchecked Sendable {
    private let lock = NSLock()
    private var entries: [WeakResource] = []

    func add(_ resource: any Resource) {
        lock.withLock {
            entries.removeAll { $0.value == nil }
            entries.append(WeakResource(resource))
        }
    }

    func live() -> [any Resource] {
        lock.withLock { entries.compactMap(\.value) }.filter { !$0.isClosed }
    }
}

private let directory = Directory()

private final class ClientState: @unchecked Sendable {
    private let lock = NSLock()
    private var resources: [WeakResource]? = []
    var isClosed: Bool { lock.withLock { resources == nil } }

    func add<T: Resource>(_ object: T) throws -> T {
        try lock.withLock {
            guard resources != nil else { throw MIDIError.closed }
            resources?.removeAll { $0.value == nil }
            resources?.append(WeakResource(object))
            if object is MIDISource || object is MIDIDestination { directory.add(object) }
        }
        return object
    }

    func close() {
        let snapshot = lock.withLock {
            defer { resources = nil }
            return resources?.compactMap(\.value) ?? []
        }
        for object in snapshot { object.close() }
    }
}

/// A MIDI source. Any connected input can receive its messages.
public final class MIDISource: Resource, @unchecked Sendable {
    public let name: String
    private let lock = NSLock()
    private var inputs: [WeakResource]? = []
    private let subscribe: (@Sendable (MIDISource) throws -> Void)?
    init(name: String, subscribe: (@Sendable (MIDISource) throws -> Void)? = nil) {
        self.name = name
        self.subscribe = subscribe
    }
    public var isClosed: Bool { lock.withLock { inputs == nil } }
    public func close() { lock.withLock { inputs = nil } }

    fileprivate func connect(_ port: MIDIInputPort) throws {
        try subscribe?(self)
        try lock.withLock {
            guard inputs != nil else { throw MIDIError.closed }
            inputs?.removeAll { $0.value == nil }
            if inputs?.contains(where: { $0.value === port }) == false { inputs?.append(WeakResource(port)) }
        }
    }

    fileprivate func disconnect(_ port: MIDIInputPort) throws {
        try lock.withLock {
            guard inputs != nil else { throw MIDIError.closed }
            guard let index = inputs?.firstIndex(where: { $0.value === port }) else { throw MIDIError.notConnected }
            inputs?.remove(at: index)
        }
    }

    public func publish(_ message: MIDIMessage) throws { try publish([message]) }

    public func publish(_ messages: [MIDIMessage]) throws {
        guard subscribe == nil else { throw MIDIError.invalidEndpoint }
        try deliver(messages)
    }

    func deliver(_ messages: [MIDIMessage]) throws {
        guard let snapshot = lock.withLock({ inputs }) else { throw MIDIError.closed }
        for entry in snapshot {
            guard let input = entry.value as? MIDIInputPort,
                  lock.withLock({ inputs?.contains { $0 === entry } == true }) else { continue }
            input.receive(from: self, messages)
        }
    }
}

public final class MIDIInputPort: Resource, @unchecked Sendable {
    public let name: String
    private let lock = NSLock()
    private var handler: (@Sendable (MIDISource, [MIDIMessage]) -> Void)?
    fileprivate init(name: String, receive: @escaping @Sendable (MIDISource, [MIDIMessage]) -> Void) {
        self.name = name
        handler = receive
    }
    public var isClosed: Bool { lock.withLock { handler == nil } }
    public func close() {
        // Releasing a callback can release the owning client.
        let old = lock.withLock {
            defer { handler = nil }
            return handler
        }
        withExtendedLifetime(old) {}
    }

    public func connect(to source: MIDISource) throws {
        guard !isClosed else { throw MIDIError.closed }
        try source.connect(self)
    }

    public func disconnect(from source: MIDISource) throws {
        guard !isClosed else { throw MIDIError.closed }
        try source.disconnect(self)
    }

    fileprivate func receive(from source: MIDISource, _ messages: [MIDIMessage]) {
        let callback = lock.withLock { handler }
        callback?(source, messages)
    }
}

public final class MIDIDestination: Resource, @unchecked Sendable {
    public let name: String
    private let lock = NSLock()
    private var handler: (@Sendable ([MIDIMessage]) throws -> Void)?
    private let flushOutput: (@Sendable () throws -> Void)?
    init(name: String, flush: (@Sendable () throws -> Void)? = nil, receive: @escaping @Sendable ([MIDIMessage]) throws -> Void) {
        self.name = name
        self.flushOutput = flush
        handler = receive
    }
    public var isClosed: Bool { lock.withLock { handler == nil } }
    public func close() {
        // Releasing a callback can release the owning client.
        let old = lock.withLock {
            defer { handler = nil }
            return handler
        }
        withExtendedLifetime(old) {}
    }

    /// Cancels pending messages for this destination. Virtual delivery is immediate.
    public func flush() throws {
        guard !isClosed else { throw MIDIError.closed }
        try flushOutput?()
    }

    public func send(_ message: MIDIMessage) throws { try send([message]) }

    public func send(_ messages: [MIDIMessage]) throws {
        guard let callback = lock.withLock({ handler }) else { throw MIDIError.closed }
        try callback(messages)
    }
}

public final class MIDIOutputPort: Resource, @unchecked Sendable {
    public let name: String
    private let lock = NSLock()
    private var closed = false
    fileprivate init(name: String) { self.name = name }
    public var isClosed: Bool { lock.withLock { closed } }
    public func close() { lock.withLock { closed = true } }

    public func send(_ message: MIDIMessage, to destination: MIDIDestination) throws { try send([message], to: destination) }

    public func send(_ messages: [MIDIMessage], to destination: MIDIDestination) throws {
        guard !isClosed else { throw MIDIError.closed }
        try destination.send(messages)
    }
}
