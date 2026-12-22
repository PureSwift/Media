import CoreMedia
import CoreVideo
import Foundation
import MediaCore
import MediaFiles
import PixelBuffers
import Testing
import VideoCodec
import VideoToolbox

/// What a decompression session does, by Apple's VideoToolbox on its
/// platforms and by this package's on Linux.
///
/// Apple's gives each picture before `DecodeFrame` returns, in decode
/// order, with its sample's time and duration; by default bi-planar 4:2:0
/// in video range, or the format and size asked for, which it marks as
/// its caller's to change.
@Suite struct DecompressionSessionConformanceTests {

    /// Ten pictures of H.264, 64 by 32, a checkerboard moving three pixels
    /// a picture, read back from an MP4 file as Apple's and this package's
    /// readers give them: an `avcC` and samples of length-prefixed NAL
    /// units, timed in 1/15360 seconds.
    struct Coded {

        let description: CMVideoFormatDescription

        let samples: [CMSampleBuffer]

        let configuration: [UInt8]

        init(reordering: Bool) throws {
            let encoder = try VideoEncoder(settings: VideoEncoder.Settings(
                codec: .h264, width: 64, height: 32, timescale: 30, keyframeInterval: 10, allowsReordering: reordering
            ))
            var encoded: [SampleBuffer] = []
            for index in 0..<10 {
                let picture = PixelBuffer(width: 64, height: 32, format: .i420)
                let rows = picture.planes[0].bytesPerRow
                picture.withMutablePlane(0) { luma in
                    for y in 0..<32 {
                        for x in 0..<64 { luma[y * rows + x] = Coded.luma(x: x, y: y, picture: index) }
                    }
                }
                picture.withMutablePlane(1) { _ = $0.initializeMemory(as: UInt8.self, repeating: 128) }
                picture.withMutablePlane(2) { _ = $0.initializeMemory(as: UInt8.self, repeating: 128) }
                encoded += try encoder.encode(picture, presentationTime: MediaTime(value: Int64(index), timescale: 30), keyframe: index == 0)
            }
            encoded += try encoder.finish()

            let directory = FileManager.default.temporaryDirectory.appendingPathComponent("DecompressionConformance-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: directory) }
            let url = directory.appendingPathComponent("movie.mp4")
            let writer = try MediaWriter(url: url.path)
            let track = try writer.addTrack(.video(encoder.format), timescale: 30)
            for sample in encoded { try writer.write(sample, to: track) }
            try writer.finish()

            let reader = try MediaReader(url: url.path)
            guard case .video(let format) = reader.tracks[0].format else { throw CancellationError() }
            configuration = format.configuration
            var made: CMVideoFormatDescription?
            let extensions = [
                kCMFormatDescriptionExtension_SampleDescriptionExtensionAtoms as String: ["avcC": Data(format.configuration)],
            ] as CFDictionary
            #expect(CMVideoFormatDescriptionCreate(
                allocator: nil, codecType: kCMVideoCodecType_H264, width: 64, height: 32, extensions: extensions, formatDescriptionOut: &made
            ) == noErr)
            description = try #require(made)
            var samples: [CMSampleBuffer] = []
            while let (_, sample) = try reader.nextSample() {
                samples.append(try Coded.sample(sample, description))
            }
            self.samples = samples
        }

        /// The checkerboard's luma.
        static func luma(x: Int, y: Int, picture: Int) -> UInt8 {
            ((x + picture * 3) / 8 + y / 8) % 2 == 0 ? 40 : 200
        }

        static func time(_ time: MediaTime) -> CMTime {
            CMTime(value: time.value, timescale: time.timescale)
        }

        /// A sample as a sample buffer of its own.
        private static func sample(_ sample: SampleBuffer, _ description: CMVideoFormatDescription) throws -> CMSampleBuffer {
            let bytes = try #require(sample.data).withUnsafeBytes { Array($0) }
            var block: CMBlockBuffer?
            #expect(CMBlockBufferCreateWithMemoryBlock(
                allocator: nil, memoryBlock: nil, blockLength: bytes.count, blockAllocator: nil, customBlockSource: nil,
                offsetToData: 0, dataLength: bytes.count, flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &block
            ) == kCMBlockBufferNoErr)
            #expect(CMBlockBufferReplaceDataBytes(with: bytes, blockBuffer: try #require(block), offsetIntoDestination: 0, dataLength: bytes.count)
                == kCMBlockBufferNoErr)
            var timing = CMSampleTimingInfo(
                duration: CMTime(value: 1, timescale: 30),
                presentationTimeStamp: time(sample.timing.presentationTime),
                decodeTimeStamp: time(sample.timing.decodeTime)
            )
            var size = bytes.count
            var made: CMSampleBuffer?
            #expect(CMSampleBufferCreateReady(
                allocator: nil, dataBuffer: block, formatDescription: description, sampleCount: 1, sampleTimingEntryCount: 1,
                sampleTimingArray: &timing, sampleSizeEntryCount: 1, sampleSizeArray: &size, sampleBufferOut: &made
            ) == noErr)
            let buffer = try #require(made)
            if !sample.isSync { buffer.sampleAttachments[0][.notSync] = true }
            return buffer
        }

        /// The number of the picture a sample shows: its time in thirtieths.
        func picture(at time: CMTime) -> Int {
            Int((time.seconds * 30).rounded())
        }
    }

    /// What a session called back.
    final class Outputs: @unchecked Sendable {

        struct Output {
            var status: OSStatus
            var flags: VTDecodeInfoFlags
            var image: CVImageBuffer?
            var time: CMTime
            var duration: CMTime
        }

        private let lock = NSLock()

        private var stored: [Output] = []

        var all: [Output] { lock.withLock { stored } }

        func handler() -> VTDecompressionOutputHandler {
            { [self] status, flags, image, time, duration in
                lock.withLock { stored.append(Output(status: status, flags: flags, image: image, time: time, duration: duration)) }
            }
        }

        func append(_ output: Output) {
            lock.withLock { stored.append(output) }
        }
    }

    private func session(_ coded: Coded, _ attributes: [String: Any]? = nil) throws -> VTDecompressionSession {
        var session: VTDecompressionSession?
        #expect(VTDecompressionSessionCreate(
            allocator: nil, formatDescription: coded.description, decoderSpecification: nil,
            imageBufferAttributes: attributes as CFDictionary?, outputCallback: nil, decompressionSessionOut: &session
        ) == noErr)
        return try #require(session)
    }

    /// The luma at the picture's top left, and whether all of its first
    /// row is the checkerboard's.
    private func luma(of image: CVImageBuffer?, picture: Int, coded: Coded) -> Bool {
        guard let image else { return false }
        CVPixelBufferLockBaseAddress(image, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(image, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddressOfPlane(image, 0) else { return false }
        let row = base.assumingMemoryBound(to: UInt8.self)
        // Away from the squares' edges, which coding blurs.
        let width = CVPixelBufferGetWidthOfPlane(image, 0)
        return (2..<(width - 2)).allSatisfy { x in
            let expected = Coded.luma(x: x, y: 0, picture: picture)
            guard Coded.luma(x: x - 2, y: 0, picture: picture) == expected, Coded.luma(x: x + 2, y: 0, picture: picture) == expected else { return true }
            return abs(Int(row[x]) - Int(expected)) <= 8
        }
    }

    @Test func itGivesEachPictureBeforeItsDecodeReturns() throws {
        let coded = try Coded(reordering: false)
        let session = try session(coded)
        defer { VTDecompressionSessionInvalidate(session) }
        let outputs = Outputs()
        for (index, sample) in coded.samples.enumerated() {
            var info = VTDecodeInfoFlags.frameDropped
            #expect(VTDecompressionSessionDecodeFrame(session, sampleBuffer: sample, flags: [], infoFlagsOut: &info, outputHandler: outputs.handler()) == noErr)
            #expect(info == [])
            #expect(outputs.all.count == index + 1)
        }
        #expect(VTDecompressionSessionWaitForAsynchronousFrames(session) == noErr)
        #expect(outputs.all.count == 10)
        for (sample, output) in zip(coded.samples, outputs.all) {
            #expect(output.status == noErr)
            #expect(output.flags == [])
            #expect(output.time == CMSampleBufferGetPresentationTimeStamp(sample))
            #expect(output.duration == CMTime(value: 1, timescale: 30))
            let image = try #require(output.image)
            #expect(CVPixelBufferGetPixelFormatType(image) == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange)
            #expect(CVPixelBufferGetWidth(image) == 64)
            #expect(CVPixelBufferGetHeight(image) == 32)
            #expect(luma(of: image, picture: coded.picture(at: output.time), coded: coded))
        }
    }

    @Test func itGivesEveryPictureOfAStreamThatReordersThem() throws {
        let coded = try Coded(reordering: true)
        let decodeOrder = coded.samples.map(CMSampleBufferGetPresentationTimeStamp)
        #expect(decodeOrder != decodeOrder.sorted())
        let session = try session(coded)
        defer { VTDecompressionSessionInvalidate(session) }
        let outputs = Outputs()
        var givenBeforeReturning = true
        for (index, sample) in coded.samples.enumerated() {
            #expect(VTDecompressionSessionDecodeFrame(session, sampleBuffer: sample, flags: [], infoFlagsOut: nil, outputHandler: outputs.handler()) == noErr)
            givenBeforeReturning = givenBeforeReturning && outputs.all.count == index + 1
        }
        #expect(VTDecompressionSessionFinishDelayedFrames(session) == noErr)
        #expect(VTDecompressionSessionWaitForAsynchronousFrames(session) == noErr)
        #expect(outputs.all.count == 10)
        #expect(Set(outputs.all.map(\.time)) == Set(decodeOrder))
        for output in outputs.all {
            #expect(output.status == noErr)
            #expect(luma(of: output.image, picture: coded.picture(at: output.time), coded: coded))
        }
        #if os(Linux)
        withKnownIssue("libavcodec holds back a stream's pictures to give them in presentation order") {
            #expect(givenBeforeReturning)
            #expect(outputs.all.map(\.time) == decodeOrder)
        }
        #else
        #expect(givenBeforeReturning)
        #expect(outputs.all.map(\.time) == decodeOrder)
        #endif
    }

    @Test func itGivesTheFormatAndSizeAskedFor() throws {
        let coded = try Coded(reordering: false)
        func first(_ attributes: [String: Any]) throws -> Outputs.Output {
            let session = try session(coded, attributes)
            defer { VTDecompressionSessionInvalidate(session) }
            let outputs = Outputs()
            #expect(VTDecompressionSessionDecodeFrame(session, sampleBuffer: coded.samples[0], flags: [], infoFlagsOut: nil, outputHandler: outputs.handler())
                == noErr)
            return try #require(outputs.all.first)
        }

        let bgra = try first([kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
        #expect(bgra.status == noErr)
        #expect(bgra.flags == .imageBufferModifiable)
        let pixels = try #require(bgra.image)
        #expect(CVPixelBufferGetPixelFormatType(pixels) == kCVPixelFormatType_32BGRA)
        #expect(CVPixelBufferGetBytesPerRow(pixels) == 256)
        CVPixelBufferLockBaseAddress(pixels, .readOnly)
        let bytes = try #require(CVPixelBufferGetBaseAddress(pixels)).assumingMemoryBound(to: UInt8.self)
        // Video-range 40 and 200, as full-range gray: 28 and 214.
        #expect(abs(Int(bytes[0]) - 28) <= 10 && abs(Int(bytes[1]) - 28) <= 10 && abs(Int(bytes[2]) - 28) <= 10)
        #expect(bytes[3] == 255)
        #expect(abs(Int(bytes[8 * 4 + 1]) - 214) <= 10)
        CVPixelBufferUnlockBaseAddress(pixels, .readOnly)

        let scaled = try first([kCVPixelBufferWidthKey as String: 32, kCVPixelBufferHeightKey as String: 16])
        #expect(scaled.flags == .imageBufferModifiable)
        #expect(scaled.image.map(CVPixelBufferGetWidth) == 32)
        #expect(scaled.image.map(CVPixelBufferGetHeight) == 16)
        #expect(scaled.image.map(CVPixelBufferGetPixelFormatType) == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange)

        let planar = try first([kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8Planar])
        #expect(planar.image.map(CVPixelBufferGetPlaneCount) == 3)
        #expect(luma(of: planar.image, picture: 0, coded: coded))

        let unknown = try first([kCVPixelBufferPixelFormatTypeKey as String: 0x6162_6364])
        #expect(unknown.status == kCVReturnInvalidPixelFormat)
        #expect(unknown.image == nil)
    }

    @Test func itDecodesEachSampleOfABuffer() throws {
        let coded = try Coded(reordering: false)
        let data = try CMBlockBuffer()
        var timings: [CMSampleTimingInfo] = [], sizes: [Int] = []
        for sample in coded.samples.prefix(3) {
            try data.append(bufferReference: try #require(CMSampleBufferGetDataBuffer(sample)))
            sizes.append(CMSampleBufferGetTotalSampleSize(sample))
            var timing = CMSampleTimingInfo()
            #expect(CMSampleBufferGetSampleTimingInfo(sample, at: 0, timingInfoOut: &timing) == noErr)
            timings.append(timing)
        }
        let three = try CMSampleBuffer(dataBuffer: data, formatDescription: coded.description, numSamples: 3, sampleTimings: timings, sampleSizes: sizes)
        three.sampleAttachments[1][.notSync] = true
        three.sampleAttachments[2][.notSync] = true
        let session = try session(coded)
        defer { VTDecompressionSessionInvalidate(session) }
        let outputs = Outputs()
        #expect(VTDecompressionSessionDecodeFrame(session, sampleBuffer: three, flags: [], infoFlagsOut: nil, outputHandler: outputs.handler()) == noErr)
        #expect(outputs.all.map(\.time) == timings.map(\.presentationTimeStamp))
        #expect(outputs.all.allSatisfy { $0.status == noErr && $0.image != nil })
    }

    @Test func itCallsBackADecodeThatGivesNoPicture() throws {
        let coded = try Coded(reordering: false)
        let session = try session(coded)
        defer { VTDecompressionSessionInvalidate(session) }
        let outputs = Outputs()
        // Pictures that need one before them, which it hasn't seen.
        for sample in coded.samples[1...3] {
            #expect(VTDecompressionSessionDecodeFrame(session, sampleBuffer: sample, flags: [], infoFlagsOut: nil, outputHandler: outputs.handler()) == noErr)
        }
        #expect(VTDecompressionSessionWaitForAsynchronousFrames(session) == noErr)
        #expect(outputs.all.count == 3)
        #expect(outputs.all.allSatisfy { $0.status == -8969 && $0.image == nil })
        #expect(Set(outputs.all.map(\.time)) == Set(coded.samples[1...3].map(CMSampleBufferGetPresentationTimeStamp)))

        // And with it, it decodes them.
        let fresh = try self.session(coded)
        defer { VTDecompressionSessionInvalidate(fresh) }
        let decoded = Outputs()
        for sample in coded.samples[0...3] {
            #expect(VTDecompressionSessionDecodeFrame(fresh, sampleBuffer: sample, flags: [], infoFlagsOut: nil, outputHandler: decoded.handler()) == noErr)
        }
        #expect(decoded.all.count == 4)
        #expect(decoded.all.allSatisfy { $0.status == noErr && $0.image != nil })
    }

    @Test func itCallsBackWithoutAPictureWhenToldNotToGiveOne() throws {
        let coded = try Coded(reordering: false)
        let session = try session(coded)
        defer { VTDecompressionSessionInvalidate(session) }
        let outputs = Outputs()
        #expect(VTDecompressionSessionDecodeFrame(session, sampleBuffer: coded.samples[0], flags: ._DoNotOutputFrame, infoFlagsOut: nil, outputHandler: outputs.handler())
            == noErr)
        #expect(outputs.all.count == 1)
        #expect(outputs.all.first?.status == noErr)
        #expect(outputs.all.first?.image == nil)
    }

    @Test func itCallsItsCallbackWithEachDecodesRefcon() throws {
        let coded = try Coded(reordering: false)
        let outputs = Outputs()
        var record = VTDecompressionOutputCallbackRecord(
            decompressionOutputCallback: { refCon, frameRefCon, status, flags, image, time, duration in
                let outputs = Unmanaged<Outputs>.fromOpaque(refCon!).takeUnretainedValue()
                #expect(Int(bitPattern: frameRefCon) == 42)
                outputs.append(Outputs.Output(status: status, flags: flags, image: image, time: time, duration: duration))
            },
            decompressionOutputRefCon: Unmanaged.passUnretained(outputs).toOpaque()
        )
        var made: VTDecompressionSession?
        #expect(VTDecompressionSessionCreate(
            allocator: nil, formatDescription: coded.description, decoderSpecification: nil, imageBufferAttributes: nil,
            outputCallback: &record, decompressionSessionOut: &made
        ) == noErr)
        let session = try #require(made)
        defer { VTDecompressionSessionInvalidate(session) }
        #expect(VTDecompressionSessionDecodeFrame(
            session, sampleBuffer: coded.samples[0], flags: [], frameRefcon: UnsafeMutableRawPointer(bitPattern: 42), infoFlagsOut: nil
        ) == noErr)
        #expect(outputs.all.count == 1)
        #expect(outputs.all.first?.image != nil)

        // A session with a callback takes no handler, and one without, no refcon.
        #expect(VTDecompressionSessionDecodeFrame(session, sampleBuffer: coded.samples[1], flags: [], infoFlagsOut: nil) { _, _, _, _, _ in }
            == kVTParameterErr)
        let handled = try self.session(coded)
        defer { VTDecompressionSessionInvalidate(handled) }
        #expect(VTDecompressionSessionDecodeFrame(handled, sampleBuffer: coded.samples[0], flags: [], frameRefcon: nil, infoFlagsOut: nil)
            == kVTParameterErr)
    }

    @Test func itRefusesWhatItCantDecode() throws {
        let coded = try Coded(reordering: false)
        let session = try session(coded)
        let outputs = Outputs()

        var timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: 30), presentationTimeStamp: .zero, decodeTimeStamp: .invalid)
        var made: CMSampleBuffer?
        #expect(CMSampleBufferCreateReady(
            allocator: nil, dataBuffer: nil, formatDescription: coded.description, sampleCount: 0, sampleTimingEntryCount: 1,
            sampleTimingArray: &timing, sampleSizeEntryCount: 0, sampleSizeArray: nil, sampleBufferOut: &made
        ) == noErr)
        let empty = try #require(made)
        #expect(VTDecompressionSessionDecodeFrame(session, sampleBuffer: empty, flags: [], infoFlagsOut: nil, outputHandler: outputs.handler())
            == kVTParameterErr)
        #expect(outputs.all.isEmpty)

        VTDecompressionSessionInvalidate(session)
        #expect(VTDecompressionSessionDecodeFrame(session, sampleBuffer: coded.samples[0], flags: [], infoFlagsOut: nil, outputHandler: outputs.handler())
            == kVTInvalidSessionErr)
        #expect(VTDecompressionSessionWaitForAsynchronousFrames(session) == kVTInvalidSessionErr)
        #expect(VTDecompressionSessionFinishDelayedFrames(session) == kVTInvalidSessionErr)

        for codec: CMVideoCodecType in [0x6162_6364, kCVPixelFormatType_32BGRA, kCVPixelFormatType_422YpCbCr8, 0x7632_3130, 0x7261_7720] {
            var description: CMVideoFormatDescription?
            #expect(CMVideoFormatDescriptionCreate(allocator: nil, codecType: codec, width: 64, height: 32, extensions: nil, formatDescriptionOut: &description)
                == noErr)
            var other: VTDecompressionSession?
            #expect(VTDecompressionSessionCreate(
                allocator: nil, formatDescription: try #require(description), decoderSpecification: nil, imageBufferAttributes: nil,
                outputCallback: nil, decompressionSessionOut: &other
            ) == kVTCouldNotFindVideoDecoderErr)
        }
    }

    @Test func itAcceptsTheSameCodecAtTheSameSize() throws {
        let coded = try Coded(reordering: false)
        let session = try session(coded)
        defer { VTDecompressionSessionInvalidate(session) }
        func description(_ codec: CMVideoCodecType, width: Int32, configuration: [UInt8]?) -> CMVideoFormatDescription? {
            var extensions: [String: Any] = [:]
            if let configuration {
                extensions[kCMFormatDescriptionExtension_SampleDescriptionExtensionAtoms as String] = ["avcC": Data(configuration)]
            }
            var made: CMVideoFormatDescription?
            _ = CMVideoFormatDescriptionCreate(
                allocator: nil, codecType: codec, width: width, height: 32, extensions: extensions.isEmpty ? nil : extensions as CFDictionary,
                formatDescriptionOut: &made
            )
            return made
        }
        #expect(VTDecompressionSessionCanAcceptFormatDescription(session, formatDescription: coded.description))
        #expect(VTDecompressionSessionCanAcceptFormatDescription(session, formatDescription: try #require(description(
            kCMVideoCodecType_H264, width: 64, configuration: coded.configuration
        ))))
        #expect(!VTDecompressionSessionCanAcceptFormatDescription(session, formatDescription: try #require(description(kCMVideoCodecType_H264, width: 128, configuration: coded.configuration))))
        #expect(!VTDecompressionSessionCanAcceptFormatDescription(session, formatDescription: try #require(description(kCMVideoCodecType_H264, width: 64, configuration: nil))))
        #expect(!VTDecompressionSessionCanAcceptFormatDescription(session, formatDescription: try #require(description(kCMVideoCodecType_HEVC, width: 64, configuration: nil))))
    }

    @Test func itGivesABlackPicture() throws {
        let coded = try Coded(reordering: false)
        let session = try session(coded)
        defer { VTDecompressionSessionInvalidate(session) }
        var made: CVPixelBuffer?
        #expect(VTDecompressionSessionCopyBlackPixelBuffer(session, pixelBufferOut: &made) == noErr)
        let black = try #require(made)
        #expect(CVPixelBufferGetPixelFormatType(black) == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange)
        #expect(CVPixelBufferGetWidth(black) == 64)
        #expect(CVPixelBufferGetHeight(black) == 32)
        CVPixelBufferLockBaseAddress(black, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(black, .readOnly) }
        #expect(CVPixelBufferGetBaseAddressOfPlane(black, 0)?.load(as: UInt8.self) == 16)
        #expect(CVPixelBufferGetBaseAddressOfPlane(black, 1)?.load(as: UInt8.self) == 128)
    }

    @Test func itsPropertiesAreApples() throws {
        let coded = try Coded(reordering: false)
        let session = try session(coded)
        defer { VTDecompressionSessionInvalidate(session) }
        func copy(_ key: CFString) -> (OSStatus, CFTypeRef?) {
            var value: CFTypeRef?
            let status = withUnsafeMutablePointer(to: &value) { VTSessionCopyProperty(session, key: key, allocator: nil, valueOut: $0) }
            return (status, value)
        }
        #expect(copy(kVTDecompressionPropertyKey_RealTime).0 == noErr)
        #expect((copy(kVTDecompressionPropertyKey_RealTime).1 as? NSNumber)?.boolValue == true)
        #expect(VTSessionSetProperty(session, key: kVTDecompressionPropertyKey_RealTime, value: kCFBooleanFalse) == noErr)
        #expect((copy(kVTDecompressionPropertyKey_RealTime).1 as? NSNumber)?.boolValue == false)
        #expect((copy(kVTDecompressionPropertyKey_ThreadCount).1 as? NSNumber)?.intValue == 0)
        #expect(VTSessionSetProperty(session, key: kVTDecompressionPropertyKey_ThreadCount, value: NSNumber(value: 2)) == noErr)
        #expect(copy(kVTDecompressionPropertyKey_UsingHardwareAcceleratedVideoDecoder).0 == kVTPropertyNotSupportedErr)
        #expect(VTSessionSetProperty(session, key: kVTDecompressionPropertyKey_UsingHardwareAcceleratedVideoDecoder, value: kCFBooleanFalse)
            == kVTPropertyNotSupportedErr)
        #expect(copy("Bogus" as CFString).0 == kVTPropertyNotSupportedErr)
        #expect(VTSessionSetProperty(session, key: "Bogus" as CFString, value: kCFBooleanFalse) == kVTPropertyNotSupportedErr)

        let (status, value) = copy(kVTDecompressionPropertyKey_PixelBufferPool)
        #expect(status == noErr)
        let attributes = CVPixelBufferPoolGetPixelBufferAttributes(value as! CVPixelBufferPool) as? [String: Any]
        #expect((attributes?["Width"] as? NSNumber)?.intValue == 64)
        #expect((attributes?["Height"] as? NSNumber)?.intValue == 32)
    }
}
