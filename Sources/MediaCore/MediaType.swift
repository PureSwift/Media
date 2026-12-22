/// What a track or a sample holds.
public enum MediaType: Hashable, Sendable {
    case video
    case audio
    /// Subtitles and captions.
    case text
    /// Timed metadata.
    case metadata
    /// Anything else, by its four-character code.
    case other(FourCharacterCode)
}

/// A four-character code, as media files and codecs name things: `avc1`,
/// `mp4a`. Its characters are the code's bytes, first to last.
public struct FourCharacterCode: RawRepresentable, Hashable, Sendable, ExpressibleByStringLiteral, CustomStringConvertible {

    public var rawValue: UInt32

    public init(rawValue: UInt32) {
        self.rawValue = rawValue
    }

    /// The code of four ASCII characters; spaces pad a shorter string, and
    /// characters past four are left out.
    public init(_ characters: String) {
        var bytes = Array(characters.utf8.prefix(4))
        while bytes.count < 4 { bytes.append(0x20) }
        rawValue = bytes.reduce(0) { $0 << 8 | UInt32($1) }
    }

    public init(stringLiteral value: String) {
        self.init(value)
    }

    /// The four characters; bytes that aren't printable ASCII as `?`.
    public var description: String {
        let bytes = (0..<4).map { UInt8(truncatingIfNeeded: rawValue >> (24 - 8 * $0)) }
        return String(decoding: bytes.map { (0x20..<0x7F).contains($0) ? $0 : 0x3F }, as: UTF8.self)
    }
}

/// The codec a sample's data is in, by the four-character code MP4 files
/// give it.
public struct CodecType: RawRepresentable, Hashable, Sendable, ExpressibleByStringLiteral, CustomStringConvertible {

    public var rawValue: FourCharacterCode

    public init(rawValue: FourCharacterCode) {
        self.rawValue = rawValue
    }

    public init(stringLiteral value: String) {
        self.init(rawValue: FourCharacterCode(value))
    }

    public var description: String { rawValue.description }

    // MARK: Video

    /// H.264, with its parameter sets in the format's `avcC`.
    public static let h264: CodecType = "avc1"
    /// H.265, with its parameter sets in the format's `hvcC`.
    public static let hevc: CodecType = "hvc1"
    public static let av1: CodecType = "av01"
    public static let vp8: CodecType = "vp08"
    public static let vp9: CodecType = "vp09"
    public static let mpeg4Video: CodecType = "mp4v"
    public static let mpeg2Video: CodecType = "mp2v"
    public static let mpeg1Video: CodecType = "mp1v"
    public static let h261: CodecType = "h261"
    public static let h263: CodecType = "h263"
    public static let vc1: CodecType = "vc-1"
    public static let theora: CodecType = "theo"
    public static let jpeg: CodecType = "jpeg"
    /// JPEG pictures of a field each, as QuickTime files have them.
    public static let motionJPEGA: CodecType = "mjpa"
    /// As Motion JPEG A, without JPEG's markers.
    public static let motionJPEGB: CodecType = "mjpb"
    public static let proRes422Proxy: CodecType = "apco"
    public static let proRes422LT: CodecType = "apcs"
    public static let proRes422: CodecType = "apcn"
    public static let proRes422HQ: CodecType = "apch"
    /// ProRes in 4:4:4, with alpha where there is some.
    public static let proRes4444: CodecType = "ap4h"
    public static let proRes4444XQ: CodecType = "ap4x"
    /// DV for NTSC, or DV whose file doesn't say which kind it is. A
    /// QuickTime file's other kinds keep their own codes, such as `dvcp`
    /// for PAL and `dv5n` for DVCPRO50.
    public static let dv: CodecType = "dvc "
    public static let cinepak: CodecType = "cvid"
    /// Sorenson Video, versions 1 and 2.
    public static let sorensonVideo: CodecType = "SVQ1"
    public static let sorensonVideo3: CodecType = "SVQ3"
    /// QuickTime's Animation: run lengths, without loss.
    public static let animation: CodecType = "rle "
    /// QuickTime's Graphics, of 256 colors.
    public static let graphics: CodecType = "smc "
    /// QuickTime's first codec, called Video.
    public static let appleVideo: CodecType = "rpza"
    /// Run lengths of each component by itself.
    public static let planarRGB: CodecType = "8BPS"
    /// QuickDraw pictures.
    public static let quickDraw: CodecType = "qdrw"
    public static let indeo3: CodecType = "IV32"
    public static let indeo4: CodecType = "IV41"
    public static let indeo5: CodecType = "IV50"
    public static let microsoftVideo1: CodecType = "CRAM"
    public static let microsoftRLE: CodecType = "WRLE"

    // MARK: Uncompressed video

    /// Uncompressed RGB, in as many bits a pixel as the format's
    /// `bitsPerPixel` says. Other files' uncompressed video has the code
    /// they give its pixels, such as `I420`.
    public static let rawVideo: CodecType = "raw "
    /// 8-bit 4:2:2, Cb first.
    public static let uyvy422: CodecType = "2vuy"
    /// 8-bit 4:2:2, luma first.
    public static let yuyv422: CodecType = "yuvs"
    /// 8-bit 4:2:2, luma first, with signed chroma.
    public static let componentVideo: CodecType = "yuv2"
    /// 10-bit 4:2:2.
    public static let v210: CodecType = "v210"
    /// 10-bit RGB.
    public static let r210: CodecType = "r210"

    // MARK: Still pictures

    public static let png: CodecType = "png "
    public static let tiff: CodecType = "tiff"
    public static let bmp: CodecType = "bmp "
    public static let gif: CodecType = "gif "

    // MARK: Audio

    /// AAC, with its AudioSpecificConfig in the format's magic cookie.
    public static let aac: CodecType = "mp4a"
    public static let opus: CodecType = "Opus"
    public static let mp3: CodecType = ".mp3"
    /// MPEG-1 Audio Layer II.
    public static let mp2: CodecType = ".mp2"
    public static let flac: CodecType = "fLaC"
    public static let vorbis: CodecType = "vorb"
    public static let ac3: CodecType = "ac-3"
    public static let eac3: CodecType = "ec-3"
    /// Apple Lossless.
    public static let alac: CodecType = "alac"
    /// IMA 4:1, as QuickTime and AIFF-C files have it.
    public static let ima4: CodecType = "ima4"
    /// IMA ADPCM, as WAV files have it.
    public static let imaWAV: CodecType = CodecType(rawValue: FourCharacterCode(rawValue: 0x6D73_0011))
    public static let microsoftADPCM: CodecType = CodecType(rawValue: FourCharacterCode(rawValue: 0x6D73_0002))
    /// G.711's µ-law.
    public static let uLaw: CodecType = "ulaw"
    /// G.711's A-law.
    public static let aLaw: CodecType = "alaw"
    public static let mace3: CodecType = "MAC3"
    public static let mace6: CodecType = "MAC6"
    /// QDesign Music, its first version.
    public static let qDesign: CodecType = "QDMC"
    public static let qDesign2: CodecType = "QDM2"
    /// Qualcomm PureVoice.
    public static let pureVoice: CodecType = "Qclp"
    public static let amrNarrowband: CodecType = "samr"
    public static let amrWideband: CodecType = "sawb"
    /// GSM 6.10.
    public static let gsm: CodecType = "agsm"
    /// Uncompressed samples, as the audio format describes them.
    public static let linearPCM: CodecType = "lpcm"
}
