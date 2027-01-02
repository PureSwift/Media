import Foundation
import Glibc
import MediaCore
import MediaFiles

/// An audio file, as Apple's AudioToolbox reads and writes it: WAVE, AIFF
/// and AIFC, CAF, and MPEG-4 of AAC or Apple Lossless, laid out as Apple's
/// are, its audio at 4096 bytes; and for reading, any other that FFmpeg
/// knows, such as MP3 or FLAC, its packets held.
final class AudioFile {

    let type: AudioFileTypeID

    var layout: AudioFileLayout

    let storage: AudioFileStorage

    let isReadable: Bool

    let isWritable: Bool

    /// Whether the audio starts at a page.
    private let isAligned: Bool

    private var isClosed = false

    /// How C code refers to this file.
    private(set) var reference: AudioFileID!

    private init(type: AudioFileTypeID, layout: AudioFileLayout, storage: AudioFileStorage, readable: Bool, writable: Bool, aligned: Bool = true) {
        self.type = type
        self.layout = layout
        self.storage = storage
        self.isReadable = readable
        self.isWritable = writable
        self.isAligned = aligned
        reference = OpaquePointer(Unmanaged.passUnretained(self).toOpaque())
    }

    var isMPEG4: Bool { [kAudioFileM4AType, kAudioFileM4BType, kAudioFileMPEG4Type].contains(type) }

    // MARK: Opening

    static func open(_ url: URL, _ permissions: AudioFilePermissions) -> (OSStatus, AudioFile?) {
        let writable = permissions != .readPermission
        let descriptor = Glibc.open(url.path, writable ? O_RDWR : O_RDONLY)
        guard descriptor >= 0 else { return (kAudioFileUnspecifiedError, nil) }
        let (status, file) = open(AudioFileStorage(descriptor: descriptor), permissions)
        return status == kAudioFileUnsupportedFileTypeError && !writable ? held(url) : (status, file)
    }

    /// A file of a container that's read in place.
    static func open(_ storage: AudioFileStorage, _ permissions: AudioFilePermissions) -> (OSStatus, AudioFile?) {
        let writable = permissions != .readPermission
        var found: (AudioFileTypeID, AudioFileLayout)?
        if let layout = WAVEFile.read(storage) {
            found = (kAudioFileWAVEType, layout)
        } else if let aiff = AIFFFile.read(storage) {
            found = aiff
        } else if let layout = CAFFile.read(storage) {
            found = (kAudioFileCAFType, layout)
        } else if let mpeg4 = MPEG4File.read(storage) {
            found = mpeg4
        }
        if case (let type, var layout)? = found {
            if type == kAudioFileAIFFType || type == kAudioFileAIFCType {
                if !layout.isConstantBitRate {
                    storage.close()
                    return (kAudioFileUnsupportedDataFormatError, nil)
                }
                if writable, !AIFFFile.isWritable(layout.format) {
                    storage.close()
                    return (kAudioFilePermissionsError, nil)
                }
            }
            if writable {
                // They're written again before the audio.
                for index in layout.chunks.indices {
                    layout.chunks[index].bytes = storage.read(at: layout.chunks[index].offset, count: Int(layout.chunks[index].size))
                }
            }
            // Written in place: an MPEG-4's movie is rewritten at the end.
            let file = AudioFile(type: type, layout: layout, storage: storage, readable: permissions != .writePermission,
                                 writable: writable && type != kAudioFileM4AType && type != kAudioFileMPEG4Type && type != kAudioFileM4BType)
            if writable, !file.isWritable { return (kAudioFileOperationNotSupportedError, nil) }
            return (noErr, file)
        }
        storage.close()
        return (kAudioFileUnsupportedFileTypeError, nil)
    }

    /// A file FFmpeg reads, its packets held.
    static func held(_ url: URL) -> (OSStatus, AudioFile?) {
        guard let reader = try? MediaReader(url: url.path),
              let track = reader.tracks.first(where: { if case .audio = $0.format { true } else { false } }),
              case .audio(let audio) = track.format, let format = description(audio) else { return (kAudioFileUnsupportedFileTypeError, nil) }
        try? reader.select(tracks: [track.id])
        var layout = AudioFileLayout(format: format)
        var bytes: [UInt8] = []
        while let (_, sample) = try? reader.nextSample() {
            guard let data = sample.data else { continue }
            let frames = format.mFramesPerPacket > 0 ? format.mFramesPerPacket
                : UInt32(max(0, sample.timing.duration.isNumeric ? (sample.timing.duration.seconds * format.mSampleRate).rounded() : 0))
            layout.packets.append(AudioFilePacket(offset: Int64(bytes.count), size: UInt32(data.count), frames: frames))
            data.withUnsafeBytes { bytes += $0 }
        }
        layout.byteCount = Int64(bytes.count)
        if audio.codec == .aac, !audio.magicCookie.isEmpty {
            layout.cookie = elementaryStreamDescriptor(audioSpecificConfig: audio.magicCookie, averageBitRate: 0, maximumBitRate: 0)
        } else {
            layout.cookie = audio.magicCookie
        }
        let type: AudioFileTypeID = switch audio.codec {
        case .mp3: kAudioFileMP3Type
        case .mp2: kAudioFileMP2Type
        case .aac: kAudioFileAAC_ADTSType
        case .flac: kAudioFileFLACType
        case .ac3: kAudioFileAC3Type
        case .eac3: fourCharacterCode("ec-3")
        default: fourCharacterCode("Oggf")
        }
        return (noErr, AudioFile(type: type, layout: layout, storage: AudioFileStorage(memory: bytes), readable: true, writable: false))
    }

    /// A track's format, as Apple describes it.
    private static func description(_ audio: AudioFormat) -> AudioStreamBasicDescription? {
        var format = AudioStreamBasicDescription()
        format.mSampleRate = audio.sampleRate
        format.mChannelsPerFrame = UInt32(audio.channelCount)
        format.mFramesPerPacket = UInt32(max(0, audio.framesPerPacket))
        switch audio.codec {
        case .linearPCM:
            guard let pcm = audio.pcm else { return nil }
            return .linearPCM(rate: audio.sampleRate, channels: UInt32(audio.channelCount), bits: UInt32(pcm.bitsPerSample),
                              float: pcm.sampleType == .float, signed: pcm.sampleType == .signedInteger, bigEndian: pcm.isBigEndian)
        case .aac: format.mFormatID = kAudioFormatMPEG4AAC
        case .mp3: format.mFormatID = kAudioFormatMPEGLayer3
        case .mp2: format.mFormatID = 0x2E6D_7032  // '.mp2'
        case .flac: format.mFormatID = kAudioFormatFLAC
        case .opus: format.mFormatID = kAudioFormatOpus
        case .alac: format.mFormatID = kAudioFormatAppleLossless
        case .ac3: format.mFormatID = kAudioFormatAC3
        case .eac3: format.mFormatID = kAudioFormatEnhancedAC3
        default: return nil
        }
        if format.mFramesPerPacket == 0 {
            format.mFramesPerPacket = switch audio.codec {
            case .aac: 1024
            case .mp3, .mp2: 1152
            case .ac3, .eac3: 1536
            default: 0
            }
        }
        return format
    }

    // MARK: Making

    /// Whether a file of `type` holds `format`.
    static func holds(_ type: AudioFileTypeID, _ format: AudioStreamBasicDescription) -> OSStatus {
        switch type {
        case kAudioFileWAVEType:
            return WAVEFile.holds(format) ? noErr : kAudioFileUnsupportedDataFormatError
        case kAudioFileAIFFType, kAudioFileAIFCType:
            return AIFFFile.holds(format, compressed: type == kAudioFileAIFCType) ? noErr : kAudioFileUnsupportedDataFormatError
        case kAudioFileCAFType:
            return noErr
        case kAudioFileM4AType, kAudioFileM4BType, kAudioFileMPEG4Type:
            return [kAudioFormatMPEG4AAC, kAudioFormatMPEG4AAC_HE, kAudioFormatAppleLossless].contains(format.mFormatID)
                ? noErr : kAudioFileUnsupportedDataFormatError
        case kAudioFileMP3Type, kAudioFileMP2Type, kAudioFileMP1Type, kAudioFileAAC_ADTSType, kAudioFileFLACType, kAudioFileAC3Type:
            return kAudioFileUnsupportedDataFormatError
        default:
            return kAudioFileUnsupportedFileTypeError
        }
    }

    static func create(_ url: URL, _ type: AudioFileTypeID, _ format: AudioStreamBasicDescription, _ flags: AudioFileFlags) -> (OSStatus, AudioFile?) {
        let checked = check(type, format)
        guard checked == noErr else { return (checked, nil) }
        var options = O_RDWR | O_CREAT | O_TRUNC
        if !flags.contains(.eraseFile) { options |= O_EXCL }
        let descriptor = Glibc.open(url.path, options, 0o644)
        guard descriptor >= 0 else { return (errno == EEXIST ? -48 : kAudioFileUnspecifiedError, nil) }
        return create(AudioFileStorage(descriptor: descriptor), type, format, flags)
    }

    /// Whether a file of `type` can be made holding `format`.
    static func check(_ type: AudioFileTypeID, _ format: AudioStreamBasicDescription) -> OSStatus {
        let holds = holds(type, format)
        guard holds == noErr else { return holds }
        if format.isLinearPCM, PCMFormat(format) == nil || format.isNonInterleaved { return kAudioFileUnsupportedDataFormatError }
        guard format.mChannelsPerFrame > 0, format.mSampleRate > 0 else { return kAudioFileUnsupportedDataFormatError }
        return noErr
    }

    /// A file of a type and format that go together.
    static func create(_ storage: AudioFileStorage, _ type: AudioFileTypeID, _ format: AudioStreamBasicDescription,
                       _ flags: AudioFileFlags) -> (OSStatus, AudioFile?) {
        let aligned = !flags.contains(.dontPageAlignAudioData) || [kAudioFileM4AType, kAudioFileM4BType, kAudioFileMPEG4Type].contains(type)
        let file = AudioFile(type: type, layout: AudioFileLayout(format: format), storage: storage, readable: true, writable: true, aligned: aligned)
        let status = file.writeHeader()
        return (status, status == noErr ? file : nil)
    }

    /// The header, as the file is now.
    private func header() -> [UInt8] {
        switch type {
        case kAudioFileWAVEType: WAVEFile.header(layout, aligned: isAligned)
        case kAudioFileAIFFType, kAudioFileAIFCType: AIFFFile.header(layout, compressed: type == kAudioFileAIFCType, aligned: isAligned)
        case kAudioFileCAFType: CAFFile.header(layout, aligned: isAligned)
        default: MPEG4File.header(type: type, byteCount: layout.byteCount)
        }
    }

    /// Writes the header, moving the audio along if it needs the room.
    private func writeHeader() -> OSStatus {
        let header = header()
        if header.count != layout.dataOffset {
            if layout.byteCount > 0, !storage.move(from: layout.dataOffset, to: Int64(header.count), count: layout.byteCount) {
                return kAudioFileUnspecifiedError
            }
            layout.dataOffset = Int64(header.count)
        }
        return storage.write(header, at: 0) ? noErr : kAudioFileUnspecifiedError
    }

    /// Finishes a file written: its sizes, and what follows its audio.
    func close() -> OSStatus {
        guard !isClosed else { return noErr }
        isClosed = true
        defer { storage.close() }
        return isWritable ? finish() : noErr
    }

    /// Has the file in storage be as it is now.
    func finish() -> OSStatus {
        guard isWritable else { return kAudioFilePermissionsError }
        // Nothing was written to it, and it's left as it was.
        if layout.hasNoSound { return noErr }
        let status = writeHeader()
        guard status == noErr else { return status }
        let end = layout.dataOffset + layout.byteCount
        var trailer: [UInt8] = []
        switch type {
        case kAudioFileWAVEType, kAudioFileAIFFType, kAudioFileAIFCType:
            if layout.byteCount & 1 != 0 { trailer = [0] }
        case kAudioFileCAFType:
            if !layout.isConstantBitRate || layout.format.mFramesPerPacket == 0 || layout.priming != 0 || layout.remainder != 0 {
                trailer = CAFFile.packetTable(layout)
            }
        default:
            trailer = MPEG4File.movie(layout)
        }
        guard storage.write(trailer, at: end), storage.truncate(to: end + Int64(trailer.count)) else {
            return kAudioFileUnspecifiedError
        }
        return noErr
    }

    // MARK: Reading

    /// Reads packets from `start`, as many as `count` says and `capacity`
    /// bytes hold, with their descriptions.
    func readPackets(from start: Int64, count: inout UInt32, capacity: inout UInt32,
                     descriptions: UnsafeMutablePointer<AudioStreamPacketDescription>?, into buffer: UnsafeMutableRawPointer?) -> OSStatus {
        guard isReadable else { return kAudioFilePermissionsError }
        guard start >= 0 else { return kAudioFileInvalidPacketOffsetError }
        let total = layout.packetCount
        guard start < total else {
            count = 0
            capacity = 0
            return noErr
        }
        if layout.isConstantBitRate {
            let size = Int64(layout.format.mBytesPerPacket)
            let packets = min(Int64(count), Int64(capacity) / size, total - start)
            let bytes = Int(packets * size)
            if let buffer, bytes > 0 { _ = storage.read(at: layout.dataOffset + start * size, into: buffer, count: bytes) }
            count = UInt32(packets)
            capacity = UInt32(bytes)
            return noErr
        }
        guard descriptions != nil || isMPEG4 else { return kAudio_ParamError }
        var written = 0, packets = 0
        var index = Int(start)
        while packets < Int(count), index < layout.packets.count {
            let packet = layout.packets[index]
            guard written + Int(packet.size) <= Int(capacity) else { break }
            if let buffer { _ = storage.read(at: layout.dataOffset + packet.offset, into: buffer + written, count: Int(packet.size)) }
            descriptions?[packets] = AudioStreamPacketDescription(
                mStartOffset: Int64(written), mVariableFramesInPacket: layout.format.mFramesPerPacket == 0 ? packet.frames : 0,
                mDataByteSize: packet.size
            )
            written += Int(packet.size)
            packets += 1
            index += 1
        }
        count = UInt32(packets)
        capacity = UInt32(written)
        return noErr
    }

    func readBytes(from start: Int64, count: inout UInt32, into buffer: UnsafeMutableRawPointer) -> OSStatus {
        guard isReadable else { return kAudioFilePermissionsError }
        guard start >= 0, start < layout.byteCount else {
            count = 0
            return kAudioFileEndOfFileError
        }
        let wanted = Int(count)
        let available = Int(min(Int64(wanted), layout.byteCount - start))
        count = UInt32(storage.read(at: layout.dataOffset + start, into: buffer, count: available))
        return Int(count) < wanted ? kAudioFileEndOfFileError : noErr
    }

    // MARK: Writing

    /// Why the file can't be changed, if it can't.
    private var refusal: OSStatus? {
        guard isWritable else { return kAudioFilePermissionsError }
        return layout.hasNoSound ? kAudioFileNotOptimizedError : nil
    }

    func writePackets(at start: Int64, count: inout UInt32, bytes: UInt32,
                      descriptions: UnsafePointer<AudioStreamPacketDescription>?, from buffer: UnsafeRawPointer) -> OSStatus {
        if let refusal { return refusal }
        if layout.isConstantBitRate {
            let size = Int64(layout.format.mBytesPerPacket)
            guard start >= 0, start <= layout.packetCount else { return kAudioFileInvalidPacketOffsetError }
            let length = Int(count) * Int(size)
            guard storage.write(UnsafeRawBufferPointer(start: buffer, count: length), at: layout.dataOffset + start * size) else { return kAudioFileUnspecifiedError }
            layout.byteCount = max(layout.byteCount, (start + Int64(count)) * size)
            return noErr
        }
        guard let descriptions, start == layout.packetCount else { return kAudioFileInvalidPacketOffsetError }
        for index in 0..<Int(count) {
            let description = descriptions[index]
            guard description.mStartOffset >= 0, Int64(description.mStartOffset) + Int64(description.mDataByteSize) <= Int64(bytes) else {
                count = UInt32(index)
                return kAudio_ParamError
            }
            let packet = UnsafeRawBufferPointer(start: buffer + Int(description.mStartOffset), count: Int(description.mDataByteSize))
            guard storage.write(packet, at: layout.dataOffset + layout.byteCount) else { return kAudioFileUnspecifiedError }
            let frames = layout.format.mFramesPerPacket > 0 ? layout.format.mFramesPerPacket : description.mVariableFramesInPacket
            layout.packets.append(AudioFilePacket(offset: layout.byteCount, size: description.mDataByteSize, frames: frames))
            layout.byteCount += Int64(description.mDataByteSize)
        }
        return noErr
    }

    func writeBytes(at start: Int64, count: UInt32, from buffer: UnsafeRawPointer) -> OSStatus {
        if let refusal { return refusal }
        guard layout.isConstantBitRate else { return kAudioFileOperationNotSupportedError }
        guard start >= 0 else { return kAudioFilePositionError }
        guard storage.write(UnsafeRawBufferPointer(start: buffer, count: Int(count)), at: layout.dataOffset + start) else { return kAudioFileUnspecifiedError }
        layout.byteCount = max(layout.byteCount, start + Int64(count))
        return noErr
    }

    // MARK: Properties

    /// Whether the container has a packet table: CAF and MPEG-4.
    private var hasPacketTable: Bool { type == kAudioFileCAFType || isMPEG4 }

    /// Whether the container keeps a cookie.
    private var hasCookie: Bool { type != kAudioFileWAVEType }

    func property(_ id: AudioFilePropertyID) -> (status: OSStatus, bytes: [UInt8], writable: Bool) {
        func value<T>(_ value: T, writable: Bool = false) -> (OSStatus, [UInt8], Bool) {
            (noErr, withUnsafeBytes(of: value) { Array($0) }, writable)
        }
        let unsupported = (kAudioFileUnsupportedPropertyError, [UInt8](), false)
        let format = layout.format
        switch id {
        case kAudioFilePropertyFileFormat:
            return value(type)
        case kAudioFilePropertyDataFormat:
            var bytes = withUnsafeBytes(of: format) { Array($0) }
            bytes += [UInt8](repeating: 0, count: max(0, 40 - bytes.count))
            return (noErr, bytes, false)
        case kAudioFilePropertyIsOptimized:
            return value(UInt32(1))
        case kAudioFilePropertyMagicCookieData:
            return hasCookie ? (noErr, layout.cookie, isWritable) : unsupported
        case kAudioFilePropertyAudioDataByteCount:
            return value(UInt64(layout.byteCount), writable: true)
        case kAudioFilePropertyAudioDataPacketCount:
            return value(UInt64(layout.packetCount), writable: true)
        case kAudioFilePropertyMaximumPacketSize, kAudioFilePropertyPacketSizeUpperBound:
            return value(layout.maximumPacketSize)
        case kAudioFilePropertyDataOffset:
            return value(layout.dataOffset)
        case kAudioFilePropertyDeferSizeUpdates:
            return value(UInt32(1), writable: true)
        case kAudioFilePropertyBitRate:
            if layout.isConstantBitRate {
                let perFrame = Double(format.mBytesPerPacket) / Double(max(1, format.mFramesPerPacket))
                return value(UInt32(format.mSampleRate * perFrame * 8))
            }
            let frames = layout.totalFrames
            return value(frames > 0 ? UInt32(Double(layout.byteCount) * 8 * format.mSampleRate / Double(frames)) : 0)
        case kAudioFilePropertyPacketTableInfo:
            guard hasPacketTable else { return unsupported }
            return value(AudioFilePacketTableInfo(mNumberValidFrames: layout.soundFrames, mPrimingFrames: layout.priming,
                                                  mRemainderFrames: layout.remainder), writable: isWritable)
        case kAudioFilePropertyEstimatedDuration:
            return value(format.mSampleRate > 0 ? Double(layout.soundFrames) / format.mSampleRate : 0)
        default:
            return unsupported
        }
    }

    func setProperty(_ id: AudioFilePropertyID, _ bytes: UnsafeRawBufferPointer) -> OSStatus {
        switch id {
        case kAudioFilePropertyMagicCookieData:
            guard hasCookie else { return kAudioFileInvalidChunkError }
            if let refusal { return refusal }
            layout.cookie = Array(bytes)
            return writeHeader()
        case kAudioFilePropertyPacketTableInfo:
            guard hasPacketTable else { return kAudioFileUnsupportedPropertyError }
            if let refusal { return refusal }
            guard bytes.count == MemoryLayout<AudioFilePacketTableInfo>.size else { return kAudioFileBadPropertySizeError }
            let table = bytes.loadUnaligned(as: AudioFilePacketTableInfo.self)
            layout.validFrames = table.mNumberValidFrames
            layout.priming = table.mPrimingFrames
            layout.remainder = table.mRemainderFrames
            return noErr
        case kAudioFilePropertyDeferSizeUpdates:
            return bytes.count == 4 ? noErr : kAudioFileBadPropertySizeError
        default:
            return property(id).status == noErr ? kAudioFileOperationNotSupportedError : kAudioFileUnsupportedPropertyError
        }
    }
}

// MARK: - User data

extension AudioFile {

    /// Whether the container is of chunks, which a program can add to.
    private var hasChunks: Bool { [kAudioFileWAVEType, kAudioFileAIFFType, kAudioFileAIFCType, kAudioFileCAFType].contains(type) }

    /// The chunks of `id`: `kAudioFileOperationNotSupportedError` for a
    /// container without any.
    func chunks(_ id: UInt32) -> (OSStatus, [AudioFileChunk]) {
        guard hasChunks else { return (kAudioFileOperationNotSupportedError, []) }
        let own = layout.chunks.filter { $0.id == id }
        return (noErr, own.isEmpty ? ownChunk(id).map { [$0] } ?? [] : own)
    }

    /// One the file's read by, such as its format, that's before its audio.
    private func ownChunk(_ id: UInt32) -> AudioFileChunk? {
        let isCAF = type == kAudioFileCAFType
        var offset: Int64 = isCAF ? 8 : 12
        let last = isCAF ? 16 : type == kAudioFileWAVEType ? 8 : 16
        while offset < layout.dataOffset - Int64(last) {
            let header = storage.read(at: offset, count: isCAF ? 12 : 8)
            guard let found = header.big(UInt32.self, at: 0),
                  let size = isCAF ? header.big(Int64.self, at: 4) : type == kAudioFileWAVEType ? header.little(UInt32.self, at: 4).map(Int64.init)
                      : header.big(UInt32.self, at: 4).map(Int64.init), size >= 0 else { return nil }
            let start = offset + Int64(header.count)
            if found == id { return AudioFileChunk(id: id, offset: start, size: size, fileSize: storage.size) }
            let (next, overflow) = start.addingReportingOverflow(size + (isCAF ? 0 : size & 1))
            guard !overflow else { return nil }
            offset = next
        }
        return nil
    }

    func chunk(_ id: UInt32, _ index: UInt32) -> (OSStatus, AudioFileChunk?) {
        let (status, chunks) = chunks(id)
        guard status == noErr else { return (status, nil) }
        guard index < chunks.count else { return (kAudioFileInvalidChunkError, nil) }
        return (noErr, chunks[Int(index)])
    }

    /// Reads a chunk from `offset`, as much as `size` holds.
    func read(_ id: UInt32, _ index: UInt32, at offset: Int64, size: inout UInt32, into buffer: UnsafeMutableRawPointer) -> OSStatus {
        let (status, chunk) = chunk(id, index)
        guard let chunk else { return status }
        guard offset >= 0, offset <= chunk.size else { return kAudioFilePositionError }
        let count = Int(min(Int64(size), chunk.size - offset))
        if let bytes = chunk.bytes {
            bytes.withUnsafeBytes { if count > 0 { buffer.copyMemory(from: $0.baseAddress! + Int(offset), byteCount: count) } }
            size = UInt32(count)
        } else {
            size = UInt32(storage.read(at: chunk.offset + offset, into: buffer, count: count))
        }
        return noErr
    }

    /// Sets a chunk, or adds it after others of its kind. Apple's lets a
    /// program write over the file's own format; here it's refused.
    func set(_ id: UInt32, _ index: UInt32, _ bytes: [UInt8]) -> OSStatus {
        guard hasChunks else { return kAudioFileOperationNotSupportedError }
        if let refusal { return refusal }
        let places = layout.chunks.indices.filter { layout.chunks[$0].id == id }
        let chunk = AudioFileChunk(id: id, bytes: bytes)
        if index < places.count {
            layout.chunks[places[Int(index)]] = chunk
        } else {
            guard ownChunk(id) == nil || !places.isEmpty else { return kAudioFileInvalidChunkError }
            layout.chunks.append(chunk)
        }
        return writeHeader()
    }

    func remove(_ id: UInt32, _ index: UInt32) -> OSStatus {
        guard hasChunks else { return kAudioFileOperationNotSupportedError }
        if let refusal { return refusal }
        let places = layout.chunks.indices.filter { layout.chunks[$0].id == id }
        guard index < places.count else { return kAudioFileInvalidChunkError }
        layout.chunks.remove(at: places[Int(index)])
        return writeHeader()
    }
}

// MARK: - Functions

private func audioFile(_ reference: AudioFileID) -> AudioFile {
    Unmanaged<AudioFile>.fromOpaque(UnsafeRawPointer(reference)).takeUnretainedValue()
}

extension AudioFile {

    /// The retained file C code is given.
    func retainedReference() -> AudioFileID {
        _ = Unmanaged.passRetained(self)
        return reference
    }

    static func from(_ reference: AudioFileID) -> AudioFile {
        audioFile(reference)
    }
}

/// Opens an audio file: `kAudioFileUnsupportedFileTypeError` for one it
/// doesn't read.
@discardableResult
public func AudioFileOpenURL(
    _ inFileRef: CFURL,
    _ inPermissions: AudioFilePermissions,
    _ inFileTypeHint: AudioFileTypeID,
    _ outAudioFile: UnsafeMutablePointer<AudioFileID?>
) -> OSStatus {
    outAudioFile.pointee = nil
    let url = inFileRef as URL
    guard url.isFileURL else { return kAudioFileUnspecifiedError }
    let (status, file) = AudioFile.open(url, inPermissions)
    guard let file else { return status }
    outAudioFile.pointee = file.retainedReference()
    return noErr
}

/// Makes an audio file of `inFileType`, holding `inFormat`:
/// `kAudioFileUnsupportedDataFormatError` for audio it doesn't hold.
@discardableResult
public func AudioFileCreateWithURL(
    _ inFileRef: CFURL,
    _ inFileType: AudioFileTypeID,
    _ inFormat: UnsafePointer<AudioStreamBasicDescription>,
    _ inFlags: AudioFileFlags,
    _ outAudioFile: UnsafeMutablePointer<AudioFileID?>
) -> OSStatus {
    outAudioFile.pointee = nil
    let url = inFileRef as URL
    guard url.isFileURL else { return kAudioFileUnspecifiedError }
    let (status, file) = AudioFile.create(url, inFileType, inFormat.pointee, inFlags)
    guard let file else { return status }
    outAudioFile.pointee = file.retainedReference()
    return noErr
}

/// Finishes a file, and lets it go.
@discardableResult
public func AudioFileClose(_ inAudioFile: AudioFileID) -> OSStatus {
    let file = Unmanaged<AudioFile>.fromOpaque(UnsafeRawPointer(inAudioFile))
    let status = file.takeUnretainedValue().close()
    file.release()
    return status
}

/// Reads packets from `inStartingPacket`, as many as `ioNumPackets` says
/// and `ioNumBytes` hold, and says how many, and their bytes.
@discardableResult
public func AudioFileReadPacketData(
    _ inAudioFile: AudioFileID,
    _ inUseCache: Bool,
    _ ioNumBytes: UnsafeMutablePointer<UInt32>,
    _ outPacketDescriptions: UnsafeMutablePointer<AudioStreamPacketDescription>?,
    _ inStartingPacket: Int64,
    _ ioNumPackets: UnsafeMutablePointer<UInt32>,
    _ outBuffer: UnsafeMutableRawPointer?
) -> OSStatus {
    audioFile(inAudioFile).readPackets(from: inStartingPacket, count: &ioNumPackets.pointee, capacity: &ioNumBytes.pointee,
                                       descriptions: outPacketDescriptions, into: outBuffer)
}

/// Reads the audio's bytes from `inStartingByte`: `kAudioFileEndOfFileError`
/// at its end.
@discardableResult
public func AudioFileReadBytes(
    _ inAudioFile: AudioFileID,
    _ inUseCache: Bool,
    _ inStartingByte: Int64,
    _ ioNumBytes: UnsafeMutablePointer<UInt32>,
    _ outBuffer: UnsafeMutableRawPointer
) -> OSStatus {
    audioFile(inAudioFile).readBytes(from: inStartingByte, count: &ioNumBytes.pointee, into: outBuffer)
}

/// Writes packets at `inStartingPacket`: for linear PCM anywhere up to the
/// end, for packets that vary, at the end, with their descriptions.
@discardableResult
public func AudioFileWritePackets(
    _ inAudioFile: AudioFileID,
    _ inUseCache: Bool,
    _ inNumBytes: UInt32,
    _ inPacketDescriptions: UnsafePointer<AudioStreamPacketDescription>?,
    _ inStartingPacket: Int64,
    _ ioNumPackets: UnsafeMutablePointer<UInt32>,
    _ inBuffer: UnsafeRawPointer
) -> OSStatus {
    audioFile(inAudioFile).writePackets(at: inStartingPacket, count: &ioNumPackets.pointee, bytes: inNumBytes,
                                        descriptions: inPacketDescriptions, from: inBuffer)
}

@discardableResult
public func AudioFileWriteBytes(
    _ inAudioFile: AudioFileID,
    _ inUseCache: Bool,
    _ inStartingByte: Int64,
    _ ioNumBytes: UnsafeMutablePointer<UInt32>,
    _ inBuffer: UnsafeRawPointer
) -> OSStatus {
    audioFile(inAudioFile).writeBytes(at: inStartingByte, count: ioNumBytes.pointee, from: inBuffer)
}

@discardableResult
public func AudioFileGetPropertyInfo(
    _ inAudioFile: AudioFileID,
    _ inPropertyID: AudioFilePropertyID,
    _ outDataSize: UnsafeMutablePointer<UInt32>?,
    _ isWritable: UnsafeMutablePointer<UInt32>?
) -> OSStatus {
    let (status, bytes, writable) = audioFile(inAudioFile).property(inPropertyID)
    guard status == noErr else { return status }
    outDataSize?.pointee = UInt32(bytes.count)
    isWritable?.pointee = writable ? 1 : 0
    return noErr
}

@discardableResult
public func AudioFileGetProperty(
    _ inAudioFile: AudioFileID,
    _ inPropertyID: AudioFilePropertyID,
    _ ioDataSize: UnsafeMutablePointer<UInt32>,
    _ outPropertyData: UnsafeMutableRawPointer
) -> OSStatus {
    let (status, bytes, _) = audioFile(inAudioFile).property(inPropertyID)
    guard status == noErr else { return status }
    guard Int(ioDataSize.pointee) >= bytes.count || inPropertyID == kAudioFilePropertyMagicCookieData else {
        return kAudioFileBadPropertySizeError
    }
    let count = min(Int(ioDataSize.pointee), bytes.count)
    bytes.withUnsafeBytes { if let base = $0.baseAddress { outPropertyData.copyMemory(from: base, byteCount: count) } }
    ioDataSize.pointee = UInt32(count)
    return noErr
}

@discardableResult
public func AudioFileSetProperty(
    _ inAudioFile: AudioFileID,
    _ inPropertyID: AudioFilePropertyID,
    _ inDataSize: UInt32,
    _ inPropertyData: UnsafeRawPointer
) -> OSStatus {
    audioFile(inAudioFile).setProperty(inPropertyID, UnsafeRawBufferPointer(start: inPropertyData, count: Int(inDataSize)))
}
