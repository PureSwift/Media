// The sample table ('stbl'): when each of a media's samples is shown, how
// big it is, and where it is. Samples and chunks are numbered from 1, as the
// Movie Toolbox and the file numbers them.

import MediaCore

public struct SampleTable: Hashable, Sendable {

    public struct TimeRun: Hashable, Sendable {
        public var sampleCount: UInt32
        public var sampleDuration: UInt32

        public init(sampleCount: UInt32, sampleDuration: UInt32) {
            self.sampleCount = sampleCount
            self.sampleDuration = sampleDuration
        }
    }

    public struct OffsetRun: Hashable, Sendable {
        public var sampleCount: UInt32
        public var offset: Int32

        public init(sampleCount: UInt32, offset: Int32) {
            self.sampleCount = sampleCount
            self.offset = offset
        }
    }

    public struct ChunkRun: Hashable, Sendable {
        public var firstChunk: UInt32
        public var samplesPerChunk: UInt32
        public var descriptionID: UInt32

        public init(firstChunk: UInt32, samplesPerChunk: UInt32, descriptionID: UInt32) {
            self.firstChunk = firstChunk
            self.samplesPerChunk = samplesPerChunk
            self.descriptionID = descriptionID
        }
    }

    public enum Sizes: Hashable, Sendable {
        /// Every sample the same size. For uncompressed and classic compressed sound it is 1, and the
        /// sound description says how many bytes the samples take.
        case uniform(UInt32, count: UInt32)
        case each([UInt32])
    }

    /// 'stts'.
    public var times: [TimeRun]
    /// 'ctts': how long after it is decoded a sample is shown. Empty when the two are the same.
    public var compositionOffsets: [OffsetRun]
    /// 'stss': the key frames. nil when every sample is one.
    public var syncSamples: [UInt32]?
    /// 'stsc'.
    public var chunkRuns: [ChunkRun]
    /// 'stsz'.
    public var sizes: Sizes
    /// 'stco' or 'co64'.
    public var chunkOffsets: [UInt64]
    /// What else the table holds, such as 'stps', its partial key frames.
    public var other: [Atom]

    public init(times: [TimeRun] = [], compositionOffsets: [OffsetRun] = [], syncSamples: [UInt32]? = nil,
                chunkRuns: [ChunkRun] = [], sizes: Sizes = .each([]), chunkOffsets: [UInt64] = [],
                other: [Atom] = []) {
        self.times = times
        self.compositionOffsets = compositionOffsets
        self.syncSamples = syncSamples
        self.chunkRuns = chunkRuns
        self.sizes = sizes
        self.chunkOffsets = chunkOffsets
        self.other = other
    }

    // MARK: Samples

    public var sampleCount: Int {
        switch sizes {
        case .uniform(_, let count): min(Int(clamping: count), .max - 1) // So that the next has a number, where Int is 32 bits.
        case .each(let sizes): sizes.count
        }
    }

    /// The length of all the samples, in the media's time scale.
    public var duration: UInt64 {
        times.reduce(0) { $0.addingClamped(UInt64($1.sampleCount) * UInt64($1.sampleDuration)) }
    }

    /// The bytes of a sample, as the table says.
    public func size(ofSample sample: Int) -> UInt32? {
        guard sample >= 1, sample <= sampleCount else { return nil }
        switch sizes {
        case .uniform(let size, _): return size
        case .each(let sizes): return sizes[sample - 1]
        }
    }

    /// When a sample is decoded, and for how long.
    public func decodeTime(ofSample sample: Int) -> (time: UInt64, duration: UInt32)? {
        guard sample >= 1 else { return nil }
        var index = UInt64(sample - 1)
        var time: UInt64 = 0
        for run in times {
            if index < UInt64(run.sampleCount) {
                return (time.addingClamped(index * UInt64(run.sampleDuration)), run.sampleDuration)
            }
            index -= UInt64(run.sampleCount)
            time = time.addingClamped(UInt64(run.sampleCount) * UInt64(run.sampleDuration))
        }
        return nil
    }

    /// The sample being decoded at a time.
    public func sample(atDecodeTime time: UInt64) -> Int? {
        var remaining = time
        var before: UInt64 = 0
        for run in times {
            let length = UInt64(run.sampleCount) * UInt64(run.sampleDuration)
            if remaining < length {
                return Int(clamping: before + remaining / UInt64(run.sampleDuration) + 1)
            }
            remaining -= length
            before += UInt64(run.sampleCount)
        }
        return nil
    }

    /// What is added to a sample's decode time to show it.
    public func compositionOffset(ofSample sample: Int) -> Int32 {
        guard sample >= 1 else { return 0 }
        var index = UInt64(sample - 1)
        for run in compositionOffsets {
            if index < UInt64(run.sampleCount) { return run.offset }
            index -= UInt64(run.sampleCount)
        }
        return 0
    }

    public func isSync(sample: Int) -> Bool {
        guard let syncSamples else { return true }
        return UInt32(exactly: sample).map(syncSamples.contains) ?? false
    }

    /// The nearest key frame at or before a sample, which decoding starts from.
    public func syncSample(atOrBefore sample: Int) -> Int? {
        guard sample >= 1 else { return nil }
        guard let syncSamples else { return sample }
        return syncSamples.last { Int(clamping: $0) <= sample }.map { Int($0) }
    }

    // MARK: Chunks

    public struct Chunk: Hashable, Sendable {
        public var number: Int
        public var offset: UInt64
        public var firstSample: Int
        public var sampleCount: Int
        public var descriptionID: UInt32
    }

    /// The chunks, each with the samples in it.
    public func chunks() throws(MovieFileError) -> [Chunk] {
        var chunks: [Chunk] = []
        chunks.reserveCapacity(chunkOffsets.count)
        var run = 0
        var sample = 1
        for (index, offset) in chunkOffsets.enumerated() {
            let number = index + 1
            while run + 1 < chunkRuns.count, Int(clamping: chunkRuns[run + 1].firstChunk) <= number { run += 1 }
            guard run < chunkRuns.count, Int(clamping: chunkRuns[run].firstChunk) <= number else {
                throw .invalidSampleTable
            }
            let count = Int(clamping: chunkRuns[run].samplesPerChunk)
            guard count <= sampleCount - (sample - 1) else { throw .invalidSampleTable }
            chunks.append(Chunk(number: number, offset: offset, firstSample: sample, sampleCount: count,
                                descriptionID: chunkRuns[run].descriptionID))
            sample += count
        }
        return chunks
    }

    /// Where a sample is in the file and what describes it. Sizes are the table's, so this is for media
    /// whose samples have sizes of their own: not classic sound, whose chunks are read whole.
    public func location(ofSample sample: Int) throws(MovieFileError) -> (offset: UInt64, size: UInt32, descriptionID: UInt32)? {
        guard let size = size(ofSample: sample),
              let chunk = try chunks().last(where: { $0.firstSample <= sample }),
              sample < chunk.firstSample + chunk.sampleCount else { return nil }
        var offset = chunk.offset
        switch sizes {
        case .uniform(let size, _): offset = offset.addingClamped(UInt64(sample - chunk.firstSample) * UInt64(size))
        case .each(let sizes):
            for index in chunk.firstSample ..< sample { offset = offset.addingClamped(UInt64(sizes[index - 1])) }
        }
        return (offset, size, chunk.descriptionID)
    }

    // MARK: Atoms

    init(_ stbl: Atom) throws(MovieFileError) {
        self.init()
        for child in stbl.atoms {
            var fields = FieldReader(child)
            switch child.type {
            case "stts":
                _ = try fields.versionAndFlags()
                for _ in 0 ..< (try fields.count(entrySize: 8)) {
                    times.append(TimeRun(sampleCount: try fields.read(), sampleDuration: try fields.read()))
                }
            case "ctts":
                _ = try fields.versionAndFlags()
                for _ in 0 ..< (try fields.count(entrySize: 8)) {
                    compositionOffsets.append(OffsetRun(sampleCount: try fields.read(), offset: try fields.read()))
                }
            case "stss":
                _ = try fields.versionAndFlags()
                var samples: [UInt32] = []
                for _ in 0 ..< (try fields.count(entrySize: 4)) { samples.append(try fields.read()) }
                syncSamples = samples
            case "stsc":
                _ = try fields.versionAndFlags()
                for _ in 0 ..< (try fields.count(entrySize: 12)) {
                    chunkRuns.append(ChunkRun(firstChunk: try fields.read(), samplesPerChunk: try fields.read(),
                                              descriptionID: try fields.read()))
                }
            case "stsz":
                _ = try fields.versionAndFlags()
                let size: UInt32 = try fields.read()
                if size != 0 {
                    sizes = .uniform(size, count: try fields.read())
                } else {
                    var each: [UInt32] = []
                    for _ in 0 ..< (try fields.count(entrySize: 4)) { each.append(try fields.read()) }
                    sizes = .each(each)
                }
            case "stco", "co64":
                _ = try fields.versionAndFlags()
                let wide = child.type == "co64"
                for _ in 0 ..< (try fields.count(entrySize: wide ? 8 : 4)) {
                    chunkOffsets.append(wide ? try fields.read(UInt64.self) : UInt64(try fields.read(UInt32.self)))
                }
            case "stz2":
                _ = try fields.versionAndFlags()
                try fields.skip(3)
                let bits: UInt8 = try fields.read()
                sizes = .each(try Self.compactSizes(bits: bits, &fields))
            case "stsd": break // The media's.
            default: other.append(child)
            }
        }
    }

    /// Sizes of 4, 8 or 16 bits each.
    private static func compactSizes(bits: UInt8, _ fields: inout FieldReader) throws(MovieFileError) -> [UInt32] {
        let count = try fields.read(UInt32.self)
        guard [4, 8, 16].contains(bits) else { throw .invalidSampleTable }
        guard (UInt64(count) * UInt64(bits) + 7) / 8 <= UInt64(fields.remaining) else { throw .truncated(fields.type) }
        var sizes: [UInt32] = []
        sizes.reserveCapacity(Int(count))
        while sizes.count < Int(count) {
            switch bits {
            case 4:
                let pair: UInt8 = try fields.read()
                sizes.append(UInt32(pair >> 4))
                if sizes.count < Int(count) { sizes.append(UInt32(pair & 0xF)) }
            case 8: sizes.append(UInt32(try fields.read(UInt8.self)))
            default: sizes.append(UInt32(try fields.read(UInt16.self)))
            }
        }
        return sizes
    }

    /// The table's atoms, without the sample descriptions, which are the media's.
    func atoms() -> [Atom] {
        var atoms = [Atom(fieldsOf: "stts") { writer in
            writer.write(versionAndFlags: 0)
            writer.write(UInt32(times.count))
            for run in times {
                writer.write(run.sampleCount)
                writer.write(run.sampleDuration)
            }
        }]
        if !compositionOffsets.isEmpty {
            atoms.append(Atom(fieldsOf: "ctts") { writer in
                // ISO's version 1 is the one whose offsets can be negative.
                writer.write(versionAndFlags: compositionOffsets.contains { $0.offset < 0 } ? 1 : 0)
                writer.write(UInt32(compositionOffsets.count))
                for run in compositionOffsets {
                    writer.write(run.sampleCount)
                    writer.write(run.offset)
                }
            })
        }
        if let syncSamples {
            atoms.append(Atom(fieldsOf: "stss") { writer in
                writer.write(versionAndFlags: 0)
                writer.write(UInt32(syncSamples.count))
                for sample in syncSamples { writer.write(sample) }
            })
        }
        atoms.append(Atom(fieldsOf: "stsc") { writer in
            writer.write(versionAndFlags: 0)
            writer.write(UInt32(chunkRuns.count))
            for run in chunkRuns {
                writer.write(run.firstChunk)
                writer.write(run.samplesPerChunk)
                writer.write(run.descriptionID)
            }
        })
        atoms.append(Atom(fieldsOf: "stsz") { writer in
            writer.write(versionAndFlags: 0)
            switch sizes {
            case .uniform(let size, let count):
                writer.write(size)
                writer.write(count)
            case .each(let sizes):
                writer.write(UInt32(0))
                writer.write(UInt32(sizes.count))
                for size in sizes { writer.write(size) }
            }
        })
        let wide = chunkOffsets.contains { $0 > UInt64(UInt32.max) }
        atoms.append(Atom(fieldsOf: wide ? "co64" : "stco") { writer in
            writer.write(versionAndFlags: 0)
            writer.write(UInt32(chunkOffsets.count))
            for offset in chunkOffsets {
                if wide { writer.write(offset) } else { writer.write(UInt32(truncatingIfNeeded: offset)) }
            }
        })
        return atoms + other
    }
}
