import MediaCore
import PixelBuffers
import Testing
import VideoCodec

/// Encodes pictures and decodes them again, with libavcodec's own codecs.
@Suite struct VideoCodecTests {

    /// A picture whose luma is a gradient moving with `frame`, and gray
    /// chroma.
    private func picture(width: Int, height: Int, frame: Int) -> PixelBuffer {
        let buffer = PixelBuffer(width: width, height: height, format: .i420, color: .bt709)
        buffer.withMutablePlane(0) { luma in
            for y in 0..<height {
                for x in 0..<width {
                    luma[y * buffer.planes[0].bytesPerRow + x] = UInt8(truncatingIfNeeded: 16 + (x * 2 + y + frame * 4) % 200)
                }
            }
        }
        return buffer
    }

    /// The average difference between two pictures' luma.
    private func lumaDifference(_ a: PixelBuffer, _ b: PixelBuffer) -> Double {
        var total = 0
        a.withPlane(0) { first in
            b.withPlane(0) { second in
                for y in 0..<a.height {
                    for x in 0..<a.width {
                        total += abs(Int(first[y * a.planes[0].bytesPerRow + x]) - Int(second[y * b.planes[0].bytesPerRow + x]))
                    }
                }
            }
        }
        return Double(total) / Double(a.width * a.height)
    }

    /// The level an H.264 encoder's sequence parameters say, times ten.
    private func level(width: Int, height: Int, frameRate: Double?) throws -> UInt8 {
        let encoder = try VideoEncoder(settings: .init(codec: .h264, width: width, height: height, timescale: 600, frameRate: frameRate))
        let bytes = encoder.format.configuration
        // After a start code: the sequence parameters' type, then the
        // profile, its constraints, and the level.
        let start = try #require((0..<bytes.count - 6).first { bytes[$0..<$0 + 3].elementsEqual([0, 0, 1]) && bytes[$0 + 3] & 0x1F == 7 })
        return bytes[start + 6]
    }

    @Test func anH264LevelIsForTheFrameRate() throws {
        guard !VideoEncoder.pixelFormats(for: .h264).isEmpty else { return }
        do {
            // Else it's for 600 pictures a second, as the timescale says.
            #expect(try level(width: 1280, height: 720, frameRate: 30) == 31)
            #expect(try level(width: 1280, height: 720, frameRate: 60) == 32)
            #expect(try level(width: 1280, height: 720, frameRate: nil) > 50)
        } catch let error as VideoCodecError {
            // An encoder on hardware may be busy, or not there.
            guard case .codec = error else { throw error }
        }
    }

    @Test func mpeg2KeepsTheTimesItIsGiven() throws {
        let encoder = try VideoEncoder(settings: .init(
            codec: .mpeg2Video, width: 64, height: 48, timescale: 600, allowsReordering: true, frameRate: 30000.0 / 1001
        ))
        let times = (0..<9).map { MediaTime(value: $0 * 20, timescale: 600) }
        var coded: [SampleBuffer] = []
        for (index, time) in times.enumerated() { coded += try encoder.encode(picture(width: 64, height: 48, frame: index), presentationTime: time) }
        coded += try encoder.finish()
        #expect(coded.map(\.presentationTime).sorted() == times)
        #expect(coded.allSatisfy { $0.timing.effectiveDecodeTime <= $0.presentationTime || !$0.timing.decodeTime.isValid })
    }

    @Test func tellsWhichPixelsACodecTakes() {
        #expect(VideoEncoder.pixelFormats(for: .mpeg4Video) == [.i420])
        #expect(VideoEncoder.pixelFormats(for: .proRes422HQ).map(\.name) == ["yuv422p10le"])
        #expect(VideoEncoder.pixelFormats(for: .proRes4444).map(\.name) == ["yuva444p10le", "yuv444p10le"])
        #expect(VideoEncoder.pixelFormat(for: .png, nearest: .bgra8) == .rgba8)
        #expect(VideoEncoder.pixelFormat(for: .animation, nearest: .rgba8)?.name == "argb")
        #expect(VideoEncoder.pixelFormats(for: .sorensonVideo3).isEmpty)
        #expect(["BGRA", "I420", .rawVideo, .uyvy422, .componentVideo, .v210, .r210].allSatisfy { ($0 as CodecType).isUncompressedVideo })
        #expect([.h264, .png, .animation, "what"].allSatisfy { !($0 as CodecType).isUncompressedVideo })
        #expect(VideoEncoder.pixelFormat(for: "what", nearest: .i420) == nil)
    }

    /// Codecs FFmpeg decodes and doesn't encode have a decoder by their
    /// codes.
    @Test(arguments: [.sorensonVideo3, .planarRGB, .motionJPEGA, .motionJPEGB, .graphics, .quickDraw, .indeo3, .microsoftVideo1] as [CodecType])
    func findsDecodersOfOldCodecs(codec: CodecType) throws {
        _ = try VideoDecoder(format: VideoFormat(codec: codec, width: 16, height: 16))
    }

    /// Encodes `count` pictures and decodes what came out: the source
    /// pictures and the decoded samples.
    private func roundTrip(_ codec: CodecType, count: Int = 10) throws -> (sources: [PixelBuffer], decoded: [SampleBuffer], encoder: VideoEncoder) {
        let (width, height) = (64, 48)
        let encoder = try VideoEncoder(settings: VideoEncoder.Settings(
            codec: codec, width: width, height: height, timescale: 30, bitRate: 4_000_000, keyframeInterval: 5
        ))
        var sources: [PixelBuffer] = []
        var coded: [SampleBuffer] = []
        for index in 0..<count {
            let source = picture(width: width, height: height, frame: index)
            sources.append(source)
            coded += try encoder.encode(source, presentationTime: MediaTime(value: Int64(index), timescale: 30), keyframe: index == 0)
        }
        coded += try encoder.finish()
        let decoder = try VideoDecoder(format: encoder.format)
        var decoded: [SampleBuffer] = []
        for sample in coded {
            decoded += try decoder.decode(sample)
        }
        decoded += try decoder.finish()
        return (sources, decoded, encoder)
    }

    @Test func roundTripsMPEG4() throws {
        let (sources, decoded, encoder) = try roundTrip(.mpeg4Video)
        #expect(!encoder.format.configuration.isEmpty)
        #expect(decoded.count == sources.count)
        #expect(decoded.map(\.presentationTime) == (0..<sources.count).map { MediaTime(value: Int64($0), timescale: 30) })
        #expect(decoded.first?.isSync == true)
        for (source, sample) in zip(sources, decoded) {
            let image = try #require(sample.image as? PixelBuffer)
            #expect(image.width == 64 && image.height == 48)
            #expect(image.format == .i420)
            #expect(lumaDifference(source, image) < 6)
        }
        if case .video(let format)? = decoded.first?.format {
            #expect(format.codec == .mpeg4Video)
        } else {
            Issue.record("a decoded picture's format is video")
        }
    }

    @Test func roundTripsH264WhereThereIsAnEncoder() throws {
        do {
            let (sources, decoded, encoder) = try roundTrip(.h264)
            #expect(!encoder.format.configuration.isEmpty)
            #expect(decoded.count == sources.count)
            #expect(decoded.first?.isSync == true)
            let image = try #require(decoded.last?.image as? PixelBuffer)
            #expect(lumaDifference(sources.last!, image) < 6)
            // H.264 carries color in its stream.
            #expect(image.color.primaries == .bt709)
            #expect(image.color.matrix == .bt709)
        } catch VideoCodecError.unsupportedCodec {
            // No H.264 encoder here: nothing to round trip.
        }
    }

    @Test func decodesFFmpegsOtherFormats() throws {
        // MPEG-2 in 4:2:2, which this library has no name for but FFmpeg's.
        let format = try #require(PixelFormat(ffmpegName: "yuv422p"))
        let (width, height) = (64, 48)
        let encoder = try VideoEncoder(settings: VideoEncoder.Settings(
            codec: .mpeg2Video, width: width, height: height, pixelFormat: format, timescale: 30, bitRate: 4_000_000
        ))
        let source = PixelBuffer(width: width, height: height, format: format, color: .bt709)
        source.withMutablePlane(0) { luma in
            for y in 0..<height {
                for x in 0..<width { luma[y * source.planes[0].bytesPerRow + x] = UInt8(16 + x * 2 + y) }
            }
        }
        source.withMutablePlane(1) { $0.initializeMemory(as: UInt8.self, repeating: 128) }
        source.withMutablePlane(2) { $0.initializeMemory(as: UInt8.self, repeating: 128) }
        var coded = try encoder.encode(source, presentationTime: .zero, keyframe: true)
        coded += try encoder.finish()
        let decoder = try VideoDecoder(format: encoder.format)
        var decoded: [SampleBuffer] = []
        for sample in coded { decoded += try decoder.decode(sample) }
        decoded += try decoder.finish()
        let image = try #require(decoded.first?.image as? PixelBuffer)
        #expect(image.format == format)
        #expect(image.planes.map(\.width) == [64, 32, 32] && image.planes.map(\.height) == [48, 48, 48])
        #expect(lumaDifference(source, image) < 6)
        // And to RGB, gray as the source.
        let rgba = try PixelConverter(to: .rgba8).convert(image)
        rgba.withPlane(0) { pixels in
            let offset = 10 * rgba.planes[0].bytesPerRow + 10 * 4
            #expect(abs(Int(pixels[offset]) - Int(pixels[offset + 1])) <= 3 && pixels[offset + 3] == 255)
        }
    }

    @Test func describesFFmpegsPixelFormats() throws {
        #expect(PixelFormat(ffmpegName: "yuv420p") == .i420)
        #expect(PixelFormat(ffmpegName: "nv12") == .nv12)
        #expect(PixelFormat(ffmpegName: "rgba") == .rgba8)
        let full = try #require(PixelFormat(ffmpegName: "yuv444p"))
        #expect(full.name == "yuv444p" && full.isYUV && full.bitsPerComponent == 8)
        #expect(full.planes == Array(repeating: PixelFormat.Plane(bytesPerElement: 1), count: 3))
        let deep = try #require(PixelFormat(ffmpegName: "yuv420p10le"))
        #expect(deep.bitsPerComponent == 10 && deep.componentShift == 0)
        // A new picture's chroma is gray: 512, in the low bits.
        PixelBuffer(width: 2, height: 2, format: deep).withPlane(1) { chroma in
            #expect(chroma.load(as: UInt16.self) == UInt16(512).littleEndian)
        }
        #expect(deep.planes == [
            PixelFormat.Plane(bytesPerElement: 2),
            PixelFormat.Plane(bytesPerElement: 2, horizontalSubsampling: 2, verticalSubsampling: 2),
            PixelFormat.Plane(bytesPerElement: 2, horizontalSubsampling: 2, verticalSubsampling: 2),
        ])
        let planarRGB = try #require(PixelFormat(ffmpegName: "gbrp"))
        #expect(!planarRGB.isYUV && planarRGB.planes.count == 3)
        #expect(PixelFormat(ffmpegName: "rgb24")?.planes == [PixelFormat.Plane(bytesPerElement: 3)])
        #expect(PixelFormat(ffmpegName: "yuyv422")?.planes == [PixelFormat.Plane(bytesPerElement: 2)])
        // Palettes, single bits, hardware surfaces and names FFmpeg doesn't know.
        for name in ["pal8", "monob", "vaapi", "nonsense"] {
            #expect(PixelFormat(ffmpegName: name) == nil, "\(name)")
        }
    }

    @Test func refusesWhatItCantDo() throws {
        #expect(throws: VideoCodecError.unsupportedCodec("zzzz")) {
            try VideoDecoder(format: VideoFormat(codec: "zzzz", width: 16, height: 16))
        }
        let encoder = try VideoEncoder(settings: VideoEncoder.Settings(codec: .mpeg4Video, width: 32, height: 32, timescale: 30))
        #expect(throws: VideoCodecError.mismatchedPicture) {
            try encoder.encode(PixelBuffer(width: 16, height: 16, format: .i420), presentationTime: .zero)
        }
        #expect(throws: VideoCodecError.mismatchedPicture) {
            try encoder.encode(PixelBuffer(width: 32, height: 32, format: .nv12), presentationTime: .zero)
        }
        let decoder = try VideoDecoder(format: encoder.format)
        #expect(throws: VideoCodecError.noData) {
            try decoder.decode(SampleBuffer(content: .empty, format: nil, timing: SampleTiming(presentationTime: .zero)))
        }
        // Finishing before anything, and twice, gives nothing.
        #expect(try decoder.finish().isEmpty)
        #expect(try encoder.finish().isEmpty)
        #expect(try encoder.finish().isEmpty)
    }

    @Test func picturesOutliveTheirDecoder() throws {
        var kept: [SampleBuffer] = []
        do {
            let (_, decoded, _) = try roundTrip(.mpeg4Video, count: 3)
            kept = decoded
        }
        let image = try #require(kept.first?.image as? PixelBuffer)
        // libavcodec's frame is still there.
        #expect(image.withPlane(0) { $0.count } >= 64 * 48)
    }
}
