import AudioToolbox
import Foundation
import Testing

/// How an audio file's bytes are parsed as they come, by Apple's
/// AudioToolbox on its platforms, and by this package's on Linux. The files
/// are made here, a byte at a time, so that both parse the same.
@Suite struct AudioFileStreamConformanceTests {

    // MARK: Files

    private static func big<T: FixedWidthInteger>(_ value: T) -> [UInt8] { withUnsafeBytes(of: value.bigEndian) { Array($0) } }

    private static func little<T: FixedWidthInteger>(_ value: T) -> [UInt8] { withUnsafeBytes(of: value.littleEndian) { Array($0) } }

    private static func code(_ string: String) -> [UInt8] { Array(string.utf8) }

    private static func joined(_ parts: [UInt8]...) -> [UInt8] { Array(parts.joined()) }

    private static func zeros(_ count: Int) -> [UInt8] { [UInt8](repeating: 0, count: count) }

    private static func audio(_ count: Int) -> [UInt8] { (0..<count).map { UInt8(truncatingIfNeeded: $0 * 7 + $0 >> 8) } }

    /// 1000 frames of 16-bit stereo at 44100, with what follows it.
    private static func wave(after: [UInt8] = []) -> [UInt8] {
        let format = joined(little(UInt16(1)), little(UInt16(2)), little(UInt32(44100)), little(UInt32(176400)), little(UInt16(4)), little(UInt16(16)))
        return joined(code("RIFF"), little(UInt32(4036)), code("WAVEfmt "), little(UInt32(16)), format, code("data"), little(UInt32(4000)), audio(4000), after)
    }

    /// The same of big-endian samples, at 48000.
    private static func aiff() -> [UInt8] {
        let common = joined(big(UInt16(2)), big(UInt32(1000)), big(UInt16(16)), big(UInt16(0x400E)), big(UInt64(48000) << 48))
        return joined(code("FORM"), big(UInt32(4046)), code("AIFFCOMM"), big(UInt32(18)), common, code("SSND"), big(UInt32(4008)), zeros(8), audio(4000))
    }

    /// The sizes of 40 packets.
    private static let sizes: [Int] = (0..<40).map { 60 + $0 * 37 % 90 }

    private static func caf(linear: Bool, table: Bool = true) -> [UInt8] {
        func chunk(_ type: String, _ body: [UInt8]...) -> [UInt8] {
            let body = Array(body.joined())
            return joined(code(type), big(Int64(body.count)), body)
        }
        let start = joined(code("caff"), big(UInt32(0x0001_0000)))
        let rate = big(Double(44100).bitPattern)
        if linear {
            let description = joined(code("lpcm"), big(UInt32(2)), big(UInt32(4)), big(UInt32(1)), big(UInt32(2)), big(UInt32(16)))
            return joined(start, chunk("desc", rate, description), chunk("data", zeros(4), audio(4000)))
        }
        let description = joined(code("aac "), big(UInt32(0)), big(UInt32(0)), big(UInt32(1024)), big(UInt32(2)), big(UInt32(0)))
        let numbers = sizes.flatMap { size -> [UInt8] in size < 128 ? [UInt8(size)] : [0x81, UInt8(size & 0x7F)] }
        let packets = chunk("pakt", big(Int64(40)), big(Int64(38748)), big(Int32(2112)), big(Int32(100)), numbers)
        return joined(start, chunk("desc", rate, description), chunk("chan", big(kAudioChannelLayoutTag_Stereo), zeros(8)), table ? packets : [],
                      chunk("data", zeros(4), audio(sizes.reduce(0, +))))
    }

    /// HE-AAC's cookie, as Apple's encoder gives it: plain AAC at 22050,
    /// with an extension.
    private static let replicatedCookie: [UInt8] = [
        3, 0x80, 0x80, 0x80, 0x25, 0, 0, 0, 4, 0x80, 0x80, 0x80, 0x17, 0x40, 0x14, 0, 0x18, 0, 0, 0, 0x2B, 0xA8, 0, 0, 0xFA, 0,
        5, 0x80, 0x80, 0x80, 5, 0x13, 0x90, 0x56, 0xE5, 0xA0, 6, 0x80, 0x80, 0x80, 1, 2,
    ]

    /// An MPEG-4 file of HE-AAC, described before its audio or after it.
    private static func mpeg4(describedFirst: Bool = true) -> [UInt8] {
        func box(_ type: String, _ body: [UInt8]...) -> [UInt8] {
            let body = Array(body.joined())
            return joined(big(UInt32(8 + body.count)), code(type), body)
        }
        let matrix = joined(big(UInt32(0x10000)), zeros(12), big(UInt32(0x10000)), zeros(12), big(UInt32(0x4000_0000)))
        let file = box("ftyp", code("M4A "), zeros(4), code("M4A mp42isom"))
        func movie(_ offset: Int) -> [UInt8] {
            let entry = box("mp4a", zeros(6), big(UInt16(1)), zeros(8), big(UInt16(2)), big(UInt16(16)), zeros(4), big(UInt32(22050 << 16)),
                            box("esds", zeros(4), replicatedCookie))
            let table = box("stbl", box("stsd", zeros(4), big(UInt32(1)), entry),
                            box("stts", zeros(4), big(UInt32(1)), big(UInt32(40)), big(UInt32(1024))),
                            box("stsc", zeros(4), big(UInt32(1)), big(UInt32(1)), big(UInt32(40)), big(UInt32(1))),
                            box("stsz", zeros(8), big(UInt32(40)), sizes.flatMap { big(UInt32($0)) }),
                            box("stco", zeros(4), big(UInt32(1)), big(UInt32(offset))))
            let information = box("minf", box("smhd", zeros(8)), box("dinf", box("dref", zeros(4), big(UInt32(1)), box("url ", big(UInt32(1))))), table)
            let media = box("mdia", box("mdhd", zeros(12), big(UInt32(22050)), big(UInt32(40960)), big(UInt32(0x55C4_0000))),
                            box("hdlr", zeros(8), code("soun"), zeros(13)), information)
            let header = box("tkhd", big(UInt32(7)), zeros(8), big(UInt32(1)), zeros(4), big(UInt32(40960)), zeros(12), big(UInt32(0x0100_0000)), matrix, zeros(8))
            let movieHeader = box("mvhd", zeros(12), big(UInt32(22050)), big(UInt32(40960)), big(UInt32(0x10000)), big(UInt32(0x0100_0000)), zeros(8),
                                  matrix, zeros(24), big(UInt32(2)))
            return box("moov", movieHeader, box("trak", header, media))
        }
        let data = box("mdat", audio(sizes.reduce(0, +)))
        guard describedFirst else { return joined(file, data, movie(file.count + 8)) }
        return joined(file, movie(file.count + movie(0).count + 8), data)
    }

    /// A packet of AAC: Apple's says less of a stream whose first isn't one.
    private static let silence: [UInt8] = [0x21, 0x20, 0x03, 0x40, 0x68, 0x1C]

    /// 40 frames of AAC, stereo at 44100.
    private static func adts() -> [UInt8] {
        sizes.flatMap { size -> [UInt8] in
            let length = size + 7
            let header: [UInt8] = [0xFF, 0xF9, 0x50, 0x80 | UInt8(length >> 11), UInt8(length >> 3 & 0xFF), UInt8(length & 7) << 5 | 0x1F, 0xFC]
            return joined(header, silence, zeros(size - silence.count))
        }
    }

    /// 40 frames of MP3, of 128000 bits a second at 44100.
    private static func mp3(tag: Bool = false, id3: Int = 0) -> [UInt8] {
        let before = id3 > 0 ? joined(code("ID3"), [3, 0, 0, 0, 0, UInt8(id3 >> 7), UInt8(id3 & 0x7F)], zeros(id3)) : []
        let header: [UInt8] = [0xFF, 0xFB, 0x90, 0x64]
        // 40 frames, then the encoder's name and its gaps: 576 and 1404.
        let xing = joined(code("Info"), big(UInt32(3)), big(UInt32(40)), big(UInt32(41 * 417)), code("LAME3.100"), zeros(12), [0x24, 0x05, 0x7C])
        let first = tag ? joined(header, zeros(32), xing, zeros(417 - 36 - xing.count)) : []
        let frames = [[UInt8]](repeating: joined(header, zeros(413)), count: 40)
        return joined(before, first, Array(frames.joined()))
    }

    /// The properties a stream should tell of: all of them here and from
    /// macOS 27, but not `added` from Apple's before it.
    private static func properties(_ names: [String], added: String) -> [String] {
        #if os(macOS)
        if #unavailable(macOS 27) { return names.filter { $0 != added } }
        #endif
        return names
    }

    // MARK: Parsing

    private final class Parser {

        var id: AudioFileStreamID!

        /// What it's found, each property once.
        var found: [String] = []

        /// Each packet: the bytes it was found in and its own.
        var packets: [[UInt8]] = []

        /// The packets given at once.
        var runs: [Int] = []

        var hasDescriptions = false

        init(hint: AudioFileTypeID = 0) {
            let status = AudioFileStreamOpen(Unmanaged.passUnretained(self).toOpaque(), { client, _, property, flags in
                let parser = Unmanaged<Parser>.fromOpaque(client).takeUnretainedValue()
                let name = AudioFileStreamConformanceTests.name(property)
                if !parser.found.contains(name) { parser.found.append(name) }
                #expect(flags.pointee.contains(.propertyIsCached))
            }, { client, size, count, data, descriptions in
                let parser = Unmanaged<Parser>.fromOpaque(client).takeUnretainedValue()
                parser.runs.append(Int(count))
                let bytes = UnsafeRawBufferPointer(start: data, count: Int(size))
                if let descriptions {
                    parser.hasDescriptions = true
                    for packet in UnsafeBufferPointer(start: descriptions, count: Int(count)) {
                        let start = Int(packet.mStartOffset)
                        parser.packets.append(Array(bytes[start..<(start + Int(packet.mDataByteSize))]))
                    }
                } else {
                    let each = Int(size / count)
                    for packet in 0..<Int(count) { parser.packets.append(Array(bytes[(packet * each)..<((packet + 1) * each)])) }
                }
            }, hint, &id)
            #expect(status == noErr)
        }

        deinit { AudioFileStreamClose(id) }

        @discardableResult
        func parse(_ bytes: some Sequence<UInt8>, _ flags: AudioFileStreamParseFlags = []) -> OSStatus {
            let bytes = Array(bytes)
            return AudioFileStreamParseBytes(id, UInt32(bytes.count), bytes, flags)
        }

        /// Parses a file by pieces: the first status that isn't `noErr`.
        func parse(_ file: [UInt8], by count: Int) -> OSStatus {
            for start in stride(from: 0, to: file.count, by: count) {
                let status = parse(file[start..<min(file.count, start + count)])
                if status != noErr { return status }
            }
            return noErr
        }

        func get<Value>(_ property: AudioFileStreamPropertyID, _ initial: Value) -> (OSStatus, Value) {
            var value = initial
            var size = UInt32(MemoryLayout<Value>.size)
            let status = AudioFileStreamGetProperty(id, property, &size, &value)
            return (status, value)
        }

        func data(_ property: AudioFileStreamPropertyID) -> [UInt8]? {
            var size: UInt32 = 0
            guard AudioFileStreamGetPropertyInfo(id, property, &size, nil) == noErr else { return nil }
            var bytes = [UInt8](repeating: 0, count: Int(size))
            guard AudioFileStreamGetProperty(id, property, &size, &bytes) == noErr else { return nil }
            return bytes
        }

        func seek(_ packet: Int64) -> (status: OSStatus, offset: Int64, isEstimated: Bool) {
            var offset: Int64 = 0
            var flags = AudioFileStreamSeekFlags()
            let status = AudioFileStreamSeek(id, packet, &offset, &flags)
            return (status, offset, flags.contains(.offsetIsEstimated))
        }
    }

    private static func name(_ property: UInt32) -> String {
        String(decoding: withUnsafeBytes(of: property.bigEndian) { Array($0) }, as: UTF8.self)
    }

    private func dataFormat(_ parser: Parser) -> AudioStreamBasicDescription {
        parser.get(kAudioFileStreamProperty_DataFormat, AudioStreamBasicDescription()).1
    }

    // MARK: Linear PCM

    @Test(arguments: [1, 7, 333, 1000, 100_000]) func itParsesWAVE(by count: Int) {
        let parser = Parser()
        #expect(parser.parse(Self.wave(after: Self.joined(Self.code("LIST"), Self.little(UInt32(4)), [1, 2, 3, 4])), by: count) == noErr)
        #expect(parser.found == ["ffmt", "dfmt", "bcnt", "doff", "pcnt", "redy"])
        #expect(parser.get(kAudioFileStreamProperty_FileFormat, UInt32(0)).1 == kAudioFileWAVEType)
        let format = dataFormat(parser)
        #expect(format.mSampleRate == 44100 && format.mFormatID == kAudioFormatLinearPCM && format.mFormatFlags == 12)
        #expect(format.mBytesPerPacket == 4 && format.mFramesPerPacket == 1 && format.mChannelsPerFrame == 2 && format.mBitsPerChannel == 16)
        #expect(parser.get(kAudioFileStreamProperty_DataOffset, Int64(0)).1 == 44)
        #expect(parser.get(kAudioFileStreamProperty_AudioDataByteCount, UInt64(0)).1 == 4000)
        #expect(parser.get(kAudioFileStreamProperty_AudioDataPacketCount, UInt64(0)).1 == 1000)
        // What follows the audio isn't given.
        #expect(!parser.hasDescriptions)
        #expect(parser.packets.count == 1000)
        #expect(parser.packets.flatMap { $0 } == Self.audio(4000))
    }

    @Test func itGivesAPacketThatStraddlesByItself() {
        let parser = Parser()
        #expect(parser.parse(Self.wave(), by: 1001) == noErr)
        #expect(Array(parser.runs.prefix(6)) == [239, 1, 249, 1, 249, 1])
    }

    @Test func itParsesAIFF() {
        let parser = Parser()
        #expect(parser.parse(Self.aiff(), by: 777) == noErr)
        #expect(parser.found == ["ffmt", "dfmt", "bcnt", "doff", "pcnt", "redy"])
        let format = dataFormat(parser)
        #expect(format.mSampleRate == 48000 && format.mFormatFlags == 14 && format.mBytesPerPacket == 4)
        #expect(parser.packets.flatMap { $0 } == Self.audio(4000))
    }

    @Test func itParsesCAFOfLinearPCM() {
        let parser = Parser()
        #expect(parser.parse(Self.caf(linear: true), by: 777) == noErr)
        #expect(parser.found == ["ffmt", "dfmt", "bcnt", "doff", "redy"])
        #expect(dataFormat(parser).mFormatFlags == 12)
        #expect(parser.get(kAudioFileStreamProperty_AudioDataPacketCount, UInt64(9)).1 == 0)
        #expect(parser.packets.flatMap { $0 } == Self.audio(4000))
    }

    // MARK: Coded audio

    @Test(arguments: [1, 250, 1000, 100_000]) func itParsesCAFByItsTable(by count: Int) {
        let parser = Parser()
        #expect(parser.parse(Self.caf(linear: false), by: count) == noErr)
        #expect(parser.found == ["ffmt", "dfmt", "cmap", "pnfo", "psze", "bcnt", "doff", "redy"])
        #expect(parser.get(kAudioFileStreamProperty_MaximumPacketSize, UInt32(0)).1 == UInt32(Self.sizes.max()!))
        let table = parser.get(kAudioFileStreamProperty_PacketTableInfo, AudioFilePacketTableInfo()).1
        #expect(table.mPrimingFrames == 2112 && table.mRemainderFrames == 100 && table.mNumberValidFrames == 38748)
        #expect(parser.hasDescriptions)
        #expect(parser.packets.map(\.count) == Self.sizes)
        #expect(parser.packets.flatMap { $0 } == Self.audio(Self.sizes.reduce(0, +)))
        let place = parser.seek(5)
        #expect(place.status == noErr && place.offset == Int64(Self.sizes[..<5].reduce(0, +)) && !place.isEstimated)
        #expect(parser.seek(41).status == -39)
    }

    @Test func itCantTellACAFsPacketsWithoutATable() {
        let parser = Parser()
        #expect(parser.parse(Self.caf(linear: false, table: false), by: 1000) == kAudioFileStreamError_NotOptimized)
        #expect(parser.packets.isEmpty)
    }

    @Test(arguments: [1, 250, 1000, 100_000]) func itParsesADTS(by count: Int) {
        let parser = Parser()
        #expect(parser.parse(Self.adts(), by: count) == noErr)
        #expect(parser.found == Self.properties(["ffmt", "mgic", "flst", "dfmt", "cmap", "doff", "redy"], added: "cmap"))
        let format = dataFormat(parser)
        #expect(format.mSampleRate == 44100 && format.mFormatID == kAudioFormatMPEG4AAC && format.mFramesPerPacket == 1024 && format.mChannelsPerFrame == 2)
        #expect(parser.data(kAudioFileStreamProperty_MagicCookieData) == [
            3, 0x80, 0x80, 0x80, 0x22, 0, 0, 0, 4, 0x80, 0x80, 0x80, 0x14, 0x40, 0x14, 0, 0x18, 0, 0, 0, 0, 0, 0, 0, 0, 0,
            5, 0x80, 0x80, 0x80, 2, 0x12, 0x10, 6, 0x80, 0x80, 0x80, 1, 2,
        ])
        #expect(parser.get(kAudioFileStreamProperty_AudioDataPacketCount, UInt64(0)).0 == kAudioFileStreamError_ValueUnknown)
        // Packets are without their headers.
        #expect(parser.packets.map(\.count) == Self.sizes)
        #expect(parser.packets.allSatisfy { $0.starts(with: Self.silence) })
    }

    @Test func itParsesMP3() {
        let parser = Parser()
        #expect(parser.parse(Self.mp3(id3: 200), by: 1000) == noErr)
        #expect(parser.found == ["ffmt", "dfmt", "doff", "redy"])
        let format = dataFormat(parser)
        #expect(format.mFormatID == kAudioFormatMPEGLayer3 && format.mFramesPerPacket == 1152 && format.mSampleRate == 44100)
        #expect(parser.get(kAudioFileStreamProperty_DataOffset, Int64(0)).1 == 210)
        #expect(parser.get(kAudioFileStreamProperty_BitRate, UInt32(0)).1 == 128000)
        #expect(parser.packets.map(\.count) == [Int](repeating: 417, count: 40))
        let place = parser.seek(5)
        #expect(place.offset == 2085 && place.isEstimated)
    }

    @Test(arguments: [1, 250, 1000, 100_000]) func itParsesMPEG4(by count: Int) {
        let parser = Parser()
        #expect(parser.parse(Self.mpeg4(), by: count) == noErr)
        let first = Self.properties(["ffmt", "rrap", "dfmt", "mgic", "flst", "bcnt", "pcnt", "psze", "doff"], added: "rrap")
        #expect(Array(parser.found.prefix(first.count)) == first)
        #expect(parser.found.last == "redy")
        #expect(parser.get(kAudioFileStreamProperty_FileFormat, UInt32(0)).1 == kAudioFileM4AType)
        let format = dataFormat(parser)
        #expect(format.mFormatID == kAudioFormatMPEG4AAC && format.mSampleRate == 22050 && format.mFramesPerPacket == 1024)
        #expect(parser.data(kAudioFileStreamProperty_FormatList)?.count == 96)
        #expect(parser.data(kAudioFileStreamProperty_MagicCookieData) == Self.replicatedCookie)
        #expect(parser.get(kAudioFileStreamProperty_AudioDataPacketCount, UInt64(0)).1 == 40)
        #expect(parser.packets.map(\.count) == Self.sizes)
        #expect(parser.packets.flatMap { $0 } == Self.audio(Self.sizes.reduce(0, +)))
        let place = parser.seek(5)
        #expect(place.status == noErr && place.offset == Int64(Self.sizes[..<5].reduce(0, +)) && !place.isEstimated)
        #expect(parser.seek(40).status == kAudioFileStreamError_InvalidPacketOffset)
        #expect(parser.seek(41).status == kAudioFileStreamError_DataUnavailable)
    }

    @Test func itCantParseMPEG4DescribedAfterItsAudio() {
        let parser = Parser()
        #expect(parser.parse(Self.mpeg4(describedFirst: false), by: 1000) == kAudioFileStreamError_NotOptimized)
        #expect(parser.found == ["ffmt"])
    }

    @Test func itReadsAnMP3sTag() {
        let parser = Parser()
        #expect(parser.parse(Self.mp3(tag: true), by: 1000) == noErr)
        #expect(parser.found == ["brat", "bcnt", "pcnt", "pnfo", "ffmt", "dfmt", "doff", "redy"])
        #expect(parser.get(kAudioFileStreamProperty_AudioDataPacketCount, UInt64(0)).1 == 40)
        #expect(parser.get(kAudioFileStreamProperty_AudioDataByteCount, UInt64(0)).1 == 40 * 417)
        #expect(parser.get(kAudioFileStreamProperty_DataOffset, Int64(0)).1 == 417)
        let table = parser.get(kAudioFileStreamProperty_PacketTableInfo, AudioFilePacketTableInfo()).1
        #expect(table.mNumberValidFrames == 44100 && table.mPrimingFrames == 576 && table.mRemainderFrames == 1404)
        #expect(parser.packets.count == 40)
    }

    // MARK: Its errors

    @Test func itRefusesWhatItDoesntKnow() {
        let parser = Parser()
        #expect(parser.get(kAudioFileStreamProperty_DataFormat, AudioStreamBasicDescription()).0 == kAudioFileStreamError_DataUnavailable)
        #expect(parser.parse([UInt8](repeating: 0x55, count: 100)) == noErr)
        #expect(parser.parse([UInt8](repeating: 0x55, count: 28)) == kAudioFileStreamError_UnsupportedFileType)
        // Told what it is, it looks for where that starts.
        let told = Parser(hint: kAudioFileAAC_ADTSType)
        #expect(told.parse([UInt8](repeating: 0x55, count: 20) + Self.adts(), by: 1000) == noErr)
        #expect(told.packets.map(\.count) == Self.sizes)
    }

    @Test func itsPropertiesHaveTheirOwnSizes() {
        let parser = Parser()
        parser.parse(Self.adts())
        var bytes = [UInt8](repeating: 0, count: 100)
        var size: UInt32 = 8
        #expect(AudioFileStreamGetProperty(parser.id, kAudioFileStreamProperty_DataFormat, &size, &bytes) == kAudioFileStreamError_BadPropertySize)
        size = 100
        #expect(AudioFileStreamGetProperty(parser.id, kAudioFileStreamProperty_MagicCookieData, &size, &bytes) == kAudioFileStreamError_BadPropertySize)
        size = 100
        #expect(AudioFileStreamGetProperty(parser.id, kAudioFileStreamProperty_FormatList, &size, &bytes) == noErr)
        #expect(size == 48)
        #expect(AudioFileStreamGetProperty(parser.id, 1, &size, &bytes) == kAudioFileStreamError_UnsupportedProperty)
        #expect(AudioFileStreamSetProperty(parser.id, kAudioFileStreamProperty_DataFormat, 40, bytes) == kAudioFileStreamError_UnsupportedProperty)
    }

    // MARK: Moving

    @Test func itGoesOnFromWhereItMoved() {
        let file = Self.caf(linear: false)
        let parser = Parser()
        parser.parse(file, by: 1000)
        let start = Int(parser.get(kAudioFileStreamProperty_DataOffset, Int64(0)).1)
        parser.packets = []
        let offset = Int(parser.seek(10).offset)
        #expect(parser.parse(file[(start + offset)...]) == noErr)
        #expect(parser.packets.map(\.count) == Array(Self.sizes[10...]))
    }

    @Test func itFindsItsPlaceAfterADiscontinuity() {
        let file = Self.adts()
        let parser = Parser()
        parser.parse(file[..<1000])
        parser.packets = []
        // From within the twentieth packet.
        let start = Self.sizes[..<20].reduce(0) { $0 + $1 + 7 }
        #expect(parser.parse(file[(start + 10)...], .discontinuity) == noErr)
        #expect(parser.packets.map(\.count) == Array(Self.sizes[21...]))
        let wave = Parser()
        wave.parse(Self.wave()[..<1000])
        #expect(wave.parse(Self.wave()[2000...], .discontinuity) == kAudioFileStreamError_DiscontinuityCantRecover)
    }

    @Test func itTranslatesPacketsFramesAndBytes() {
        let parser = Parser()
        parser.parse(Self.mp3(tag: true))
        let frame = parser.get(kAudioFileStreamProperty_PacketToFrame, AudioFramePacketTranslation(mFrame: 0, mPacket: 3, mFrameOffsetInPacket: 0)).1
        #expect(frame.mFrame == 3456)
        let packet = parser.get(kAudioFileStreamProperty_FrameToPacket, AudioFramePacketTranslation(mFrame: 2000, mPacket: 0, mFrameOffsetInPacket: 0)).1
        #expect(packet.mPacket == 1 && packet.mFrameOffsetInPacket == 848)
        let byte = parser.get(kAudioFileStreamProperty_PacketToByte, AudioBytePacketTranslation(mByte: 0, mPacket: 10, mByteOffsetInPacket: 0, mFlags: [])).1
        #expect(byte.mByte == 4170 && byte.mFlags == .bytePacketTranslationFlag_IsEstimate)
    }

    // MARK: Formats

    private func ask<Specifier, Value>(_ property: AudioFormatPropertyID, _ specifier: Specifier, _ initial: Value) -> (OSStatus, Value) {
        var specifier = specifier
        var value = initial
        var size = UInt32(MemoryLayout<Value>.size)
        let status = AudioFormatGetProperty(property, UInt32(MemoryLayout<Specifier>.size), &specifier, &size, &value)
        return (status, value)
    }

    private static func description(_ id: AudioFormatID, flags: UInt32 = 0, bytes: UInt32 = 0, frames: UInt32 = 0, bits: UInt32 = 0, rate: Double = 44100) -> AudioStreamBasicDescription {
        AudioStreamBasicDescription(mSampleRate: rate, mFormatID: id, mFormatFlags: flags, mBytesPerPacket: bytes, mFramesPerPacket: frames,
                                    mBytesPerFrame: bytes, mChannelsPerFrame: 2, mBitsPerChannel: bits, mReserved: 0)
    }

    @Test(arguments: [
        (kAudioFormatMPEG4AAC, 44100, 1024), (kAudioFormatMPEG4AAC_HE, 44100, 2048), (kAudioFormatAppleLossless, 44100, 4096),
        (kAudioFormatMPEGLayer3, 44100, 1152), (kAudioFormatMPEGLayer3, 22050, 576), (kAudioFormatFLAC, 44100, 4608),
    ] as [(AudioFormatID, Double, UInt32)])
    func itFillsInAFormat(id: AudioFormatID, rate: Double, frames: UInt32) {
        var format = Self.description(id, rate: rate)
        var size = UInt32(40)
        #expect(AudioFormatGetProperty(kAudioFormatProperty_FormatInfo, 0, nil, &size, &format) == noErr)
        #expect(format.mFramesPerPacket == frames && format.mBytesPerPacket == 0 && format.mSampleRate == rate)
        #expect(ask(kAudioFormatProperty_FormatIsVBR, format, UInt32(9)) == (noErr, 1))
        #expect(ask(kAudioFormatProperty_FormatIsExternallyFramed, format, UInt32(9)) == (noErr, 1))
    }

    @Test(arguments: [
        (description(kAudioFormatLinearPCM, flags: 12, bytes: 4, frames: 1, bits: 16), "Linear PCM, 16 bit little-endian signed integer, 2 channels, 44100 Hz"),
        (description(kAudioFormatLinearPCM, flags: 14, bytes: 6, frames: 1, bits: 24, rate: 22050.5), "Linear PCM, 24 bit big-endian signed integer, 2 channels, 22050.5 Hz"),
        (description(kAudioFormatLinearPCM, flags: 9, bytes: 8, frames: 1, bits: 32, rate: 0), "Linear PCM, 32 bit little-endian floating point, 2 channels"),
        (description(kAudioFormatLinearPCM, flags: 0, bytes: 2, frames: 1, bits: 8), "Linear PCM, 8 bit unsigned integer, 2 channels, 44100 Hz"),
        (description(kAudioFormatMPEG4AAC, frames: 1024), "MPEG-4 AAC, 2 channels, 44100 Hz"),
        (description(kAudioFormatMPEGLayer3), "MPEG Layer 3, 2 channels, 44100 Hz"),
        (description(kAudioFormatAppleLossless), "Apple Lossless, 2 channels, 44100 Hz"),
        (description(kAudioFormatEnhancedAC3), "Dolby Digital Plus, 2 channels, 44100 Hz"),
    ])
    func itNamesAFormat(format: AudioStreamBasicDescription, name: String) {
        let (status, named) = ask(kAudioFormatProperty_FormatName, format, Unmanaged<CFString>?.none)
        #expect(status == noErr)
        #expect(named.map { "\($0.takeRetainedValue())" } == name)
    }

    @Test func itSaysWhatACookieDescribes() {
        let cookie = Self.replicatedCookie
        var format = AudioStreamBasicDescription()
        var size: UInt32 = 40
        #expect(AudioFormatGetProperty(kAudioFormatProperty_ASBDFromESDS, UInt32(cookie.count), cookie, &size, &format) == noErr)
        #expect(format.mFormatID == kAudioFormatMPEG4AAC && format.mSampleRate == 22050 && format.mFramesPerPacket == 1024)
        var list: [AudioFormatListItem] = []
        cookie.withUnsafeBufferPointer {
            var info = AudioFormatInfo(mASBD: Self.description(kAudioFormatMPEG4AAC), mMagicCookie: UnsafeMutableRawPointer(mutating: $0.baseAddress!), mMagicCookieSize: UInt32($0.count))
            #expect(AudioFormatGetPropertyInfo(kAudioFormatProperty_FormatList, UInt32(MemoryLayout<AudioFormatInfo>.size), &info, &size) == noErr)
            // Apple's says there may be more than there are.
            list = [AudioFormatListItem](repeating: AudioFormatListItem(), count: Int(size) / MemoryLayout<AudioFormatListItem>.size)
            #expect(AudioFormatGetProperty(kAudioFormatProperty_FormatList, UInt32(MemoryLayout<AudioFormatInfo>.size), &info, &size, &list) == noErr)
        }
        #expect(size == 96)
        list = Array(list.prefix(2))
        #expect(list.map(\.mASBD.mFormatID) == [kAudioFormatMPEG4AAC_HE, kAudioFormatMPEG4AAC])
        #expect(list.map(\.mASBD.mSampleRate) == [44100, 22050])
        #expect(list.map(\.mASBD.mFramesPerPacket) == [2048, 1024])
        #expect(list.map(\.mChannelLayoutTag) == [kAudioChannelLayoutTag_Stereo, kAudioChannelLayoutTag_Stereo])
    }

    @Test func itRefusesToSayOfWhatItDoesntKnow() {
        let aac = Self.description(kAudioFormatMPEG4AAC)
        #expect(ask(1234, aac, UInt32(0)).0 == kAudioFormatUnsupportedPropertyError)
        #expect(ask(kAudioFormatProperty_FormatIsVBR, aac, UInt16(0)).0 == kAudioFormatBadPropertySizeError)
        #expect(ask(kAudioFormatProperty_FormatIsVBR, UInt16(0), UInt32(0)).0 == kAudioFormatBadSpecifierSizeError)
        #expect(ask(kAudioFormatProperty_FormatIsVBR, Self.description(0x7878_7878), UInt32(0)).0 == kAudioFormatUnsupportedDataFormatError)
        #expect(ask(kAudioFormatProperty_AvailableEncodeSampleRates, kAudioFormatMPEGLayer3, AudioValueRange()).0 == kAudioFormatUnsupportedDataFormatError)
    }
}
