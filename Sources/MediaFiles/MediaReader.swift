import CFFmpegFormat
import MediaCore

/// Reads a media file or stream's tracks, as sample buffers, on
/// libavformat: MP4, Matroska and WebM, MPEG-TS, HLS, Ogg, WAV, and the rest
/// FFmpeg knows, from a path or a URL, or from bytes in memory or anywhere
/// else (`MediaSource`).
///
/// `nextSample` reads the selected tracks' samples in the order the file
/// interleaves them, which is decode order within each track. Each sample's
/// bytes are libavformat's packet, wrapped, not copied.
///
/// A picture's file (JPEG, PNG, TIFF, BMP, GIF) is one track. One of a
/// single picture (`isStill`) has one sample, at zero, which lasts as long
/// as the source says (`MediaSource.showing(for:)`). A reader is for one
/// thread at a time.
public final class MediaReader {

    /// One of the file's tracks.
    public struct Track: Hashable, Sendable {

        /// Its number in the file, which samples are read with.
        public var id: Int

        public var format: FormatDescription

        /// The scale the file times its samples in.
        public var timescale: Int32

        /// How long it lasts; invalid when the file doesn't say.
        public var duration: MediaTime

        /// Its language, as an ISO 639-2 code, when the file names one: the
        /// terminological one where there are two (`fra`, not `fre`).
        public var language: String?

        /// Whether the file marks it as the one to play by default.
        public var isDefault: Bool

        /// How many pictures a second it has, on average, or packets of
        /// sound; zero when the file doesn't say.
        public var frameRate: Double = 0

        /// What the file says it's for.
        public var disposition: TrackDisposition = []

        /// Whether it's to be played at all, as an MP4 or QuickTime file
        /// says; true for any other, as libavformat doesn't pass on that
        /// Matroska's has it.
        public var isEnabled = true

        /// Whether it's the text of another track's chapters, as MP4 and
        /// QuickTime files keep them, which `chapters` has.
        public var isChapterTrack = false

        /// When it was made, since 1970 began in UTC, as an MP4 or
        /// QuickTime file says.
        public var creationTime: MediaTime?

        /// How its pictures are placed; nil for as they are.
        public var displayMatrix: DisplayMatrix?

        /// Bits a second, on average; nil when the file doesn't say.
        public var bitRate: Int?

        /// How many samples it has; nil when the file doesn't say.
        public var sampleCount: Int?

        /// How loud its sound is to be, 1 being as it is, as an MP4 or
        /// QuickTime file says; nil for any other, and for no sound.
        public var volume: Double?

        /// What the file says of it.
        public var tags: [MediaTag] = []

        /// Its pictures' size as coded, in pixels; nil for no pictures.
        public var codedSize: (width: Int, height: Int)? {
            guard case .video(let video) = format else { return nil }
            return (video.width, video.height)
        }

        /// The size its pictures show at, in square pixels, turned and
        /// scaled as its display matrix says.
        public var displaySize: (width: Int, height: Int)? {
            guard case .video(let video) = format else { return nil }
            let size = video.displaySize
            return displayMatrix?.size(width: size.width, height: size.height) ?? size
        }
    }

    /// Where the file's bytes come from.
    public let source: MediaSource

    /// Where the file is: its path or URL, or the name its bytes were given.
    public var url: String { source.name }

    /// The tracks this library can describe, in the file's order.
    public private(set) var tracks: [Track]

    /// How long the file lasts; invalid when it doesn't say, as a live
    /// stream doesn't.
    public private(set) var duration: MediaTime

    /// What the file says of itself.
    public let tags: [MediaTag]

    /// Its artwork, in the file's order.
    public let artwork: [MediaArtwork]

    /// Its chapters, in the file's order.
    public let chapters: [MediaChapter]

    /// When it was made, since 1970 began in UTC.
    public let creationTime: MediaTime?

    /// Whether it's a still picture: a file of one, by itself.
    public var isStill: Bool { still != nil }

    /// What libavformat reads through, for a source that isn't a URL.
    private let stream: SourceStream?

    private var context: UnsafeMutablePointer<AVFormatContext>?

    private let packet: UnsafeMutablePointer<AVPacket>

    /// The tracks read; not every demuxer skips the others itself.
    private var selected: Set<Int>

    /// By how much each track's samples are timed late, in the track's own
    /// scale: the encoder's priming, where the file tells of it apart from
    /// its timestamps, so that its sound starts at zero.
    private var priming: [Int: Int64] = [:]

    /// Read when it was opened, and not yet by `nextSample`.
    private var pending: [UnsafeMutablePointer<AVPacket>] = []

    /// A still picture's one packet, and whether it was read.
    private var still: UnsafeMutablePointer<AVPacket>?
    private var stillWasRead = false

    /// The palettes the file has given last, by track.
    private var palettes: [Int: [UInt32]] = [:]

    /// Opens and probes a file or stream: a path, or a URL in any protocol
    /// FFmpeg has (file, http, https, hls…).
    public convenience init(url: String) throws {
        try self.init(source: .url(url))
    }

    /// Opens and probes a file or stream, from wherever its bytes are.
    public init(source: MediaSource) throws {
        let url = source.name
        var context: UnsafeMutablePointer<AVFormatContext>?
        var byteStream: SourceStream?
        if case .bytes(let bytes) = source.storage {
            let stream = try SourceStream(bytes)
            context = avformat_alloc_context()
            // Set before it's opened, it stays this stream's to free.
            context?.pointee.pb = stream.io
            byteStream = stream
        }
        // Freed by libavformat, if it can't be opened.
        let opened = avformat_open_input(&context, url, nil, nil)
        if opened < 0, let failure = byteStream?.failure { throw failure }
        guard opened >= 0, let context else { throw MediaFilesError.cannotOpen(url, message: MediaFilesError.describe(opened)) }
        let probed = avformat_find_stream_info(context, nil)
        guard probed >= 0, let packet = av_packet_alloc() else {
            var owned: UnsafeMutablePointer<AVFormatContext>? = context
            avformat_close_input(&owned)
            if let failure = byteStream?.failure { throw failure }
            throw MediaFilesError.cannotOpen(url, message: MediaFilesError.describe(probed))
        }
        var tracks: [Track] = []
        var priming: [Int: Int64] = [:]
        let gapless = Gapless(av_dict_get(context.pointee.metadata, "iTunSMPB", nil, 0).flatMap { $0.pointee.value }.map { String(cString: $0) })
        let container = context.pointee.iformat?.pointee.name.map { String(cString: $0) } ?? ""
        let boxes = container.hasPrefix("mov,") ? context.pointee.pb.flatMap(MovieBoxes.init) : nil
        let keySpace: MediaTag.KeySpace = ["mp3", "aac"].contains(container) ? .id3 : .other
        let chapterTracks = Set(boxes?.tracks.values.flatMap(\.chapterTracks) ?? [])
        var artwork: [MediaArtwork] = []
        for index in 0..<Int(context.pointee.nb_streams) {
            guard let stream = context.pointee.streams[index], let parameters = stream.pointee.codecpar else { continue }
            if stream.pointee.disposition & AV_DISPOSITION_ATTACHED_PIC != 0, let data = stream.pointee.attached_pic.data {
                artwork.append(MediaArtwork(
                    data: BlockBuffer(bytes: UnsafeBufferPointer(start: data, count: Int(stream.pointee.attached_pic.size))),
                    mimeType: MediaArtwork.mimeType(of: parameters.pointee.codec_id)
                ))
            }
            guard var format = FormatDescription(parameters: parameters) else { continue }
            if case .video(var video) = format {
                // The file's pixel aspect ratio, as an MP4's `pasp`, over the
                // codec's, as libavformat weighs them.
                let aspect = av_guess_sample_aspect_ratio(context, stream, nil)
                if aspect.num > 0, aspect.den > 0 {
                    video.pixelAspectRatio = (Int(aspect.num), Int(aspect.den))
                    format = .video(video)
                }
            }
            let timeBase = stream.pointee.time_base
            var frameRate = 0.0
            switch format {
            case .video:
                var rate = stream.pointee.avg_frame_rate
                // A raw DV file's average is its time base: the rate its
                // times are in, instead.
                if rate.den > 0, rate.num / rate.den > 1000 { rate = stream.pointee.r_frame_rate }
                if rate.num > 0, rate.den > 0 { frameRate = Double(rate.num) / Double(rate.den) }
            case .audio(let audio):
                if audio.framesPerPacket > 0 { frameRate = audio.sampleRate / Double(audio.framesPerPacket) }
            case .other:
                break
            }
            var duration = stream.pointee.duration > 0 ? MediaTime(timestamp: stream.pointee.duration, timeBase: timeBase) : MediaTime.invalid
            if case .audio(let audio) = format, let gapless, priming.isEmpty, timeBase.num == 1,
               Double(timeBase.den) == audio.sampleRate, stream.pointee.start_time == gapless.priming {
                // An M4A as Apple's encoder writes it: its samples are
                // timed from the priming's start, and how much of them is
                // sound is in a tag. libavformat reads the priming from
                // it, and leaves the times and the length as they are.
                priming[index] = gapless.priming
                if gapless.length > 0 {
                    duration = MediaTime(value: gapless.length, timescale: timeBase.den)
                } else if duration.isNumeric {
                    duration = duration - MediaTime(value: gapless.priming, timescale: timeBase.den)
                }
            }
            let language = av_dict_get(stream.pointee.metadata, "language", nil, 0).flatMap { $0.pointee.value }.map { String(cString: $0) }
            let box = boxes?.tracks[Int(stream.pointee.id)]
            // Matroska's are among its statistics, where it was written with
            // them.
            let statistic = { (name: String) in
                av_dict_get(stream.pointee.metadata, name, nil, 0)?.pointee.value.flatMap { Int(String(cString: $0)) }
            }
            var isSound = false
            if case .audio = format { isSound = true }
            tracks.append(Track(
                id: index,
                format: format,
                timescale: timeBase.den,
                duration: duration,
                language: language.flatMap { $0 == "und" ? nil : terminological($0) },
                isDefault: stream.pointee.disposition & AV_DISPOSITION_DEFAULT != 0,
                frameRate: frameRate,
                disposition: TrackDisposition(rawValue: stream.pointee.disposition).intersection(.known),
                isEnabled: box?.isEnabled ?? true,
                isChapterTrack: chapterTracks.contains(Int(stream.pointee.id)),
                creationTime: MediaFiles.creationTime(in: stream.pointee.metadata),
                displayMatrix: cffmpeg_format_display_matrix(parameters)
                    .flatMap { DisplayMatrix(values: Array(UnsafeBufferPointer(start: $0, count: 9))) },
                bitRate: parameters.pointee.bit_rate > 0 ? Int(parameters.pointee.bit_rate) : statistic("BPS"),
                sampleCount: stream.pointee.nb_frames > 0 ? Int(stream.pointee.nb_frames) : statistic("NUMBER_OF_FRAMES"),
                volume: isSound ? box?.volume : nil,
                tags: box?.tags ?? MediaTag.tags(in: stream.pointee.metadata, keySpace: keySpace)
            ))
        }
        let artworkTags = (boxes?.tags ?? []).compactMap { MediaArtwork($0) }
        artwork += artworkTags.filter { !artwork.contains($0) }
        self.source = source
        self.stream = byteStream
        self.tags = boxes?.tags ?? MediaTag.tags(in: context.pointee.metadata, keySpace: keySpace)
        self.artwork = artwork
        self.chapters = (0..<Int(context.pointee.nb_chapters)).compactMap { index in
            guard let chapter = context.pointee.chapters[index]?.pointee else { return nil }
            let title = av_dict_get(chapter.metadata, "title", nil, 0)?.pointee.value.map { String(cString: $0) }
            return MediaChapter(title: title ?? "", range: MediaTimeRange(
                start: MediaTime(timestamp: chapter.start, timeBase: chapter.time_base),
                end: MediaTime(timestamp: chapter.end, timeBase: chapter.time_base)
            ))
        }
        self.creationTime = MediaFiles.creationTime(in: context.pointee.metadata)
        self.context = context
        self.packet = packet
        self.tracks = tracks
        self.selected = Set(tracks.map(\.id))
        self.priming = priming
        let whole = context.pointee.duration > 0
            ? MediaTime(value: context.pointee.duration, timescale: Int32(AV_TIME_BASE)) : MediaTime.invalid
        if priming.isEmpty {
            self.duration = whole
        } else {
            // As long as its longest track, now that one is shorter.
            let longest = tracks.map(\.duration).filter(\.isNumeric).max()
            self.duration = tracks.allSatisfy(\.duration.isNumeric) ? longest ?? whole : whole
        }
        // Only the tracks described are read.
        let described = Set(tracks.map(\.id))
        for index in 0..<Int(context.pointee.nb_streams) where !described.contains(index) {
            context.pointee.streams[index]?.pointee.discard = AVDISCARD_ALL
        }
        try findPalettes()
        try findStill(in: container)
    }

    /// Reads on to the first sample of each track whose pictures are of a
    /// palette's colors, which has the palette, so that their formats do.
    private func findPalettes() throws {
        func needsPalette(_ track: Track) -> Bool {
            guard case .video(let video) = track.format, let bits = video.bitsPerPixel else { return false }
            return 1...8 ~= bits || 33...40 ~= bits
        }
        var needed = Set(tracks.filter(needsPalette).map(\.id))
        while !needed.isEmpty, pending.count < 256, let read = try readPacket() {
            pending.append(read)
            let index = Int(read.pointee.stream_index)
            guard needed.remove(index) != nil, let palette = cffmpeg_format_packet_palette(read),
                  let place = tracks.firstIndex(where: { $0.id == index }), case .video(var video) = tracks[place].format else { continue }
            video.palette = Array(UnsafeBufferPointer(start: palette, count: 256))
            palettes[index] = video.palette
            tracks[place].format = .video(video)
        }
    }

    /// Finds whether a picture's file has only the one, and how long it
    /// lasts then.
    private func findStill(in container: String) throws {
        guard container.hasSuffix("_pipe") || ["image2", "gif", "apng"].contains(container), tracks.count == 1,
              tracks[0].format.mediaType == .video, let context, context.pointee.nb_streams == 1 else { return }
        while pending.count < 2, let read = try readPacket() { pending.append(read) }
        guard pending.count == 1 else { return }
        let picture = pending.removeFirst()
        still = picture
        (picture.pointee.pts, picture.pointee.dts) = (0, 0)
        cffmpeg_format_packet_set_key(picture, 1)
        let timeBase = context.pointee.streams[tracks[0].id]?.pointee.time_base ?? AVRational(num: 1, den: 25)
        var length = MediaTime(timestamp: picture.pointee.duration, timeBase: timeBase)
        if let asked = source.stillDuration, asked.isNumeric, asked > .zero {
            length = asked
            tracks[0].timescale = asked.timescale
        } else if length <= .zero {
            length = MediaTime(value: 1, timescale: 25)
        }
        tracks[0].duration = length
        tracks[0].sampleCount = 1
        tracks[0].frameRate = 0
        duration = length
    }

    /// The next packet of the file, by itself; nil at its end.
    private func readPacket() throws -> UnsafeMutablePointer<AVPacket>? {
        guard let context, let made = av_packet_alloc() else { return nil }
        let read = av_read_frame(context, made)
        guard read < 0 else { return made }
        var owned: UnsafeMutablePointer<AVPacket>? = made
        av_packet_free(&owned)
        if let failure = stream?.failure { throw failure }
        // One that can't be read is the next sample's to throw.
        return nil
    }

    private func dropPending() {
        for packet in pending {
            var owned: UnsafeMutablePointer<AVPacket>? = packet
            av_packet_free(&owned)
        }
        pending = []
    }

    deinit {
        dropPending()
        av_packet_free(&still)
        avformat_close_input(&context)
        var packet: UnsafeMutablePointer<AVPacket>? = packet
        av_packet_free(&packet)
    }

    /// The whole file as a timeline, to edit: each track over its own
    /// length, with its attributes, but for artwork, chapters' text, and
    /// those that don't say how long they are in a file that doesn't.
    public var timeline: MediaTimeline {
        var timeline = MediaTimeline()
        for track in tracks where !track.isChapterTrack && !track.disposition.contains(.attachedPicture) {
            let length = track.duration.isNumeric ? track.duration : duration
            guard length.isNumeric, length > .zero else { continue }
            var made = MediaTimeline.Track(mediaType: track.format.mediaType)
            made.isEnabled = track.isEnabled
            made.volume = track.volume ?? 1
            made.language = track.language
            made.displayMatrix = track.displayMatrix
            made.append(source, track: track.id, range: MediaTimeRange(start: .zero, duration: length))
            timeline.addTrack(copying: made)
        }
        return timeline
    }

    /// The track with an ID.
    public func track(_ id: Int) -> Track? {
        tracks.first { $0.id == id }
    }

    /// Reads only these tracks from now on; the others' samples are
    /// skipped.
    public func select(tracks ids: Set<Int>) throws {
        guard let context else { return }
        for id in ids where track(id) == nil { throw MediaFilesError.noSuchTrack(id) }
        for track in tracks {
            context.pointee.streams[track.id]?.pointee.discard = ids.contains(track.id) ? AVDISCARD_DEFAULT : AVDISCARD_ALL
        }
        selected = ids
    }

    /// The next sample of a selected track, with the track's ID; nil at the
    /// end of the file.
    public func nextSample() throws -> (track: Int, sample: SampleBuffer)? {
        guard let context else { return nil }
        while true {
            let read: Int32
            if let still {
                guard !stillWasRead else { return nil }
                stillWasRead = true
                read = av_packet_ref(packet, still)
            } else if !pending.isEmpty {
                var next: UnsafeMutablePointer<AVPacket>? = pending.removeFirst()
                av_packet_move_ref(packet, next)
                av_packet_free(&next)
                read = 0
            } else {
                read = av_read_frame(context, packet)
            }
            // Of a source that failed, libavformat may say that it ended.
            if read < 0, let failure = stream?.failure { throw failure }
            if read == cffmpeg_format_error_eof() { return nil }
            try check(read)
            let index = Int(packet.pointee.stream_index)
            guard selected.contains(index), let track = track(index), let stream = context.pointee.streams[index] else {
                av_packet_unref(packet)
                continue
            }
            if let late = priming[index] {
                if packet.pointee.pts != cffmpeg_format_no_timestamp() { packet.pointee.pts -= late }
                if packet.pointee.dts != cffmpeg_format_no_timestamp() { packet.pointee.dts -= late }
            }
            return (index, sample(of: track, timeBase: stream.pointee.time_base))
        }
    }

    /// The packet read, as a sample over its bytes, which the sample now
    /// owns.
    private func sample(of track: Track, timeBase: AVRational) -> SampleBuffer {
        var flags: SampleFlags = []
        if cffmpeg_format_packet_is_key(packet) != 0 { flags.insert(.sync) }
        if cffmpeg_format_packet_is_discarded(packet) != 0 { flags.insert(.doNotDisplay) }
        var format = track.format
        if case .video(var video) = format, video.bitsPerPixel != nil {
            // It may change along the track.
            if let palette = cffmpeg_format_packet_palette(packet) {
                palettes[track.id] = Array(UnsafeBufferPointer(start: palette, count: 256))
            }
            if let palette = palettes[track.id], palette != video.palette {
                video.palette = palette
                format = .video(video)
            }
        }
        // A still's at zero, in the scale of how long it lasts, which a
        // decoder then keeps exactly.
        let zero = MediaTime(value: 0, timescale: track.duration.isNumeric ? track.duration.timescale : 1)
        let timing = still != nil ? SampleTiming(presentationTime: zero, decodeTime: zero, duration: track.duration) : SampleTiming(
            presentationTime: MediaTime(timestamp: packet.pointee.pts, timeBase: timeBase),
            decodeTime: MediaTime(timestamp: packet.pointee.dts, timeBase: timeBase),
            duration: packet.pointee.duration > 0 ? MediaTime(timestamp: packet.pointee.duration, timeBase: timeBase) : .invalid
        )
        // The packet's reference moves to one the bytes keep.
        let bytes: BlockBuffer
        if packet.pointee.size > 0, let data = packet.pointee.data, let owned = av_packet_alloc() {
            av_packet_move_ref(owned, packet)
            let address = UInt(bitPattern: owned)
            bytes = BlockBuffer(bytesNoCopy: UnsafeRawBufferPointer(start: data, count: Int(owned.pointee.size))) {
                var packet = UnsafeMutablePointer<AVPacket>(bitPattern: address)
                av_packet_free(&packet)
            }
        } else {
            bytes = BlockBuffer()
            av_packet_unref(packet)
        }
        return SampleBuffer(data: bytes, format: format, timing: timing, flags: flags)
    }

    /// Moves to the keyframe at or before `time`, so that the samples read
    /// next decode from there.
    public func seek(to time: MediaTime) throws {
        guard let context, time.isNumeric else { return }
        guard still == nil else {
            stillWasRead = false
            return
        }
        let timestamp = time.timestamp(in: AVRational(num: 1, den: Int32(AV_TIME_BASE)))
        try check(av_seek_frame(context, -1, timestamp, cffmpeg_format_seek_backward()))
        dropPending()
    }
}

/// What an `iTunSMPB` tag says, for playing without gaps: how many samples
/// the encoder put before the sound, and how many the sound is.
private struct Gapless {

    var priming: Int64

    /// Zero when the tag doesn't say.
    var length: Int64

    /// The tag's fields are hexadecimal, after one that's zero: the
    /// priming, the padding at the end, and the sound's length.
    init?(_ tag: String?) {
        guard let fields = tag?.split(separator: " "), fields.count >= 3,
              let priming = Int64(fields[1], radix: 16), priming > 0, priming < 16384 else { return nil }
        self.priming = priming
        self.length = fields.count >= 4 ? Int64(fields[3], radix: 16) ?? 0 : 0
    }
}
