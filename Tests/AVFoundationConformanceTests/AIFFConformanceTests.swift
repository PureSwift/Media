import AudioToolbox
import Foundation
import Testing

/// The kinds of AIFF and AIFF-C file there are, opened, parsed and decoded
/// by Apple's AudioToolbox on its platforms, and by this package's on
/// Linux. The files are made here, so that both read the same.
@Suite struct AIFFConformanceTests {

    // MARK: Files

    private static func big<T: FixedWidthInteger>(_ value: T) -> [UInt8] { withUnsafeBytes(of: value.bigEndian) { Array($0) } }

    private static func audio(_ count: Int) -> [UInt8] { (0..<count).map { UInt8(truncatingIfNeeded: $0 * 7 + 1) } }

    /// A file of `sound` at 8000 Hz, an AIFC if it has a compression type.
    private static func file(
        _ compression: String?, channels: Int16 = 1, bits: Int16 = 16, frames: UInt32 = 1000, soundFirst: Bool = false, _ sound: [UInt8]
    ) -> [UInt8] {
        func chunk(_ type: String, _ body: [UInt8]) -> [UInt8] {
            Array(type.utf8) + big(UInt32(body.count)) + body + [UInt8](repeating: 0, count: body.count & 1)
        }
        var common = big(channels) + big(frames) + big(bits) + [0x40, 0x0B, 0xFA, 0, 0, 0, 0, 0, 0, 0]
        if let compression { common += Array(compression.utf8) + [3] + Array("abc".utf8) }
        let version = compression == nil ? [] : chunk("FVER", big(UInt32(0xA280_5140)))
        let parts = [chunk("COMM", common), chunk("SSND", [UInt8](repeating: 0, count: 8) + sound)]
        let body = Array((compression == nil ? "AIFF" : "AIFC").utf8) + version + (soundFirst ? parts.reversed() : parts).joined()
        return Array("FORM".utf8) + big(UInt32(body.count)) + body
    }

    /// Puts a file where it can be opened, for as long as `body` takes.
    private func with<Result>(_ bytes: [UInt8], _ body: (URL) throws -> Result) throws -> Result {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("AIFF-\(UUID().uuidString).aifc")
        try Data(bytes).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        return try body(url)
    }

    private func open(_ url: URL, _ permissions: AudioFilePermissions = .readPermission) -> (status: OSStatus, file: AudioFileID?) {
        var file: AudioFileID?
        let status = AudioFileOpenURL(url as CFURL, permissions, 0, &file)
        return (status, file)
    }

    private func property<Value>(_ file: AudioFileID, _ id: AudioFilePropertyID, _ initial: Value) -> Value {
        var value = initial
        var size = UInt32(MemoryLayout<Value>.size)
        #expect(AudioFileGetProperty(file, id, &size, &value) == noErr)
        return value
    }

    // MARK: Kinds

    /// A compression type, and what a file of it holds.
    struct Kind: Sendable, CustomTestStringConvertible {
        var type: String
        var bits: Int16 = 16
        var channels: Int16 = 1
        var format = kAudioFormatLinearPCM
        var flags: AudioFormatFlags = 0
        var formatBits: UInt32
        var packetBytes: Int
        var packetFrames: UInt32 = 1

        var testDescription: String { "\(type) of \(bits) bits, \(channels) channels" }
    }

    static let kinds: [Kind] = [
        Kind(type: "NONE", flags: 14, formatBits: 16, packetBytes: 2),
        Kind(type: "NONE", bits: 18, flags: 22, formatBits: 18, packetBytes: 3),
        Kind(type: "twos", bits: 24, channels: 2, flags: 14, formatBits: 24, packetBytes: 6),
        Kind(type: "sowt", channels: 2, flags: 12, formatBits: 16, packetBytes: 4),
        Kind(type: "raw ", bits: 8, channels: 2, flags: 10, formatBits: 8, packetBytes: 2),
        Kind(type: "raw ", flags: 14, formatBits: 16, packetBytes: 2),
        // These are of so many bits, whatever the file says.
        Kind(type: "in24", flags: 14, formatBits: 24, packetBytes: 3),
        Kind(type: "in32", flags: 14, formatBits: 32, packetBytes: 4),
        Kind(type: "23ni", channels: 2, flags: 12, formatBits: 32, packetBytes: 8),
        Kind(type: "fl32", flags: 11, formatBits: 32, packetBytes: 4),
        Kind(type: "FL32", bits: 32, flags: 11, formatBits: 32, packetBytes: 4),
        Kind(type: "fl64", flags: 11, formatBits: 64, packetBytes: 8),
        Kind(type: "alaw", channels: 2, format: kAudioFormatALaw, formatBits: 8, packetBytes: 2),
        Kind(type: "ulaw", format: kAudioFormatULaw, formatBits: 8, packetBytes: 1),
        Kind(type: "ima4", format: kAudioFormatAppleIMA4, formatBits: 0, packetBytes: 34, packetFrames: 64),
        Kind(type: "ima4", channels: 2, format: kAudioFormatAppleIMA4, formatBits: 0, packetBytes: 68, packetFrames: 64),
    ]

    private func expect(_ format: AudioStreamBasicDescription, _ kind: Kind) {
        #expect(format.mSampleRate == 8000)
        #expect(format.mFormatID == kind.format)
        #expect(format.mFormatFlags == kind.flags)
        #expect(format.mBitsPerChannel == kind.formatBits)
        #expect(format.mBytesPerPacket == UInt32(kind.packetBytes))
        #expect(format.mFramesPerPacket == kind.packetFrames)
        #expect(format.mChannelsPerFrame == UInt32(kind.channels))
    }

    @Test(arguments: kinds) func itOpens(_ kind: Kind) throws {
        let sound = Self.audio(100 * kind.packetBytes)
        try with(Self.file(kind.type, channels: kind.channels, bits: kind.bits, frames: 100, sound)) { url in
            let file = try #require(open(url).file)
            defer { AudioFileClose(file) }
            #expect(property(file, kAudioFilePropertyFileFormat, UInt32(0)) == kAudioFileAIFCType)
            expect(property(file, kAudioFilePropertyDataFormat, AudioStreamBasicDescription()), kind)
            #expect(property(file, kAudioFilePropertyAudioDataPacketCount, UInt64(0)) == 100)
            #expect(property(file, kAudioFilePropertyDataOffset, Int64(0)) == 74)
            var bytes = [UInt8](repeating: 0, count: 2 * kind.packetBytes)
            var size = UInt32(bytes.count), packets: UInt32 = 2
            #expect(AudioFileReadPacketData(file, false, &size, nil, 98, &packets, &bytes) == noErr)
            #expect(packets == 2 && bytes == Array(sound.suffix(bytes.count)))
        }
    }

    @Test(arguments: ["ALAW", "ULAW", "MAC3", "MAC6", "GSM ", "zzzz"]) func itDoesNotOpen(_ type: String) throws {
        try with(Self.file(type, Self.audio(1000))) { #expect(open($0).status == kAudioFileUnsupportedDataFormatError) }
    }

    /// Apple's reads 'sowt' as 16-bit whatever the file says, which makes
    /// noise of any other. This package's goes by the file.
    #if os(Linux)
    @Test func itReadsLittleEndianSamplesOf24Bits() throws {
        try with(Self.file("sowt", bits: 24, Self.audio(300))) { url in
            let file = try #require(open(url).file)
            defer { AudioFileClose(file) }
            #expect(property(file, kAudioFilePropertyDataFormat, AudioStreamBasicDescription()).mBytesPerPacket == 3)
        }
    }
    #endif

    // MARK: Layout

    @Test(arguments: [nil, "alaw"]) func itsChunksAreInAnyOrder(_ compression: String?) throws {
        try with(Self.file(compression, soundFirst: true, Self.audio(2000))) { url in
            let file = try #require(open(url).file)
            defer { AudioFileClose(file) }
            #expect(property(file, kAudioFilePropertyDataOffset, Int64(0)) == (compression == nil ? 28 : 40))
            #expect(property(file, kAudioFilePropertyAudioDataPacketCount, UInt64(0)) == (compression == nil ? 1000 : 2000))
        }
    }

    /// The sound is as long as its chunk, not as the count of frames says.
    @Test(arguments: [0, 500, 1000, 5000] as [UInt32]) func itsSoundIsAsLongAsItsChunk(frames: UInt32) throws {
        try with(Self.file(nil, frames: frames, Self.audio(2000))) { url in
            let file = try #require(open(url).file)
            defer { AudioFileClose(file) }
            #expect(property(file, kAudioFilePropertyAudioDataPacketCount, UInt64(0)) == 1000)
        }
    }

    @Test func itOpensAFileOfNoSound() throws {
        // All but the sound's chunk, which is the last.
        let bytes = Array(Self.file(nil, frames: 0, []).dropLast(16))
        try with(bytes) { url in
            let file = try #require(open(url).file)
            defer { AudioFileClose(file) }
            #expect(property(file, kAudioFilePropertyDataFormat, AudioStreamBasicDescription()).mBytesPerPacket == 2)
            #expect(property(file, kAudioFilePropertyAudioDataPacketCount, UInt64(9)) == 0)
            #expect(property(file, kAudioFilePropertyDataOffset, Int64(9)) == 0)
        }
    }

    /// Some files' common chunk is said to end before its compression type,
    /// which is read all the same.
    @Test(arguments: ["NONE", "alaw"]) func itReadsACompressionTypePastItsChunk(_ type: String) throws {
        var bytes = Self.file(type, Self.audio(200))
        // The chunk's size. What's after is then taken for a chunk, of the
        // type and then, for its size, the name, unless that's made zero.
        bytes.replaceSubrange(28..<32, with: Self.big(UInt32(18)))
        bytes.replaceSubrange(54..<58, with: [0, 0, 0, 0])
        try with(bytes) { url in
            let file = try #require(open(url).file)
            defer { AudioFileClose(file) }
            let format = property(file, kAudioFilePropertyDataFormat, AudioStreamBasicDescription())
            #expect(format.mFormatID == (type == "NONE" ? kAudioFormatLinearPCM : kAudioFormatALaw))
            #expect(property(file, kAudioFilePropertyAudioDataPacketCount, UInt64(0)) == (type == "NONE" ? 100 : 200))
        }
    }

    // MARK: Writing

    /// One of no sound has nowhere for any, and is left as it was.
    @Test func soundIsNotAddedToAFileOfNone() throws {
        let bytes = Array(Self.file("NONE", frames: 0, []).dropLast(16))
        try with(bytes) { url in
            let file = try #require(open(url, .readWritePermission).file)
            var sample: [UInt8] = [1, 2], packets: UInt32 = 1, count: UInt32 = 2
            #expect(AudioFileWritePackets(file, false, 2, nil, 0, &packets, &sample) == kAudioFileNotOptimizedError)
            #expect(AudioFileWriteBytes(file, false, 0, &count, &sample) == kAudioFileNotOptimizedError)
            #expect(AudioFileClose(file) == noErr)
            let after = try Data(contentsOf: url)
            #expect(Array(after) == bytes)
        }
    }

    @Test(arguments: ["sowt", "23ni"]) func littleEndianSamplesAreNotWritten(_ type: String) throws {
        let bytes = Self.file(type, bits: type == "sowt" ? 16 : 32, Self.audio(400))
        try with(bytes) { url in
            #expect(open(url, .readWritePermission).status == kAudioFilePermissionsError)
            let after = try Data(contentsOf: url)
            #expect(Array(after) == bytes)
        }
    }

    /// What's written to a file leaves its compression type and name.
    @Test(arguments: kinds.filter { !["sowt", "23ni"].contains($0.type) }) func itAddsTo(_ kind: Kind) throws {
        let sound = Self.audio(11 * kind.packetBytes)
        let before = Self.file(kind.type, channels: kind.channels, bits: kind.bits, frames: 10, Array(sound.prefix(10 * kind.packetBytes)))
        try with(before) { url in
            let file = try #require(open(url, .readWritePermission).file)
            var packet = Array(sound.suffix(kind.packetBytes)), count: UInt32 = 1
            #expect(AudioFileWritePackets(file, false, UInt32(packet.count), nil, 10, &count, &packet) == noErr)
            #expect(AudioFileClose(file) == noErr)
            let after = try Data(contentsOf: url)
            // All but the form's size, of which Apple's doesn't count a pad byte.
            let expected = Self.file(kind.type, channels: kind.channels, bits: kind.bits, frames: 11, sound)
            #expect(Array(after.dropFirst(8)) == Array(expected.dropFirst(8)))
        }
    }

    // MARK: Decoding

    /// Every sample of a file, through an extended audio file, as 16-bit.
    private func decoded(_ bytes: [UInt8], channels: UInt32) throws -> [Int16] {
        try with(bytes) { url in
            var opened: ExtAudioFileRef?
            #expect(ExtAudioFileOpenURL(url as CFURL, &opened) == noErr)
            let file = try #require(opened)
            defer { ExtAudioFileDispose(file) }
            var client = AudioStreamBasicDescription(
                mSampleRate: 8000, mFormatID: kAudioFormatLinearPCM, mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked,
                mBytesPerPacket: 4 * channels, mFramesPerPacket: 1, mBytesPerFrame: 4 * channels, mChannelsPerFrame: channels, mBitsPerChannel: 32,
                mReserved: 0
            )
            let size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
            #expect(ExtAudioFileSetProperty(file, kExtAudioFileProperty_ClientDataFormat, size, &client) == noErr)
            var all: [Int16] = []
            while true {
                var samples = [Float](repeating: 0, count: 1000 * Int(channels))
                var frames: UInt32 = 1000
                let status = samples.withUnsafeMutableBytes { raw in
                    var list = AudioBufferList(mNumberBuffers: 1, mBuffers: AudioBuffer(
                        mNumberChannels: channels, mDataByteSize: UInt32(raw.count), mData: raw.baseAddress))
                    return ExtAudioFileRead(file, &frames, &list)
                }
                #expect(status == noErr)
                guard status == noErr, frames > 0 else { return all }
                all += samples.prefix(Int(frames * channels)).map { Int16(clamping: Int(($0 * 32768).rounded())) }
            }
        }
    }

    /// Samples of 12 bits are the top of 16, and the 4 below are kept.
    @Test func itKeepsTheBitsBelowItsSamples() throws {
        let sound: [Int16] = [0, 0x1234, 0x7FFF, -0x8000, -1, 15]
        #expect(try decoded(Self.file(nil, bits: 12, sound.flatMap { Self.big($0) }), channels: 1) == sound)
    }

    /// Each byte of G.711, decoded as the standard has it.
    @Test func itDecodesG711() throws {
        let bytes = (0..<5120).map { UInt8(truncatingIfNeeded: $0) }
        let aLaw = bytes.map { byte -> Int16 in
            let code = Int(byte ^ 0x55), segment = code >> 4 & 7, step = (code & 15) << 4
            let value = segment == 0 ? step + 8 : (step + 0x108) << (segment - 1)
            return Int16(code & 0x80 != 0 ? value : -value)
        }
        let uLaw = bytes.map { byte -> Int16 in
            let code = Int(~byte), value = (((code & 15) << 3) + 0x84) << (code >> 4 & 7) - 0x84
            return Int16(code & 0x80 != 0 ? -value : value)
        }
        #expect(try decoded(Self.file("alaw", bytes), channels: 1) == aLaw)
        #expect(try decoded(Self.file("ulaw", channels: 2, bytes), channels: 2) == uLaw)
    }

    /// Packets whose steps are all the first are ramps from where they start.
    @Test(arguments: [1, 2] as [Int16]) func itDecodesIMA4(channels: Int16) throws {
        let packets = 50
        // Each from a place of its own, on the step of 7, its codes of +11
        // and -11 in turn.
        let starts = (0..<packets * Int(channels)).map { Int16($0 * 128 - 1280) }
        let sound = starts.flatMap { Self.big($0) + [UInt8](repeating: 0x80, count: 32) }
        let samples = try decoded(Self.file("ima4", channels: channels, frames: UInt32(packets), sound), channels: UInt32(channels))
        #expect(samples.count == packets * 64 * Int(channels))
        guard samples.count == packets * 64 * Int(channels) else { return }
        for (index, start) in starts.enumerated() {
            let packet = index / Int(channels), channel = index % Int(channels)
            let own = (0..<64).map { Int(samples[(packet * 64 + $0) * Int(channels) + channel]) }
            #expect(own.allSatisfy { abs($0 - Int(start)) <= 2 }, "packet \(packet), channel \(channel)")
        }
    }

    // MARK: Parsing

    private final class Stream {
        var bytes: [UInt8] = []
        var packets = 0
    }

    private func parse(_ file: [UInt8]) throws -> (status: OSStatus, format: AudioStreamBasicDescription, stream: Stream) {
        let stream = Stream()
        var opened: AudioFileStreamID?
        #expect(AudioFileStreamOpen(Unmanaged.passUnretained(stream).toOpaque(), { _, _, _, _ in }, { client, count, packets, data, _ in
            let stream = Unmanaged<Stream>.fromOpaque(client).takeUnretainedValue()
            stream.bytes += UnsafeRawBufferPointer(start: data, count: Int(count))
            stream.packets += Int(packets)
        }, 0, &opened) == noErr)
        let id = try #require(opened)
        defer { AudioFileStreamClose(id) }
        var status = noErr
        for start in stride(from: 0, to: file.count, by: 333) where status == noErr {
            status = file[start..<min(start + 333, file.count)].withUnsafeBytes {
                AudioFileStreamParseBytes(id, UInt32($0.count), $0.baseAddress!, [])
            }
        }
        var format = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        _ = AudioFileStreamGetProperty(id, kAudioFileStreamProperty_DataFormat, &size, &format)
        return (status, format, stream)
    }

    @Test(arguments: kinds) func itParses(_ kind: Kind) throws {
        let sound = Self.audio(100 * kind.packetBytes)
        let (status, format, stream) = try parse(Self.file(kind.type, channels: kind.channels, bits: kind.bits, frames: 100, sound))
        #expect(status == noErr)
        expect(format, kind)
        #expect(stream.packets == 100 && stream.bytes == sound)
    }

    @Test func itDoesNotParseSoundBeforeItsFormat() throws {
        let (status, _, stream) = try parse(Self.file(nil, soundFirst: true, Self.audio(2000)))
        #expect(status == kAudioFileStreamError_NotOptimized && stream.packets == 0)
    }
}
