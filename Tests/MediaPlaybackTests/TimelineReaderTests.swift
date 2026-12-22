import MediaCore
import MediaFiles
import MediaPlayback
import Testing

@Suite struct TimelineReaderTests {

    /// Each change of picture in a timeline: when, and to which.
    private func pictures(_ reader: TimelineReader) throws -> [(MediaTime, Int?)] {
        var found = [(MediaTime.zero, try TestMovie.number(reader.picture(at: .zero)))]
        while let next = try reader.pictureTime(after: found.last!.0) {
            let picture = try reader.picture(at: next)
            if let picture { #expect(picture.presentationTime == next) }
            found.append((next, TestMovie.number(picture)))
        }
        return found
    }

    @Test func aSegmentStartsBetweenKeyframes() throws {
        let movie = try TestMovie(count: 20)
        var timeline = MediaTimeline()
        // Keyframes are at 0, 5, 10 and 15.
        timeline.insert(.frames(7..<9), of: try movie.timeline(), at: .zero)
        timeline.insert(.frames(3..<6), of: try movie.timeline(), at: .frame(2))
        timeline.insert(.frames(18..<20), of: try movie.timeline(), at: .frame(1))
        let reader = try TimelineReader(timeline)
        let found = try pictures(reader)
        #expect(found.map(\.1) == [7, 18, 19, 8, 3, 4, 5])
        #expect(found.map(\.0) == (0..<7).map { .frame($0) })
        // And in any order.
        for index in [6, 0, 3, 5, 1, 4, 2] { #expect(try TestMovie.number(reader.picture(at: found[index].0)) == found[index].1) }
        #expect(try reader.picture(at: timeline.duration) == nil)
        // Back, a picture at a time.
        var time = timeline.duration, back: [MediaTime] = []
        while let before = try reader.pictureTime(before: time) {
            back.append(before)
            time = before
        }
        #expect(back == found.map(\.0).reversed())
    }

    @Test func aCutInsideAPictureShowsPartOfIt() throws {
        let movie = try TestMovie(count: 10)
        var timeline = try movie.timeline()
        // From halfway through picture 2 to a quarter through picture 6.
        timeline.delete(MediaTimeRange(start: MediaTime(value: 5, timescale: 60), end: MediaTime(value: 25, timescale: 120)))
        let reader = try TimelineReader(timeline)
        let found = try pictures(reader)
        #expect(found.map(\.1) == [0, 1, 2, 6, 7, 8, 9])
        #expect(found[3].0 == MediaTime(value: 5, timescale: 60))
        #expect(try reader.picture(at: .frame(2))?.duration == MediaTime(value: 1, timescale: 60))
        #expect(try reader.picture(at: found[3].0)?.duration == MediaTime(value: 3, timescale: 120))
    }

    @Test func emptyTimeHasNoPicture() throws {
        let movie = try TestMovie(count: 4)
        var timeline = try movie.timeline()
        timeline.insertEmpty(at: .frame(2), duration: .frame(3))
        let found = try pictures(TimelineReader(timeline))
        #expect(found.map(\.1) == [0, 1, nil, 2, 3])
        #expect(found.map(\.0) == [0, 1, 2, 5, 6].map { .frame($0) })
        let nothing = try TimelineReader(MediaTimeline())
        #expect(try nothing.picture(at: .zero) == nil && nothing.pictureTime(after: .zero) == nil)
        #expect(try nothing.sound(from: .zero, frameCount: 100) == nil && nothing.audioFormat == nil)
    }

    @Test func scaledSegmentsStepExactly() throws {
        let movie = try TestMovie(count: 10)
        var timeline = try movie.timeline()
        // Ninths of a second in an odd scale no MediaTime can hold, with
        // the times the source has.
        timeline.scale(.frames(0..<10), to: MediaTime(value: 2_000_000_011, timescale: 2_147_483_647))
        timeline.scale(MediaTimeRange(start: .zero, duration: timeline.duration), to: MediaTime(value: 1_000_000_007, timescale: 2_147_483_629))
        let reader = try TimelineReader(timeline)
        let found = try pictures(reader)
        #expect(found.map(\.1) == Array(0..<10))
        #expect(found.contains { $0.0.hasBeenRounded })
        var time = timeline.duration, count = 0
        while let before = try reader.pictureTime(before: time) {
            #expect(before < time)
            (time, count) = (before, count + 1)
        }
        #expect(count == 10)
    }

    @Test func aHeldPictureStays() throws {
        let movie = try TestMovie(count: 10)
        var timeline = MediaTimeline()
        let id = timeline.addTrack(.video)
        timeline[track: id]!.append(movie.source, track: 0, range: .frames(7..<7), duration: MediaTime(value: 2, timescale: 1))
        timeline[track: id]!.append(movie.source, track: 0, range: .frames(1..<2))
        let found = try pictures(TimelineReader(timeline))
        #expect(found.map(\.1) == [7, 1] && found[1].0 == MediaTime(value: 2, timescale: 1))
    }

    @Test func aTrackBehindShowsWhereTheFirstIsEmpty() throws {
        let front = try TestMovie(count: 2), back = try TestMovie(count: 6, firstShade: 20)
        var timeline = MediaTimeline()
        let first = timeline.addTrack(.video), second = timeline.addTrack(.video)
        timeline[track: first]!.append(front.source, track: 0, range: .frames(0..<2))
        timeline[track: second]!.append(back.source, track: 0, range: .frames(0..<4))
        var reader = try TimelineReader(timeline)
        #expect(try pictures(reader).map(\.1) == [0, 1, 22, 23])
        #expect(try TestMovie.number(reader.picture(at: .zero, track: second)) == 20)
        timeline[track: first]!.isEnabled = false
        reader = try TimelineReader(timeline)
        #expect(try pictures(reader).map(\.1) == [20, 21, 22, 23])
        #expect(try TestMovie.number(reader.picture(at: .zero, track: first)) == 0)
        #expect(try reader.picture(at: .zero, track: 99) == nil)
    }

    // MARK: Sound

    private let rate = TestMovie.soundRate

    private func time(_ frame: Int) -> MediaTime { MediaTime(value: Int64(frame), timescale: rate) }

    /// The sound of a timeline read `chunk` frames at a time.
    private func sound(_ reader: TimelineReader, chunk: Int, track: Int? = nil) throws -> [Int] {
        var read: [Int] = []
        while let next = try reader.sound(from: time(read.count), frameCount: chunk, track: track) {
            #expect(next.presentationTime == time(read.count) && next.sampleCount == TestMovie.numbers(next).count)
            read += TestMovie.numbers(next)
        }
        return read
    }

    @Test(arguments: [1000, 333, 8000])
    func soundIsCutToTheFrame(chunk: Int) throws {
        let movie = try TestMovie(times: [], soundFrames: 4000)
        var timeline = try movie.timeline()
        timeline.delete(MediaTimeRange(start: time(1001), end: time(2003)))
        timeline.insertEmpty(at: time(1500), duration: time(77))
        timeline.insert(MediaTimeRange(start: time(5), duration: time(3)), of: try movie.timeline(), at: .zero)
        let expected = [6, 7, 8] + Array(1...1001) + Array(2004...2502) + [Int](repeating: 0, count: 77) + Array(2503...4000)
        #expect(try sound(TimelineReader(timeline), chunk: chunk) == expected)
    }

    @Test func soundIsReadFromAnywhere() throws {
        let movie = try TestMovie(times: [], soundFrames: 4000)
        let reader = try TimelineReader(movie.timeline())
        for frame in [3000, 0, 1234, 1240, 100, 3999] {
            #expect(try TestMovie.numbers(reader.sound(from: time(frame), frameCount: 1)) == [frame + 1])
        }
        #expect(try reader.sound(from: time(3999), frameCount: 10)?.sampleCount == 1)
        #expect(try reader.sound(from: time(4000), frameCount: 10) == nil)
        #expect(try reader.sound(from: .zero, frameCount: 0) == nil)
    }

    @Test func enabledTracksAreMixed() throws {
        let movie = try TestMovie(times: [], soundFrames: 800)
        var timeline = MediaTimeline()
        let a = timeline.addTrack(.audio), b = timeline.addTrack(.audio), c = timeline.addTrack(.audio)
        for (id, start) in [(a, 0), (b, 100), (c, 200)] {
            timeline[track: id]!.append(movie.source, track: 0, range: MediaTimeRange(start: time(start), duration: time(200)))
        }
        timeline[track: b]!.volume = 0.5
        timeline[track: c]!.isEnabled = false
        let reader = try TimelineReader(timeline)
        let mixed = try sound(reader, chunk: 64)
        #expect(mixed.count == 200)
        for frame in 0..<200 { #expect(abs(Double(mixed[frame]) - (Double(frame + 1) + Double(frame + 101) / 2)) <= 1) }
        #expect(try sound(reader, chunk: 64, track: c) == Array(201...400))
    }

    @Test func scaledSoundLastsAsLong() throws {
        let movie = try TestMovie(times: [], soundFrames: 8000)
        for (length, name) in [(4000, "faster"), (16000, "slower")] {
            var timeline = try movie.timeline()
            timeline.scale(.everything, to: time(length))
            timeline.append(try movie.timeline())
            let read = try sound(TimelineReader(timeline), chunk: 1000)
            #expect(read.count == length + 8000, "\(name)")
            // What follows is where it should be.
            #expect(Array(read[length...]) == Array(1...8000), "\(name)")
            #expect(read[length / 4..<length * 3 / 4].contains { $0 > 1000 }, "\(name)")
        }
        // Too fast to play: silent.
        var timeline = try movie.timeline()
        timeline.scale(.everything, to: time(100))
        #expect(try sound(TimelineReader(timeline), chunk: 1000) == [Int](repeating: 0, count: 100))
    }
}
