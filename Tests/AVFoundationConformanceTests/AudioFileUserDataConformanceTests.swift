import AudioToolbox
import Foundation
import Testing

/// What Apple's audio files do with a program's own chunks and with its
/// own storage, and what they say of themselves, by Apple's AudioToolbox on
/// its platforms, and by this package's on Linux.
@Suite struct AudioFileUserDataConformanceTests {

    private final class Storage {
        var bytes: [UInt8] = []
        var reference: UnsafeMutableRawPointer { Unmanaged.passUnretained(self).toOpaque() }
        static func from(_ reference: UnsafeMutableRawPointer) -> Storage { Unmanaged<Storage>.fromOpaque(reference).takeUnretainedValue() }
    }

    private static let read: AudioFile_ReadProc = { data, position, count, buffer, actual in
        let bytes = Storage.from(data).bytes
        let found = max(0, min(Int(count), bytes.count - Int(position)))
        if found > 0 { bytes.withUnsafeBytes { buffer.copyMemory(from: $0.baseAddress! + Int(position), byteCount: found) } }
        actual.pointee = UInt32(found)
        return noErr
    }

    private static let write: AudioFile_WriteProc = { data, position, count, buffer, actual in
        let storage = Storage.from(data)
        let end = Int(position) + Int(count)
        if storage.bytes.count < end { storage.bytes += [UInt8](repeating: 0, count: end - storage.bytes.count) }
        storage.bytes.withUnsafeMutableBytes { ($0.baseAddress! + Int(position)).copyMemory(from: buffer, byteCount: Int(count)) }
        actual.pointee = count
        return noErr
    }

    private static let size: AudioFile_GetSizeProc = { Int64(Storage.from($0).bytes.count) }

    private static let resize: AudioFile_SetSizeProc = { data, size in
        let storage = Storage.from(data)
        storage.bytes = Array(storage.bytes.prefix(Int(size))) + [UInt8](repeating: 0, count: max(0, Int(size) - storage.bytes.count))
        return noErr
    }

    @Test(arguments: [kAudioFileWAVEType, kAudioFileAIFFType, kAudioFileCAFType])
    func aProgramsChunksAreKept(_ type: AudioFileTypeID) throws {
        let storage = Storage()
        let order = type == kAudioFileAIFFType ? kAudioFormatFlagIsBigEndian : 0
        var format = AudioStreamBasicDescription(
            mSampleRate: 44100, mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked | order,
            mBytesPerPacket: 2, mFramesPerPacket: 1, mBytesPerFrame: 2, mChannelsPerFrame: 1, mBitsPerChannel: 16, mReserved: 0)
        var made: AudioFileID?
        #expect(AudioFileInitializeWithCallbacks(storage.reference, Self.read, Self.write, Self.size, Self.resize, type, &format, [], &made) == noErr)
        var file = try #require(made)
        let id: UInt32 = 0x74657374 // 'test'
        var count: UInt32 = 9
        #expect(AudioFileCountUserData(file, id, &count) == noErr)
        #expect(count == 0)
        var size: UInt32 = 0
        #expect(AudioFileGetUserDataSize(file, id, 0, &size) == kAudioFileInvalidChunkError)
        var bytes = [UInt8](1...8)
        #expect(AudioFileSetUserData(file, id, 0, 5, &bytes) == noErr)
        #expect(AudioFileSetUserData(file, id, 1, 8, &bytes) == noErr)
        var samples = [Int16](repeating: 7, count: 100)
        var packets: UInt32 = 100
        #expect(AudioFileWritePackets(file, false, 200, nil, 0, &packets, &samples) == noErr)
        #expect(AudioFileClose(file) == noErr)

        #expect(AudioFileOpenWithCallbacks(storage.reference, Self.read, nil, Self.size, nil, type, &made) == noErr)
        file = try #require(made)
        defer { AudioFileClose(file) }
        AudioFileCountUserData(file, id, &count)
        #expect(count == 2)
        #expect(AudioFileGetUserDataSize(file, id, 0, &size) == noErr)
        #expect(size == 5)
        var kept = [UInt8](repeating: 0, count: 8)
        #expect(AudioFileGetUserData(file, id, 0, &size, &kept) == noErr)
        #expect(kept == [1, 2, 3, 4, 5, 0, 0, 0])
        var read = [Int16](repeating: 0, count: 100)
        size = 200
        packets = 100
        #expect(AudioFileReadPacketData(file, false, &size, nil, 0, &packets, &read) == noErr)
        #expect(read == samples)
    }

    #if os(Linux)
    @Test func storageFailuresAreReported() throws {
        let storage = Storage()
        defer { withExtendedLifetime(storage) {} }
        var format = AudioStreamBasicDescription(
            mSampleRate: 44100, mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked,
            mBytesPerPacket: 2, mFramesPerPacket: 1, mBytesPerFrame: 2, mChannelsPerFrame: 1, mBitsPerChannel: 16, mReserved: 0)
        var made: AudioFileID?
        let shortWrite: AudioFile_WriteProc = { _, _, count, _, actual in
            actual.pointee = count / 2
            return noErr
        }
        #expect(AudioFileInitializeWithCallbacks(storage.reference, Self.read, shortWrite, Self.size, Self.resize,
                                                 kAudioFileWAVEType, &format, [], &made) != noErr)
        #expect(made == nil)
        let refused: AudioFile_SetSizeProc = { _, _ in -1 }
        #expect(AudioFileInitializeWithCallbacks(storage.reference, Self.read, Self.write, Self.size, refused,
                                                 kAudioFileWAVEType, &format, [], &made) == noErr)
        let file = try #require(made)
        #expect(AudioFileOptimize(file) != noErr)
        #expect(AudioFileClose(file) != noErr)
    }
    #endif

    @Test func itKnowsTheTypesOfExtensions() {
        var name = "wav" as CFString
        var size: UInt32 = 0
        let specifier = UInt32(MemoryLayout<CFString>.size)
        #expect(AudioFileGetGlobalInfoSize(kAudioFileGlobalInfo_TypesForExtension, specifier, &name, &size) == noErr)
        var types = [UInt32](repeating: 0, count: Int(size) / 4)
        #expect(AudioFileGetGlobalInfo(kAudioFileGlobalInfo_TypesForExtension, specifier, &name, &size, &types) == noErr)
        #expect(types.contains(kAudioFileWAVEType))
        #expect(AudioFileGetGlobalInfoSize(0x62616420, 0, nil, &size) != noErr)
    }
}
