import Foundation

/// What a buffer queue holds: any object. The queue asks its handlers what
/// it needs to know of one.
public typealias CMBuffer = CFTypeRef

public typealias CMBufferGetTimeCallback = (CMBuffer, UnsafeMutableRawPointer?) -> CMTime

public typealias CMBufferGetBooleanCallback = (CMBuffer, UnsafeMutableRawPointer?) -> DarwinBoolean

public typealias CMBufferCompareCallback = (CMBuffer, CMBuffer, UnsafeMutableRawPointer?) -> CFComparisonResult

public typealias CMBufferGetSizeCallback = (CMBuffer, UnsafeMutableRawPointer?) -> Int

public typealias CMBufferGetTimeHandler = (CMBuffer) -> CMTime

public typealias CMBufferGetBooleanHandler = (CMBuffer) -> Bool

public typealias CMBufferCompareHandler = (CMBuffer, CMBuffer) -> CFComparisonResult

public typealias CMBufferGetSizeHandler = (CMBuffer) -> Int

/// What a queue's trigger waits for.
public typealias CMBufferQueueTriggerCondition = Int32

public typealias CMBufferQueueTriggerToken = OpaquePointer

public typealias CMBufferQueueTriggerCallback = (UnsafeMutableRawPointer?, CMBufferQueueTriggerToken) -> Void

public typealias CMBufferQueueTriggerHandler = (CMBufferQueueTriggerToken) -> Void

public typealias CMBufferValidationCallback = (CMBufferQueue, CMBuffer, UnsafeMutableRawPointer?) -> OSStatus

public typealias CMBufferValidationHandler = (CMBufferQueue, CMBuffer) -> OSStatus

/// How a queue finds out about its buffers, as functions that are each given
/// `refcon`. Only `getDuration` must be there.
public struct CMBufferCallbacks: @unchecked Sendable {

    /// 0, or 1 for one with `getSize`.
    public var version: UInt32

    public var refcon: UnsafeMutableRawPointer?

    public var getDecodeTimeStamp: CMBufferGetTimeCallback?

    public var getPresentationTimeStamp: CMBufferGetTimeCallback?

    public var getDuration: CMBufferGetTimeCallback

    public var isDataReady: CMBufferGetBooleanCallback?

    /// Puts buffers in order; without it they stay as they come.
    public var compare: CMBufferCompareCallback?

    /// The notification a buffer posts once its data is ready.
    public var dataBecameReadyNotification: Unmanaged<CFString>?

    public var getSize: CMBufferGetSizeCallback?

    public init(
        version: UInt32,
        refcon: UnsafeMutableRawPointer?,
        getDecodeTimeStamp: CMBufferGetTimeCallback?,
        getPresentationTimeStamp: CMBufferGetTimeCallback?,
        getDuration: @escaping CMBufferGetTimeCallback,
        isDataReady: CMBufferGetBooleanCallback?,
        compare: CMBufferCompareCallback?,
        dataBecameReadyNotification: Unmanaged<CFString>?,
        getSize: CMBufferGetSizeCallback?
    ) {
        self.version = version
        self.refcon = refcon
        self.getDecodeTimeStamp = getDecodeTimeStamp
        self.getPresentationTimeStamp = getPresentationTimeStamp
        self.getDuration = getDuration
        self.isDataReady = isDataReady
        self.compare = compare
        self.dataBecameReadyNotification = dataBecameReadyNotification
        self.getSize = getSize
    }
}

/// Buffers waiting their turn, in the order they came or in one of their
/// own. It knows how long they last together, and triggers tell when that,
/// or how many there are, passes a limit.
public final class CMBufferQueue: @unchecked Sendable {

    private final class Trigger {
        let condition: CMBufferQueueTriggerCondition
        let time: CMTime
        let threshold: Int
        let fire: CMBufferQueueTriggerHandler?
        /// Whether its condition held when it was last looked at.
        var wasTrue = false
        /// The time it watches for changes, when it was last looked at.
        var watched = CMTime.invalid

        init(_ condition: CMBufferQueueTriggerCondition, time: CMTime, threshold: Int, fire: CMBufferQueueTriggerHandler?) {
            self.condition = condition
            self.time = time
            self.threshold = threshold
            self.fire = fire
        }

        var token: CMBufferQueueTriggerToken { OpaquePointer(Unmanaged.passUnretained(self).toOpaque()) }
    }

    /// Recursive, as handlers and triggers may read the queue.
    fileprivate let lock = NSRecursiveLock()

    private let capacity: Int

    private let handlers: Handlers

    private var items: [CMBuffer] = []

    private var ended = false

    private var triggers: [Trigger] = []

    /// Whether triggers are being told, when the queue can't be changed.
    private var isFiring = false

    fileprivate var validate: ((CMBufferQueue, CMBuffer) throws -> Void)?

    private var observer: (any NSObjectProtocol)?

    /// A queue of up to `capacity` buffers; of any number if that's not
    /// positive.
    public init(capacity: CMItemCount, handlers: Handlers) throws {
        self.capacity = capacity
        self.handlers = handlers
        if let name = handlers.dataBecameReadyNotification {
            observer = NotificationCenter.default.addObserver(forName: NSNotification.Name(name), object: nil, queue: nil) {
                [weak self] notification in
                guard let self, let buffer = notification.object as AnyObject? else { return }
                self.lock.withLock {
                    if !self.isFiring, self.items.contains(where: { $0 === buffer }) { self.pull() }
                }
            }
        }
    }

    deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
    }

    // MARK: Changing

    fileprivate func add(_ buffer: CMBuffer) throws {
        lock.lock()
        defer { lock.unlock() }
        guard !isFiring else { throw Error.cannotModifyQueueFromTriggerCallback }
        guard !ended else { throw Error.enqueueAfterEndOfData }
        guard capacity <= 0 || items.count < capacity else { throw Error.queueIsFull }
        try validate?(self, buffer)
        let index = handlers.compare.flatMap { compare in items.firstIndex { compare($0, buffer) == .compareGreaterThan } }
        items.insert(buffer, at: index ?? items.count)
        pull()
    }

    fileprivate func take(ifReady: Bool) -> CMBuffer? {
        lock.withLock {
            guard !isFiring, let first = items.first else { return nil }
            if ifReady, let isDataReady = handlers.isDataReady, !isDataReady(first) { return nil }
            items.removeFirst()
            pull()
            return first
        }
    }

    fileprivate func end() throws {
        try lock.withLock {
            guard !isFiring else { throw Error.cannotModifyQueueFromTriggerCallback }
            ended = true
            pull()
        }
    }

    /// Empties it, and gives what was in it.
    fileprivate func removeAll() throws -> [CMBuffer] {
        try lock.withLock {
            guard !isFiring else { throw Error.cannotModifyQueueFromTriggerCallback }
            let removed = items
            ended = false
            while !items.isEmpty {
                items.removeFirst()
                pull()
            }
            tell(triggers.filter { $0.condition == kCMBufferQueueTrigger_WhenReset })
            return removed
        }
    }

    // MARK: Triggers

    private func isTrue(_ trigger: Trigger) -> Bool {
        switch trigger.condition {
        case kCMBufferQueueTrigger_WhenDurationBecomesLessThan: CMTime.appleCompare(duration, trigger.time) < 0
        case kCMBufferQueueTrigger_WhenDurationBecomesLessThanOrEqualTo: CMTime.appleCompare(duration, trigger.time) <= 0
        case kCMBufferQueueTrigger_WhenDurationBecomesGreaterThan: CMTime.appleCompare(duration, trigger.time) > 0
        case kCMBufferQueueTrigger_WhenDurationBecomesGreaterThanOrEqualTo: CMTime.appleCompare(duration, trigger.time) >= 0
        case kCMBufferQueueTrigger_WhenDurationBecomesGreaterThanOrEqualToAndBufferCountBecomesGreaterThan:
            CMTime.appleCompare(duration, trigger.time) >= 0 && items.count > trigger.threshold
        case kCMBufferQueueTrigger_WhenDataBecomesReady: items.first.map { handlers.isDataReady?($0) ?? true } ?? false
        case kCMBufferQueueTrigger_WhenEndOfDataReached: ended && items.isEmpty
        case kCMBufferQueueTrigger_WhenBufferCountBecomesLessThan: items.count < trigger.threshold
        case kCMBufferQueueTrigger_WhenBufferCountBecomesGreaterThan: items.count > trigger.threshold
        default: false
        }
    }

    /// The time a trigger that waits for a change watches.
    private func watched(by trigger: Trigger) -> CMTime? {
        switch trigger.condition {
        case kCMBufferQueueTrigger_WhenMinPresentationTimeStampChanges: minPresentationTimeStamp
        case kCMBufferQueueTrigger_WhenMaxPresentationTimeStampChanges: maxPresentationTimeStamp
        default: nil
        }
    }

    /// Looks at every trigger, and tells those whose condition has come to
    /// hold.
    private func pull() {
        tell(triggers.filter(look))
    }

    /// Whether a trigger's condition has come to hold since it was last
    /// looked at.
    private func look(at trigger: Trigger) -> Bool {
        if let time = watched(by: trigger) {
            defer { trigger.watched = time }
            return CMTime.appleCompare(time, trigger.watched) != 0
        }
        let isTrue = isTrue(trigger)
        defer { trigger.wasTrue = isTrue }
        return isTrue && !trigger.wasTrue
    }

    private func tell(_ due: [Trigger]) {
        isFiring = true
        for trigger in due { trigger.fire?(trigger.token) }
        isFiring = false
    }

    fileprivate func install(
        _ condition: CMBufferQueueTriggerCondition, time: CMTime, threshold: Int, _ fire: CMBufferQueueTriggerHandler?
    ) throws -> CMBufferQueueTriggerToken {
        try lock.withLock {
            switch condition {
            case kCMBufferQueueTrigger_WhenDurationBecomesLessThan...kCMBufferQueueTrigger_WhenDurationBecomesGreaterThanOrEqualTo,
                kCMBufferQueueTrigger_WhenDurationBecomesGreaterThanOrEqualToAndBufferCountBecomesGreaterThan:
                guard time.isValid else { throw Error.badTriggerDuration }
            case kCMBufferQueueTrigger_WhenMinPresentationTimeStampChanges, kCMBufferQueueTrigger_WhenMaxPresentationTimeStampChanges:
                guard handlers.getPresentationTimeStamp != nil else { throw Error.invalidTriggerCondition }
            case kCMBufferQueueTrigger_WhenDataBecomesReady, kCMBufferQueueTrigger_WhenEndOfDataReached, kCMBufferQueueTrigger_WhenReset,
                kCMBufferQueueTrigger_WhenBufferCountBecomesLessThan, kCMBufferQueueTrigger_WhenBufferCountBecomesGreaterThan:
                break
            default: throw Error.invalidTriggerCondition
            }
            let trigger = Trigger(condition, time: time, threshold: threshold, fire: fire)
            trigger.watched = watched(by: trigger) ?? .invalid
            triggers.append(trigger)
            let wasFiring = isFiring
            if look(at: trigger) { tell([trigger]) }
            isFiring = wasFiring
            return trigger.token
        }
    }

    private func trigger(_ token: CMBufferQueueTriggerToken) -> Int? {
        triggers.firstIndex { $0.token == token }
    }

    fileprivate func uninstall(_ token: CMBufferQueueTriggerToken) throws {
        try lock.withLock {
            guard let index = trigger(token) else { throw Error.invalidTriggerToken }
            triggers.remove(at: index)
        }
    }

    // MARK: Reading

    /// The least or greatest of a time of the buffers', by Apple's order.
    private func time(_ handler: CMBufferGetTimeHandler?, _ choose: (CMTime, CMTime) -> CMTime) -> CMTime {
        guard let handler, let first = items.first else { return .invalid }
        return items.dropFirst().reduce(handler(first)) { choose($0, handler($1)) }
    }

    public var head: CMBuffer? { lock.withLock { items.first } }

    public var isEmpty: Bool { lock.withLock { items.isEmpty } }

    /// Whether the end of the data has been marked: nothing more can be
    /// added.
    public var containsEndOfData: Bool { lock.withLock { ended } }

    /// Whether the end has been marked, and every buffer taken.
    public var isAtEndOfData: Bool { lock.withLock { ended && items.isEmpty } }

    public var bufferCount: CMItemCount { lock.withLock { items.count } }

    /// How long its buffers last together.
    public var duration: CMTime {
        lock.withLock { items.reduce(.zero) { CMTime.sum($0, handlers.getDuration($1)) } }
    }

    public var minDecodeTimeStamp: CMTime { lock.withLock { time(handlers.getDecodeTimeStamp, CMTime.earlier) } }

    public var firstDecodeTimeStamp: CMTime { lock.withLock { time(handlers.getDecodeTimeStamp) { first, _ in first } } }

    public var minPresentationTimeStamp: CMTime { lock.withLock { time(handlers.getPresentationTimeStamp, CMTime.earlier) } }

    public var firstPresentationTimeStamp: CMTime {
        lock.withLock { time(handlers.getPresentationTimeStamp) { first, _ in first } }
    }

    public var maxPresentationTimeStamp: CMTime { lock.withLock { time(handlers.getPresentationTimeStamp, CMTime.later) } }

    /// When the last of its buffers to end does.
    public var endPresentationTimeStamp: CMTime {
        lock.withLock {
            guard let getTime = handlers.getPresentationTimeStamp else { return .invalid }
            return time({ CMTime.sum(getTime($0), self.handlers.getDuration($0)) }, CMTime.later)
        }
    }

    /// The buffers' sizes together; 0 if they can't be known.
    public var totalSize: Int {
        lock.withLock { handlers.getSize.map { getSize in items.reduce(0) { $0 + getSize($1) } } ?? 0 }
    }

    /// Whether a trigger's condition holds now.
    public func testTrigger(_ triggerToken: TriggerToken) -> Bool {
        lock.withLock { trigger(triggerToken).map { isTrue(triggers[$0]) } ?? false }
    }

    fileprivate var snapshot: [CMBuffer] { lock.withLock { items } }

}

// MARK: - Swift

extension CMBufferQueue {

    /// The errors its methods throw: an `NSError` in `NSOSStatusErrorDomain`
    /// with the status as its code.
    public struct Error: Sendable {
        public static var allocationFailed: NSError { osStatusError(kCMBufferQueueError_AllocationFailed) }
        public static var requiredParameterMissing: NSError { osStatusError(kCMBufferQueueError_RequiredParameterMissing) }
        public static var invalidCMBufferCallbacksStruct: NSError { osStatusError(kCMBufferQueueError_InvalidCMBufferCallbacksStruct) }
        public static var enqueueAfterEndOfData: NSError { osStatusError(kCMBufferQueueError_EnqueueAfterEndOfData) }
        public static var queueIsFull: NSError { osStatusError(kCMBufferQueueError_QueueIsFull) }
        public static var badTriggerDuration: NSError { osStatusError(kCMBufferQueueError_BadTriggerDuration) }
        public static var cannotModifyQueueFromTriggerCallback: NSError {
            osStatusError(kCMBufferQueueError_CannotModifyQueueFromTriggerCallback)
        }
        public static var invalidTriggerCondition: NSError { osStatusError(kCMBufferQueueError_InvalidTriggerCondition) }
        public static var invalidTriggerToken: NSError { osStatusError(kCMBufferQueueError_InvalidTriggerToken) }
        public static var invalidBuffer: NSError { osStatusError(kCMBufferQueueError_InvalidBuffer) }
    }

    /// How a queue finds out about its buffers.
    public struct Handlers: @unchecked Sendable {

        public let getDecodeTimeStamp: CMBufferGetTimeHandler?

        public let getPresentationTimeStamp: CMBufferGetTimeHandler?

        public let getDuration: CMBufferGetTimeHandler

        public let isDataReady: CMBufferGetBooleanHandler?

        /// Puts buffers in order; without it they stay as they come.
        public let compare: CMBufferCompareHandler?

        /// The notification a buffer posts once its data is ready.
        public let dataBecameReadyNotification: String?

        public let getSize: CMBufferGetSizeHandler?

        /// Handlers being made. `getDuration` must be called.
        public struct Builder: @unchecked Sendable {

            public var dataBecameReadyNotification: String?

            fileprivate var decodeTime: CMBufferGetTimeHandler?
            fileprivate var presentationTime: CMBufferGetTimeHandler?
            fileprivate var duration: CMBufferGetTimeHandler?
            fileprivate var ready: CMBufferGetBooleanHandler?
            fileprivate var order: CMBufferCompareHandler?
            fileprivate var size: CMBufferGetSizeHandler?

            public mutating func getDecodeTimeStamp(_ body: @escaping CMBufferGetTimeHandler) { decodeTime = body }

            public mutating func getPresentationTimeStamp(_ body: @escaping CMBufferGetTimeHandler) { presentationTime = body }

            public mutating func getDuration(_ body: @escaping CMBufferGetTimeHandler) { duration = body }

            public mutating func isDataReady(_ body: @escaping CMBufferGetBooleanHandler) { ready = body }

            public mutating func compare(_ body: @escaping CMBufferCompareHandler) { order = body }

            public mutating func getSize(_ body: @escaping CMBufferGetSizeHandler) { size = body }
        }

        public init(withHandlers body: (inout Builder) -> Void) {
            self.init(Builder(), body)
        }

        private init(_ builder: Builder, _ body: (inout Builder) -> Void) {
            var builder = builder
            body(&builder)
            guard let duration = builder.duration else { fatalError("a buffer queue's handlers need getDuration") }
            getDecodeTimeStamp = builder.decodeTime
            getPresentationTimeStamp = builder.presentationTime
            getDuration = duration
            isDataReady = builder.ready
            compare = builder.order
            dataBecameReadyNotification = builder.dataBecameReadyNotification
            getSize = builder.size
        }

        /// These handlers, with some of them others.
        public func withHandlers(_ body: (inout Builder) -> Void) -> Handlers {
            Handlers(
                Builder(
                    dataBecameReadyNotification: dataBecameReadyNotification, decodeTime: getDecodeTimeStamp,
                    presentationTime: getPresentationTimeStamp, duration: getDuration, ready: isDataReady, order: compare, size: getSize),
                body)
        }

        fileprivate init(_ callbacks: CMBufferCallbacks) {
            let refcon = callbacks.refcon
            getDecodeTimeStamp = callbacks.getDecodeTimeStamp.map { call in { call($0, refcon) } }
            getPresentationTimeStamp = callbacks.getPresentationTimeStamp.map { call in { call($0, refcon) } }
            getDuration = { callbacks.getDuration($0, refcon) }
            isDataReady = callbacks.isDataReady.map { call in { call($0, refcon).boolValue } }
            compare = callbacks.compare.map { call in { call($0, $1, refcon) } }
            dataBecameReadyNotification = callbacks.dataBecameReadyNotification.map { $0.takeUnretainedValue() as String }
            getSize = callbacks.version < 1 ? nil : callbacks.getSize.map { call in { call($0, refcon) } }
        }

        /// For sample buffers, in the order they come.
        public static let unsortedSampleBuffers = Handlers(unsortedCallbacks.pointee)

        /// For sample buffers, in the order they're output.
        public static let outputPTSSortedSampleBuffers = Handlers(sortedCallbacks.pointee)
    }

    public typealias TriggerToken = CMBufferQueueTriggerToken

    /// What a trigger waits for.
    public enum TriggerCondition: Sendable {
        case whenDurationBecomesLessThan(CMTime)
        case whenDurationBecomesLessThanOrEqualTo(CMTime)
        case whenDurationBecomesGreaterThan(CMTime)
        case whenDurationBecomesGreaterThanOrEqualTo(CMTime)
        case whenMinPresentationTimeStampChanges
        case whenMaxPresentationTimeStampChanges
        case whenDataBecomesReady
        case whenEndOfDataReached
        case whenReset
        case whenBufferCountBecomesLessThan(CMItemCount)
        case whenBufferCountBecomesGreaterThan(CMItemCount)

        fileprivate var parts: (condition: CMBufferQueueTriggerCondition, time: CMTime, threshold: Int) {
            switch self {
            case .whenDurationBecomesLessThan(let time): (kCMBufferQueueTrigger_WhenDurationBecomesLessThan, time, 0)
            case .whenDurationBecomesLessThanOrEqualTo(let time): (kCMBufferQueueTrigger_WhenDurationBecomesLessThanOrEqualTo, time, 0)
            case .whenDurationBecomesGreaterThan(let time): (kCMBufferQueueTrigger_WhenDurationBecomesGreaterThan, time, 0)
            case .whenDurationBecomesGreaterThanOrEqualTo(let time):
                (kCMBufferQueueTrigger_WhenDurationBecomesGreaterThanOrEqualTo, time, 0)
            case .whenMinPresentationTimeStampChanges: (kCMBufferQueueTrigger_WhenMinPresentationTimeStampChanges, .invalid, 0)
            case .whenMaxPresentationTimeStampChanges: (kCMBufferQueueTrigger_WhenMaxPresentationTimeStampChanges, .invalid, 0)
            case .whenDataBecomesReady: (kCMBufferQueueTrigger_WhenDataBecomesReady, .invalid, 0)
            case .whenEndOfDataReached: (kCMBufferQueueTrigger_WhenEndOfDataReached, .invalid, 0)
            case .whenReset: (kCMBufferQueueTrigger_WhenReset, .invalid, 0)
            case .whenBufferCountBecomesLessThan(let count): (kCMBufferQueueTrigger_WhenBufferCountBecomesLessThan, .invalid, count)
            case .whenBufferCountBecomesGreaterThan(let count): (kCMBufferQueueTrigger_WhenBufferCountBecomesGreaterThan, .invalid, count)
            }
        }
    }

    /// Adds a buffer, at its place if the queue keeps them in order.
    public func enqueue(_ buffer: CMBuffer) throws {
        try add(buffer)
    }

    public func dequeue() -> CMBuffer? {
        take(ifReady: false)
    }

    /// Takes the first buffer, if its data is ready.
    public func dequeueIfDataReady() -> CMBuffer? {
        take(ifReady: true)
    }

    /// Marks that no more buffers are to come.
    public func markEndOfData() throws {
        try end()
    }

    /// Empties it, and clears the mark of its end.
    public func reset() throws {
        _ = try removeAll()
    }

    /// Empties it, and gives each buffer that was in it.
    public func reset(_ body: (CMBuffer) throws -> Void) throws {
        for buffer in try removeAll() { try body(buffer) }
    }

    /// Has `body` called each time a condition comes to hold, and now if it
    /// does. `body` can't change the queue.
    @discardableResult
    public func installTrigger(condition: TriggerCondition, _ body: CMBufferQueueTriggerHandler? = nil) throws -> TriggerToken {
        let parts = condition.parts
        return try install(parts.condition, time: parts.time, threshold: parts.threshold, body)
    }

    public func removeTrigger(_ triggerToken: TriggerToken) throws {
        try uninstall(triggerToken)
    }

    /// The buffers as they were when asked for.
    public struct Buffers: Sequence {

        public typealias Element = AnyObject

        let buffers: [CMBuffer]

        public struct Iterator: IteratorProtocol {

            var buffers: IndexingIterator<[CMBuffer]>

            public mutating func next() -> CMBuffer? { buffers.next() }
        }

        public func makeIterator() -> Iterator { Iterator(buffers: buffers.makeIterator()) }
    }

    public var buffers: Buffers { Buffers(buffers: snapshot) }

    /// Has `body` called before a buffer is added, which it isn't if that
    /// throws.
    public func setValidationHandler(_ body: @escaping (CMBufferQueue, CMBuffer) throws -> Void) {
        lock.withLock { validate = body }
    }

    public class var typeID: CFTypeID { CMBufferQueueGetTypeID() }
}

// MARK: - Sample buffers

/// Posted by a sample buffer whose data has become ready.
nonisolated(unsafe) let sampleBufferDataBecameReady: CFString = "FigSampleBufferDataBecameReady"

private func sampleBufferCallbacks(sorted: Bool) -> UnsafePointer<CMBufferCallbacks> {
    let callbacks = CMBufferCallbacks(
        version: 1,
        refcon: nil,
        getDecodeTimeStamp: { buffer, _ in (buffer as? CMSampleBuffer).map(CMSampleBufferGetDecodeTimeStamp) ?? .invalid },
        getPresentationTimeStamp: { buffer, _ in
            (buffer as? CMSampleBuffer).map(CMSampleBufferGetOutputPresentationTimeStamp) ?? .invalid
        },
        getDuration: { buffer, _ in (buffer as? CMSampleBuffer).map(CMSampleBufferGetOutputDuration) ?? .invalid },
        isDataReady: { buffer, _ in DarwinBoolean((buffer as? CMSampleBuffer).map(CMSampleBufferDataIsReady) ?? false) },
        compare: sorted
            ? { a, b, _ in
                guard let a = a as? CMSampleBuffer, let b = b as? CMSampleBuffer else { return .compareEqualTo }
                let order = CMTime.appleCompare(
                    CMSampleBufferGetOutputPresentationTimeStamp(a), CMSampleBufferGetOutputPresentationTimeStamp(b))
                return order < 0 ? .compareLessThan : order > 0 ? .compareGreaterThan : .compareEqualTo
            } : nil,
        dataBecameReadyNotification: Unmanaged.passRetained(sampleBufferDataBecameReady),
        getSize: { buffer, _ in (buffer as? CMSampleBuffer).map(CMSampleBufferGetTotalSampleSize) ?? 0 }
    )
    let pointer = UnsafeMutablePointer<CMBufferCallbacks>.allocate(capacity: 1)
    pointer.initialize(to: callbacks)
    return UnsafePointer(pointer)
}

private nonisolated(unsafe) let unsortedCallbacks = sampleBufferCallbacks(sorted: false)

private nonisolated(unsafe) let sortedCallbacks = sampleBufferCallbacks(sorted: true)

/// Callbacks for a queue of sample buffers in the order they come.
public func CMBufferQueueGetCallbacksForUnsortedSampleBuffers() -> UnsafePointer<CMBufferCallbacks> {
    unsortedCallbacks
}

/// Callbacks for a queue of sample buffers in the order they're output.
public func CMBufferQueueGetCallbacksForSampleBuffersSortedByOutputPTS() -> UnsafePointer<CMBufferCallbacks> {
    sortedCallbacks
}

// MARK: - Functions

/// The status an error thrown is.
func status(_ body: () throws -> Void) -> OSStatus {
    do {
        try body()
        return noErr
    } catch {
        return OSStatus(truncatingIfNeeded: (error as NSError).code)
    }
}

public func CMBufferQueueGetTypeID() -> CFTypeID {
    CFTypeID(bitPattern: ObjectIdentifier(CMBufferQueue.self).hashValue)
}

public func CMBufferQueueCreate(
    allocator: CFAllocator?, capacity: CMItemCount, callbacks: UnsafePointer<CMBufferCallbacks>,
    queueOut: UnsafeMutablePointer<CMBufferQueue?>
) -> OSStatus {
    guard callbacks.pointee.version <= 1 else { return kCMBufferQueueError_InvalidCMBufferCallbacksStruct }
    return status { queueOut.pointee = try CMBufferQueue(capacity: capacity, handlers: CMBufferQueue.Handlers(callbacks.pointee)) }
}

/// `handlers` points to a `CMBufferQueue.Handlers`, as there's no C
/// structure of them here.
public func CMBufferQueueCreateWithHandlers(
    _ allocator: CFAllocator?, _ capacity: CMItemCount, _ handlers: OpaquePointer, _ queueOut: UnsafeMutablePointer<CMBufferQueue?>
) -> OSStatus {
    let handlers = UnsafePointer<CMBufferQueue.Handlers>(handlers).pointee
    return status { queueOut.pointee = try CMBufferQueue(capacity: capacity, handlers: handlers) }
}

public func CMBufferQueueEnqueue(_ queue: CMBufferQueue, buffer buf: CMBuffer) -> OSStatus {
    status { try queue.enqueue(buf) }
}

public func CMBufferQueueDequeue(_ queue: CMBufferQueue) -> CMBuffer? { queue.dequeue() }

public func CMBufferQueueDequeueIfDataReady(_ queue: CMBufferQueue) -> CMBuffer? { queue.dequeueIfDataReady() }

public func CMBufferQueueCopyHead(_ queue: CMBufferQueue) -> CMBuffer? { queue.head }

public func CMBufferQueueGetHead(_ queue: CMBufferQueue) -> CMBuffer? { queue.head }

public func CMBufferQueueIsEmpty(_ queue: CMBufferQueue) -> Bool { queue.isEmpty }

public func CMBufferQueueMarkEndOfData(_ queue: CMBufferQueue) -> OSStatus {
    status { try queue.markEndOfData() }
}

public func CMBufferQueueContainsEndOfData(_ queue: CMBufferQueue) -> Bool { queue.containsEndOfData }

public func CMBufferQueueIsAtEndOfData(_ queue: CMBufferQueue) -> Bool { queue.isAtEndOfData }

public func CMBufferQueueReset(_ queue: CMBufferQueue) -> OSStatus {
    status { try queue.reset() }
}

/// Empties the queue, and gives each buffer that was in it.
public func CMBufferQueueResetWithCallback(
    _ queue: CMBufferQueue, callback: (CMBuffer, UnsafeMutableRawPointer?) -> Void, refcon: UnsafeMutableRawPointer?
) -> OSStatus {
    status { try queue.reset { callback($0, refcon) } }
}

public func CMBufferQueueGetBufferCount(_ queue: CMBufferQueue) -> CMItemCount { queue.bufferCount }

public func CMBufferQueueGetDuration(_ queue: CMBufferQueue) -> CMTime { queue.duration }

public func CMBufferQueueGetMinDecodeTimeStamp(_ queue: CMBufferQueue) -> CMTime { queue.minDecodeTimeStamp }

public func CMBufferQueueGetFirstDecodeTimeStamp(_ queue: CMBufferQueue) -> CMTime { queue.firstDecodeTimeStamp }

public func CMBufferQueueGetMinPresentationTimeStamp(_ queue: CMBufferQueue) -> CMTime { queue.minPresentationTimeStamp }

public func CMBufferQueueGetFirstPresentationTimeStamp(_ queue: CMBufferQueue) -> CMTime { queue.firstPresentationTimeStamp }

public func CMBufferQueueGetMaxPresentationTimeStamp(_ queue: CMBufferQueue) -> CMTime { queue.maxPresentationTimeStamp }

public func CMBufferQueueGetEndPresentationTimeStamp(_ queue: CMBufferQueue) -> CMTime { queue.endPresentationTimeStamp }

public func CMBufferQueueGetTotalSize(_ queue: CMBufferQueue) -> Int { queue.totalSize }

public func CMBufferQueueInstallTrigger(
    _ queue: CMBufferQueue,
    callback: CMBufferQueueTriggerCallback?,
    refcon: UnsafeMutableRawPointer?,
    condition: CMBufferQueueTriggerCondition,
    time: CMTime,
    triggerTokenOut: UnsafeMutablePointer<CMBufferQueueTriggerToken?>?
) -> OSStatus {
    CMBufferQueueInstallTriggerHandler(queue, condition, time, triggerTokenOut, callback.map { call in { call(refcon, $0) } })
}

public func CMBufferQueueInstallTriggerWithIntegerThreshold(
    _ queue: CMBufferQueue,
    callback: CMBufferQueueTriggerCallback?,
    refcon: UnsafeMutableRawPointer?,
    condition: CMBufferQueueTriggerCondition,
    threshold: CMItemCount,
    triggerTokenOut: UnsafeMutablePointer<CMBufferQueueTriggerToken?>?
) -> OSStatus {
    CMBufferQueueInstallTriggerHandlerWithIntegerThreshold(
        queue, condition, threshold, triggerTokenOut, callback.map { call in { call(refcon, $0) } })
}

public func CMBufferQueueInstallTriggerHandler(
    _ queue: CMBufferQueue,
    _ condition: CMBufferQueueTriggerCondition,
    _ time: CMTime,
    _ triggerTokenOut: UnsafeMutablePointer<CMBufferQueueTriggerToken?>?,
    _ handler: CMBufferQueueTriggerHandler?
) -> OSStatus {
    status { triggerTokenOut?.pointee = try queue.install(condition, time: time, threshold: 0, handler) }
}

public func CMBufferQueueInstallTriggerHandlerWithIntegerThreshold(
    _ queue: CMBufferQueue,
    _ condition: CMBufferQueueTriggerCondition,
    _ threshold: CMItemCount,
    _ triggerTokenOut: UnsafeMutablePointer<CMBufferQueueTriggerToken?>?,
    _ handler: CMBufferQueueTriggerHandler?
) -> OSStatus {
    status { triggerTokenOut?.pointee = try queue.install(condition, time: .invalid, threshold: threshold, handler) }
}

public func CMBufferQueueRemoveTrigger(_ queue: CMBufferQueue, triggerToken: CMBufferQueueTriggerToken) -> OSStatus {
    status { try queue.removeTrigger(triggerToken) }
}

public func CMBufferQueueTestTrigger(_ queue: CMBufferQueue, triggerToken: CMBufferQueueTriggerToken) -> Bool {
    queue.testTrigger(triggerToken)
}

/// Calls `callback` with each buffer until it gives a status that isn't 0,
/// which is the result.
public func CMBufferQueueCallForEachBuffer(
    _ queue: CMBufferQueue, callback: (CMBuffer, UnsafeMutableRawPointer?) -> OSStatus, refcon: UnsafeMutableRawPointer?
) -> OSStatus {
    for buffer in queue.buffers {
        let status = callback(buffer, refcon)
        guard status == noErr else { return status }
    }
    return noErr
}

public func CMBufferQueueSetValidationCallback(
    _ queue: CMBufferQueue, callback: @escaping CMBufferValidationCallback, refcon: UnsafeMutableRawPointer?
) -> OSStatus {
    queue.setValidationHandler { try check(callback($0, $1, refcon)) }
    return noErr
}

public func CMBufferQueueSetValidationHandler(_ queue: CMBufferQueue, _ handler: @escaping CMBufferValidationHandler) -> OSStatus {
    queue.setValidationHandler { try check(handler($0, $1)) }
    return noErr
}
