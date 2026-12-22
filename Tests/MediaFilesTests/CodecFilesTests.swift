import AudioCodec
import Foundation
import MediaCore
import MediaFiles
import PixelBuffers
import Testing
import VideoCodec

/// Writes files in each codec FFmpeg can encode, and reads them back as what
/// they are.
@Suite struct CodecFilesTests {

    /// A codec to try, with what it asks of pictures.
    struct Case: Sendable, CustomTestStringConvertible {
        var codec: CodecType
        /// What the file's track is read as, where that says more.
        var read: CodecType?
        var pixels: String?
        var size = (64, 48)
        var rate: Double = 25
        var container = "mov"
        /// How far a component may be from what it was, on average.
        var error = 12.0

        var testDescription: String { "\(codec) \(pixels ?? "") \(size.1) in \(container)" }
    }

    static let video: [Case] = [
        Case(codec: .cinepak),
        Case(codec: .sorensonVideo, error: 20),
        Case(codec: .animation, pixels: "rgb24", error: 0),
        Case(codec: .animation, pixels: "argb", error: 0),
        Case(codec: .animation, pixels: "rgb555be", error: 8),
        Case(codec: .appleVideo, error: 20),
        Case(codec: .png, pixels: "rgb24", error: 0),
        Case(codec: .png, pixels: "rgba", error: 0),
        Case(codec: .tiff, pixels: "rgb24", error: 0),
        Case(codec: .tiff, pixels: "rgba", error: 0),
        Case(codec: .dv, pixels: "yuv411p", size: (720, 480), rate: 30000.0 / 1001),
        Case(codec: .dv, read: "dv5n", pixels: "yuv422p", size: (720, 480), rate: 30000.0 / 1001),
        Case(codec: .dv, read: "dvcp", pixels: "yuv420p", size: (720, 576)),
        Case(codec: .dv, read: "dv5p", pixels: "yuv422p", size: (720, 576)),
        Case(codec: "dvcp", pixels: "yuv420p", size: (720, 576)),
        Case(codec: .h261, size: (176, 144), container: "avi"),
        Case(codec: .h263, size: (176, 144)),
        Case(codec: .mpeg1Video),
        Case(codec: .mpeg2Video),
        Case(codec: .mpeg2Video, container: "mpegts"),
        Case(codec: .rawVideo, pixels: "rgb24", error: 0),
        Case(codec: .rawVideo, pixels: "argb", error: 0),
        Case(codec: .rawVideo, pixels: "rgb555be", error: 8),
        Case(codec: .uyvy422, pixels: "uyvy422"),
        Case(codec: .yuyv422, pixels: "yuyv422"),
        Case(codec: .componentVideo, pixels: "yuyv422"),
        Case(codec: "I420", pixels: "yuv420p", container: "avi"),
        Case(codec: .v210, pixels: "yuv422p10le"),
        Case(codec: .r210, pixels: "gbrp10le", error: 1),
        Case(codec: .proRes422Proxy, pixels: "yuv422p10le"),
        Case(codec: .proRes422LT, pixels: "yuv422p10le"),
        Case(codec: .proRes422, pixels: "yuv422p10le"),
        Case(codec: .proRes422HQ, pixels: "yuv422p10le"),
        Case(codec: .proRes422HQ, pixels: "yuv422p10le", container: "matroska"),
        Case(codec: .proRes4444, pixels: "yuva444p10le"),
        Case(codec: .proRes4444, pixels: "yuv444p10le"),
        Case(codec: .proRes4444XQ, pixels: "yuva444p10le"),
        Case(codec: .proRes4444, pixels: "yuva444p10le", container: "matroska"),
    ]

    /// Colors that vary slowly, brighter in each, opaque to the left and
    /// half so to the right.
    static func picture(_ index: Int, size: (Int, Int)) -> PixelBuffer {
        let picture = PixelBuffer(width: size.0, height: size.1, format: .rgba8, color: ColorInfo(matrix: .identity, range: .full))
        let row = picture.planes[0].bytesPerRow
        picture.withMutablePlane(0) { bytes in
            for y in 0..<size.1 {
                for x in 0..<size.0 {
                    let color = [60 + 100 * x / size.0 + index * 4, 80 + 80 * y / size.1, 120, x < size.0 / 2 ? 255 : 128]
                    for component in 0..<4 { bytes[y * row + x * 4 + component] = UInt8(color[component]) }
                }
            }
        }
        return picture
    }

    /// How far apart two pictures' components are, on average.
    static func difference(_ a: PixelBuffer, _ b: PixelBuffer, components: Range<Int>) -> Double {
        var sum = 0
        a.withPlane(0) { first in
            b.withPlane(0) { second in
                for y in 0..<a.height {
                    for x in 0..<a.width {
                        for component in components {
                            sum += abs(Int(first[y * a.planes[0].bytesPerRow + x * 4 + component])
                                - Int(second[y * b.planes[0].bytesPerRow + x * 4 + component]))
                        }
                    }
                }
            }
        }
        return Double(sum) / Double(a.width * a.height * components.count)
    }

    @Test(arguments: video) func roundTrips(_ given: Case) throws {
        let format = try #require(given.pixels.flatMap { PixelFormat(ffmpegName: $0) }
            ?? VideoEncoder.pixelFormat(for: given.codec, nearest: PixelFormat(ffmpegName: "rgb24")!))
        let hasAlpha = ["argb", "rgba", "yuva444p10le"].contains(given.pixels)
        let color: ColorInfo = format.isYUV ? ColorInfo(primaries: .bt709, transferFunction: .unspecified, matrix: .smpte170M, range: .video)
            : ColorInfo(matrix: .identity, range: .full)
        let encoder = try VideoEncoder(settings: .init(
            codec: given.codec, width: given.size.0, height: given.size.1, pixelFormat: format, timescale: 30000, color: color,
            bitRate: 20_000_000, frameRate: given.rate
        ))
        let toCodec = try PixelConverter(to: format)
        let writer = try MediaWriter(inMemory: given.container)
        let track = try writer.addTrack(.video(encoder.format), timescale: 30000)
        let times = (0..<5).map { MediaTime(value: Int64((Double($0) * 30000 / given.rate).rounded()), timescale: 30000) }
        var samples: [SampleBuffer] = []
        for (index, time) in times.enumerated() {
            let input = PixelBuffer(width: given.size.0, height: given.size.1, format: format, color: color)
            try toCodec.convert(Self.picture(index, size: given.size), into: input)
            samples += try encoder.encode(input, presentationTime: time)
        }
        samples += try encoder.finish()
        #expect(samples.map(\.presentationTime).sorted() == times)
        for sample in samples { try writer.write(sample, to: track) }
        try writer.finish()

        let reader = try MediaReader(source: .data(writer.data!))
        guard case .video(let video)? = reader.tracks.first?.format else {
            Issue.record("no pictures")
            return
        }
        #expect(video.codec == given.read ?? given.codec)
        #expect(video.codec.name != nil || given.codec == "I420")
        #expect(video.width == given.size.0 && video.height == given.size.1)
        let decoder = try VideoDecoder(format: video)
        var pictures: [SampleBuffer] = []
        while let (_, sample) = try reader.nextSample() { pictures += try decoder.decode(sample) }
        pictures += try decoder.finish()
        #expect(pictures.count == 5)
        let toRGBA = try PixelConverter(to: .rgba8)
        for (index, picture) in pictures.enumerated() {
            let pixels = try toRGBA.convert(try #require(picture.image as? PixelBuffer))
            let difference = Self.difference(pixels, Self.picture(index, size: given.size), components: 0..<3)
            #expect(difference <= given.error, "picture \(index)")
            if hasAlpha {
                #expect(Self.difference(pixels, Self.picture(index, size: given.size), components: 3..<4) <= 2, "alpha of \(index)")
            }
        }
    }

    // MARK: Sound

    @Test(arguments: [
        (.ima4, "mov", 0.05), (.imaWAV, "wav", 0.05), (.microsoftADPCM, "wav", 0.05), (.uLaw, "mov", 0.02), (.aLaw, "mov", 0.02),
        (.uLaw, "wav", 0.02), (.mp2, "mov", 0.05), (.alac, "mov", 0.001),
    ] as [(CodecType, String, Float)]) func roundTripsSound(codec: CodecType, container: String, error: Float) throws {
        let rate = 44100
        let encoder = try AudioEncoder(settings: .init(codec: codec, sampleRate: Double(rate), channelLayout: .stereo))
        let writer = try MediaWriter(inMemory: container)
        let track = try writer.addTrack(.audio(encoder.format), timescale: Int32(rate))
        let wave = { (frame: Int) in 0.5 * sin(Float(frame) * 0.03) }
        let floats = (0..<rate / 2).flatMap { [wave($0), -wave($0)] }
        let pcm = SampleBuffer(
            content: .data(BlockBuffer(bytes: floats.withUnsafeBytes { Array($0) })),
            format: .audio(.linearPCM(sampleRate: Double(rate), channelLayout: .stereo, layout: .float32)),
            timing: SampleTiming(presentationTime: .zero), sampleCount: rate / 2, flags: .sync
        )
        for sample in try encoder.encode(pcm) + encoder.finish() { try writer.write(sample, to: track) }
        try writer.finish()

        let reader = try MediaReader(source: .data(writer.data!))
        guard case .audio(let audio)? = reader.tracks.first?.format else {
            Issue.record("no sound")
            return
        }
        #expect(audio.codec == codec)
        #expect(audio.sampleRate == Double(rate) && audio.channelCount == 2)
        let decoder = try AudioDecoder(format: audio)
        var decoded: [Float] = []
        func add(_ buffers: [SampleBuffer]) {
            for buffer in buffers { buffer.data?.withUnsafeBytes { decoded += $0.bindMemory(to: Float.self) } }
        }
        while let (_, sample) = try reader.nextSample() { add(try decoder.decode(sample)) }
        add(try decoder.finish())
        #expect(decoded.count / 2 >= rate / 2 - 1024)
        // Where the codec's delay left it, from the middle on.
        let best = (0..<2500).map { delay -> Float in
            var worst: Float = 0
            for frame in stride(from: 8000, to: 9000, by: 7) {
                worst = max(worst, abs(decoded[(frame + delay) * 2] - floats[frame * 2]), abs(decoded[(frame + delay) * 2 + 1] - floats[frame * 2 + 1]))
            }
            return worst
        }.min()!
        #expect(best <= error)
    }

    @Test(arguments: PCMLayout.common) func roundTripsLinearPCM(_ layout: PCMLayout) throws {
        let format = AudioFormat.linearPCM(sampleRate: 8000, channelLayout: .mono, layout: layout)
        let writer = try MediaWriter(inMemory: "mov")
        let track = try writer.addTrack(.audio(format), timescale: 8000)
        let bytes = [UInt8](repeating: layout.sampleType == .unsignedInteger ? 128 : 0, count: 800 * layout.bytesPerSample)
        try writer.write(SampleBuffer(
            content: .data(BlockBuffer(bytes: bytes)), format: .audio(format),
            timing: SampleTiming(presentationTime: .zero, duration: MediaTime(value: 800, timescale: 8000)), sampleCount: 800, flags: .sync
        ), to: track)
        try writer.finish()
        let reader = try MediaReader(source: .data(writer.data!))
        guard case .audio(let read)? = reader.tracks.first?.format else {
            Issue.record("no sound")
            return
        }
        #expect(read.codec == .linearPCM && read.pcm == layout)
        let decoder = try AudioDecoder(format: read)
        var frames = 0
        while let (_, sample) = try reader.nextSample() {
            for pcm in try decoder.decode(sample) {
                frames += pcm.sampleCount
                pcm.data?.withUnsafeBytes { #expect($0.bindMemory(to: Float.self).allSatisfy { $0 == 0 }) }
            }
        }
        #expect(frames == 800)
    }

    // MARK: Palettes

    /// QuickTime's Graphics has only pictures of a palette's colors, which
    /// are in the file: written here by hand, in the codec's simplest form,
    /// blocks of one color.
    @Test func readsPalettes() throws {
        var palette = [UInt32](repeating: 0xFF00_0000, count: 256)
        (palette[1], palette[2]) = (0xFFFF_0000, 0xFF20_40C0)
        let format = VideoFormat(codec: .graphics, width: 32, height: 32, bitsPerPixel: 8, palette: palette)
        let writer = try MediaWriter(inMemory: "mov")
        let track = try writer.addTrack(.video(format), timescale: 10)
        for index in 0..<3 {
            // 64 blocks of 4 by 4, 16 at a time.
            let blocks = (0..<4).flatMap { _ -> [UInt8] in [0x6F, UInt8(index % 2 + 1)] }
            try writer.write(SampleBuffer(
                data: BlockBuffer(bytes: [0, 0, 0, UInt8(blocks.count + 4)] + blocks), format: .video(format),
                timing: SampleTiming(presentationTime: MediaTime(value: Int64(index), timescale: 10), duration: MediaTime(value: 1, timescale: 10)),
                flags: .sync
            ), to: track)
        }
        try writer.finish()

        let reader = try MediaReader(source: .data(writer.data!))
        guard case .video(let read)? = reader.tracks.first?.format else {
            Issue.record("no pictures")
            return
        }
        #expect(read.codec == .graphics && read.codec.name == "Graphics")
        #expect(read.bitsPerPixel == 8)
        #expect(read.palette[1] == palette[1] && read.palette[2] == palette[2])
        for start in [0, 2] as [Int64] {
            // From the start, and again with the palette long given.
            try reader.seek(to: MediaTime(value: start, timescale: 10))
            let decoder = try VideoDecoder(format: read)
            var pictures: [SampleBuffer] = []
            while let (_, sample) = try reader.nextSample() { pictures += try decoder.decode(sample) }
            pictures += try decoder.finish()
            #expect(pictures.count == 3 - Int(start))
            for (index, picture) in pictures.enumerated() {
                let pixels = try #require(picture.image as? PixelBuffer)
                #expect(pixels.format == .bgra8)
                #expect(pixels.withPlane(0) { Array($0[4..<8]) } == (index % 2 == 0 ? [0, 0, 0xFF, 0xFF] : [0xC0, 0x40, 0x20, 0xFF]))
            }
        }
    }

    // MARK: Raw DV

    @Test(arguments: [(480, "yuv411p", 30000.0 / 1001, .dv), (576, "yuv420p", 25, "dvcp")] as [(Int, String, Double, CodecType)])
    func rawDVShowsItsTracks(height: Int, pixels: String, rate: Double, codec: CodecType) throws {
        let format = PixelFormat(ffmpegName: pixels)!
        let encoder = try VideoEncoder(settings: .init(codec: .dv, width: 720, height: height, pixelFormat: format, timescale: 30000, frameRate: rate))
        #expect(encoder.format.codec == codec)
        // A raw DV file is its pictures, one after another, and their sound
        // is in them; these have none.
        var bytes: [UInt8] = []
        let picture = PixelBuffer(width: 720, height: height, format: format, color: .bt709)
        var samples: [SampleBuffer] = []
        for index in 0..<5 {
            samples += try encoder.encode(picture, presentationTime: MediaTime(value: Int64((Double(index) * 30000 / rate).rounded()), timescale: 30000))
        }
        for sample in try samples + encoder.finish() { bytes += sample.data!.bytes }
        let reader = try MediaReader(source: .data(BlockBuffer(bytes: bytes), name: "tape.dv"))
        let track = try #require(reader.tracks.first)
        #expect(track.format.codec == codec)
        #expect(track.codedSize?.width == 720 && track.codedSize?.height == height)
        #expect(abs(track.frameRate - rate) < 0.01)
        #expect(abs(reader.duration.seconds - 5 / rate) < 0.01)
        guard case .video(let video) = track.format else { return }
        let decoder = try VideoDecoder(format: video)
        var count = 0
        while let (_, sample) = try reader.nextSample() { count += try decoder.decode(sample).count }
        count += try decoder.finish().count
        #expect(count == 5)
    }

    @Test func rawDVShowsItsSound() throws {
        let encoder = try VideoEncoder(settings: .init(
            codec: .dv, width: 720, height: 576, pixelFormat: .i420, timescale: 25, frameRate: 25
        ))
        let sound = AudioFormat.linearPCM(sampleRate: 48000, channelLayout: .stereo, layout: .int16)
        let writer = try MediaWriter(inMemory: "dv")
        let video = try writer.addTrack(.video(encoder.format), timescale: 25)
        let audio = try writer.addTrack(.audio(sound), timescale: 48000)
        let picture = PixelBuffer(width: 720, height: 576, format: .i420, color: .bt709)
        var pictures: [SampleBuffer] = []
        for index in 0..<5 as Range<Int64> {
            pictures += try encoder.encode(picture, presentationTime: MediaTime(value: index, timescale: 25))
            try writer.write(SampleBuffer(
                content: .data(BlockBuffer(bytes: [UInt8](repeating: 0, count: 1920 * 4))), format: .audio(sound),
                timing: SampleTiming(presentationTime: MediaTime(value: index * 1920, timescale: 48000), duration: MediaTime(value: 1920, timescale: 48000)),
                sampleCount: 1920, flags: .sync
            ), to: audio)
        }
        for sample in try pictures + encoder.finish() { try writer.write(sample, to: video) }
        try writer.finish()
        let reader = try MediaReader(source: .data(writer.data!, name: "tape.dv"))
        #expect(reader.tracks.map(\.format.mediaType) == [.video, .audio])
        #expect(reader.tracks.map(\.format.codec) == ["dvcp", .linearPCM])
    }
}

extension PCMLayout {

    /// Those a QuickTime file has.
    static let common: [PCMLayout] = [
        PCMLayout(sampleType: .unsignedInteger, bitsPerSample: 8),
        PCMLayout(sampleType: .signedInteger, bitsPerSample: 16),
        PCMLayout(sampleType: .signedInteger, bitsPerSample: 16, isBigEndian: true),
        PCMLayout(sampleType: .signedInteger, bitsPerSample: 24, isBigEndian: true),
        PCMLayout(sampleType: .signedInteger, bitsPerSample: 24),
        PCMLayout(sampleType: .signedInteger, bitsPerSample: 32, isBigEndian: true),
        PCMLayout(sampleType: .float, bitsPerSample: 32, isBigEndian: true),
        PCMLayout(sampleType: .float, bitsPerSample: 64, isBigEndian: true),
        PCMLayout(sampleType: .float, bitsPerSample: 32),
    ]
}
