import CFFmpegFormat
import MediaCore

// Tracks' formats as libavformat's codec parameters, and back, and media
// time in its time bases.

/// libavcodec's name for a codec.
func name(of codec: AVCodecID) -> String {
    avcodec_get_name(codec).map { String(cString: $0) } ?? "\(codec.rawValue)"
}

/// libavcodec's codec of a name; nil where this version has none.
private func codecID(named name: String) -> AVCodecID? {
    avcodec_descriptor_get_by_name(name)?.pointee.id
}

/// libavutil's name for a pixel format, as `AVCodecParameters` has it; empty
/// for none.
private func pixelFormatName(_ format: Int32) -> String {
    av_get_pix_fmt_name(AVPixelFormat(rawValue: format)).map { String(cString: $0) } ?? ""
}

/// The codec type for a stream's codec, and its entry in the table of those
/// known; nil for one this library can't name, without a four-character
/// tag of its own.
private func codecType(of parameters: AVCodecParameters) -> (type: CodecType, entry: CodecEntry?)? {
    // A tag's bytes are little-endian: its first character is the low byte.
    let tag = CodecType(rawValue: FourCharacterCode(rawValue: parameters.codec_tag.byteSwapped))
    guard let entry = CodecEntry.entry(ffmpegName: name(of: parameters.codec_id)) else {
        // Not a tag this library gives another codec, as MP4 tags MPEG-2
        // `mp4v`, like MPEG-4.
        guard parameters.codec_tag != 0, CodecEntry.entry(for: tag) == nil else { return nil }
        return (tag, nil)
    }
    if entry.type == .rawVideo {
        // Its tag, or that for its pixels, says what they are.
        guard parameters.codec_tag == 0 else { return (tag, entry) }
        let made = avcodec_pix_fmt_to_codec_tag(AVPixelFormat(rawValue: parameters.format))
        return made == 0 ? nil : (CodecType(rawValue: FourCharacterCode(rawValue: made.byteSwapped)), entry)
    }
    if entry.type == .dv, parameters.codec_tag == 0 {
        let rate = parameters.framerate
        return (CodecType.dv(height: Int(parameters.height), ffmpegPixelFormat: pixelFormatName(parameters.format),
                             frameRate: rate.den > 0 ? Double(rate.num) / Double(rate.den) : 0) ?? .dv, entry)
    }
    return (entry.type(taggedAs: tag), entry)
}

extension FormatDescription {

    /// A stream's format, from its codec parameters, by libavcodec's codec,
    /// not the file's tag for it, but where the tag says which kind of the
    /// codec it is; nil for a codec this library can't name, without a
    /// four-character tag of its own.
    init?(parameters: UnsafePointer<AVCodecParameters>) {
        let p = parameters.pointee
        let configuration = p.extradata.map { Array(UnsafeBufferPointer(start: $0, count: Int(p.extradata_size))) } ?? []
        let pcm = PCMLayout(ffmpegName: name(of: p.codec_id))
        guard let (type, entry) = pcm != nil ? (.linearPCM, nil) : codecType(of: p) else { return nil }
        let codec = type, needs = entry?.needs ?? []
        switch p.codec_type {
        case AVMEDIA_TYPE_VIDEO:
            let aspect = p.sample_aspect_ratio
            let chroma: ChromaLocation? = switch p.chroma_location {
            case AVCHROMA_LOC_LEFT: .left
            case AVCHROMA_LOC_CENTER: .center
            case AVCHROMA_LOC_TOPLEFT: .topLeft
            default: nil
            }
            let color = ColorInfo(
                primaries: ColorPrimaries(rawValue: UInt8(clamping: p.color_primaries.rawValue)),
                transferFunction: TransferFunction(rawValue: UInt8(clamping: p.color_trc.rawValue)),
                matrix: MatrixCoefficients(rawValue: UInt8(clamping: p.color_space.rawValue)),
                range: p.color_range == AVCOL_RANGE_JPEG ? .full : .video,
                chromaLocation: chroma
            )
            self = .video(VideoFormat(
                codec: codec, width: Int(p.width), height: Int(p.height),
                pixelAspectRatio: aspect.num > 0 && aspect.den > 0 ? (Int(aspect.num), Int(aspect.den)) : (1, 1),
                color: color, configuration: configuration,
                bitsPerPixel: needs.contains(.depth) && p.bits_per_coded_sample > 0 ? Int(p.bits_per_coded_sample) : nil
            ))
        case AVMEDIA_TYPE_AUDIO:
            self = .audio(AudioFormat(
                codec: codec,
                sampleRate: Double(p.sample_rate),
                channelLayout: .standard(channelCount: Int(p.ch_layout.nb_channels)),
                pcm: pcm,
                framesPerPacket: pcm != nil ? 1 : Int(p.frame_size),
                magicCookie: configuration,
                bytesPerPacket: needs.contains(.packetSize) ? Int(p.block_align) : 0,
                bitsPerCodedSample: needs.contains(.depth) ? Int(p.bits_per_coded_sample) : 0
            ))
        case AVMEDIA_TYPE_SUBTITLE:
            self = .other(.text, codec)
        case AVMEDIA_TYPE_DATA:
            self = .other(.metadata, codec)
        default:
            return nil
        }
    }

    /// Gives a stream's codec parameters this format.
    func apply(to parameters: UnsafeMutablePointer<AVCodecParameters>) throws {
        let entry = CodecEntry.entry(for: codec)
        let id: AVCodecID
        if case .audio(let audio) = self, audio.codec == .linearPCM {
            guard let pcm = audio.pcm, let found = codecID(named: pcm.ffmpegName) else {
                throw MediaFilesError.unsupportedFormat("linear PCM laid out as \(String(describing: audio.pcm))")
            }
            id = found
        } else if let found = entry.flatMap({ codecID(named: $0.ffmpegName) }) {
            id = found
        } else if case .video = self, let pixels = rawPixelFormat(of: codec) {
            id = AV_CODEC_ID_RAWVIDEO
            parameters.pointee.format = pixels.rawValue
            parameters.pointee.codec_tag = codec.rawValue.rawValue.byteSwapped
        } else {
            throw MediaFilesError.unsupportedFormat("codec \(codec)")
        }
        parameters.pointee.codec_id = id
        // The tag, where it says which kind of the codec it is.
        if let entry, entry.needs.contains(.code) || entry.kinds.contains(where: { $0.type == codec }) || entry.type == .dv {
            parameters.pointee.codec_tag = codec.rawValue.rawValue.byteSwapped
        }
        var extra: [UInt8] = []
        switch self {
        case .video(let video):
            parameters.pointee.codec_type = AVMEDIA_TYPE_VIDEO
            parameters.pointee.width = Int32(clamping: video.width)
            parameters.pointee.height = Int32(clamping: video.height)
            parameters.pointee.sample_aspect_ratio = AVRational(
                num: Int32(clamping: video.pixelAspectRatio.horizontal), den: Int32(clamping: video.pixelAspectRatio.vertical))
            parameters.pointee.color_primaries = AVColorPrimaries(rawValue: UInt32(video.color.primaries.rawValue))
            parameters.pointee.color_trc = AVColorTransferCharacteristic(rawValue: UInt32(video.color.transferFunction.rawValue))
            parameters.pointee.color_space = AVColorSpace(rawValue: UInt32(video.color.matrix.rawValue))
            parameters.pointee.color_range = video.color.range == .full ? AVCOL_RANGE_JPEG : AVCOL_RANGE_MPEG
            if let bits = video.bitsPerPixel { parameters.pointee.bits_per_coded_sample = Int32(clamping: bits) }
            if let pixels = ffmpegPixelFormat(of: video) { parameters.pointee.format = pixels.rawValue }
            extra = video.configuration
        case .audio(let audio):
            parameters.pointee.codec_type = AVMEDIA_TYPE_AUDIO
            parameters.pointee.sample_rate = Int32(audio.sampleRate.rounded())
            av_channel_layout_uninit(&parameters.pointee.ch_layout)
            av_channel_layout_default(&parameters.pointee.ch_layout, Int32(clamping: audio.channelCount))
            parameters.pointee.frame_size = Int32(clamping: audio.framesPerPacket)
            if let pcm = audio.pcm {
                parameters.pointee.bits_per_coded_sample = Int32(clamping: pcm.bitsPerSample)
            } else {
                parameters.pointee.block_align = Int32(clamping: audio.bytesPerPacket)
                parameters.pointee.bits_per_coded_sample = Int32(clamping: audio.bitsPerCodedSample)
            }
            extra = audio.magicCookie
        case .other(let type, _):
            parameters.pointee.codec_type = type == .text ? AVMEDIA_TYPE_SUBTITLE : AVMEDIA_TYPE_DATA
        }
        guard !extra.isEmpty else { return }
        // libavformat reads past the end: the padding is zeroed.
        guard let extradata = av_mallocz(extra.count + Int(AV_INPUT_BUFFER_PADDING_SIZE))?.assumingMemoryBound(to: UInt8.self) else {
            throw MediaFilesError.ffmpeg(cffmpeg_format_error_again())
        }
        extra.withUnsafeBufferPointer { extradata.update(from: $0.baseAddress!, count: extra.count) }
        parameters.pointee.extradata = extradata
        parameters.pointee.extradata_size = Int32(extra.count)
    }
}

/// The pixels a code for uncompressed video is for, as most files have it:
/// `I420`.
private func rawPixelFormat(of codec: CodecType) -> AVPixelFormat? {
    let tag = codec.rawValue.rawValue.byteSwapped
    var descriptor = av_pix_fmt_desc_next(nil)
    while let found = descriptor {
        let format = av_pix_fmt_desc_get_id(found)
        if tag != 0, avcodec_pix_fmt_to_codec_tag(format) == tag { return format }
        descriptor = av_pix_fmt_desc_next(found)
    }
    return nil
}

/// The pixels a track has, where a QuickTime file's muxer asks: it writes
/// uncompressed video, DV, and palettes by them.
private func ffmpegPixelFormat(of video: VideoFormat) -> AVPixelFormat? {
    let name: String? = switch video.codec {
    case "dvc ", "dvpp": "yuv411p"
    case "dvcp": "yuv420p"
    case _ where CodecEntry.entry(for: video.codec)?.type == .dv: "yuv422p"
    case _ where !video.palette.isEmpty: "pal8"
    default: RawPixels.all.first { $0.type == video.codec && $0.bitsPerPixel == video.bitsPerPixel ?? $0.bitsPerPixel }?.ffmpegName
    }
    return name.map { av_get_pix_fmt($0) }
}

extension MediaTime {

    /// A timestamp in a stream's time base; invalid for libavformat's "no
    /// timestamp".
    init(timestamp: Int64, timeBase: AVRational) {
        guard timestamp != cffmpeg_format_no_timestamp(), timeBase.den > 0 else {
            self = .invalid
            return
        }
        guard timeBase.num != 1 else {
            self = MediaTime(value: timestamp, timescale: timeBase.den)
            return
        }
        let (value, overflow) = timestamp.multipliedReportingOverflow(by: Int64(timeBase.num))
        self = overflow ? (timestamp < 0 ? .negativeInfinity : .positiveInfinity) : MediaTime(value: value, timescale: timeBase.den)
    }

    /// The time in a stream's time base, the nearest timestamp; "no
    /// timestamp" for a time that isn't a number.
    func timestamp(in timeBase: AVRational) -> Int64 {
        guard isNumeric else { return cffmpeg_format_no_timestamp() }
        return av_rescale_q(value, AVRational(num: 1, den: timescale), timeBase)
    }
}
