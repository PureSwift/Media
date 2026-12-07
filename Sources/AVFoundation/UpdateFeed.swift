import Foundation

/// Gives a stream a value as it is, then each time it's found changed:
/// what stands in for key-value observing a player or an item.
///
/// The stream ends when the feed goes away, with whatever it was of.
internal final class UpdateFeed<Value: Equatable & Sendable>: @unchecked Sendable {

    private let lock = NSLock()

    private let continuation: AsyncStream<Value>.Continuation

    // Guarded by the lock.
    private var last: Value?

    init(_ continuation: AsyncStream<Value>.Continuation) {
        self.continuation = continuation
    }

    deinit {
        continuation.finish()
    }

    /// Reads the value, and gives it to the stream unless it's the one
    /// given last. Read under the feed's lock, so that of two threads
    /// telling of a change, the later to read is the later given.
    func send(_ value: () -> Value) {
        lock.lock()
        defer { lock.unlock() }
        let value = value()
        guard value != last else { return }
        last = value
        continuation.yield(value)
    }
}
