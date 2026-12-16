import CoreAudioTypes
import Foundation

// Audio that a sample buffer has, as lists of buffers, and where its packets
// are.

extension CMSampleBuffer {

    /// Where each packet of coded audio is, from what was said, or from its
    /// sizes; none for linear PCM.
    var packets: [AudioStreamPacketDescription] {
        let contents = contents
        guard let description = contents.format?.audioStreamBasicDescription, description.mFormatID != kAudioFormatLinearPCM else { return [] }
        if let packets = contents.packets { return packets }
        guard !contents.sizes.isEmpty else { return [] }
        var offset = 0
        return (0..<max(contents.count, 0)).map {
            let size = contents.size(at: $0)
            defer { offset += size }
            return AudioStreamPacketDescription(mStartOffset: Int64(offset), mVariableFramesInPacket: 0, mDataByteSize: UInt32(size))
        }
    }

    /// The buffers its audio is in: one, or one for each channel where they
    /// aren't interleaved.
    fileprivate func audioBufferCount() throws -> (buffers: Int, channels: UInt32) {
        guard let description = format?.audioStreamBasicDescription else { throw osStatusError(kCMFormatDescriptionError_InvalidParameter) }
        let isPlanar =
            description.mFormatID == kAudioFormatLinearPCM && description.mFormatFlags & kAudioFormatFlagIsNonInterleaved != 0
        return isPlanar ? (max(Int(description.mChannelsPerFrame), 1), 1) : (1, description.mChannelsPerFrame)
    }

    /// The bytes as a list of buffers into a block buffer that keeps them:
    /// its own, if those of a channel are together and aligned as asked.
    fileprivate func fill(
        _ list: UnsafeMutableAudioBufferListPointer, channels: UInt32, allocator: CFAllocator?, flags: Flags
    ) throws -> CMBlockBuffer {
        guard isReady, var block = data else { throw Error.bufferNotReady }
        let size = block.byteCount / list.count
        func isFit(_ block: CMBlockBuffer) -> Bool {
            size == 0
                || list.indices.allSatisfy { index in
                    guard let place = block.pointer(at: index * size) ?? nil, place.length >= size else { return false }
                    return !flags.contains(.audioBufferListAssure16ByteAlignment) || UInt(bitPattern: place.pointer) % 16 == 0
                }
        }
        if !isFit(block) {
            // A copy with each channel's bytes from an aligned place.
            let stride = flags.contains(.audioBufferListAssure16ByteAlignment) ? (size + 15) & ~15 : size
            let copy = try CMBlockBuffer(length: stride * list.count, allocator: allocator, flags: .assureMemoryNow)
            for index in list.indices {
                try CoreMedia.check(
                    CMBlockBufferCopyDataBytes(
                        block, atOffset: index * size, dataLength: size, destination: copy.pointer(at: index * stride)!!.pointer))
            }
            for index in list.indices {
                list[index] = AudioBuffer(
                    mNumberChannels: channels, mDataByteSize: UInt32(size), mData: copy.pointer(at: index * stride)!!.pointer)
            }
            block = copy
        } else {
            for index in list.indices {
                list[index] = AudioBuffer(
                    mNumberChannels: channels, mDataByteSize: UInt32(size), mData: (block.pointer(at: index * size) ?? nil)?.pointer)
            }
        }
        return block
    }
}

// MARK: - Functions

/// Copies frames of linear PCM to a list whose buffers have exactly their
/// size.
public func CMSampleBufferCopyPCMDataIntoAudioBufferList(
    _ sbuf: CMSampleBuffer, at frameOffset: Int32, frameCount numFrames: Int32, into bufferList: UnsafeMutablePointer<AudioBufferList>
) -> OSStatus {
    let contents = sbuf.contents
    guard sbuf.isValid else { return kCMSampleBufferError_Invalidated }
    guard let description = contents.format?.audioStreamBasicDescription, description.mFormatID == kAudioFormatLinearPCM else {
        return kCMSampleBufferError_InvalidMediaTypeForOperation
    }
    guard frameOffset >= 0, numFrames >= 0, Int(frameOffset) + Int(numFrames) <= contents.count else {
        return kCMSampleBufferError_SampleIndexOutOfRange
    }
    let list = UnsafeMutableAudioBufferListPointer(bufferList)
    let frameSize = Int(description.mBytesPerFrame)
    let size = Int(numFrames) * frameSize
    let bufferCount = (try? sbuf.audioBufferCount().buffers) ?? 1
    guard sbuf.isReady, let data = contents.data else { return kCMSampleBufferError_BufferNotReady }
    guard size > 0 else { return kCMSampleBufferError_RequiredParameterMissing }
    // Other lists than the format's get nothing.
    guard list.count == bufferCount else { return noErr }
    guard list.allSatisfy({ Int($0.mDataByteSize) == size }) else { return kCMSampleBufferError_RequiredParameterMissing }
    for (index, buffer) in list.enumerated() {
        guard let destination = buffer.mData else { return kCMSampleBufferError_RequiredParameterMissing }
        let status = CMBlockBufferCopyDataBytes(
            data, atOffset: (index * contents.count + Int(frameOffset)) * frameSize, dataLength: size, destination: destination)
        guard status == noErr else { return status }
    }
    return noErr
}

/// Copies a list's bytes to a block buffer for the sample buffer's samples,
/// which have to be as many, and makes it ready.
public func CMSampleBufferSetDataBufferFromAudioBufferList(
    _ sbuf: CMSampleBuffer, blockBufferAllocator blockBufferStructureAllocator: CFAllocator?,
    blockBufferMemoryAllocator blockBufferBlockAllocator: CFAllocator?, flags: UInt32, bufferList: UnsafePointer<AudioBufferList>
) -> OSStatus {
    let contents = sbuf.contents
    guard sbuf.isValid else { return kCMSampleBufferError_Invalidated }
    guard contents.data == nil, contents.image == nil else { return kCMSampleBufferError_AlreadyHasDataBuffer }
    guard let description = contents.format?.audioStreamBasicDescription else { return kCMSampleBufferError_InvalidMediaTypeForOperation }
    let list = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: bufferList))
    let size: Int
    if description.mFormatID == kAudioFormatLinearPCM {
        size = max(contents.count, 0) * Int(description.mBytesPerFrame)
        guard list.count == (try? sbuf.audioBufferCount().buffers) else { return kCMSampleBufferError_RequiredParameterMissing }
    } else {
        size = sbuf.totalSize
    }
    guard size > 0, list.allSatisfy({ Int($0.mDataByteSize) == size && $0.mData != nil }) else {
        return kCMSampleBufferError_RequiredParameterMissing
    }
    return status {
        let block = try CMBlockBuffer(length: size * list.count, allocator: blockBufferBlockAllocator, flags: .assureMemoryNow)
        for (index, buffer) in list.enumerated() {
            try check(
                CMBlockBufferReplaceDataBytes(
                    with: buffer.mData!, blockBuffer: block, offsetIntoDestination: index * size, dataLength: size))
        }
        try check(sbuf.attach(data: block))
        _ = sbuf.setReady()
    }
}

/// Fills a list with where the audio is, in a block buffer that keeps it
/// there.
public func CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
    _ sbuf: CMSampleBuffer, bufferListSizeNeededOut: UnsafeMutablePointer<Int>?, bufferListOut: UnsafeMutablePointer<AudioBufferList>?,
    bufferListSize: Int, blockBufferAllocator blockBufferStructureAllocator: CFAllocator?,
    blockBufferMemoryAllocator blockBufferBlockAllocator: CFAllocator?, flags: UInt32,
    blockBufferOut: UnsafeMutablePointer<CMBlockBuffer?>?
) -> OSStatus {
    guard sbuf.isValid else { return kCMSampleBufferError_Invalidated }
    return status {
        let (buffers, channels) = try sbuf.audioBufferCount()
        let size = AudioBufferList.sizeInBytes(maximumBuffers: buffers)
        bufferListSizeNeededOut?.pointee = size
        guard let bufferListOut else { return }
        guard bufferListSize >= size else { throw CMSampleBuffer.Error.arrayTooSmall }
        bufferListOut.pointee.mNumberBuffers = UInt32(buffers)
        let block = try sbuf.fill(
            UnsafeMutableAudioBufferListPointer(bufferListOut), channels: channels, allocator: blockBufferBlockAllocator,
            flags: CMSampleBuffer.Flags(rawValue: flags))
        blockBufferOut?.pointee = block
    }
}

/// Copies where each packet is; none for linear PCM.
public func CMSampleBufferGetAudioStreamPacketDescriptions(
    _ sbuf: CMSampleBuffer, allocatedSize packetDescriptionsSize: Int,
    packetDescriptionsOut: UnsafeMutablePointer<AudioStreamPacketDescription>?, packetDescriptionsSizeNeededOut: UnsafeMutablePointer<Int>?
) -> OSStatus {
    guard sbuf.isValid else { return kCMSampleBufferError_Invalidated }
    let packets = sbuf.packets
    let size = packets.count * MemoryLayout<AudioStreamPacketDescription>.stride
    packetDescriptionsSizeNeededOut?.pointee = size
    guard let packetDescriptionsOut else { return noErr }
    guard packetDescriptionsSize >= size else { return kCMSampleBufferError_ArrayTooSmall }
    for (index, packet) in packets.enumerated() { packetDescriptionsOut[index] = packet }
    return noErr
}

/// Where each packet is, in memory that's there as long as the sample
/// buffer is.
public func CMSampleBufferGetAudioStreamPacketDescriptionsPtr(
    _ sbuf: CMSampleBuffer, packetDescriptionsPointerOut: UnsafeMutablePointer<UnsafePointer<AudioStreamPacketDescription>?>?,
    sizeOut packetDescriptionsSizeOut: UnsafeMutablePointer<Int>?
) -> OSStatus {
    guard sbuf.isValid else { return kCMSampleBufferError_Invalidated }
    let packets = sbuf.packets
    packetDescriptionsPointerOut?.pointee = packets.isEmpty ? nil : sbuf.kept(packets).baseAddress
    packetDescriptionsSizeOut?.pointee = packets.count * MemoryLayout<AudioStreamPacketDescription>.stride
    return noErr
}

// MARK: - Swift

extension CMSampleBuffer {

    public struct Flags: OptionSet, Sendable {

        public let rawValue: UInt32

        public init(rawValue: UInt32) {
            self.rawValue = rawValue
        }

        public static let audioBufferListAssure16ByteAlignment = Flags(rawValue: kCMSampleBufferFlag_AudioBufferList_Assure16ByteAlignment)
    }

    /// Copies a list's bytes, which become the samples' and make the buffer
    /// ready.
    public func setDataBuffer(
        fromAudioBufferList bufferList: UnsafePointer<AudioBufferList>, blockBufferMemoryAllocator: CFAllocator? = kCFAllocatorDefault,
        flags: Flags = []
    ) throws {
        try CoreMedia.check(
            CMSampleBufferSetDataBufferFromAudioBufferList(
                self, blockBufferAllocator: nil, blockBufferMemoryAllocator: blockBufferMemoryAllocator, flags: flags.rawValue,
                bufferList: bufferList))
    }

    /// Calls `body` with the audio as a list of buffers, and what keeps
    /// them.
    public func withAudioBufferList<R>(
        blockBufferMemoryAllocator: CFAllocator? = kCFAllocatorDefault, flags: Flags = [],
        body: (UnsafeMutableAudioBufferListPointer, CMBlockBuffer) throws -> R
    ) throws -> R {
        guard isValid else { throw Error.invalidated }
        let (buffers, channels) = try audioBufferCount()
        let list = AudioBufferList.allocate(maximumBuffers: buffers)
        defer { free(list.unsafeMutablePointer) }
        let block = try fill(list, channels: channels, allocator: blockBufferMemoryAllocator, flags: flags)
        return try withExtendedLifetime(block) { try body(list, block) }
    }

    /// Where each packet is; none for linear PCM.
    public func audioStreamPacketDescriptions() throws -> [AudioStreamPacketDescription] {
        guard isValid else { throw Error.invalidated }
        return packets
    }

    public func withUnsafeAudioStreamPacketDescriptions<R>(
        _ body: (UnsafeBufferPointer<AudioStreamPacketDescription>) throws -> R
    ) throws -> R {
        try audioStreamPacketDescriptions().withUnsafeBufferPointer(body)
    }

    /// Copies frames of linear PCM to a list whose buffers have exactly
    /// their size.
    public func copyPCMData(fromRange range: Range<Int>, into bufferList: UnsafeMutablePointer<AudioBufferList>) throws {
        guard let start = Int32(exactly: range.lowerBound), let count = Int32(exactly: range.count) else { throw Error.sampleIndexOutOfRange }
        try CoreMedia.check(CMSampleBufferCopyPCMDataIntoAudioBufferList(self, at: start, frameCount: count, into: bufferList))
    }
}
