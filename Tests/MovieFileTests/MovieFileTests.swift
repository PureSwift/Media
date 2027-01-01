import Foundation
import MediaCore
import Testing
@testable import MovieFile

/// A movie of two video samples of 3 and 5 bytes, and a second of 16-bit
/// stereo sound, its media at `base`.
private func sampleMovie(base: UInt64) -> MovieDescription {
    let video = MovieMedia(
        header: .init(timeScale: 600, duration: 1200),
        handler: .init(subtype: "vide"),
        descriptions: [SampleDescription(format: "rle ", fields: Data(count: 70))],
        samples: SampleTable(
            times: [.init(sampleCount: 2, sampleDuration: 600)], syncSamples: [1],
            chunkRuns: [.init(firstChunk: 1, samplesPerChunk: 2, descriptionID: 1)],
            sizes: .each([3, 5]), chunkOffsets: [base]))
    // Version 0, stereo, 16 bits.
    let sound = MovieMedia(
        header: .init(timeScale: 8, duration: 8),
        handler: .init(subtype: "soun"),
        descriptions: [SampleDescription(
            format: "twos", fields: Data([0, 0, 0, 0, 0, 0, 0, 0, 0, 2, 0, 16, 0, 0, 0, 0, 0, 8, 0, 0]))],
        samples: SampleTable(
            times: [.init(sampleCount: 8, sampleDuration: 1)],
            chunkRuns: [.init(firstChunk: 1, samplesPerChunk: 4, descriptionID: 1)],
            sizes: .uniform(1, count: 8), chunkOffsets: [base + 8, base + 24]))
    return MovieDescription(
        header: .init(timeScale: 600, duration: 1200, nextTrackID: 3),
        tracks: [
            MovieTrack(header: .init(trackID: 1, duration: 1200, width: 16, height: 8.5), media: video),
            MovieTrack(header: .init(trackID: 2, duration: 600, volume: 0.5), media: sound),
        ],
        userData: [Atom(.movieText("nam"), texts: [MovieText(bytes: Data("Test".utf8))])])
}

/// What QuickTime movies are made of, read and written.
@Suite struct MovieFileTests {

    private func table(_ atoms: [Atom]) throws -> SampleTable {
        try SampleTable(Atom("stbl", atoms: atoms))
    }

    // MARK: Reading and writing

    @Test func aWrittenMovieReadsBack() throws {
        let movie = sampleMovie(base: 8)
        let read = try MovieDescription(bytes: Data(movie.atom().serialized()))
        #expect(read == movie)
        #expect(read.userData.first?.movieTexts.first?.bytes == Data("Test".utf8))
        #expect(read.userData.first?.type.rawValue == 0xA96E_616D)
        #expect(read.tracks[0].header.height == 8.5 && read.tracks[1].header.volume == 0.5)
    }

    @Test func aMovieIsReadFromASliceOfMore() throws {
        let movie = sampleMovie(base: 8)
        let bytes = Data(count: 13) + Data(movie.atom().serialized())
        #expect(try MovieDescription(bytes: bytes.dropFirst(13)) == movie)
    }

    @Test func whatIsNotKnownIsKept() throws {
        var movie = sampleMovie(base: 8)
        movie.other = [Atom("ctab", data: Data([1, 2, 3]))]
        movie.tracks[0].other = [Atom("tref", atoms: [Atom("chap", data: Data([0, 0, 0, 2, 0, 0, 0, 9]))])]
        movie.tracks[0].media.samples.other = [Atom("stps", data: Data([0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 2]))]
        let read = try MovieDescription(bytes: Data(movie.atom().serialized()))
        #expect(read == movie)
        #expect(read.tracks[0].references("chap") == [2, 9] && read.tracks[0].references("tmcd") == [])
    }

    @Test func longTimesAndOffsetsTake64Bits() throws {
        var movie = sampleMovie(base: 8)
        movie.header.duration = 1 << 33
        movie.tracks[0].header.duration = 1 << 33
        movie.tracks[0].media.header.duration = 1 << 33
        movie.tracks[0].edits = [TrackEdit(duration: 1 << 33, mediaTime: 1 << 34, rate: 0.5)]
        movie.tracks[0].media.samples.chunkOffsets = [1 << 35]
        #expect(try MovieDescription(bytes: Data(movie.atom().serialized())) == movie)
    }

    @Test func atomsHaveSizesOfThreeKinds() throws {
        let bytes = Data([0, 0, 0, 9, 0x66, 0x72, 0x65, 0x65, 7]  // 32 bits
            + [0, 0, 0, 1, 0x77, 0x69, 0x64, 0x65, 0, 0, 0, 0, 0, 0, 0, 18, 8, 9]  // 64 bits
            + [0, 0, 0, 0, 0x6D, 0x64, 0x61, 0x74, 1, 2, 3])  // To the end
        #expect(try Atom.headers(in: bytes) == [
            .init(type: "free", contentOffset: 8, contentCount: 1), .init(type: "wide", contentOffset: 25, contentCount: 2),
            .init(type: "mdat", contentOffset: 35, contentCount: 3),
        ])
        #expect(try Atom.parse(bytes).map(\.data) == [Data([7]), Data([8, 9]), Data([1, 2, 3])])
    }

    @Test func sizesCanBeCompact() throws {
        func sizes(_ bits: UInt8, count: UInt8, _ bytes: [UInt8]) throws -> SampleTable.Sizes {
            try table([Atom("stz2", data: Data([0, 0, 0, 0, 0, 0, 0, bits, 0, 0, 0, count] + bytes))]).sizes
        }
        #expect(try sizes(4, count: 3, [0x12, 0x30]) == .each([1, 2, 3]))
        #expect(try sizes(8, count: 2, [9, 200]) == .each([9, 200]))
        #expect(try sizes(16, count: 1, [1, 2]) == .each([258]))
        #expect(throws: MovieFileError.truncated("stz2")) { try sizes(4, count: 5, [0, 0]) }
        #expect(throws: MovieFileError.invalidSampleTable) { try sizes(5, count: 1, [0, 0]) }
    }

    @Test func aNegativeCompositionOffsetIsVersion1() throws {
        for offset in [-3, 3] as [Int32] {
            let given = SampleTable(compositionOffsets: [.init(sampleCount: 1, offset: offset)])
            let atoms = given.atoms()
            #expect(atoms.first { $0.type == "ctts" }?.data.first == (offset < 0 ? 1 : 0))
            #expect(try table(atoms) == given)
        }
    }

    @Test func descriptionsAreReadAsTheirMedias() throws {
        var fields = Data([0, 1, 0, 1]) + Data("appl".utf8) + Data([0, 0, 2, 0, 0, 0, 3, 0, 1, 64, 0, 240])
        fields += Data([0, 72, 0, 0, 0, 72, 0x80, 0, 0, 0, 0, 0, 0, 1, 7]) + Data("Cinepak".utf8) + Data(count: 24)
        fields += Data([0, 24, 0xFF, 0xFF, 0xAA])
        let video = try #require(SampleDescription(format: "cvid", fields: fields).video)
        #expect(video.width == 320 && video.height == 240 && video.vendor == "appl")
        #expect(video.horizontalResolution == 72 && video.verticalResolution == 72.5)
        #expect(video.name == Data("Cinepak".utf8) && video.depth == 24 && video.colorTableID == -1)
        #expect(video.extensions == Data([0xAA]))
        #expect(SampleDescription(format: "cvid", fields: fields.prefix(40)).video == nil)

        let sound = sampleMovie(base: 0).tracks[1].media.descriptions[0]
        #expect(sound.sound?.sampleRate == 8 && sound.sound?.channels == 2 && sound.sound?.samplesPerPacket == nil)
        #expect(sound.soundByteCount(samples: 4) == 16)
        #expect(SampleDescription(format: "ima4", fields: sound.fields).soundByteCount(samples: 128) == 136)
        #expect(SampleDescription(format: "QDM2", fields: sound.fields).soundByteCount(samples: 128) == nil)
    }

    @Test func numbersOutOfRangeAreTheLastThereAre() {
        var writer = FieldWriter()
        for value in [40000, -40000, .nan, .infinity, 1.5] { writer.write(fixed: value) }
        writer.write(shortFixed: 200)
        #expect(writer.bytes == [0x7F, 255, 255, 255, 0x80, 0, 0, 0, 0, 0, 0, 0, 0x7F, 255, 255, 255, 0, 1, 0x80, 0, 0x7F, 255])
    }

    // MARK: Samples and time

    @Test func samplesAreFoundByTimeAndPlace() throws {
        let video = sampleMovie(base: 100).tracks[0].media.samples
        #expect(video.sample(atDecodeTime: 599) == 1)
        #expect(video.sample(atDecodeTime: 600) == 2)
        #expect(video.sample(atDecodeTime: 1200) == nil)
        #expect(video.decodeTime(ofSample: 2)?.time == 600)
        #expect(try video.location(ofSample: 2)?.offset == 103)
        #expect(video.syncSample(atOrBefore: 2) == 1)
        #expect(!video.isSync(sample: 2))
        #expect(video.size(ofSample: 3) == nil)
    }

    @Test func editsPlaceTheMediaOnTheMoviesTimeLine() {
        var track = sampleMovie(base: 0).tracks[0]
        #expect(track.mediaTime(atMovieTime: 300, movieTimeScale: 600) == 300)
        #expect(track.mediaTime(atMovieTime: 1200, movieTimeScale: 600) == nil)
        track.edits = [TrackEdit(duration: 100, mediaTime: -1), TrackEdit(duration: 200, mediaTime: 600, rate: 2)]
        #expect(track.mediaTime(atMovieTime: 50, movieTimeScale: 600) == nil)
        #expect(track.mediaTime(atMovieTime: 150, movieTimeScale: 600) == 700)
        #expect(track.mediaTime(atMovieTime: 300, movieTimeScale: 600) == nil)
    }

    // MARK: Flattening

    @Test func flatteningGathersEveryChunkAfterTheHeader() throws {
        // The source: eight bytes of video, then two chunks of sound, after
        // 40 bytes of something else.
        let media = (0 ..< 40).map { UInt8($0) }
        let source = Data(count: 40) + Data(media)
        let file = Data(try sampleMovie(base: 40).flattened(from: source))
        #expect(try Atom.headers(in: file).map(\.type) == ["moov", "mdat"])
        let read = try MovieDescription(bytes: file)
        let video = read.tracks[0].media.samples.chunkOffsets[0]
        #expect(Array(file[Int(video) ..< Int(video) + 8]) == Array(media[0 ..< 8]))
        let sound = read.tracks[1].media.samples.chunkOffsets[1]
        #expect(Array(file[Int(sound) ..< Int(sound) + 16]) == Array(media[24 ..< 40]))
    }

    @Test func flatteningKeepsTheOrderOfChunks() throws {
        // The second track's first chunk is before the first track's.
        var movie = sampleMovie(base: 0)
        movie.tracks[0].media.samples.chunkOffsets = [16]
        movie.tracks[1].media.samples.chunkOffsets = [0, 24]
        let file = Data(try movie.flattened(from: Data(0 ..< 40)))
        #expect(Array(file.suffix(40)) == Array(0 ..< 40))
    }

    @Test func whatCannotBeFlattenedIsRefused() {
        let source = Data(count: 48)
        var elsewhere = sampleMovie(base: 0)
        elsewhere.tracks[0].media.dataReferences = [.init(flags: 0)]
        #expect(throws: MovieFileError.missing("mdat")) { try elsewhere.flattened(from: source) }
        var fragmented = sampleMovie(base: 0)
        fragmented.other = [Atom("mvex", atoms: [])]
        #expect(throws: MovieFileError.unsupported("mvex")) { try fragmented.flattened(from: source) }
        var encrypted = sampleMovie(base: 0)
        encrypted.tracks[0].media.samples.other = [Atom("saio", data: Data())]
        #expect(throws: MovieFileError.unsupported("saio")) { try encrypted.flattened(from: source) }
        #expect(throws: MovieFileError.invalidSampleTable) { try sampleMovie(base: 20).flattened(from: source) }
    }

    // MARK: Damage

    @Test func badBytesThrow() {
        #expect(throws: MovieFileError.missing("moov")) { try MovieDescription(bytes: Data()) }
        #expect(throws: MovieFileError.invalidAtom(type: "moov", offset: 0)) {
            try MovieDescription(bytes: Data([0, 0, 1, 0, 0x6D, 0x6F, 0x6F, 0x76]))
        }
        let compressed = Atom("moov", atoms: [Atom("cmov", data: Data())])
        #expect(throws: MovieFileError.compressedMovie) { try MovieDescription(compressed) }
        var nested = Atom("trak", atoms: [])
        for _ in 0 ..< 20 { nested = Atom("trak", atoms: [nested]) }
        #expect(throws: MovieFileError.nestedTooDeep) { try Atom.parse(Data(nested.serialized())) }
    }

    @Test func aMovieCutShortThrows() {
        let bytes = sampleMovie(base: 8).atom().serialized()
        for count in 0 ..< bytes.count {
            #expect(throws: MovieFileError.self) { try MovieDescription(bytes: Data(bytes.prefix(count))) }
        }
    }

    /// Bytes that lie may make a movie or an error, and never a crash.
    @Test(arguments: [0xFF, 0x80, 0x7F, 0x01] as [UInt8]) func aDamagedMovieDoesNotCrash(change: UInt8) {
        let bytes = sampleMovie(base: 8).atom().serialized()
        for index in bytes.indices {
            var damaged = bytes
            damaged[index] ^= change
            guard let movie = try? MovieDescription(bytes: Data(damaged)) else { continue }
            for track in movie.tracks {
                for sample in [1, 2, track.media.samples.sampleCount] {
                    _ = try? track.media.samples.location(ofSample: sample)
                    _ = track.media.samples.decodeTime(ofSample: sample)
                }
                _ = track.media.samples.sample(atDecodeTime: .max)
                _ = track.mediaTime(atMovieTime: 0, movieTimeScale: movie.header.timeScale)
                _ = track.media.descriptions.map { ($0.video, $0.sound, $0.soundByteCount(samples: .max)) }
            }
            _ = movie.atom().serialized()
            _ = try? movie.flattened(from: Data(bytes))
        }
    }
}
