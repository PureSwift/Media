import CoreVideo
import Foundation
import Glibc

// WAVE, AIFF and CAF files, read and written as Apple's are laid out: the
// header, then filler to the audio's start at 4096 bytes, then the audio,
// and what's known only at the end, as a CAF's packet table, after it.

/// What an audio file holds, by its container.
struct AudioFileLayout {

    var format: AudioStreamBasicDescription

    var cookie: [UInt8] = []

    /// Where the audio starts, in the file.
    var dataOffset: Int64 = 0

    var byteCount: Int64 = 0

    /// For packets of varying size or length, each one's place from the
    /// audio's start, its size and its frames.
    var packets: [AudioFilePacket] = []

    /// The frames before the sound and after it, for a container that
    /// says.
    var priming: Int32 = 0

    var remainder: Int32 = 0

    /// The frames of sound, for a container that says: otherwise its
    /// packets' frames.
    var validFrames: Int64?

    /// The container's other chunks, in turn.
    var chunks: [AudioFileChunk] = []

    /// How an AIFC that was read says what it holds, to be written again
    /// the same: its bits a sample, and its compression's type and name.
    struct AIFCCommon {
        var bits: UInt16
        var compression: [UInt8]
    }

    var aifcCommon: AIFCCommon?

    /// Whether the file has no chunk of sound, an AIFF's: there's nowhere
    /// to write any, and what it does have may be sound that wasn't found.
    var hasNoSound = false

    var isConstantBitRate: Bool { format.mBytesPerPacket > 0 }

    var packetCount: Int64 {
        isConstantBitRate ? byteCount / Int64(format.mBytesPerPacket) : Int64(packets.count)
    }

    /// The frames of every packet, priming and remainder too.
    var totalFrames: Int64 {
        if format.mFramesPerPacket > 0 { return packetCount * Int64(format.mFramesPerPacket) }
        return packets.reduce(0) { $0 + Int64($1.frames) }
    }

    var soundFrames: Int64 { validFrames ?? max(0, totalFrames - Int64(priming) - Int64(remainder)) }

    var maximumPacketSize: UInt32 {
        isConstantBitRate ? format.mBytesPerPacket : packets.map(\.size).max() ?? 0
    }
}

struct AudioFilePacket {

    var offset: Int64

    var size: UInt32

    var frames: UInt32
}

/// A chunk of a container other than those the file's read by.
struct AudioFileChunk {

    let id: UInt32

    /// Where it is in the file, unless its bytes are held.
    var offset: Int64 = 0

    var size: Int64

    var bytes: [UInt8]?

    /// One found, if it could be one: it's named in ASCII, and within the
    /// file.
    init?(id: UInt32, offset: Int64, size: Int64, fileSize: Int64) {
        guard offset + size <= fileSize, size >= 0,
              withUnsafeBytes(of: id, { $0.allSatisfy { (32..<127).contains($0) } }) else { return nil }
        (self.id, self.offset, self.size) = (id, offset, size)
    }

    init(id: UInt32, bytes: [UInt8]) {
        (self.id, self.bytes, size) = (id, bytes, Int64(bytes.count))
    }
}

extension AudioFileLayout {

    /// How much filler goes after a header of `count` bytes, its own header
    /// of `filler` too and one of `last` after it, to have the audio stay
    /// where it is or else start at a page: `nil` for none at all.
    func filler(after count: Int, header filler: Int, last: Int, aligned: Bool) -> Int? {
        let needed = Int64(count + last)
        if dataOffset == needed { return nil }
        if dataOffset >= needed + Int64(filler) { return Int(dataOffset - needed) - filler }
        guard aligned else { return nil }
        let page = audioDataAlignment
        return Int((needed + Int64(filler) + page - 1) / page * page - needed) - filler
    }
}

/// The page audio starts at, in a file written here, as in Apple's.
let audioDataAlignment: Int64 = 4096

// MARK: - Bytes

/// Bytes written in turn, in either order.
struct ByteWriter {

    var bytes: [UInt8] = []

    mutating func big<T: FixedWidthInteger>(_ value: T) {
        withUnsafeBytes(of: value.bigEndian) { bytes += $0 }
    }

    mutating func little<T: FixedWidthInteger>(_ value: T) {
        withUnsafeBytes(of: value.littleEndian) { bytes += $0 }
    }

    mutating func code(_ code: UInt32) {
        big(code)
    }

    mutating func append(_ more: [UInt8]) {
        bytes += more
    }

    mutating func zeros(_ count: Int) {
        bytes += [UInt8](repeating: 0, count: max(0, count))
    }
}

extension Array where Element == UInt8 {

    func big<T: FixedWidthInteger>(_ type: T.Type, at offset: Int) -> T? {
        guard offset >= 0, offset + MemoryLayout<T>.size <= count else { return nil }
        return self[offset..<(offset + MemoryLayout<T>.size)].reduce(T.zero) { $0 << 8 | T($1) }
    }

    func little<T: FixedWidthInteger>(_ type: T.Type, at offset: Int) -> T? {
        guard offset >= 0, offset + MemoryLayout<T>.size <= count else { return nil }
        return self[offset..<(offset + MemoryLayout<T>.size)].reversed().reduce(T.zero) { $0 << 8 | T($1) }
    }
}

/// A four-character code's value.
func fourCharacterCode(_ string: StaticString) -> UInt32 {
    string.withUTF8Buffer { $0.reduce(0) { $0 << 8 | UInt32($1) } }
}

// MARK: - Storage

/// A file's bytes, read and written in place, or held.
final class AudioFileStorage {

    private var descriptor: Int32 = -1

    private var memory: [UInt8] = []

    /// The functions of a program that keeps the bytes itself.
    struct Callbacks {
        let clientData: UnsafeMutableRawPointer
        let read: AudioFile_ReadProc
        let write: AudioFile_WriteProc?
        let size: AudioFile_GetSizeProc
        let setSize: AudioFile_SetSizeProc?
    }

    private var callbacks: Callbacks?

    init(callbacks: Callbacks) {
        self.callbacks = callbacks
    }

    init(descriptor: Int32) {
        self.descriptor = descriptor
    }

    init(memory: [UInt8]) {
        self.memory = memory
    }

    deinit {
        close()
    }

    func close() {
        if descriptor >= 0 { _ = Glibc.close(descriptor) }
        descriptor = -1
    }

    var size: Int64 {
        if let callbacks { return callbacks.size(callbacks.clientData) }
        guard descriptor >= 0 else { return Int64(memory.count) }
        return Int64(lseek(descriptor, 0, SEEK_END))
    }

    /// Up to `count` bytes from `offset`.
    func read(at offset: Int64, count: Int) -> [UInt8] {
        guard count > 0, offset >= 0 else { return [] }
        if callbacks != nil {
            let available = Int(Swift.min(Int64(count), Swift.max(size, offset) - offset))
            var bytes = [UInt8](repeating: 0, count: available)
            let read = bytes.withUnsafeMutableBytes { $0.baseAddress.map { self.read(at: offset, into: $0, count: available) } ?? 0 }
            return Array(bytes.prefix(read))
        }
        guard descriptor >= 0 else {
            guard offset < memory.count else { return [] }
            return Array(memory[Int(offset)..<Swift.min(memory.count, Int(offset) + count)])
        }
        var bytes = [UInt8](repeating: 0, count: count)
        let read = bytes.withUnsafeMutableBytes { pread(descriptor, $0.baseAddress, count, off_t(offset)) }
        return Array(bytes.prefix(Swift.max(0, read)))
    }

    /// Reads into `buffer` from `offset`: how many it read.
    func read(at offset: Int64, into buffer: UnsafeMutableRawPointer, count: Int) -> Int {
        guard count > 0, offset >= 0 else { return 0 }
        if let callbacks {
            var read: UInt32 = 0
            let status = callbacks.read(callbacks.clientData, offset, UInt32(clamping: count), buffer, &read)
            return status == 0 ? Swift.min(Int(read), count) : 0
        }
        guard descriptor >= 0 else {
            guard offset < memory.count else { return 0 }
            let available = Swift.min(count, memory.count - Int(offset))
            memory.withUnsafeBytes { buffer.copyMemory(from: $0.baseAddress! + Int(offset), byteCount: available) }
            return available
        }
        return Swift.max(0, pread(descriptor, buffer, count, off_t(offset)))
    }

    @discardableResult
    func write(_ bytes: UnsafeRawBufferPointer, at offset: Int64) -> Bool {
        if let callbacks {
            guard let base = bytes.baseAddress, !bytes.isEmpty else { return true }
            var written: UInt32 = 0
            return callbacks.write?(callbacks.clientData, offset, UInt32(clamping: bytes.count), base, &written) == 0
                && Int(written) == bytes.count
        }
        guard descriptor >= 0, let base = bytes.baseAddress else { return bytes.isEmpty }
        return pwrite(descriptor, base, bytes.count, off_t(offset)) == bytes.count
    }

    @discardableResult
    func write(_ bytes: [UInt8], at offset: Int64) -> Bool {
        bytes.withUnsafeBytes { write($0, at: offset) }
    }

    /// Moves `count` bytes, which may overlap where they go.
    func move(from start: Int64, to end: Int64, count: Int64) -> Bool {
        let step: Int64 = 1 << 20
        var moved: Int64 = 0
        while moved < count {
            let length = Swift.min(step, count - moved)
            // Up from their end, and down from their start.
            let at = end > start ? count - moved - length : moved
            let bytes = read(at: start + at, count: Int(length))
            guard bytes.count == length, write(bytes, at: end + at) else { return false }
            moved += length
        }
        return true
    }

    func truncate(to size: Int64) -> Bool {
        if let callbacks {
            guard let resize = callbacks.setSize else { return self.size == size }
            return resize(callbacks.clientData, size) == 0
        }
        return descriptor >= 0 && ftruncate(descriptor, off_t(size)) == 0
    }
}

// MARK: - Linear PCM

extension AudioStreamBasicDescription {

    /// Linear PCM of `bits` in containers of `bytes`, interleaved.
    static func linearPCM(rate: Double, channels: UInt32, bits: UInt32, bytes: UInt32? = nil, float: Bool = false,
                          signed: Bool = true, bigEndian: Bool = false) -> AudioStreamBasicDescription {
        let container = bytes ?? (bits + 7) / 8
        var flags: AudioFormatFlags = float ? kAudioFormatFlagIsFloat : signed ? kAudioFormatFlagIsSignedInteger : 0
        if bigEndian { flags |= kAudioFormatFlagIsBigEndian }
        if container * 8 == bits { flags |= kAudioFormatFlagIsPacked } else { flags |= kAudioFormatFlagIsAlignedHigh }
        return AudioStreamBasicDescription(
            mSampleRate: rate, mFormatID: kAudioFormatLinearPCM, mFormatFlags: flags, mBytesPerPacket: container * channels,
            mFramesPerPacket: 1, mBytesPerFrame: container * channels, mChannelsPerFrame: channels, mBitsPerChannel: bits, mReserved: 0
        )
    }

    var isLinearPCM: Bool { mFormatID == kAudioFormatLinearPCM }

    var isFloat: Bool { mFormatFlags & kAudioFormatFlagIsFloat != 0 }

    var isBigEndian: Bool { mFormatFlags & kAudioFormatFlagIsBigEndian != 0 }

    var isSignedInteger: Bool { mFormatFlags & kAudioFormatFlagIsSignedInteger != 0 }

    var isNonInterleaved: Bool { mFormatFlags & kAudioFormatFlagIsNonInterleaved != 0 }

    /// Bytes each sample takes.
    var sampleBytes: UInt32 { mChannelsPerFrame > 0 ? mBytesPerFrame / mChannelsPerFrame : 0 }
}

// MARK: - WAVE

enum WAVEFile {

    private static let pcmTag: UInt16 = 1, floatTag: UInt16 = 3, extensibleTag: UInt16 = 0xFFFE

    /// Whether a WAVE file holds this: integers little-endian, of 8 bits
    /// unsigned and more signed, or floats.
    static func holds(_ format: AudioStreamBasicDescription) -> Bool {
        guard format.isLinearPCM, !format.isBigEndian, !format.isNonInterleaved else { return false }
        if format.isFloat { return format.mBitsPerChannel == 32 || format.mBitsPerChannel == 64 }
        return format.mBitsPerChannel <= 8 ? !format.isSignedInteger : format.isSignedInteger
    }

    static func read(_ storage: AudioFileStorage) -> AudioFileLayout? {
        let header = storage.read(at: 0, count: 12)
        guard header.count == 12, header.big(UInt32.self, at: 0) == fourCharacterCode("RIFF"),
              header.big(UInt32.self, at: 8) == fourCharacterCode("WAVE") else { return nil }
        let size = storage.size
        var offset: Int64 = 12
        var format: AudioStreamBasicDescription?
        var found: AudioFileLayout?
        var chunks: [AudioFileChunk] = []
        while offset + 8 <= size {
            let chunk = storage.read(at: offset, count: 8)
            guard let type = chunk.big(UInt32.self, at: 0), let length = chunk.little(UInt32.self, at: 4) else { break }
            switch type {
            case fourCharacterCode("fmt "):
                format = Self.format(storage.read(at: offset + 8, count: Int(min(length, 64))))
            case fourCharacterCode("FLLR"):
                break
            case fourCharacterCode("data") where found == nil:
                guard var layout = format.map({ AudioFileLayout(format: $0) }) else { return nil }
                layout.dataOffset = offset + 8
                layout.byteCount = min(Int64(length), size - layout.dataOffset)
                if layout.format.mBytesPerPacket > 0 { layout.byteCount -= layout.byteCount % Int64(layout.format.mBytesPerPacket) }
                found = layout
            default:
                if let chunk = AudioFileChunk(id: type, offset: offset + 8, size: Int64(length), fileSize: size) { chunks.append(chunk) }
            }
            offset += 8 + Int64(length) + Int64(length & 1)
        }
        found?.chunks = chunks
        return found
    }

    private static func format(_ bytes: [UInt8]) -> AudioStreamBasicDescription? {
        guard var tag = bytes.little(UInt16.self, at: 0), let channels = bytes.little(UInt16.self, at: 2),
              let rate = bytes.little(UInt32.self, at: 4), let block = bytes.little(UInt16.self, at: 12),
              var bits = bytes.little(UInt16.self, at: 14), channels > 0 else { return nil }
        if tag == extensibleTag {
            guard let valid = bytes.little(UInt16.self, at: 18), let sub = bytes.little(UInt16.self, at: 24) else { return nil }
            tag = sub
            if valid > 0 { bits = valid }
        }
        guard tag == pcmTag || tag == floatTag else { return nil }
        let container = UInt32(block) / UInt32(channels)
        return .linearPCM(rate: Double(rate), channels: UInt32(channels), bits: UInt32(bits), bytes: container,
                          float: tag == floatTag, signed: bits > 8)
    }

    /// The header, its audio `byteCount` long, at `audioDataAlignment`
    /// unless `aligned` is false.
    static func header(_ layout: AudioFileLayout, aligned: Bool) -> [UInt8] {
        let format = layout.format
        let channels = format.mChannelsPerFrame, container = format.sampleBytes
        let extensible = channels > 2 || container * 8 != format.mBitsPerChannel
        let tag = format.isFloat ? floatTag : pcmTag
        var fmt = ByteWriter()
        fmt.little(extensible ? extensibleTag : tag)
        fmt.little(UInt16(channels))
        fmt.little(UInt32(format.mSampleRate.rounded()))
        fmt.little(UInt32(format.mSampleRate.rounded()) * format.mBytesPerFrame)
        fmt.little(UInt16(format.mBytesPerFrame))
        fmt.little(UInt16(container * 8))
        if extensible {
            fmt.little(UInt16(22))
            fmt.little(UInt16(format.mBitsPerChannel))
            fmt.little(UInt32(channelMask(channels)))
            // The subformat's GUID: its tag, then the rest of the base.
            fmt.little(UInt16(tag))
            fmt.append([0x00, 0x00, 0x00, 0x00, 0x10, 0x00, 0x80, 0x00, 0x00, 0xAA, 0x00, 0x38, 0x9B, 0x71])
        } else if tag == floatTag {
            fmt.little(UInt16(0))
        }
        var header = ByteWriter()
        header.code(fourCharacterCode("RIFF"))
        header.little(UInt32(0))
        header.code(fourCharacterCode("WAVE"))
        header.code(fourCharacterCode("fmt "))
        header.little(UInt32(fmt.bytes.count))
        header.append(fmt.bytes)
        for chunk in layout.chunks {
            let bytes = chunk.bytes ?? []
            header.code(chunk.id)
            header.little(UInt32(bytes.count))
            header.append(bytes)
            header.zeros(bytes.count & 1)
        }
        if let filler = layout.filler(after: header.bytes.count, header: 8, last: 8, aligned: aligned) {
            header.code(fourCharacterCode("FLLR"))
            header.little(UInt32(filler))
            header.zeros(filler)
        }
        header.code(fourCharacterCode("data"))
        header.little(UInt32(clamping: layout.byteCount))
        let pad = layout.byteCount & 1
        let riff = UInt32(clamping: Int64(header.bytes.count) - 8 + layout.byteCount + pad)
        header.bytes.replaceSubrange(4..<8, with: withUnsafeBytes(of: riff.littleEndian) { Array($0) })
        return header.bytes
    }

    private static func channelMask(_ channels: UInt32) -> UInt32 {
        switch channels {
        case 1: 0x4
        case 2: 0x3
        case 6: 0x3F
        case 8: 0x63F
        default: channels >= 32 ? 0xFFFF_FFFF : (1 << channels) - 1
        }
    }
}

// MARK: - AIFF

enum AIFFFile {

    /// Whether an AIFF file holds this: big-endian integers, signed; an
    /// AIFC, those or big-endian floats.
    static func holds(_ format: AudioStreamBasicDescription, compressed: Bool) -> Bool {
        guard format.isLinearPCM, format.isBigEndian || format.mBitsPerChannel <= 8, !format.isNonInterleaved else { return false }
        if format.isFloat { return compressed && (format.mBitsPerChannel == 32 || format.mBitsPerChannel == 64) }
        return format.isSignedInteger
    }

    /// What an AIFC of `compression` holds, or an AIFF, which has none, in
    /// its common chunk's channels, bits and rate: as Apple's, but for
    /// 'sowt' of other than 16 bits, which Apple's takes for 16. One of a
    /// kind it doesn't know has packets of no size.
    private static func format(_ compression: UInt32, rate: Double, channels: UInt32, bits: UInt32) -> AudioStreamBasicDescription {
        func linear(_ bits: UInt32, float: Bool = false, signed: Bool = true, bigEndian: Bool = true) -> AudioStreamBasicDescription {
            .linearPCM(rate: rate, channels: channels, bits: bits, float: float, signed: signed, bigEndian: bigEndian)
        }
        func coded(bytes: UInt32, frames: UInt32, bits: UInt32) -> AudioStreamBasicDescription {
            AudioStreamBasicDescription(
                mSampleRate: rate, mFormatID: compression, mFormatFlags: 0, mBytesPerPacket: bytes * channels, mFramesPerPacket: frames,
                mBytesPerFrame: frames == 1 ? bytes * channels : 0, mChannelsPerFrame: channels, mBitsPerChannel: bits, mReserved: 0
            )
        }
        switch compression {
        case fourCharacterCode("NONE"), fourCharacterCode("twos"): return linear(bits)
        case fourCharacterCode("sowt"): return linear(bits, bigEndian: false)
        case fourCharacterCode("raw "): return linear(bits, signed: bits > 8)
        case fourCharacterCode("in24"): return linear(24)
        case fourCharacterCode("in32"): return linear(32)
        case fourCharacterCode("23ni"): return linear(32, bigEndian: false)
        case fourCharacterCode("fl32"), fourCharacterCode("FL32"): return linear(32, float: true)
        case fourCharacterCode("fl64"), fourCharacterCode("FL64"): return linear(64, float: true)
        case kAudioFormatALaw, kAudioFormatULaw: return coded(bytes: 1, frames: 1, bits: 8)
        case kAudioFormatAppleIMA4: return coded(bytes: 34, frames: 64, bits: 0)
        default: return coded(bytes: 0, frames: 0, bits: 0)
        }
    }

    /// Whether it can be written in place, as Apple's: not if its samples
    /// are little-endian.
    static func isWritable(_ format: AudioStreamBasicDescription) -> Bool {
        !format.isLinearPCM || format.isBigEndian || format.mBitsPerChannel <= 8
    }

    /// The file's layout, its chunks in any order.
    static func read(_ storage: AudioFileStorage) -> (AudioFileTypeID, AudioFileLayout)? {
        let header = storage.read(at: 0, count: 12)
        guard header.count == 12, header.big(UInt32.self, at: 0) == fourCharacterCode("FORM"),
              let kind = header.big(UInt32.self, at: 8), kind == kAudioFileAIFFType || kind == kAudioFileAIFCType else { return nil }
        let size = storage.size
        var offset: Int64 = 12
        var format: AudioStreamBasicDescription?
        var common: AudioFileLayout.AIFCCommon?
        var sound: (start: Int64, count: Int64)?
        var chunks: [AudioFileChunk] = []
        while offset + 8 <= size {
            let chunk = storage.read(at: offset, count: 8)
            guard let type = chunk.big(UInt32.self, at: 0), let length = chunk.big(UInt32.self, at: 4) else { break }
            switch type {
            case fourCharacterCode("COMM"):
                // With the longest name there is, and the compression type
                // even if the chunk's said to end before it, as some are:
                // Apple's reads it all the same.
                let comm = storage.read(at: offset + 8, count: Int(min(max(length, 22), 278)))
                guard let channels = comm.big(UInt16.self, at: 0), let bits = comm.big(UInt16.self, at: 6), comm.count >= 18,
                      channels > 0 else { return nil }
                let compression = kind == kAudioFileAIFCType ? comm.big(UInt32.self, at: 18) ?? 0 : fourCharacterCode("NONE")
                format = Self.format(compression, rate: extended(Array(comm[8..<18])), channels: UInt32(channels), bits: UInt32(bits))
                if kind == kAudioFileAIFCType {
                    // Without a name, it's written with an empty one.
                    common = AudioFileLayout.AIFCCommon(bits: bits, compression: Array(comm[18...]) + (length < 22 ? [0, 0] : []))
                }
            case fourCharacterCode("FLLR"), fourCharacterCode("FVER"):
                break
            case fourCharacterCode("SSND") where sound == nil:
                let start = Int64(storage.read(at: offset + 8, count: 4).big(UInt32.self, at: 0) ?? 0)
                sound = (offset + 16 + start, Int64(length) - 8 - start)
            default:
                if let chunk = AudioFileChunk(id: type, offset: offset + 8, size: Int64(length), fileSize: size) { chunks.append(chunk) }
            }
            offset += 8 + Int64(length) + Int64(length & 1)
        }
        guard let format else { return nil }
        var layout = AudioFileLayout(format: format)
        layout.chunks = chunks
        layout.aifcCommon = common
        // One of no sound needn't have a chunk for it.
        guard let sound else {
            layout.hasNoSound = true
            return (kind, layout)
        }
        layout.dataOffset = sound.start
        // As the sound's chunk says: the common chunk's count of frames may
        // be wrong, and Apple's doesn't go by it.
        let count = max(0, min(sound.count, size - sound.start))
        layout.byteCount = format.mBytesPerPacket > 0 ? count / Int64(format.mBytesPerPacket) * Int64(format.mBytesPerPacket) : count
        return (kind, layout)
    }

    static func header(_ layout: AudioFileLayout, compressed: Bool, aligned: Bool) -> [UInt8] {
        let format = layout.format
        var comm = ByteWriter()
        comm.big(UInt16(format.mChannelsPerFrame))
        comm.big(UInt32(clamping: layout.byteCount / Int64(max(1, format.mBytesPerPacket))))
        comm.big(layout.aifcCommon?.bits ?? UInt16(format.mBitsPerChannel))
        comm.append(extended(format.mSampleRate))
        if compressed, let common = layout.aifcCommon {
            comm.append(common.compression)
            comm.zeros(common.compression.count & 1)
        } else if compressed {
            let (code, name): (UInt32, String) = !format.isFloat ? (fourCharacterCode("NONE"), "not compressed")
                : format.mBitsPerChannel == 64 ? (fourCharacterCode("fl64"), "64-bit floating point") : (fourCharacterCode("fl32"), "32-bit floating point")
            comm.code(code)
            // A Pascal string, padded to an even length.
            comm.append([UInt8(name.utf8.count)] + Array(name.utf8))
            if (name.utf8.count + 1) & 1 != 0 { comm.zeros(1) }
        }
        var header = ByteWriter()
        header.code(fourCharacterCode("FORM"))
        header.big(UInt32(0))
        header.code(compressed ? kAudioFileAIFCType : kAudioFileAIFFType)
        if compressed {
            header.code(fourCharacterCode("FVER"))
            header.big(UInt32(4))
            header.big(UInt32(0xA280_5140))
        }
        header.code(fourCharacterCode("COMM"))
        header.big(UInt32(comm.bytes.count))
        header.append(comm.bytes)
        for chunk in layout.chunks {
            let bytes = chunk.bytes ?? []
            header.code(chunk.id)
            header.big(UInt32(bytes.count))
            header.append(bytes)
            header.zeros(bytes.count & 1)
        }
        if let filler = layout.filler(after: header.bytes.count, header: 8, last: 16, aligned: aligned) {
            header.code(fourCharacterCode("FLLR"))
            header.big(UInt32(filler))
            header.zeros(filler)
        }
        header.code(fourCharacterCode("SSND"))
        header.big(UInt32(clamping: 8 + layout.byteCount))
        header.big(UInt32(0))
        header.big(UInt32(0))
        let form = UInt32(clamping: Int64(header.bytes.count) - 8 + layout.byteCount + (layout.byteCount & 1))
        header.bytes.replaceSubrange(4..<8, with: withUnsafeBytes(of: form.bigEndian) { Array($0) })
        return header.bytes
    }

    /// An 80-bit extended float's value.
    static func extended(_ bytes: [UInt8]) -> Double {
        guard bytes.count >= 10, let exponent = bytes.big(UInt16.self, at: 0), let mantissa = bytes.big(UInt64.self, at: 2) else { return 0 }
        let value = Double(mantissa) * pow(2, Double(Int(exponent & 0x7FFF) - 16383 - 63))
        return exponent & 0x8000 != 0 ? -value : value
    }

    static func extended(_ value: Double) -> [UInt8] {
        var writer = ByteWriter()
        guard value > 0 else {
            writer.zeros(10)
            return writer.bytes
        }
        let exponent = Int(floor(log2(value)))
        writer.big(UInt16(exponent + 16383))
        writer.big(UInt64(value * pow(2, Double(63 - exponent))))
        return writer.bytes
    }
}

// MARK: - CAF

enum CAFFile {

    private static let floatFlag: UInt32 = 1, littleEndianFlag: UInt32 = 2

    static func read(_ storage: AudioFileStorage) -> AudioFileLayout? {
        let header = storage.read(at: 0, count: 8)
        guard header.count == 8, header.big(UInt32.self, at: 0) == kAudioFileCAFType else { return nil }
        let size = storage.size
        var offset: Int64 = 8
        var layout: AudioFileLayout?
        var table: [UInt8]?
        var chunks: [AudioFileChunk] = []
        var found = false
        while offset + 12 <= size {
            let chunk = storage.read(at: offset, count: 12)
            guard let type = chunk.big(UInt32.self, at: 0), var length = chunk.big(Int64.self, at: 4) else { break }
            if length < 0 { length = size - offset - 12 }
            // A chunk of a corrupt file may say it's of any size.
            length = min(length, Int64.max / 2)
            switch type {
            case fourCharacterCode("desc"):
                let desc = storage.read(at: offset + 12, count: 32)
                guard let rate = desc.big(UInt64.self, at: 0), let id = desc.big(UInt32.self, at: 8), var flags = desc.big(UInt32.self, at: 12),
                      let bpp = desc.big(UInt32.self, at: 16), let fpp = desc.big(UInt32.self, at: 20),
                      let channels = desc.big(UInt32.self, at: 24), let bits = desc.big(UInt32.self, at: 28) else { return nil }
                if id == kAudioFormatLinearPCM {
                    // CAF's flags: float, and little-endian.
                    let caf = flags
                    flags = (caf & floatFlag != 0 ? kAudioFormatFlagIsFloat : kAudioFormatFlagIsSignedInteger)
                        | (caf & littleEndianFlag != 0 ? 0 : kAudioFormatFlagIsBigEndian)
                    if channels > 0, UInt64(bits) == UInt64(bpp / channels) * 8 { flags |= kAudioFormatFlagIsPacked } else { flags |= kAudioFormatFlagIsAlignedHigh }
                    if bits <= 8, caf & floatFlag == 0 { flags |= kAudioFormatFlagIsSignedInteger }
                }
                layout = AudioFileLayout(format: AudioStreamBasicDescription(
                    mSampleRate: Double(bitPattern: rate), mFormatID: id, mFormatFlags: flags, mBytesPerPacket: bpp,
                    mFramesPerPacket: fpp, mBytesPerFrame: id == kAudioFormatLinearPCM ? bpp : 0, mChannelsPerFrame: channels,
                    mBitsPerChannel: bits, mReserved: 0
                ))
            case fourCharacterCode("kuki"):
                layout?.cookie = storage.read(at: offset + 12, count: Int(min(length, size - offset - 12)))
            case fourCharacterCode("pakt"):
                table = storage.read(at: offset + 12, count: Int(min(length, size - offset - 12)))
            case fourCharacterCode("data"):
                layout?.dataOffset = offset + 16
                layout?.byteCount = max(0, length - 4)
                found = true
            case fourCharacterCode("free"):
                break
            default:
                if let chunk = AudioFileChunk(id: type, offset: offset + 12, size: length, fileSize: size) { chunks.append(chunk) }
            }
            offset += 12 + length
        }
        guard var layout, found else { return nil }
        layout.chunks = chunks
        if layout.isConstantBitRate {
            layout.byteCount -= layout.byteCount % Int64(layout.format.mBytesPerPacket)
        }
        if let table {
            guard readPacketTable(table, into: &layout) else { return nil }
        }
        return layout
    }

    /// A packet table: the packets, the frames of sound, the priming and
    /// remainder, then each packet's size and frames, as they vary.
    private static func readPacketTable(_ table: [UInt8], into layout: inout AudioFileLayout) -> Bool {
        guard let count = table.big(Int64.self, at: 0), let valid = table.big(Int64.self, at: 8),
              let priming = table.big(Int32.self, at: 16), let remainder = table.big(Int32.self, at: 20) else { return false }
        layout.validFrames = valid
        layout.priming = priming
        layout.remainder = remainder
        guard !layout.isConstantBitRate || layout.format.mFramesPerPacket == 0 else { return true }
        var reader = 24
        func number() -> UInt64? {
            var value: UInt64 = 0
            while reader < table.count {
                let byte = table[reader]
                reader += 1
                value = value << 7 | UInt64(byte & 0x7F)
                if byte & 0x80 == 0 { return value }
            }
            return nil
        }
        var offset: Int64 = 0
        var packets: [AudioFilePacket] = []
        // Each packet that varies takes a byte or more.
        guard count >= 0, count <= Int64(table.count) else { return false }
        packets.reserveCapacity(Int(count))
        for _ in 0..<count {
            let size = layout.isConstantBitRate ? UInt64(layout.format.mBytesPerPacket) : number()
            let frames = layout.format.mFramesPerPacket > 0 ? UInt64(layout.format.mFramesPerPacket) : number()
            guard let size = size.flatMap(UInt32.init(exactly:)), let frames = frames.flatMap(UInt32.init(exactly:)) else { return false }
            packets.append(AudioFilePacket(offset: offset, size: size, frames: frames))
            offset += Int64(size)
        }
        layout.packets = packets
        return true
    }

    /// The header, its cookie and its audio's chunk, the audio at
    /// `audioDataAlignment` where they fit before it.
    static func header(_ layout: AudioFileLayout, aligned: Bool) -> [UInt8] {
        let format = layout.format
        var header = ByteWriter()
        header.code(kAudioFileCAFType)
        header.big(UInt16(1))
        header.big(UInt16(0))
        header.code(fourCharacterCode("desc"))
        header.big(Int64(32))
        header.big(format.mSampleRate.bitPattern)
        header.code(format.mFormatID)
        if format.isLinearPCM {
            header.big((format.isFloat ? floatFlag : 0) | (format.isBigEndian ? 0 : littleEndianFlag))
        } else {
            header.big(format.mFormatFlags)
        }
        header.big(format.mBytesPerPacket)
        header.big(format.mFramesPerPacket)
        header.big(format.mChannelsPerFrame)
        header.big(format.mBitsPerChannel)
        if !layout.cookie.isEmpty {
            header.code(fourCharacterCode("kuki"))
            header.big(Int64(layout.cookie.count))
            header.append(layout.cookie)
        }
        for chunk in layout.chunks {
            let bytes = chunk.bytes ?? []
            header.code(chunk.id)
            header.big(Int64(bytes.count))
            header.append(bytes)
        }
        if let filler = layout.filler(after: header.bytes.count, header: 12, last: 16, aligned: aligned) {
            header.code(fourCharacterCode("free"))
            header.big(Int64(filler))
            header.zeros(filler)
        }
        header.code(fourCharacterCode("data"))
        header.big(Int64(4 + layout.byteCount))
        header.big(UInt32(0))
        return header.bytes
    }

    /// The packet table, for a file whose packets vary, or that has
    /// priming.
    static func packetTable(_ layout: AudioFileLayout) -> [UInt8] {
        var table = ByteWriter()
        table.code(fourCharacterCode("pakt"))
        var body = ByteWriter()
        body.big(layout.packetCount)
        body.big(layout.soundFrames)
        body.big(layout.priming)
        body.big(layout.remainder)
        func number(_ value: UInt64) {
            var groups: [UInt8] = [UInt8(value & 0x7F)]
            var rest = value >> 7
            while rest > 0 {
                groups.insert(UInt8(rest & 0x7F) | 0x80, at: 0)
                rest >>= 7
            }
            body.append(groups)
        }
        if !layout.isConstantBitRate || layout.format.mFramesPerPacket == 0 {
            for packet in layout.packets {
                if !layout.isConstantBitRate { number(UInt64(packet.size)) }
                if layout.format.mFramesPerPacket == 0 { number(UInt64(packet.frames)) }
            }
        }
        table.big(Int64(body.bytes.count))
        table.append(body.bytes)
        return table.bytes
    }
}
