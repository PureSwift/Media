import CFFmpegFormat
import MediaCore

/// Something a file says of itself or of one of its tracks: its title, who
/// made it, where it was recorded.
///
/// From an MP4 or QuickTime file, tags are read from its own boxes: each
/// has the key the file has, says which of the three ways to store them it
/// was in, and in what language. From any other file they are libavformat's,
/// which gives those it knows its own names in place of the file's: a
/// `TIT2` in an ID3 tag is `title`. It doesn't say whether an MP3 file's are
/// from ID3v1, ID3v2 or APE tags, all of which are `.id3` here, nor whether
/// a WAV, AIFF or FLAC file's are from an ID3 tag in it: those are `.other`,
/// as Matroska's, Ogg's and the rest's are.
public struct MediaTag: Hashable, Sendable {

    /// Which names a key is one of.
    public enum KeySpace: Hashable, Sendable {
        /// Four characters, as QuickTime's user data has: `©nam`; and 3GPP's
        /// in the same place: `titl`.
        case quickTimeUserData
        /// Reverse-DNS names: `com.apple.quicktime.title`.
        case quickTimeMetadata
        /// Four characters as iTunes writes in MP4: `©nam`, `aART`; and its
        /// free-form ones, `----:com.apple.iTunes:iTunNORM`.
        case iTunes
        /// An MP3 or AAC file's tag.
        case id3
        /// Any other: Matroska's, Ogg's, a WAV file's.
        case other
    }

    public enum Value: Hashable, Sendable {
        case text(String)
        case integer(Int64)
        case real(Double)
        /// Bytes this library doesn't read, as the file has them.
        case data([UInt8])
    }

    /// As the file has it, but for what libavformat names itself.
    public var key: String

    public var keySpace: KeySpace

    /// Its language, as an ISO 639-2 code, when the file says: the
    /// terminological one where there are two (`fra`, not `fre`).
    public var language: String?

    public var value: Value

    public init(key: String, keySpace: KeySpace = .other, language: String? = nil, value: Value) {
        self.key = key
        self.keySpace = keySpace
        self.language = language
        self.value = value
    }

    /// The name libavformat has for it in any file, `title` or
    /// `album_artist`, by which tags from different files compare; nil for
    /// one it has none for.
    public var name: String? {
        switch keySpace {
        case .quickTimeUserData, .iTunes:
            return MediaTag.names[key]
        case .quickTimeMetadata:
            let prefix = "com.apple.quicktime."
            let last = key.hasPrefix(prefix) ? String(key.dropFirst(prefix.count)) : key
            return MediaTag.metadataNames[last] ?? (MediaTag.commonNames.contains(last) ? last : nil)
        case .id3, .other:
            let lowercased = key.lowercased()
            return MediaTag.commonNames.contains(lowercased) ? lowercased : nil
        }
    }

    /// Its value as text; nil for bytes.
    public var text: String? {
        switch value {
        case .text(let text): text
        case .integer(let integer): String(integer)
        case .real(let real): String(real)
        case .data: nil
        }
    }

    /// The four-character keys libavformat has names for.
    private static let names: [String: String] = [
        "©nam": "title", "titl": "title", "©ART": "artist", "perf": "artist", "©prf": "performers", "aART": "album_artist",
        "©alb": "album", "albm": "album", "©cmt": "comment", "©day": "date", "yrrc": "date", "©gen": "genre", "gnre": "genre",
        "©wrt": "composer", "©com": "composer", "©aut": "author", "auth": "author", "©too": "encoder", "©swr": "encoder",
        "©enc": "encoder", "cprt": "copyright", "©cpy": "copyright", "desc": "description", "dscp": "description",
        "©des": "description", "ldes": "synopsis", "©lyr": "lyrics", "©grp": "grouping", "trkn": "track", "©trk": "track",
        "disk": "disc", "©dis": "disclaimer", "©dir": "director", "©prd": "producer", "©mak": "make", "©mod": "model",
        "©xyz": "location", "loci": "location", "©key": "keywords", "keyw": "keywords", "©inf": "information", "©req": "playback_requirements",
        "©src": "original_source", "©fmt": "original_format", "©wrn": "warning", "©hst": "host_computer", "©url": "URL",
        "tvsh": "show", "tven": "episode_id", "tvnn": "network", "tvsn": "season_number", "tves": "episode_sort",
        "purd": "purchase_date", "catg": "category", "cpil": "compilation", "pgap": "gapless_playback", "stik": "media_type",
        "hdvd": "hd_video", "rtng": "rating", "tmpo": "tmpo", "sonm": "sort_name", "soar": "sort_artist", "soaa": "sort_album_artist",
        "soal": "sort_album", "soco": "sort_composer", "sosn": "sort_show", "name": "title",
    ]

    /// Those of `com.apple.quicktime.` with another name.
    private static let metadataNames: [String: String] = [
        "creationdate": "date", "year": "date", "software": "encoder", "location.ISO6709": "location", "displayname": "title",
    ]

    private static let commonNames: Set<String> = Set(names.values).union([
        "encoded_by", "performer", "publisher", "service_name", "service_provider", "language", "filename",
    ])

    /// What libavformat is to write it as; nil for what it can't.
    /// `asMetadata` is for a QuickTime file whose tags have any key.
    func dictionaryEntry(asMetadata: Bool) -> (key: String, value: String)? {
        guard let text else { return nil }
        let base = asMetadata && keySpace == .quickTimeMetadata ? key : name ?? key
        return (base, text)
    }
}

/// A picture that goes with a file: an album's cover, a film's poster.
public struct MediaArtwork: Equatable, Sendable {

    /// The picture's file: a JPEG's or PNG's bytes.
    public var data: BlockBuffer

    /// What it is: `image/jpeg`, `image/png`.
    public var mimeType: String

    public init(data: BlockBuffer, mimeType: String) {
        self.data = data
        self.mimeType = mimeType
    }

    private static let codecs: [(AVCodecID, String)] = [
        (AV_CODEC_ID_MJPEG, "image/jpeg"),
        (AV_CODEC_ID_PNG, "image/png"),
        (AV_CODEC_ID_GIF, "image/gif"),
        (AV_CODEC_ID_BMP, "image/bmp"),
        (AV_CODEC_ID_WEBP, "image/webp"),
        (AV_CODEC_ID_TIFF, "image/tiff"),
    ]

    /// Artwork a QuickTime file has as metadata: JPEG or PNG, as its first
    /// bytes say; nil for a tag that isn't that.
    init?(_ tag: MediaTag) {
        guard tag.keySpace == .quickTimeMetadata, tag.key == MovieEdits.artworkKey, case .data(let bytes) = tag.value else { return nil }
        if bytes.starts(with: [0xFF, 0xD8]) {
            self.init(data: BlockBuffer(bytes: bytes), mimeType: "image/jpeg")
        } else if bytes.starts(with: [0x89, 0x50, 0x4E, 0x47]) {
            self.init(data: BlockBuffer(bytes: bytes), mimeType: "image/png")
        } else {
            return nil
        }
    }

    static func mimeType(of codec: AVCodecID) -> String {
        codecs.first { $0.0 == codec }?.1 ?? "application/octet-stream"
    }

    /// Nil for a kind that isn't written.
    var codec: AVCodecID? {
        switch mimeType {
        case "image/jpeg": AV_CODEC_ID_MJPEG
        case "image/png": AV_CODEC_ID_PNG
        default: nil
        }
    }

    /// The picture's size, from its header, which an MP4's track for it must
    /// have; nil where it can't be found.
    var size: (width: Int, height: Int)? {
        data.withUnsafeBytes { bytes in
            func number(at offset: Int, count: Int) -> Int {
                bytes[offset..<offset + count].reduce(0) { $0 << 8 | Int($1) }
            }
            // A PNG's first chunk is its header.
            if bytes.starts(with: [0x89, 0x50, 0x4E, 0x47]) {
                return bytes.count >= 24 ? (number(at: 16, count: 4), number(at: 20, count: 4)) : nil
            }
            guard bytes.starts(with: [0xFF, 0xD8]) else { return nil }
            // A JPEG's is in the first of the segments that start a frame.
            var offset = 2
            while offset + 9 <= bytes.count, bytes[offset] == 0xFF {
                let marker = bytes[offset + 1]
                if marker == 0xFF {
                    offset += 1
                } else if 0xC0...0xCF ~= marker, ![0xC4, 0xC8, 0xCC].contains(marker) {
                    return (number(at: offset + 7, count: 2), number(at: offset + 5, count: 2))
                } else {
                    offset += 2 + number(at: offset + 2, count: 2)
                }
            }
            return nil
        }
    }
}

/// A named part of a file, to go to.
public struct MediaChapter: Hashable, Sendable {

    public var title: String

    public var range: MediaTimeRange

    public init(title: String, range: MediaTimeRange) {
        self.title = title
        self.range = range
    }
}

/// What a file says a track is for.
public struct TrackDisposition: OptionSet, Hashable, Sendable {

    public var rawValue: Int32

    public init(rawValue: Int32) {
        self.rawValue = rawValue
    }

    /// To be played unless another is chosen.
    public static let `default` = TrackDisposition(rawValue: 1 << 0)
    /// In another language than the original.
    public static let dub = TrackDisposition(rawValue: 1 << 1)
    /// In the original language.
    public static let original = TrackDisposition(rawValue: 1 << 2)
    public static let comment = TrackDisposition(rawValue: 1 << 3)
    public static let lyrics = TrackDisposition(rawValue: 1 << 4)
    public static let karaoke = TrackDisposition(rawValue: 1 << 5)
    /// Subtitles to show even when none are chosen.
    public static let forced = TrackDisposition(rawValue: 1 << 6)
    public static let hearingImpaired = TrackDisposition(rawValue: 1 << 7)
    public static let visualImpaired = TrackDisposition(rawValue: 1 << 8)
    /// Not video but the file's artwork, as one picture.
    public static let attachedPicture = TrackDisposition(rawValue: 1 << 10)
    public static let captions = TrackDisposition(rawValue: 1 << 16)
    public static let descriptions = TrackDisposition(rawValue: 1 << 17)

    /// Those above: libavformat has others.
    static let known: TrackDisposition = [
        .default, .dub, .original, .comment, .lyrics, .karaoke, .forced, .hearingImpaired, .visualImpaired, .attachedPicture,
        .captions, .descriptions,
    ]
}

// MARK: - Languages

/// ISO 639-2's languages with two codes: the bibliographic, which Matroska
/// has, and the terminological, which MP4 does.
private let bibliographic = [
    "alb": "sqi", "arm": "hye", "baq": "eus", "bur": "mya", "chi": "zho", "cze": "ces", "dut": "nld", "fre": "fra", "geo": "kat",
    "ger": "deu", "gre": "ell", "ice": "isl", "mac": "mkd", "mao": "mri", "may": "msa", "per": "fas", "rum": "ron", "slo": "slk",
    "tib": "bod", "wel": "cym",
]

/// The terminological code of a language, by either.
func terminological(_ language: String) -> String {
    bibliographic[language] ?? language
}

/// The code libavformat's QuickTime muxer knows a language by, of the two,
/// where it knows it by one: another is lost.
func quickTimeLanguage(_ language: String) -> String {
    let known = ["deu": "ger", "nld": "dut", "ell": "gre", "isl": "ice", "zho": "chi"]
    let code = terminological(language)
    return known[code] ?? code
}

// MARK: - libavformat's dictionaries

/// A dictionary's entries, in order.
func entries(of dictionary: OpaquePointer?) -> [(key: String, value: String)] {
    var entries: [(key: String, value: String)] = []
    var entry: UnsafePointer<AVDictionaryEntry>?
    while let next = av_dict_iterate(dictionary, entry) {
        entries.append((String(cString: next.pointee.key), String(cString: next.pointee.value)))
        entry = next
    }
    return entries
}

extension MediaTag {

    /// The tags in a libavformat dictionary, which gives a translation the
    /// key with the language after it, `title-fra`, and says one of them
    /// without.
    static func tags(in dictionary: OpaquePointer?, keySpace: KeySpace) -> [MediaTag] {
        let entries = entries(of: dictionary).filter { !["creation_time", "language"].contains($0.key.lowercased()) }
        // Matroska's come back in capitals, but not always their defaults.
        let spellings = Dictionary(entries.map { ($0.key.lowercased(), $0.key) }, uniquingKeysWith: { first, _ in first })
        var tags: [MediaTag] = []
        for (key, value) in entries {
            let suffix = key.suffix(4)
            let base = String(key.dropLast(4))
            if key.utf8.count > 4, suffix.first == "-", suffix.dropFirst().allSatisfy({ ("a"..."z").contains($0) }),
               keySpace == .id3 || spellings[base.lowercased()] != nil {
                let language = String(suffix.dropFirst())
                // In place of the one that says the same without a language.
                tags.removeAll { $0.key.lowercased() == base.lowercased() && $0.language == nil && $0.value == .text(value) }
                tags.append(MediaTag(key: spellings[base.lowercased()] ?? base, keySpace: keySpace,
                                     language: language == "und" ? nil : terminological(language), value: .text(value)))
            } else if !tags.contains(where: { $0.key == key && $0.value == .text(value) }) {
                tags.append(MediaTag(key: key, keySpace: keySpace, value: .text(value)))
            }
        }
        return tags
    }
}

/// A `creation_time`, since 1970, to the microsecond.
func creationTime(in dictionary: OpaquePointer?) -> MediaTime? {
    guard let text = av_dict_get(dictionary, "creation_time", nil, 0)?.pointee.value.map({ String(cString: $0) }) else { return nil }
    var microseconds: Int64 = 0
    // Some files have it more than once, which libavformat joins.
    let first = String(text.prefix { $0 != ";" })
    guard av_parse_time(&microseconds, first, 0) >= 0 else { return nil }
    return MediaTime(value: microseconds, timescale: 1_000_000)
}

/// A time since 1970 as ISO 8601 has it, in UTC, as libavformat reads it.
func dateString(_ time: MediaTime) -> String? {
    let time = time.converted(to: 1_000_000, rounding: .towardNegativeInfinity)
    guard time.isNumeric else { return nil }
    func floor(_ a: Int64, _ b: Int64) -> (Int64, Int64) {
        let (quotient, remainder) = a.quotientAndRemainder(dividingBy: b)
        return remainder < 0 ? (quotient - 1, remainder + b) : (quotient, remainder)
    }
    let (seconds, microsecond) = floor(time.value, 1_000_000)
    let (days, second) = floor(seconds, 86400)
    // Days to a date, in years that start in March, so that a leap day is
    // the last, and in the 400 years after which the calendar repeats.
    let (era, dayOfEra) = floor(days + 719_468, 146_097)
    let yearOfEra = (dayOfEra - dayOfEra / 1460 + dayOfEra / 36524 - dayOfEra / 146_096) / 365
    let dayOfYear = dayOfEra - (365 * yearOfEra + yearOfEra / 4 - yearOfEra / 100)
    let monthFromMarch = (5 * dayOfYear + 2) / 153
    let day = dayOfYear - (153 * monthFromMarch + 2) / 5 + 1
    let month = monthFromMarch < 10 ? monthFromMarch + 3 : monthFromMarch - 9
    let year = yearOfEra + era * 400 + (month <= 2 ? 1 : 0)
    guard (0...9999).contains(year) else { return nil }
    func padded(_ value: Int64, _ width: Int) -> String {
        let digits = String(value)
        return String(repeating: "0", count: max(width - digits.count, 0)) + digits
    }
    return "\(padded(year, 4))-\(padded(month, 2))-\(padded(day, 2))T\(padded(second / 3600, 2)):\(padded(second / 60 % 60, 2)):"
        + "\(padded(second % 60, 2)).\(padded(microsecond, 6))Z"
}
