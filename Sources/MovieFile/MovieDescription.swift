// A movie's header ('moov'): its time scale, its tracks and what it says
// about itself. The same bytes are a movie file's 'moov' atom and a classic
// file's 'moov' resource. Atoms not modelled here are kept and written back.

import struct Foundation.Data
import MediaCore

/// A 3 by 3 transformation, row by row: 16.16 but for the last column's 2.30.
public struct MovieMatrix: Hashable, Sendable {
    public var values: [Int32]

    public init(values: [Int32]) {
        precondition(values.count == 9)
        self.values = values
    }

    public static var identity: MovieMatrix {
        MovieMatrix(values: [0x1_0000, 0, 0, 0, 0x1_0000, 0, 0, 0, 0x4000_0000])
    }
}

/// A stretch of a track on the movie's time line.
public struct TrackEdit: Hashable, Sendable {
    /// In the movie's time scale.
    public var duration: UInt64
    /// Where in the media it starts, in the media's time scale; -1 for a stretch with nothing in it.
    public var mediaTime: Int64
    public var rate: Double

    public init(duration: UInt64, mediaTime: Int64, rate: Double = 1) {
        self.duration = duration
        self.mediaTime = mediaTime
        self.rate = rate
    }

    public var isEmpty: Bool { mediaTime == -1 }
}

public struct MovieTrack: Hashable, Sendable {

    public struct Header: Hashable, Sendable {
        /// 1 enabled, 2 in the movie, 4 in the preview, 8 in the poster.
        public var flags: UInt32
        public var creationTime: UInt64
        public var modificationTime: UInt64
        public var trackID: UInt32
        /// In the movie's time scale.
        public var duration: UInt64
        public var layer: Int16
        public var alternateGroup: Int16
        /// 1 is full.
        public var volume: Double
        public var matrix: MovieMatrix
        public var width: Double
        public var height: Double

        public init(flags: UInt32 = 0xF, creationTime: UInt64 = 0, modificationTime: UInt64 = 0, trackID: UInt32,
                    duration: UInt64 = 0, layer: Int16 = 0, alternateGroup: Int16 = 0, volume: Double = 0,
                    matrix: MovieMatrix = .identity, width: Double = 0, height: Double = 0) {
            self.flags = flags
            self.creationTime = creationTime
            self.modificationTime = modificationTime
            self.trackID = trackID
            self.duration = duration
            self.layer = layer
            self.alternateGroup = alternateGroup
            self.volume = volume
            self.matrix = matrix
            self.width = width
            self.height = height
        }
    }

    public var header: Header
    /// Empty for a track that plays its media from the start, as one without an edit list does.
    public var edits: [TrackEdit]
    public var media: MovieMedia
    /// 'udta', as its items.
    public var userData: [Atom]
    /// 'tref', 'clip', 'matt' and whatever else the track holds.
    public var other: [Atom]

    public var isEnabled: Bool { header.flags & 1 != 0 }

    public init(header: Header, edits: [TrackEdit] = [], media: MovieMedia, userData: [Atom] = [], other: [Atom] = []) {
        self.header = header
        self.edits = edits
        self.media = media
        self.userData = userData
        self.other = other
    }

    /// The track IDs this track refers to by a kind, such as 'chap' or 'tmcd'.
    public func references(_ kind: FourCharacterCode) -> [UInt32] {
        guard let data = other.first(where: { $0.type == "tref" })?.first(kind)?.data else { return [] }
        var reader = FieldReader(data, of: kind)
        var ids: [UInt32] = []
        while reader.remaining >= 4, let id = try? reader.read(UInt32.self) { ids.append(id) }
        return ids
    }

    /// The media time shown at a movie time, or nil where the track shows nothing. The fraction of a media
    /// time unit is dropped; how QuickTime rounds it hasn't been measured.
    public func mediaTime(atMovieTime time: UInt64, movieTimeScale: UInt32) -> UInt64? {
        guard movieTimeScale > 0 else { return nil }
        // Movie units into media units, at the edit's rate.
        func media(_ units: UInt64, rate: Double) -> UInt64? {
            let rate = Int32(fixed: rate)
            guard rate >= 0 else { return nil }
            let product = units.multipliedFullWidth(by: UInt64(rate) * UInt64(self.media.header.timeScale))
            let divisor = UInt64(movieTimeScale) << 16
            guard product.high < divisor else { return nil }
            return divisor.dividingFullWidth(product).quotient
        }
        if edits.isEmpty {
            guard let time = media(time, rate: 1), time < self.media.header.duration else { return nil }
            return time
        }
        var start: UInt64 = 0
        for edit in edits {
            let end = start.addingClamped(edit.duration)
            if time >= start, time < end {
                guard !edit.isEmpty, edit.mediaTime >= 0, let offset = media(time - start, rate: edit.rate) else {
                    return nil
                }
                return UInt64(edit.mediaTime).addingClamped(offset)
            }
            start = end
        }
        return nil
    }

    // MARK: Atoms

    init(_ trak: Atom) throws(MovieFileError) {
        guard let tkhd = trak.first("tkhd") else { throw .missing("tkhd") }
        guard let mdia = trak.first("mdia") else { throw .missing("mdia") }

        var fields = FieldReader(tkhd)
        let (version, flags) = try fields.versionAndFlags()
        var header = Header(flags: flags, creationTime: try fields.time(version),
                            modificationTime: try fields.time(version), trackID: try fields.read())
        try fields.skip(4)
        header.duration = try fields.time(version)
        try fields.skip(8)
        header.layer = try fields.read()
        header.alternateGroup = try fields.read()
        header.volume = try fields.shortFixed()
        try fields.skip(2)
        header.matrix = try fields.matrix()
        header.width = try fields.fixed()
        header.height = try fields.fixed()
        self.header = header

        edits = []
        if let elst = trak.first("edts")?.first("elst") {
            fields = FieldReader(elst)
            let version = try fields.versionAndFlags().version
            for _ in 0 ..< (try fields.count(entrySize: version == 1 ? 20 : 12)) {
                let duration = try fields.time(version)
                let mediaTime = version == 1 ? try fields.read(Int64.self) : Int64(try fields.read(Int32.self))
                edits.append(TrackEdit(duration: duration, mediaTime: mediaTime,
                                       rate: try fields.fixed()))
            }
        }
        media = try MovieMedia(mdia)
        userData = trak.first("udta")?.atoms ?? []
        other = trak.atoms.filter { !["tkhd", "edts", "mdia", "udta"].contains($0.type) }
    }

    func atom() -> Atom {
        let version: UInt8 = [header.creationTime, header.modificationTime, header.duration]
            .contains { $0 > UInt64(UInt32.max) } ? 1 : 0
        var atoms = [Atom(fieldsOf: "tkhd") { writer in
            writer.write(versionAndFlags: version, header.flags)
            writer.write(time: header.creationTime, version: version)
            writer.write(time: header.modificationTime, version: version)
            writer.write(header.trackID)
            writer.writeZeros(4)
            writer.write(time: header.duration, version: version)
            writer.writeZeros(8)
            writer.write(header.layer)
            writer.write(header.alternateGroup)
            writer.write(shortFixed: header.volume)
            writer.writeZeros(2)
            writer.write(header.matrix)
            writer.write(fixed: header.width)
            writer.write(fixed: header.height)
        }]
        if !edits.isEmpty {
            let wide: UInt8 = edits.contains { $0.duration > UInt64(UInt32.max) || Int32(exactly: $0.mediaTime) == nil } ? 1 : 0
            atoms.append(Atom("edts", atoms: [Atom(fieldsOf: "elst") { writer in
                writer.write(versionAndFlags: wide)
                writer.write(UInt32(edits.count))
                for edit in edits {
                    writer.write(time: edit.duration, version: wide)
                    if wide == 1 { writer.write(edit.mediaTime) } else { writer.write(Int32(truncatingIfNeeded: edit.mediaTime)) }
                    writer.write(fixed: edit.rate)
                }
            }]))
        }
        atoms += other
        atoms.append(media.atom())
        if !userData.isEmpty { atoms.append(Atom("udta", atoms: userData)) }
        return Atom("trak", atoms: atoms)
    }
}

public struct MovieHeader: Hashable, Sendable {
    public var creationTime: UInt64
    public var modificationTime: UInt64
    public var timeScale: UInt32
    public var duration: UInt64
    public var preferredRate: Double
    /// 1 is full.
    public var preferredVolume: Double
    public var matrix: MovieMatrix
    public var previewTime: UInt32
    public var previewDuration: UInt32
    public var posterTime: UInt32
    public var selectionTime: UInt32
    public var selectionDuration: UInt32
    public var currentTime: UInt32
    public var nextTrackID: UInt32

    public init(creationTime: UInt64 = 0, modificationTime: UInt64 = 0, timeScale: UInt32 = 600,
                duration: UInt64 = 0, preferredRate: Double = 1, preferredVolume: Double = 1,
                matrix: MovieMatrix = .identity, nextTrackID: UInt32 = 1) {
        self.creationTime = creationTime
        self.modificationTime = modificationTime
        self.timeScale = timeScale
        self.duration = duration
        self.preferredRate = preferredRate
        self.preferredVolume = preferredVolume
        self.matrix = matrix
        previewTime = 0
        previewDuration = 0
        posterTime = 0
        selectionTime = 0
        selectionDuration = 0
        currentTime = 0
        self.nextTrackID = nextTrackID
    }
}

public struct MovieDescription: Hashable, Sendable {

    public var header: MovieHeader
    public var tracks: [MovieTrack]
    /// 'udta', as its items.
    public var userData: [Atom]
    /// Whatever else the movie holds.
    public var other: [Atom]

    public init(header: MovieHeader = MovieHeader(), tracks: [MovieTrack] = [], userData: [Atom] = [], other: [Atom] = []) {
        self.header = header
        self.tracks = tracks
        self.userData = userData
        self.other = other
    }

    /// The movie in a file's bytes, or in a 'moov' resource's. The media data isn't read or kept, so
    /// bytes mapped from a large file cost only their header.
    public init(bytes: Data) throws(MovieFileError) {
        guard let header = try Atom.headers(in: bytes).first(where: { $0.type == "moov" }) else {
            throw .missing("moov")
        }
        let content = bytes[bytes.startIndex + header.contentOffset ..< bytes.startIndex + header.end]
        try self.init(Atom("moov", atoms: try Atom.parse(content)))
    }

    public init(_ moov: Atom) throws(MovieFileError) {
        guard moov.first("cmov") == nil else { throw .compressedMovie }
        guard let mvhd = moov.first("mvhd") else { throw .missing("mvhd") }
        var fields = FieldReader(mvhd)
        let version = try fields.versionAndFlags().version
        var header = MovieHeader(creationTime: try fields.time(version), modificationTime: try fields.time(version),
                                 timeScale: try fields.read(), duration: try fields.time(version))
        header.preferredRate = try fields.fixed()
        header.preferredVolume = try fields.shortFixed()
        try fields.skip(10)
        header.matrix = try fields.matrix()
        header.previewTime = try fields.read()
        header.previewDuration = try fields.read()
        header.posterTime = try fields.read()
        header.selectionTime = try fields.read()
        header.selectionDuration = try fields.read()
        header.currentTime = try fields.read()
        header.nextTrackID = try fields.read()
        self.header = header
        tracks = []
        for trak in moov.atoms where trak.type == "trak" { tracks.append(try MovieTrack(trak)) }
        userData = moov.first("udta")?.atoms ?? []
        other = moov.atoms.filter { !["mvhd", "trak", "udta"].contains($0.type) }
    }

    /// The movie's 'moov' atom.
    public func atom() -> Atom {
        let version: UInt8 = [header.creationTime, header.modificationTime, header.duration]
            .contains { $0 > UInt64(UInt32.max) } ? 1 : 0
        let mvhd = Atom(fieldsOf: "mvhd") { writer in
            writer.write(versionAndFlags: version)
            writer.write(time: header.creationTime, version: version)
            writer.write(time: header.modificationTime, version: version)
            writer.write(header.timeScale)
            writer.write(time: header.duration, version: version)
            writer.write(fixed: header.preferredRate)
            writer.write(shortFixed: header.preferredVolume)
            writer.writeZeros(10)
            writer.write(header.matrix)
            writer.write(header.previewTime)
            writer.write(header.previewDuration)
            writer.write(header.posterTime)
            writer.write(header.selectionTime)
            writer.write(header.selectionDuration)
            writer.write(header.currentTime)
            writer.write(header.nextTrackID)
        }
        var atoms = [mvhd] + tracks.map { $0.atom() } + other
        if !userData.isEmpty { atoms.append(Atom("udta", atoms: userData)) }
        return Atom("moov", atoms: atoms)
    }

    // MARK: Flattening

    /// A file of this movie alone, its samples copied from `source`, the file its chunk offsets are into,
    /// with the header first. Throws for a track whose data is elsewhere, a chunk whose length isn't known,
    /// or a fragmented movie.
    public func flattened(from source: Data) throws(MovieFileError) -> [UInt8] {
        for box in other where box.type == "mvex" { throw .unsupported(box.type) }
        var movie = self
        // Every track's chunks, in the order they're in the file, so that
        // what plays together stays together.
        var places: [(track: Int, chunk: Int, offset: UInt64, count: UInt64)] = []
        for index in movie.tracks.indices {
            let track = movie.tracks[index].media
            guard track.dataReferences.allSatisfy(\.isSelfContained) else { throw .missing("mdat") }
            // They say where more of the file is.
            for box in track.samples.other where box.type == "saio" { throw .unsupported(box.type) }
            for chunk in try track.samples.chunks() {
                let count = try Self.byteCount(of: chunk, in: track)
                guard chunk.offset <= UInt64(source.count), count <= UInt64(source.count) - chunk.offset else {
                    throw .invalidSampleTable
                }
                places.append((index, chunk.number - 1, chunk.offset, count))
            }
        }
        places.sort { ($0.offset, $0.track, $0.chunk) < ($1.offset, $1.track, $1.chunk) }
        var media: [UInt8] = []
        // Offsets within the media data, moved past the header once its length is known.
        for place in places {
            let start = source.startIndex + Int(place.offset)
            movie.tracks[place.track].media.samples.chunkOffsets[place.chunk] = UInt64(media.count)
            media += source[start ..< start + Int(place.count)]
        }
        let mediaHeader = UInt64(media.count) > UInt64(UInt32.max) - 8 ? 16 : 8
        // The header's length changes if its offsets need 64 bits, so it is measured until it stays.
        var base = 0
        var moov = movie.atom().serialized()
        while base != moov.count + mediaHeader {
            base = moov.count + mediaHeader
            var moved = movie
            for index in moved.tracks.indices {
                moved.tracks[index].media.samples.chunkOffsets = movie.tracks[index].media.samples.chunkOffsets
                    .map { $0 + UInt64(base) }
            }
            moov = moved.atom().serialized()
        }
        var writer = FieldWriter()
        writer.reserveCapacity(moov.count + mediaHeader + media.count)
        writer.write(bytes: moov)
        if mediaHeader == 16 {
            writer.write(UInt32(1))
            writer.write("mdat" as FourCharacterCode)
            writer.write(UInt64(media.count) + 16)
        } else {
            writer.write(UInt32(media.count + 8))
            writer.write("mdat" as FourCharacterCode)
        }
        writer.write(bytes: media)
        return writer.bytes
    }

    private static func byteCount(of chunk: SampleTable.Chunk, in media: MovieMedia) throws(MovieFileError) -> UInt64 {
        guard chunk.descriptionID >= 1, Int(clamping: chunk.descriptionID) <= media.descriptions.count else {
            throw .invalidSampleTable
        }
        let description = media.descriptions[Int(chunk.descriptionID) - 1]
        if case .uniform(1, _) = media.samples.sizes, media.type == "soun" {
            guard let count = description.soundByteCount(samples: chunk.sampleCount) else { throw .invalidSampleTable }
            return count
        }
        var total: UInt64 = 0
        switch media.samples.sizes {
        case .uniform(let size, _): total = UInt64(size) * UInt64(chunk.sampleCount)
        case .each(let sizes):
            for index in chunk.firstSample ..< chunk.firstSample + chunk.sampleCount {
                total += UInt64(sizes[index - 1])
            }
        }
        return total
    }
}
