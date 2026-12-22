import AudioCodec
import MediaCore
import MediaFiles
import MediaPlayback
import PixelBuffers
import Testing
import VideoCodec

@Suite struct TimelineExporterTests {

    private let rate = TestMovie.soundRate

    private func time(_ frame: Int) -> MediaTime { MediaTime(value: Int64(frame), timescale: rate) }

    /// Writes a timeline, and gives the file as a source, and the exporter.
    private func export(
        _ timeline: MediaTimeline, to container: String = "mov", options: TimelineExporter.Options = .init()
    ) throws -> (source: MediaSource, exporter: TimelineExporter) {
        let writer = try MediaWriter(inMemory: container)
        let exporter = TimelineExporter(timeline, options: options)
        try exporter.write(to: writer)
        #expect(exporter.progress == 1)
        return (.data(try #require(writer.data)), exporter)
    }

    /// A file's pictures: when each shows, and which it is.
    private func pictures(_ source: MediaSource) throws -> [(time: MediaTime, number: Int?)] {
        let reader = try PictureReader(source: source)
        var found: [(MediaTime, Int?)] = []
        var time = MediaTime(value: -1, timescale: 1)
        while let next = try reader.pictureTime(after: time) {
            found.append((next, TestMovie.number(try reader.picture(at: next))))
            time = next
        }
        return found
    }

    private func samples(_ source: MediaSource) throws -> [[UInt8]] {
        let reader = try MediaReader(source: source)
        var samples: [[UInt8]] = []
        while let (_, sample) = try reader.nextSample() { samples.append(sample.data?.bytes ?? []) }
        return samples
    }

    @Test func passesThroughFromKeyframeToKeyframe() throws {
        let movie = try TestMovie(count: 20)
        var timeline = try movie.timeline()
        timeline.delete(.frames(5..<10))
        timeline.delete(.frames(13..<15))
        let (source, exporter) = try export(timeline)
        #expect(exporter.passedThrough == Set(timeline.tracks.map(\.id)))
        let found = try pictures(source)
        #expect(found.map(\.number) == [0, 1, 2, 3, 4] + Array(10..<18))
        #expect(found.map(\.time) == (0..<13).map { .frame($0) })
        // The same bytes.
        let original = try samples(movie.source)
        #expect(try samples(source) == Array(original[0..<5] + original[10..<18]))
        #expect(abs(try MediaReader(source: source).duration.seconds - timeline.duration.seconds) < 0.000_01)
    }

    @Test func encodesFromBetweenKeyframes() throws {
        let movie = try TestMovie(count: 20)
        var timeline = try movie.timeline()
        timeline.delete(.frames(3..<7))
        let (source, exporter) = try export(timeline)
        #expect(exporter.passedThrough.isEmpty)
        let found = try pictures(source)
        #expect(found.map(\.number) == [0, 1, 2] + Array(7..<20))
        #expect(found.map(\.time) == (0..<16).map { .frame($0) })
        #expect(throws: MediaFilesError.self) { try self.export(timeline, options: .init(passthrough: .required)) }
    }

    @Test func reorderedPicturesPassThroughWhereNoneIsNeeded() throws {
        try whereThereIsAnEncoder {
            let movie = try TestMovie(count: 24, codec: .h264, interval: 8, reorders: true)
            // Wherever it's cut, it has the pictures asked for.
            for end in 9..<16 as Range<Int64> {
                for start in [0, 3, 8] as [Int64] {
                    var timeline = MediaTimeline()
                    timeline.insert(.frames(start..<end), of: try movie.timeline(), at: .zero)
                    timeline.insert(.frames(8..<12), of: try movie.timeline(), at: timeline.duration)
                    let (source, _) = try export(timeline)
                    let found = try pictures(source)
                    #expect(found.map(\.number) == (start..<end).map(Int.init) + [8, 9, 10, 11], "\(start) to \(end)")
                    #expect(found.map(\.time) == (0..<end - start + 4).map { .frame($0) }, "\(start) to \(end)")
                }
            }
            // The whole of it is written as it was.
            #expect(try export(movie.timeline()).exporter.passedThrough.count == 1)
        }
    }

    /// Over containers that keep when pictures are decoded, and one that
    /// doesn't, and ranges longer than are looked at in one go.
    @Test(arguments: ["mov", "mp4", "matroska"])
    func aLongRangePassesThrough(container: String) throws {
        try whereThereIsAnEncoder {
            // Eight seconds, in shades that repeat.
            let movie = try TestMovie(times: (0..<240).map { .frame($0) }, codec: .h264, interval: 30, reorders: true, container: container)
            var timeline = try movie.timeline()
            timeline.delete(.frames(0..<30))
            timeline.append(try movie.timeline())
            let (source, exporter) = try export(timeline, to: container)
            #expect(exporter.passedThrough.count == 1)
            let found = try pictures(source)
            #expect(found.map(\.number) == (Array(30..<240) + Array(0..<240)).map { $0 % 35 })
            for (index, picture) in found.enumerated() { #expect(abs(picture.time.seconds - Double(index) / 30) < 0.002) }
        }
    }

    @Test func emptyTimeIsBlack() throws {
        let movie = try TestMovie(count: 5)
        var timeline = try movie.timeline()
        timeline.insertEmpty(at: .frame(2), duration: .frame(3))
        let (source, exporter) = try export(timeline)
        #expect(exporter.passedThrough.isEmpty)
        let found = try pictures(source)
        #expect(found.map(\.number) == [0, 1, -1, 2, 3, 4])
        #expect(found.map(\.time) == [0, 1, 2, 5, 6, 7].map { .frame($0) })
    }

    @Test func aLateStartPassesThrough() throws {
        let movie = try TestMovie(count: 5)
        var timeline = try movie.timeline()
        timeline.insertEmpty(at: .zero, duration: .frame(6))
        let (source, exporter) = try export(timeline)
        #expect(exporter.passedThrough.count == 1)
        #expect(try pictures(source).map(\.time) == (6..<11).map { .frame($0) })
    }

    @Test func encodesAVaryingRateAndScaledSegments() throws {
        let times = [0, 100, 110, 200, 900, 910, 1500].map { MediaTime(value: $0, timescale: 1000) }
        let movie = try TestMovie(times: times)
        var timeline = try movie.timeline()
        timeline.scale(MediaTimeRange(start: .zero, duration: timeline.duration), to: timeline.duration + timeline.duration)
        let found = try pictures(export(timeline).source)
        #expect(found.map(\.number) == Array(0..<7))
        #expect(found.map(\.time) == times.map { $0 + $0 })
    }

    @Test func joinsSourcesOfTwoSizes() throws {
        let small = try TestMovie(count: 5), large = try TestMovie(count: 5, size: (64, 48), firstShade: 10)
        var timeline = try small.timeline()
        timeline.append(try large.timeline())
        let (source, exporter) = try export(timeline)
        #expect(exporter.passedThrough.isEmpty)
        #expect(try pictures(source).map(\.number) == [0, 1, 2, 3, 4, 10, 11, 12, 13, 14])
        #expect(try #require(try MediaReader(source: source).tracks.first?.codedSize) == (32, 32))
        let wide = try export(timeline, options: .init(width: 65, height: 48)).source
        #expect(try #require(try MediaReader(source: wide).tracks.first?.codedSize) == (64, 48))
        // Two files of the same format are joined as they are.
        var same = try small.timeline()
        same.append(try TestMovie(count: 5).timeline())
        #expect(try export(same).exporter.passedThrough.count == 1)
    }

    @Test func soundIsKeptToTheFrame() throws {
        let movie = try TestMovie(count: 30, soundFrames: 8000)
        var timeline = try movie.timeline()
        let whole = try export(timeline)
        #expect(whole.exporter.passedThrough.count == 2)
        timeline.delete(MediaTimeRange(start: time(1001), end: time(2003)))
        let (source, _) = try export(timeline)
        let read = try MediaReader(source: source)
        #expect(read.tracks.map(\.format.mediaType) == [.video, .audio])
        // PCM again, in as many bits.
        guard case .audio(let format) = read.tracks[1].format else { return }
        #expect(format.pcm == .int16)
        let reader = try TimelineReader(read.timeline)
        #expect(try TestMovie.numbers(reader.sound(from: .zero, frameCount: 10000)) == Array(1...1001) + Array(2004...8000))
    }

    @Test(arguments: ["mov", "matroska"])
    func encodesSound(container: String) throws {
        let movie = try TestMovie(times: [], soundFrames: 16000)
        let (source, _) = try export(movie.timeline(), to: container, options: .init(passthrough: .never, audioCodec: .aac))
        let track = try #require(try MediaReader(source: source).tracks.first)
        #expect(track.format.codec == .aac)
        // A packet more, at most, where the container can't say it's cut.
        let length = try MediaReader(source: source).duration.seconds
        #expect(length >= 1.999 && length < 2.13)
        let reader = try TimelineReader(MediaReader(source: source).timeline)
        let read = try TestMovie.numbers(reader.sound(from: .zero, frameCount: 16000))
        // The ramp is where it was, as near as AAC has it.
        for frame in stride(from: 4000, to: 14000, by: 500) { #expect(abs(read[frame] - frame) < 600, "\(frame)") }
        // Encoded, whole, it passes through.
        #expect(try export(MediaReader(source: source).timeline, to: container).exporter.passedThrough.count == 1)
    }

    @Test func volumeIsInTheSoundEncoded() throws {
        let movie = try TestMovie(times: [], soundFrames: 800)
        var timeline = try movie.timeline()
        timeline[track: timeline.tracks[0].id]!.volume = 0.5
        let reader = try TimelineReader(MediaReader(source: export(timeline).source).timeline)
        let read = try TestMovie.numbers(reader.sound(from: .zero, frameCount: 800))
        #expect(read.count == 800 && abs(read[799] - 400) <= 1)
    }

    @Test func tracksKeepWhatTheyAre() throws {
        let movie = try TestMovie(count: 5, soundFrames: 1000)
        var timeline = try movie.timeline()
        let ids = timeline.tracks.map(\.id)
        timeline[track: ids[0]]!.displayMatrix = DisplayMatrix(a: 0, b: 1, c: -1, d: 0, x: 32)
        timeline[track: ids[1]]!.language = "jpn"
        timeline.addTrack(.video)
        let writer = try MediaWriter(inMemory: "mp4")
        try writer.setTags([MediaTag(key: "title", value: .text("Cut"))])
        let exporter = TimelineExporter(timeline)
        #expect(exporter.progress == 0)
        #expect(try exporter.addTracks(to: writer) == [ids[0]: 0, ids[1]: 1])
        var steps = 0, progress = 0.0
        while try exporter.writeNext() {
            steps += 1
            #expect(exporter.progress >= progress)
            progress = exporter.progress
        }
        #expect(steps > 5 && progress == 1)
        try writer.finish()
        let reader = try MediaReader(source: .data(try #require(writer.data)))
        #expect(reader.tracks[0].displayMatrix == timeline.tracks[0].displayMatrix)
        #expect(reader.tracks[1].language == "jpn")
        #expect(reader.tags.contains { $0.name == "title" && $0.text == "Cut" })
    }

    /// Text is moved, and cut, with what it goes with.
    @Test func textIsMovedToItsTime() throws {
        let writer = try MediaWriter(inMemory: "mov")
        let track = try writer.addTrack(.other(.text, "tx3g"), timescale: 1000)
        for (index, text) in ["one", "two", "six"].enumerated() {
            try writer.write(SampleBuffer(
                data: BlockBuffer(bytes: [0, 3] + Array(text.utf8)), format: nil,
                timing: SampleTiming(presentationTime: MediaTime(value: Int64(index), timescale: 1), duration: MediaTime(value: 1, timescale: 1)),
                flags: .sync
            ), to: track)
        }
        try writer.finish()
        var timeline = try MediaReader(source: .data(try #require(writer.data))).timeline
        #expect(timeline.tracks.map(\.mediaType) == [.text])
        timeline.delete(MediaTimeRange(start: MediaTime(value: 1, timescale: 2), duration: MediaTime(value: 1, timescale: 1)))
        timeline.scale(.everything, to: MediaTime(value: 1, timescale: 1))
        let (source, exporter) = try export(timeline, options: .init(passthrough: .never))
        #expect(exporter.passedThrough.count == 1 && exporter.leftOut.isEmpty)
        let reader = try MediaReader(source: source)
        var found: [(MediaTime, String)] = []
        while let (_, sample) = try reader.nextSample() {
            // Without what the muxer puts in gaps.
            guard let bytes = sample.data?.bytes, bytes.count > 2 else { continue }
            found.append((sample.presentationTime, String(decoding: bytes[2...], as: UTF8.self)))
        }
        #expect(found.map(\.1) == ["one", "two", "six"])
        #expect(found.map(\.0) == [0, 1, 2].map { MediaTime(value: $0, timescale: 4) })
    }

    @Test(arguments: [.proRes422, .proRes4444, .png, .tiff, .animation, .mpeg2Video] as [CodecType])
    func encodesInThePixelsACodecTakes(codec: CodecType) throws {
        let timeline = try TestMovie(count: 5).timeline()
        let (source, _) = try export(timeline, options: .init(passthrough: .never, videoCodec: codec))
        let track = try #require(try MediaReader(source: source).tracks.first)
        #expect(track.format.codec == codec)
        #expect(abs(track.frameRate - 30) < 0.5)
        #expect(try pictures(source).map(\.number) == Array(0..<5))
    }

    /// RGB keeps its colors when it's encoded as YUV, whatever the file says
    /// they are.
    @Test(arguments: [.bt709, .smpte170M, .unspecified, .identity] as [MatrixCoefficients], [ColorRange.video, .full])
    func rgbKeepsItsColors(matrix: MatrixCoefficients, range: ColorRange) throws {
        let format = PixelFormat(ffmpegName: "rgb24")!, color = ColorInfo(primaries: .bt709, transferFunction: .bt709, matrix: matrix, range: range)
        for codec in [CodecType.animation, .png] {
            let encoder = try VideoEncoder(settings: .init(codec: codec, width: 64, height: 48, pixelFormat: format, timescale: 1, color: color))
            let picture = PixelBuffer(width: 64, height: 48, format: format, color: color)
            picture.withMutablePlane(0) { bytes in for index in bytes.indices { bytes[index] = [20, 200, 40][index % picture.planes[0].bytesPerRow % 3] } }
            let writer = try MediaWriter(inMemory: "mov"), track = try writer.addTrack(.video(encoder.format), timescale: 600)
            for var sample in try encoder.encode(picture, presentationTime: .zero) + encoder.finish() {
                sample.timing.duration = MediaTime(value: 1, timescale: 1)
                try writer.write(sample, to: track)
            }
            try writer.finish()
            let timeline = try MediaReader(source: .data(try #require(writer.data))).timeline
            let (source, _) = try export(timeline, options: .init(passthrough: .never, videoCodec: .mpeg4Video, videoBitRate: 1_000_000))
            let shown = try #require(try PictureReader(source: source).picture(at: .zero)?.image as? PixelBuffer)
            let found = try PixelConverter(to: .rgba8).convert(shown).withPlane(0) { plane in (0..<3).map { Int(plane[64 * 4 + 40 + $0]) } }
            #expect(zip(found, [20, 200, 40]).allSatisfy { abs($0 - $1) < 10 }, "\(codec): \(found)")
        }
    }

    @Test func theEncoderIsToldTheFrameRate() throws {
        try whereThereIsAnEncoder {
            let timeline = try TestMovie(count: 5, size: (640, 480)).timeline()
            do {
                let (source, _) = try export(timeline, options: .init(passthrough: .never, videoCodec: .h264))
                guard case .video(let video)? = try MediaReader(source: source).tracks.first?.format else { return }
                // The level, times ten, as an `avcC` has it: that of this
                // size at 30 pictures a second, not at the timescale's.
                #expect(video.configuration.count > 3 && video.configuration[3] == 30)
            } catch let error as VideoCodecError {
                // An encoder on hardware may be busy, or not there.
                guard case .codec = error else { throw error }
            }
        }
    }

    @Test func aStillPictureLastsAsLongAsItsSourceSays() throws {
        let encoder = try VideoEncoder(settings: .init(
            codec: .png, width: 32, height: 32, pixelFormat: PixelFormat(ffmpegName: "rgb24")!, timescale: 1, color: ColorInfo(range: .full)
        ))
        let picture = PixelBuffer(width: 32, height: 32, format: PixelFormat(ffmpegName: "rgb24")!, color: ColorInfo(range: .full))
        let data = try #require(try (encoder.encode(picture, presentationTime: .zero) + encoder.finish()).first?.data)
        let timeline = try MediaReader(source: MediaSource.data(data).showing(for: .frame(45))).timeline
        #expect(timeline.duration == .frame(45))
        let (source, _) = try export(timeline)
        #expect(abs(try MediaReader(source: source).duration.seconds - 1.5) < 0.001)
        // It plays for as long too, either way.
        let clock = ManualClock()
        let player = try Player(source: MediaSource.data(data).showing(for: .frame(45)), clock: clock)
        player.play()
        clock.now = .frame(44)
        #expect(try player.update() != nil && player.state == .playing)
        clock.now = .frame(46)
        #expect(try player.update() != nil && player.state == .ended)
        try player.setRate(-1)
        player.play()
        clock.now = .frame(60)
        #expect(try player.update() != nil && player.state == .playing)
    }

    @Test func nothingMakesNothing() throws {
        let writer = try MediaWriter(inMemory: "mov")
        let exporter = TimelineExporter(MediaTimeline())
        #expect(try exporter.addTracks(to: writer).isEmpty)
        #expect(try !exporter.writeNext())
        #expect(exporter.progress == 1)
    }
}
