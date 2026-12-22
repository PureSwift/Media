import CFFmpeg
import MediaCore
import PixelBuffers

/// Encodes pictures to coded video, on libavcodec.
///
/// Give it pictures of its size and pixel format in presentation order;
/// each `encode` returns the samples that became ready, in decode order,
/// perhaps none yet, and `finish` returns the rest. `format` describes them,
/// with the encoder's configuration record when the codec has one, as a
/// file's track or a decoder needs.
///
/// Each codec takes certain pixel formats, which `pixelFormats(for:)`
/// lists: ProRes 4:2:2 and 4:4:4 of 10 bits, with alpha for `.proRes4444`
/// (`yuva444p10le`), and PNG, TIFF and Animation RGB. An encoder is for one
/// thread at a time.
public final class VideoEncoder {

    /// Which pass over the same pictures an encoder is, and the file it
    /// keeps what it learnt in: each pass after the first spends the bit
    /// rate by what the one before it wrote there.
    public struct Pass: Hashable, Sendable {

        /// Whether no pass before this one wrote the file.
        public var isFirst: Bool

        /// Whether another pass will follow, to read what this one writes.
        public var isFinal: Bool

        public var statisticsPath: String

        public init(isFirst: Bool, isFinal: Bool, statisticsPath: String) {
            self.isFirst = isFirst
            self.isFinal = isFinal
            self.statisticsPath = statisticsPath
        }
    }

    /// What to encode and how.
    public struct Settings: Sendable {

        public var codec: CodecType

        public var width: Int

        public var height: Int

        /// The pictures' pixel format, which the codec must take.
        public var pixelFormat: PixelFormat

        /// The scale of the presentation times it's given.
        public var timescale: Int32

        public var color: ColorInfo

        /// Bits a second to aim for; nil for the codec's default.
        public var bitRate: Int?

        /// The most pictures from one keyframe to the next; nil for the
        /// codec's default.
        public var keyframeInterval: Int?

        /// Whether pictures may be reordered (B-frames), which makes the
        /// decode order differ from the presentation order.
        public var allowsReordering: Bool

        /// Threads to encode with: 0 lets libavcodec choose.
        public var threadCount: Int

        /// The codec's profile, by the encoder's name for it, such as
        /// "baseline", "main" or "high" for H.264; nil for its default.
        public var profile: String?

        /// Which of several passes it is, for an encoder that takes them
        /// and a bit rate; nil for the only one.
        public var pass: Pass?

        /// Pictures a second, about, however their times vary: what the
        /// encoder spends the bit rate by, and what the level of an H.264
        /// stream is for. Nil leaves the encoder to take the timescale for
        /// it. MPEG-1, MPEG-2 and DV have only certain rates, one of which
        /// this, or a timescale without it, must be.
        public var frameRate: Double?

        public init(
            codec: CodecType,
            width: Int,
            height: Int,
            pixelFormat: PixelFormat = .i420,
            timescale: Int32,
            color: ColorInfo = .bt709,
            bitRate: Int? = nil,
            keyframeInterval: Int? = nil,
            allowsReordering: Bool = false,
            threadCount: Int = 0,
            profile: String? = nil,
            pass: Pass? = nil,
            frameRate: Double? = nil
        ) {
            self.codec = codec
            self.width = width
            self.height = height
            self.pixelFormat = pixelFormat
            self.timescale = timescale
            self.color = color
            self.bitRate = bitRate
            self.keyframeInterval = keyframeInterval
            self.allowsReordering = allowsReordering
            self.threadCount = threadCount
            self.profile = profile
            self.pass = pass
            self.frameRate = frameRate
        }
    }

    /// The pixel formats the encoder for a codec takes, those it prefers
    /// first; empty where there's no encoder, or it doesn't say.
    public static func pixelFormats(for codec: CodecType) -> [PixelFormat] {
        guard let id = codec.codecID, let encoder = avcodec_find_encoder(id) else { return [] }
        if codec.entry?.type == .rawVideo {
            let raw = RawPixels.all.filter { $0.type == codec }.compactMap { PixelFormat(ffmpegName: $0.ffmpegName) }
            return raw.isEmpty ? codec.rawPixelFormat.map { [$0] } ?? [] : raw
        }
        var formats: [PixelFormat] = []
        guard var format = cffmpeg_encoder_pixel_formats(encoder) else { return [] }
        while format.pointee != AV_PIX_FMT_NONE {
            if let found = PixelFormat(ffmpeg: format.pointee), !formats.contains(found) { formats.append(found) }
            format += 1
        }
        switch codec {
        case .proRes422Proxy, .proRes422LT, .proRes422, .proRes422HQ:
            return formats.filter { $0.name.hasPrefix("yuv422") }
        case .proRes4444, .proRes4444XQ:
            // With alpha first.
            return formats.filter { $0.name.hasPrefix("yuva444") } + formats.filter { $0.name.hasPrefix("yuv444") }
        default:
            return formats
        }
    }

    /// The pixel format of those the encoder for a codec takes that loses
    /// the least of pictures in `format`; nil where there's none.
    public static func pixelFormat(for codec: CodecType, nearest format: PixelFormat) -> PixelFormat? {
        let taken = pixelFormats(for: codec)
        guard !taken.contains(format), let source = format.ffmpegFormat else { return taken.contains(format) ? format : taken.first }
        var formats = taken.compactMap(\.ffmpegFormat) + [AV_PIX_FMT_NONE]
        let best = avcodec_find_best_pix_fmt_of_list(&formats, source, 1, nil)
        return PixelFormat(ffmpeg: best) ?? taken.first
    }

    public let settings: Settings

    /// What it encodes to: the codec, size and color, and its
    /// configuration record (an `avcC` for H.264), from libavcodec.
    public let format: VideoFormat

    private let context: UnsafeMutablePointer<AVCodecContext>

    private let frame: UnsafeMutablePointer<AVFrame>

    private let packet: UnsafeMutablePointer<AVPacket>

    private let ffmpegFormat: AVPixelFormat

    /// What the encoder counts time in, where that's a picture's length and
    /// not the settings' timescale.
    private let pictureLength: AVRational?

    /// When each picture given to the encoder shows, by the encoder's
    /// time, where that's counted in pictures.
    private var shown: [Int64: MediaTime] = [:]

    public init(settings: Settings) throws {
        guard let id = settings.codec.codecID, let codec = avcodec_find_encoder(id) else {
            throw VideoCodecError.unsupportedCodec(settings.codec)
        }
        guard let ffmpegFormat = settings.pixelFormat.ffmpegFormat else {
            throw VideoCodecError.unsupportedPixelFormat(settings.pixelFormat.name)
        }
        // The pixels an uncompressed codec's code says it has.
        if settings.codec.entry?.type == .rawVideo, !VideoEncoder.pixelFormats(for: settings.codec).contains(settings.pixelFormat) {
            throw VideoCodecError.unsupportedPixelFormat(settings.pixelFormat.name)
        }
        guard let context = avcodec_alloc_context3(codec) else { throw VideoCodecError.unsupportedCodec(settings.codec) }
        var owned: UnsafeMutablePointer<AVCodecContext>? = context
        context.pointee.width = Int32(clamping: settings.width)
        context.pointee.height = Int32(clamping: settings.height)
        context.pointee.pix_fmt = ffmpegFormat
        context.pointee.time_base = AVRational(num: 1, den: settings.timescale)
        var pictureLength: AVRational?
        if let rate = settings.frameRate, rate > 0, rate.isFinite {
            context.pointee.framerate = av_d2q(rate, 1_001_000)
            // These have no other time than their pictures'.
            if [AV_CODEC_ID_MPEG1VIDEO, AV_CODEC_ID_MPEG2VIDEO, AV_CODEC_ID_DVVIDEO].contains(id) {
                let length = av_inv_q(context.pointee.framerate)
                context.pointee.time_base = length
                pictureLength = length
            }
        }
        if let profile = settings.codec.proResProfile { context.pointee.profile = profile }
        context.pointee.thread_count = Int32(clamping: settings.threadCount)
        if settings.codec.entry?.needs.contains(.code) ?? false { context.pointee.codec_tag = settings.codec.codecTag }
        if let bitRate = settings.bitRate { context.pointee.bit_rate = Int64(bitRate) }
        if let interval = settings.keyframeInterval { context.pointee.gop_size = Int32(clamping: interval) }
        if !settings.allowsReordering { context.pointee.max_b_frames = 0 }
        settings.color.apply(to: context)
        // DV has its chroma nowhere else.
        if id == AV_CODEC_ID_DVVIDEO { context.pointee.chroma_sample_location = AVCHROMA_LOC_TOPLEFT }
        if let profile = settings.profile {
            // The encoder's own option, where it has one.
            _ = av_opt_set(context, "profile", profile, AV_OPT_SEARCH_CHILDREN)
        }
        if let pass = settings.pass, settings.bitRate != nil, !(pass.isFirst && pass.isFinal) {
            let flags = (pass.isFinal ? "" : "+pass1") + (pass.isFirst ? "" : "+pass2")
            _ = av_opt_set(context, "flags", flags, 0)
            _ = av_opt_set(context, "stats", pass.statisticsPath, AV_OPT_SEARCH_CHILDREN)
        }
        // Parameter sets in the configuration record, as MP4 keeps them.
        cffmpeg_context_set_global_header(context)
        let opened = avcodec_open2(context, codec, nil)
        guard opened >= 0 else {
            avcodec_free_context(&owned)
            throw VideoCodecError.ffmpeg(opened)
        }
        guard let frame = av_frame_alloc(), let packet = av_packet_alloc() else {
            avcodec_free_context(&owned)
            throw VideoCodecError.ffmpeg(cffmpeg_error_again())
        }
        var configuration: [UInt8] = []
        if let extradata = context.pointee.extradata, context.pointee.extradata_size > 0 {
            configuration = Array(UnsafeBufferPointer(start: extradata, count: Int(context.pointee.extradata_size)))
        }
        self.settings = settings
        self.context = context
        self.frame = frame
        self.packet = packet
        self.ffmpegFormat = ffmpegFormat
        self.pictureLength = pictureLength
        var type = settings.codec
        if id == AV_CODEC_ID_DVVIDEO {
            let rate = av_q2d(av_inv_q(context.pointee.time_base))
            type = CodecType.dv(height: settings.height, ffmpegPixelFormat: name(of: ffmpegFormat), frameRate: rate) ?? type
        }
        var depth: Int?
        if settings.codec.entry?.needs.contains(.depth) ?? false {
            depth = RawPixels.all.first { $0.type == settings.codec && $0.ffmpegName == name(of: ffmpegFormat) }?.bitsPerPixel
                ?? (context.pointee.bits_per_coded_sample > 0 ? Int(context.pointee.bits_per_coded_sample) : nil)
        }
        self.format = VideoFormat(codec: type, width: settings.width, height: settings.height, color: settings.color,
                                  configuration: configuration, bitsPerPixel: depth)
    }

    deinit {
        var context: UnsafeMutablePointer<AVCodecContext>? = context
        avcodec_free_context(&context)
        var frame: UnsafeMutablePointer<AVFrame>? = frame
        av_frame_free(&frame)
        var packet: UnsafeMutablePointer<AVPacket>? = packet
        av_packet_free(&packet)
    }

    /// Encodes a picture shown at `presentationTime`: the samples that
    /// became ready, perhaps none yet. `keyframe` makes it one.
    public func encode(_ picture: PixelBuffer, presentationTime: MediaTime, keyframe: Bool = false) throws -> [SampleBuffer] {
        guard picture.width == settings.width, picture.height == settings.height, picture.format == settings.pixelFormat,
              picture.isInMemory else {
            throw VideoCodecError.mismatchedPicture
        }
        frame.pointee.format = ffmpegFormat.rawValue
        frame.pointee.width = Int32(clamping: picture.width)
        frame.pointee.height = Int32(clamping: picture.height)
        try check(av_frame_get_buffer(frame, 0))
        defer { av_frame_unref(frame) }
        try copy(picture, into: frame)
        frame.pointee.pts = time(of: presentationTime)
        cffmpeg_frame_set_key(frame, keyframe ? 1 : 0)
        return try send(frame)
    }

    /// A picture's time as the encoder counts it.
    private func time(of presentationTime: MediaTime) -> Int64 {
        guard let pictureLength else { return presentationTime.timestamp(in: settings.timescale) }
        guard presentationTime.isNumeric else { return cffmpeg_no_timestamp() }
        let number = av_rescale_q(presentationTime.value, AVRational(num: 1, den: presentationTime.timescale), pictureLength)
        shown[number] = presentationTime.converted(to: settings.timescale)
        return number
    }

    /// A time as the encoder counts it, in the settings' timescale.
    private func mediaTime(_ timestamp: Int64) -> MediaTime {
        guard let pictureLength, timestamp != cffmpeg_no_timestamp() else { return MediaTime(timestamp: timestamp, timescale: settings.timescale) }
        return MediaTime(value: av_rescale_q(timestamp, pictureLength, AVRational(num: 1, den: settings.timescale)), timescale: settings.timescale)
    }

    /// The samples still held, once there are no more pictures.
    public func finish() throws -> [SampleBuffer] {
        try send(nil)
    }

    private func send(_ frame: UnsafeMutablePointer<AVFrame>?) throws -> [SampleBuffer] {
        var samples: [SampleBuffer] = []
        while true {
            let sent = avcodec_send_frame(context, frame)
            if sent == cffmpeg_error_again() {
                let taken = try receive()
                samples += taken
                if taken.isEmpty { throw VideoCodecError.ffmpeg(sent) }
                continue
            }
            // Finishing twice is no error.
            if sent == cffmpeg_error_eof(), frame == nil { return samples }
            try check(sent)
            break
        }
        return samples + (try receive())
    }

    private func receive() throws -> [SampleBuffer] {
        var samples: [SampleBuffer] = []
        while true {
            let received = avcodec_receive_packet(context, packet)
            if received == cffmpeg_error_again() || received == cffmpeg_error_eof() { return samples }
            try check(received)
            defer { av_packet_unref(packet) }
            let bytes = BlockBuffer(bytes: UnsafeBufferPointer(start: packet.pointee.data, count: Int(packet.pointee.size)))
            // As it was given, where the encoder counts pictures.
            let given = shown.removeValue(forKey: packet.pointee.pts) ?? mediaTime(packet.pointee.pts)
            let timing = SampleTiming(
                presentationTime: given,
                decodeTime: packet.pointee.dts == packet.pointee.pts ? given : mediaTime(packet.pointee.dts),
                duration: packet.pointee.duration > 0 ? mediaTime(packet.pointee.duration) : .invalid
            )
            samples.append(SampleBuffer(data: bytes, format: .video(format), timing: timing,
                                        flags: cffmpeg_packet_is_key(packet) != 0 ? .sync : []))
        }
    }

    /// Copies a picture's planes into libavcodec's frame, row by row, as
    /// their strides may differ.
    private func copy(_ picture: PixelBuffer, into frame: UnsafeMutablePointer<AVFrame>) throws {
        try check(av_frame_make_writable(frame))
        withUnsafeBytes(of: frame.pointee.data) { data in
            withUnsafeBytes(of: frame.pointee.linesize) { linesize in
                for (index, plane) in picture.planes.enumerated() {
                    guard let target = data.load(fromByteOffset: index * MemoryLayout<UnsafeMutablePointer<UInt8>?>.stride,
                                                 as: UnsafeMutablePointer<UInt8>?.self) else { continue }
                    let stride = Int(linesize.load(fromByteOffset: index * MemoryLayout<Int32>.stride, as: Int32.self))
                    let rowBytes = plane.width * picture.format.planes[index].bytesPerElement
                    picture.withPlane(index) { source in
                        for row in 0..<plane.height {
                            UnsafeMutableRawPointer(target + row * stride)
                                .copyMemory(from: source.baseAddress! + row * plane.bytesPerRow, byteCount: rowBytes)
                        }
                    }
                }
            }
        }
    }
}
