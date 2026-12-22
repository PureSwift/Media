import MediaCore
import MediaFiles
import VideoCodec

/// Decodes one picture of a track at a time: the one showing at any time,
/// and when the next and the one before it show.
///
/// It decodes from the keyframe before the picture asked for, on from the
/// last where that's nearer, and keeps those around it: asked for in turn,
/// forward or backward, each picture is decoded about once. Backward it
/// keeps up to 48, decoded in software.
///
/// When pictures show is found without decoding them. A reader is for one
/// thread at a time.
public final class PictureReader {

    public let source: MediaSource

    /// The track it reads.
    public let track: MediaReader.Track

    private let format: VideoFormat

    private let options: VideoDecoder.Options

    private var reader: MediaReader

    private var decoder: VideoDecoder

    /// Whether `decoder` is the one for going backward, where the options
    /// ask for hardware, whose pictures are too few to keep.
    private var decodesForKeeping = false

    /// Pictures decoded one after another, none missing between them.
    private var pictures: [SampleBuffer] = []

    /// Whether the first of `pictures` is the track's.
    private var hasFirst = false

    /// Whether the last of `pictures` is the track's.
    private var hasLast = false

    /// When samples only decoded, not shown, would have been.
    private var hidden: Set<MediaTime> = []

    /// How many pictures are kept, behind the one asked for.
    private var kept = 2

    private static let keptBackward = 48

    /// What finds pictures' times, once they're asked for.
    private var scanner: SampleScanner?

    /// Reads the track with an ID, or the first of pictures that can be
    /// decoded.
    public init(source: MediaSource, track id: Int? = nil, options: VideoDecoder.Options = VideoDecoder.Options()) throws {
        let reader = try MediaReader(source: source)
        if let id, reader.track(id) == nil { throw MediaFilesError.noSuchTrack(id) }
        var found: (MediaReader.Track, VideoFormat, VideoDecoder)?
        var failure: (any Error)?
        for track in reader.tracks where id == nil || track.id == id {
            guard case .video(let format) = track.format, id != nil || !track.disposition.contains(.attachedPicture) else { continue }
            do {
                found = (track, format, try VideoDecoder(format: format, options: options))
                break
            } catch {
                failure = failure ?? error
            }
        }
        guard let (track, format, decoder) = found else {
            throw failure ?? MediaFilesError.unsupportedFormat("no pictures in track \(id.map(String.init) ?? "any")")
        }
        try reader.select(tracks: [track.id])
        self.source = source
        self.options = options
        self.reader = reader
        self.track = track
        self.format = format
        self.decoder = decoder
    }

    /// The picture showing at `time`: the last that starts at or before it,
    /// however long ago, or the first, before any. Nil for a track with
    /// none, and for a time that isn't a number.
    public func picture(at time: MediaTime) throws -> SampleBuffer? {
        guard let time = ExactTime(time) else { return nil }
        return try picture(at: time)?.picture
    }

    /// When the first picture after `time` starts; nil after the last.
    public func pictureTime(after time: MediaTime) throws -> MediaTime? {
        guard let time = ExactTime(time) else { return nil }
        return try pictureTime(after: time)?.mediaTime
    }

    /// When the last picture before `time` starts; nil before the first.
    /// From where one starts, that's the picture before it.
    public func pictureTime(before time: MediaTime) throws -> MediaTime? {
        guard let time = ExactTime(time) else { return nil }
        return try pictureTime(before: time)?.mediaTime
    }

    func pictureTime(after time: ExactTime) throws -> ExactTime? {
        try timesScanner().time(after: time)
    }

    func pictureTime(before time: ExactTime) throws -> ExactTime? {
        try timesScanner().time(before: time)
    }

    private func timesScanner() throws -> SampleScanner {
        if let scanner { return scanner }
        let made = try SampleScanner(source: source, track: track.id)
        scanner = made
        return made
    }

    /// The picture at `time`, and when the one after it starts, if there is
    /// one.
    func picture(at time: ExactTime) throws -> (picture: SampleBuffer, end: ExactTime?)? {
        if let found = keptPicture(at: time) { return found }
        let first = pictures.first.flatMap { ExactTime($0.presentationTime) }
        if let first, time >= first || hasFirst, let last = pictures.last?.presentationTime, time.seconds - last.seconds < 2 {
            // On from those it has.
            kept = 2
            try decode(past: time)
            return keptPicture(at: time)
        }
        try useDecoder(forKeeping: first.map { time < $0 } ?? false)
        // A file says a time to the nearest it can, which may be a
        // keyframe just after: then from further back.
        var target = max(time, .zero), step = ExactTime(1, 50)
        while true {
            try seek(to: target)
            hasFirst = target <= .zero
            try decode(past: time)
            if let found = keptPicture(at: time) { return found }
            guard target > .zero else { return nil }
            target = max(target - step, .zero)
            step = step + step
        }
    }

    private func keptPicture(at time: ExactTime) -> (picture: SampleBuffer, end: ExactTime?)? {
        guard let next = pictures.firstIndex(where: { ExactTime($0.presentationTime)! > time }) else {
            return hasLast ? pictures.last.map { ($0, nil) } : nil
        }
        if next > 0 { return (pictures[next - 1], ExactTime(pictures[next].presentationTime)) }
        // Before the first, which shows until the second.
        guard hasFirst else { return nil }
        if pictures.count > 1 { return (pictures[0], ExactTime(pictures[1].presentationTime)) }
        return hasLast ? (pictures[0], nil) : nil
    }

    private func useDecoder(forKeeping keeps: Bool) throws {
        kept = keeps ? PictureReader.keptBackward : 2
        guard options.hardware != .none, keeps != decodesForKeeping else { return }
        decoder = try VideoDecoder(format: format, options: keeps ? VideoDecoder.Options(threadCount: options.threadCount) : options)
        decodesForKeeping = keeps
    }

    private func seek(to time: ExactTime) throws {
        pictures = []
        hidden = []
        hasLast = false
        decoder.reset()
        do {
            try reader.seek(to: time.mediaTime(rounding: .down))
        } catch where time == .zero {
            // A stream whose times start later than zero may not go there.
            reader = try MediaReader(source: source)
            try reader.select(tracks: [track.id])
        }
    }

    /// Decodes until there's a picture after `time`, and another after it
    /// where that's the first.
    private func decode(past time: ExactTime) throws {
        while !hasLast, keptPicture(at: time) == nil, !isPast(time) {
            guard let (_, sample) = try reader.nextSample() else {
                add(try decoder.finish(), around: time)
                hasLast = true
                return
            }
            guard let data = sample.data, !data.isEmpty else { continue }
            if sample.flags.contains(.doNotDisplay) { hidden.insert(sample.presentationTime) }
            add(try decoder.decode(sample), around: time)
        }
    }

    /// Whether what was sought to is already after `time`, so that reading
    /// on won't find it.
    private func isPast(_ time: ExactTime) -> Bool {
        guard !hasFirst, let first = pictures.first.flatMap({ ExactTime($0.presentationTime) }) else { return false }
        return first > time
    }

    /// Keeps pictures decoded, and lets go of those long before `time`.
    private func add(_ decoded: [SampleBuffer], around time: ExactTime) {
        for picture in decoded where picture.presentationTime.isNumeric && !hidden.contains(picture.presentationTime) {
            // One out of order, as after a gap in a stream, is left out.
            if let last = pictures.last, picture.presentationTime <= last.presentationTime { continue }
            pictures.append(picture)
        }
        let excess = pictures.prefix { ExactTime($0.presentationTime)! <= time }.count - kept
        if excess > 0 {
            pictures.removeFirst(excess)
            hasFirst = false
        }
    }
}
