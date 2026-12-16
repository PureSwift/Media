import CoreMedia
import Foundation
import Testing

/// Queues of buffers, simple queues, memory pools and attachments, by
/// Apple's CoreMedia on its platforms and by this package's on Linux.
@Suite struct BufferQueueConformanceTests {

    /// A buffer that's a time and a duration.
    private final class Buffer {
        let start: CMTime
        let duration: CMTime
        var isReady = true

        init(_ start: Int64, _ duration: Int64) {
            self.start = CMTime(value: start, timescale: 10)
            self.duration = CMTime(value: duration, timescale: 10)
        }
    }

    private func time(_ value: Int64) -> CMTime { CMTime(value: value, timescale: 10) }

    private func status(_ body: () throws -> Void) -> OSStatus {
        do {
            try body()
            return noErr
        } catch {
            return OSStatus((error as NSError).code)
        }
    }

    /// A queue that keeps its buffers in the order of their times.
    private func sorted(_ capacity: Int) throws -> CMBufferQueue {
        try CMBufferQueue(capacity: capacity, handlers: CMBufferQueue.Handlers { handlers in
            handlers.getDuration { ($0 as! Buffer).duration }
            handlers.getPresentationTimeStamp { ($0 as! Buffer).start }
            handlers.isDataReady { ($0 as! Buffer).isReady }
            handlers.getSize { _ in 7 }
            handlers.compare { CFComparisonResult(rawValue: CFIndex(CMTimeCompare(($0 as! Buffer).start, ($1 as! Buffer).start)))! }
        })
    }

    private func starts(_ queue: CMBufferQueue) -> [CMTime] { queue.buffers.map { ($0 as! Buffer).start } }

    @Test func itKeepsItsBuffersInOrder() throws {
        let queue = try sorted(3)
        #expect(queue.isEmpty && queue.duration == .zero && !queue.minPresentationTimeStamp.isValid && queue.head == nil)
        try queue.enqueue(Buffer(10, 3))
        try queue.enqueue(Buffer(5, 2))
        let last = Buffer(20, 1)
        last.isReady = false
        try queue.enqueue(last)
        #expect(starts(queue) == [time(5), time(10), time(20)])
        #expect(queue.bufferCount == 3 && queue.duration == time(6) && queue.totalSize == 21)
        #expect(queue.minPresentationTimeStamp == time(5) && queue.firstPresentationTimeStamp == time(5))
        #expect(queue.maxPresentationTimeStamp == time(20) && queue.endPresentationTimeStamp == time(21))
        #expect(status { try queue.enqueue(Buffer(1, 1)) } == kCMBufferQueueError_QueueIsFull)
        #expect((queue.dequeue() as? Buffer)?.start == time(5))
        #expect((queue.dequeueIfDataReady() as? Buffer)?.start == time(10))
        #expect(queue.dequeueIfDataReady() == nil && queue.bufferCount == 1)
    }

    @Test func itEnds() throws {
        let queue = try sorted(3)
        try queue.enqueue(Buffer(1, 1))
        try queue.markEndOfData()
        #expect(queue.containsEndOfData && !queue.isAtEndOfData)
        #expect(status { try queue.enqueue(Buffer(2, 1)) } == kCMBufferQueueError_EnqueueAfterEndOfData)
        _ = queue.dequeue()
        #expect(queue.isAtEndOfData)
        try queue.reset()
        #expect(!queue.containsEndOfData)
        try queue.enqueue(Buffer(1, 1))
        try queue.enqueue(Buffer(2, 1))
        var removed: [CMTime] = []
        try queue.reset { removed.append(($0 as! Buffer).start) }
        #expect(removed == [time(1), time(2)] && queue.isEmpty)
    }

    @Test func itsTriggersAreCalled() throws {
        let queue = try sorted(5)
        var log: [String] = []
        let many = try queue.installTrigger(condition: .whenBufferCountBecomesGreaterThan(1)) { _ in log.append("many") }
        _ = try queue.installTrigger(condition: .whenMinPresentationTimeStampChanges) { _ in log.append("first") }
        _ = try queue.installTrigger(condition: .whenDurationBecomesGreaterThanOrEqualTo(time(5))) { _ in log.append("long") }
        _ = try queue.installTrigger(condition: .whenReset) { _ in log.append("reset") }
        #expect(!queue.testTrigger(many))
        try queue.enqueue(Buffer(10, 3))
        #expect(log == ["first"])
        log = []
        try queue.enqueue(Buffer(5, 2))
        #expect(Set(log) == ["many", "first", "long"] && queue.testTrigger(many))
        try queue.enqueue(Buffer(20, 2))
        #expect(log.count == 3)
        log = []
        try queue.reset()
        #expect(log.contains("reset"))
        try queue.removeTrigger(many)
        #expect(status { try queue.removeTrigger(many) } == kCMBufferQueueError_InvalidTriggerToken)
        #expect(status { _ = try queue.installTrigger(condition: .whenDurationBecomesLessThan(.invalid)) { _ in } }
            == kCMBufferQueueError_BadTriggerDuration)
        let bare = try CMBufferQueue(capacity: 0, handlers: CMBufferQueue.Handlers { $0.getDuration { _ in .zero } })
        #expect(status { _ = try bare.installTrigger(condition: .whenMinPresentationTimeStampChanges) { _ in } }
            == kCMBufferQueueError_InvalidTriggerCondition)
    }

    @Test func buffersCanBeRefused() throws {
        let queue = try sorted(5)
        queue.setValidationHandler { _, buffer in
            if (buffer as! Buffer).start.value > 50 { throw NSError(domain: "refused", code: 5) }
        }
        #expect(status { try queue.enqueue(Buffer(60, 1)) } == 5)
        try queue.enqueue(Buffer(40, 1))
        #expect(queue.bufferCount == 1)
    }

    @Test func aSimpleQueueHoldsPointers() throws {
        #expect(status { _ = try CMSimpleQueue(capacity: 0) } == kCMSimpleQueueError_RequiredParameterMissing)
        let queue = try CMSimpleQueue(capacity: 2)
        let memory = UnsafeMutableRawPointer.allocate(byteCount: 8, alignment: 8)
        defer { memory.deallocate() }
        try queue.enqueue(memory)
        try queue.enqueue(memory + 1)
        #expect(queue.fullness == 1 && queue.count == 2)
        #expect(status { try queue.enqueue(memory + 2) } == kCMSimpleQueueError_QueueIsFull)
        #expect(queue.head == UnsafeRawPointer(memory) && queue.dequeue() == UnsafeRawPointer(memory) && queue.count == 1)
        try queue.reset()
        #expect(queue.count == 0 && queue.dequeue() == nil)
    }

    @Test func aPoolGivesItsMemoryAgain() throws {
        let pool = CMMemoryPoolCreate(options: nil)
        let allocator = CMMemoryPoolGetAllocator(pool)
        let first = CFAllocatorAllocate(allocator, 100_000, 0)
        #expect(first != nil)
        CFAllocatorDeallocate(allocator, first)
        let second = CFAllocatorAllocate(allocator, 100_000, 0)
        #expect(first == second)
        CFAllocatorDeallocate(allocator, second)
        CMMemoryPoolFlush(pool)
        CMMemoryPoolInvalidate(pool)
    }

    @Test func attachmentsArePropagatedOrNot() throws {
        let buffer = try CMBlockBuffer(length: 4), other = try CMBlockBuffer(length: 4)
        CMSetAttachment(buffer, key: "a" as CFString, value: NSNumber(value: 1), attachmentMode: kCMAttachmentMode_ShouldPropagate)
        CMSetAttachment(buffer, key: "b" as CFString, value: NSNumber(value: 2), attachmentMode: kCMAttachmentMode_ShouldNotPropagate)
        var mode: CMAttachmentMode = 9
        #expect(CMGetAttachment(buffer, key: "a" as CFString, attachmentModeOut: &mode) as? NSNumber == 1 && mode == 1)
        #expect(CMGetAttachment(buffer, key: "z" as CFString, attachmentModeOut: nil) == nil)
        #expect(CMCopyDictionaryOfAttachments(allocator: nil, target: other, attachmentMode: kCMAttachmentMode_ShouldPropagate) == nil)
        CMPropagateAttachments(buffer, destination: other)
        #expect(Array(other.attachments.propagated.keys) == ["a"] && other.attachments.nonPropagated.isEmpty)
        other.attachments.merge(["z": NSNumber(value: 1)], mode: .shouldNotPropagate)
        other.attachments["k"] = .shouldPropagate("v")
        #expect(other.attachments["k"]?.value as? String == "v" && other.attachments["k"]?.mode == .shouldPropagate)
        #expect(Set(other.attachments.propagated.keys) == ["a", "k"] && Array(other.attachments.nonPropagated.keys) == ["z"])
        other.attachments["k"] = nil
        CMRemoveAllAttachments(other)
        #expect(other.attachments.propagated.isEmpty)
    }
}
