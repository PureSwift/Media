import Foundation
import MediaCore
import MediaFiles
import PixelBuffers
import Testing
import VideoCodec

/// Pictures' files, read as tracks of one picture or more.
@Suite struct StillPictureTests {

    /// A picture's file is what its encoder makes.
    static func file(_ codec: CodecType, shade: UInt8 = 200, size: (Int, Int) = (40, 30)) throws -> BlockBuffer {
        let format = try #require(VideoEncoder.pixelFormat(for: codec, nearest: codec == .jpeg ? .i420 : PixelFormat(ffmpegName: "rgb24")!))
        let encoder = try VideoEncoder(settings: .init(
            codec: codec, width: size.0, height: size.1, pixelFormat: format, timescale: 25, color: ColorInfo(range: .full)
        ))
        let picture = PixelBuffer(width: size.0, height: size.1, format: format, color: ColorInfo(range: .full))
        picture.withMutablePlane(0) { bytes in for index in bytes.indices { bytes[index] = shade } }
        let samples = try encoder.encode(picture, presentationTime: .zero) + encoder.finish()
        try #require(samples.count == 1)
        return try #require(samples[0].data)
    }

    /// GIF pictures by hand, of 2 by 2 in two colors, uncompressed as far as
    /// GIF can be: each `delay` hundredths of a second.
    static func gif(pictures: Int, delay: UInt8) -> BlockBuffer {
        var bytes = Array("GIF89a".utf8) + [2, 0, 2, 0, 0x80, 0, 0, 0xFF, 0, 0, 0, 0, 0xFF]
        for index in 0..<pictures {
            bytes += [0x21, 0xF9, 4, 0, delay, 0, 0, 0, 0x2C, 0, 0, 0, 0, 2, 0, 2, 0, 0, 2]
            // Codes of three bits, low bits first: clear (4), then four
            // pixels, wider codes from the fifth on, and the end (5).
            let pixel = index % 2
            var bits = 0, count = 0, data: [UInt8] = []
            for (code, width) in [(4, 3), (pixel, 3), (pixel, 3), (4, 3), (pixel, 3), (pixel, 3), (5, 3)] {
                bits |= code << count
                count += width
            }
            while count > 0 {
                data.append(UInt8(bits & 0xFF))
                bits >>= 8
                count -= 8
            }
            bytes += [UInt8(data.count)] + data + [0]
        }
        return BlockBuffer(bytes: bytes + [0x3B])
    }

    private func pictures(_ reader: MediaReader) throws -> [SampleBuffer] {
        guard case .video(let format)? = reader.tracks.first?.format else { return [] }
        let decoder = try VideoDecoder(format: format)
        var pictures: [SampleBuffer] = []
        while let (_, sample) = try reader.nextSample() { pictures += try decoder.decode(sample) }
        return pictures + (try decoder.finish())
    }

    @Test(arguments: [.jpeg, .png, .tiff, .bmp] as [CodecType]) func opensAStillPicture(codec: CodecType) throws {
        let data = try Self.file(codec)
        let source = MediaSource.data(data)
        let reader = try MediaReader(source: source)
        #expect(reader.isStill)
        #expect(reader.tracks.count == 1)
        let track = try #require(reader.tracks.first)
        #expect(track.format.codec == codec)
        #expect(track.codedSize?.width == 40 && track.codedSize?.height == 30)
        #expect(track.sampleCount == 1)
        #expect(reader.duration == MediaTime(value: 1, timescale: 25))

        // For as long as asked, from the bytes and from a path.
        let length = MediaTime(value: 7, timescale: 2)
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("StillPictureTests-\(UUID().uuidString).\(codec == .jpeg ? "jpg" : codec.description.trimmingCharacters(in: .whitespaces))").path
        try Data(data.bytes).write(to: URL(fileURLWithPath: path))
        defer { try? FileManager.default.removeItem(atPath: path) }
        for source in [source.showing(for: length), .url(path).showing(for: length)] {
            let reader = try MediaReader(source: source)
            #expect(reader.isStill && reader.duration == length && reader.tracks[0].duration == length)
            #expect(reader.timeline.duration == length)
            for _ in 0..<2 {
                let shown = try pictures(reader)
                #expect(shown.count == 1)
                #expect(shown.first?.presentationTime == .zero && shown.first?.duration == length)
                let pixels = try #require(shown.first?.image as? PixelBuffer)
                #expect(abs(pixels.withPlane(0) { Int($0[5]) } - 200) <= 2)
                // Again, from anywhere.
                try reader.seek(to: MediaTime(value: 3, timescale: 1))
            }
        }
        #expect(source.showing(for: length) != source && source.showing(for: length) == source.showing(for: length))
    }

    @Test func opensGIFs() throws {
        let single = try MediaReader(source: MediaSource.data(Self.gif(pictures: 1, delay: 20)).showing(for: MediaTime(value: 2, timescale: 1)))
        #expect(single.isStill && single.duration.seconds == 2)
        #expect(single.tracks.first?.format.codec == .gif)
        #expect(single.tracks.first?.codedSize?.width == 2)
        let shown = try pictures(single)
        #expect(shown.count == 1)

        // An animation has its own times.
        let animation = try MediaReader(source: MediaSource.data(Self.gif(pictures: 4, delay: 20)).showing(for: MediaTime(value: 2, timescale: 1)))
        #expect(!animation.isStill)
        #expect(abs(animation.duration.seconds - 0.8) < 0.01)
        for _ in 0..<2 {
            let found = try pictures(animation)
            #expect(found.map { Int(($0.presentationTime.seconds * 10).rounded()) } == [0, 2, 4, 6])
            let colors = found.map { ($0.image as? PixelBuffer).map { pixels in pixels.withPlane(0) { Array($0[0..<3]) } } }
            #expect(colors == [[0, 0, 0xFF], [0xFF, 0, 0], [0, 0, 0xFF], [0xFF, 0, 0]])
            try animation.seek(to: .zero)
        }
    }

    @Test func aTrackOfPicturesIsNotAStill() throws {
        // PNG pictures one after another, as cameras pipe them.
        let bytes = try Self.file(.png, shade: 10).bytes + Self.file(.png, shade: 90).bytes
        let reader = try MediaReader(source: .data(BlockBuffer(bytes: bytes)))
        #expect(!reader.isStill)
        #expect(try pictures(reader).count == 2)
    }
}
