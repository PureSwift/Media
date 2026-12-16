import CoreMedia
import Foundation
import Testing

/// When a sample buffer's samples are output, what its copies keep, and how
/// its data gets ready, by Apple's CoreMedia on its platforms and by this
/// package's on Linux.
@Suite struct SampleBufferEditConformanceTests {

    // MARK: Buffers

    private func time(_ value: Int64) -> CMTime { CMTime(value: value, timescale: 10) }

    private func timing(_ duration: Int64, _ presentation: Int64, _ decode: Int64? = nil) -> CMSampleTimingInfo {
        CMSampleTimingInfo(
            duration: time(duration), presentationTimeStamp: time(presentation), decodeTimeStamp: decode.map { time($0) } ?? .invalid)
    }

    private func bytes(_ count: Int) throws -> CMBlockBuffer {
        let buffer = try CMBlockBuffer(length: count, flags: .assureMemoryNow)
        try Data((0..<count).map { UInt8($0) }).withUnsafeBytes { try buffer.replaceDataBytes(with: $0) }
        return buffer
    }

    private func samples(_ count: Int, _ timings: [CMSampleTimingInfo], sizes: [Int] = [], data: CMBlockBuffer? = nil) throws -> CMSampleBuffer {
        try CMSampleBuffer(dataBuffer: data, formatDescription: nil, numSamples: count, sampleTimings: timings, sampleSizes: sizes)
    }

    private func attach(_ value: Any, _ key: CMSampleBuffer.AttachmentKey, to buffer: CMSampleBuffer) {
        let object: CFTypeRef
        if let time = value as? CMTime {
            object = CMTimeCopyAsDictionary(time, allocator: nil)!
        } else {
            object = value as! NSNumber
        }
        CMSetAttachment(buffer, key: key.rawValue, value: object, attachmentMode: kCMAttachmentMode_ShouldPropagate)
    }

    /// The status of what's thrown.
    private func status(_ body: () throws -> Void) -> OSStatus {
        do {
            try body()
            return noErr
        } catch {
            return OSStatus((error as NSError).code)
        }
    }

    // MARK: Output

    @Test func trimsAreTakenFromItsFirstAndLastSamples() throws {
        let buffer = try samples(3, [timing(10, 100, 90)])
        attach(time(15), .trimDurationAtStart, to: buffer)
        attach(time(3), .trimDurationAtEnd, to: buffer)
        #expect(buffer.duration == time(30) && buffer.presentationTimeStamp == time(100))
        #expect(buffer.outputDuration == time(12))
        #expect(buffer.outputPresentationTimeStamp == time(115))
        #expect(buffer.outputDecodeTimeStamp == time(105))
        let output = try buffer.outputSampleTimingInfos()
        #expect(output.map(\.duration) == [time(0), time(5), time(7)])
        #expect(output.map(\.presentationTimeStamp) == [time(115), time(115), time(120)])
        #expect(output.allSatisfy { !$0.decodeTimeStamp.isValid })
        #expect(try buffer.sampleTimingInfos() == [timing(10, 100, 90)])
    }

    @Test func itsSpeedChangesWhatComesAfterItsStart() throws {
        let buffer = try samples(3, [timing(10, 100, 90)])
        attach(NSNumber(value: 2.0), .speedMultiplier, to: buffer)
        #expect(buffer.outputDuration == time(15))
        #expect(buffer.outputPresentationTimeStamp == time(100))
        #expect(buffer.outputDecodeTimeStamp == time(95))
        attach(time(4), .trimDurationAtStart, to: buffer)
        #expect(buffer.outputDuration == time(13))
        #expect(try buffer.outputSampleTimingInfos().map(\.presentationTimeStamp) == [time(104), time(107), time(112)])
        #expect(try buffer.outputSampleTimingInfos().map(\.duration) == [time(3), time(5), time(5)])
    }

    @Test func reversedItsOutputStartsWithItsEnd() throws {
        let buffer = try samples(3, [timing(10, 100), timing(5, 110), timing(7, 115)])
        attach(time(12), .trimDurationAtStart, to: buffer)
        attach(time(1), .trimDurationAtEnd, to: buffer)
        #expect(try buffer.outputSampleTimingInfos().map(\.presentationTimeStamp) == [time(112), time(112), time(115)])
        attach(kCFBooleanTrue as NSNumber, .reverse, to: buffer)
        #expect(buffer.outputDuration == time(9))
        #expect(buffer.outputPresentationTimeStamp == time(121))
        #expect(try buffer.outputSampleTimingInfos().map(\.presentationTimeStamp) == [time(112), time(115), time(121)])
    }

    @Test func itsOutputTimeCanBeSet() throws {
        let buffer = try samples(3, [timing(10, 100, 90)])
        try buffer.setOutputPresentationTimeStamp(time(500))
        #expect(buffer.outputPresentationTimeStamp == time(500))
        #expect(buffer.outputDecodeTimeStamp == time(490))
        #expect(buffer.presentationTimeStamp == time(100))
        attach(time(4), .trimDurationAtStart, to: buffer)
        #expect(try buffer.outputSampleTimingInfos().map(\.presentationTimeStamp) == [time(500), time(506), time(516)])
        // A copy keeps it, and one with other times doesn't.
        #expect(try CMSampleBuffer(copying: buffer).outputPresentationTimeStamp == time(500))
        #expect(try CMSampleBuffer(copying: buffer, withNewTiming: [timing(10, 1)]).outputPresentationTimeStamp == time(5))
    }

    // MARK: Copies

    @Test func copiesKeepAttachmentsThatPropagate() throws {
        let buffer = try samples(3, [timing(1, 0, 0), timing(1, 2, 1), timing(1, 1, 2)], sizes: [10, 5, 15], data: try bytes(30))
        attach(NSNumber(value: 1), .init(rawValue: "P" as CFString), to: buffer)
        CMSetAttachment(buffer, key: "N" as CFString, value: NSNumber(value: 1), attachmentMode: kCMAttachmentMode_ShouldNotPropagate)
        buffer.sampleAttachments[1][.notSync] = true
        let copy = try CMSampleBuffer(copying: buffer)
        #expect(Array(copy.attachments.propagated.keys) == ["P"] && copy.attachments.nonPropagated.isEmpty)
        #expect(copy.dataBuffer === buffer.dataBuffer)
        copy.sampleAttachments[1][.notSync] = false
        #expect(buffer.sampleAttachments[1][.notSync] as? Bool == true)
    }

    @Test func aRangeHasItsOwnBytesAndTrims() throws {
        let buffer = try samples(3, [timing(10, 120)], sizes: [7], data: try bytes(21))
        attach(time(12), .trimDurationAtStart, to: buffer)
        attach(time(3), .trimDurationAtEnd, to: buffer)
        let first = try CMSampleBuffer(copying: buffer, forRange: 0..<1)
        #expect(first.outputDuration == time(0))
        let middle = try CMSampleBuffer(copying: buffer, forRange: 1..<2)
        #expect(middle.outputDuration == time(8) && middle.outputPresentationTimeStamp == time(132))
        #expect(try middle.dataBuffer?.dataBytes() == Data(7..<14))
        #expect(try middle.sampleSizes() == [7])
        let last = try CMSampleBuffer(copying: buffer, forRange: 2..<3)
        #expect(last.outputDuration == time(7) && last.outputPresentationTimeStamp == time(140))

        #expect(try CMSampleBuffer(copying: buffer, forRange: 1..<1).numSamples == 0)
        #expect(status { _ = try CMSampleBuffer(copying: buffer, forRange: 2..<4) } == kCMSampleBufferError_SampleIndexOutOfRange)
        let unsized = try samples(3, [], data: try bytes(30))
        #expect(status { _ = try CMSampleBuffer(copying: unsized, forRange: 0..<1) } == kCMSampleBufferError_BufferHasNoSampleSizes)
    }

    @Test func itIsSplitIntoItsSamples() throws {
        let buffer = try samples(3, [timing(1, 4)], sizes: [10], data: try bytes(30))
        let singles = Array(try buffer.singleSampleBuffers())
        #expect(singles.map(\.presentationTimeStamp) == [time(4), time(5), time(6)])
        #expect(singles.map(\.totalSampleSize) == [10, 10, 10])
        var seen: [CMTime] = []
        let result = CMSampleBufferCallBlockForEachSample(buffer) { sample, index in
            seen.append(sample.presentationTimeStamp)
            return index == 1 ? 77 : noErr
        }
        #expect(result == 77 && seen == [time(4), time(5)])
        let unsized = try samples(3, [], data: try bytes(30))
        #expect(status { _ = try unsized.singleSampleBuffers() } == kCMSampleBufferError_CannotSubdivide)
        #expect(Array(try samples(0, []).singleSampleBuffers()).isEmpty)
    }

    @Test func itsSizesAndTimesAreAskedForWithTheirCount() throws {
        let buffer = try samples(3, [timing(1, 0, 0)], sizes: [10], data: try bytes(30))
        #expect(try buffer.sampleTimingInfo(at: 2) == timing(1, 2))
        #expect(try buffer.sampleTimingInfo(at: 0) == timing(1, 0))
        #expect(status { _ = try buffer.sampleTimingInfo(at: 3) } == kCMSampleBufferError_SampleIndexOutOfRange)
        #expect(try samples(3, []).sampleTimingInfos() == [])
        var needed = 0
        var none = [0]
        #expect(CMSampleBufferGetSampleSizeArray(buffer, entryCount: 0, arrayToFill: &none, entriesNeededOut: &needed)
            == kCMSampleBufferError_ArrayTooSmall)
        #expect(needed == 1)
        #expect(status { _ = try samples(3, []).sampleSizes() } == kCMSampleBufferError_BufferHasNoSampleSizes)
    }

    // MARK: Invalidation

    @Test func itTellsItsHandlerAndLetsGo() throws {
        let buffer = try samples(3, [timing(1, 0)], sizes: [10], data: try bytes(30))
        nonisolated(unsafe) var told: [Bool] = []
        try buffer.setInvalidateHandler { told.append($0.isValid) }
        #expect(status { try buffer.setInvalidateHandler { _ in } } == kCMSampleBufferError_RequiredParameterMissing)
        try buffer.invalidate()
        #expect(told == [true])
        #expect(!buffer.isValid && buffer.dataReadiness == .notReady)
        #expect(buffer.dataBuffer == nil && buffer.formatDescription == nil)
        #expect(!buffer.duration.isValid && buffer.totalSampleSize == 0)
        #expect(status { try buffer.invalidate() } == kCMSampleBufferError_Invalidated)
        #expect(status { _ = try buffer.sampleTimingInfos() } == kCMSampleBufferError_Invalidated)
    }

    // MARK: Readiness

    /// Three samples whose data isn't ready.
    private func unready(_ handler: CMSampleBufferMakeDataReadyHandler? = nil) throws -> CMSampleBuffer {
        if let handler {
            return try CMSampleBuffer(
                dataBuffer: try bytes(30), formatDescription: nil, numSamples: 3, sampleTimings: [timing(1, 0)], sampleSizes: [10],
                makeDataReadyHandler: handler)
        }
        var made: CMSampleBuffer?
        var info = timing(1, 0)
        var size = 10
        #expect(CMSampleBufferCreate(
            allocator: nil, dataBuffer: try bytes(30), dataReady: false, makeDataReadyCallback: nil, refcon: nil, formatDescription: nil,
            sampleCount: 3, sampleTimingEntryCount: 1, sampleTimingArray: &info, sampleSizeEntryCount: 1, sampleSizeArray: &size,
            sampleBufferOut: &made) == noErr)
        return try #require(made)
    }

    @Test func itsDataIsReadyOrFailsOnce() throws {
        let buffer = try unready()
        #expect(buffer.dataReadiness == .notReady)
        #expect(status { try buffer.makeDataReady() } == kCMSampleBufferError_BufferNotReady)
        try buffer.setDataReadiness(.ready)
        #expect(buffer.dataReadiness == .ready)
        try buffer.setDataReadiness(.ready)
        #expect(status { try buffer.setDataReadiness(.failed(5)) } == kCMSampleBufferError_AlreadyHasDataBuffer)

        let failed = try unready()
        try failed.setDataReadiness(.failed(5))
        #expect(failed.dataReadiness == .failed(5))
        #expect(status { try failed.makeDataReady() } == 5)
        #expect(CMSampleBufferDataIsReady(failed) == false)
    }

    @Test func itsHandlerMakesItReadyOrIsCalledAgain() throws {
        nonisolated(unsafe) var calls = 0
        let buffer = try unready { _ in
            calls += 1
            return calls < 2 ? 88 : noErr
        }
        #expect(status { try buffer.makeDataReady() } == 88)
        #expect(buffer.dataReadiness == .notReady)
        try buffer.makeDataReady()
        #expect(buffer.dataReadiness == .ready)
        try buffer.makeDataReady()
        #expect(calls == 2)
    }

    @Test func aCopyIsReadyWhenItIs() throws {
        nonisolated(unsafe) var calls = 0
        let buffer = try unready { _ in
            calls += 1
            return noErr
        }
        let copy = try CMSampleBuffer(copying: buffer)
        let part = try CMSampleBuffer(copying: buffer, forRange: 0..<1)
        #expect(copy.dataReadiness == .notReady && part.dataReadiness == .notReady)
        try copy.makeDataReady()
        #expect(calls == 1)
        #expect(copy.dataReadiness == .ready && buffer.dataReadiness == .ready && part.dataReadiness == .ready)
    }

    @Test func itTracksAnothersData() throws {
        let buffer = try unready(), other = try unready()
        try buffer.trackDataReadiness(other)
        #expect(buffer.dataReadiness == .notReady)
        try other.setDataReadiness(.failed(9))
        #expect(buffer.dataReadiness == .failed(9))
        let ready = try unready()
        try ready.setDataReadiness(.ready)
        #expect(status { try ready.trackDataReadiness(try unready()) } == kCMSampleBufferError_AlreadyHasDataBuffer)
    }

    @Test func itPostsThatItsDataIsReady() throws {
        let buffer = try unready(), failed = try unready()
        nonisolated(unsafe) var posted: [String] = []
        let center = NotificationCenter.default
        let observers = [
            center.addObserver(forName: CMSampleBuffer.dataBecameReady, object: buffer, queue: nil) { _ in posted.append("ready") },
            center.addObserver(forName: CMSampleBuffer.dataFailed, object: failed, queue: nil) {
                posted.append("failed \($0.userInfo?[CMSampleBuffer.NotificationKey.status.rawValue as String] as? Int ?? 0)")
            },
        ]
        defer { observers.forEach(center.removeObserver) }
        try buffer.setDataReadiness(.ready)
        try failed.setDataReadiness(.failed(5))
        #expect(posted == ["ready", "failed 5"])

        // One that waits for another says so too, once it's asked.
        let copied = try unready()
        let copy = try CMSampleBuffer(copying: copied)
        let observer = center.addObserver(forName: CMSampleBuffer.dataBecameReady, object: copy, queue: nil) { _ in posted.append("copy") }
        defer { center.removeObserver(observer) }
        try copied.setDataReadiness(.ready)
        #expect(posted == ["ready", "failed 5"])
        #expect(copy.dataReadiness == .ready && copy.dataReadiness == .ready)
        #expect(posted == ["ready", "failed 5", "copy"])

        // It doesn't if it's asked to make its data ready.
        let silent = try unready(), follower = try CMSampleBuffer(copying: silent)
        let another = center.addObserver(forName: CMSampleBuffer.dataBecameReady, object: follower, queue: nil) { _ in posted.append("follower") }
        defer { center.removeObserver(another) }
        try silent.setDataReadiness(.ready)
        try follower.makeDataReady()
        #expect(follower.dataReadiness == .ready && posted.count == 3)
    }

    @Test func itFailsOnceWhatItWaitsForIsInvalidated() throws {
        let buffer = try unready(), copy = try CMSampleBuffer(copying: buffer)
        #expect(copy.dataReadiness == .notReady)
        try buffer.invalidate()
        #expect(copy.dataReadiness == .failed(kCMSampleBufferError_DataCanceled))
    }

    @Test func aCountCanBeNegative() throws {
        let buffer = try CMSampleBuffer(dataBuffer: nil, formatDescription: nil, numSamples: -1, sampleTimings: [], sampleSizes: [])
        #expect(buffer.numSamples == -1 && buffer.totalSampleSize == 0)
        #expect(try CMSampleBuffer(copying: buffer).numSamples == -1)
        var needed = 9
        #expect(CMSampleBufferGetSampleTimingInfoArray(buffer, entryCount: 0, arrayToFill: nil, entriesNeededOut: &needed)
            == kCMSampleBufferError_BufferHasNoSampleTimingInfo)
        #expect(needed == 0)
        #expect(status {
            _ = try CMSampleBuffer(dataBuffer: nil, formatDescription: nil, numSamples: 0, sampleTimings: [], sampleSizes: [1])
        } == kCMSampleBufferError_InvalidEntryCount)
    }

    @Test func itIsGivenItsDataOnce() throws {
        var made: CMSampleBuffer?
        #expect(CMSampleBufferCreate(
            allocator: nil, dataBuffer: nil, dataReady: false, makeDataReadyCallback: nil, refcon: nil, formatDescription: nil,
            sampleCount: 1, sampleTimingEntryCount: 0, sampleTimingArray: nil, sampleSizeEntryCount: 0, sampleSizeArray: nil,
            sampleBufferOut: &made) == noErr)
        let buffer = try #require(made)
        try buffer.setDataBuffer(try bytes(3))
        #expect(buffer.dataReadiness == .notReady)
        #expect(status { try buffer.setDataBuffer(try bytes(3)) } == kCMSampleBufferError_AlreadyHasDataBuffer)
        #expect(CMSampleBufferGetTypeID() == CMSampleBuffer.typeID)
        #expect(CMBlockBufferGetTypeID() == CMBlockBuffer.typeID && CMBlockBuffer.typeID != CMSampleBuffer.typeID)
    }
}
