/// What this library knows of a codec: the codes files give it, and the
/// name FFmpeg looks it up by.
///
/// The one place codecs are listed. FFmpeg's own numbers for them differ
/// between its versions, and a version may lack one, so the libraries over
/// it find each by name.
package struct CodecEntry: Sendable {

    /// Something a decoder or a file needs to be told of the codec, besides
    /// its number.
    package struct Needs: OptionSet, Sendable {

        package var rawValue: UInt8

        package init(rawValue: UInt8) { self.rawValue = rawValue }

        /// The code itself: it says how the samples are coded.
        package static let code = Needs(rawValue: 1 << 0)

        /// How many bits a pixel or a sample is coded in.
        package static let depth = Needs(rawValue: 1 << 1)

        /// How many bytes a packet of sound takes.
        package static let packetSize = Needs(rawValue: 1 << 2)
    }

    /// The code it's given when the file has none of `kinds`.
    package let type: CodecType

    /// FFmpeg's name for it.
    package let ffmpegName: String

    /// What people call it.
    package let name: String

    /// Codes that say more than `type` does, each with what people call
    /// that kind: a track keeps the one its file has.
    package let kinds: [(type: CodecType, name: String)]

    /// Codes that mean the same as `type`, which a track is given instead.
    package let aliases: [CodecType]

    package let needs: Needs

    private init(
        _ type: CodecType, _ ffmpegName: String, _ name: String, kinds: [(type: CodecType, name: String)] = [], aliases: [CodecType] = [],
        needs: Needs = []
    ) {
        (self.type, self.ffmpegName, self.name) = (type, ffmpegName, name)
        (self.kinds, self.aliases, self.needs) = (kinds, aliases, needs)
    }

    /// The code for this codec in a file whose own for it is `tag`.
    package func type(taggedAs tag: CodecType) -> CodecType {
        kinds.contains { $0.type == tag } ? tag : type
    }

    // MARK: Finding

    /// The entry a code is in.
    package static func entry(for type: CodecType) -> CodecEntry? { byType[type] }

    /// The entry for the codec FFmpeg calls this.
    package static func entry(ffmpegName: String) -> CodecEntry? { byName[ffmpegName] }

    private static let byName = Dictionary(uniqueKeysWithValues: all.map { ($0.ffmpegName, $0) })

    private static let byType = Dictionary(
        all.flatMap { entry in ([entry.type] + entry.kinds.map(\.type) + entry.aliases).map { ($0, entry) } },
        uniquingKeysWith: { first, _ in first }
    )

    // MARK: The codecs

    package static let all: [CodecEntry] = video + pictures + audio + text

    private static let video: [CodecEntry] = [
        CodecEntry(.h264, "h264", "H.264", aliases: ["avc3"]),
        CodecEntry(.hevc, "hevc", "H.265", aliases: ["hev1"]),
        CodecEntry(.av1, "av1", "AV1"),
        CodecEntry(.vp8, "vp8", "VP8"),
        CodecEntry(.vp9, "vp9", "VP9"),
        CodecEntry(.mpeg4Video, "mpeg4", "MPEG-4 Video"),
        CodecEntry(.mpeg2Video, "mpeg2video", "MPEG-2 Video"),
        CodecEntry(.mpeg1Video, "mpeg1video", "MPEG-1 Video", aliases: ["mpeg", "m1v "]),
        CodecEntry(.h261, "h261", "H.261", aliases: ["H261"]),
        CodecEntry(.h263, "h263", "H.263", aliases: ["s263", "H263"]),
        CodecEntry(.vc1, "vc1", "VC-1", aliases: ["WVC1"]),
        CodecEntry(.theora, "theora", "Theora"),
        CodecEntry(.jpeg, "mjpeg", "JPEG", kinds: [(.motionJPEGA, "Motion JPEG A")], aliases: ["dmb1"]),
        CodecEntry(.motionJPEGB, "mjpegb", "Motion JPEG B"),
        CodecEntry(.proRes422, "prores", "Apple ProRes 422", kinds: [
            (.proRes422Proxy, "Apple ProRes 422 Proxy"),
            (.proRes422LT, "Apple ProRes 422 LT"),
            (.proRes422HQ, "Apple ProRes 422 HQ"),
            (.proRes4444, "Apple ProRes 4444"),
            (.proRes4444XQ, "Apple ProRes 4444 XQ"),
        ], needs: .code),
        CodecEntry(.cinepak, "cinepak", "Cinepak", needs: .depth),
        CodecEntry(.sorensonVideo, "svq1", "Sorenson Video", aliases: ["svq1", "svqi"]),
        CodecEntry(.sorensonVideo3, "svq3", "Sorenson Video 3"),
        CodecEntry(.animation, "qtrle", "Animation", needs: .depth),
        CodecEntry(.graphics, "smc", "Graphics", needs: .depth),
        CodecEntry(.appleVideo, "rpza", "Video"),
        CodecEntry(.planarRGB, "8bps", "Planar RGB", needs: .depth),
        CodecEntry(.quickDraw, "qdraw", "QuickDraw", needs: .depth),
        CodecEntry(.dv, "dvvideo", "DV", kinds: [
            ("dvcp", "DV - PAL"),
            ("dvpp", "DVCPRO - PAL"),
            ("dv5n", "DVCPRO50 - NTSC"),
            ("dv5p", "DVCPRO50 - PAL"),
            ("dvhp", "DVCPRO HD 720p60"),
            ("dvhq", "DVCPRO HD 720p50"),
            ("dvh1", "DVCPRO HD"),
            ("dvh2", "DVCPRO HD 1080p25"),
            ("dvh3", "DVCPRO HD 1080p30"),
            ("dvh4", "DVCPRO HD"),
            ("dvh5", "DVCPRO HD 1080i50"),
            ("dvh6", "DVCPRO HD 1080i60"),
        ]),
        CodecEntry(.indeo3, "indeo3", "Intel Indeo 3", aliases: ["IV31"]),
        CodecEntry(.indeo4, "indeo4", "Intel Indeo 4"),
        CodecEntry(.indeo5, "indeo5", "Intel Indeo 5"),
        CodecEntry(.microsoftVideo1, "msvideo1", "Microsoft Video 1", aliases: ["msvc", "MSVC", "cram"], needs: .depth),
        CodecEntry(.microsoftRLE, "msrle", "Microsoft RLE", needs: .depth),
        CodecEntry(.rawVideo, "rawvideo", "Uncompressed", kinds: [
            (.uyvy422, "Uncompressed 4:2:2 (2vuy)"),
            (.yuyv422, "Uncompressed 4:2:2 (yuvs)"),
            (.componentVideo, "Component Video"),
        ], needs: [.code, .depth]),
        CodecEntry(.v210, "v210", "Uncompressed 10-bit 4:2:2"),
        CodecEntry(.r210, "r210", "Uncompressed 10-bit RGB"),
    ]

    private static let pictures: [CodecEntry] = [
        CodecEntry(.png, "png", "PNG"),
        CodecEntry(.tiff, "tiff", "TIFF"),
        CodecEntry(.bmp, "bmp", "BMP"),
        CodecEntry(.gif, "gif", "GIF"),
    ]

    private static let audio: [CodecEntry] = [
        CodecEntry(.aac, "aac", "AAC"),
        CodecEntry(.opus, "opus", "Opus"),
        CodecEntry(.mp3, "mp3", "MP3", aliases: ["mp3 "]),
        CodecEntry(.mp2, "mp2", "MPEG-1 Audio Layer II"),
        CodecEntry(.flac, "flac", "FLAC"),
        CodecEntry(.vorbis, "vorbis", "Vorbis"),
        CodecEntry(.ac3, "ac3", "AC-3"),
        CodecEntry(.eac3, "eac3", "Enhanced AC-3"),
        CodecEntry(.alac, "alac", "Apple Lossless"),
        CodecEntry(.ima4, "adpcm_ima_qt", "IMA 4:1", needs: .packetSize),
        CodecEntry(.imaWAV, "adpcm_ima_wav", "IMA ADPCM", needs: [.packetSize, .depth]),
        CodecEntry(.microsoftADPCM, "adpcm_ms", "Microsoft ADPCM", needs: [.packetSize, .depth]),
        CodecEntry(.uLaw, "pcm_mulaw", "µ-law 2:1"),
        CodecEntry(.aLaw, "pcm_alaw", "A-law 2:1"),
        CodecEntry(.mace3, "mace3", "MACE 3:1", needs: .packetSize),
        CodecEntry(.mace6, "mace6", "MACE 6:1", needs: .packetSize),
        CodecEntry(.qDesign, "qdmc", "QDesign Music", needs: .packetSize),
        CodecEntry(.qDesign2, "qdm2", "QDesign Music 2", needs: .packetSize),
        CodecEntry(.pureVoice, "qcelp", "Qualcomm PureVoice", aliases: ["Qclq", "sqcp"], needs: .packetSize),
        CodecEntry(.amrNarrowband, "amr_nb", "AMR Narrowband"),
        CodecEntry(.amrWideband, "amr_wb", "AMR Wideband"),
        CodecEntry(.gsm, "gsm", "GSM 6.10", needs: .packetSize),
    ]

    private static let text: [CodecEntry] = [
        CodecEntry("tx3g", "mov_text", "3GPP Timed Text"),
        CodecEntry("wvtt", "webvtt", "WebVTT"),
        CodecEntry("srt ", "subrip", "SubRip"),
    ]
}

extension CodecType {

    /// What people call the codec, such as "Cinepak" or "Apple ProRes 422
    /// HQ"; nil for a code this library doesn't know.
    public var name: String? {
        guard self != .linearPCM else { return "Linear PCM" }
        guard let entry = CodecEntry.entry(for: self) else { return nil }
        return entry.kinds.first { $0.type == self }?.name ?? entry.name
    }
}

extension PCMLayout {

    /// FFmpeg's name for the codec of samples stored this way.
    package var ffmpegName: String {
        let type = switch sampleType {
        case .signedInteger: "s"
        case .unsignedInteger: "u"
        case .float: "f"
        }
        let order = bitsPerSample <= 8 ? "" : isBigEndian ? "be" : "le"
        return "pcm_\(type)\(bitsPerSample)\(order)\(isInterleaved ? "" : "_planar")"
    }

    /// Every way of storing samples FFmpeg may have a codec for, those with
    /// channels interleaved first.
    package static let all: [PCMLayout] = [true, false].flatMap { isInterleaved in
        ([(.signedInteger, [8, 16, 24, 32, 64]), (.unsignedInteger, [8, 16, 24, 32]), (.float, [16, 24, 32, 64])] as [(SampleType, [Int])])
            .flatMap { type, sizes in
                sizes.flatMap { bits in
                    (bits <= 8 ? [false] : [false, true]).map {
                        PCMLayout(sampleType: type, bitsPerSample: bits, isInterleaved: isInterleaved, isBigEndian: $0)
                    }
                }
            }
    }

    /// The way samples of the codec FFmpeg calls this are stored; nil for a
    /// codec that isn't linear PCM.
    package init?(ffmpegName: String) {
        guard ffmpegName.hasPrefix("pcm_"), let layout = PCMLayout.all.first(where: { $0.ffmpegName == ffmpegName }) else { return nil }
        self = layout
    }
}

// MARK: - Pixels

/// How the pixels of uncompressed video are laid out in a QuickTime file, by
/// FFmpeg's names.
package struct RawPixels: Sendable {

    package let type: CodecType

    package let bitsPerPixel: Int

    package let ffmpegName: String

    package static let all: [RawPixels] = [
        RawPixels(type: .rawVideo, bitsPerPixel: 24, ffmpegName: "rgb24"),
        RawPixels(type: .rawVideo, bitsPerPixel: 32, ffmpegName: "argb"),
        RawPixels(type: .rawVideo, bitsPerPixel: 16, ffmpegName: "rgb555be"),
        RawPixels(type: .rawVideo, bitsPerPixel: 40, ffmpegName: "gray"),
        RawPixels(type: .uyvy422, bitsPerPixel: 16, ffmpegName: "uyvy422"),
        RawPixels(type: .yuyv422, bitsPerPixel: 16, ffmpegName: "yuyv422"),
        RawPixels(type: .componentVideo, bitsPerPixel: 16, ffmpegName: "yuyv422"),
    ]
}

extension CodecType {

    /// The kind of DV pictures of a height are, in the pixels FFmpeg calls
    /// this, at a rate; nil for none.
    package static func dv(height: Int, ffmpegPixelFormat: String, frameRate: Double) -> CodecType? {
        switch (height, ffmpegPixelFormat) {
        case (480, "yuv411p"): .dv
        case (480, "yuv422p"): "dv5n"
        case (576, "yuv420p"): "dvcp"
        case (576, "yuv411p"): "dvpp"
        case (576, "yuv422p"): "dv5p"
        case (720, _) where frameRate > 0: frameRate < 55 ? "dvhq" : "dvhp"
        case (1080, _) where frameRate > 0: frameRate < 27 ? "dvh5" : "dvh6"
        default: nil
        }
    }
}
