// A track's media ('mdia'): its own time scale, what handles it, where its
// data is, how it is coded, and its sample table.

import struct Foundation.Data
import MediaCore

public struct MovieMedia: Hashable, Sendable {

    public struct Header: Hashable, Sendable {
        /// Seconds since 1904, in the file's local or universal time.
        public var creationTime: UInt64
        public var modificationTime: UInt64
        public var timeScale: UInt32
        public var duration: UInt64
        public var language: UInt16
        public var quality: UInt16

        public init(creationTime: UInt64 = 0, modificationTime: UInt64 = 0, timeScale: UInt32,
                    duration: UInt64 = 0, language: UInt16 = 0, quality: UInt16 = 0) {
            self.creationTime = creationTime
            self.modificationTime = modificationTime
            self.timeScale = timeScale
            self.duration = duration
            self.language = language
            self.quality = quality
        }
    }

    public struct Handler: Hashable, Sendable {
        /// 'mhlr' for a media's handler, 'dhlr' for its data's; zero in an MPEG-4 file.
        public var componentType: FourCharacterCode
        /// The media type, such as 'vide' or 'soun'.
        public var subtype: FourCharacterCode
        public var manufacturer: FourCharacterCode
        public var flags: UInt32
        public var flagsMask: UInt32
        /// The name's bytes as the file has them: a Pascal string in a movie, a C string in MPEG-4.
        public var name: Data

        public init(componentType: FourCharacterCode = "mhlr", subtype: FourCharacterCode,
                    manufacturer: FourCharacterCode = FourCharacterCode(rawValue: 0), flags: UInt32 = 0, flagsMask: UInt32 = 0,
                    name: Data = Data([0])) {
            self.componentType = componentType
            self.subtype = subtype
            self.manufacturer = manufacturer
            self.flags = flags
            self.flagsMask = flagsMask
            self.name = name
        }
    }

    /// Where a media's samples are: this file, an alias or a URL.
    public struct DataReference: Hashable, Sendable {
        public var type: FourCharacterCode
        public var flags: UInt32
        public var data: Data

        public init(type: FourCharacterCode = "alis", flags: UInt32 = 1, data: Data = Data()) {
            self.type = type
            self.flags = flags
            self.data = data
        }

        /// The samples are in the file the movie is in.
        public var isSelfContained: Bool { flags & 1 != 0 }
    }

    public var header: Header
    public var handler: Handler
    public var dataReferences: [DataReference]
    public var descriptions: [SampleDescription]
    public var samples: SampleTable
    /// The media information header: 'vmhd', 'smhd' or 'gmhd', and any data handler, as the file has them.
    public var information: [Atom]
    /// What else the media holds.
    public var other: [Atom]

    public var type: FourCharacterCode { handler.subtype }

    public init(header: Header, handler: Handler, dataReferences: [DataReference] = [DataReference()],
                descriptions: [SampleDescription] = [], samples: SampleTable = SampleTable(),
                information: [Atom] = [], other: [Atom] = []) {
        self.header = header
        self.handler = handler
        self.dataReferences = dataReferences
        self.descriptions = descriptions
        self.samples = samples
        self.information = information
        self.other = other
    }

    // MARK: Atoms

    init(_ mdia: Atom) throws(MovieFileError) {
        guard let mdhd = mdia.first("mdhd") else { throw .missing("mdhd") }
        guard let hdlr = mdia.first("hdlr") else { throw .missing("hdlr") }
        guard let minf = mdia.first("minf") else { throw .missing("minf") }
        guard let stbl = minf.first("stbl") else { throw .missing("stbl") }

        var fields = FieldReader(mdhd)
        let version = try fields.versionAndFlags().version
        header = Header(creationTime: try fields.time(version), modificationTime: try fields.time(version),
                        timeScale: try fields.read(), duration: try fields.time(version),
                        language: try fields.read(), quality: try fields.read())

        fields = FieldReader(hdlr)
        _ = try fields.versionAndFlags()
        handler = Handler(componentType: try fields.code(), subtype: try fields.code(),
                          manufacturer: try fields.code(), flags: try fields.read(),
                          flagsMask: try fields.read(), name: Data())
        handler.name = fields.rest()

        dataReferences = []
        if let dref = minf.first("dinf")?.first("dref") {
            fields = FieldReader(dref)
            _ = try fields.versionAndFlags()
            for _ in 0 ..< (try fields.count(entrySize: 12)) {
                let size = try fields.entrySize(header: 12)
                let type = try fields.code()
                let flags = try fields.versionAndFlags().flags
                dataReferences.append(DataReference(type: type, flags: flags, data: try fields.bytes(size)))
            }
        }
        descriptions = try stbl.first("stsd").map { atom throws(MovieFileError) in try SampleDescription.list(atom) } ?? []
        samples = try SampleTable(stbl)
        information = minf.atoms.filter { $0.type != "stbl" && $0.type != "dinf" }
        other = mdia.atoms.filter { !["mdhd", "hdlr", "minf"].contains($0.type) }
    }

    func atom() -> Atom {
        let version: UInt8 = [header.creationTime, header.modificationTime, header.duration]
            .contains { $0 > UInt64(UInt32.max) } ? 1 : 0
        let mdhd = Atom(fieldsOf: "mdhd") { writer in
            writer.write(versionAndFlags: version)
            writer.write(time: header.creationTime, version: version)
            writer.write(time: header.modificationTime, version: version)
            writer.write(header.timeScale)
            writer.write(time: header.duration, version: version)
            writer.write(header.language)
            writer.write(header.quality)
        }
        let hdlr = Atom(fieldsOf: "hdlr") { writer in
            writer.write(versionAndFlags: 0)
            writer.write(handler.componentType)
            writer.write(handler.subtype)
            writer.write(handler.manufacturer)
            writer.write(handler.flags)
            writer.write(handler.flagsMask)
            writer.write(bytes: handler.name)
        }
        let dref = Atom(fieldsOf: "dref") { writer in
            writer.write(versionAndFlags: 0)
            writer.write(UInt32(dataReferences.count))
            for reference in dataReferences {
                writer.write(UInt32(truncatingIfNeeded: reference.data.count + 12))
                writer.write(reference.type)
                writer.write(versionAndFlags: 0, reference.flags)
                writer.write(bytes: reference.data)
            }
        }
        let stbl = Atom("stbl", atoms: [SampleDescription.atom(of: descriptions)] + samples.atoms())
        let minf = Atom("minf", atoms: information + [Atom("dinf", atoms: [dref]), stbl])
        return Atom("mdia", atoms: [mdhd, hdlr, minf] + other)
    }
}
