import CoreMedia
import CoreVideo
import Foundation
import Testing

/// What a format description says, by Apple's CoreMedia on its platforms
/// and by this package's on Linux.
@Suite struct FormatDescriptionConformanceTests {

    private func pixels(_ width: Int, _ height: Int, _ format: OSType = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange) throws -> CVPixelBuffer {
        var buffer: CVPixelBuffer?
        #expect(CVPixelBufferCreate(nil, width, height, format, nil, &buffer) == kCVReturnSuccess)
        return try #require(buffer)
    }

    private func description(of buffer: CVPixelBuffer) throws -> CMVideoFormatDescription {
        var description: CMVideoFormatDescription?
        #expect(CMVideoFormatDescriptionCreateForImageBuffer(allocator: nil, imageBuffer: buffer, formatDescriptionOut: &description) == noErr)
        return try #require(description)
    }

    @Test func itDescribesAnImageBuffer() throws {
        let buffer = try pixels(101, 51)
        let description = try description(of: buffer)
        #expect(CMFormatDescriptionGetMediaType(description) == kCMMediaType_Video)
        #expect(CMFormatDescriptionGetMediaSubType(description) == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange)
        let dimensions = CMVideoFormatDescriptionGetDimensions(description)
        #expect(dimensions.width == 101)
        #expect(dimensions.height == 51)
        let extensions = CMFormatDescriptionGetExtensions(description) as? [String: Any]
        #expect(extensions?["Version"] as? Int == 2)
        #expect(extensions?["CVBytesPerRow"] is Int)
        #expect(CMFormatDescriptionGetExtension(description, extensionKey: kCMFormatDescriptionExtension_Version) as? Int == 2)
        #expect(CMVideoFormatDescriptionMatchesImageBuffer(description, imageBuffer: buffer))
        #expect(!CMVideoFormatDescriptionMatchesImageBuffer(description, imageBuffer: try pixels(100, 51)))
        #expect(!CMVideoFormatDescriptionMatchesImageBuffer(description, imageBuffer: try pixels(101, 51, kCVPixelFormatType_32BGRA)))
    }

    /// Its extensions have the buffer's attachments that descriptions have
    /// too, its color and the like, whether they propagate or not; not
    /// others.
    @Test func itCarriesABuffersColor() throws {
        let buffer = try pixels(16, 16)
        let plain = try description(of: buffer)
        CVBufferSetAttachment(buffer, kCVImageBufferYCbCrMatrixKey, kCVImageBufferYCbCrMatrix_ITU_R_709_2, .shouldPropagate)
        CVBufferSetAttachment(buffer, kCVImageBufferColorPrimariesKey, kCVImageBufferColorPrimaries_ITU_R_709_2, .shouldNotPropagate)
        CVBufferSetAttachment(buffer, "SomethingElse" as CFString, "x" as CFString, .shouldPropagate)
        let attached = try description(of: buffer)
        let extensions = CMFormatDescriptionGetExtensions(attached) as? [String: Any]
        #expect(extensions?["CVImageBufferYCbCrMatrix"] as? String == "ITU_R_709_2")
        #expect(extensions?["CVImageBufferColorPrimaries"] as? String == "ITU_R_709_2")
        #expect(extensions?["SomethingElse"] == nil)
        #expect(!CMVideoFormatDescriptionMatchesImageBuffer(plain, imageBuffer: buffer))
        #expect(CMVideoFormatDescriptionMatchesImageBuffer(attached, imageBuffer: buffer))
        #expect(!CMFormatDescriptionEqual(plain, otherFormatDescription: attached))
        #expect(CMFormatDescriptionEqual(attached, otherFormatDescription: try description(of: buffer)))
        #expect(attached == (try description(of: buffer)))

        CVBufferSetAttachment(buffer, "SomethingElse" as CFString, "y" as CFString, .shouldPropagate)
        #expect(CMVideoFormatDescriptionMatchesImageBuffer(attached, imageBuffer: buffer))
        CVBufferSetAttachment(buffer, kCVImageBufferColorPrimariesKey, kCVImageBufferColorPrimaries_P3_D65, .shouldNotPropagate)
        #expect(!CMVideoFormatDescriptionMatchesImageBuffer(attached, imageBuffer: buffer))
    }

    @Test func itDescribesCodedVideo() throws {
        var made: CMVideoFormatDescription?
        #expect(CMVideoFormatDescriptionCreate(
            allocator: nil, codecType: kCMVideoCodecType_H264, width: 640, height: 360, extensions: nil, formatDescriptionOut: &made
        ) == noErr)
        let description = try #require(made)
        #expect(CMFormatDescriptionGetMediaSubType(description) == kCMVideoCodecType_H264)
        #expect(CMFormatDescriptionGetExtensions(description) == nil)
        #expect(CMVideoFormatDescriptionGetPresentationDimensions(description, usePixelAspectRatio: true, useCleanAperture: true)
            == CGSize(width: 640, height: 360))
        #expect(description.mediaType == .video)
        #expect(description.mediaSubType == .h264)
        #expect(description.dimensions.width == 640)
        #expect(String(describing: description.mediaType) == "'vide'")
        #expect(String(describing: CMFormatDescription.MediaSubType.mpeg4AAC) == "'aac '")
        #expect(CMFormatDescription.MediaSubType(string: "avc1") == .h264)

        let overlay = try CMFormatDescription(videoCodecType: .hevc, width: 1920, height: 1080)
        #expect(CMFormatDescriptionGetMediaSubType(overlay) == kCMVideoCodecType_HEVC)
        #expect(overlay.dimensions.height == 1080)
    }

    @Test func itDescribesAudio() throws {
        var pcm = AudioStreamBasicDescription(
            mSampleRate: 44100, mFormatID: kAudioFormatLinearPCM, mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked,
            mBytesPerPacket: 8, mFramesPerPacket: 1, mBytesPerFrame: 8, mChannelsPerFrame: 2, mBitsPerChannel: 32, mReserved: 0
        )
        var made: CMAudioFormatDescription?
        #expect(CMAudioFormatDescriptionCreate(
            allocator: nil, asbd: &pcm, layoutSize: 0, layout: nil, magicCookieSize: 0, magicCookie: nil, extensions: nil,
            formatDescriptionOut: &made
        ) == noErr)
        let description = try #require(made)
        #expect(CMFormatDescriptionGetMediaType(description) == kCMMediaType_Audio)
        #expect(CMFormatDescriptionGetMediaSubType(description) == kAudioFormatLinearPCM)
        let stream = try #require(CMAudioFormatDescriptionGetStreamBasicDescription(description)).pointee
        #expect(stream.mSampleRate == 44100)
        #expect(stream.mChannelsPerFrame == 2)
        #expect(stream.mFormatFlags == 9)
        #expect(description.audioStreamBasicDescription?.mBytesPerFrame == 8)
        var size = -1
        #expect(CMAudioFormatDescriptionGetMagicCookie(description, sizeOut: &size) == nil)
        #expect(size == 0)
        #expect(description.magicCookie == nil)
        #expect(CMFormatDescriptionGetExtensions(description) == nil)

        var silent = pcm
        silent.mSampleRate = 0
        #expect(CMAudioFormatDescriptionCreate(
            allocator: nil, asbd: &silent, layoutSize: 0, layout: nil, magicCookieSize: 0, magicCookie: nil, extensions: nil,
            formatDescriptionOut: &made
        ) == kCMFormatDescriptionError_InvalidParameter)
        #expect(throws: (any Error).self) { try CMFormatDescription(audioStreamBasicDescription: silent) }
    }

    @Test func itKeepsAMagicCookie() throws {
        var aac = AudioStreamBasicDescription(
            mSampleRate: 48000, mFormatID: kAudioFormatMPEG4AAC, mFormatFlags: 0, mBytesPerPacket: 0, mFramesPerPacket: 1024,
            mBytesPerFrame: 0, mChannelsPerFrame: 2, mBitsPerChannel: 0, mReserved: 0
        )
        var cookie: [UInt8] = [0x11, 0x90]
        var made: CMAudioFormatDescription?
        #expect(CMAudioFormatDescriptionCreate(
            allocator: nil, asbd: &aac, layoutSize: 0, layout: nil, magicCookieSize: 2, magicCookie: &cookie, extensions: nil,
            formatDescriptionOut: &made
        ) == noErr)
        let description = try #require(made)
        #expect(description.mediaSubType == .mpeg4AAC)
        var size = 0
        let bytes = try #require(CMAudioFormatDescriptionGetMagicCookie(description, sizeOut: &size))
        #expect(size == 2)
        #expect(Array(UnsafeRawBufferPointer(start: bytes, count: size)) == [0x11, 0x90])
        #expect(description.magicCookie.map(Array.init) == [0x11, 0x90])

        let overlay = try CMFormatDescription(audioStreamBasicDescription: aac, magicCookie: Data([0x12, 0x10]))
        #expect(overlay.magicCookie.map(Array.init) == [0x12, 0x10])
        #expect(overlay.audioStreamBasicDescription?.mFramesPerPacket == 1024)
    }
}
