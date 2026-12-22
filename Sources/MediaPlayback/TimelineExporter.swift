import AudioCodec
import MediaCore
import MediaFiles
import PixelBuffers
import VideoCodec

/// Writes a timeline to a file.
///
/// A track whose edits allow it is written as its sources have it, sample
/// for sample; any other is decoded and encoded again:
///
/// - Pictures pass through at their own rate, from one source or several of
///   the same format, where each segment starts at a keyframe and ends where
///   no picture left out is needed by one before the end; and with nothing
///   empty but the start.
/// - Sound passes through where it's one segment from its source's start,
///   at its own rate and volume, to its end or the end of a packet.
/// - Text and the rest always do, each sample moved to its time, or are left
///   out where this library can't write their codec (`leftOut`), as a
///   QuickTime file's time codes.
///
/// Encoded again, pictures are scaled to one size, black where the track is
/// empty, and sound has its track's volume. They're encoded for the first
/// source's rate, and in the pixels the codec takes that are nearest its
/// own: `.proRes4444`, PNG, TIFF and Animation keep alpha. Tracks with
/// nothing in them aren't written.
///
/// Make a `MediaWriter`, give it tags and chapters, which this doesn't write,
/// and either `write(to:)` it all, or `addTracks(to:)` it and call
/// `writeNext` until it returns false, showing `progress`, or stopping.
public final class TimelineExporter {

    /// Whether samples are written as they are.
    public enum Passthrough: Sendable {
        /// Where the edits allow it, whatever the codec: a container that
        /// can't hold a source's throws when it's written, and needs
        /// `never`, with a codec it can.
        case whenPossible
        /// Never, but for tracks this library doesn't decode.
        case never
        /// Always: a track that can't be makes `addTracks` throw.
        case required
    }

    /// What tracks encoded again are encoded to.
    public struct Options: Sendable {

        public var passthrough: Passthrough

        /// Nil for the first source's, where it can be, or else H.264, or
        /// else MPEG-4.
        public var videoCodec: CodecType?

        /// Bits a second; nil for the encoder's constant quality, for H.264
        /// and HEVC, and otherwise for the first source's, where it says.
        public var videoBitRate: Int?

        /// In pixels; nil for the first source's.
        public var width: Int?
        public var height: Int?

        /// Nil for the first source's, where it can be, or else AAC. Linear
        /// PCM is written as 16-bit integers for a source of no more, and
        /// 32-bit floats otherwise.
        public var audioCodec: CodecType?

        public var audioBitRate: Int?

        public init(
            passthrough: Passthrough = .whenPossible, videoCodec: CodecType? = nil, videoBitRate: Int? = nil, width: Int? = nil,
            height: Int? = nil, audioCodec: CodecType? = nil, audioBitRate: Int? = nil
        ) {
            self.passthrough = passthrough
            self.videoCodec = videoCodec
            self.videoBitRate = videoBitRate
            self.width = width
            self.height = height
            self.audioCodec = audioCodec
            self.audioBitRate = audioBitRate
        }
    }

    public let timeline: MediaTimeline

    public let options: Options

    /// The timeline's tracks written as their sources have them, once
    /// they're added.
    public private(set) var passedThrough: Set<Int> = []

    /// The timeline's tracks that can be neither written as they are nor
    /// encoded, once the others are added.
    public private(set) var leftOut: Set<Int> = []

    private var writer: MediaWriter?

    private var feeds: [(feed: any TrackFeed, track: Int, isDone: Bool)] = []

    public init(_ timeline: MediaTimeline, options: Options = Options()) {
        self.timeline = timeline
        self.options = options
    }

    /// Opens the sources, and adds a track to `writer` for each of the
    /// timeline's with something in it: the writer's IDs, by the timeline's.
    @discardableResult
    public func addTracks(to writer: MediaWriter) throws -> [Int: Int] {
        var added: [Int: Int] = [:]
        // Matroska has no times before zero, where an encoder's priming is.
        let dropsPriming = ["matroska", "webm"].contains(writer.container)
        var feeds: [(feed: any TrackFeed, track: Int, isDone: Bool)] = []
        (passedThrough, leftOut) = ([], [])
        for track in timeline.tracks where track.segments.contains(where: { $0.content != .empty }) {
            let feed: any TrackFeed
            if let passing = try passthrough(track, dropsPriming: dropsPriming) {
                feed = passing
                passedThrough.insert(track.id)
            } else if options.passthrough == .required {
                throw MediaFilesError.unsupportedFormat("track \(track.id)'s edits, without encoding it again")
            } else if track.mediaType == .video {
                feed = try PictureFeed(track, options: options)
            } else {
                feed = try SoundFeed(track, options: options, dropsPriming: dropsPriming)
            }
            let id: Int
            do {
                id = try writer.addTrack(feed.format, timescale: feed.timescale, options: MediaWriter.TrackOptions(
                    language: track.language, disposition: track.isEnabled ? .default : [], displayMatrix: track.displayMatrix
                ))
            } catch MediaFilesError.unsupportedFormat(_) where options.passthrough != .required && track.mediaType != .video && track.mediaType != .audio {
                passedThrough.remove(track.id)
                leftOut.insert(track.id)
                continue
            }
            added[track.id] = id
            feeds.append((feed, id, false))
        }
        self.writer = writer
        self.feeds = feeds
        return added
    }

    private func passthrough(_ track: MediaTimeline.Track, dropsPriming: Bool) throws -> PassingFeed? {
        let isDecoded = track.mediaType == .video || track.mediaType == .audio
        guard options.passthrough != .never || !isDecoded else { return nil }
        guard let feed = try PassingFeed(track, dropsPriming: dropsPriming) else {
            guard isDecoded else { throw MediaFilesError.unsupportedFormat("track \(track.id), whose sources differ") }
            return nil
        }
        return feed
    }

    /// How much is written: 0 to 1.
    public var progress: Double {
        guard writer != nil else { return 0 }
        let length = timeline.length.seconds
        guard length > 0, let position = feeds.lazy.filter({ !$0.isDone }).map(\.feed.position.seconds).min() else { return 1 }
        return min(max(position / length, 0), 1)
    }

    /// Writes a little more, of the track that's furthest behind; false
    /// when there's no more, and the writer can be finished.
    public func writeNext() throws -> Bool {
        guard let writer, let index = feeds.indices.filter({ !feeds[$0].isDone }).min(by: { feeds[$0].feed.position < feeds[$1].feed.position }) else {
            return false
        }
        if let samples = try feeds[index].feed.next() {
            for sample in samples { try writer.write(sample, to: feeds[index].track) }
        } else {
            feeds[index].isDone = true
        }
        return true
    }

    /// Writes all of it, and finishes the file.
    public func write(to writer: MediaWriter) throws {
        try addTracks(to: writer)
        while try writeNext() {}
        try writer.finish()
    }
}

/// A track's samples to be written, in order.
private protocol TrackFeed: AnyObject {

    var format: FormatDescription { get }

    var timescale: Int32 { get }

    /// Up to when its samples were given.
    var position: ExactTime { get }

    /// More of them, perhaps none yet; nil once there are no more.
    func next() throws -> [SampleBuffer]?
}

/// The smallest scale that holds times in all of `scales`, up to `limit`, or
/// else the finest of them within it.
private func commonScale(_ scales: [Int128], limit: Int64) -> Int32 {
    var common: Int64 = 1
    for scale in scales {
        guard let scale = Int64(exactly: scale), scale > 0 else { continue }
        let (multiple, overflow) = (common / MediaTime.gcd(common, scale)).multipliedReportingOverflow(by: scale)
        if !overflow, multiple <= limit { common = multiple }
    }
    // A scale too coarse for those left out is made finer.
    while common < 10000, scales.contains(where: { Int128(common) % $0 != 0 }), common * 10 <= limit { common *= 10 }
    return Int32(common)
}

// MARK: - As they are

/// A track's samples as its sources have them, moved to the timeline's
/// times.
private final class PassingFeed: TrackFeed {

    /// A segment, and the samples of its source it's made of.
    private struct Part {
        var segment: MediaTimeline.Segment
        var source: MediaSource
        var track: Int
        /// When the first is shown.
        var first: ExactTime
        /// Where the source's range ends.
        var end: ExactTime
    }

    let format: FormatDescription

    let timescale: Int32

    private(set) var position: ExactTime = .zero

    private var parts: [Part] = []

    /// What reads the first of `parts`, once it's open.
    private var reader: MediaReader?

    /// Moved, and waiting for one that says when it's decoded: a file that
    /// doesn't store that (Matroska) says it only from a few on.
    private var undecoded: [SampleBuffer] = []

    /// When the last sample given is decoded.
    private var lastDecoded: ExactTime?

    private let dropsPriming: Bool

    /// Nil where the edits don't allow it.
    init?(_ track: MediaTimeline.Track, dropsPriming: Bool) throws {
        self.dropsPriming = dropsPriming
        let isTimed = track.mediaType == .video || track.mediaType == .audio
        let media = track.segments.filter { $0.content != .empty }
        if isTimed {
            // Nothing between or after those there are.
            guard media.count == track.segments.count || (media.count == track.segments.count - 1 && track.segments[0].content == .empty),
                  media.allSatisfy({ $0.exactRate == .one }) else { return nil }
        }
        if track.mediaType == .audio {
            guard track.volume == 1, media.count == 1, media[0].sourceStart == .zero else { return nil }
        }
        var format: FormatDescription?
        var scales: [Int128] = []
        var scanners: [MediaSource: [Int: (SampleScanner, MediaReader.Track)]] = [:]
        /// When the last sample so far is decoded.
        var decoded: ExactTime?
        for segment in media where segment.exactRate > .zero {
            guard case .media(let source, let id) = segment.content else { continue }
            let scanner: SampleScanner, sourceTrack: MediaReader.Track
            if let open = scanners[source]?[id] {
                (scanner, sourceTrack) = open
            } else {
                scanner = try SampleScanner(source: source, track: id)
                guard let found = try MediaReader(source: source).track(id) else { throw MediaFilesError.noSuchTrack(id) }
                sourceTrack = found
                scanners[source, default: [:]][id] = (scanner, sourceTrack)
            }
            guard format == nil || format == sourceTrack.format else { return nil }
            format = sourceTrack.format
            let start = segment.sourceStart, end = start + segment.length * segment.exactRate
            scales += [Int128(sourceTrack.timescale), (segment.start - start).denominator]
            var part = Part(segment: segment, source: source, track: id, first: start, end: end)
            switch track.mediaType {
            case .video:
                try scanner.read(around: start)
                let shown = scanner.samples.filter { $0.time <= start }.max { $0.time < $1.time } ?? scanner.samples.min { $0.time < $1.time }
                guard let first = shown, first.isSync, first.time < end else { return nil }
                part.first = first.time
                let shift = segment.start - start
                let following = scanner.samples.drop { $0.time != first.time }
                if let decoded, let known = following.firstIndex(where: { $0.decodeTime != nil }) {
                    // Room for those before it, a millisecond each.
                    let unknown = Int128(known - following.startIndex)
                    guard scanner.samples[known].decodeTime! + shift - decoded > ExactTime(unknown, 1000) else { return nil }
                }
                try scanner.read(around: end)
                var passedEnd = false
                for sample in scanner.samples {
                    if sample.time >= end {
                        passedEnd = true
                    } else if passedEnd {
                        // One needed by a picture left out may follow it.
                        return nil
                    } else {
                        // Without decode times, only pictures in order.
                        let time = (sample.decodeTime ?? sample.time) + shift
                        if sample.decodeTime == nil, let decoded, decoded >= time { return nil }
                        decoded = decoded.map { max($0, time) } ?? time
                    }
                }
            case .audio:
                try scanner.read(around: end)
                let isWhole = !scanner.samples.contains { $0.time >= end }
                guard isWhole || scanner.samples.contains(where: { $0.time == end }) else { return nil }
                // Those before zero, an encoder's priming, too.
                part.first = ExactTime(-(1 << 40), 1)
            default:
                scales.append((ExactTime(1, Int128(sourceTrack.timescale)) / segment.exactRate).denominator)
                part.first = ExactTime(-(1 << 40), 1)
            }
            parts.append(part)
        }
        guard let format else { return nil }
        self.format = format
        timescale = commonScale(scales, limit: 10_000_000)
    }

    func next() throws -> [SampleBuffer]? {
        guard let part = parts.first else { return nil }
        guard let sample = try read(part) else { return finishPart(part) }
        guard let shown = ExactTime(sample.timing.presentationTime) ?? ExactTime(sample.timing.decodeTime) else { return [] }
        let decodeTime = ExactTime(sample.timing.decodeTime)
        if (decodeTime ?? shown) >= part.end {
            // None after it is shown before the end.
            return finishPart(part)
        }
        guard shown >= part.first, shown < part.end else { return [] }
        let segment = part.segment
        let length = ExactTime(sample.timing.duration).flatMap { $0 > .zero ? $0 : nil }
        var start = segment.exactTargetTime(ofSource: shown)
        if segment.exactSourceTime(at: segment.start) > shown, format.mediaType != .audio {
            // Showing already when the segment starts, if it still is.
            if format.mediaType != .video, let length, shown + length <= segment.sourceStart { return [] }
            start = segment.start
        } else if format.mediaType == .video, shown == part.first {
            start = segment.start
        }
        if dropsPriming, format.mediaType == .audio, start < .zero { return [] }
        let end = length.map { min(segment.exactTargetTime(ofSource: shown + $0), segment.end) }
        // Only pictures are decoded before they're shown.
        let isReordered = format.mediaType == .video
        var moved = sample
        moved.timing = SampleTiming(
            presentationTime: start.mediaTime,
            decodeTime: decodeTime.map { (isReordered ? min(segment.exactTargetTime(ofSource: $0), start) : start).mediaTime } ?? .invalid,
            duration: end.map { max($0 - start, .zero).mediaTime } ?? .invalid
        )
        position = max(position, start)
        return isReordered ? decodable(moved) : [moved]
    }

    private func finishPart(_ part: Part) -> [SampleBuffer] {
        position = part.segment.end
        parts.removeFirst()
        reader = nil
        defer { undecoded = [] }
        return undecoded
    }

    /// A picture, after those waiting for when it's decoded, which are given
    /// times before that; none yet, when it doesn't say either.
    private func decodable(_ sample: SampleBuffer) -> [SampleBuffer] {
        guard let decoded = ExactTime(sample.timing.decodeTime) else {
            undecoded.append(sample)
            // As many as are ever reordered: it never says.
            guard undecoded.count > 32 else { return [] }
            defer { undecoded = [] }
            return undecoded
        }
        var ready = undecoded
        let count = Int128(ready.count + 1)
        let step = lastDecoded.map { ExactTime(1, count) * (decoded - $0) }
            ?? ExactTime(sample.timing.duration).flatMap { $0 > .zero ? $0 : nil } ?? ExactTime(1, 1000)
        for index in ready.indices {
            ready[index].timing.decodeTime = (decoded - ExactTime(count - 1 - Int128(index), 1) * step).mediaTime
        }
        undecoded = []
        lastDecoded = decoded
        return ready + [sample]
    }

    /// The next sample of a part's track: the first, from the keyframe it
    /// starts at or before.
    private func read(_ part: Part) throws -> SampleBuffer? {
        if let reader { return try reader.nextSample()?.sample }
        var target = max(part.first, .zero), step = ExactTime(1, 50)
        while true {
            let reader = try MediaReader(source: part.source)
            try reader.select(tracks: [part.track])
            if target > .zero { try reader.seek(to: target.mediaTime(rounding: .down)) }
            let sample = try reader.nextSample()?.sample
            if target <= .zero || (sample.flatMap { ExactTime($0.presentationTime) }.map { $0 <= part.first } ?? false) {
                self.reader = reader
                return sample
            }
            target = max(target - step, .zero)
            step = step + step
        }
    }
}

// MARK: - Encoded again

/// The first source a track has, and what its track there is.
private func firstSource(of track: MediaTimeline.Track) throws -> MediaReader.Track? {
    for segment in track.segments {
        guard case .media(let source, let id) = segment.content else { continue }
        return try MediaReader(source: source).track(id)
    }
    return nil
}

/// A track's pictures, encoded.
private final class PictureFeed: TrackFeed {

    let format: FormatDescription

    let timescale: Int32

    private(set) var position: ExactTime = .zero

    private let track: MediaTimeline.Track

    private let reader: TimelineReader

    private let encoder: VideoEncoder

    private let converter: PixelConverter

    private let blank: PixelBuffer

    /// When the next picture to encode shows; nil after the last.
    private var nextTime: ExactTime? = .zero

    private var isFinished = false

    /// When each picture given to the encoder ends, by when it shows.
    private var ends: [Int64: Int64] = [:]

    private var last: Int64?

    init(_ track: MediaTimeline.Track, options: TimelineExporter.Options) throws {
        self.track = track
        guard let first = try firstSource(of: track), case .video(let video) = first.format else {
            throw MediaFilesError.unsupportedFormat("track \(track.id), which has no pictures")
        }
        // Chroma for every two pixels, each way.
        let width = max((options.width ?? video.width) & ~1, 2), height = max((options.height ?? video.height) & ~1, 2)
        let scales = [Int128(first.timescale)] + track.segments.flatMap { segment -> [Int128] in
            segment.exactRate > .zero
                ? [segment.start.denominator, (ExactTime(1, Int128(first.timescale)) / segment.exactRate).denominator] : [segment.start.denominator]
        }
        // RGB's, which YUV can't have.
        var color = video.color
        if color.matrix == .identity { color.matrix = height >= 720 ? .bt709 : .smpte170M }
        let reader = try TimelineReader(MediaTimeline())
        self.reader = reader
        let start = track.segments.first { $0.content != .empty }
        let shown = try start.flatMap { try reader.picture(at: $0.start, in: track)?.image as? PixelBuffer }
        let isRGB = shown.map { !$0.format.isYUV } ?? false
        // Pictures a second, as fast as the first segment plays them.
        let frameRate = first.frameRate * (start?.rate ?? 1)
        var encoder: VideoEncoder?
        var failure: (any Error)?
        for codec in options.videoCodec.map({ [$0] }) ?? [video.codec, .h264, .mpeg4Video] where encoder == nil {
            // The nearest the source's, unless I420 does, or any other: a
            // codec may take some only at certain sizes, as DV does.
            var pixelFormats = VideoEncoder.pixelFormats(for: codec)
            if pixelFormats.isEmpty || pixelFormats.contains(.i420) {
                pixelFormats.removeAll { $0 == .i420 }
                pixelFormats.insert(.i420, at: 0)
            } else {
                if let nearest = VideoEncoder.pixelFormat(for: codec, nearest: shown?.format ?? .i420) { pixelFormats.insert(nearest, at: 0) }
            }
            for pixelFormat in pixelFormats where encoder == nil {
                // RGB is of every value; as YUV, only JPEG is, as few files
                // can say so of others.
                if isRGB { color.range = codec == .jpeg || !pixelFormat.isYUV ? .full : .video }
                do {
                    encoder = try VideoEncoder(settings: VideoEncoder.Settings(
                        // MPEG-4 counts time in 16 bits.
                        codec: codec, width: width, height: height, pixelFormat: pixelFormat,
                        timescale: commonScale(scales, limit: codec == .mpeg4Video ? 65535 : 1_000_000), color: color,
                        bitRate: options.videoBitRate ?? (codec == .h264 || codec == .hevc ? nil : first.bitRate),
                        frameRate: frameRate > 0 ? frameRate : nil
                    ))
                } catch {
                    failure = failure ?? error
                }
            }
        }
        guard let encoder else { throw failure ?? MediaFilesError.unsupportedFormat("\(video.codec)") }
        self.encoder = encoder
        timescale = encoder.settings.timescale
        var format = encoder.format
        if options.width == nil, options.height == nil { format.pixelAspectRatio = video.pixelAspectRatio }
        self.format = .video(format)
        converter = try PixelConverter(to: encoder.settings.pixelFormat, width: width, height: height)
        // Black, in the track's range.
        color = encoder.settings.color
        let blank = PixelBuffer(width: width, height: height, format: .i420, color: color)
        for plane in 0..<3 {
            let value: UInt8 = plane > 0 ? 128 : color.range == .full ? 0 : 16
            blank.withMutablePlane(plane) { bytes in for index in bytes.indices { bytes[index] = value } }
        }
        self.blank = encoder.settings.pixelFormat == .i420 ? blank : try converter.convert(blank)
    }

    func next() throws -> [SampleBuffer]? {
        guard let time = nextTime else {
            guard !isFinished else { return nil }
            isFinished = true
            return timed(try encoder.finish())
        }
        let picture = try reader.picture(at: time, in: track)
        nextTime = try reader.pictureTime(after: time, in: track)
        let end = nextTime ?? track.length
        position = end
        let shown = Int64(time.scaled(to: Int128(timescale), .nearest)), until = Int64(end.scaled(to: Int128(timescale), .nearest))
        // Two too near for the scale are one.
        guard last.map({ $0 < shown }) ?? true, shown < until else { return [] }
        last = shown
        ends[shown] = until
        let pixels: PixelBuffer
        if let source = picture?.image as? PixelBuffer {
            let isReady = source.format == encoder.settings.pixelFormat && source.width == encoder.settings.width && source.height == encoder.settings.height && source.isInMemory
            if source.format.isYUV || !encoder.settings.pixelFormat.isYUV {
                pixels = isReady ? source : try converter.convert(source)
            } else {
                // RGB becomes YUV of the color the track is said to have.
                pixels = PixelBuffer(width: encoder.settings.width, height: encoder.settings.height, format: encoder.settings.pixelFormat, color: encoder.settings.color)
                try converter.convert(source, into: pixels)
            }
        } else {
            pixels = blank
        }
        return timed(try encoder.encode(pixels, presentationTime: MediaTime(value: shown, timescale: timescale)))
    }

    /// Samples with how long their pictures show.
    private func timed(_ samples: [SampleBuffer]) -> [SampleBuffer] {
        samples.map { sample in
            var sample = sample
            let shown = sample.presentationTime.value
            if let end = ends.removeValue(forKey: shown) { sample.timing.duration = MediaTime(value: end - shown, timescale: timescale) }
            return sample
        }
    }
}

/// A track's sound, encoded, or as PCM.
private final class SoundFeed: TrackFeed {

    let format: FormatDescription

    let timescale: Int32

    private(set) var position: ExactTime = .zero

    private let track: Int

    private let reader: TimelineReader

    /// Nil for PCM.
    private let encoder: AudioEncoder?

    private let layout: PCMLayout

    private let end: MediaTime

    private let dropsPriming: Bool

    /// The next frame to read.
    private var frame: Int64 = 0

    private var isFinished = false

    init(_ track: MediaTimeline.Track, options: TimelineExporter.Options, dropsPriming: Bool) throws {
        guard let first = try firstSource(of: track), case .audio(let audio) = first.format else {
            throw MediaFilesError.unsupportedFormat("track \(track.id), which has no sound")
        }
        var alone = MediaTimeline()
        self.track = alone.addTrack(copying: track)
        reader = try TimelineReader(alone)
        self.dropsPriming = dropsPriming
        end = track.duration
        guard let pcm = reader.audioFormat else { throw MediaFilesError.unsupportedFormat("track \(track.id), which has no sound") }
        timescale = Int32(pcm.sampleRate.rounded())
        layout = audio.pcm.map { $0.sampleType != .float && $0.bitsPerSample <= 16 } ?? false ? .int16 : .float32
        var encoder: AudioEncoder?
        var failure: (any Error)?
        for codec in options.audioCodec.map({ [$0] }) ?? [audio.codec, .aac] where encoder == nil {
            if codec == .linearPCM {
                self.encoder = nil
                format = .audio(.linearPCM(sampleRate: pcm.sampleRate, channelLayout: pcm.channelLayout, layout: layout))
                return
            }
            do {
                encoder = try AudioEncoder(settings: AudioEncoder.Settings(
                    codec: codec, sampleRate: pcm.sampleRate, channelLayout: pcm.channelLayout, bitRate: options.audioBitRate ?? first.bitRate
                ))
            } catch {
                failure = failure ?? error
            }
        }
        guard let encoder else { throw failure ?? MediaFilesError.unsupportedFormat("\(audio.codec)") }
        self.encoder = encoder
        format = .audio(encoder.format)
    }

    func next() throws -> [SampleBuffer]? {
        guard !isFinished else { return nil }
        guard let pcm = try reader.sound(from: MediaTime(value: frame, timescale: timescale), frameCount: 4096, track: track) else {
            isFinished = true
            return try encoder.map { trimmed(try $0.finish()) } ?? []
        }
        frame += Int64(pcm.sampleCount)
        position = ExactTime(Int128(frame), Int128(timescale))
        guard let encoder else { return [layout == .int16 ? integers(pcm) : pcm] }
        return trimmed(try encoder.encode(pcm))
    }

    /// Packets, less the padding after the sound's end, as their durations
    /// say, and the priming, for a container that can't have it.
    private func trimmed(_ packets: [SampleBuffer]) -> [SampleBuffer] {
        packets.compactMap { packet in
            guard packet.presentationTime < end, !dropsPriming || packet.presentationTime >= .zero else { return nil }
            var packet = packet
            if packet.duration.isNumeric, packet.presentationTime + packet.duration > end {
                packet.timing.duration = (end - packet.presentationTime).converted(to: timescale, rounding: .towardPositiveInfinity)
            }
            return packet
        }
    }

    /// Floats as 16-bit integers, little-endian.
    private func integers(_ pcm: SampleBuffer) -> SampleBuffer {
        guard let data = pcm.data else { return pcm }
        var converted = pcm
        converted.format = format
        converted.content = .data(BlockBuffer(count: data.count / 2) { output in
            data.withUnsafeBytes { bytes in
                for (index, value) in bytes.bindMemory(to: Float.self).enumerated() {
                    let integer = Int16(min(max((value * 32768).rounded(), -32768), 32767))
                    output.storeBytes(of: integer.littleEndian, toByteOffset: index * 2, as: Int16.self)
                }
            }
        })
        return converted
    }
}
