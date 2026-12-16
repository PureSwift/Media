import CoreAudioTypes
import CoreVideo
import Foundation

// MARK: - A program's own storage

/// Opens an audio file whose bytes a program gives: `inWriteFunc` and
/// `inSetSizeFunc` to write it as well.
@discardableResult
public func AudioFileOpenWithCallbacks(
    _ inClientData: UnsafeMutableRawPointer,
    _ inReadFunc: @escaping AudioFile_ReadProc,
    _ inWriteFunc: AudioFile_WriteProc?,
    _ inGetSizeFunc: @escaping AudioFile_GetSizeProc,
    _ inSetSizeFunc: AudioFile_SetSizeProc?,
    _ inFileTypeHint: AudioFileTypeID,
    _ outAudioFile: UnsafeMutablePointer<AudioFileID?>
) -> OSStatus {
    outAudioFile.pointee = nil
    let storage = AudioFileStorage(callbacks: .init(clientData: inClientData, read: inReadFunc, write: inWriteFunc,
                                                    size: inGetSizeFunc, setSize: inSetSizeFunc))
    var (status, file) = AudioFile.open(storage, inWriteFunc == nil ? .readPermission : .readWritePermission)
    if status != noErr, status != kAudioFileUnspecifiedError {
        // One FFmpeg reads is read from a file, then held.
        let copy = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: copy) }
        let size = inGetSizeFunc(inClientData)
        guard size > 0, (try? Data(storage.read(at: 0, count: Int(size))).write(to: copy)) != nil else { return status }
        (status, file) = AudioFile.held(copy)
    }
    guard let file else { return status }
    outAudioFile.pointee = file.retainedReference()
    return noErr
}

/// Makes an audio file whose bytes a program keeps.
@discardableResult
public func AudioFileInitializeWithCallbacks(
    _ inClientData: UnsafeMutableRawPointer,
    _ inReadFunc: @escaping AudioFile_ReadProc,
    _ inWriteFunc: @escaping AudioFile_WriteProc,
    _ inGetSizeFunc: @escaping AudioFile_GetSizeProc,
    _ inSetSizeFunc: @escaping AudioFile_SetSizeProc,
    _ inFileType: AudioFileTypeID,
    _ inFormat: UnsafePointer<AudioStreamBasicDescription>,
    _ inFlags: AudioFileFlags,
    _ outAudioFile: UnsafeMutablePointer<AudioFileID?>
) -> OSStatus {
    outAudioFile.pointee = nil
    let checked = AudioFile.check(inFileType, inFormat.pointee)
    guard checked == noErr else { return checked }
    let storage = AudioFileStorage(callbacks: .init(clientData: inClientData, read: inReadFunc, write: inWriteFunc,
                                                    size: inGetSizeFunc, setSize: inSetSizeFunc))
    let (status, file) = AudioFile.create(storage, inFileType, inFormat.pointee, inFlags)
    outAudioFile.pointee = file?.retainedReference()
    return status
}

// MARK: - User data

/// How many chunks of `inUserDataID` a WAVE, AIFF or CAF file has.
@discardableResult
public func AudioFileCountUserData(
    _ inAudioFile: AudioFileID, _ inUserDataID: UInt32, _ outNumberItems: UnsafeMutablePointer<UInt32>
) -> OSStatus {
    let (status, chunks) = AudioFile.from(inAudioFile).chunks(inUserDataID)
    if status == noErr { outNumberItems.pointee = UInt32(chunks.count) }
    return status
}

/// A chunk's size: `kAudioFileInvalidChunkError` if there isn't one.
@discardableResult
public func AudioFileGetUserDataSize(
    _ inAudioFile: AudioFileID, _ inUserDataID: UInt32, _ inIndex: UInt32, _ outUserDataSize: UnsafeMutablePointer<UInt32>
) -> OSStatus {
    var size: UInt64 = 0
    let status = AudioFileGetUserDataSize64(inAudioFile, inUserDataID, inIndex, &size)
    if status == noErr { outUserDataSize.pointee = UInt32(clamping: size) }
    return status
}

@discardableResult
public func AudioFileGetUserDataSize64(
    _ inAudioFile: AudioFileID, _ inUserDataID: UInt32, _ inIndex: UInt32, _ outUserDataSize: UnsafeMutablePointer<UInt64>
) -> OSStatus {
    let (status, chunk) = AudioFile.from(inAudioFile).chunk(inUserDataID, inIndex)
    if let chunk { outUserDataSize.pointee = UInt64(chunk.size) }
    return status
}

/// Reads a chunk, as much as `ioUserDataSize` says there's room for.
@discardableResult
public func AudioFileGetUserData(
    _ inAudioFile: AudioFileID,
    _ inUserDataID: UInt32,
    _ inIndex: UInt32,
    _ ioUserDataSize: UnsafeMutablePointer<UInt32>,
    _ outUserData: UnsafeMutableRawPointer
) -> OSStatus {
    AudioFileGetUserDataAtOffset(inAudioFile, inUserDataID, inIndex, 0, ioUserDataSize, outUserData)
}

/// Reads a chunk from `inOffset`.
@discardableResult
public func AudioFileGetUserDataAtOffset(
    _ inAudioFile: AudioFileID,
    _ inUserDataID: UInt32,
    _ inIndex: UInt32,
    _ inOffset: Int64,
    _ ioUserDataSize: UnsafeMutablePointer<UInt32>,
    _ outUserData: UnsafeMutableRawPointer
) -> OSStatus {
    AudioFile.from(inAudioFile).read(inUserDataID, inIndex, at: inOffset, size: &ioUserDataSize.pointee, into: outUserData)
}

/// Sets a chunk, or adds one if there aren't so many.
@discardableResult
public func AudioFileSetUserData(
    _ inAudioFile: AudioFileID,
    _ inUserDataID: UInt32,
    _ inIndex: UInt32,
    _ inUserDataSize: UInt32,
    _ inUserData: UnsafeRawPointer
) -> OSStatus {
    let bytes = [UInt8](UnsafeRawBufferPointer(start: inUserData, count: Int(inUserDataSize)))
    return AudioFile.from(inAudioFile).set(inUserDataID, inIndex, bytes)
}

@discardableResult
public func AudioFileRemoveUserData(_ inAudioFile: AudioFileID, _ inUserDataID: UInt32, _ inIndex: UInt32) -> OSStatus {
    AudioFile.from(inAudioFile).remove(inUserDataID, inIndex)
}

/// Has the file be laid out for reading, as it always is here.
@discardableResult
public func AudioFileOptimize(_ inAudioFile: AudioFileID) -> OSStatus {
    AudioFile.from(inAudioFile).finish()
}

// MARK: - Packets

/// Reads packets into a buffer with room for `ioNumPackets` of the largest.
@available(*, deprecated, message: "Use AudioFileReadPacketData")
@discardableResult
public func AudioFileReadPackets(
    _ inAudioFile: AudioFileID,
    _ inUseCache: Bool,
    _ outNumBytes: UnsafeMutablePointer<UInt32>,
    _ outPacketDescriptions: UnsafeMutablePointer<AudioStreamPacketDescription>?,
    _ inStartingPacket: Int64,
    _ ioNumPackets: UnsafeMutablePointer<UInt32>,
    _ outBuffer: UnsafeMutableRawPointer?
) -> OSStatus {
    outNumBytes.pointee = .max
    return AudioFileReadPacketData(inAudioFile, inUseCache, outNumBytes, outPacketDescriptions, inStartingPacket, ioNumPackets, outBuffer)
}

/// Writes packets and what others each needs decoded first. None of the
/// containers here keeps that, so it's left out.
@discardableResult
public func AudioFileWritePacketsWithDependencies(
    _ inAudioFile: AudioFileID,
    _ inUseCache: Bool,
    _ inNumBytes: UInt32,
    _ inPacketDescriptions: UnsafePointer<AudioStreamPacketDescription>?,
    _ inPacketDependencies: UnsafePointer<AudioStreamPacketDependencyDescription>,
    _ inStartingPacket: Int64,
    _ ioNumPackets: UnsafeMutablePointer<UInt32>,
    _ inBuffer: UnsafeRawPointer
) -> OSStatus {
    AudioFileWritePackets(inAudioFile, inUseCache, inNumBytes, inPacketDescriptions, inStartingPacket, ioNumPackets, inBuffer)
}

// MARK: - Markers and regions

/// The size of an `AudioFileMarkerList` of so many markers.
public func NumAudioFileMarkersToNumBytes(_ inNumMarkers: Int) -> Int {
    MemoryLayout<AudioFileMarkerList>.offset(of: \.mMarkers)! + inNumMarkers * MemoryLayout<AudioFileMarker>.stride
}

/// How many markers an `AudioFileMarkerList` of so many bytes has.
public func NumBytesToNumAudioFileMarkers(_ inNumBytes: Int) -> Int {
    let header = MemoryLayout<AudioFileMarkerList>.offset(of: \.mMarkers)!
    return inNumBytes < header ? 0 : (inNumBytes - header) / MemoryLayout<AudioFileMarker>.stride
}

/// The region after one in a list, which is after its markers.
public func NextAudioFileRegion(_ inAFRegionPtr: UnsafePointer<AudioFileRegion>) -> UnsafeMutablePointer<AudioFileRegion> {
    let size = MemoryLayout<AudioFileRegion>.offset(of: \.mMarkers)!
        + Int(inAFRegionPtr.pointee.mNumberMarkers) * MemoryLayout<AudioFileMarker>.stride
    return UnsafeMutableRawPointer(mutating: inAFRegionPtr).advanced(by: size).assumingMemoryBound(to: AudioFileRegion.self)
}
