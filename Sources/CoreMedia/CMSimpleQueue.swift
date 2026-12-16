/// A queue of pointers, of a size fixed when it's made. It doesn't keep what
/// they point to. One thread can add while another takes.
public final class CMSimpleQueue: @unchecked Sendable {

    private let lock = NSLock()

    private var elements: [UnsafeRawPointer?]

    private var first = 0

    private var used = 0

    /// How many pointers it has room for. Throws if that's not positive.
    public init(capacity: Int) throws {
        guard capacity != 0 else { throw Error.requiredParameterMissing }
        guard capacity > 0, capacity <= Int(Int32.max) else { throw Error.parameterOutOfRange }
        elements = Array(repeating: nil, count: capacity)
    }

    /// The errors its methods throw: an `NSError` in `NSOSStatusErrorDomain`
    /// with the status as its code.
    public struct Error: Sendable {
        public static var allocationFailed: NSError { osStatusError(kCMSimpleQueueError_AllocationFailed) }
        public static var requiredParameterMissing: NSError { osStatusError(kCMSimpleQueueError_RequiredParameterMissing) }
        public static var parameterOutOfRange: NSError { osStatusError(kCMSimpleQueueError_ParameterOutOfRange) }
        public static var queueIsFull: NSError { osStatusError(kCMSimpleQueueError_QueueIsFull) }
    }

    public static var typeID: CFTypeID { CMSimpleQueueGetTypeID() }

    public func enqueue(_ element: UnsafeRawPointer) throws {
        try check(CMSimpleQueueEnqueue(self, element: element))
    }

    fileprivate func add(_ element: UnsafeRawPointer) -> Bool {
        lock.withLock {
            guard used < elements.count else { return false }
            elements[(first + used) % elements.count] = element
            used += 1
            return true
        }
    }

    /// Takes the pointer that was added first; nil if there's none.
    public func dequeue() -> UnsafeRawPointer? {
        lock.withLock {
            guard used > 0 else { return nil }
            defer {
                elements[first] = nil
                first = (first + 1) % elements.count
                used -= 1
            }
            return elements[first]
        }
    }

    /// The pointer that was added first, which stays.
    public var head: UnsafeRawPointer? {
        lock.withLock { used > 0 ? elements[first] : nil }
    }

    /// Empties it.
    public func reset() throws {
        lock.withLock { (first, used) = (0, 0) }
    }

    public var capacity: Int { elements.count }

    public var count: Int { lock.withLock { used } }

    /// How full it is, from 0 to 1.
    public var fullness: Float { Float(count) / Float(capacity) }
}

public func CMSimpleQueueGetTypeID() -> CFTypeID {
    CFTypeID(bitPattern: ObjectIdentifier(CMSimpleQueue.self).hashValue)
}

public func CMSimpleQueueCreate(allocator: CFAllocator?, capacity: Int32, queueOut: UnsafeMutablePointer<CMSimpleQueue?>) -> OSStatus {
    do {
        queueOut.pointee = try CMSimpleQueue(capacity: Int(capacity))
        return noErr
    } catch {
        return OSStatus((error as NSError).code)
    }
}

public func CMSimpleQueueEnqueue(_ queue: CMSimpleQueue, element: UnsafeRawPointer) -> OSStatus {
    queue.add(element) ? noErr : kCMSimpleQueueError_QueueIsFull
}

public func CMSimpleQueueDequeue(_ queue: CMSimpleQueue) -> UnsafeRawPointer? {
    queue.dequeue()
}

public func CMSimpleQueueGetHead(_ queue: CMSimpleQueue) -> UnsafeRawPointer? {
    queue.head
}

public func CMSimpleQueueReset(_ queue: CMSimpleQueue) -> OSStatus {
    try? queue.reset()
    return noErr
}

public func CMSimpleQueueGetCapacity(_ queue: CMSimpleQueue) -> Int32 {
    Int32(queue.capacity)
}

public func CMSimpleQueueGetCount(_ queue: CMSimpleQueue) -> Int32 {
    Int32(queue.count)
}
