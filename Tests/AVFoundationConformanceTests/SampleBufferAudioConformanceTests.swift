import CoreMedia
import Foundation
import Testing

/// Audio in a sample buffer, as lists of buffers and as packets, by Apple's
/// CoreMedia on its platforms and by this package's on Linux.
@Suite struct SampleBufferAudioConformanceTests {

    private func pcm(planar: Bool) throws -> CMFormatDescription {
        let size: UInt32 = planar ? 4 : 8
        let layout = planar ? kAudioFormatFlagIsNonInterleaved : 0
        return try CMFormatDescription(audioStreamBasicDescription: AudioStreamBasicDescription(
            mSampleRate: 48000, mFormatID: kAudioFormatLinearPCM, mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked | layout,
            mBytesPerPacket: size, mFramesPerPacket: 1, mBytesPerFrame: size, mChannelsPerFrame: 2, mBitsPerChannel: 32, mReserved: 0))
    }

    private func aac() throws -> CMFormatDescription {
        try CMFormatDescription(audioStreamBasicDescription: AudioStreamBasicDescription(
            mSampleRate: 44100, mFormatID: kAudioFormatMPEG4AAC, mFormatFlags: 0, mBytesPerPacket: 0, mFramesPerPacket: 1024,
            mBytesPerFrame: 0, mChannelsPerFrame: 2, mBitsPerChannel: 0, mReserved: 0))
    }

    private func bytes(_ count: Int) throws -> CMBlockBuffer {
        let buffer = try CMBlockBuffer(length: count, flags: .assureMemoryNow)
        try Data((0..<count).map { UInt8($0) }).withUnsafeBytes { try buffer.replaceDataBytes(with: $0) }
        return buffer
    }

    /// Ten frames, or packets.
    private func audio(
        _ data: CMBlockBuffer?, _ format: CMFormatDescription, _ count: Int = 10, _ packets: [AudioStreamPacketDescription] = []
    ) throws -> CMSampleBuffer {
        try CMSampleBuffer(
            dataBuffer: data, formatDescription: format, numSamples: count, presentationTimeStamp: .zero, packetDescriptions: packets)
    }

    private func packet(_ offset: Int64, _ size: UInt32) -> AudioStreamPacketDescription {
        AudioStreamPacketDescription(mStartOffset: offset, mVariableFramesInPacket: 0, mDataByteSize: size)
    }

    private func status(_ body: () throws -> Void) -> OSStatus {
        do {
            try body()
            return noErr
        } catch {
            return OSStatus((error as NSError).code)
        }
    }

    /// Calls `body` with a list of buffers of a size, each full of a byte.
    private func withList<R>(_ buffers: Int, channels: UInt32, size: Int, _ body: (UnsafeMutableAudioBufferListPointer) throws -> R) rethrows -> R {
        let list = AudioBufferList.allocate(maximumBuffers: buffers)
        for index in list.indices {
            let memory = UnsafeMutableRawPointer.allocate(byteCount: size, alignment: 16)
            memory.initializeMemory(as: UInt8.self, repeating: UInt8(200 + index), count: size)
            list[index] = AudioBuffer(mNumberChannels: channels, mDataByteSize: UInt32(size), mData: memory)
        }
        defer {
            for buffer in list { buffer.mData?.deallocate() }
            free(list.unsafeMutablePointer)
        }
        return try body(list)
    }

    private func first(_ buffer: AudioBuffer) -> UInt8? { buffer.mData?.load(as: UInt8.self) }

    @Test func itsFramesAreOneAfterAnother() throws {
        let interleaved = try audio(try bytes(80), try pcm(planar: false))
        #expect(try interleaved.sampleSizes() == [8])
        #expect(interleaved.duration == CMTime(value: 10, timescale: 48000))
        // Channels that are apart have no size a frame.
        let planar = try audio(try bytes(80), try pcm(planar: true))
        #expect(planar.totalSampleSize == 0)
        #expect(status { _ = try planar.sampleSizes() } == kCMSampleBufferError_BufferHasNoSampleSizes)
        #expect(status { _ = try audio(try bytes(80), try pcm(planar: true), 0) } == kCMSampleBufferError_InvalidEntryCount)
        #expect(status { _ = try audio(try bytes(80), try aac()) } == kCMSampleBufferError_RequiredParameterMissing)
        let muxed = try CMFormatDescription(mediaType: .muxed, mediaSubType: .init(rawValue: 0x6D70_3173))
        #expect(status { _ = try audio(try bytes(80), muxed) } == kCMSampleBufferError_RequiredParameterMissing)
    }

    @Test func itsListPointsIntoItsData() throws {
        try audio(try bytes(80), try pcm(planar: false)).withAudioBufferList { list, data in
            #expect(list.count == 1 && list[0].mNumberChannels == 2 && list[0].mDataByteSize == 80)
            #expect(first(list[0]) == 0 && data.dataLength == 80)
        }
        let planar = try audio(try bytes(80), try pcm(planar: true))
        try planar.withAudioBufferList(flags: .audioBufferListAssure16ByteAlignment) { list, _ in
            #expect(list.map(\.mDataByteSize) == [40, 40] && list.map(\.mNumberChannels) == [1, 1])
            #expect(list.map { first($0) } == [0, 40])
            #expect(list.allSatisfy { UInt(bitPattern: $0.mData) % 16 == 0 })
        }
        var needed = 0
        #expect(CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
            planar, bufferListSizeNeededOut: &needed, bufferListOut: nil, bufferListSize: 0, blockBufferAllocator: nil,
            blockBufferMemoryAllocator: nil, flags: 0, blockBufferOut: nil) == noErr)
        #expect(needed == 40)
        #expect(status { _ = try audio(nil, try pcm(planar: false)) } == kCMSampleBufferError_RequiredParameterMissing)
        let unready = try CMSampleBuffer(
            dataBuffer: try bytes(80), formatDescription: try pcm(planar: false), numSamples: 10, presentationTimeStamp: .zero,
            packetDescriptions: [], makeDataReadyHandler: { _ in noErr })
        #expect(status { try unready.withAudioBufferList { _, _ in } } == kCMSampleBufferError_BufferNotReady)
    }

    @Test func itsFramesAreCopiedToListsOfTheirSize() throws {
        let planar = try audio(try bytes(80), try pcm(planar: true))
        try withList(2, channels: 1, size: 12) { list in
            try planar.copyPCMData(fromRange: 2..<5, into: list.unsafeMutablePointer)
            #expect(list.map { first($0) } == [8, 48])
            #expect(status { try planar.copyPCMData(fromRange: 2..<4, into: list.unsafeMutablePointer) }
                == kCMSampleBufferError_RequiredParameterMissing)
            #expect(status { try planar.copyPCMData(fromRange: 8..<11, into: list.unsafeMutablePointer) }
                == kCMSampleBufferError_SampleIndexOutOfRange)
        }
        let interleaved = try audio(try bytes(80), try pcm(planar: false))
        try withList(1, channels: 2, size: 8) { list in
            try interleaved.copyPCMData(fromRange: 9..<10, into: list.unsafeMutablePointer)
            #expect(first(list[0]) == 72)
        }
    }

    @Test func aListBecomesItsData() throws {
        func unready() throws -> CMSampleBuffer {
            try CMSampleBuffer(
                dataBuffer: nil, formatDescription: try pcm(planar: true), numSamples: 10, presentationTimeStamp: .zero, packetDescriptions: [],
                makeDataReadyHandler: { _ in noErr })
        }
        let buffer = try unready()
        try withList(2, channels: 1, size: 40) { list in
            try buffer.setDataBuffer(fromAudioBufferList: list.unsafePointer)
            #expect(buffer.dataReadiness == .ready)
            #expect(try buffer.dataBuffer?.dataBytes() == Data(repeating: 200, count: 40) + Data(repeating: 201, count: 40))
            #expect(status { try buffer.setDataBuffer(fromAudioBufferList: list.unsafePointer) } == kCMSampleBufferError_AlreadyHasDataBuffer)
        }
        try withList(2, channels: 1, size: 20) { list in
            let buffer = try unready()
            #expect(status { try buffer.setDataBuffer(fromAudioBufferList: list.unsafePointer) } == kCMSampleBufferError_RequiredParameterMissing)
        }
    }

    @Test func itKnowsWhereItsPacketsAre() throws {
        let buffer = try audio(try bytes(30), try aac(), 2, [packet(0, 10), packet(10, 20)])
        #expect(try buffer.sampleSizes() == [10, 20])
        #expect(buffer.duration == CMTime(value: 2048, timescale: 44100))
        #expect(try buffer.audioStreamPacketDescriptions().map(\.mStartOffset) == [0, 10])
        let second = try CMSampleBuffer(copying: buffer, forRange: 1..<2)
        #expect(try second.audioStreamPacketDescriptions().map(\.mStartOffset) == [0])
        #expect(try second.dataBuffer?.dataBytes() == Data(10..<30))

        // Packets that aren't one after another stay where they are.
        let apart = try audio(try bytes(30), try aac(), 2, [packet(5, 10), packet(20, 10)])
        #expect(status { _ = try apart.sampleSizes() } == kCMSampleBufferError_BufferHasNoSampleSizes)
        #expect(apart.totalSampleSize == 20)
        let last = try CMSampleBuffer(copying: apart, forRange: 1..<2)
        #expect(try last.audioStreamPacketDescriptions().map(\.mStartOffset) == [20])
        #expect(last.dataBuffer?.dataLength == 30)

        #expect(try audio(try bytes(80), try pcm(planar: false)).audioStreamPacketDescriptions().isEmpty)
        var pointer: UnsafePointer<AudioStreamPacketDescription>?
        var size = 0
        #expect(CMSampleBufferGetAudioStreamPacketDescriptionsPtr(buffer, packetDescriptionsPointerOut: &pointer, sizeOut: &size) == noErr)
        #expect(pointer?[1].mDataByteSize == 20 && size == 32)
    }
}
