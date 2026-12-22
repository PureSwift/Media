import AudioCodec
import MediaCore
import MediaFiles
import VideoCodec

/// Decodes a timeline: the picture showing at any of its times, from
/// whichever source its segment there is, and its sound, mixed.
///
/// A segment's pictures are those of its source in its range, wherever the
/// range's ends fall: one that starts between keyframes is decoded from the
/// keyframe before. A segment made slower or faster has its sound stretched
/// at the same pitch, from a thirty-second of its rate to thirty-two times;
/// past those, and where a picture is held, it's silent.
///
/// Sources are opened when they're first needed, and no more than sixteen
/// are kept open. A reader is for one thread at a time.
public final class TimelineReader {

    public struct Options: Sendable {

        /// The rate and channels sound comes in: nil for those of the first
        /// enabled track of sound's first segment.
        public var sampleRate: Double?
        public var channelLayout: ChannelLayout?

        public var videoDecoder: VideoDecoder.Options

        public init(sampleRate: Double? = nil, channelLayout: ChannelLayout? = nil, videoDecoder: VideoDecoder.Options = .init()) {
            self.sampleRate = sampleRate
            self.channelLayout = channelLayout
            self.videoDecoder = videoDecoder
        }
    }

    public let timeline: MediaTimeline

    public let options: Options

    /// The PCM sound comes as, 32-bit floats interleaved; nil for a
    /// timeline with no sound.
    public let audioFormat: AudioFormat?

    /// A source's track as one of the timeline's reads it: two that read
    /// the same one are in different places in it.
    private struct Key: Hashable {
        var track: Int
        var source: MediaSource
        var sourceTrack: Int
    }

    private var pictureReaders: [(key: Key, reader: PictureReader)] = []

    private var soundReaders: [(key: Key, reader: SoundReader)] = []

    private var stretches: [Int: Stretch] = [:]

    private static let openLimit = 16

    /// Opens the source its sound's format is from, unless the options say
    /// it, and none otherwise.
    public init(_ timeline: MediaTimeline, options: Options = Options()) throws {
        self.timeline = timeline
        self.options = options
        let sounds = timeline.tracks.filter { $0.mediaType == .audio }
        var format: AudioFormat?
        search: for track in sounds.filter(\.isEnabled) + sounds.filter({ !$0.isEnabled }) {
            for segment in track.segments {
                guard case .media(let source, let id) = segment.content else { continue }
                if let sampleRate = options.sampleRate, let layout = options.channelLayout {
                    format = .linearPCM(sampleRate: sampleRate, channelLayout: layout, layout: .float32)
                } else if case .audio(let audio)? = try MediaReader(source: source).track(id)?.format {
                    format = .linearPCM(sampleRate: options.sampleRate ?? audio.sampleRate,
                                        channelLayout: options.channelLayout ?? .standard(channelCount: audio.channelCount), layout: .float32)
                } else {
                    continue
                }
                break search
            }
        }
        audioFormat = format
    }

    // MARK: Pictures

    /// The picture showing at `time` in a track, or in the first enabled
    /// track of pictures that has one then; nil over an empty segment, and
    /// from the end on. It's timed in the timeline, from when it starts
    /// showing there until the next or the segment's end.
    ///
    /// It's as its source has it: the track's display matrix isn't applied.
    public func picture(at time: MediaTime, track: Int? = nil) throws -> SampleBuffer? {
        guard let time = ExactTime(time) else { return nil }
        for track in pictureTracks(track) {
            if let picture = try picture(at: time, in: track) { return picture }
        }
        return nil
    }

    /// When the first change after `time` is: another picture, or a
    /// segment's start; nil after the last. Over all the enabled tracks of
    /// pictures, or in one.
    public func pictureTime(after time: MediaTime, track: Int? = nil) throws -> MediaTime? {
        guard let time = ExactTime(time) else { return nil }
        return try pictureTracks(track).compactMap { try pictureTime(after: time, in: $0) }.min()?.mediaTime(rounding: .up)
    }

    /// When the last change before `time` was, as `pictureTime(after:)`
    /// finds them: from where a picture starts, the one before it. Nil
    /// before the first.
    public func pictureTime(before time: MediaTime, track: Int? = nil) throws -> MediaTime? {
        guard let before = ExactTime(time) else { return nil }
        return try pictureTracks(track).compactMap { track in
            var limit = before
            while let found = try pictureTime(before: limit, in: track) {
                // A time that was rounded is a little after the one it's
                // for, which it isn't before.
                if found.mediaTime(rounding: .up) < time { return found }
                limit = found
            }
            return nil
        }.max()?.mediaTime(rounding: .up)
    }

    private func pictureTracks(_ id: Int?) -> [MediaTimeline.Track] {
        if let id { return timeline[track: id].map { [$0] } ?? [] }
        return timeline.tracks.filter { $0.isEnabled && $0.mediaType == .video }
    }

    func picture(at time: ExactTime, in track: MediaTimeline.Track) throws -> SampleBuffer? {
        guard let segment = track.segment(atExact: time), let reader = try pictureReader(for: segment, in: track),
              let (picture, next) = try reader.picture(at: segment.exactSourceTime(at: time)),
              let shown = ExactTime(picture.presentationTime) else { return nil }
        var (start, end) = (segment.start, segment.end)
        if segment.exactRate > .zero {
            start = max(start, segment.exactTargetTime(ofSource: shown))
            // The source's last may end before its segment does, and shows
            // until then.
            if let next { end = min(end, segment.exactTargetTime(ofSource: next)) }
        }
        // The first, before the source has any.
        if start > time { start = segment.start }
        var timed = picture
        timed.timing = SampleTiming(presentationTime: start.mediaTime(rounding: .up), duration: (end - start).mediaTime)
        return timed
    }

    func pictureTime(after time: ExactTime, in track: MediaTimeline.Track) throws -> ExactTime? {
        guard time >= .zero else { return track.segments.isEmpty ? nil : .zero }
        guard let segment = track.segment(atExact: time) else { return nil }
        if segment.exactRate > .zero, let reader = try pictureReader(for: segment, in: track) {
            // The first of a source that starts late shows from the
            // segment's start, so the next is its second.
            var next = try reader.pictureTime(after: segment.exactSourceTime(at: time))
            if let found = next, try reader.pictureTime(before: found) == nil { next = try reader.pictureTime(after: found) }
            if let next, case let target = segment.exactTargetTime(ofSource: next), target < segment.end { return target }
        }
        return segment.end < track.length ? segment.end : nil
    }

    private func pictureTime(before time: ExactTime, in track: MediaTimeline.Track) throws -> ExactTime? {
        guard let segment = track.segments.last(where: { $0.start < time }) else { return nil }
        guard segment.exactRate > .zero, let reader = try pictureReader(for: segment, in: track) else { return segment.start }
        let end = segment.exactSourceTime(at: min(time, segment.end))
        guard let found = try reader.pictureTime(before: end), try reader.pictureTime(before: found) != nil else { return segment.start }
        return max(segment.start, segment.exactTargetTime(ofSource: found))
    }

    private func pictureReader(for segment: MediaTimeline.Segment, in track: MediaTimeline.Track) throws -> PictureReader? {
        guard case .media(let source, let id) = segment.content else { return nil }
        return try TimelineReader.reader(Key(track: track.id, source: source, sourceTrack: id), in: &pictureReaders) {
            try PictureReader(source: source, track: id, options: options.videoDecoder)
        }
    }

    /// The reader for a key, made if there's none, and the last used let go
    /// of when there are too many.
    private static func reader<Reader>(_ key: Key, in readers: inout [(key: Key, reader: Reader)], make: () throws -> Reader) rethrows -> Reader {
        if let last = readers.last, last.key == key { return last.reader }
        let found: (key: Key, reader: Reader)
        if let index = readers.firstIndex(where: { $0.key == key }) {
            found = readers.remove(at: index)
        } else {
            if readers.count >= openLimit { readers.removeFirst() }
            found = (key, try make())
        }
        readers.append(found)
        return found.reader
    }

    // MARK: Sound

    /// `frameCount` frames of sound from the one nearest `time` on: a
    /// track's, or the enabled ones' mixed, each at its volume. Silent where
    /// there's none, and fewer at the end; nil from there on, and for a
    /// timeline with no sound.
    ///
    /// Read in order, each part goes on from the one before, without a
    /// seam. Mixed, loud tracks may go past 1.
    public func sound(from time: MediaTime, frameCount: Int, track id: Int? = nil) throws -> SampleBuffer? {
        guard let audioFormat, let bytesPerFrame = audioFormat.bytesPerFrame, let time = ExactTime(time) else { return nil }
        let rate = Int128(audioFormat.sampleRate.rounded())
        guard rate > 0, rate <= Int128(Int32.max) else { return nil }
        let tracks = timeline.tracks.filter { $0.mediaType == .audio && (id == nil ? $0.isEnabled : $0.id == id) }
        let end = tracks.map(\.length).max() ?? .zero
        let first = max(Int64(time.scaled(to: rate, .nearest)), 0)
        let count = min(frameCount, Int(clamping: Int64(end.scaled(to: rate, .up)) - first))
        guard count > 0 else { return nil }
        var mixed = [Float](repeating: 0, count: count * audioFormat.channelCount)
        for track in tracks { try add(track, from: first, count: count, to: &mixed, format: audioFormat) }
        return SampleBuffer(
            content: .data(BlockBuffer(count: count * bytesPerFrame) { bytes in mixed.withUnsafeBytes { bytes.copyMemory(from: $0) } }),
            format: .audio(audioFormat),
            timing: SampleTiming(
                presentationTime: MediaTime(value: first, timescale: Int32(rate)), duration: MediaTime(value: Int64(count), timescale: Int32(rate))
            ),
            sampleCount: count, flags: .sync
        )
    }

    private func add(_ track: MediaTimeline.Track, from first: Int64, count: Int, to mixed: inout [Float], format: AudioFormat) throws {
        let rate = Int128(format.sampleRate.rounded()), channels = format.channelCount
        for segment in track.segments {
            guard case .media(let source, let id) = segment.content, segment.exactRate > .zero, track.volume != 0 else { continue }
            // The frames that start in it.
            let start = Int64(segment.start.scaled(to: rate, .up)), end = Int64(segment.end.scaled(to: rate, .up))
            let from = max(start, first), to = min(end, first + Int64(count))
            guard from < to else { continue }
            let key = Key(track: track.id, source: source, sourceTrack: id)
            let reader = try TimelineReader.reader(key, in: &soundReaders) {
                try SoundReader(source: source, track: id, rate: format.sampleRate, channelLayout: format.channelLayout)
            }
            let read: [Float]
            if segment.exactRate == .one {
                // Counted from the segment's first, so that parts of it are
                // rounded alike.
                let origin = Int64(segment.exactSourceTime(at: ExactTime(Int128(start), rate)).scaled(to: rate, .nearest))
                read = try reader.read(from: origin + from - start, count: Int(to - from))
            } else {
                guard AudioTempo.rates.contains(segment.rate) else { continue }
                if stretches[track.id].map({ $0.segment != segment || $0.next != from }) ?? true {
                    stretches[track.id] = try Stretch(segment, from: from, format: format)
                }
                read = try stretches[track.id]!.read(Int(to - from), from: reader)
            }
            let offset = Int(from - first) * channels, volume = Float(track.volume)
            for index in read.indices { mixed[offset + index] += read[index] * volume }
        }
    }

    /// A segment's sound made faster or slower, read in order.
    private final class Stretch {

        let segment: MediaTimeline.Segment

        /// The timeline's frame it gives next.
        private(set) var next: Int64

        private let tempo: AudioTempo

        private let channels: Int

        /// The source's frame it takes next, and where it stops.
        private var position: Int64
        private let end: Int64

        /// Made and not yet read.
        private var samples: [Float] = []

        private var isFinished = false

        init(_ segment: MediaTimeline.Segment, from frame: Int64, format: AudioFormat) throws {
            let rate = Int128(format.sampleRate.rounded())
            self.segment = segment
            next = frame
            channels = format.channelCount
            position = Int64(segment.exactSourceTime(at: ExactTime(Int128(frame), rate)).scaled(to: rate, .nearest))
            end = Int64(segment.exactSourceTime(at: segment.end).scaled(to: rate, .nearest))
            tempo = try AudioTempo(sampleRate: Int(rate), channelCount: channels, rate: segment.rate)
        }

        /// The next `count` frames, silent once it has no more.
        func read(_ count: Int, from reader: SoundReader) throws -> [Float] {
            while samples.count < count * channels, !isFinished {
                let taken = min(4096, end - position)
                let made: BlockBuffer
                if taken > 0 {
                    let read = try reader.read(from: position, count: Int(taken))
                    position += taken
                    made = try tempo.process(BlockBuffer(count: read.count * 4) { bytes in read.withUnsafeBytes { bytes.copyMemory(from: $0) } })
                } else {
                    made = try tempo.finish()
                    isFinished = true
                }
                made.withUnsafeBytes { samples.append(contentsOf: $0.bindMemory(to: Float.self)) }
            }
            let taken = min(count * channels, samples.count)
            var read = Array(samples[..<taken])
            samples.removeFirst(taken)
            read.append(contentsOf: repeatElement(0, count: count * channels - taken))
            next += Int64(count)
            return read
        }
    }
}
