import CFFmpegFormat
import MediaCore

/// What's put in a QuickTime or MP4 file's movie box once libavformat has
/// written it, which it has no way to be told of: how loud tracks are to
/// be, and a QuickTime file's artwork, as metadata.
///
/// The movie box is the last in a file `MediaWriter` writes, after the
/// samples, so it can grow without moving them.
///
/// From ISO/IEC 14496-12 for the boxes, and Apple's published QuickTime File
/// Format for metadata.
struct MovieEdits {

    /// How loud a track is, by its place among those with samples, which are
    /// all the file has.
    var volumes: [Int: Double] = [:]

    /// Artwork to be written as QuickTime metadata.
    var artwork: [MediaArtwork] = []

    var isEmpty: Bool { volumes.isEmpty && artwork.isEmpty }

    /// The key players look for artwork under.
    static let artworkKey = "com.apple.quicktime.artwork"

    /// Makes the changes to a file's bytes.
    func apply(to file: inout [UInt8]) throws {
        guard let movie = MovieEdits.boxes(in: file, 0..<file.count).last, movie.type == "moov" else { throw MovieEdits.failure }
        var bytes = Array(file[movie.range])
        try edit(&bytes)
        file.replaceSubrange(movie.range, with: bytes)
    }

    /// Makes the changes to the file at a path or URL libavformat can read
    /// and write.
    func apply(toFileAt url: String) throws {
        var (offset, bytes) = try MovieEdits.movieBox(ofFileAt: url)
        try edit(&bytes)
        // Written over it, the rest kept.
        var options: OpaquePointer?
        defer { av_dict_free(&options) }
        av_dict_set(&options, "truncate", "0", 0)
        var io: UnsafeMutablePointer<AVIOContext>?
        try check(avio_open2(&io, url, AVIO_FLAG_WRITE, nil, &options))
        guard avio_seek(io, offset, fromStart) == offset else {
            avio_closep(&io)
            throw MovieEdits.failure
        }
        avio_write(io, bytes, Int32(clamping: bytes.count))
        avio_flush(io)
        let error = io?.pointee.error ?? 0
        try check(min(error, avio_closep(&io)))
    }

    /// A file's movie box, which is its last, and where it is.
    private static func movieBox(ofFileAt url: String) throws -> (offset: Int64, bytes: [UInt8]) {
        var io: UnsafeMutablePointer<AVIOContext>?
        try check(avio_open2(&io, url, AVIO_FLAG_READ, nil, nil))
        defer { avio_closep(&io) }
        guard let io, cffmpeg_format_is_seekable(io) != 0 else { throw MovieEdits.failure }
        let size = avio_size(io)
        // From box to box, to the last.
        var offset: Int64 = 0, movie: Range<Int64>?
        while offset + 8 <= size {
            var header = [UInt8](repeating: 0, count: 16)
            guard avio_seek(io, offset, fromStart) == offset, avio_read(io, &header, 16) >= 8 else { throw MovieEdits.failure }
            let short = Int64(MovieEdits.number(header[0..<4]))
            let length = short == 1 ? Int64(clamping: MovieEdits.number(header[8..<16])) : short == 0 ? size - offset : short
            guard length >= 8, length <= size - offset else { throw MovieEdits.failure }
            movie = Array(header[4..<8]) == Array("moov".utf8) ? offset..<offset + length : nil
            offset += length
        }
        guard let movie, let count = Int32(exactly: movie.count) else { throw MovieEdits.failure }
        var bytes = [UInt8](repeating: 0, count: Int(count))
        guard avio_seek(io, movie.lowerBound, fromStart) == movie.lowerBound, avio_read(io, &bytes, count) == count else {
            throw MovieEdits.failure
        }
        return (movie.lowerBound, bytes)
    }

    private static var failure: MediaFilesError { .unsupportedFormat("a file whose movie box isn't its last, to be changed") }

    /// Makes the changes to a movie box.
    private func edit(_ movie: inout [UInt8]) throws {
        let tracks = MovieEdits.boxes(in: movie, 8..<movie.count).filter { $0.type == "trak" }
        for (index, volume) in volumes {
            guard tracks.indices.contains(index),
                  let header = MovieEdits.boxes(in: movie, tracks[index].range.lowerBound + 8..<tracks[index].range.upperBound)
                    .first(where: { $0.type == "tkhd" }) else { throw MovieEdits.failure }
            // In 8.8 fixed point, after 64-bit dates and duration in
            // version 1.
            let body = header.range.lowerBound + 8
            let offset = body + (movie[body] == 1 ? 48 : 36)
            guard offset + 2 <= header.range.upperBound else { throw MovieEdits.failure }
            let fixed = UInt16(bitPattern: Int16(min(max(volume * 256, -32768), 32767).rounded()))
            (movie[offset], movie[offset + 1]) = (UInt8(fixed >> 8), UInt8(fixed & 0xFF))
        }
        guard !artwork.isEmpty else { return }
        movie += artworkBox()
        movie.replaceSubrange(0..<4, with: MovieEdits.bytes(UInt32(clamping: movie.count)))
    }

    /// QuickTime metadata of the artwork: each item under the one key.
    private func artworkBox() -> [UInt8] {
        let handler = MovieEdits.box("hdlr", [0, 0, 0, 0, 0, 0, 0, 0] + Array("mdta".utf8) + [UInt8](repeating: 0, count: 13))
        let keys = MovieEdits.box("keys", MovieEdits.bytes(0) + MovieEdits.bytes(1) + MovieEdits.box("mdta", Array(MovieEdits.artworkKey.utf8)))
        let items = artwork.flatMap { picture in
            // 13 is a JPEG, 14 a PNG; in every country and language.
            let data = MovieEdits.box("data", MovieEdits.bytes(picture.mimeType == "image/png" ? 14 : 13) + MovieEdits.bytes(0) + picture.data.bytes)
            return MovieEdits.bytes(UInt32(clamping: data.count + 8)) + MovieEdits.bytes(1) + data
        }
        return MovieEdits.box("meta", handler + keys + MovieEdits.box("ilst", items))
    }

    // MARK: Boxes

    private static func box(_ type: String, _ contents: [UInt8]) -> [UInt8] {
        bytes(UInt32(clamping: contents.count + 8)) + Array(type.utf8) + contents
    }

    private static func bytes(_ number: UInt32) -> [UInt8] {
        [24, 16, 8, 0].map { UInt8(truncatingIfNeeded: number >> $0) }
    }

    private static func number(_ bytes: ArraySlice<UInt8>) -> UInt64 {
        bytes.reduce(0) { $0 << 8 | UInt64($1) }
    }

    /// The boxes in a range, each with where it is, its header too.
    private static func boxes(in bytes: [UInt8], _ range: Range<Int>) -> [(type: String, range: Range<Int>)] {
        var found: [(type: String, range: Range<Int>)] = []
        var offset = range.lowerBound
        while offset + 8 <= range.upperBound {
            var size = Int(number(bytes[offset..<offset + 4]))
            if size == 1, offset + 16 <= range.upperBound { size = Int(clamping: number(bytes[offset + 8..<offset + 16])) }
            guard size >= 8, size <= range.upperBound - offset else { break }
            found.append((String(decoding: bytes[offset + 4..<offset + 8], as: UTF8.self), offset..<offset + size))
            offset += size
        }
        return found
    }
}
