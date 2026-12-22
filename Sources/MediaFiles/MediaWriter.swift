import CFFmpegFormat
import MediaCore

/// Writes tracks of sample buffers to a media file, on libavformat: MP4,
/// MOV, Matroska and WebM, MPEG-TS, Ogg, WAV, and the rest FFmpeg can write;
/// or to memory.
///
/// Add every track, then write samples, each in decode order within its
/// track; libavformat interleaves the tracks. `finish` completes the file.
/// Its tags, artwork and chapters are given before the first sample too.
/// A writer is for one thread at a time.
public final class MediaWriter {

    /// What a track is written with, besides its samples. A container keeps
    /// what it has a place for.
    public struct TrackOptions: Sendable {

        /// As an ISO 639-2 code.
        public var language: String?

        /// An MP4 or QuickTime file marks the `.default` ones as enabled, or
        /// the first of a type that has none.
        public var disposition: TrackDisposition

        public var tags: [MediaTag]

        /// How its pictures are placed.
        public var displayMatrix: DisplayMatrix?

        /// How loud its sound is to be, 1 being as it is: MP4 and
        /// QuickTime files keep it, to a 256th, from none to under 128.
        public var volume: Double?

        public init(
            language: String? = nil, disposition: TrackDisposition = [], tags: [MediaTag] = [], displayMatrix: DisplayMatrix? = nil,
            volume: Double? = nil
        ) {
            self.language = language
            self.disposition = disposition
            self.tags = tags
            self.displayMatrix = displayMatrix
            self.volume = volume
        }
    }

    /// Where it writes; empty for memory.
    public let url: String

    /// The container's name, as FFmpeg calls it: "mp4", "matroska".
    public let container: String

    /// The file, written to memory, once it's finished.
    public private(set) var data: BlockBuffer?

    private var context: UnsafeMutablePointer<AVFormatContext>?

    /// What it writes into, for memory.
    private let memory: MemoryStream?

    private var artwork: [MediaArtwork] = []

    /// Whether its tags are QuickTime metadata, with any keys, where an MP4
    /// or QuickTime file has only certain ones otherwise.
    private var writesMetadataKeys = false

    private var started = false

    private var finished = false

    /// Each track's scale, which its samples' times are converted from.
    private var timescales: [Int32] = []

    /// Each track's last decode timestamp, in its stream's time base.
    private var lastDecodeTimestamps: [Int64?] = []

    /// How loud each track is, where that was said.
    private var volumes: [Int: Double] = [:]

    /// The tracks samples were written to: a movie has no others.
    private var written: Set<Int> = []

    /// Each track's palette, as last given to libavformat.
    private var palettes: [Int: [UInt32]] = [:]

    /// A writer for `url`, in the container named or, by default, the one
    /// its extension says.
    public convenience init(url: String, container: String? = nil) throws {
        try self.init(url: url, container: container, memory: nil)
    }

    /// A writer into memory, in the container named, whose bytes are `data`
    /// once it's finished. Not for one that writes files of its own, as
    /// HLS does.
    public convenience init(inMemory container: String) throws {
        try self.init(url: "", container: container, memory: MemoryStream())
    }

    private init(url: String, container: String?, memory: MemoryStream?) throws {
        var context: UnsafeMutablePointer<AVFormatContext>?
        let made = avformat_alloc_output_context2(&context, nil, container, url)
        guard made >= 0, let context, let format = context.pointee.oformat else {
            throw MediaFilesError.unknownContainer(container ?? url)
        }
        if let memory {
            guard cffmpeg_format_needs_file(format) != 0 else {
                avformat_free_context(context)
                throw MediaFilesError.unsupportedFormat("\(container ?? "") in memory")
            }
            context.pointee.pb = memory.io
        }
        self.url = url
        self.memory = memory
        self.context = context
        self.container = format.pointee.name.map { String(cString: $0) } ?? container ?? ""
    }

    deinit {
        guard let context else { return }
        if started, !finished { av_write_trailer(context) }
        if memory == nil, let format = context.pointee.oformat, cffmpeg_format_needs_file(format) != 0 { avio_closep(&context.pointee.pb) }
        avformat_free_context(context)
    }

    /// The file, while what's in its header can still be set.
    private func unstarted() throws -> UnsafeMutablePointer<AVFormatContext> {
        guard let context, !finished else { throw MediaFilesError.finished }
        guard !started else { throw MediaFilesError.alreadyWriting }
        return context
    }

    /// Gives the file these tags, in place of any before.
    ///
    /// Each is written by its `name`, or by its key where it has none, and
    /// containers keep those they have a place for: Matroska and MP3 any
    /// text, and MP4 and QuickTime files the usual ones (title, artist,
    /// comment…), in iTunes's way and as user data, in one language. With one or more in
    /// `.quickTimeMetadata`, an MP4 or QuickTime file's are all written as
    /// that instead, and may have any key. Values of bytes aren't written.
    public func setTags(_ tags: [MediaTag]) throws {
        let context = try unstarted()
        writesMetadataKeys = isMovie && tags.contains { $0.keySpace == .quickTimeMetadata }
        let created = av_dict_get(context.pointee.metadata, "creation_time", nil, 0)?.pointee.value.map { String(cString: $0) }
        av_dict_free(&context.pointee.metadata)
        if let created { av_dict_set(&context.pointee.metadata, "creation_time", created, 0) }
        set(tags, in: &context.pointee.metadata)
    }

    /// Gives the file artwork, in place of any before: MP4, QuickTime,
    /// MP3, FLAC and Matroska files hold it, as JPEG or PNG. A QuickTime
    /// file has it as metadata, `com.apple.quicktime.artwork`.
    public func setArtwork(_ artwork: [MediaArtwork]) throws {
        _ = try unstarted()
        guard artwork.isEmpty || ["mp4", "ipod", "mov", "mp3", "flac", "matroska"].contains(container) else {
            throw MediaFilesError.unsupportedFormat("artwork in \(container)")
        }
        for picture in artwork where picture.codec == nil { throw MediaFilesError.unsupportedFormat("artwork in \(picture.mimeType)") }
        self.artwork = artwork
    }

    /// Gives the file chapters, in place of any before.
    public func setChapters(_ chapters: [MediaChapter]) throws {
        let context = try unstarted()
        cffmpeg_format_remove_chapters(context)
        for chapter in chapters {
            let (start, end) = (chapter.range.start, chapter.range.end)
            guard start.isNumeric, end.isNumeric else { continue }
            // In a scale for both; a chapter's may be any.
            let scale = start.timescale == end.timescale ? start.timescale : 1_000_000
            let timeBase = AVRational(num: 1, den: scale)
            try check(cffmpeg_format_add_chapter(context, start.timestamp(in: timeBase), end.timestamp(in: timeBase), timeBase, chapter.title))
        }
    }

    /// Says when the file, and each of its tracks, was made, since 1970
    /// began in UTC. MP4 and QuickTime keep whole seconds.
    public func setCreationTime(_ time: MediaTime) throws {
        let context = try unstarted()
        av_dict_set(&context.pointee.metadata, "creation_time", dateString(time), 0)
    }

    /// Whether it's one of the containers QuickTime's became.
    private var isMovie: Bool {
        ["mov", "mp4", "ipod", "3gp", "3g2", "psp", "ismv", "f4v"].contains(container)
    }

    private func set(_ tags: [MediaTag], in dictionary: inout OpaquePointer?) {
        for tag in tags {
            guard let (key, value) = tag.dictionaryEntry(asMetadata: writesMetadataKeys) else { continue }
            guard let language = tag.language else {
                av_dict_set(&dictionary, key, value, 0)
                continue
            }
            av_dict_set(&dictionary, "\(key)-\(language)", value, 0)
            // libavformat's default, for a container with one language.
            av_dict_set(&dictionary, key, value, AV_DICT_DONT_OVERWRITE)
        }
    }

    /// Adds a track of `format`, timed in `timescale`: its ID, which samples
    /// are written with. Tracks are added before any sample.
    @discardableResult
    public func addTrack(_ format: FormatDescription, timescale: Int32, language: String? = nil, isDefault: Bool = false) throws -> Int {
        try addTrack(format, timescale: timescale, options: TrackOptions(language: language, disposition: isDefault ? .default : []))
    }

    /// Adds a track of `format`, timed in `timescale`, with what `options`
    /// say of it: its ID, which samples are written with.
    @discardableResult
    public func addTrack(_ format: FormatDescription, timescale: Int32, options: TrackOptions) throws -> Int {
        let context = try unstarted()
        guard timescale > 0 else { throw MediaFilesError.unsupportedFormat("timescale \(timescale)") }
        // The format is checked before the stream is made, which can't be
        // taken back.
        var parameters = avcodec_parameters_alloc()
        defer { avcodec_parameters_free(&parameters) }
        guard let parameters else { throw MediaFilesError.ffmpeg(cffmpeg_format_error_again()) }
        try format.apply(to: parameters)
        if let matrix = options.displayMatrix {
            try check(matrix.values.withUnsafeBufferPointer { cffmpeg_format_set_display_matrix(parameters, $0.baseAddress) })
        }
        guard let stream = avformat_new_stream(context, nil) else { throw MediaFilesError.ffmpeg(cffmpeg_format_error_again()) }
        try check(avcodec_parameters_copy(stream.pointee.codecpar, parameters))
        stream.pointee.time_base = AVRational(num: 1, den: timescale)
        // Matroska stores the stream's pixel aspect ratio, not the codec's.
        stream.pointee.sample_aspect_ratio = parameters.pointee.sample_aspect_ratio
        set(options.tags, in: &stream.pointee.metadata)
        if let language = options.language {
            av_dict_set(&stream.pointee.metadata, "language", container == "mov" ? quickTimeLanguage(language) : language, 0)
        }
        stream.pointee.disposition = options.disposition.intersection(.known).subtracting(.attachedPicture).rawValue
        if isMovie, let volume = options.volume, parameters.pointee.codec_type == AVMEDIA_TYPE_AUDIO, volume.isFinite, volume != 1 {
            volumes[Int(stream.pointee.index)] = volume
        }
        timescales.append(timescale)
        lastDecodeTimestamps.append(nil)
        return Int(stream.pointee.index)
    }

    /// Opens the file and writes the container's header, once.
    private func start() throws -> UnsafeMutablePointer<AVFormatContext> {
        guard let context, !finished else { throw MediaFilesError.finished }
        guard !started else { return context }
        // After the tracks, whose IDs are the streams' numbers.
        let pictures = try (container == "mov" ? [] : artwork).map { try addArtwork($0, to: context) }
        if memory == nil, let format = context.pointee.oformat, cffmpeg_format_needs_file(format) != 0 {
            let opened = avio_open(&context.pointee.pb, url, cffmpeg_format_write_flag())
            guard opened >= 0 else { throw MediaFilesError.cannotOpen(url, message: MediaFilesError.describe(opened)) }
        }
        var options: OpaquePointer?
        defer { av_dict_free(&options) }
        if writesMetadataKeys { av_dict_set(&options, "movflags", "use_metadata_tags", 0) }
        try check(avformat_write_header(context, &options))
        started = true
        for (stream, picture) in zip(pictures, artwork) where stream.pointee.codecpar.pointee.codec_type == AVMEDIA_TYPE_VIDEO {
            var packet = av_packet_alloc()
            defer { av_packet_free(&packet) }
            guard let packet else { throw MediaFilesError.ffmpeg(cffmpeg_format_error_no_memory()) }
            try fill(packet, with: picture.data)
            packet.pointee.stream_index = stream.pointee.index
            (packet.pointee.pts, packet.pointee.dts) = (0, 0)
            cffmpeg_format_packet_set_key(packet, 1)
            try check(av_write_frame(context, packet))
        }
        return context
    }

    /// A stream for a picture: an attachment in Matroska, and otherwise
    /// video of one picture, which is written once the header is.
    private func addArtwork(_ picture: MediaArtwork, to context: UnsafeMutablePointer<AVFormatContext>) throws -> UnsafeMutablePointer<AVStream> {
        guard let codec = picture.codec, let stream = avformat_new_stream(context, nil), let parameters = stream.pointee.codecpar else {
            throw MediaFilesError.ffmpeg(cffmpeg_format_error_no_memory())
        }
        parameters.pointee.codec_id = codec
        guard container == "matroska" else {
            parameters.pointee.codec_type = AVMEDIA_TYPE_VIDEO
            let size = picture.size ?? (1, 1)
            (parameters.pointee.width, parameters.pointee.height) = (Int32(clamping: size.width), Int32(clamping: size.height))
            stream.pointee.disposition = AV_DISPOSITION_ATTACHED_PIC
            stream.pointee.time_base = AVRational(num: 1, den: 90000)
            return stream
        }
        parameters.pointee.codec_type = AVMEDIA_TYPE_ATTACHMENT
        guard let bytes = av_mallocz(picture.data.count + Int(AV_INPUT_BUFFER_PADDING_SIZE))?.assumingMemoryBound(to: UInt8.self) else {
            throw MediaFilesError.ffmpeg(cffmpeg_format_error_no_memory())
        }
        picture.data.withUnsafeBytes { UnsafeMutableRawPointer(bytes).copyMemory(from: $0.baseAddress ?? UnsafeRawPointer(bytes), byteCount: $0.count) }
        parameters.pointee.extradata = bytes
        parameters.pointee.extradata_size = Int32(clamping: picture.data.count)
        // As Matroska names a cover, by which players know it.
        av_dict_set(&stream.pointee.metadata, "filename", codec == AV_CODEC_ID_PNG ? "cover.png" : "cover.jpg", 0)
        av_dict_set(&stream.pointee.metadata, "mimetype", picture.mimeType, 0)
        return stream
    }

    /// Copies bytes into a packet of its own.
    private func fill(_ packet: UnsafeMutablePointer<AVPacket>, with data: BlockBuffer) throws {
        try check(av_new_packet(packet, Int32(clamping: data.count)))
        data.withUnsafeBytes { bytes in
            guard let base = bytes.baseAddress else { return }
            packet.pointee.data.update(from: base.assumingMemoryBound(to: UInt8.self), count: bytes.count)
        }
    }

    /// Writes a sample of a track; its bytes are copied.
    public func write(_ sample: SampleBuffer, to track: Int) throws {
        guard timescales.indices.contains(track) else { throw MediaFilesError.noSuchTrack(track) }
        let context = try start()
        guard let data = sample.data, let stream = context.pointee.streams[track] else { return }
        // The muxer may have changed the stream's time base.
        let timeBase = stream.pointee.time_base
        guard let packet = av_packet_alloc() else { throw MediaFilesError.ffmpeg(cffmpeg_format_error_again()) }
        var owned: UnsafeMutablePointer<AVPacket>? = packet
        defer { av_packet_free(&owned) }
        try fill(packet, with: data)
        let timing = sample.timing
        packet.pointee.stream_index = Int32(track)
        packet.pointee.pts = timing.presentationTime.timestamp(in: timeBase)
        packet.pointee.dts = timing.effectiveDecodeTime.timestamp(in: timeBase)
        let decode = packet.pointee.dts
        if timing.duration.isNumeric {
            packet.pointee.duration = timing.duration.timestamp(in: timeBase)
        } else if decode != cffmpeg_format_no_timestamp(), let last = lastDecodeTimestamps[track], last < decode {
            // A sample without one lasts as long as the one before: MP4
            // drops a last sample with no duration.
            packet.pointee.duration = decode - last
        }
        if decode != cffmpeg_format_no_timestamp() { lastDecodeTimestamps[track] = decode }
        cffmpeg_format_packet_set_key(packet, sample.isSync ? 1 : 0)
        if case .video(let video)? = sample.format, !video.palette.isEmpty, palettes[track] != video.palette {
            try check(cffmpeg_format_packet_set_palette(packet, video.palette, Int32(clamping: video.palette.count)))
            palettes[track] = video.palette
        }
        written.insert(track)
        // Interleaved: libavformat orders the tracks' samples, and takes the
        // packet's bytes.
        try check(av_interleaved_write_frame(context, packet))
    }

    /// Writes what's still held and the container's end, and closes the
    /// file. A file with no samples gets its header too.
    public func finish() throws {
        guard !finished else { return }
        let context = try start()
        finished = true
        try check(av_write_trailer(context))
        // A movie's tracks are those with samples, in order.
        var edits = MovieEdits(artwork: container == "mov" ? artwork : [])
        for (place, track) in written.sorted().enumerated() { edits.volumes[place] = volumes[track] }
        if let memory {
            avio_flush(memory.io)
            var bytes = memory.bytes
            memory.clear()
            if !edits.isEmpty { try edits.apply(to: &bytes) }
            data = BlockBuffer(bytes: bytes)
        } else if let format = context.pointee.oformat, cffmpeg_format_needs_file(format) != 0 {
            try check(avio_closep(&context.pointee.pb))
            if !edits.isEmpty { try edits.apply(toFileAt: url) }
        }
    }
}
