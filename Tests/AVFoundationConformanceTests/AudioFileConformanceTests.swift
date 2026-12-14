import AudioToolbox
import Foundation
import Testing

/// What audio files hold, written and read, by Apple's AudioToolbox on its
/// platforms, and by this package's on Linux.
@Suite struct AudioFileConformanceTests {

    // MARK: Formats

    private static func pcm(_ rate: Double, _ channels: UInt32, float: Bool = false, bits: UInt32 = 16, bigEndian: Bool = false) -> AudioStreamBasicDescription {
        var flags: AudioFormatFlags = (float ? kAudioFormatFlagIsFloat : kAudioFormatFlagIsSignedInteger) | kAudioFormatFlagIsPacked
        if bigEndian { flags |= kAudioFormatFlagIsBigEndian }
        return AudioStreamBasicDescription(
            mSampleRate: rate, mFormatID: kAudioFormatLinearPCM, mFormatFlags: flags, mBytesPerPacket: bits / 8 * channels, mFramesPerPacket: 1,
            mBytesPerFrame: bits / 8 * channels, mChannelsPerFrame: channels, mBitsPerChannel: bits, mReserved: 0
        )
    }

    private static func aac(_ rate: Double = 44100, _ channels: UInt32 = 2) -> AudioStreamBasicDescription {
        var format = AudioStreamBasicDescription()
        format.mSampleRate = rate
        format.mFormatID = kAudioFormatMPEG4AAC
        format.mChannelsPerFrame = channels
        return format
    }

    private static let float = pcm(44100, 2, float: true, bits: 32)

    private static func sine(_ frame: Int, rate: Double = 44100) -> Float {
        Float(0.3 * sin(2 * .pi * 1000 * Double(frame) / rate))
    }

    /// A folder of its own, for a test's files.
    private final class Folder {
        let url: URL

        init() throws {
            url = FileManager.default.temporaryDirectory.appendingPathComponent("AudioFile-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        }

        deinit {
            try? FileManager.default.removeItem(at: url)
        }

        func callAsFunction(_ name: String) -> URL {
            url.appendingPathComponent(name)
        }
    }

    // MARK: Helpers

    /// Writes `frames` of a stereo sine as floats, `chunk` at a time,
    /// through an extended audio file of `type` holding `format`.
    private func write(_ url: URL, _ type: AudioFileTypeID, _ format: AudioStreamBasicDescription, frames: Int, chunk: Int = 1000) throws {
        var format = format
        var file: ExtAudioFileRef?
        #expect(ExtAudioFileCreateWithURL(url as CFURL, type, &format, nil, AudioFileFlags.eraseFile.rawValue, &file) == noErr)
        let ext = try #require(file)
        var client = Self.float
        #expect(ExtAudioFileSetProperty(ext, kExtAudioFileProperty_ClientDataFormat, UInt32(MemoryLayout<AudioStreamBasicDescription>.size), &client) == noErr)
        var written = 0
        while written < frames {
            let count = min(chunk, frames - written)
            var samples = (written..<(written + count)).flatMap { [Self.sine($0), Self.sine($0)] }
            let status = samples.withUnsafeMutableBytes { raw in
                var list = AudioBufferList(mNumberBuffers: 1, mBuffers: AudioBuffer(mNumberChannels: 2, mDataByteSize: UInt32(raw.count), mData: raw.baseAddress))
                return ExtAudioFileWrite(ext, UInt32(count), &list)
            }
            #expect(status == noErr)
            written += count
        }
        if format.mFormatID == kAudioFormatLinearPCM {
            var tell: Int64 = 0
            #expect(ExtAudioFileTell(ext, &tell) == noErr)
            #expect(tell == Int64(frames))
        }
        #expect(ExtAudioFileDispose(ext) == noErr)
    }

    private func open(_ url: URL) throws -> AudioFileID {
        var file: AudioFileID?
        #expect(AudioFileOpenURL(url as CFURL, .readPermission, 0, &file) == noErr)
        return try #require(file)
    }

    private func property<Value>(_ file: AudioFileID, _ id: AudioFilePropertyID, _ initial: Value) -> (OSStatus, Value) {
        var value = initial
        var size = UInt32(MemoryLayout<Value>.size)
        let status = AudioFileGetProperty(file, id, &size, &value)
        return (status, value)
    }

    private func cookie(_ file: AudioFileID) -> (OSStatus, [UInt8]) {
        var size: UInt32 = 0
        let status = AudioFileGetPropertyInfo(file, kAudioFilePropertyMagicCookieData, &size, nil)
        guard status == noErr else { return (status, []) }
        var bytes = [UInt8](repeating: 0, count: Int(size))
        _ = AudioFileGetProperty(file, kAudioFilePropertyMagicCookieData, &size, &bytes)
        return (noErr, bytes)
    }

    private func packetTable(_ file: AudioFileID) -> (OSStatus, Int64, Int32, Int32) {
        let (status, table) = property(file, kAudioFilePropertyPacketTableInfo, AudioFilePacketTableInfo())
        return (status, table.mNumberValidFrames, table.mPrimingFrames, table.mRemainderFrames)
    }

    /// The first bytes of the file's audio, read as packets.
    private func firstBytes(_ file: AudioFileID, _ count: Int) -> [UInt8] {
        var buffer = [UInt8](repeating: 0, count: count)
        var bytes = UInt32(count)
        var packets = UInt32(count)
        _ = AudioFileReadPacketData(file, false, &bytes, nil, 0, &packets, &buffer)
        return Array(buffer.prefix(Int(bytes)))
    }

    // MARK: Linear PCM

    @Test func itWritesWAVEAsApplesIsLaidOut() throws {
        let folder = try Folder()
        // In one go, as more than the converter takes at once.
        try write(folder("a.wav"), kAudioFileWAVEType, Self.pcm(44100, 2), frames: 44100, chunk: 44100)
        let bytes = try Data(contentsOf: folder("a.wav"))
        #expect(bytes.count == 4096 + 176_400)
        #expect(Array(bytes.prefix(4)) == Array("RIFF".utf8))
        #expect(Array(bytes[8..<16]) == Array("WAVEfmt ".utf8))
        #expect(Array(bytes[20..<36]) == [0x01, 0x00, 0x02, 0x00, 0x44, 0xAC, 0x00, 0x00, 0x10, 0xB1, 0x02, 0x00, 0x04, 0x00, 0x10, 0x00])
        #expect(Array(bytes[4088..<4096]) == Array("data".utf8) + [0x10, 0xB1, 0x02, 0x00])

        let file = try open(folder("a.wav"))
        defer { AudioFileClose(file) }
        #expect(property(file, kAudioFilePropertyFileFormat, UInt32(0)) == (noErr, kAudioFileWAVEType))
        let format = property(file, kAudioFilePropertyDataFormat, AudioStreamBasicDescription()).1
        #expect(format.mFormatID == kAudioFormatLinearPCM)
        #expect(format.mFormatFlags == kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked)
        #expect(format.mBytesPerPacket == 4)
        #expect(format.mBitsPerChannel == 16)
        #expect(property(file, kAudioFilePropertyAudioDataPacketCount, UInt64(0)) == (noErr, 44100))
        #expect(property(file, kAudioFilePropertyAudioDataByteCount, UInt64(0)) == (noErr, 176_400))
        #expect(property(file, kAudioFilePropertyDataOffset, Int64(0)) == (noErr, 4096))
        #expect(property(file, kAudioFilePropertyEstimatedDuration, Double(0)) == (noErr, 1.0))
        #expect(property(file, kAudioFilePropertyMaximumPacketSize, UInt32(0)) == (noErr, 4))
        #expect(property(file, kAudioFilePropertyPacketSizeUpperBound, UInt32(0)) == (noErr, 4))
        #expect(property(file, kAudioFilePropertyBitRate, UInt32(0)) == (noErr, 1_411_200))
        #expect(property(file, kAudioFilePropertyIsOptimized, UInt32(0)) == (noErr, 1))
        #expect(packetTable(file).0 == kAudioFileUnsupportedPropertyError)
        #expect(cookie(file).0 == kAudioFileUnsupportedPropertyError)
        // The sine, rounded to 16 bits.
        #expect(firstBytes(file, 8) == [0x00, 0x00, 0x00, 0x00, 0x74, 0x05, 0x74, 0x05])
        var some = [UInt8](repeating: 0, count: 10)
        var count: UInt32 = 10
        #expect(AudioFileReadBytes(file, false, 4, &count, &some) == noErr)
        #expect(count == 10)
        #expect(some == [0x74, 0x05, 0x74, 0x05, 0xCB, 0x0A, 0xCB, 0x0A, 0xEB, 0x0F])
        // As many packets as the bytes hold.
        var bytesRead: UInt32 = 16, packets: UInt32 = 1000
        #expect(AudioFileReadPacketData(file, false, &bytesRead, nil, 0, &packets, &some) == noErr)
        #expect(packets == 4)
        #expect(bytesRead == 16)
    }

    @Test func itWritesAIFFAndCAFAsApplesAreLaidOut() throws {
        let folder = try Folder()
        try write(folder("a.aif"), kAudioFileAIFFType, Self.pcm(44100, 2, bigEndian: true), frames: 4410)
        let aiff = try Data(contentsOf: folder("a.aif"))
        #expect(Array(aiff.prefix(4)) == Array("FORM".utf8))
        #expect(Array(aiff[8..<16]) == Array("AIFFCOMM".utf8))
        #expect(Array(aiff[20..<38]) == [0x00, 0x02, 0x00, 0x00, 0x11, 0x3A, 0x00, 0x10, 0x40, 0x0E, 0xAC, 0x44, 0, 0, 0, 0, 0, 0])
        #expect(Array(aiff[4080..<4084]) == Array("SSND".utf8))
        let aiffFile = try open(folder("a.aif"))
        #expect(property(aiffFile, kAudioFilePropertyFileFormat, UInt32(0)).1 == kAudioFileAIFFType)
        #expect(property(aiffFile, kAudioFilePropertyDataFormat, AudioStreamBasicDescription()).1.mFormatFlags
            == kAudioFormatFlagIsBigEndian | kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked)
        #expect(property(aiffFile, kAudioFilePropertyAudioDataPacketCount, UInt64(0)).1 == 4410)
        #expect(property(aiffFile, kAudioFilePropertyDataOffset, Int64(0)).1 == 4096)
        #expect(firstBytes(aiffFile, 8) == [0x00, 0x00, 0x00, 0x00, 0x05, 0x74, 0x05, 0x74])
        #expect(cookie(aiffFile) == (noErr, []))
        #expect(packetTable(aiffFile).0 == kAudioFileUnsupportedPropertyError)
        AudioFileClose(aiffFile)

        try write(folder("a.caf"), kAudioFileCAFType, Self.float, frames: 4410)
        let caf = try Data(contentsOf: folder("a.caf"))
        #expect(Array(caf.prefix(20)) == Array("caff".utf8) + [0, 1, 0, 0] + Array("desc".utf8) + [0, 0, 0, 0, 0, 0, 0, 32])
        // Floats, little-endian.
        #expect(Array(caf[20..<52]) == [0x40, 0xE5, 0x88, 0x80, 0, 0, 0, 0] + Array("lpcm".utf8) + [0, 0, 0, 3, 0, 0, 0, 8, 0, 0, 0, 1, 0, 0, 0, 2, 0, 0, 0, 32])
        #expect(Array(caf[4080..<4084]) == Array("data".utf8))
        let cafFile = try open(folder("a.caf"))
        defer { AudioFileClose(cafFile) }
        #expect(property(cafFile, kAudioFilePropertyFileFormat, UInt32(0)).1 == kAudioFileCAFType)
        #expect(property(cafFile, kAudioFilePropertyDataFormat, AudioStreamBasicDescription()).1.mFormatFlags
            == kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked)
        #expect(property(cafFile, kAudioFilePropertyAudioDataPacketCount, UInt64(0)).1 == 4410)
        #expect(property(cafFile, kAudioFilePropertyDataOffset, Int64(0)).1 == 4096)
        #expect(property(cafFile, kAudioFilePropertyBitRate, UInt32(0)).1 == 2_822_400)
        #expect(packetTable(cafFile) == (noErr, 4410, 0, 0))
        #expect(cookie(cafFile) == (noErr, []))
    }

    @Test func itMakesTheFilesApplesDoes() throws {
        let folder = try Folder()
        var unsigned = Self.pcm(44100, 1, bits: 8)
        unsigned.mFormatFlags = kAudioFormatFlagIsPacked
        let cases: [(AudioFileTypeID, AudioStreamBasicDescription, OSStatus)] = [
            (kAudioFileWAVEType, Self.pcm(44100, 2), noErr),
            (kAudioFileWAVEType, Self.pcm(44100, 2, bigEndian: true), kAudioFileUnsupportedDataFormatError),
            (kAudioFileWAVEType, Self.float, noErr),
            (kAudioFileWAVEType, Self.pcm(44100, 2, bits: 24), noErr),
            (kAudioFileWAVEType, Self.pcm(44100, 1, bits: 8), kAudioFileUnsupportedDataFormatError),
            (kAudioFileWAVEType, unsigned, noErr),
            (kAudioFileWAVEType, Self.aac(), kAudioFileUnsupportedDataFormatError),
            (kAudioFileAIFFType, Self.pcm(44100, 2, bigEndian: true), noErr),
            (kAudioFileAIFFType, Self.pcm(44100, 2), kAudioFileUnsupportedDataFormatError),
            (kAudioFileAIFFType, Self.pcm(44100, 2, float: true, bits: 32, bigEndian: true), kAudioFileUnsupportedDataFormatError),
            (kAudioFileAIFFType, Self.pcm(44100, 1, bits: 8, bigEndian: true), noErr),
            (kAudioFileAIFCType, Self.pcm(44100, 2), kAudioFileUnsupportedDataFormatError),
            (kAudioFileAIFCType, Self.pcm(44100, 2, float: true, bits: 32, bigEndian: true), noErr),
            (kAudioFileCAFType, Self.pcm(44100, 2, bigEndian: true), noErr),
            (kAudioFileCAFType, Self.aac(), noErr),
            (kAudioFileM4AType, Self.aac(), noErr),
            (kAudioFileMPEG4Type, Self.aac(), noErr),
            (kAudioFileMP3Type, Self.pcm(44100, 2), kAudioFileUnsupportedDataFormatError),
        ]
        for (index, (type, format, expected)) in cases.enumerated() {
            var format = format
            var file: AudioFileID?
            #expect(AudioFileCreateWithURL(folder("t") as CFURL, type, &format, .eraseFile, &file) == expected, "case \(index)")
            if let file { AudioFileClose(file) }
        }
        // Not over a file, unless it's erased.
        var format = Self.pcm(44100, 2)
        var file: AudioFileID?
        #expect(AudioFileCreateWithURL(folder("t") as CFURL, kAudioFileWAVEType, &format, [], &file) == -48)
        var ext: ExtAudioFileRef?
        var aac = Self.aac()
        #expect(ExtAudioFileCreateWithURL(folder("x.wav") as CFURL, kAudioFileWAVEType, &aac, nil, AudioFileFlags.eraseFile.rawValue, &ext)
            == kAudioFileUnsupportedDataFormatError)
        #expect(ExtAudioFileCreateWithURL(folder("x.aif") as CFURL, kAudioFileAIFFType, &format, nil, AudioFileFlags.eraseFile.rawValue, &ext)
            == kAudioFileUnsupportedDataFormatError)

        #expect(AudioFileOpenURL(folder("none.wav") as CFURL, .readPermission, 0, &file) == kAudioFileUnspecifiedError)
        #expect(ExtAudioFileOpenURL(folder("none.wav") as CFURL, &ext) == kAudioFileUnspecifiedError)
        try Data("hello world, not audio".utf8).write(to: folder("junk.wav"))
        #expect(AudioFileOpenURL(folder("junk.wav") as CFURL, .readPermission, 0, &file) == kAudioFileUnsupportedFileTypeError)
    }

    @Test func itWritesPacketsWhereApplesDoes() throws {
        let folder = try Folder()
        var format = Self.pcm(44100, 1)
        var created: AudioFileID?
        #expect(AudioFileCreateWithURL(folder("w.wav") as CFURL, kAudioFileWAVEType, &format, .eraseFile, &created) == noErr)
        let file = try #require(created)
        var data = [Int16](0..<100)
        var count: UInt32 = 100
        #expect(AudioFileWritePackets(file, false, 200, nil, 0, &count, &data) == noErr)
        var more = [Int16](repeating: 7, count: 10)
        count = 10
        #expect(AudioFileWritePackets(file, false, 20, nil, 50, &count, &more) == noErr)
        count = 10
        #expect(AudioFileWritePackets(file, false, 20, nil, 500, &count, &more) == kAudioFileInvalidPacketOffsetError)
        var size: UInt32 = 4
        #expect(AudioFileWriteBytes(file, false, 1000, &size, &more) == noErr)
        #expect(property(file, kAudioFilePropertyAudioDataPacketCount, UInt64(0)).1 == 502)
        #expect(property(file, kAudioFilePropertyAudioDataByteCount, UInt64(0)).1 == 1004)
        var cookie: [UInt8] = [1, 2, 3]
        #expect(AudioFileSetProperty(file, kAudioFilePropertyMagicCookieData, 3, &cookie) == kAudioFileInvalidChunkError)
        var table = AudioFilePacketTableInfo(mNumberValidFrames: 10, mPrimingFrames: 0, mRemainderFrames: 0)
        #expect(AudioFileSetProperty(file, kAudioFilePropertyPacketTableInfo, UInt32(MemoryLayout<AudioFilePacketTableInfo>.size), &table)
            == kAudioFileUnsupportedPropertyError)
        #expect(AudioFileClose(file) == noErr)

        let read = try open(folder("w.wav"))
        defer { AudioFileClose(read) }
        #expect(property(read, kAudioFilePropertyAudioDataPacketCount, UInt64(0)).1 == 502)
        var samples = [Int16](repeating: -1, count: 600)
        var bytes: UInt32 = 1200, packets: UInt32 = 600
        #expect(AudioFileReadPacketData(read, false, &bytes, nil, 0, &packets, &samples) == noErr)
        #expect(packets == 502)
        #expect(Array(samples[48..<62]) == [48, 49, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 60, 61])
        #expect(Array(samples[498..<502]) == [0, 0, 7, 7])
        bytes = 1200
        packets = 10
        #expect(AudioFileReadPacketData(read, false, &bytes, nil, 502, &packets, &samples) == noErr)
        #expect(packets == 0)
        var some: UInt32 = 100
        #expect(AudioFileReadBytes(read, false, 5000, &some, &samples) == kAudioFileEndOfFileError)
        #expect(some == 0)
        count = 1
        #expect(AudioFileWritePackets(read, false, 2, nil, 0, &count, &samples) == kAudioFilePermissionsError)

        // Packets that vary are written at the end, described.
        var aac = Self.aac()
        #expect(AudioFileCreateWithURL(folder("v.m4a") as CFURL, kAudioFileM4AType, &aac, .eraseFile, &created) == noErr)
        let coded = try #require(created)
        var packet: [UInt8] = [0x21, 0x10, 0x04, 0x60, 0x8C, 0x1C]
        var description = AudioStreamPacketDescription(mStartOffset: 0, mVariableFramesInPacket: 0, mDataByteSize: 6)
        count = 1
        #expect(AudioFileWritePackets(coded, false, 6, nil, 0, &count, &packet) == kAudioFileInvalidPacketOffsetError)
        count = 1
        #expect(AudioFileWritePackets(coded, false, 6, &description, 0, &count, &packet) == noErr)
        count = 1
        #expect(AudioFileWritePackets(coded, false, 6, &description, 5, &count, &packet) == kAudioFileInvalidPacketOffsetError)
        #expect(property(coded, kAudioFilePropertyAudioDataPacketCount, UInt64(0)).1 == 1)
        AudioFileClose(coded)
    }

    // MARK: AAC

    @Test(arguments: [("a.m4a", kAudioFileM4AType), ("a.caf", kAudioFileCAFType)])
    func itWritesAACPrimedAsApplesIs(name: String, type: AudioFileTypeID) throws {
        let folder = try Folder()
        var format = Self.aac()
        var made: ExtAudioFileRef?
        #expect(ExtAudioFileCreateWithURL(folder("f") as CFURL, type, &format, nil, AudioFileFlags.eraseFile.rawValue, &made) == noErr)
        if let made {
            // As it's given, until there's an encoder.
            #expect(extProperty(made, kExtAudioFileProperty_FileDataFormat, AudioStreamBasicDescription()).1.mFramesPerPacket == 0)
            #expect(setClient(made, Self.float) == noErr)
            let described = extProperty(made, kExtAudioFileProperty_FileDataFormat, AudioStreamBasicDescription()).1
            #expect(described.mFramesPerPacket == 1024)
            #expect(described.mFormatFlags == 0)
            #expect(described.mBytesPerPacket == 0)
            ExtAudioFileDispose(made)
        }
        try write(folder(name), type, Self.aac(), frames: 4410, chunk: name == "a.m4a" ? 4410 : 1000)

        let file = try open(folder(name))
        defer { AudioFileClose(file) }
        #expect(property(file, kAudioFilePropertyFileFormat, UInt32(0)).1 == type)
        let data = property(file, kAudioFilePropertyDataFormat, AudioStreamBasicDescription()).1
        #expect(data.mFormatID == kAudioFormatMPEG4AAC)
        #expect(data.mFramesPerPacket == 1024)
        #expect(data.mChannelsPerFrame == 2)
        #expect(data.mSampleRate == 44100)
        // 2112 frames of priming, 4410 of sound, and the rest of the last
        // packet.
        #expect(property(file, kAudioFilePropertyAudioDataPacketCount, UInt64(0)).1 == 7)
        #expect(packetTable(file) == (noErr, 4410, 2112, 646))
        #expect(property(file, kAudioFilePropertyEstimatedDuration, Double(0)).1 == 0.1)
        let byteCount = property(file, kAudioFilePropertyAudioDataByteCount, UInt64(0)).1
        #expect(property(file, kAudioFilePropertyBitRate, UInt32(0)).1 == UInt32(Double(byteCount) * 8 * 44100 / 7168))
        // The encoder's cookie, its peak rate unsaid.
        let (status, cookie) = cookie(file)
        #expect(status == noErr)
        #expect(cookie.count == 39)
        #expect(Array(cookie[18..<26]) == [0x00, 0x00, 0x00, 0x00, 0x00, 0x01, 0xF4, 0x00])
        #expect(Array(cookie[26...]) == [0x05, 0x80, 0x80, 0x80, 0x02, 0x12, 0x10, 0x06, 0x80, 0x80, 0x80, 0x01, 0x02])

        // Packets, one after another, as large as the largest says.
        var buffer = [UInt8](repeating: 0, count: 8192)
        var descriptions = [AudioStreamPacketDescription](repeating: AudioStreamPacketDescription(), count: 8)
        var bytes: UInt32 = 8192, packets: UInt32 = 8
        #expect(AudioFileReadPacketData(file, false, &bytes, &descriptions, 0, &packets, &buffer) == noErr)
        #expect(packets == 7)
        #expect(Int(bytes) == Int(byteCount))
        var offset: Int64 = 0
        for description in descriptions.prefix(7) {
            #expect(description.mStartOffset == offset)
            #expect(description.mVariableFramesInPacket == 0)
            offset += Int64(description.mDataByteSize)
        }
        let largest = descriptions.prefix(7).map(\.mDataByteSize).max()
        #expect(property(file, kAudioFilePropertyMaximumPacketSize, UInt32(0)).1 == largest)
        bytes = 8192
        packets = 2
        #expect(AudioFileReadPacketData(file, false, &bytes, &descriptions, 7, &packets, &buffer) == noErr)
        #expect(packets == 0)
        // Without descriptions, an MPEG-4's, not a CAF's.
        bytes = 8192
        packets = 2
        let undescribed = AudioFileReadPacketData(file, false, &bytes, nil, 0, &packets, &buffer)
        #expect(undescribed == (type == kAudioFileCAFType ? kAudio_ParamError : noErr))
    }

    // MARK: Reading

    /// Reads everything, `chunk` frames at a time, of `channels`: the
    /// samples, and how many frames each read gave.
    private func readAll(_ file: ExtAudioFileRef, channels: Int, chunk: UInt32 = 1000) -> (samples: [Float], reads: [Int]) {
        var samples: [Float] = []
        var reads: [Int] = []
        var buffer = [Float](repeating: 0, count: Int(chunk) * channels)
        while reads.count < 1000 {
            var frames = chunk
            let status = buffer.withUnsafeMutableBytes { raw in
                var list = AudioBufferList(mNumberBuffers: 1, mBuffers: AudioBuffer(mNumberChannels: UInt32(channels), mDataByteSize: UInt32(raw.count), mData: raw.baseAddress))
                return ExtAudioFileRead(file, &frames, &list)
            }
            #expect(status == noErr)
            reads.append(Int(frames))
            samples += buffer.prefix(Int(frames) * channels)
            if frames == 0 || status != noErr { break }
        }
        return (samples, reads)
    }

    private func setClient(_ file: ExtAudioFileRef, _ format: AudioStreamBasicDescription) -> OSStatus {
        var format = format
        return ExtAudioFileSetProperty(file, kExtAudioFileProperty_ClientDataFormat, UInt32(MemoryLayout<AudioStreamBasicDescription>.size), &format)
    }

    private func extProperty<Value>(_ file: ExtAudioFileRef, _ id: ExtAudioFilePropertyID, _ initial: Value) -> (OSStatus, Value) {
        var value = initial
        var size = UInt32(MemoryLayout<Value>.size)
        let status = ExtAudioFileGetProperty(file, id, &size, &value)
        return (status, value)
    }

    @Test func itReadsLinearPCMInTheClientsFormat() throws {
        let folder = try Folder()
        try write(folder("a.wav"), kAudioFileWAVEType, Self.pcm(44100, 2), frames: 44100)
        var opened: ExtAudioFileRef?
        #expect(ExtAudioFileOpenURL(folder("a.wav") as CFURL, &opened) == noErr)
        let file = try #require(opened)
        defer { ExtAudioFileDispose(file) }
        #expect(extProperty(file, kExtAudioFileProperty_FileLengthFrames, Int64(0)) == (noErr, 44100))
        #expect(extProperty(file, kExtAudioFileProperty_FileDataFormat, AudioStreamBasicDescription()).1.mBitsPerChannel == 16)
        #expect(extProperty(file, kExtAudioFileProperty_ClientDataFormat, AudioStreamBasicDescription()).1.mSampleRate == 0)
        #expect(extProperty(file, kExtAudioFileProperty_AudioConverter, AudioConverterRef?.none).1 == nil)
        #expect(extProperty(file, kExtAudioFileProperty_AudioFile, AudioFileID?.none).1 != nil)
        var size: UInt32 = 0
        var writable: DarwinBoolean = false
        #expect(ExtAudioFileGetPropertyInfo(file, kExtAudioFileProperty_FileLengthFrames, &size, &writable) == noErr)
        #expect(size == 8)
        #expect(writable.boolValue)
        // Without a client format, the file's own, which it can't seek.
        #expect(ExtAudioFileSeek(file, 1000) == kExtAudioFileError_InvalidSeek)

        #expect(setClient(file, Self.float) == noErr)
        #expect(extProperty(file, kExtAudioFileProperty_AudioConverter, AudioConverterRef?.none).1 != nil)
        let (samples, reads) = readAll(file, channels: 2)
        #expect(samples.count == 88200)
        #expect(Array(reads.prefix(3)) == [1000, 1000, 1000])
        #expect(reads.last == 0)
        var tell: Int64 = 0
        #expect(ExtAudioFileTell(file, &tell) == noErr)
        #expect(tell == 44100)
        #expect(ExtAudioFileSeek(file, 1000) == noErr)
        #expect(ExtAudioFileTell(file, &tell) == noErr)
        #expect(tell == 1000)
        let after = readAll(file, channels: 2, chunk: 4).samples
        #expect(abs(after[0] - Self.sine(1000)) < 1.0 / 16384)
        #expect(abs(after[2] - Self.sine(1001)) < 1.0 / 16384)
        #expect(ExtAudioFileSeek(file, 1_000_000) == noErr)
        #expect(ExtAudioFileTell(file, &tell) == noErr)
        #expect(tell == 1_000_000)
    }

    @Test func itMapsLinearPCMsChannelsWithoutMixing() throws {
        let folder = try Folder()
        func make(_ name: String, _ frame: [Float]) throws {
            var format = Self.pcm(44100, UInt32(frame.count), float: true, bits: 32)
            var made: ExtAudioFileRef?
            #expect(ExtAudioFileCreateWithURL(folder(name) as CFURL, kAudioFileCAFType, &format, nil, AudioFileFlags.eraseFile.rawValue, &made) == noErr)
            let file = try #require(made)
            #expect(setClient(file, format) == noErr)
            var samples = (0..<100).flatMap { _ in frame }
            let status = samples.withUnsafeMutableBytes { raw in
                var list = AudioBufferList(mNumberBuffers: 1, mBuffers: AudioBuffer(mNumberChannels: UInt32(frame.count), mDataByteSize: UInt32(raw.count), mData: raw.baseAddress))
                return ExtAudioFileWrite(file, 100, &list)
            }
            #expect(status == noErr)
            #expect(ExtAudioFileDispose(file) == noErr)
        }
        func read(_ name: String, _ channels: UInt32) throws -> [Float] {
            var opened: ExtAudioFileRef?
            #expect(ExtAudioFileOpenURL(folder(name) as CFURL, &opened) == noErr)
            let file = try #require(opened)
            defer { ExtAudioFileDispose(file) }
            #expect(setClient(file, Self.pcm(44100, channels, float: true, bits: 32)) == noErr)
            let samples = readAll(file, channels: Int(channels)).samples
            return Array(samples[(10 * Int(channels))..<(11 * Int(channels))])
        }
        try make("stereo.caf", [0.5, 0.25])
        try make("mono.caf", [0.5])
        try make("six.caf", [0.1, 0.2, 0.3, 0.4, 0.5, 0.6])
        #expect(try read("stereo.caf", 1) == [0.5])
        #expect(try read("mono.caf", 2) == [0.5, 0.5])
        #expect(try read("six.caf", 2) == [0.1, 0.2])
        #expect(try read("six.caf", 1) == [0.1])
        #expect(try read("stereo.caf", 6) == [0.5, 0.25, 0, 0, 0, 0])
        #expect(try read("mono.caf", 6) == [0.5, 0, 0, 0, 0, 0])
    }

    @Test func itReadsAACWithoutItsPriming() throws {
        let folder = try Folder()
        try write(folder("a.m4a"), kAudioFileM4AType, Self.aac(), frames: 4410)
        var opened: ExtAudioFileRef?
        #expect(ExtAudioFileOpenURL(folder("a.m4a") as CFURL, &opened) == noErr)
        let file = try #require(opened)
        defer { ExtAudioFileDispose(file) }
        #expect(extProperty(file, kExtAudioFileProperty_FileLengthFrames, Int64(0)) == (noErr, 4410))
        var size: UInt32 = 0
        var writable: DarwinBoolean = true
        #expect(ExtAudioFileGetPropertyInfo(file, kExtAudioFileProperty_FileLengthFrames, &size, &writable) == noErr)
        #expect(!writable.boolValue)
        #expect(setClient(file, Self.float) == noErr)
        let (samples, reads) = readAll(file, channels: 2)
        // The sound, and no more.
        #expect(reads == [1000, 1000, 1000, 1000, 410, 0])
        for frame in [100, 1000, 3000, 4300] {
            #expect(abs(samples[frame * 2] - Self.sine(frame)) < 0.02, "frame \(frame): \(samples[frame * 2])")
        }
        var tell: Int64 = 0
        #expect(ExtAudioFileTell(file, &tell) == noErr)
        #expect(tell == 4410)
        #expect(ExtAudioFileSeek(file, 1000) == noErr)
        let after = readAll(file, channels: 2, chunk: 4).samples
        #expect(abs(after[0] - Self.sine(1000)) < 0.02, "\(after[0])")

        // At another rate, in mono, still in the file's frames.
        var other: ExtAudioFileRef?
        #expect(ExtAudioFileOpenURL(folder("a.m4a") as CFURL, &other) == noErr)
        let resampled = try #require(other)
        defer { ExtAudioFileDispose(resampled) }
        #expect(setClient(resampled, Self.pcm(48000, 1, float: true, bits: 32)) == noErr)
        let mono = readAll(resampled, channels: 1)
        #expect(mono.samples.count == 4800)
        #expect(ExtAudioFileTell(resampled, &tell) == noErr)
        #expect(tell == 4410)
        // The sine, its two channels mixed at -3 dB a side.
        let peak = mono.samples[1000..<3000].map(abs).max() ?? 0
        #expect(peak > 0.4 && peak < 0.46, "\(peak)")
    }
}
