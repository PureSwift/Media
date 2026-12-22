import AudioCodec
import MediaCore
import MediaFiles
import PixelBuffers
import VideoCodec

/// Movies in memory whose pictures and sound say where in them they're from.
struct TestMovie {

    static let soundRate: Int32 = 8000

    let source: MediaSource

    let data: BlockBuffer

    /// Pictures at `times`, each a shade that is its number, of 35
    /// that repeat, with a keyframe every `interval`, and PCM whose frames
    /// count up, for `soundFrames`.
    init(
        times: [MediaTime], codec: CodecType = .mpeg4Video, interval: Int = 5, reorders: Bool = false, size: (Int, Int) = (32, 32),
        firstShade: Int = 0, soundFrames: Int = 0, container: String = "mov"
    ) throws {
        let writer = try MediaWriter(inMemory: container)
        var pictures: [SampleBuffer] = []
        var video = 0
        if let scale = times.first?.timescale {
            let encoder = try VideoEncoder(settings: .init(
                codec: codec, width: size.0, height: size.1, timescale: scale, bitRate: 4_000_000, keyframeInterval: interval, allowsReordering: reorders
            ))
            for (index, time) in times.enumerated() {
                pictures += try encoder.encode(TestMovie.picture(firstShade + index, size: size), presentationTime: time, keyframe: index % interval == 0)
            }
            pictures += try encoder.finish()
            // Each lasts until the next, as the encoder doesn't know, and the last a
            // thirtieth of a second.
            for index in pictures.indices {
                let time = pictures[index].presentationTime
                let next = times.first { $0 > time }
                pictures[index].timing.duration = next.map { $0 - time } ?? MediaTime(value: max(Int64(scale) / 30, 1), timescale: scale)
            }
            video = try writer.addTrack(.video(encoder.format), timescale: scale)
        }
        if soundFrames > 0 {
            let format = AudioFormat.linearPCM(sampleRate: Double(TestMovie.soundRate), channelLayout: .mono, layout: .int16)
            let audio = try writer.addTrack(.audio(format), timescale: TestMovie.soundRate)
            for start in stride(from: 0, to: soundFrames, by: 400) {
                let count = min(400, soundFrames - start)
                let bytes = (start..<start + count).flatMap { frame -> [UInt8] in
                    let value = UInt16(frame + 1)
                    return [UInt8(value & 0xFF), UInt8(value >> 8)]
                }
                try writer.write(SampleBuffer(
                    content: .data(BlockBuffer(bytes: bytes)), format: .audio(format),
                    timing: SampleTiming(presentationTime: MediaTime(value: Int64(start), timescale: TestMovie.soundRate),
                                         duration: MediaTime(value: Int64(count), timescale: TestMovie.soundRate)),
                    sampleCount: count, flags: .sync
                ), to: audio)
            }
        }
        for picture in pictures { try writer.write(picture, to: video) }
        try writer.finish()
        data = writer.data!
        source = .data(data)
    }

    /// `count` pictures at 30 a second.
    init(
        count: Int, codec: CodecType = .mpeg4Video, interval: Int = 5, reorders: Bool = false, size: (Int, Int) = (32, 32),
        firstShade: Int = 0, soundFrames: Int = 0, container: String = "mov"
    ) throws {
        try self.init(times: (0..<count).map { MediaTime(value: Int64($0), timescale: 30) }, codec: codec, interval: interval, reorders: reorders,
                      size: size, firstShade: firstShade, soundFrames: soundFrames, container: container)
    }

    /// A pattern that stays, but for the lower right quarter, which is a
    /// shade: most of it is as in the picture before, as in most video.
    static func picture(_ shade: Int, size: (Int, Int)) -> PixelBuffer {
        let picture = PixelBuffer(width: size.0, height: size.1, format: .i420, color: .bt709)
        for plane in 0..<3 {
            let row = picture.planes[plane].bytesPerRow
            picture.withMutablePlane(plane) { bytes in
                for index in bytes.indices {
                    let (x, y) = (index % row, index / row)
                    let isShade = x >= size.0 / 2 && y >= size.1 / 2
                    bytes[index] = plane > 0 ? 128 : isShade ? UInt8(30 + shade % 35 * 6) : UInt8(60 + (x * 5 + y * 3) % 90)
                }
            }
        }
        return picture
    }

    /// Which picture one is, by its shade; -1 for black, and nil for none.
    static func number(_ picture: SampleBuffer?) -> Int? {
        guard var pixels = picture?.image as? PixelBuffer else { return nil }
        if pixels.format != .i420 {
            // As it was written, whatever codec it's been in.
            let color = ColorInfo.bt709
            let shown = PixelBuffer(width: pixels.width, height: pixels.height, format: .i420, color: color)
            guard let converter = try? PixelConverter(to: .i420), (try? converter.convert(pixels, into: shown)) != nil else { return nil }
            pixels = shown
        }
        let luma = pixels.withPlane(0) { Int($0[pixels.planes[0].bytesPerRow * (pixels.height * 3 / 4) + pixels.width * 3 / 4]) }
        return luma < 24 ? -1 : Int((Double(luma - 30) / 6).rounded())
    }

    /// Sound's frames, as the numbers they were written as.
    static func numbers(_ sound: SampleBuffer?) -> [Int] {
        sound?.data?.withUnsafeBytes { bytes in bytes.bindMemory(to: Float.self).map { Int(($0 * 32768).rounded()) } } ?? []
    }

    /// The movie as a timeline.
    func timeline() throws -> MediaTimeline {
        try MediaReader(source: source).timeline
    }
}

extension MediaTime {

    /// A picture's time at 30 a second.
    static func frame(_ value: Int64) -> MediaTime { MediaTime(value: value, timescale: 30) }
}

extension MediaTimeRange {

    /// Pictures' times at 30 a second.
    static func frames(_ range: Range<Int64>) -> MediaTimeRange {
        MediaTimeRange(start: .frame(range.lowerBound), duration: .frame(range.upperBound - range.lowerBound))
    }
}

/// Runs `body`, unless there's no encoder for its codec here.
func whereThereIsAnEncoder(_ body: () throws -> Void) throws {
    do { try body() } catch VideoCodecError.unsupportedCodec {}
}
