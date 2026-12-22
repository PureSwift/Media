import Foundation
import MediaCore
import MediaFiles
import PixelBuffers
import Testing
import VideoCodec

/// Bytes given a few at a time, counting what's asked for, that may fail.
final class SlowSource: ByteSource, @unchecked Sendable {

    struct Failure: Error {}

    let bytes: [UInt8]
    let knowsItsCount: Bool
    var failsAt: Int64?

    init(_ bytes: [UInt8], knowsItsCount: Bool = true, failsAt: Int64? = nil) {
        self.bytes = bytes
        self.knowsItsCount = knowsItsCount
        self.failsAt = failsAt
    }

    var count: Int64? { knowsItsCount ? Int64(bytes.count) : nil }

    func read(into buffer: UnsafeMutableRawBufferPointer, at offset: Int64) throws -> Int {
        if let failsAt, offset + Int64(buffer.count) > failsAt { throw Failure() }
        guard offset < Int64(bytes.count) else { return 0 }
        let read = min(buffer.count, 1000, bytes.count - Int(offset))
        for index in 0..<read { buffer[index] = bytes[Int(offset) + index] }
        return read
    }
}

/// What files say of themselves, written to memory and read back.
@Suite struct MetadataTests {

    /// Ten gray pictures at 30 a second.
    private func pictures() throws -> (format: VideoFormat, samples: [SampleBuffer]) {
        let encoder = try VideoEncoder(settings: .init(codec: .mpeg4Video, width: 64, height: 48, timescale: 30, keyframeInterval: 5))
        var samples: [SampleBuffer] = []
        for index in 0..<10 {
            let picture = PixelBuffer(width: 64, height: 48, format: .i420, color: .bt709)
            for plane in 0..<3 {
                picture.withMutablePlane(plane) { bytes in for offset in bytes.indices { bytes[offset] = UInt8(100 + index) } }
            }
            samples += try encoder.encode(picture, presentationTime: MediaTime(value: Int64(index), timescale: 30))
        }
        return (encoder.format, samples + (try encoder.finish()))
    }

    /// A file of the pictures in memory, set up by `body` before them.
    private func movie(
        _ container: String, options: MediaWriter.TrackOptions = .init(), _ body: (MediaWriter) throws -> Void = { _ in }
    ) throws -> BlockBuffer {
        let (format, samples) = try pictures()
        let writer = try MediaWriter(inMemory: container)
        try body(writer)
        let track = try writer.addTrack(.video(format), timescale: 30, options: options)
        for sample in samples { try writer.write(sample, to: track) }
        #expect(writer.data == nil)
        try writer.finish()
        return try #require(writer.data)
    }

    /// A file of a little silence, in a container for sound.
    private func sound(_ container: String, _ body: (MediaWriter) throws -> Void) throws -> BlockBuffer {
        let format = AudioFormat.linearPCM(sampleRate: 8000, channelLayout: .mono, layout: .int16)
        let writer = try MediaWriter(inMemory: container)
        try body(writer)
        let track = try writer.addTrack(.audio(format), timescale: 8000)
        try writer.write(SampleBuffer(
            data: BlockBuffer(bytes: [UInt8](repeating: 0, count: 1600)), format: .audio(format),
            timing: SampleTiming(presentationTime: .zero, duration: MediaTime(value: 800, timescale: 8000)), flags: .sync
        ), to: track)
        try writer.finish()
        return try #require(writer.data)
    }

    private func read(_ data: BlockBuffer) throws -> MediaReader {
        try MediaReader(source: .data(data))
    }

    /// The smallest PNG: one black pixel.
    private let png: [UInt8] = [
        0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0, 0, 0, 0x0D, 0x49, 0x48, 0x44, 0x52, 0, 0, 0, 1, 0, 0, 0, 1, 8, 0, 0, 0, 0,
        0x3A, 0x7E, 0x9B, 0x55, 0, 0, 0, 0x0A, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x60, 0, 0, 0, 2, 0, 1, 0x48, 0xAF, 0xA4, 0x71,
        0, 0, 0, 0, 0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
    ]

    // MARK: Memory

    @Test(arguments: ["mov", "mp4", "matroska", "mpegts", "nut"])
    func writesAndReadsInMemory(container: String) throws {
        let data = try movie(container)
        let reader = try MediaReader(source: .data(data, name: "movie"))
        #expect(reader.url == "movie" && reader.tracks.count == 1)
        var count = 0
        while try reader.nextSample() != nil { count += 1 }
        #expect(count == 10)
        try reader.seek(to: .zero)
        #expect(try reader.nextSample()?.sample.isSync == true)
    }

    @Test func readsAFewBytesAtATime() throws {
        let bytes = try movie("mov").bytes
        let reader = try MediaReader(source: MediaSource(SlowSource(bytes)))
        #expect(reader.duration.seconds > 0.3)
        var read: [[UInt8]] = []
        while let (_, sample) = try reader.nextSample() { read.append(sample.data?.bytes ?? []) }
        #expect(read == (try pictures()).samples.map { $0.data?.bytes ?? [] })
        // Matroska can be read from the start on, with its size unknown.
        let stream = try MediaReader(source: MediaSource(SlowSource(try movie("matroska").bytes, knowsItsCount: false)))
        var count = 0
        while try stream.nextSample() != nil { count += 1 }
        #expect(count == 10)
    }

    @Test func failsAsItsSourceDoes() throws {
        let bytes = try movie("matroska").bytes
        #expect(throws: SlowSource.Failure.self) { try MediaReader(source: MediaSource(SlowSource(bytes, failsAt: 0))) }
        // Once open, reading past what there is of it isn't its end.
        let source = SlowSource(bytes)
        let reader = try MediaReader(source: MediaSource(source))
        source.failsAt = 0
        #expect(throws: SlowSource.Failure.self) {
            try reader.seek(to: .zero)
            while try reader.nextSample() != nil {}
        }
    }

    @Test func truncatedDataIsRefusedOrEndsEarly() throws {
        // A QuickTime file's index is at its end: without it, none of it
        // can be read.
        let movie = try movie("mov"), index = try movieBox(of: movie.bytes)
        for count in [0, 1, 7, 8, 40, index] {
            #expect(throws: MediaFilesError.self, "\(count) bytes") { try self.read(movie[0..<count]) }
        }
        // With part of it, there may be tracks and samples, or none, and no
        // more than there were.
        for count in stride(from: index + 1, to: movie.count, by: 13) {
            guard let reader = try? read(movie[0..<count]) else { continue }
            var samples = 0
            while let _ = try? reader.nextSample() { samples += 1 }
            #expect(samples <= 10)
        }
        // Matroska's samples can, up to where it stops.
        let matroska = try self.movie("matroska")
        let reader = try read(matroska[0..<matroska.count / 2])
        var count = 0
        while let _ = try? reader.nextSample() { count += 1 }
        #expect(count > 0 && count < 10)
        #expect(throws: MediaFilesError.self) { try self.read(BlockBuffer(bytes: [UInt8](repeating: 7, count: 5000))) }
    }

    @Test func refusesFilesOfItsOwnInMemory() {
        #expect(throws: MediaFilesError.unknownContainer("zzzz")) { try MediaWriter(inMemory: "zzzz") }
        #expect(throws: MediaFilesError.unsupportedFormat("hls in memory")) { try MediaWriter(inMemory: "hls") }
    }

    // MARK: Tags

    @Test func hasNoneWhereTheFileHasNone() throws {
        let reader = try read(movie("mp4"))
        #expect(reader.tags.filter { $0.name != "encoder" }.isEmpty)
        #expect(reader.artwork.isEmpty && reader.chapters.isEmpty && reader.creationTime == nil)
        let track = try #require(reader.tracks.first)
        #expect(track.tags.isEmpty && track.creationTime == nil && track.displayMatrix == nil && track.language == nil)
    }

    @Test(arguments: [
        ("mov", MediaTag.KeySpace.quickTimeUserData, "©nam", "©ART"), ("mp4", .iTunes, "©nam", "©ART"),
        ("matroska", .other, "title", "ARTIST"),
    ])
    func writesTagsByTheirNames(container: String, keySpace: MediaTag.KeySpace, title: String, artist: String) throws {
        let tags = [
            MediaTag(key: "©nam", keySpace: .iTunes, value: .text("Título")),
            MediaTag(key: "com.apple.quicktime.artist", keySpace: .other, value: .text("ignored where it has no place")),
            MediaTag(key: "ARTIST", value: .text("Someone")),
            MediaTag(key: "blob", value: .data([1, 2, 3])),
        ]
        let reader = try read(movie(container) { try $0.setTags(tags) })
        let read = reader.tags.filter { $0.name != nil && $0.name != "encoder" }
        #expect(Set(read) == [
            MediaTag(key: title, keySpace: keySpace, value: .text("Título")), MediaTag(key: artist, keySpace: keySpace, value: .text("Someone")),
        ])
        #expect(Set(read.map(\.name)) == ["title", "artist"])
        #expect(!reader.tags.contains { $0.key == "blob" })
    }

    @Test(arguments: ["mov", "mp4"])
    func writesQuickTimeMetadataWithAnyKey(container: String) throws {
        let tags = [
            MediaTag(key: "com.apple.quicktime.title", keySpace: .quickTimeMetadata, value: .text("Title")),
            MediaTag(key: "org.example.take", keySpace: .quickTimeMetadata, value: .integer(12)),
        ]
        let reader = try read(movie(container) { try $0.setTags(tags) })
        #expect(reader.tags.contains(tags[0]) && tags[0].name == "title")
        #expect(reader.tags.contains(MediaTag(key: "org.example.take", keySpace: .quickTimeMetadata, value: .text("12"))))
    }

    @Test func translationsHaveTheirLanguage() throws {
        let tags = [
            MediaTag(key: "title", value: .text("Hello")), MediaTag(key: "title", language: "fra", value: .text("Bonjour")),
            MediaTag(key: "x-ray", value: .text("not a language")),
        ]
        let read = try read(movie("matroska") { try $0.setTags(tags) }).tags
        #expect(read.contains(tags[0]) && read.contains(tags[1]))
        #expect(read.contains { $0.key == "X-RAY" && $0.language == nil })
    }

    /// A box, by its type and contents.
    private func box(_ type: [UInt8], _ contents: [UInt8]) -> [UInt8] {
        let size = UInt32(contents.count + 8)
        return [24, 16, 8, 0].map { UInt8(truncatingIfNeeded: size >> $0) } + type + contents
    }

    private func box(_ type: String, _ contents: [UInt8]) -> [UInt8] { box(Array(type.utf8), contents) }

    /// Where a QuickTime file's movie box, its last, starts.
    private func movieBox(of bytes: [UInt8]) throws -> Int {
        try #require((0..<bytes.count - 8).last { Array(bytes[$0 + 4..<$0 + 8]) == Array("moov".utf8) })
    }

    /// A file whose movie box, its last, has `boxes` added at its end.
    private func movie(adding boxes: [UInt8]) throws -> BlockBuffer {
        var bytes = try movie("mov").bytes
        let start = try movieBox(of: bytes)
        let size = UInt32(bytes.count - start + boxes.count)
        for index in 0..<4 { bytes[start + index] = UInt8(truncatingIfNeeded: size >> (24 - index * 8)) }
        return BlockBuffer(bytes: bytes + boxes)
    }

    @Test func readsUserDataInEachLanguage() throws {
        func string(_ language: UInt16, _ bytes: [UInt8]) -> [UInt8] {
            [UInt8(bytes.count >> 8), UInt8(bytes.count & 0xFF), UInt8(language >> 8), UInt8(language & 0xFF)] + bytes
        }
        // English and French by the Macintosh's codes, in Mac OS Roman, and
        // Japanese by ISO's, in UTF-8.
        let strings = string(0, Array("Cafe".utf8)) + string(1, [0x43, 0x61, 0x66, 0x8E]) + string(0x2A0E, Array("カフェ".utf8))
        let data = box("udta", box([0xA9] + Array("inf".utf8), strings)
            + box("titl", [0, 0, 0, 0, 0x15, 0xC7, 0xFE, 0xFF, 0x00, 0x48, 0x00, 0x69, 0, 0]) + box("WLOC", [0, 1, 0, 2]) + [0, 0, 0, 0])
        let tags = try read(movie(adding: data)).tags
        let space = MediaTag.KeySpace.quickTimeUserData
        #expect(tags.filter { $0.key == "©inf" } == [
            MediaTag(key: "©inf", keySpace: space, language: "eng", value: .text("Cafe")),
            MediaTag(key: "©inf", keySpace: space, language: "fra", value: .text("Café")),
            MediaTag(key: "©inf", keySpace: space, language: "jpn", value: .text("カフェ")),
        ])
        #expect(tags.contains(MediaTag(key: "titl", keySpace: space, language: "eng", value: .text("Hi"))))
        #expect(tags.contains(MediaTag(key: "WLOC", keySpace: space, value: .data([0, 1, 0, 2]))))
    }

    @Test func readsITunesTagsOfEveryType() throws {
        func item(_ type: [UInt8], _ kind: UInt8, _ value: [UInt8]) -> [UInt8] { box(type, box("data", [0, 0, 0, kind, 0, 0, 0, 0] + value)) }
        let list = item([0xA9] + Array("nam".utf8), 1, Array("Name".utf8))
            + item(Array("trkn".utf8), 0, [0, 0, 0, 3, 0, 12, 0, 0]) + item(Array("disk".utf8), 0, [0, 0, 0, 1, 0, 0])
            + item(Array("tmpo".utf8), 21, [0, 120]) + item(Array("tves".utf8), 21, [0xFF, 0xFE])
            + box("----", box("mean", [0, 0, 0, 0] + Array("com.example".utf8)) + box("name", [0, 0, 0, 0] + Array("Mood".utf8))
                + box("data", [0, 0, 0, 1, 0, 0, 0, 0] + Array("calm".utf8)))
        let handler = box("hdlr", [0, 0, 0, 0, 0, 0, 0, 0] + Array("mdirappl".utf8) + [UInt8](repeating: 0, count: 9))
        let data = box("udta", box("meta", [0, 0, 0, 0] + handler + box("ilst", list)))
        let tags = try read(movie(adding: data)).tags.filter { $0.keySpace == .iTunes }
        #expect(tags == [
            MediaTag(key: "©nam", keySpace: .iTunes, value: .text("Name")), MediaTag(key: "trkn", keySpace: .iTunes, value: .text("3/12")),
            MediaTag(key: "disk", keySpace: .iTunes, value: .text("1")), MediaTag(key: "tmpo", keySpace: .iTunes, value: .integer(120)),
            MediaTag(key: "tves", keySpace: .iTunes, value: .integer(-2)),
            MediaTag(key: "----:com.example:Mood", keySpace: .iTunes, value: .text("calm")),
        ])
    }

    @Test func boxesThatLieAboutTheirSizeEndTheList() throws {
        // A string longer than its box, a box longer than its parent, and
        // one too small to be one.
        for broken in [
            box([0xA9] + Array("inf".utf8), [0xFF, 0xFF, 0, 0, 0x41]), [0x7F, 0xFF, 0xFF, 0xFF] + Array("name".utf8), [0, 0, 0, 3] + Array("name".utf8),
        ] {
            let reader = try read(movie(adding: box("udta", box("name", Array("Kept".utf8)) + broken)))
            #expect(reader.tags.contains(MediaTag(key: "name", keySpace: .quickTimeUserData, value: .text("Kept"))))
            #expect(!reader.tags.contains { $0.key == "©inf" })
        }
    }

    // MARK: Artwork, chapters and tracks

    @Test(arguments: ["mp4", "matroska"])
    func writesArtwork(container: String) throws {
        let picture = MediaArtwork(data: BlockBuffer(bytes: png), mimeType: "image/png")
        let reader = try read(movie(container) { try $0.setArtwork([picture]) })
        #expect(reader.artwork == [picture])
        // It's no track to play.
        #expect(reader.tracks.filter { !$0.disposition.contains(.attachedPicture) }.count == 1)
        #expect(reader.timeline.tracks.count == 1)
    }

    /// The first picture encoded as a JPEG is one: its size is in it.
    @Test func writesAJPEGAsArtwork() throws {
        let encoder = try VideoEncoder(settings: .init(codec: .jpeg, width: 48, height: 32, timescale: 30, color: ColorInfo(range: .full)))
        let samples = try encoder.encode(PixelBuffer(width: 48, height: 32, format: .i420), presentationTime: .zero) + encoder.finish()
        let picture = MediaArtwork(data: try #require(samples.first?.data), mimeType: "image/jpeg")
        let reader = try read(movie("mp4") { try $0.setArtwork([picture]) })
        #expect(reader.artwork == [picture])
        #expect(reader.timeline.tracks.count == 1)
    }

    /// A QuickTime file's is metadata, which is added once the rest is
    /// written: with other tags or none, in memory or in a file.
    @Test func writesArtworkAsQuickTimeMetadata() throws {
        let picture = MediaArtwork(data: BlockBuffer(bytes: png), mimeType: "image/png")
        let title = MediaTag(key: "com.apple.quicktime.title", keySpace: .quickTimeMetadata, value: .text("Title"))
        for tags in [[], [title], [MediaTag(key: "title", value: .text("Plain"))]] {
            let reader = try read(movie("mov") {
                try $0.setArtwork([picture])
                try $0.setTags(tags)
            })
            #expect(reader.artwork == [picture])
            // It may be a track too, as in other files.
            let track = try #require(reader.tracks.first { !$0.disposition.contains(.attachedPicture) })
            #expect(reader.timeline.tracks.count == 1)
            for tag in tags { #expect(reader.tags.contains { $0.text == tag.text && $0.name == "title" }) }
            #expect(reader.tags.contains { $0.key == "com.apple.quicktime.artwork" && $0.value == .data(picture.data.bytes) })
            var count = 0
            while let (id, _) = try reader.nextSample() { count += id == track.id ? 1 : 0 }
            #expect(count == 10)
        }
    }

    // MARK: Volume

    @Test(arguments: ["mov", "mp4"]) func writesHowLoudTracksAre(container: String) throws {
        let format = AudioFormat.linearPCM(sampleRate: 8000, channelLayout: .mono, layout: PCMLayout(sampleType: .signedInteger, bitsPerSample: 16, isBigEndian: true))
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("MetadataTests-\(UUID().uuidString).\(container)").path
        defer { try? FileManager.default.removeItem(atPath: path) }
        for writer in [try MediaWriter(inMemory: container), try MediaWriter(url: path)] {
            // The second has nothing in it, so the file hasn't it.
            let volumes = [0.5, 0.75, nil, 1.5, 0]
            for volume in volumes { try writer.addTrack(.audio(format), timescale: 8000, options: .init(volume: volume)) }
            for track in [0, 2, 3, 4] {
                try writer.write(SampleBuffer(
                    content: .data(BlockBuffer(bytes: [UInt8](repeating: UInt8(track), count: 1600))), format: .audio(format),
                    timing: SampleTiming(presentationTime: .zero, duration: MediaTime(value: 1, timescale: 10)), sampleCount: 800, flags: .sync
                ), to: track)
            }
            try writer.finish()
            let reader = try writer.data.map { try read($0) } ?? MediaReader(url: path)
            #expect(reader.tracks.map(\.volume) == [0.5, 1, 1.5, 0])
            // The samples are where they were.
            while let (track, sample) = try reader.nextSample() {
                #expect(sample.data?.bytes.first == [0, 2, 3, 4][track])
            }
        }
    }

    @Test func refusesArtworkWithNoPlace() throws {
        let picture = MediaArtwork(data: BlockBuffer(bytes: png), mimeType: "image/png")
        #expect(throws: MediaFilesError.unsupportedFormat("artwork in mpegts")) { try self.movie("mpegts") { try $0.setArtwork([picture]) } }
        #expect(throws: MediaFilesError.unsupportedFormat("artwork in text/plain")) {
            try self.movie("mp4") { try $0.setArtwork([MediaArtwork(data: picture.data, mimeType: "text/plain")]) }
        }
    }

    @Test(arguments: ["mov", "mp4", "matroska"])
    func writesChapters(container: String) throws {
        let chapters = [
            MediaChapter(title: "One", range: MediaTimeRange(start: .zero, duration: MediaTime(value: 1, timescale: 10))),
            MediaChapter(title: "Zwei", range: MediaTimeRange(start: MediaTime(value: 1, timescale: 10), duration: MediaTime(value: 1, timescale: 5))),
        ]
        let reader = try read(movie(container) {
            try $0.setChapters([chapters[1]])
            try $0.setChapters(chapters)
        })
        #expect(reader.chapters == chapters)
        // Their text is a track, in a QuickTime file, which isn't media.
        #expect(reader.tracks.filter { !$0.isChapterTrack }.count == 1)
        #expect(reader.timeline.tracks.count == 1)
    }

    @Test func tracksHaveTheirAttributes() throws {
        let turned = DisplayMatrix(a: 0, b: 1, c: -1, d: 0, x: 48)
        let reader = try read(movie("mov", options: .init(language: "deu", displayMatrix: turned)) {
            try $0.setCreationTime(MediaTime(value: 1_262_401_446, timescale: 1))
            // The date stays, whichever is set first.
            try $0.setTags([MediaTag(key: "title", value: .text("T"))])
        })
        #expect(reader.creationTime == MediaTime(value: 1_262_401_446, timescale: 1))
        let track = try #require(reader.tracks.first)
        #expect(track.language == "deu" && track.creationTime == reader.creationTime && track.displayMatrix == turned)
        #expect(track.isEnabled && track.sampleCount == 10 && track.volume == nil)
        #expect((track.bitRate ?? 0) > 0)
        #expect(try #require(track.codedSize) == (64, 48))
        #expect(try #require(track.displaySize) == (48, 64))
    }

    @Test(arguments: ["mov", "mp4", "matroska"])
    func languagesWithTwoCodesHaveOne(container: String) throws {
        for (written, read) in [("fre", "fra"), ("nld", "nld"), ("gre", "ell"), ("eng", "eng")] {
            let reader = try self.read(movie(container, options: .init(language: written)))
            #expect(reader.tracks.first?.language == read, "\(written)")
        }
    }

    @Test func soundHasItsVolume() throws {
        let track = try #require(try read(sound("mov") { _ in }).tracks.first)
        #expect(track.volume == 1 && track.codedSize == nil && track.displaySize == nil)
        #expect(try read(sound("wav") { _ in }).tracks.first?.volume == nil)
    }

    @Test func tracksNotByDefaultAreDisabledInQuickTime() throws {
        let (format, samples) = try pictures()
        for container in ["mov", "matroska"] {
            let writer = try MediaWriter(inMemory: container)
            _ = try writer.addTrack(.video(format), timescale: 30, isDefault: false)
            _ = try writer.addTrack(.video(format), timescale: 30, isDefault: true)
            for sample in samples { for track in 0..<2 { try writer.write(sample, to: track) } }
            try writer.finish()
            let reader = try read(try #require(writer.data))
            #expect(reader.tracks.map(\.isDefault) == [false, true])
            #expect(reader.tracks.map { $0.disposition.contains(.default) } == [false, true])
            #expect(reader.tracks.map(\.isEnabled) == [container == "matroska", true])
            #expect(reader.timeline.tracks.map(\.isEnabled) == [container == "matroska", true])
        }
    }

    @Test func datesGoRoundAnyYear() throws {
        // Leap days, before 1970, and to the microsecond in Matroska.
        for (value, timescale) in [(951_782_400, 1), (951_868_799_999_999, 1_000_000), (-1, 1), (4_107_542_400, 1), (1_709_164_800, 1)] as [(Int64, Int32)] {
            let time = MediaTime(value: value, timescale: timescale)
            #expect(try read(movie("matroska") { try $0.setCreationTime(time) }).creationTime == time)
        }
    }

    @Test func whatsInTheHeaderIsSetBeforeSamples() throws {
        let (format, samples) = try pictures()
        let writer = try MediaWriter(inMemory: "mov")
        let track = try writer.addTrack(.video(format), timescale: 30)
        try writer.write(samples[0], to: track)
        #expect(throws: MediaFilesError.alreadyWriting) { try writer.setTags([]) }
        #expect(throws: MediaFilesError.alreadyWriting) { try writer.setChapters([]) }
        #expect(throws: MediaFilesError.alreadyWriting) { try writer.setArtwork([]) }
        try writer.finish()
        #expect(throws: MediaFilesError.finished) { try writer.setCreationTime(.zero) }
    }

    @Test func isATimelineOfItsTracks() throws {
        let source = MediaSource.data(try movie("mov"))
        let reader = try MediaReader(source: source)
        let segment = try #require(reader.timeline.tracks.first?.segments.first)
        #expect(segment.content == .media(source, track: 0))
        #expect(segment.sourceRange == MediaTimeRange(start: .zero, duration: MediaTime(value: 1, timescale: 3)))
        #expect(segment.targetRange == segment.sourceRange)
    }
}
