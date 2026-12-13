import CoreMedia
import CoreVideo
import Foundation
import Testing
import VideoToolbox

/// What a compression session does, by Apple's VideoToolbox on its
/// platforms, with its software encoder, and by this package's on Linux.
///
/// Apple's gives each picture's sample asynchronously, in decode order,
/// with the picture's time and duration, as NAL units each after its
/// length, described by an `avcC`; a keyframe marked as depending on no
/// other, any other as not a sync sample.
@Suite struct CompressionSessionConformanceTests {

    /// A checkerboard moving three pixels a picture, 64 by 32.
    static func picture(_ index: Int, format: OSType = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, width: Int = 64, height: Int = 32) -> CVPixelBuffer {
        var made: CVPixelBuffer?
        CVPixelBufferCreate(nil, width, height, format, nil, &made)
        let buffer = made!
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        let planar = CVPixelBufferIsPlanar(buffer)
        let base = (planar ? CVPixelBufferGetBaseAddressOfPlane(buffer, 0) : CVPixelBufferGetBaseAddress(buffer))!
        let rows = planar ? CVPixelBufferGetBytesPerRowOfPlane(buffer, 0) : CVPixelBufferGetBytesPerRow(buffer)
        for y in 0..<height {
            for x in 0..<rows {
                base.storeBytes(of: luma(x: planar ? x : x / 4, y: y, picture: index), toByteOffset: y * rows + x, as: UInt8.self)
            }
        }
        if planar {
            memset(CVPixelBufferGetBaseAddressOfPlane(buffer, 1)!, 128, CVPixelBufferGetBytesPerRowOfPlane(buffer, 1) * CVPixelBufferGetHeightOfPlane(buffer, 1))
        }
        return buffer
    }

    static func luma(x: Int, y: Int, picture: Int) -> UInt8 {
        ((x + picture * 3) / 8 + y / 8) % 2 == 0 ? 40 : 200
    }

    /// What a session called back.
    final class Outputs: @unchecked Sendable {

        struct Output {
            var status: OSStatus
            var flags: VTEncodeInfoFlags
            var sample: CMSampleBuffer?
        }

        private let lock = NSLock()

        private var stored: [Output] = []

        var all: [Output] { lock.withLock { stored } }

        var samples: [CMSampleBuffer] { all.compactMap(\.sample) }

        func handler() -> VTCompressionOutputHandler {
            { [self] status, flags, sample in lock.withLock { stored.append(Output(status: status, flags: flags, sample: sample)) } }
        }

        func append(_ output: Output) {
            lock.withLock { stored.append(output) }
        }
    }

    /// Apple's software encoder, which this package's matches.
    private static var software: CFDictionary { [kVTVideoEncoderSpecification_EnableHardwareAcceleratedVideoEncoder as String: false] as CFDictionary }

    private func session(_ properties: [CFString: CFTypeRef] = [:]) throws -> VTCompressionSession {
        var made: VTCompressionSession?
        #expect(VTCompressionSessionCreate(
            allocator: nil, width: 64, height: 32, codecType: kCMVideoCodecType_H264, encoderSpecification: Self.software,
            imageBufferAttributes: nil, compressedDataAllocator: nil, outputCallback: nil, refcon: nil, compressionSessionOut: &made
        ) == noErr)
        let session = try #require(made)
        for (key, value) in properties {
            #expect(VTSessionSetProperty(session, key: key, value: value) == noErr)
        }
        return session
    }

    /// Encodes `count` pictures, the one at `keyframe` forced to be a
    /// keyframe, and completes them.
    private func encode(_ session: VTCompressionSession, count: Int = 12, keyframe: Int? = nil) -> Outputs {
        let outputs = Outputs()
        for index in 0..<count {
            var flags = VTEncodeInfoFlags.frameDropped
            let properties = index == keyframe ? [kVTEncodeFrameOptionKey_ForceKeyFrame as String: true] as CFDictionary : nil
            #expect(VTCompressionSessionEncodeFrame(
                session, imageBuffer: Self.picture(index), presentationTimeStamp: CMTime(value: Int64(index), timescale: 30),
                duration: CMTime(value: 1, timescale: 30), frameProperties: properties, infoFlagsOut: &flags, outputHandler: outputs.handler()
            ) == noErr)
            #expect(!flags.contains(.frameDropped))
        }
        #expect(VTCompressionSessionCompleteFrames(session, untilPresentationTimeStamp: .invalid) == noErr)
        return outputs
    }

    private func isSync(_ sample: CMSampleBuffer) -> Bool {
        let attachments = (CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false) as? [[String: Any]])?.first
        return (attachments?["NotSync"] as? Bool) != true
    }

    private func attachment(_ sample: CMSampleBuffer, _ key: String) -> Bool? {
        ((CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false) as? [[String: Any]])?.first?[key] as? NSNumber)?.boolValue
    }

    /// The pictures a decompression session decodes from the samples, by
    /// their number.
    private func decode(_ samples: [CMSampleBuffer]) throws -> [Int: CVImageBuffer] {
        var made: VTDecompressionSession?
        #expect(VTDecompressionSessionCreate(
            allocator: nil, formatDescription: try #require(samples.first.flatMap(CMSampleBufferGetFormatDescription)),
            decoderSpecification: nil, imageBufferAttributes: nil, outputCallback: nil, decompressionSessionOut: &made
        ) == noErr)
        let session = try #require(made)
        defer { VTDecompressionSessionInvalidate(session) }
        let pictures = Shared<[Int: CVImageBuffer]>([:])
        for sample in samples {
            let status = VTDecompressionSessionDecodeFrame(session, sampleBuffer: sample, flags: [], infoFlagsOut: nil) { status, _, image, time, _ in
                #expect(status == noErr)
                if let image { pictures.update { $0[Int((time.seconds * 30).rounded())] = image } }
            }
            #expect(status == noErr)
        }
        #expect(VTDecompressionSessionWaitForAsynchronousFrames(session) == noErr)
        return pictures.value
    }

    /// Whether a decoded picture is the checkerboard, away from its
    /// squares' edges, which coding blurs.
    private func shows(_ image: CVImageBuffer, picture: Int) -> Bool {
        CVPixelBufferLockBaseAddress(image, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(image, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddressOfPlane(image, 0) else { return false }
        let rows = CVPixelBufferGetBytesPerRowOfPlane(image, 0)
        return [4, 20].allSatisfy { y in
            (2..<62).allSatisfy { x in
                let expected = Self.luma(x: x, y: y, picture: picture)
                guard Self.luma(x: x - 2, y: y, picture: picture) == expected, Self.luma(x: x + 2, y: y, picture: picture) == expected else { return true }
                return abs(Int(base.load(fromByteOffset: y * rows + x, as: UInt8.self)) - Int(expected)) <= 12
            }
        }
    }

    @Test func itEncodesPicturesInDecodeOrderAsApplesAreCarried() throws {
        let session = try session()
        defer { VTCompressionSessionInvalidate(session) }
        let outputs = encode(session)
        #expect(outputs.all.count == 12)
        #expect(outputs.all.allSatisfy { $0.status == noErr && $0.sample != nil })
        let samples = outputs.samples
        let times = samples.map(CMSampleBufferGetPresentationTimeStamp)
        #expect(Set(times) == Set((0..<12).map { CMTime(value: Int64($0), timescale: 30) }))
        // Pictures reordered, each sample's decode time the earliest of
        // those to come.
        #expect(times != times.sorted())
        #expect(samples.map(CMSampleBufferGetDecodeTimeStamp) == times.sorted())
        #expect(samples.allSatisfy { CMSampleBufferGetDuration($0) == CMTime(value: 1, timescale: 30) })
        #expect(samples.allSatisfy { CMSampleBufferGetNumSamples($0) == 1 && CMSampleBufferDataIsReady($0) })

        let first = try #require(samples.first)
        #expect(isSync(first))
        #expect(attachment(first, "DependsOnOthers") == false)
        for sample in samples.dropFirst() where !isSync(sample) {
            #expect(attachment(sample, "DependsOnOthers") == true)
        }
        // Some picture nothing is predicted from: the B-frames.
        #expect(samples.contains { attachment($0, "IsDependedOnByOthers") == false })

        // NAL units each after its length, without parameter sets.
        for sample in samples {
            let data = try #require(CMSampleBufferGetDataBuffer(sample))
            let length = CMBlockBufferGetDataLength(data)
            var bytes = [UInt8](repeating: 0, count: length)
            #expect(CMBlockBufferCopyDataBytes(data, atOffset: 0, dataLength: length, destination: &bytes) == noErr)
            var offset = 0
            while offset + 4 < length {
                let unit = Int(bytes[offset]) << 24 | Int(bytes[offset + 1]) << 16 | Int(bytes[offset + 2]) << 8 | Int(bytes[offset + 3])
                #expect(![7, 8].contains(bytes[offset + 4] & 0x1F))
                offset += 4 + unit
            }
            #expect(offset == length)
        }

        let description = try #require(CMSampleBufferGetFormatDescription(first))
        #expect(CMFormatDescriptionGetMediaSubType(description) == kCMVideoCodecType_H264)
        #expect(CMVideoFormatDescriptionGetDimensions(description).width == 64)
        #expect(CMVideoFormatDescriptionGetDimensions(description).height == 32)
        let atoms = CMFormatDescriptionGetExtension(description, extensionKey: kCMFormatDescriptionExtension_SampleDescriptionExtensionAtoms) as? [String: Any]
        let record = try #require(atoms?["avcC"] as? Data)
        #expect(record.first == 1)
        #expect(record[4] == 0xFF)
        #expect(samples.allSatisfy { CMSampleBufferGetFormatDescription($0) === description })

        let pictures = try decode(samples)
        #expect(pictures.count == 12)
        for (index, image) in pictures {
            #expect(shows(image, picture: index))
        }
    }

    @Test func itMakesKeyframesAsAsked() throws {
        let session = try session([kVTCompressionPropertyKey_MaxKeyFrameInterval: NSNumber(value: 4)])
        defer { VTCompressionSessionInvalidate(session) }
        let samples = encode(session, keyframe: 6).samples.sorted {
            CMSampleBufferGetPresentationTimeStamp($0) < CMSampleBufferGetPresentationTimeStamp($1)
        }
        #expect(samples.count == 12)
        #expect(isSync(samples[0]))
        #expect(isSync(samples[6]))
        var run = 0
        for sample in samples {
            run = isSync(sample) ? 0 : run + 1
            #expect(run < 4)
        }
    }

    @Test func itKeepsPicturesInOrderWhenAskedTo() throws {
        let session = try session([kVTCompressionPropertyKey_AllowFrameReordering: kCFBooleanFalse])
        defer { VTCompressionSessionInvalidate(session) }
        let samples = encode(session).samples
        #expect(samples.count == 12)
        #expect(samples.map(CMSampleBufferGetPresentationTimeStamp) == (0..<12).map { CMTime(value: Int64($0), timescale: 30) })
        #expect(samples.allSatisfy { CMSampleBufferGetDecodeTimeStamp($0) == CMSampleBufferGetPresentationTimeStamp($0) })
        #expect(samples.dropFirst().allSatisfy { !isSync($0) })
        let pictures = try decode(samples)
        #expect(pictures.count == 12)
        #expect(pictures.allSatisfy { shows($0.value, picture: $0.key) })
    }

    @Test func itEncodesTheProfileAskedFor() throws {
        for (profile, idc) in [(kVTProfileLevel_H264_Baseline_AutoLevel, 66), (kVTProfileLevel_H264_Main_AutoLevel, 77)] {
            let session = try session([kVTCompressionPropertyKey_ProfileLevel: profile])
            defer { VTCompressionSessionInvalidate(session) }
            let samples = encode(session).samples
            #expect(samples.count == 12)
            let description = try #require(samples.first.flatMap(CMSampleBufferGetFormatDescription))
            let atoms = CMFormatDescriptionGetExtension(description, extensionKey: kCMFormatDescriptionExtension_SampleDescriptionExtensionAtoms) as? [String: Any]
            let record = try #require(atoms?["avcC"] as? Data)
            #expect(Int(record[1]) == idc)
            // Baseline has no B-frames.
            if idc == 66 {
                #expect(samples.allSatisfy { CMSampleBufferGetDecodeTimeStamp($0) == CMSampleBufferGetPresentationTimeStamp($0) })
            }
            #expect(try decode(samples).count == 12)
        }
    }

    @Test func itTakesPicturesOfOtherFormatsAndSizes() throws {
        let session = try session()
        defer { VTCompressionSessionInvalidate(session) }
        let outputs = Outputs()
        let pictures = [
            Self.picture(0, format: kCVPixelFormatType_32BGRA),
            Self.picture(1, format: kCVPixelFormatType_420YpCbCr8Planar),
            Self.picture(2, width: 128, height: 64),
        ]
        for (index, picture) in pictures.enumerated() {
            #expect(VTCompressionSessionEncodeFrame(
                session, imageBuffer: picture, presentationTimeStamp: CMTime(value: Int64(index), timescale: 30), duration: .invalid,
                frameProperties: nil, infoFlagsOut: nil, outputHandler: outputs.handler()
            ) == noErr)
        }
        #expect(VTCompressionSessionCompleteFrames(session, untilPresentationTimeStamp: .invalid) == noErr)
        #expect(outputs.all.count == 3)
        #expect(outputs.all.allSatisfy { $0.status == noErr && $0.sample != nil })
        #expect(outputs.samples.allSatisfy { !CMSampleBufferGetDuration($0).isValid })
    }

    @Test func itCallsItsCallbackWithEachEncodesRefcon() throws {
        let outputs = Outputs()
        var made: VTCompressionSession?
        let created = VTCompressionSessionCreate(
            allocator: nil, width: 64, height: 32, codecType: kCMVideoCodecType_H264, encoderSpecification: Self.software,
            imageBufferAttributes: nil, compressedDataAllocator: nil,
            outputCallback: { refCon, frameRefCon, status, flags, sample in
                #expect(Int(bitPattern: frameRefCon) == 7)
                Unmanaged<Outputs>.fromOpaque(refCon!).takeUnretainedValue().append(Outputs.Output(status: status, flags: flags, sample: sample))
            },
            refcon: Unmanaged.passUnretained(outputs).toOpaque(), compressionSessionOut: &made
        )
        #expect(created == noErr)
        let session = try #require(made)
        defer { VTCompressionSessionInvalidate(session) }
        var flags = VTEncodeInfoFlags()
        #expect(VTCompressionSessionEncodeFrame(
            session, imageBuffer: Self.picture(0), presentationTimeStamp: .zero, duration: .invalid, frameProperties: nil,
            sourceFrameRefcon: UnsafeMutableRawPointer(bitPattern: 7), infoFlagsOut: &flags
        ) == noErr)
        #expect(flags.contains(.asynchronous))
        #expect(VTCompressionSessionCompleteFrames(session, untilPresentationTimeStamp: .invalid) == noErr)
        #expect(outputs.all.count == 1)
        #expect(outputs.all.first?.sample != nil)

        // A session with a callback takes no handler, and one without, no refcon.
        #expect(VTCompressionSessionEncodeFrame(
            session, imageBuffer: Self.picture(1), presentationTimeStamp: CMTime(value: 1, timescale: 30), duration: .invalid,
            frameProperties: nil, infoFlagsOut: nil
        ) { _, _, _ in } == kVTParameterErr)
        let handled = try self.session()
        defer { VTCompressionSessionInvalidate(handled) }
        #expect(VTCompressionSessionEncodeFrame(
            handled, imageBuffer: Self.picture(0), presentationTimeStamp: .zero, duration: .invalid, frameProperties: nil,
            sourceFrameRefcon: nil, infoFlagsOut: nil
        ) == kVTParameterErr)
    }

    @Test func itRefusesWhatItCantEncode() throws {
        var made: VTCompressionSession?
        #expect(VTCompressionSessionCreate(
            allocator: nil, width: 0, height: 32, codecType: kCMVideoCodecType_H264, encoderSpecification: nil, imageBufferAttributes: nil,
            compressedDataAllocator: nil, outputCallback: nil, refcon: nil, compressionSessionOut: &made
        ) == kVTParameterErr)
        #expect(VTCompressionSessionCreate(
            allocator: nil, width: 64, height: 32, codecType: 0x6162_6364, encoderSpecification: nil, imageBufferAttributes: nil,
            compressedDataAllocator: nil, outputCallback: nil, refcon: nil, compressionSessionOut: &made
        ) == kVTCouldNotFindVideoEncoderErr)

        let session = try session()
        #expect(VTCompressionSessionPrepareToEncodeFrames(session) == noErr)
        VTCompressionSessionInvalidate(session)
        #expect(VTCompressionSessionEncodeFrame(
            session, imageBuffer: Self.picture(0), presentationTimeStamp: .zero, duration: .invalid, frameProperties: nil, infoFlagsOut: nil
        ) { _, _, _ in } == kVTInvalidSessionErr)
        #expect(VTCompressionSessionCompleteFrames(session, untilPresentationTimeStamp: .invalid) == kVTInvalidSessionErr)
        #expect(VTCompressionSessionGetPixelBufferPool(session) == nil)
    }

    @Test func itsPoolHasThePicturesItTakesBest() throws {
        let session = try session()
        defer { VTCompressionSessionInvalidate(session) }
        let pool = try #require(VTCompressionSessionGetPixelBufferPool(session))
        let attributes = CVPixelBufferPoolGetPixelBufferAttributes(pool) as? [String: Any]
        #expect((attributes?["Width"] as? NSNumber)?.intValue == 64)
        #expect((attributes?["Height"] as? NSNumber)?.intValue == 32)
        #expect((attributes?["PixelFormatType"] as? NSNumber)?.uint32Value == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange)
        var buffer: CVPixelBuffer?
        #expect(CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer) == kCVReturnSuccess)
        #expect(buffer.map(CVPixelBufferGetPixelFormatType) == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange)
    }

    @Test func itsPropertiesAreApples() throws {
        let session = try session()
        defer { VTCompressionSessionInvalidate(session) }
        func copy(_ key: CFString) -> (OSStatus, CFTypeRef?) {
            var value: CFTypeRef?
            let status = withUnsafeMutablePointer(to: &value) { VTSessionCopyProperty(session, key: key, allocator: nil, valueOut: $0) }
            return (status, value)
        }
        #expect((copy(kVTCompressionPropertyKey_AllowFrameReordering).1 as? NSNumber)?.boolValue == true)
        #expect((copy(kVTCompressionPropertyKey_AllowTemporalCompression).1 as? NSNumber)?.boolValue == true)
        #expect((copy(kVTCompressionPropertyKey_MaxKeyFrameInterval).1 as? NSNumber)?.intValue == 0)
        #expect((copy(kVTCompressionPropertyKey_NumberOfPendingFrames).1 as? NSNumber)?.intValue == 0)
        #expect(VTSessionSetProperty(session, key: kVTCompressionPropertyKey_NumberOfPendingFrames, value: NSNumber(value: 1)) == kVTPropertyReadOnlyErr)
        #expect(VTSessionSetProperty(session, key: kVTCompressionPropertyKey_AverageBitRate, value: NSNumber(value: 200_000)) == noErr)
        #expect((copy(kVTCompressionPropertyKey_AverageBitRate).1 as? NSNumber)?.intValue == 200_000)
        #expect(VTSessionSetProperty(session, key: kVTCompressionPropertyKey_ProfileLevel, value: kVTProfileLevel_H264_Main_AutoLevel) == noErr)
        #expect(copy(kVTCompressionPropertyKey_ProfileLevel).1 as? String == "H264_Main_AutoLevel")
        #expect(copy("Bogus" as CFString).0 == kVTPropertyNotSupportedErr)
        #expect(VTSessionSetProperty(session, key: "Bogus" as CFString, value: kCFBooleanTrue) == kVTPropertyNotSupportedErr)
    }
}
