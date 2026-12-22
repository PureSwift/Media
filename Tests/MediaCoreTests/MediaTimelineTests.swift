import MediaCore
import Testing

@Suite struct MediaTimelineTests {

    private let movie = MediaSource.url("movie.mov"), other = MediaSource.url("other.mov")

    private func time(_ value: Int64, _ timescale: Int32 = 1) -> MediaTime {
        MediaTime(value: value, timescale: timescale)
    }

    private func range(_ start: Int64, _ duration: Int64) -> MediaTimeRange {
        MediaTimeRange(start: time(start), duration: time(duration))
    }

    /// `seconds` of a movie's pictures (track 0) and sound (track 1).
    private func timeline(_ source: MediaSource, seconds: Int64, sound: Int64? = nil) -> MediaTimeline {
        var timeline = MediaTimeline()
        let video = timeline.addTrack(.video), audio = timeline.addTrack(.audio)
        timeline[track: video]!.append(source, track: 0, range: range(0, seconds))
        timeline[track: audio]!.append(source, track: 1, range: range(0, sound ?? seconds))
        return timeline
    }

    /// What a track plays, as `source start+length@target`, `-` for nothing.
    private func layout(_ track: MediaTimeline.Track?) -> [String] {
        (track?.segments ?? []).map { segment in
            let target = "\(segment.targetRange.start.seconds)+\(segment.targetRange.duration.seconds)"
            guard case .media(let source, _) = segment.content else { return "-@\(target)" }
            return "\(source == movie ? "m" : "o")\(segment.sourceRange.start.seconds)+\(segment.sourceRange.duration.seconds)@\(target)"
        }
    }

    @Test func startsWithNothing() {
        var timeline = MediaTimeline()
        #expect(timeline.duration == .zero && timeline.tracks.isEmpty)
        timeline.delete(.everything)
        timeline.insertEmpty(at: .zero, duration: time(1))
        timeline.append(MediaTimeline())
        #expect(timeline == MediaTimeline())
        let id = timeline.addTrack(.video)
        #expect(timeline.duration == .zero)
        #expect(timeline[track: id]?.segment(at: .zero) == nil)
        timeline.insertEmpty(at: .zero, duration: time(1))
        #expect(timeline.duration == time(1))
    }

    @Test func deletesFromTheMiddleOfEveryTrack() {
        var timeline = timeline(movie, seconds: 10, sound: 4)
        timeline.delete(range(3, 2))
        #expect(layout(timeline.tracks[0]) == ["m0.0+3.0@0.0+3.0", "m5.0+5.0@3.0+5.0"])
        #expect(layout(timeline.tracks[1]) == ["m0.0+3.0@0.0+3.0"])
        #expect(timeline.duration == time(8))
    }

    @Test func editsAtBoundariesLeaveNoEmptySegments() {
        var timeline = timeline(movie, seconds: 10)
        timeline.insert(range(2, 3), of: self.timeline(other, seconds: 10), at: time(4))
        #expect(layout(timeline.tracks[0]) == ["m0.0+4.0@0.0+4.0", "o2.0+3.0@4.0+3.0", "m4.0+6.0@7.0+6.0"])
        timeline.delete(range(4, 3))
        // The two parts go on one from the other again.
        #expect(timeline == self.timeline(movie, seconds: 10))
        timeline.delete(range(0, 4))
        timeline.delete(range(6, 5))
        #expect(layout(timeline.tracks[1]) == ["m4.0+6.0@0.0+6.0"])
        timeline.delete(MediaTimeRange(start: .zero, duration: .positiveInfinity))
        #expect(timeline.duration == .zero && timeline.tracks.allSatisfy { $0.segments.isEmpty })
    }

    @Test func rangesWithNoTimeChangeNothing() {
        let original = timeline(movie, seconds: 10)
        var timeline = original
        timeline.delete(range(3, 0))
        timeline.delete(range(10, 5))
        timeline.delete(.invalid)
        timeline.scale(range(3, 0), to: time(5))
        timeline.scale(range(3, 1), to: .invalid)
        timeline.scale(range(3, 1), to: time(-1))
        timeline.scale(range(3, 1), to: .positiveInfinity)
        timeline.insertEmpty(at: time(3), duration: .zero)
        timeline.insertEmpty(at: .invalid, duration: time(1))
        #expect(timeline.insert(range(3, 0), of: original, at: time(2)).isEmpty)
        #expect(timeline.insert(range(12, 3), of: original, at: time(2)).isEmpty)
        #expect(timeline == original)
    }

    @Test func rangesPastTheEndsAreCut() {
        var timeline = timeline(movie, seconds: 10)
        timeline.delete(range(-5, 7))
        #expect(layout(timeline.tracks[0]) == ["m2.0+8.0@0.0+8.0"])
        timeline.delete(range(6, 100))
        #expect(timeline.duration == time(6))
        timeline.insert(.everything, of: self.timeline(other, seconds: 1), at: time(-3))
        #expect(layout(timeline.tracks[0]) == ["o0.0+1.0@0.0+1.0", "m2.0+6.0@1.0+6.0"])
    }

    @Test func insertsWithTheTracksInStep() {
        // The other's sound is shorter than its pictures, and here there's
        // a third track that gets nothing.
        var timeline = timeline(movie, seconds: 10)
        let text = timeline.addTrack(.text)
        timeline[track: text]!.append(movie, track: 2, range: range(0, 10))
        let other = self.timeline(self.other, seconds: 4, sound: 1)
        let map = timeline.insert(range(0, 4), of: other, at: time(5))
        #expect(map == [other.tracks[0].id: timeline.tracks[0].id, other.tracks[1].id: timeline.tracks[1].id])
        #expect(layout(timeline.tracks[0]) == ["m0.0+5.0@0.0+5.0", "o0.0+4.0@5.0+4.0", "m5.0+5.0@9.0+5.0"])
        #expect(layout(timeline.tracks[1]) == ["m0.0+5.0@0.0+5.0", "o0.0+1.0@5.0+1.0", "-@6.0+3.0", "m5.0+5.0@9.0+5.0"])
        #expect(layout(timeline.tracks[2]) == ["m0.0+5.0@0.0+5.0", "-@5.0+4.0", "m5.0+5.0@9.0+5.0"])
    }

    @Test func makesTracksForThoseWithNone() {
        var timeline = MediaTimeline()
        let video = timeline.addTrack(.video)
        timeline[track: video]!.append(movie, track: 0, range: range(0, 2))
        var other = self.timeline(self.other, seconds: 3)
        other[track: other.tracks[1].id]!.volume = 0.5
        other[track: other.tracks[1].id]!.language = "fra"
        let map = timeline.append(other)
        #expect(timeline.tracks.count == 2)
        let audio = timeline[track: map[other.tracks[1].id]!]
        #expect(audio?.volume == 0.5 && audio?.language == "fra")
        #expect(layout(audio) == ["-@0.0+2.0", "o0.0+3.0@2.0+3.0"])
        // One whose range has nothing in it makes none.
        var silent = MediaTimeline()
        silent.addTrack(.text)
        silent.insertEmpty(at: .zero, duration: time(3))
        #expect(timeline.append(silent).isEmpty && timeline.tracks.count == 2)
    }

    @Test func appendsAfterTheLongestTrack() {
        var timeline = timeline(movie, seconds: 5, sound: 3)
        timeline.append(self.timeline(other, seconds: 1))
        #expect(layout(timeline.tracks[0]) == ["m0.0+5.0@0.0+5.0", "o0.0+1.0@5.0+1.0"])
        #expect(layout(timeline.tracks[1]) == ["m0.0+3.0@0.0+3.0", "-@3.0+2.0", "o0.0+1.0@5.0+1.0"])
        // Itself, twice over, joined where it goes on.
        var loop = self.timeline(movie, seconds: 2)
        loop.append(loop)
        #expect(layout(loop.tracks[0]) == ["m0.0+2.0@0.0+2.0", "m0.0+2.0@2.0+2.0"])
    }

    @Test func insertsEmptyTime() {
        var timeline = timeline(movie, seconds: 4, sound: 2)
        timeline.insertEmpty(at: time(1), duration: time(1))
        timeline.insertEmpty(at: time(1), duration: time(1))
        #expect(layout(timeline.tracks[0]) == ["m0.0+1.0@0.0+1.0", "-@1.0+2.0", "m1.0+3.0@3.0+3.0"])
        #expect(layout(timeline.tracks[1]) == ["m0.0+1.0@0.0+1.0", "-@1.0+2.0", "m1.0+1.0@3.0+1.0"])
        let empty = timeline.tracks[0].segments[1]
        #expect(empty.sourceRange == .invalid && empty.sourceTime(at: time(2)) == nil)
        // Past the end, the longest reaches there.
        timeline.insertEmpty(at: time(8), duration: time(1))
        #expect(timeline.duration == time(9))
        #expect(timeline.tracks[1].duration == time(4))
    }

    @Test func scalesFasterAndSlower() throws {
        var timeline = timeline(movie, seconds: 10, sound: 4)
        timeline.scale(range(2, 4), to: time(2))
        #expect(layout(timeline.tracks[0]) == ["m0.0+2.0@0.0+2.0", "m2.0+4.0@2.0+2.0", "m6.0+4.0@4.0+4.0"])
        // The sound ends halfway through the range, and still does.
        #expect(layout(timeline.tracks[1]) == ["m0.0+2.0@0.0+2.0", "m2.0+2.0@2.0+1.0"])
        let fast = try #require(timeline.tracks[0].segment(at: time(3)))
        #expect(fast.rate == 2)
        #expect(fast.sourceTime(at: time(3)) == time(4))
        #expect(fast.targetTime(ofSource: time(5)) == time(7, 2))
        #expect(fast.targetTime(ofSource: time(6)) == nil && fast.sourceTime(at: time(4)) == nil)
        timeline.scale(range(2, 2), to: time(4))
        #expect(timeline == self.timeline(movie, seconds: 10, sound: 4))
        timeline.scale(range(2, 4), to: .zero)
        #expect(timeline.duration == time(6))
    }

    @Test func holdsAPicture() throws {
        var track = MediaTimeline.Track(mediaType: .video)
        track.append(movie, track: 0, range: range(3, 0), duration: time(5))
        track.append(movie, track: 0, range: range(3, 0))
        let held = try #require(track.segments.first)
        #expect(track.segments.count == 1 && held.rate == 0)
        #expect(held.sourceTime(at: time(4)) == time(3))
        #expect(held.targetTime(ofSource: time(3)) == .zero && held.targetTime(ofSource: time(4)) == nil)
        track.delete(range(1, 2))
        #expect(track.segments.count == 1 && track.duration == time(3))
    }

    @Test func neverDrifts() {
        // A thousand cuts and stretches at times of awkward scales, undone.
        let original = timeline(movie, seconds: 100)
        var timeline = original
        for step in 1...200 as ClosedRange<Int64> {
            let at = MediaTime(value: step * 1001, timescale: 30000)
            timeline.insertEmpty(at: at, duration: MediaTime(value: 1, timescale: 44100))
            timeline.delete(MediaTimeRange(start: at, duration: MediaTime(value: 1, timescale: 44100)))
        }
        #expect(timeline == original)

        let part = MediaTimeRange(start: time(1, 3), duration: time(7, 11))
        for _ in 0..<50 {
            timeline.scale(part, to: time(13, 17))
            timeline.scale(MediaTimeRange(start: time(1, 3), duration: time(13, 17)), to: time(7, 11))
        }
        #expect(timeline == original)

        // 1000 pieces of a 44100th of a second, one at a time, end where
        // they should.
        var pieces = MediaTimeline.Track(mediaType: .audio)
        for index in 0..<1000 as Range<Int64> {
            pieces.append(movie, track: 1, range: MediaTimeRange(start: time(index * 2, 44100), duration: time(1, 44100)), duration: time(1, 48000))
        }
        #expect(pieces.duration == time(1000, 48000) && !pieces.duration.hasBeenRounded)
        #expect(pieces.segments.count == 1000)
        #expect(pieces.segments[999].targetRange.start == time(999, 48000))
    }

    @Test func cutsInsideAStretchKeepTheSourcesPlace() throws {
        var timeline = timeline(movie, seconds: 1)
        timeline.scale(range(0, 1), to: time(3, 7))
        timeline.delete(MediaTimeRange(start: time(1, 11), duration: time(1, 13)))
        let second = try #require(timeline.tracks[0].segments.last)
        // (1/11 + 1/13) * 7/3
        #expect(second.sourceRange.start == time(24 * 7, 143 * 3))
        #expect(second.sourceRange.end == time(1))
        #expect(!second.sourceRange.start.hasBeenRounded)
    }

    @Test func tracksKeepTheirIDs() {
        var timeline = timeline(movie, seconds: 1)
        let (video, audio) = (timeline.tracks[0].id, timeline.tracks[1].id)
        let removed = timeline.removeTrack(audio)
        #expect(removed?.mediaType == .audio && timeline[track: audio] == nil)
        #expect(timeline.removeTrack(audio) == nil)
        let copy = timeline.addTrack(copying: removed!)
        #expect(copy != audio && copy != video)
        #expect(timeline[track: copy]?.segments == removed?.segments)
        var edited = timeline[track: video]!
        edited.isEnabled = false
        timeline[track: copy] = edited
        #expect(timeline.tracks.map(\.id) == [video, copy] && timeline[track: copy]?.isEnabled == false)
        // Equal by what's in them.
        var same = timeline
        same.removeTrack(same.addTrack(.text))
        #expect(same == timeline && same.hashValue == timeline.hashValue)
    }

    @Test func sourcesAreTheSameOneNotAlike() {
        let bytes = BlockBuffer(bytes: [1, 2, 3])
        let a = MediaSource.data(bytes, name: "a.mov"), b = MediaSource.data(bytes, name: "a.mov")
        #expect(a == a && a != b && a.name == "a.mov")
        #expect(MediaSource.url("x") == .url("x") && MediaSource.url("a.mov") != a)
        #expect(Set([a, a, b]).count == 2)
    }

    @Test func placesPicturesByAMatrix() {
        #expect(DisplayMatrix(values: [1, 2]) == nil)
        #expect(DisplayMatrix.identity.values == [65536, 0, 0, 0, 65536, 0, 0, 0, 1 << 30])
        let quarter = DisplayMatrix(a: 0, b: 1, c: -1, d: 0, x: 480)
        #expect(quarter.b == 1 && quarter.c == -1 && quarter.x == 480)
        #expect(quarter.size(width: 640, height: 480) == (480, 640))
        #expect(DisplayMatrix(a: 0.5, b: 0, c: 0, d: -0.5).size(width: 640, height: 480) == (320, 240))
        #expect(DisplayMatrix(a: .infinity, b: .nan, c: 0, d: 1).values[0] == .max)
    }
}
