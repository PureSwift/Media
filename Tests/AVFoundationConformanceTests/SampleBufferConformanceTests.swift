import CoreMedia
import CoreVideo
import Foundation
import Testing

/// What a sample buffer says of its samples, by Apple's CoreMedia on its
/// platforms and by this package's on Linux.
///
/// Its presentation time is the earliest of its samples', and its duration
/// theirs together; timings and sizes are given one for each sample, one
/// for all, or none.
@Suite struct SampleBufferConformanceTests {

    private func time(_ value: Int64, _ timescale: Int32) -> CMTime {
        CMTime(value: value, timescale: timescale)
    }

    private func pixels(_ width: Int, _ height: Int) throws -> CVPixelBuffer {
        var buffer: CVPixelBuffer?
        #expect(CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_32BGRA, nil, &buffer) == kCVReturnSuccess)
        return try #require(buffer)
    }

    private func description(of buffer: CVPixelBuffer) throws -> CMVideoFormatDescription {
        var description: CMVideoFormatDescription?
        #expect(CMVideoFormatDescriptionCreateForImageBuffer(allocator: nil, imageBuffer: buffer, formatDescriptionOut: &description) == noErr)
        return try #require(description)
    }

    private func bytes(_ length: Int) throws -> CMBlockBuffer {
        var buffer: CMBlockBuffer?
        #expect(CMBlockBufferCreateWithMemoryBlock(
            allocator: nil, memoryBlock: nil, blockLength: length, blockAllocator: nil, customBlockSource: nil,
            offsetToData: 0, dataLength: length, flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &buffer
        ) == kCMBlockBufferNoErr)
        return try #require(buffer)
    }

    /// Three coded pictures, shown in another order than they decode.
    private func codedVideo() throws -> (CMSampleBuffer, CMBlockBuffer) {
        let data = try bytes(30)
        var description: CMVideoFormatDescription?
        #expect(CMVideoFormatDescriptionCreate(
            allocator: nil, codecType: kCMVideoCodecType_H264, width: 640, height: 360, extensions: nil, formatDescriptionOut: &description
        ) == noErr)
        var sizes = [10, 5, 15]
        var timings = [
            CMSampleTimingInfo(duration: time(1, 30), presentationTimeStamp: time(0, 30), decodeTimeStamp: time(-1, 30)),
            CMSampleTimingInfo(duration: time(1, 30), presentationTimeStamp: time(2, 30), decodeTimeStamp: time(0, 30)),
            CMSampleTimingInfo(duration: time(1, 30), presentationTimeStamp: time(1, 30), decodeTimeStamp: time(1, 30)),
        ]
        var sample: CMSampleBuffer?
        #expect(CMSampleBufferCreateReady(
            allocator: nil, dataBuffer: data, formatDescription: description, sampleCount: 3, sampleTimingEntryCount: 3,
            sampleTimingArray: &timings, sampleSizeEntryCount: 3, sampleSizeArray: &sizes, sampleBufferOut: &sample
        ) == noErr)
        return (try #require(sample), data)
    }

    /// 1024 frames of stereo float PCM from 0.1 s.
    private func pcm() throws -> (CMAudioFormatDescription, CMBlockBuffer) {
        var stream = AudioStreamBasicDescription(
            mSampleRate: 44100, mFormatID: kAudioFormatLinearPCM, mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked,
            mBytesPerPacket: 8, mFramesPerPacket: 1, mBytesPerFrame: 8, mChannelsPerFrame: 2, mBitsPerChannel: 32, mReserved: 0
        )
        var description: CMAudioFormatDescription?
        #expect(CMAudioFormatDescriptionCreate(
            allocator: nil, asbd: &stream, layoutSize: 0, layout: nil, magicCookieSize: 0, magicCookie: nil, extensions: nil,
            formatDescriptionOut: &description
        ) == noErr)
        return (try #require(description), try bytes(8 * 1024))
    }

    @Test func itHoldsAPicture() throws {
        let picture = try pixels(64, 32)
        let description = try description(of: picture)
        var timing = CMSampleTimingInfo(duration: time(1, 30), presentationTimeStamp: time(3, 30), decodeTimeStamp: .invalid)
        var made: CMSampleBuffer?
        #expect(CMSampleBufferCreateReadyWithImageBuffer(
            allocator: nil, imageBuffer: picture, formatDescription: description, sampleTiming: &timing, sampleBufferOut: &made
        ) == noErr)
        let sample = try #require(made)
        #expect(CMSampleBufferGetNumSamples(sample) == 1)
        #expect(CMSampleBufferGetTotalSampleSize(sample) == CVPixelBufferGetDataSize(picture))
        #expect(CMSampleBufferGetSampleSize(sample, at: 0) == 0)
        #expect(CMSampleBufferIsValid(sample))
        #expect(CMSampleBufferDataIsReady(sample))
        #expect(CMSampleBufferGetPresentationTimeStamp(sample) == time(3, 30))
        #expect(CMSampleBufferGetDuration(sample) == time(1, 30))
        #expect(!CMSampleBufferGetDecodeTimeStamp(sample).isValid)
        #expect(CMSampleBufferGetOutputPresentationTimeStamp(sample) == time(3, 30))
        #expect(CMSampleBufferGetImageBuffer(sample) === picture)
        #expect(CMSampleBufferGetDataBuffer(sample) == nil)
        #expect(CMSampleBufferGetFormatDescription(sample) === description)

        var out = CMSampleTimingInfo()
        #expect(CMSampleBufferGetSampleTimingInfo(sample, at: 0, timingInfoOut: &out) == noErr)
        #expect(out.presentationTimeStamp == time(3, 30))
        #expect(CMSampleBufferGetSampleTimingInfo(sample, at: 1, timingInfoOut: &out) == kCMSampleBufferError_SampleIndexOutOfRange)
        var needed = 0
        #expect(CMSampleBufferGetSampleTimingInfoArray(sample, entryCount: 0, arrayToFill: nil, entriesNeededOut: &needed) == noErr)
        #expect(needed == 1)

        #expect(sample.presentationTimeStamp == time(3, 30))
        #expect(sample.duration == time(1, 30))
        #expect(sample.numSamples == 1)
        #expect(sample.isValid)
        #expect(sample.dataReadiness == .ready)
        #expect(sample.imageBuffer === picture)
        #expect(sample.formatDescription === description)
    }

    @Test func itRefusesAPictureItsDescriptionDoesntMatch() throws {
        let description = try description(of: try pixels(64, 32))
        var timing = CMSampleTimingInfo(duration: time(1, 30), presentationTimeStamp: .zero, decodeTimeStamp: .invalid)
        var made: CMSampleBuffer?
        #expect(CMSampleBufferCreateReadyWithImageBuffer(
            allocator: nil, imageBuffer: try pixels(32, 32), formatDescription: description, sampleTiming: &timing, sampleBufferOut: &made
        ) == kCMSampleBufferError_InvalidMediaFormat)
        do {
            _ = try CMSampleBuffer(imageBuffer: try pixels(32, 32), formatDescription: description, sampleTiming: timing)
            Issue.record("It took a picture its description doesn't match")
        } catch {
            #expect((error as NSError).code == Int(kCMSampleBufferError_InvalidMediaFormat))
        }
    }

    @Test func itsSamplesAttachmentsAreMadeWhenAskedFor() throws {
        let picture = try pixels(16, 16)
        let sample = try CMSampleBuffer(
            imageBuffer: picture, formatDescription: try description(of: picture),
            sampleTiming: CMSampleTimingInfo(duration: time(1, 30), presentationTimeStamp: .zero, decodeTimeStamp: .invalid)
        )
        #expect(CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false) == nil)
        let made = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: true) as? [[String: Any]]
        #expect(made?.count == 1)
        #expect(made?.first?.isEmpty == true)
        #expect(sample.sampleAttachments[0][.notSync] == nil)
        sample.sampleAttachments[0][.notSync] = true
        #expect(sample.sampleAttachments[0][.notSync] as? Bool == true)
        let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false) as? [[String: Any]]
        #expect(attachments?.first?["NotSync"] as? Bool == true)
    }

    @Test func itHoldsPCM() throws {
        let (description, data) = try pcm()
        var timing = CMSampleTimingInfo(duration: time(1, 44100), presentationTimeStamp: time(4410, 44100), decodeTimeStamp: .invalid)
        var size = 8
        var made: CMSampleBuffer?
        #expect(CMSampleBufferCreate(
            allocator: nil, dataBuffer: data, dataReady: true, makeDataReadyCallback: nil, refcon: nil, formatDescription: description,
            sampleCount: 1024, sampleTimingEntryCount: 1, sampleTimingArray: &timing, sampleSizeEntryCount: 1, sampleSizeArray: &size,
            sampleBufferOut: &made
        ) == noErr)
        let sample = try #require(made)
        #expect(CMSampleBufferGetNumSamples(sample) == 1024)
        #expect(CMSampleBufferGetTotalSampleSize(sample) == 8192)
        #expect(CMSampleBufferGetSampleSize(sample, at: 5) == 8)
        #expect(CMSampleBufferGetPresentationTimeStamp(sample) == time(4410, 44100))
        #expect(CMSampleBufferGetDuration(sample) == time(1024, 44100))
        var fifth = CMSampleTimingInfo()
        #expect(CMSampleBufferGetSampleTimingInfo(sample, at: 5, timingInfoOut: &fifth) == noErr)
        #expect(fifth.presentationTimeStamp == time(4415, 44100))
        #expect(fifth.duration == time(1, 44100))
        var entries = 0
        #expect(CMSampleBufferGetSampleSizeArray(sample, entryCount: 0, arrayToFill: nil, entriesNeededOut: &entries) == noErr)
        #expect(entries == 1)
        #expect(try sample.sampleSizes() == [8])
        #expect(CMSampleBufferGetDataBuffer(sample) === data)
    }

    @Test func itHoldsPCMByItsFrames() throws {
        let (description, data) = try pcm()
        var made: CMSampleBuffer?
        #expect(CMAudioSampleBufferCreateReadyWithPacketDescriptions(
            allocator: nil, dataBuffer: data, formatDescription: description, sampleCount: 1024, presentationTimeStamp: .zero,
            packetDescriptions: nil, sampleBufferOut: &made
        ) == noErr)
        let sample = try #require(made)
        #expect(CMSampleBufferGetDuration(sample) == time(1024, 44100))
        #expect(CMSampleBufferGetSampleSize(sample, at: 0) == 8)
        #expect(CMSampleBufferGetTotalSampleSize(sample) == 8192)
    }

    @Test func itsTimeIsItsEarliestSamples() throws {
        let (sample, _) = try codedVideo()
        #expect(CMSampleBufferGetNumSamples(sample) == 3)
        #expect(CMSampleBufferGetTotalSampleSize(sample) == 30)
        #expect(CMSampleBufferGetSampleSize(sample, at: 2) == 15)
        #expect(CMSampleBufferGetSampleSize(sample, at: 5) == 0)
        #expect(CMSampleBufferGetPresentationTimeStamp(sample) == time(0, 30))
        #expect(CMSampleBufferGetDecodeTimeStamp(sample) == time(-1, 30))
        #expect(CMSampleBufferGetDuration(sample) == time(3, 30))
        #expect(try sample.sampleTimingInfo(at: 1).presentationTimeStamp == time(2, 30))
        #expect(throws: (any Error).self) { try sample.sampleTimingInfo(at: 3) }

        var part: CMSampleBuffer?
        #expect(CMSampleBufferCopySampleBufferForRange(
            allocator: nil, sampleBuffer: sample, sampleRange: CFRange(location: 1, length: 2), sampleBufferOut: &part
        ) == noErr)
        let last = try #require(part)
        #expect(CMSampleBufferGetNumSamples(last) == 2)
        #expect(CMSampleBufferGetTotalSampleSize(last) == 20)
        #expect(CMSampleBufferGetPresentationTimeStamp(last) == time(1, 30))
        #expect(CMSampleBufferGetDataBuffer(last).map(CMBlockBufferGetDataLength) == 20)
    }

    @Test func itsTimingsAndSizesAreOneForEachOneForAllOrNone() throws {
        let (_, data) = try codedVideo()
        var timings = [CMSampleTimingInfo](repeating: CMSampleTimingInfo(duration: time(1, 30), presentationTimeStamp: .zero, decodeTimeStamp: .invalid), count: 3)
        var two = [10, 5]
        var made: CMSampleBuffer?
        #expect(CMSampleBufferCreateReady(
            allocator: nil, dataBuffer: data, formatDescription: nil, sampleCount: 3, sampleTimingEntryCount: 3,
            sampleTimingArray: &timings, sampleSizeEntryCount: 2, sampleSizeArray: &two, sampleBufferOut: &made
        ) == kCMSampleBufferError_InvalidEntryCount)
        #expect(CMSampleBufferCreateReady(
            allocator: nil, dataBuffer: data, formatDescription: nil, sampleCount: 3, sampleTimingEntryCount: 2,
            sampleTimingArray: &timings, sampleSizeEntryCount: 0, sampleSizeArray: nil, sampleBufferOut: &made
        ) == kCMSampleBufferError_InvalidEntryCount)
        #expect(CMSampleBufferCreateReady(
            allocator: nil, dataBuffer: data, formatDescription: nil, sampleCount: 3, sampleTimingEntryCount: 3,
            sampleTimingArray: &timings, sampleSizeEntryCount: 0, sampleSizeArray: nil, sampleBufferOut: &made
        ) == noErr)
        let unsized = try #require(made)
        #expect(CMSampleBufferGetSampleSize(unsized, at: 0) == 0)
        #expect(CMSampleBufferGetTotalSampleSize(unsized) == 0)
    }

    @Test func aMarkerHasTimeButNoSamples() throws {
        var timing = CMSampleTimingInfo(duration: time(1, 30), presentationTimeStamp: time(0, 30), decodeTimeStamp: .invalid)
        var made: CMSampleBuffer?
        #expect(CMSampleBufferCreateReady(
            allocator: nil, dataBuffer: nil, formatDescription: nil, sampleCount: 0, sampleTimingEntryCount: 1,
            sampleTimingArray: &timing, sampleSizeEntryCount: 0, sampleSizeArray: nil, sampleBufferOut: &made
        ) == noErr)
        let marker = try #require(made)
        #expect(CMSampleBufferGetNumSamples(marker) == 0)
        #expect(CMSampleBufferGetPresentationTimeStamp(marker) == time(0, 30))
        #expect(CMSampleBufferGetDuration(marker) == time(1, 30))
    }

    @Test func anInvalidatedBufferHasNothing() throws {
        let (sample, _) = try codedVideo()
        #expect(CMSampleBufferInvalidate(sample) == noErr)
        #expect(!CMSampleBufferIsValid(sample))
        #expect(CMSampleBufferGetNumSamples(sample) == 0)
        #expect(!CMSampleBufferGetPresentationTimeStamp(sample).isValid)
    }
}
