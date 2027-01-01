import Foundation
import MediaCore
import MediaFiles
import PixelBuffers
import Testing
import VideoCodec
@testable import MovieFile

/// Movies libavformat writes, read here, and those written here, read by it.
@Suite struct FFmpegMovieTests {

    /// A second of pictures at 10 a second, and in a QuickTime file, of
    /// 16-bit sound.
    private func movie(_ container: String) throws -> Data {
        let writer = try MediaWriter(inMemory: container)
        let encoder = try VideoEncoder(settings: .init(codec: .mpeg4Video, width: 64, height: 48, timescale: 600, keyframeInterval: 5))
        var pictures: [SampleBuffer] = []
        for index in 0 ..< 10 {
            let picture = PixelBuffer(width: 64, height: 48, format: .i420, color: .bt709)
            for plane in 0 ..< 3 {
                picture.withMutablePlane(plane) { for offset in $0.indices { $0[offset] = UInt8(truncatingIfNeeded: offset * index) } }
            }
            pictures += try encoder.encode(picture, presentationTime: MediaTime(value: Int64(index * 60), timescale: 600))
        }
        pictures += try encoder.finish()
        let video = try writer.addTrack(.video(encoder.format), timescale: 600)
        guard container == "mov" else {
            for picture in pictures { try writer.write(picture, to: video) }
            try writer.finish()
            return Data(try #require(writer.data).withUnsafeBytes { Array($0) })
        }
        let format = AudioFormat.linearPCM(sampleRate: 8000, channelLayout: .mono, layout: .int16)
        let sound = try writer.addTrack(.audio(format), timescale: 8000)
        for (index, picture) in pictures.enumerated() {
            try writer.write(picture, to: video)
            let pcm = (0 ..< 1600).map { UInt8(truncatingIfNeeded: $0 &* 31 &+ index) }
            try writer.write(SampleBuffer(
                content: .data(BlockBuffer(bytes: pcm)), format: .audio(format),
                timing: SampleTiming(
                    presentationTime: MediaTime(value: Int64(index * 800), timescale: 8000), duration: MediaTime(value: 800, timescale: 8000)),
                sampleCount: 800, flags: .sync), to: sound)
        }
        try writer.finish()
        return Data(try #require(writer.data).withUnsafeBytes { Array($0) })
    }

    private struct Sample: Equatable {
        var time: MediaTime
        var isSync: Bool
        var bytes: [UInt8]
    }

    /// Each track's samples as libavformat reads them, sound joined, as how
    /// much of it is read at once isn't the file's to say.
    private func samples(of file: Data) throws -> [Int: [Sample]] {
        let reader = try MediaReader(source: .data(BlockBuffer(bytes: Array(file))))
        var samples: [Int: [Sample]] = [:]
        while let (track, sample) = try reader.nextSample() {
            let bytes = try #require(sample.data).withUnsafeBytes { Array($0) }
            if case .audio? = sample.format, samples[track] != nil {
                samples[track]![0].bytes += bytes
            } else {
                samples[track, default: []].append(Sample(time: sample.presentationTime, isSync: sample.isSync, bytes: bytes))
            }
        }
        return samples
    }

    @Test(arguments: ["mov", "mp4"]) func itsMoviesAreRead(container: String) throws {
        let file = try movie(container)
        let movie = try MovieDescription(bytes: file)
        #expect(movie.tracks.map(\.media.type) == (container == "mov" ? ["vide", "soun"] : ["vide"]))
        let video = movie.tracks[0]
        #expect(video.header.width == 64 && video.header.height == 48 && video.isEnabled)
        let description = try #require(video.media.descriptions.first)
        #expect(description.format == "mp4v" && description.video?.width == 64 && description.video?.height == 48)
        #expect(video.media.samples.sampleCount == 10)

        // Every picture is where the table says, and when.
        let pictures = try #require(samples(of: file)[0])
        for (index, picture) in pictures.enumerated() {
            let (offset, size, _) = try #require(try video.media.samples.location(ofSample: index + 1))
            #expect(Array(file[Int(offset) ..< Int(offset) + Int(size)]) == picture.bytes)
            #expect(video.media.samples.isSync(sample: index + 1) == picture.isSync)
            let time = try #require(video.media.samples.decodeTime(ofSample: index + 1)).time
            #expect(MediaTime(value: Int64(time), timescale: Int32(video.media.header.timeScale)) == picture.time)
        }
    }

    @Test(arguments: ["mov", "mp4"]) func itReadsWhatIsFlattened(container: String) throws {
        let file = try movie(container)
        let movie = try MovieDescription(bytes: file)
        let flattened = Data(try movie.flattened(from: file))
        #expect(try Atom.headers(in: flattened).map(\.type) == ["moov", "mdat"])
        let expected = try samples(of: file)
        #expect(expected[0]?.count == 10 && (container == "mp4" || expected[1]?[0].bytes.count == 16000))
        #expect(try samples(of: flattened) == expected)
        // What's in it is in the order it was.
        func order(_ movie: MovieDescription) -> [Int] {
            movie.tracks.enumerated().flatMap { track in track.element.media.samples.chunkOffsets.map { ($0, track.offset) } }
                .sorted { $0.0 < $1.0 }.map(\.1)
        }
        #expect(order(try MovieDescription(bytes: flattened)) == order(movie))
    }

    @Test func itReadsWhatIsChanged() throws {
        let file = try movie("mov")
        var movie = try MovieDescription(bytes: file)
        movie.tracks.remove(at: 1)
        movie.userData = [Atom(.movieText("nam"), texts: [MovieText(bytes: Data("Cafe".utf8))])]
        let flattened = try movie.flattened(from: file)
        let reader = try MediaReader(source: .data(BlockBuffer(bytes: flattened)))
        #expect(reader.tracks.count == 1)
        #expect(reader.tags.contains { $0.value == .text("Cafe") })
        #expect(try samples(of: Data(flattened)) == [0: #require(samples(of: file)[0])])
        #expect(flattened.count < file.count)
    }
}
