import Foundation

// MPEG-4 audio files, M4A as Apple's encoder writes them: one track of AAC
// or Apple Lossless, its priming and length in an `iTunSMPB` tag, and in an
// edit list, which other readers take.

enum MPEG4File {

    /// A box: its type, and where its contents are in the file.
    private struct Box {
        var type: UInt32
        var start: Int64
        var end: Int64
    }

    /// The boxes from `start` to `end`.
    private static func boxes(_ storage: AudioFileStorage, from start: Int64, to end: Int64) -> [Box] {
        var boxes: [Box] = []
        var offset = start
        while offset + 8 <= end {
            let header = storage.read(at: offset, count: 16)
            guard var size = header.big(UInt32.self, at: 0).map(Int64.init), let type = header.big(UInt32.self, at: 4) else { break }
            var contents = offset + 8
            if size == 1 {
                guard let large = header.big(UInt64.self, at: 8) else { break }
                size = Int64(clamping: large)
                contents += 8
            } else if size == 0 {
                size = end - offset
            }
            guard size >= contents - offset, size <= end - offset else { break }
            boxes.append(Box(type: type, start: contents, end: offset + size))
            offset += size
        }
        return boxes
    }

    private static func child(_ storage: AudioFileStorage, _ box: Box, _ path: StaticString...) -> Box? {
        var current = box
        for type in path {
            let code = fourCharacterCode(type)
            guard let next = boxes(storage, from: current.start, to: current.end).first(where: { $0.type == code }) else { return nil }
            current = next
        }
        return current
    }

    private static func contents(_ storage: AudioFileStorage, _ box: Box) -> [UInt8] {
        storage.read(at: box.start, count: Int(box.end - box.start))
    }

    static func read(_ storage: AudioFileStorage) -> (AudioFileTypeID, AudioFileLayout)? {
        let top = boxes(storage, from: 0, to: storage.size)
        guard let ftyp = top.first, ftyp.type == fourCharacterCode("ftyp"),
              let moov = top.first(where: { $0.type == fourCharacterCode("moov") }) else { return nil }
        let brand = contents(storage, ftyp).big(UInt32.self, at: 0) ?? 0
        let type = brand == fourCharacterCode("M4A ") ? kAudioFileM4AType : brand == fourCharacterCode("M4B ") ? kAudioFileM4BType : kAudioFileMPEG4Type
        // The first track of sound.
        let tracks = boxes(storage, from: moov.start, to: moov.end).filter { $0.type == fourCharacterCode("trak") }
        guard let track = tracks.first(where: { track in
            child(storage, track, "mdia", "hdlr").map { contents(storage, $0).big(UInt32.self, at: 8) == fourCharacterCode("soun") } ?? false
        }), let mdhd = child(storage, track, "mdia", "mdhd"), let stbl = child(storage, track, "mdia", "minf", "stbl"),
              let stsd = child(storage, stbl, "stsd") else { return nil }
        let header = contents(storage, mdhd)
        let timescale = header.first == 1 ? header.big(UInt32.self, at: 20) : header.big(UInt32.self, at: 12)
        // The sample entry.
        guard let entry = boxes(storage, from: stsd.start + 8, to: stsd.end).first else { return nil }
        let sampleEntry = contents(storage, entry)
        guard let version = sampleEntry.big(UInt16.self, at: 8), let channels = sampleEntry.big(UInt16.self, at: 16),
              let fixedRate = sampleEntry.big(UInt32.self, at: 24) else { return nil }
        let childrenStart = entry.start + 28 + (version == 1 ? 16 : version == 2 ? 36 : 0)
        var rate = Double(fixedRate >> 16)
        if rate == 0, let timescale { rate = Double(timescale) }
        var format = AudioStreamBasicDescription()
        format.mSampleRate = rate
        format.mChannelsPerFrame = UInt32(channels)
        var cookie: [UInt8] = []
        let children = boxes(storage, from: childrenStart, to: entry.end)
        switch entry.type {
        case fourCharacterCode("mp4a"):
            guard let esds = children.first(where: { $0.type == fourCharacterCode("esds") }) else { return nil }
            cookie = Array(contents(storage, esds).dropFirst(4))
            format.mFormatID = kAudioFormatMPEG4AAC
            if let configuration = audioSpecificConfig(inCookie: cookie), let objectType = configuration.first.map({ $0 >> 3 }) {
                if objectType == 5 || objectType == 29 { format.mFormatID = kAudioFormatMPEG4AAC_HE }
            }
        case fourCharacterCode("alac"):
            guard let alac = children.first(where: { $0.type == fourCharacterCode("alac") }) else { return nil }
            cookie = Array(contents(storage, alac).dropFirst(4))
            format.mFormatID = kAudioFormatAppleLossless
        default:
            return nil
        }
        // The packets: their sizes, chunks and lengths.
        guard let stsz = child(storage, stbl, "stsz").map({ contents(storage, $0) }),
              let stsc = child(storage, stbl, "stsc").map({ contents(storage, $0) }),
              let stts = child(storage, stbl, "stts").map({ contents(storage, $0) }) else { return nil }
        let chunkOffsets: [Int64]
        if let stco = child(storage, stbl, "stco").map({ contents(storage, $0) }) {
            let count = Int(stco.big(UInt32.self, at: 4) ?? 0)
            chunkOffsets = (0..<min(count, stco.count / 4)).compactMap { stco.big(UInt32.self, at: 8 + $0 * 4).map(Int64.init) }
        } else if let co64 = child(storage, stbl, "co64").map({ contents(storage, $0) }) {
            let count = Int(co64.big(UInt32.self, at: 4) ?? 0)
            chunkOffsets = (0..<min(count, co64.count / 8)).compactMap { co64.big(UInt64.self, at: 8 + $0 * 8).flatMap(Int64.init(exactly:)).flatMap { $0 < Int64.max / 2 ? $0 : nil } }
        } else {
            return nil
        }
        guard let fixedSize = stsz.big(UInt32.self, at: 4), let count = stsz.big(UInt32.self, at: 8) else { return nil }
        // A corrupt file may say it has any number: no more than it describes,
        // or of one size, than days of sound.
        guard Int(count) <= (fixedSize != 0 ? 1 << 24 : stsz.count / 4) else { return nil }
        let sizes = (0..<Int(count)).map { fixedSize != 0 ? fixedSize : stsz.big(UInt32.self, at: 12 + $0 * 4) ?? 0 }
        var lengths: [UInt32] = []
        for index in 0..<Int(stts.big(UInt32.self, at: 4) ?? 0) {
            guard let runs = stts.big(UInt32.self, at: 8 + index * 8), let delta = stts.big(UInt32.self, at: 12 + index * 8) else { break }
            lengths += [UInt32](repeating: delta, count: min(Int(runs), sizes.count - lengths.count))
        }
        var runs: [(first: Int, samples: Int)] = []
        for index in 0..<Int(stsc.big(UInt32.self, at: 4) ?? 0) {
            guard let first = stsc.big(UInt32.self, at: 8 + index * 12), let samples = stsc.big(UInt32.self, at: 12 + index * 12) else { break }
            runs.append((Int(first) - 1, Int(samples)))
        }
        var places: [(offset: Int64, size: UInt32)] = []
        places.reserveCapacity(sizes.count)
        for (chunk, start) in chunkOffsets.enumerated() {
            let samples = runs.last(where: { $0.first <= chunk })?.samples ?? 0
            var offset = start
            for _ in 0..<min(samples, sizes.count - places.count) {
                places.append((offset, sizes[places.count]))
                offset += Int64(sizes[places.count - 1])
            }
        }
        guard places.count == sizes.count else { return nil }
        let fixedLength = Set(lengths).count == 1 ? lengths.first ?? 0 : 0
        format.mFramesPerPacket = fixedLength
        var layout = AudioFileLayout(format: format)
        layout.cookie = cookie
        let mdat = top.first { $0.type == fourCharacterCode("mdat") }
        layout.dataOffset = mdat?.start ?? places.first?.offset ?? 0
        layout.packets = places.enumerated().map { index, place in
            AudioFilePacket(offset: place.offset - layout.dataOffset, size: place.size,
                            frames: index < lengths.count ? lengths[index] : fixedLength)
        }
        layout.byteCount = mdat.map { $0.end - $0.start } ?? places.reduce(0) { $0 + Int64($1.size) }
        // Its priming and length: the tag's, or the edit list's.
        if let gapless = gaplessTag(storage, moov) {
            layout.priming = gapless.priming
            layout.remainder = gapless.remainder
            layout.validFrames = gapless.valid
        } else if let edit = child(storage, track, "edts", "elst").map({ contents(storage, $0) }),
                  let movie = child(storage, moov, "mvhd").map({ contents(storage, $0) }) {
            let wide = edit.first == 1
            let movieScale = Double((movie.first == 1 ? movie.big(UInt32.self, at: 20) : movie.big(UInt32.self, at: 12)) ?? 0)
            let duration = wide ? edit.big(Int64.self, at: 8) : edit.big(UInt32.self, at: 8).map(Int64.init)
            let start = wide ? edit.big(Int64.self, at: 16) : edit.big(Int32.self, at: 12).map(Int64.init)
            if let duration, let start, start >= 0, movieScale > 0, let timescale, timescale > 0 {
                let valid = Int64(exactly: (Double(duration) * Double(timescale) / movieScale).rounded()) ?? 0
                guard valid >= 0, valid < Int64.max / 4, start < Int64.max / 4 else { return nil }
                layout.priming = Int32(clamping: start)
                layout.validFrames = valid
                layout.remainder = Int32(clamping: max(0, layout.totalFrames - Int64(start) - valid))
            }
        }
        return (type, layout)
    }

    /// What an `iTunSMPB` tag says: the priming, the remainder, and the
    /// frames of sound.
    private static func gaplessTag(_ storage: AudioFileStorage, _ moov: Box) -> (priming: Int32, remainder: Int32, valid: Int64)? {
        guard let meta = child(storage, moov, "udta", "meta") else { return nil }
        // `meta` is a full box: its children start after its version.
        guard let ilst = boxes(storage, from: meta.start + 4, to: meta.end).first(where: { $0.type == fourCharacterCode("ilst") }) else { return nil }
        for item in boxes(storage, from: ilst.start, to: ilst.end) where item.type == fourCharacterCode("----") {
            let parts = boxes(storage, from: item.start, to: item.end)
            guard let name = parts.first(where: { $0.type == fourCharacterCode("name") }),
                  String(decoding: contents(storage, name).dropFirst(4), as: UTF8.self) == "iTunSMPB",
                  let data = parts.first(where: { $0.type == fourCharacterCode("data") }) else { continue }
            let fields = String(decoding: contents(storage, data).dropFirst(8), as: UTF8.self).split(separator: " ")
            guard fields.count >= 4, let priming = Int32(fields[1], radix: 16), let remainder = Int32(fields[2], radix: 16),
                  let valid = Int64(fields[3], radix: 16) else { return nil }
            return (priming, remainder, valid)
        }
        return nil
    }

    // MARK: Writing

    /// The header: the file's type, then filler to where the audio starts,
    /// in a `mdat` of 64-bit size.
    static func header(type: AudioFileTypeID, byteCount: Int64) -> [UInt8] {
        var header = ByteWriter()
        let brand = type == kAudioFileM4BType ? fourCharacterCode("M4B ") : type == kAudioFileM4AType ? fourCharacterCode("M4A ") : fourCharacterCode("mp42")
        box(&header, "ftyp") { ftyp in
            ftyp.code(brand)
            ftyp.big(UInt32(0))
            for compatible in [brand, fourCharacterCode("mp42"), fourCharacterCode("isom")] { ftyp.code(compatible) }
        }
        let filler = Int(audioDataAlignment) - 16 - header.bytes.count
        header.big(UInt32(filler))
        header.code(fourCharacterCode("free"))
        header.zeros(filler - 8)
        header.big(UInt32(1))
        header.code(fourCharacterCode("mdat"))
        header.big(UInt64(16 + byteCount))
        return header.bytes
    }

    private static func box(_ writer: inout ByteWriter, _ type: StaticString, version: UInt8? = nil, flags: UInt32 = 0,
                            _ body: (inout ByteWriter) -> Void) {
        var contents = ByteWriter()
        if let version { contents.big(UInt32(version) << 24 | flags) }
        body(&contents)
        writer.big(UInt32(8 + contents.bytes.count))
        writer.code(fourCharacterCode(type))
        writer.append(contents.bytes)
    }

    /// The movie, which describes the packets written, after them.
    static func movie(_ layout: AudioFileLayout) -> [UInt8] {
        let format = layout.format
        let rate = UInt32(format.mSampleRate.rounded())
        let total = layout.totalFrames, valid = layout.soundFrames
        let matrix: [UInt32] = [0x0001_0000, 0, 0, 0, 0x0001_0000, 0, 0, 0, 0x4000_0000]
        let offset = layout.dataOffset
        var moov = ByteWriter()
        box(&moov, "moov") { moov in
            box(&moov, "mvhd", version: 0) { mvhd in
                mvhd.big(UInt32(0))
                mvhd.big(UInt32(0))
                mvhd.big(rate)
                mvhd.big(UInt32(clamping: valid))
                mvhd.big(UInt32(0x0001_0000))
                mvhd.big(UInt16(0x0100))
                mvhd.zeros(10)
                for value in matrix { mvhd.big(value) }
                mvhd.zeros(24)
                mvhd.big(UInt32(2))
            }
            box(&moov, "trak") { trak in
                box(&trak, "tkhd", version: 0, flags: 7) { tkhd in
                    tkhd.big(UInt32(0))
                    tkhd.big(UInt32(0))
                    tkhd.big(UInt32(1))
                    tkhd.big(UInt32(0))
                    tkhd.big(UInt32(clamping: valid))
                    tkhd.zeros(8)
                    tkhd.big(UInt16(0))
                    tkhd.big(UInt16(0))
                    tkhd.big(UInt16(0x0100))
                    tkhd.big(UInt16(0))
                    for value in matrix { tkhd.big(value) }
                    tkhd.big(UInt32(0))
                    tkhd.big(UInt32(0))
                }
                box(&trak, "edts") { edts in
                    box(&edts, "elst", version: 0) { elst in
                        elst.big(UInt32(1))
                        elst.big(UInt32(clamping: valid))
                        elst.big(Int32(layout.priming))
                        elst.big(UInt32(0x0001_0000))
                    }
                }
                box(&trak, "mdia") { mdia in
                    box(&mdia, "mdhd", version: 0) { mdhd in
                        mdhd.big(UInt32(0))
                        mdhd.big(UInt32(0))
                        mdhd.big(rate)
                        mdhd.big(UInt32(clamping: total))
                        mdhd.big(UInt16(0x55C4))
                        mdhd.big(UInt16(0))
                    }
                    box(&mdia, "hdlr", version: 0) { hdlr in
                        hdlr.big(UInt32(0))
                        hdlr.code(fourCharacterCode("soun"))
                        hdlr.zeros(12)
                        hdlr.append(Array("SoundHandler".utf8) + [0])
                    }
                    box(&mdia, "minf") { minf in
                        box(&minf, "smhd", version: 0) { $0.big(UInt32(0)) }
                        box(&minf, "dinf") { dinf in
                            box(&dinf, "dref", version: 0) { dref in
                                dref.big(UInt32(1))
                                box(&dref, "url ", version: 0, flags: 1) { _ in }
                            }
                        }
                        box(&minf, "stbl") { stbl in
                            sampleTable(&stbl, layout, offset: offset)
                        }
                    }
                }
            }
            box(&moov, "udta") { udta in
                box(&udta, "meta", version: 0) { meta in
                    box(&meta, "hdlr", version: 0) { hdlr in
                        hdlr.big(UInt32(0))
                        hdlr.code(fourCharacterCode("mdir"))
                        hdlr.code(fourCharacterCode("appl"))
                        hdlr.zeros(9)
                    }
                    box(&meta, "ilst") { ilst in
                        box(&ilst, "----") { item in
                            box(&item, "mean", version: 0) { $0.append(Array("com.apple.iTunes".utf8)) }
                            box(&item, "name", version: 0) { $0.append(Array("iTunSMPB".utf8)) }
                            box(&item, "data") { data in
                                data.big(UInt32(1))
                                data.big(UInt32(0))
                                data.append(Array(gaplessTag(layout).utf8))
                            }
                        }
                    }
                }
            }
        }
        return moov.bytes
    }

    /// An `iTunSMPB` tag, as Apple's encoder writes it.
    static func gaplessTag(_ layout: AudioFileLayout) -> String {
        func hex<T: BinaryInteger>(_ value: T, _ digits: Int) -> String {
            let text = String(value, radix: 16, uppercase: true)
            return String(repeating: "0", count: max(0, digits - text.count)) + text
        }
        let fields = [hex(0, 8), hex(layout.priming, 8), hex(layout.remainder, 8), hex(layout.soundFrames, 16)]
            + [String](repeating: hex(0, 8), count: 8)
        return " " + fields.joined(separator: " ")
    }

    private static func sampleTable(_ stbl: inout ByteWriter, _ layout: AudioFileLayout, offset: Int64) {
        let format = layout.format
        box(&stbl, "stsd", version: 0) { stsd in
            stsd.big(UInt32(1))
            let isLossless = format.mFormatID == kAudioFormatAppleLossless
            box(&stsd, isLossless ? "alac" : "mp4a") { entry in
                entry.zeros(6)
                entry.big(UInt16(1))
                entry.zeros(8)
                entry.big(UInt16(format.mChannelsPerFrame))
                entry.big(UInt16(16))
                entry.zeros(4)
                let rate = UInt32(format.mSampleRate.rounded())
                entry.big(rate <= 0xFFFF ? rate << 16 : 0)
                if isLossless {
                    box(&entry, "alac", version: 0) { $0.append(layout.cookie) }
                } else {
                    box(&entry, "esds", version: 0) { $0.append(layout.cookie) }
                }
            }
        }
        let lengths = layout.packets.map(\.frames)
        box(&stbl, "stts", version: 0) { stts in
            var runs: [(count: UInt32, delta: UInt32)] = []
            for length in lengths {
                if let last = runs.last, last.delta == length { runs[runs.count - 1].count += 1 } else { runs.append((1, length)) }
            }
            stts.big(UInt32(runs.count))
            for run in runs {
                stts.big(run.count)
                stts.big(run.delta)
            }
        }
        // One chunk of every packet, as they're written in turn.
        box(&stbl, "stsc", version: 0) { stsc in
            stsc.big(UInt32(layout.packets.isEmpty ? 0 : 1))
            if !layout.packets.isEmpty {
                stsc.big(UInt32(1))
                stsc.big(UInt32(layout.packets.count))
                stsc.big(UInt32(1))
            }
        }
        box(&stbl, "stsz", version: 0) { stsz in
            stsz.big(UInt32(0))
            stsz.big(UInt32(layout.packets.count))
            for packet in layout.packets { stsz.big(packet.size) }
        }
        if offset > Int64(UInt32.max) {
            box(&stbl, "co64", version: 0) { co64 in
                co64.big(UInt32(layout.packets.isEmpty ? 0 : 1))
                if !layout.packets.isEmpty { co64.big(UInt64(offset)) }
            }
        } else {
            box(&stbl, "stco", version: 0) { stco in
                stco.big(UInt32(layout.packets.isEmpty ? 0 : 1))
                if !layout.packets.isEmpty { stco.big(UInt32(offset)) }
            }
        }
    }
}
