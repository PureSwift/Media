import CoreAudioTypes
import CoreVideo
import Foundation

/// A converter with the codecs a program names. There's one of each here,
/// whoever's is asked for.
@discardableResult
public func AudioConverterNewSpecific(
    _ inSourceFormat: UnsafePointer<AudioStreamBasicDescription>,
    _ inDestinationFormat: UnsafePointer<AudioStreamBasicDescription>,
    _ inNumberClassDescriptions: UInt32,
    _ inClassDescriptions: UnsafePointer<AudioClassDescription>,
    _ outAudioConverter: UnsafeMutablePointer<AudioConverterRef?>
) -> OSStatus {
    AudioConverterNew(inSourceFormat, inDestinationFormat, outAudioConverter)
}

/// A converter that with `.unbuffered` keeps nothing, so only converts a
/// buffer at a time, by `AudioConverterConvertBuffer` and
/// `AudioConverterConvertComplexBuffer`, and neither codes audio nor changes
/// its rate.
@discardableResult
public func AudioConverterNewWithOptions(
    _ inSourceFormat: UnsafePointer<AudioStreamBasicDescription>,
    _ inDestinationFormat: UnsafePointer<AudioStreamBasicDescription>,
    _ inOptions: AudioConverterOptions,
    _ outAudioConverter: UnsafeMutablePointer<AudioConverterRef?>
) -> OSStatus {
    let source = inSourceFormat.pointee, destination = inDestinationFormat.pointee
    if inOptions.contains(.unbuffered) {
        guard source.mBytesPerPacket > 0, destination.mBytesPerPacket > 0, source.mSampleRate == destination.mSampleRate,
              source.mFramesPerPacket == destination.mFramesPerPacket else { return kAudio_ParamError }
    }
    let status = AudioConverterNew(inSourceFormat, inDestinationFormat, outAudioConverter)
    if status == noErr, let made = outAudioConverter.pointee { AudioConverter.from(made).isUnbuffered = inOptions.contains(.unbuffered) }
    return status
}

/// Gets ready to make converters, which there's nothing to do for here, and
/// says so on another thread.
public func AudioConverterPrepare(
    _ inFlags: UInt32, _ ioReserved: UnsafeMutableRawPointer?, _ inCompletionBlock: (@Sendable (OSStatus) -> Void)?
) {
    guard let inCompletionBlock else { return }
    DispatchQueue.global().async { inCompletionBlock(noErr) }
}

/// Converts PCM as `AudioConverterFillComplexBuffer` does:
/// `kAudioConverterErr_OperationNotSupported` for coded audio, which isn't
/// for a thread that can't wait. Here PCM isn't promised to be either: it
/// makes room for what it holds.
@discardableResult
public func AudioConverterFillComplexBufferRealtimeSafe(
    _ inAudioConverter: AudioConverterRef,
    _ inInputDataProc: @escaping AudioConverterComplexInputDataProcRealtimeSafe,
    _ inInputDataProcUserData: UnsafeMutableRawPointer?,
    _ ioOutputDataPacketSize: UnsafeMutablePointer<UInt32>,
    _ outOutputData: UnsafeMutablePointer<AudioBufferList>,
    _ outPacketDescription: UnsafeMutablePointer<AudioStreamPacketDescription>?
) -> OSStatus {
    let converter = AudioConverter.from(inAudioConverter)
    guard !converter.isEncoder, !converter.isDecoder else {
        ioOutputDataPacketSize.pointee = 0
        outOutputData.pointee.mBuffers.mDataByteSize = 0
        return kAudioConverterErr_OperationNotSupported
    }
    return AudioConverterFillComplexBuffer(inAudioConverter, inInputDataProc, inInputDataProcUserData, ioOutputDataPacketSize,
                                           outOutputData, outPacketDescription)
}

/// Converts as `AudioConverterFillComplexBuffer` does. None of the formats
/// made here has packets that need others, so `outPacketDependencies` is
/// left as it was, as Apple's leaves it for them.
@discardableResult
public func AudioConverterFillComplexBufferWithPacketDependencies(
    _ inAudioConverter: AudioConverterRef,
    _ inInputDataProc: @escaping AudioConverterComplexInputDataProc,
    _ inInputDataProcUserData: UnsafeMutableRawPointer?,
    _ ioOutputDataPacketSize: UnsafeMutablePointer<UInt32>,
    _ outOutputData: UnsafeMutablePointer<AudioBufferList>,
    _ outPacketDescriptions: UnsafeMutablePointer<AudioStreamPacketDescription>?,
    _ outPacketDependencies: UnsafeMutablePointer<AudioStreamPacketDependencyDescription>
) -> OSStatus {
    AudioConverterFillComplexBuffer(inAudioConverter, inInputDataProc, inInputDataProcUserData, ioOutputDataPacketSize, outOutputData,
                                    outPacketDescriptions)
}

/// The single-buffer interface expresses both the callback request and
/// the output capacity in bytes. Only interleaved PCM fits this adapter.
@discardableResult
public func AudioConverterFillBuffer(
    _ inAudioConverter: AudioConverterRef,
    _ inInputDataProc: AudioConverterInputDataProc,
    _ inInputDataProcUserData: UnsafeMutableRawPointer?,
    _ ioOutputDataSize: UnsafeMutablePointer<UInt32>,
    _ outOutputData: UnsafeMutableRawPointer
) -> OSStatus {
    let converter = AudioConverter.from(inAudioConverter)
    let capacity = ioOutputDataSize.pointee
    ioOutputDataSize.pointee = 0
    guard converter.inputPCM?.isInterleaved == true, converter.outputPCM?.isInterleaved == true,
          !converter.isUnbuffered else { return kAudioConverterErr_OperationNotSupported }
    let stride = converter.input.mBytesPerFrame
    var frames = capacity / converter.output.mBytesPerFrame
    var list = AudioBufferList(mNumberBuffers: 1, mBuffers: AudioBuffer(
        mNumberChannels: converter.output.mChannelsPerFrame, mDataByteSize: capacity, mData: outOutputData))
    let status = AudioConverterFillComplexBuffer(inAudioConverter, { reference, count, buffers, _, context in
        let requested = min(count.pointee, UInt32.max / stride) * stride
        var bytes = requested
        // The callback must replace this placeholder for any nonempty input.
        var data = UnsafeMutableRawPointer(buffers)
        let result = inInputDataProc(reference, &bytes, &data, context)
        guard result == noErr else { return result }
        guard bytes <= requested, bytes % stride == 0, bytes == 0 || data != UnsafeMutableRawPointer(buffers)
        else { return kAudio_ParamError }
        buffers.pointee.mBuffers.mDataByteSize = bytes
        buffers.pointee.mBuffers.mData = bytes == 0 ? nil : data
        count.pointee = bytes / stride
        return noErr
    }, inInputDataProcUserData, &frames, &list, nil)
    ioOutputDataSize.pointee = list.mBuffers.mDataByteSize
    return status
}
