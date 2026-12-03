import CFFmpeg
import MediaCore
import PixelBuffers

// Media's codecs, pixel formats and color as FFmpeg's, and back.

extension CodecType {

    /// libavcodec's codec for this one.
    var codecID: AVCodecID? {
        switch self {
        case .h264, "avc3": AV_CODEC_ID_H264
        case .hevc, "hev1": AV_CODEC_ID_HEVC
        case .av1: AV_CODEC_ID_AV1
        case .vp8: AV_CODEC_ID_VP8
        case .vp9: AV_CODEC_ID_VP9
        case .mpeg4Video: AV_CODEC_ID_MPEG4
        case .mpeg2Video: AV_CODEC_ID_MPEG2VIDEO
        case .mpeg1Video: AV_CODEC_ID_MPEG1VIDEO
        case .h263, "s263": AV_CODEC_ID_H263
        case .vc1, "WVC1": AV_CODEC_ID_VC1
        case .theora: AV_CODEC_ID_THEORA
        case .jpeg: AV_CODEC_ID_MJPEG
        case .proRes422: AV_CODEC_ID_PRORES
        default: nil
        }
    }
}

extension PixelFormat {

    /// The pixel format FFmpeg calls this one.
    var ffmpegFormat: AVPixelFormat? {
        switch self {
        case .i420: return AV_PIX_FMT_YUV420P
        case .nv12: return AV_PIX_FMT_NV12
        case .p010: return AV_PIX_FMT_P010LE
        case .bgra8: return AV_PIX_FMT_BGRA
        case .rgba8: return AV_PIX_FMT_RGBA
        case .gray8: return AV_PIX_FMT_GRAY8
        default:
            // Any other is FFmpeg's own, by the name FFmpeg gives it.
            let format = av_get_pix_fmt(name)
            return format != AV_PIX_FMT_NONE && PixelFormat(described: format) == self ? format : nil
        }
    }

    /// The format of FFmpeg's pixel format; nil for one not in memory. Full-range
    /// JPEG YUV is I420, with its range in the color.
    init?(ffmpeg format: AVPixelFormat) {
        switch format {
        case AV_PIX_FMT_YUV420P, AV_PIX_FMT_YUVJ420P: self = .i420
        case AV_PIX_FMT_NV12: self = .nv12
        case AV_PIX_FMT_P010LE: self = .p010
        case AV_PIX_FMT_BGRA: self = .bgra8
        case AV_PIX_FMT_RGBA: self = .rgba8
        case AV_PIX_FMT_GRAY8: self = .gray8
        default: self.init(described: format)
        }
    }

    /// Any pixel format FFmpeg keeps in memory in whole bytes, as FFmpeg
    /// describes it, by FFmpeg's name: 4:4:4 and 4:2:2 YUV, 10-bit and
    /// 12-bit YUV, planar RGB, and the rest. Nil for hardware surfaces,
    /// palettes and formats of single bits.
    init?(described format: AVPixelFormat) {
        guard let descriptor = av_pix_fmt_desc_get(format) else { return nil }
        let flags = descriptor.pointee.flags
        guard flags & UInt64(AV_PIX_FMT_FLAG_HWACCEL | AV_PIX_FMT_FLAG_PAL | AV_PIX_FMT_FLAG_BITSTREAM) == 0 else { return nil }
        let count = Int(descriptor.pointee.nb_components)
        let components = withUnsafeBytes(of: descriptor.pointee.comp) {
            Array($0.bindMemory(to: AVComponentDescriptor.self).prefix(count))
        }
        let isRGB = flags & UInt64(AV_PIX_FMT_FLAG_RGB) != 0
        let planeCount = (components.map { Int($0.plane) }.max() ?? -1) + 1
        var planes: [Plane] = []
        for plane in 0..<planeCount {
            // A plane's first component steps by the plane's element.
            guard let first = components.firstIndex(where: { Int($0.plane) == plane }), components[first].step > 0 else {
                return nil
            }
            let isChroma = !isRGB && count >= 3 && (first == 1 || first == 2)
            planes.append(Plane(
                bytesPerElement: Int(components[first].step),
                horizontalSubsampling: isChroma ? 1 << Int(descriptor.pointee.log2_chroma_w) : 1,
                verticalSubsampling: isChroma ? 1 << Int(descriptor.pointee.log2_chroma_h) : 1
            ))
        }
        guard !planes.isEmpty, let name = descriptor.pointee.name else { return nil }
        self.init(
            name: String(cString: name), planes: planes, isYUV: !isRGB && count >= 3,
            bitsPerComponent: Int(components[0].depth), componentShift: Int(components[0].shift)
        )
    }
}

public extension PixelFormat {

    /// FFmpeg's pixel format of this name, as `ffmpeg -pix_fmts` lists
    /// them: `yuv444p`, `yuv420p10le`, `gbrp`. Nil for a name FFmpeg
    /// doesn't know, or a format not in memory.
    init?(ffmpegName name: String) {
        let format = av_get_pix_fmt(name)
        guard format != AV_PIX_FMT_NONE else { return nil }
        self.init(ffmpeg: format)
    }
}

/// Whether a format is one of JPEG's full-range YUV ones.
private func isJPEG(_ format: AVPixelFormat) -> Bool {
    [AV_PIX_FMT_YUVJ420P, AV_PIX_FMT_YUVJ422P, AV_PIX_FMT_YUVJ444P, AV_PIX_FMT_YUVJ440P, AV_PIX_FMT_YUVJ411P].contains(format)
}

/// FFmpeg's name for a pixel format.
func name(of format: AVPixelFormat) -> String {
    av_get_pix_fmt_name(format).map { String(cString: $0) } ?? "\(format.rawValue)"
}

extension ColorInfo {

    /// A frame's color. FFmpeg numbers primaries, transfer functions and
    /// matrices by H.273's code points, as this library does.
    init(frame: UnsafePointer<AVFrame>) {
        let primaries = UInt8(clamping: frame.pointee.color_primaries.rawValue)
        let transfer = UInt8(clamping: frame.pointee.color_trc.rawValue)
        let matrix = UInt8(clamping: frame.pointee.colorspace.rawValue)
        let chroma: ChromaLocation? = switch frame.pointee.chroma_location {
        case AVCHROMA_LOC_LEFT: .left
        case AVCHROMA_LOC_CENTER: .center
        case AVCHROMA_LOC_TOPLEFT: .topLeft
        default: nil
        }
        self.init(
            primaries: ColorPrimaries(rawValue: primaries),
            transferFunction: TransferFunction(rawValue: transfer),
            matrix: MatrixCoefficients(rawValue: matrix),
            range: frame.pointee.color_range == AVCOL_RANGE_JPEG || isJPEG(AVPixelFormat(rawValue: frame.pointee.format)) ? .full : .video,
            chromaLocation: chroma
        )
    }

    /// Gives an encoder's context this color.
    func apply(to context: UnsafeMutablePointer<AVCodecContext>) {
        context.pointee.color_primaries = AVColorPrimaries(rawValue: UInt32(primaries.rawValue))
        context.pointee.color_trc = AVColorTransferCharacteristic(rawValue: UInt32(transferFunction.rawValue))
        context.pointee.colorspace = AVColorSpace(rawValue: UInt32(matrix.rawValue))
        context.pointee.color_range = range == .full ? AVCOL_RANGE_JPEG : AVCOL_RANGE_MPEG
        context.pointee.chroma_sample_location = switch chromaLocation {
        case .left: AVCHROMA_LOC_LEFT
        case .center: AVCHROMA_LOC_CENTER
        case .topLeft: AVCHROMA_LOC_TOPLEFT
        case nil: AVCHROMA_LOC_UNSPECIFIED
        }
    }
}

extension MediaTime {

    /// The time in units of `1 / timescale`, as FFmpeg's timestamps are;
    /// FFmpeg's "no timestamp" for a time that isn't a number.
    func timestamp(in timescale: Int32) -> Int64 {
        let converted = converted(to: timescale)
        return converted.isNumeric ? converted.value : cffmpeg_no_timestamp()
    }

    /// A timestamp in units of `1 / timescale`; invalid for FFmpeg's "no
    /// timestamp".
    init(timestamp: Int64, timescale: Int32) {
        self = timestamp == cffmpeg_no_timestamp() ? .invalid : MediaTime(value: timestamp, timescale: timescale)
    }
}
