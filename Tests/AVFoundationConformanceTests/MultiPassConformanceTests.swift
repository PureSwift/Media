import CoreMedia
import CoreVideo
import Foundation
import Synchronization
import Testing
import VideoToolbox

/// How frame silos, multi-pass storage and passes of a compression session
/// behave, by Apple's VideoToolbox on its platforms, and by this package's
/// on Linux.
@Suite struct MultiPassConformanceTests {

    private static func time(_ value: Int64) -> CMTime { CMTime(value: value, timescale: 30) }

    private static let whole = CMTimeRange(start: time(0), duration: time(100))

    /// A sample shown at a time.
    private static func sample(_ at: Int64) -> CMSampleBuffer {
        let block = try! CMBlockBuffer(length: 4)
        CMBlockBufferFillDataBytes(with: 0, blockBuffer: block, offsetIntoDestination: 0, dataLength: 4)
        var format: CMVideoFormatDescription?
        CMVideoFormatDescriptionCreate(
            allocator: nil, codecType: kCMVideoCodecType_H264, width: 64, height: 64, extensions: nil, formatDescriptionOut: &format)
        var timing = CMSampleTimingInfo(duration: time(1), presentationTimeStamp: time(at), decodeTimeStamp: .invalid)
        var size = 4
        var made: CMSampleBuffer?
        CMSampleBufferCreateReady(
            allocator: nil, dataBuffer: block, formatDescription: format, sampleCount: 1, sampleTimingEntryCount: 1,
            sampleTimingArray: &timing, sampleSizeEntryCount: 1, sampleSizeArray: &size, sampleBufferOut: &made)
        return made!
    }

    private static func silo() -> VTFrameSilo {
        var made: VTFrameSilo?
        #expect(VTFrameSiloCreate(allocator: nil, fileURL: nil, timeRange: whole, options: nil, frameSiloOut: &made) == noErr)
        return made!
    }

    private static func progress(_ silo: VTFrameSilo) -> Float32 {
        var progress: Float32 = -1
        #expect(VTFrameSiloGetProgressOfCurrentPass(silo, progressOut: &progress) == noErr)
        return progress
    }

    private static func times(_ silo: VTFrameSilo, _ range: CMTimeRange) -> [Int64] {
        var times: [Int64] = []
        #expect(VTFrameSiloCallBlockForEachSampleBuffer(silo, in: range) {
            times.append($0.presentationTimeStamp.value)
            return noErr
        } == noErr)
        return times
    }

    @Test func silos() {
        let silo = Self.silo()
        #expect(Self.progress(silo) == 0)
        for time in [0, 1, 2, 3, 5] as [Int64] {
            #expect(VTFrameSiloAddSampleBuffer(silo, sampleBuffer: Self.sample(time)) == noErr)
        }
        #expect(abs(Self.progress(silo) - 0.05) < 0.001)
        // Out of order.
        #expect(VTFrameSiloAddSampleBuffer(silo, sampleBuffer: Self.sample(2)) == kVTParameterErr)
        #expect(Self.times(silo, Self.whole) == [0, 1, 2, 3, 5])
        #expect(Self.times(silo, .invalid) == [0, 1, 2, 3, 5])
        #expect(Self.times(silo, CMTimeRange(start: Self.time(1), duration: Self.time(2))) == [1, 2])
        #expect(VTFrameSiloCallBlockForEachSampleBuffer(silo, in: Self.whole) { _ in -5 } == -5)
    }

    @Test func passesOfSilos() {
        let silo = Self.silo()
        for time in [0, 1, 2, 3, 5] as [Int64] { VTFrameSiloAddSampleBuffer(silo, sampleBuffer: Self.sample(time)) }
        var ranges = [CMTimeRange(start: Self.time(1), duration: Self.time(2))]
        #expect(VTFrameSiloSetTimeRangesForNextPass(silo, timeRangeCount: 1, timeRangeArray: &ranges) == noErr)
        #expect(Self.progress(silo) == 0)
        #expect(Self.times(silo, Self.whole) == [0, 3, 5])
        #expect(VTFrameSiloAddSampleBuffer(silo, sampleBuffer: Self.sample(0)) == kVTFrameSiloInvalidTimeStampErr)
        #expect(VTFrameSiloAddSampleBuffer(silo, sampleBuffer: Self.sample(1)) == noErr)
        #expect(Self.progress(silo) == 0)
        #expect(VTFrameSiloAddSampleBuffer(silo, sampleBuffer: Self.sample(2)) == noErr)
        #expect(Self.progress(silo) == 0.5)
        #expect(Self.times(silo, Self.whole) == [0, 1, 2, 3, 5])
        ranges = [CMTimeRange(start: Self.time(5), duration: Self.time(2)), CMTimeRange(start: Self.time(1), duration: Self.time(2))]
        #expect(VTFrameSiloSetTimeRangesForNextPass(silo, timeRangeCount: 2, timeRangeArray: &ranges) == kVTFrameSiloInvalidTimeRangeErr)
        ranges = [CMTimeRange(start: Self.time(1), duration: Self.time(3)), CMTimeRange(start: Self.time(2), duration: Self.time(2))]
        #expect(VTFrameSiloSetTimeRangesForNextPass(silo, timeRangeCount: 2, timeRangeArray: &ranges) == kVTFrameSiloInvalidTimeRangeErr)
    }

    @Test func files() {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("silo-\(UUID().uuidString)")
        var silo: VTFrameSilo?, other: VTFrameSilo?
        #expect(VTFrameSiloCreate(allocator: nil, fileURL: url as NSURL, timeRange: .invalid, options: nil, frameSiloOut: &silo) == noErr)
        #expect(FileManager.default.fileExists(atPath: url.path))
        #expect(VTFrameSiloCreate(
            allocator: nil, fileURL: url as NSURL, timeRange: .invalid, options: nil, frameSiloOut: &other) == kVTMultiPassStorageInvalidErr)
        #expect(silo != nil)
        silo = nil
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    @Test func storage() {
        var storage: VTMultiPassStorage?
        #expect(VTMultiPassStorageCreate(
            allocator: nil, fileURL: nil, timeRange: .invalid, options: nil, multiPassStorageOut: &storage) == noErr)
        #expect(VTMultiPassStorageClose(storage!) == noErr)
        #expect(VTMultiPassStorageClose(storage!) == kVTMultiPassStorageInvalidErr)
    }

    private static func session() -> VTCompressionSession {
        var made: VTCompressionSession?
        #expect(VTCompressionSessionCreate(
            allocator: nil, width: 320, height: 240, codecType: kCMVideoCodecType_H264, encoderSpecification: nil, imageBufferAttributes: nil,
            compressedDataAllocator: nil, outputCallback: nil, refcon: nil, compressionSessionOut: &made) == noErr)
        return made!
    }

    /// Encodes ten pictures; how many samples came, and their bytes.
    private static func encode(_ session: VTCompressionSession) -> (count: Int, bytes: Int) {
        let encoded = Encoded()
        for index in 0..<10 {
            var buffer: CVPixelBuffer?
            CVPixelBufferCreate(nil, 320, 240, kCVPixelFormatType_32BGRA, nil, &buffer)
            CVPixelBufferLockBaseAddress(buffer!, [])
            let base = CVPixelBufferGetBaseAddress(buffer!)!, count = CVPixelBufferGetBytesPerRow(buffer!) * 240
            for offset in 0..<count { base.storeBytes(of: UInt8(truncatingIfNeeded: offset / 64 &* (index + 3)), toByteOffset: offset, as: UInt8.self) }
            CVPixelBufferUnlockBaseAddress(buffer!, [])
            #expect(VTCompressionSessionEncodeFrame(
                session, imageBuffer: buffer!, presentationTimeStamp: time(Int64(index)), duration: time(1), frameProperties: nil, infoFlagsOut: nil
            ) { status, _, sample in
                guard status == noErr, let sample else { return }
                encoded.value.withLock { $0 = ($0.count + 1, $0.bytes + CMSampleBufferGetTotalSampleSize(sample)) }
            } == noErr)
        }
        VTCompressionSessionCompleteFrames(session, untilPresentationTimeStamp: .invalid)
        return encoded.value.withLock { $0 }
    }

    private final class Encoded: Sendable {
        let value = Mutex((count: 0, bytes: 0))
    }

    @Test func passesWithoutStorage() {
        let session = Self.session()
        #expect(VTCompressionSessionBeginPass(session, flags: [], nil) == kVTInvalidSessionErr)
        #expect(VTCompressionSessionEndPass(session, furtherPassesRequestedOut: nil, nil) == kVTInvalidSessionErr)
    }

    @Test(arguments: [0, 400_000]) func passes(bitRate: Int) {
        let session = Self.session()
        var storage: VTMultiPassStorage?
        VTMultiPassStorageCreate(allocator: nil, fileURL: nil, timeRange: .invalid, options: nil, multiPassStorageOut: &storage)
        if bitRate > 0 {
            #expect(VTSessionSetProperty(session, key: kVTCompressionPropertyKey_AverageBitRate, value: NSNumber(value: bitRate)) == noErr)
        }
        #expect(VTSessionSetProperty(session, key: kVTCompressionPropertyKey_MultiPassStorage, value: storage!) == noErr)
        #expect(VTCompressionSessionEndPass(session, furtherPassesRequestedOut: nil, nil) == kVTParameterErr)
        #expect(VTCompressionSessionBeginPass(session, flags: [], nil) == noErr)
        #expect(VTCompressionSessionBeginPass(session, flags: [], nil) == kVTParameterErr)
        #expect(Self.encode(session).count == 10)
        var further: DarwinBoolean = false
        #expect(VTCompressionSessionEndPass(session, furtherPassesRequestedOut: &further, nil) == noErr)
        #expect(further.boolValue)
        var count = 0
        var ranges: UnsafePointer<CMTimeRange>?
        #expect(VTCompressionSessionGetTimeRangesForNextPass(session, timeRangeCountOut: &count, timeRangeArrayOut: &ranges) == noErr)
        #expect(count == 1)
        #expect(ranges?.pointee.start == Self.time(0))
        #expect(ranges?.pointee.end == Self.time(10))
        #expect(VTCompressionSessionBeginPass(session, flags: .beginFinalPass, nil) == noErr)
        let final = Self.encode(session)
        #expect(final.count == 10)
        #expect(final.bytes > 0)
        #expect(VTCompressionSessionEndPass(session, furtherPassesRequestedOut: &further, nil) == noErr)
        #expect(!further.boolValue)
        #expect(VTCompressionSessionEndPass(session, furtherPassesRequestedOut: nil, nil) == kVTParameterErr)
        #expect(VTMultiPassStorageClose(storage!) == noErr)
    }
}
