import CFFmpegFormat
import MediaCore

/// What an MP4 or QuickTime file's boxes say that libavformat doesn't pass
/// on: its tags by their own keys, and what track headers have.
///
/// From ISO/IEC 14496-12 for the boxes, Apple's published QuickTime File
/// Format for user data and metadata, and 3GPP TS 26.244 for the tags 3GP
/// files have.
struct MovieBoxes {

    struct Track {
        var isEnabled = true
        var volume: Double = 1
        /// The tracks it names as its chapters', by their IDs in the file.
        var chapterTracks: [Int] = []
        var tags: [MediaTag] = []
    }

    var tags: [MediaTag] = []

    /// By their IDs in the file, which are libavformat's streams'.
    var tracks: [Int: Track] = [:]

    /// Reads the boxes, and leaves `io` where it was. Nil for a file that
    /// can't be read from anywhere in it, or has no movie box to read.
    init?(_ io: UnsafeMutablePointer<AVIOContext>) {
        guard cffmpeg_format_is_seekable(io) != 0 else { return nil }
        let position = avio_seek(io, 0, fromHere)
        let size = avio_size(io)
        guard position >= 0, size > 0 else { return nil }
        defer { _ = avio_seek(io, position, fromStart) }
        let file = File(io: io)
        var found = false
        file.forEachBox(in: 0..<size) { type, body in
            guard type == "moov" else { return true }
            found = true
            readMovie(file, body)
            return false
        }
        guard found else { return nil }
    }

    private mutating func readMovie(_ file: File, _ range: Range<Int64>) {
        file.forEachBox(in: range) { type, body in
            switch type {
            case "udta": tags += Self.userData(file, body)
            case "meta": tags += Self.metadata(file, body)
            case "trak": readTrack(file, body)
            default: break
            }
            return true
        }
    }

    private mutating func readTrack(_ file: File, _ range: Range<Int64>) {
        var track = Track()
        var id: Int?
        file.forEachBox(in: range) { type, body in
            switch type {
            case "tkhd":
                let bytes = file.bytes(body, limit: 104)
                guard let version = bytes.first else { break }
                // 64-bit dates and duration in version 1.
                let wide = version == 1 ? 12 : 0
                guard bytes.count >= 40 + wide else { break }
                track.isEnabled = bytes[3] & 1 != 0
                id = Int(number(bytes[(12 + wide * 2 / 3)...].prefix(4)))
                track.volume = Double(Int16(truncatingIfNeeded: number(bytes[(36 + wide)...].prefix(2)))) / 256
            case "tref":
                file.forEachBox(in: body) { type, body in
                    guard type == "chap" else { return true }
                    let bytes = file.bytes(body, limit: 4096)
                    track.chapterTracks += stride(from: 0, to: bytes.count - 3, by: 4).map { Int(number(bytes[$0..<$0 + 4])) }
                    return true
                }
            case "udta": track.tags += Self.userData(file, body)
            case "meta": track.tags += Self.metadata(file, body)
            default: break
            }
            return true
        }
        if let id { tracks[id] = track }
    }

    // MARK: User data

    private static func userData(_ file: File, _ range: Range<Int64>) -> [MediaTag] {
        var tags: [MediaTag] = []
        file.forEachBox(in: range) { type, body in
            if type == "meta" {
                tags += metadata(file, body)
            } else if type.hasPrefix("©") {
                // Strings one after another, each with its length and
                // language: one for each it's in.
                var bytes = file.bytes(body)[...]
                while bytes.count >= 4 {
                    let length = Int(number(bytes.prefix(2))), code = UInt16(number(bytes.dropFirst(2).prefix(2)))
                    bytes = bytes.dropFirst(4)
                    guard length <= bytes.count else { break }
                    tags.append(MediaTag(key: type, keySpace: .quickTimeUserData, language: language(code),
                                         value: .text(string(bytes.prefix(length), language: code))))
                    bytes = bytes.dropFirst(length)
                }
            } else if ["titl", "dscp", "cprt", "perf", "auth", "gnre", "albm"].contains(type) {
                // 3GPP's: version and flags, a language, and a string.
                let bytes = file.bytes(body)
                guard bytes.count >= 6 else { return true }
                let code = UInt16(number(bytes[4..<6]))
                tags.append(MediaTag(key: type, keySpace: .quickTimeUserData, language: language(code),
                                     value: .text(string(bytes[6...], language: 0x55C4))))
            } else if type == "name" {
                tags.append(MediaTag(key: type, keySpace: .quickTimeUserData, value: .text(string(file.bytes(body)[...], language: 0x55C4))))
            } else if type != "chpl" {
                // `chpl` is chapters, which libavformat reads.
                tags.append(MediaTag(key: type, keySpace: .quickTimeUserData, value: .data(file.bytes(body))))
            }
            return true
        }
        return tags
    }

    // MARK: Metadata

    /// A `meta` box's: iTunes's, or QuickTime's with its own list of keys.
    private static func metadata(_ file: File, _ range: Range<Int64>) -> [MediaTag] {
        // QuickTime's starts with its first box, and MP4's with a version.
        let start = file.bytes(range, limit: 8)
        guard start.count == 8 else { return [] }
        let body = fourCharacters(start[4..<8]) == "hdlr" ? range : range.lowerBound + 4..<range.upperBound
        var handler = "", keys: [String] = []
        var list: Range<Int64>?
        file.forEachBox(in: body) { type, body in
            switch type {
            case "hdlr":
                let bytes = file.bytes(body, limit: 12)
                if bytes.count == 12 { handler = fourCharacters(bytes[8..<12]) }
            case "keys":
                var bytes = file.bytes(body).dropFirst(8)
                while bytes.count >= 8 {
                    let size = Int(number(bytes.prefix(4)))
                    guard size >= 8, size <= bytes.count else { break }
                    keys.append(String(decoding: bytes.prefix(size).dropFirst(8), as: UTF8.self))
                    bytes = bytes.dropFirst(size)
                }
            case "ilst": list = body
            default: break
            }
            return true
        }
        guard let list, handler == "mdta" || handler == "mdir" else { return [] }
        var tags: [MediaTag] = []
        file.forEachBox(in: list) { type, body in
            var key = type
            if handler == "mdta" {
                // Its type is its key's number, from 1.
                let index = type.unicodeScalars.reduce(0) { $0 << 8 | Int($1.value) }
                guard index >= 1, index <= keys.count else { return true }
                key = keys[index - 1]
            } else if type == "covr" {
                // Artwork, which libavformat reads.
                return true
            }
            var mean = "", name = ""
            file.forEachBox(in: body) { child, body in
                switch child {
                case "mean": mean = String(decoding: file.bytes(body).dropFirst(4), as: UTF8.self)
                case "name": name = String(decoding: file.bytes(body).dropFirst(4), as: UTF8.self)
                case "data":
                    let bytes = file.bytes(body)
                    guard bytes.count >= 8 else { break }
                    if type == "----", handler == "mdir" { key = "----:\(mean):\(name)" }
                    let code = UInt16(number(bytes[6..<8]))
                    tags.append(MediaTag(
                        key: key, keySpace: handler == "mdta" ? .quickTimeMetadata : .iTunes,
                        language: code >= 0x400 ? language(code) : nil,
                        value: value(bytes[8...], type: Int(number(bytes[1..<4])), key: handler == "mdir" ? type : "")
                    ))
                default: break
                }
                return true
            }
            return true
        }
        return tags
    }

    /// A value by its type, as QuickTime numbers them.
    private static func value(_ bytes: ArraySlice<UInt8>, type: Int, key: String) -> MediaTag.Value {
        switch type {
        case 1: return .text(String(decoding: bytes, as: UTF8.self))
        case 2: return .text(utf16(bytes, bigEndian: true))
        case 21 where 1...8 ~= bytes.count, 65, 66, 67, 74:
            guard 1...8 ~= bytes.count else { break }
            // From its size, whatever it is, with its sign.
            let unused = 64 - bytes.count * 8
            return .integer(Int64(bitPattern: number(bytes) << unused) >> unused)
        case 22 where 1...8 ~= bytes.count, 75, 76, 77, 78:
            guard 1...8 ~= bytes.count, let value = Int64(exactly: number(bytes)) else { break }
            return .integer(value)
        case 23 where bytes.count == 4: return .real(Double(Float(bitPattern: UInt32(number(bytes)))))
        case 24 where bytes.count == 8: return .real(Double(bitPattern: number(bytes)))
        default: break
        }
        if key == "trkn" || key == "disk", bytes.count >= 6 {
            // Which of how many, as libavformat reads and writes them.
            let (index, count) = (number(bytes.dropFirst(2).prefix(2)), number(bytes.dropFirst(4).prefix(2)))
            return .text(count > 0 ? "\(index)/\(count)" : "\(index)")
        }
        return .data(Array(bytes))
    }

    // MARK: Text

    /// A big-endian number, of 8 bytes at most.
    private static func number(_ bytes: ArraySlice<UInt8>) -> UInt64 {
        bytes.reduce(0) { $0 << 8 | UInt64($1) }
    }

    private func number(_ bytes: ArraySlice<UInt8>) -> UInt64 { Self.number(bytes) }

    /// A box's type: each byte a character, so that `©`, which is 0xA9,
    /// is one.
    fileprivate static func fourCharacters(_ bytes: ArraySlice<UInt8>) -> String {
        String(String.UnicodeScalarView(bytes.map { Unicode.Scalar($0) }))
    }

    /// The first of the Macintosh's language codes, as QuickTime lists them.
    private static let macintoshLanguages = [
        "eng", "fra", "deu", "ita", "nld", "swe", "spa", "dan", "por", "nor", "heb", "jpn", "ara", "fin", "ell", "isl", "mlt", "tur",
        "hrv", "zho", "urd", "hin", "tha", "kor", "lit", "pol", "hun", "est", "lav",
    ]

    /// A language code: the Macintosh's, or an ISO 639-2 one in three
    /// letters of five bits.
    private static func language(_ code: UInt16) -> String? {
        guard code >= 0x400 else { return Int(code) < macintoshLanguages.count ? macintoshLanguages[Int(code)] : nil }
        let letters = [10, 5, 0].map { UInt8(code >> $0 & 0x1F) }
        guard code < 0x8000, letters.allSatisfy({ 1...26 ~= $0 }) else { return nil }
        let language = String(decoding: letters.map { $0 + 0x60 }, as: UTF8.self)
        return language == "und" ? nil : language
    }

    /// The upper half of Mac OS Roman, which strings in a Macintosh language
    /// of the Roman script are in.
    private static let roman = Array(
        "ÄÅÇÉÑÖÜáàâäãåçéèêëíìîïñóòôöõúùûü†°¢£§•¶ß®©™´¨≠ÆØ∞±≤≥¥µ∂∑∏π∫ªºΩæø¿¡¬√ƒ≈∆«»…\u{A0}ÀÃÕŒœ–—“”‘’÷◊ÿŸ⁄€‹›ﬁﬂ‡·‚„‰ÂÊÁËÈÍÎÏÌÓÔ\u{F8FF}ÒÚÛÙıˆ˜¯˘˙˚¸˝˛ˇ"
    )

    /// A string in the encoding its language says: UTF-8, or UTF-16 where it
    /// starts with a byte order mark, and Mac OS Roman for a Macintosh one.
    private static func string(_ bytes: ArraySlice<UInt8>, language code: UInt16) -> String {
        var bytes = bytes
        if code < 0x400, !bytes.allSatisfy({ $0 < 0x80 }) {
            return String(bytes.map { $0 < 0x80 ? Character(Unicode.Scalar($0)) : roman[Int($0) - 0x80] })
        }
        let mark = Array(bytes.prefix(2))
        if mark == [0xFE, 0xFF] { return utf16(bytes.dropFirst(2), bigEndian: true) }
        if mark == [0xFF, 0xFE] { return utf16(bytes.dropFirst(2), bigEndian: false) }
        while bytes.last == 0 { bytes.removeLast() }
        return String(decoding: bytes, as: UTF8.self)
    }

    private static func utf16(_ bytes: ArraySlice<UInt8>, bigEndian: Bool) -> String {
        let bytes = Array(bytes)
        var units = stride(from: 0, to: bytes.count - 1, by: 2).map { index in
            let (first, second) = (UInt16(bytes[index]), UInt16(bytes[index + 1]))
            return bigEndian ? first << 8 | second : second << 8 | first
        }
        while units.last == 0 { units.removeLast() }
        return String(decoding: units, as: UTF16.self)
    }

    // MARK: Boxes

    /// The file, read a box at a time: the samples and their tables, which
    /// are most of it, are passed over.
    private struct File {

        let io: UnsafeMutablePointer<AVIOContext>

        /// More than any tag is; one that says it's larger isn't read.
        static let largest: Int64 = 16 << 20

        /// The bytes in a range, or its first `limit`; none where they
        /// can't be read, fewer where the file ends.
        func bytes(_ range: Range<Int64>, limit: Int? = nil) -> [UInt8] {
            let count = limit.map { min(Int64($0), Int64(range.count)) } ?? Int64(range.count)
            guard count > 0, count <= File.largest, avio_seek(io, range.lowerBound, fromStart) >= 0 else { return [] }
            return Array(unsafeUninitializedCapacity: Int(count)) { buffer, read in
                read = max(Int(avio_read(io, buffer.baseAddress, Int32(count))), 0)
            }
        }

        /// Each box in a range, by its type and where its contents are,
        /// until `body` returns false or one doesn't fit.
        func forEachBox(in range: Range<Int64>, _ body: (String, Range<Int64>) -> Bool) {
            var offset = range.lowerBound
            while range.upperBound - offset >= 8 {
                let header = bytes(offset..<min(offset + 16, range.upperBound))
                guard header.count >= 8 else { return }
                var size = Int64(MovieBoxes.number(header[0..<4])), start = offset + 8
                if size == 1 {
                    guard header.count == 16, let long = Int64(exactly: MovieBoxes.number(header[8..<16])) else { return }
                    (size, start) = (long, offset + 16)
                } else if size == 0 {
                    // To the end, except in user data, which may end with
                    // a zero.
                    guard MovieBoxes.number(header[4..<8]) != 0 else { return }
                    size = range.upperBound - offset
                }
                guard size >= start - offset, size <= range.upperBound - offset else { return }
                guard body(MovieBoxes.fourCharacters(header[4..<8]), start..<offset + size) else { return }
                offset += size
            }
        }
    }
}
