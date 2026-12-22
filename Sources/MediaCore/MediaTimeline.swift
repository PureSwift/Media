/// Tracks put together from stretches of others, without touching the files
/// they're in: what an editor cuts, joins, stretches and moves.
///
/// Each track is a list of segments back to back from zero, each showing a
/// range of a source's track over a range of the timeline, or nothing. A
/// timeline is a value: a copy of one is an undo step, and it says what to
/// play without opening anything.
///
/// Its times are exact fractions inside, however often it's cut and
/// stretched. Those it gives are `MediaTime`s, exact where one can be, and
/// otherwise rounded and marked so (`hasBeenRounded`).
///
/// Times given that aren't numbers, or are before zero, are brought inside
/// where that makes sense (an infinite range goes to the end) and otherwise
/// change nothing, as a range with no time in it does.
public struct MediaTimeline: Sendable {

    // MARK: Segments

    /// A stretch of a track.
    public struct Segment: Hashable, Sendable {

        /// What it shows.
        public enum Content: Hashable, Sendable {
            /// Nothing: no picture, and silence.
            case empty
            /// A track of a source, by the ID a `MediaReader` gives it.
            case media(MediaSource, track: Int)
        }

        public let content: Content

        /// Where in the source it starts.
        package var sourceStart: ExactTime

        /// How much of the source goes by in a unit of the timeline.
        package var exactRate: ExactTime

        package var start: ExactTime

        package var length: ExactTime

        package var end: ExactTime { start + length }

        /// The part of the source it shows; invalid for an empty segment.
        public var sourceRange: MediaTimeRange {
            guard content != .empty else { return .invalid }
            return MediaTimeRange(start: sourceStart.mediaTime, duration: (length * exactRate).mediaTime)
        }

        /// Where it is in its track.
        public var targetRange: MediaTimeRange {
            MediaTimeRange(start: start.mediaTime, duration: length.mediaTime)
        }

        /// How fast the source plays: 1 as it was, 2 in half the time, 0
        /// where one picture is held.
        public var rate: Double { exactRate.seconds }

        /// The source's time shown at a time of the track; nil outside the
        /// segment, and in an empty one.
        public func sourceTime(at time: MediaTime) -> MediaTime? {
            guard content != .empty, let time = ExactTime(time), time >= start, time < end else { return nil }
            return exactSourceTime(at: time).mediaTime
        }

        /// When in the track a time of the source is shown: the first, where
        /// a picture is held; nil when it isn't in this segment.
        public func targetTime(ofSource time: MediaTime) -> MediaTime? {
            guard content != .empty, let time = ExactTime(time) else { return nil }
            guard exactRate > .zero else { return time == sourceStart ? start.mediaTime : nil }
            let target = exactTargetTime(ofSource: time)
            return target >= start && target < end ? target.mediaTime : nil
        }

        package func exactSourceTime(at time: ExactTime) -> ExactTime {
            sourceStart + (time - start) * exactRate
        }

        /// Not for a held picture, whose rate is zero.
        package func exactTargetTime(ofSource time: ExactTime) -> ExactTime {
            start + (time - sourceStart) / exactRate
        }

        fileprivate static func empty(_ length: ExactTime) -> Segment {
            Segment(content: .empty, sourceStart: .zero, exactRate: .zero, start: .zero, length: length)
        }

        /// The part from `offset` after its start, `length` long.
        fileprivate func part(from offset: ExactTime, length: ExactTime) -> Segment {
            var part = self
            part.start = start + offset
            part.length = length
            if content != .empty { part.sourceStart = sourceStart + offset * exactRate }
            return part
        }

        /// Whether `next`, put after it, goes on as it does.
        fileprivate func continues(into next: Segment) -> Bool {
            guard content == next.content else { return false }
            return content == .empty || (exactRate == next.exactRate && sourceStart + length * exactRate == next.sourceStart)
        }
    }

    // MARK: Tracks

    /// One of a timeline's tracks. Editing one moves nothing in the others:
    /// the timeline's own edits keep them in step.
    public struct Track: Hashable, Sendable, Identifiable {

        /// Its number in its timeline, which no other track gets, even once
        /// it's removed.
        public let id: Int

        public var mediaType: MediaType

        /// Whether it's shown, or heard.
        public var isEnabled = true

        /// How loud its sound is: 1 as the source has it.
        public var volume: Double = 1

        /// Its language, as an ISO 639-2 code.
        public var language: String?

        /// How its pictures are placed; nil for as they are.
        public var displayMatrix: DisplayMatrix?

        /// Back to back, from zero to the track's end. Two that go on one
        /// from the other are one.
        public private(set) var segments: [Segment] = []

        /// A track with nothing in it, to put in a timeline.
        public init(id: Int = 0, mediaType: MediaType) {
            self.id = id
            self.mediaType = mediaType
        }

        package init(id: Int, copying other: Track) {
            self.id = id
            mediaType = other.mediaType
            isEnabled = other.isEnabled
            volume = other.volume
            language = other.language
            displayMatrix = other.displayMatrix
            segments = other.segments
        }

        package var length: ExactTime { segments.last?.end ?? .zero }

        public var duration: MediaTime { length.mediaTime }

        /// The segment at a time; nil past the end.
        public func segment(at time: MediaTime) -> Segment? {
            ExactTime(time).flatMap(segment(atExact:))
        }

        package func segment(atExact time: ExactTime) -> Segment? {
            guard time >= .zero else { return nil }
            let index = index(at: time)
            return index < segments.count ? segments[index] : nil
        }

        /// The number of the segment at `time`: how many end by then.
        private func index(at time: ExactTime) -> Int {
            var (low, high) = (0, segments.count)
            while low < high {
                let middle = (low + high) / 2
                if segments[middle].end <= time { low = middle + 1 } else { high = middle }
            }
            return low
        }

        // MARK: Editing

        /// Adds a range of a source's track at the end, to last `duration`,
        /// or as long as it does. A range with no length and a duration
        /// holds one picture.
        public mutating func append(_ source: MediaSource, track: Int, range: MediaTimeRange, duration: MediaTime? = nil) {
            guard range.isValid, let start = ExactTime(range.start), let length = ExactTime(range.duration),
                  let target = duration.map(ExactTime.init) ?? length, target > .zero else { return }
            insert([Segment(content: .media(source, track: track), sourceStart: start, exactRate: length / target, start: .zero, length: target)],
                   at: self.length)
        }

        /// Inserts a range of another track, moving what's at `time` and
        /// after later. Past the end, there's nothing up to `time`.
        public mutating func insert(_ range: MediaTimeRange, of other: Track, at time: MediaTime) {
            guard let (start, end) = MediaTimeline.bounds(of: range, upTo: other.length), let time = ExactTime(time) else { return }
            insert(other.slice(from: start, to: end), at: time)
        }

        /// Inserts time with nothing in it, moving what's at `time` and
        /// after later.
        public mutating func insertEmpty(at time: MediaTime, duration: MediaTime) {
            guard let time = ExactTime(time), let length = ExactTime(duration), length > .zero else { return }
            insert([.empty(length)], at: time)
        }

        /// Takes a range out, and moves what's after it earlier.
        public mutating func delete(_ range: MediaTimeRange) {
            guard let (start, end) = MediaTimeline.bounds(of: range, upTo: length) else { return }
            delete(from: start, to: end)
        }

        /// Makes a range last `duration`, faster or slower, and moves what's
        /// after it. Made to last no time, it's deleted.
        ///
        /// Of a range that runs past the track's end, the part in the track
        /// is stretched as much as the whole would be.
        public mutating func scale(_ range: MediaTimeRange, to duration: MediaTime) {
            guard let duration = ExactTime(duration), duration >= .zero,
                  let (start, end) = MediaTimeline.bounds(of: range, upTo: length, clips: false) else { return }
            scale(from: start, to: end, by: duration / (end - start))
        }

        fileprivate mutating func insert(_ inserted: [Segment], at time: ExactTime) {
            guard !inserted.isEmpty else { return }
            let time = max(time, .zero)
            if time > length { segments.append(.empty(time - length).starting(at: length)) }
            let index = split(at: time)
            segments.insert(contentsOf: inserted, at: index)
            layOut()
        }

        fileprivate mutating func delete(from start: ExactTime, to end: ExactTime) {
            guard start < length, start < end else { return }
            let first = split(at: start), last = split(at: end)
            segments.removeSubrange(first..<last)
            layOut()
        }

        fileprivate mutating func scale(from start: ExactTime, to end: ExactTime, by factor: ExactTime) {
            guard factor > .zero else { return delete(from: start, to: end) }
            guard start < length, factor != .one else { return }
            let first = split(at: start), last = split(at: end)
            for index in first..<last {
                segments[index].length = segments[index].length * factor
                if segments[index].content != .empty { segments[index].exactRate = segments[index].exactRate / factor }
            }
            layOut()
        }

        /// What's from `start` to `end`, or to the track's end.
        fileprivate func slice(from start: ExactTime, to end: ExactTime) -> [Segment] {
            segments.compactMap { segment in
                let from = max(start, segment.start), to = min(end, segment.end)
                return from < to ? segment.part(from: from - segment.start, length: to - from) : nil
            }
        }

        /// Cuts the segment around `time` in two, and returns the number of
        /// the first from there on.
        private mutating func split(at time: ExactTime) -> Int {
            let index = index(at: time)
            guard index < segments.count, segments[index].start < time else { return index }
            let segment = segments[index]
            let offset = time - segment.start
            segments[index] = segment.part(from: .zero, length: offset)
            segments.insert(segment.part(from: offset, length: segment.length - offset), at: index + 1)
            return index + 1
        }

        /// Puts the segments back to back, and joins those that go on one
        /// from the other.
        private mutating func layOut() {
            var laid: [Segment] = []
            laid.reserveCapacity(segments.count)
            var end = ExactTime.zero
            for segment in segments {
                if let last = laid.last, last.continues(into: segment) {
                    laid[laid.count - 1].length = last.length + segment.length
                } else {
                    laid.append(segment.starting(at: end))
                }
                end = laid[laid.count - 1].end
            }
            segments = laid
        }
    }

    // MARK: Timeline

    public private(set) var tracks: [Track] = []

    private var nextID = 1

    /// One with no tracks.
    public init() {}

    package var length: ExactTime { tracks.map(\.length).max() ?? .zero }

    /// How long the longest track is.
    public var duration: MediaTime { length.mediaTime }

    /// The track with an ID, to read or to edit on its own. One put in its
    /// place keeps the ID, and nil removes it.
    public subscript(track id: Int) -> Track? {
        get { tracks.first { $0.id == id } }
        set {
            guard let index = tracks.firstIndex(where: { $0.id == id }) else { return }
            if let newValue {
                tracks[index] = newValue.id == id ? newValue : Track(id: id, copying: newValue)
            } else {
                tracks.remove(at: index)
            }
        }
    }

    /// Adds a track with nothing in it, after the others: its ID.
    @discardableResult
    public mutating func addTrack(_ mediaType: MediaType) -> Int {
        addTrack(copying: Track(mediaType: mediaType))
    }

    /// Adds a copy of a track, of this timeline or another: its ID.
    @discardableResult
    public mutating func addTrack(copying track: Track) -> Int {
        let id = nextID
        nextID += 1
        tracks.append(Track(id: id, copying: track))
        return id
    }

    /// Takes a track out, and returns it.
    @discardableResult
    public mutating func removeTrack(_ id: Int) -> Track? {
        let track = self[track: id]
        self[track: id] = nil
        return track
    }

    /// Inserts a range of another timeline, all its tracks in step, moving
    /// what's at `time` and after later.
    ///
    /// The first track of a type goes to the first of that type here, the
    /// second to the second, and one with none to go to makes a new track.
    /// Tracks that get nothing get empty time instead, so that what comes
    /// after stays in step. Returns which track here each of the other's
    /// that had something in the range went to, by their IDs.
    @discardableResult
    public mutating func insert(_ range: MediaTimeRange, of other: MediaTimeline, at time: MediaTime) -> [Int: Int] {
        guard let (start, end) = MediaTimeline.bounds(of: range, upTo: other.length), let time = ExactTime(time) else { return [:] }
        return insert(from: start, to: end, of: other, at: max(time, .zero))
    }

    private mutating func insert(from start: ExactTime, to end: ExactTime, of other: MediaTimeline, at time: ExactTime) -> [Int: Int] {
        var destinations: [Int: Int] = [:]
        var inserted: [Int: [Segment]] = [:]
        for track in other.tracks {
            let slice = track.slice(from: start, to: end)
            guard slice.contains(where: { $0.content != .empty }) else { continue }
            let taken = Set(destinations.values)
            // Its place among the other's of its type, not among those with
            // something in the range.
            let place = other.tracks.prefix { $0.id != track.id }.count { $0.mediaType == track.mediaType }
            let candidates = tracks.filter { $0.mediaType == track.mediaType }
            let id: Int
            if place < candidates.count, !taken.contains(candidates[place].id) {
                id = candidates[place].id
            } else {
                var blank = Track(id: 0, copying: track)
                blank.delete(from: .zero, to: blank.length)
                id = addTrack(copying: blank)
            }
            destinations[track.id] = id
            inserted[id] = slice
        }
        let length = end - start
        for index in tracks.indices {
            var segments = inserted[tracks[index].id] ?? []
            // What follows in the track waits for the longest inserted.
            if tracks[index].length > time {
                let rest = length - segments.reduce(.zero) { $0 + $1.length }
                if rest > .zero { segments.append(.empty(rest)) }
            }
            tracks[index].insert(segments, at: time)
        }
        return destinations
    }

    /// Adds all of another timeline at the end of this one's longest track,
    /// as `insert` does.
    @discardableResult
    public mutating func append(_ other: MediaTimeline) -> [Int: Int] {
        // Exactly at the end, where the duration may be rounded.
        insert(from: .zero, to: other.length, of: other, at: length)
    }

    /// Inserts time with nothing in it into every track that reaches
    /// `time`, or at or past the end into the longest, moving what's at
    /// `time` and after later.
    public mutating func insertEmpty(at time: MediaTime, duration: MediaTime) {
        guard let time = ExactTime(time).map({ max($0, .zero) }), let added = ExactTime(duration), added > .zero else { return }
        let length = length
        for index in tracks.indices where tracks[index].length > time || tracks[index].length == length {
            tracks[index].insert([.empty(added)], at: time)
        }
    }

    /// Takes a range out of every track, and moves what's after it earlier.
    public mutating func delete(_ range: MediaTimeRange) {
        guard let (start, end) = MediaTimeline.bounds(of: range, upTo: length) else { return }
        for index in tracks.indices { tracks[index].delete(from: start, to: end) }
    }

    /// Makes a range of every track last `duration`, faster or slower, and
    /// moves what's after it. Made to last no time, it's deleted.
    public mutating func scale(_ range: MediaTimeRange, to duration: MediaTime) {
        guard let duration = ExactTime(duration), duration >= .zero,
              let (start, end) = MediaTimeline.bounds(of: range, upTo: length, clips: false) else { return }
        for index in tracks.indices { tracks[index].scale(from: start, to: end, by: duration / (end - start)) }
    }

    /// Where a range starts and ends, from zero up to `limit`; nil when
    /// that leaves nothing. A range that isn't clipped is cut to `limit`
    /// only when it has no end.
    fileprivate static func bounds(of range: MediaTimeRange, upTo limit: ExactTime, clips: Bool = true) -> (ExactTime, ExactTime)? {
        guard range.isValid else { return nil }
        let start: ExactTime
        if range.start == .negativeInfinity {
            start = .zero
        } else {
            guard let numeric = ExactTime(range.start) else { return nil }
            start = max(numeric, .zero)
        }
        var end = limit
        if let from = ExactTime(range.start), let length = ExactTime(range.duration) {
            end = clips ? min(from + length, limit) : from + length
        } else if range.duration != .positiveInfinity {
            return nil
        }
        return start < end && start < limit ? (start, end) : nil
    }
}

extension MediaTimeline.Segment {

    fileprivate func starting(at start: ExactTime) -> MediaTimeline.Segment {
        var moved = self
        moved.start = start
        return moved
    }
}

extension MediaTimeline: Hashable {

    /// Timelines are equal when their tracks are, whatever tracks they once
    /// had.
    public static func == (lhs: MediaTimeline, rhs: MediaTimeline) -> Bool {
        lhs.tracks == rhs.tracks
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(tracks)
    }
}
