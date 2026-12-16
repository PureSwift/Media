import CoreAudioTypes
import CoreVideo
import Foundation

private func queue(_ reference: AudioQueueRef) -> AudioQueue {
    Unmanaged<AudioQueue>.fromOpaque(UnsafeRawPointer(reference)).takeUnretainedValue()
}

private func make(
    _ format: AudioStreamBasicDescription, _ callback: AudioQueue.Callback, _ delivery: AudioQueue.Delivery,
    _ outAQ: UnsafeMutablePointer<AudioQueueRef?>
) -> OSStatus {
    outAQ.pointee = nil
    guard format.mSampleRate > 0, format.mChannelsPerFrame > 0, format.mFormatID != 0 else { return kAudio_ParamError }
    // That what's recorded can be made of what the device gives.
    var input = AudioQueue.float(rate: format.mSampleRate, channels: Int(format.mChannelsPerFrame))
    var output = format
    var converter: AudioConverterRef?
    guard AudioConverterNew(&input, &output, &converter) == noErr, let converter else { return kAudioConverterErr_FormatNotSupported }
    var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
    var whole = format
    AudioConverterGetProperty(converter, kAudioConverterCurrentOutputStreamDescription, &size, &whole)
    AudioConverterDispose(converter)
    outAQ.pointee = AudioQueue.makeInput(whole, callback: callback, delivery: delivery).reference
    return noErr
}

/// Makes a queue that records `inFormat`, linear PCM or AAC, from the
/// system's input: it fills the buffers queued in turn, and gives each to
/// the callback.
@discardableResult
public func AudioQueueNewInput(
    _ inFormat: UnsafePointer<AudioStreamBasicDescription>,
    _ inCallbackProc: @escaping AudioQueueInputCallback,
    _ inUserData: UnsafeMutableRawPointer?,
    _ inCallbackRunLoop: CFRunLoop?,
    _ inCallbackRunLoopMode: CFString?,
    _ inFlags: UInt32,
    _ outAQ: UnsafeMutablePointer<AudioQueueRef?>
) -> OSStatus {
    let delivery: AudioQueue.Delivery = if let inCallbackRunLoop {
        .runLoop(inCallbackRunLoop, inCallbackRunLoopMode.map { CFRunLoopMode($0).runLoopMode } ?? .default)
    } else {
        .own(DispatchQueue(label: "AudioQueue"))
    }
    return make(inFormat.pointee, .input(inCallbackProc, inUserData), delivery, outAQ)
}

/// A recording queue whose buffers are given to a block on a dispatch
/// queue.
@discardableResult
public func AudioQueueNewInputWithDispatchQueue(
    _ outAQ: UnsafeMutablePointer<AudioQueueRef?>,
    _ inFormat: UnsafePointer<AudioStreamBasicDescription>,
    _ inFlags: UInt32,
    _ inCallbackDispatchQueue: DispatchQueue,
    _ inCallbackBlock: @escaping AudioQueueInputCallbackBlock
) -> OSStatus {
    make(inFormat.pointee, .inputBlock(inCallbackBlock), .dispatch(inCallbackDispatchQueue), outAQ)
}

// MARK: - The device's time

/// The device's time, on the host's clock: here a device's samples are
/// counted on it from its start. `kAudioHardwareNotRunningError` for a queue
/// that's stopped.
@discardableResult
public func AudioQueueDeviceGetCurrentTime(_ inAQ: AudioQueueRef, _ outTimeStamp: UnsafeMutablePointer<AudioTimeStamp>) -> OSStatus {
    let queue = queue(inAQ)
    guard queue.deviceStatus == noErr else { return queue.deviceStatus }
    var time = AudioTimeStamp()
    time.mHostTime = AudioQueue.hostTime()
    time.mSampleTime = Double(time.mHostTime) / 1e9 * queue.deviceRate
    time.mRateScalar = 1
    time.mFlags = [.sampleTimeValid, .hostTimeValid, .rateScalarValid]
    outTimeStamp.pointee = time
    return noErr
}

/// A device's time in samples as the host's, or the other way: whichever
/// `outTime`'s flags ask for.
@discardableResult
public func AudioQueueDeviceTranslateTime(
    _ inAQ: AudioQueueRef, _ inTime: UnsafePointer<AudioTimeStamp>, _ outTime: UnsafeMutablePointer<AudioTimeStamp>
) -> OSStatus {
    let queue = queue(inAQ)
    guard queue.deviceStatus == noErr else { return queue.deviceStatus }
    let time = inTime.pointee
    if time.mFlags.contains(.sampleTimeValid), !time.mSampleTime.isFinite { return kAudio_ParamError }
    let (samples, host): (Double, UInt64)
    if time.mFlags.contains(.hostTimeValid) {
        host = time.mHostTime
        samples = time.mFlags.contains(.sampleTimeValid) ? time.mSampleTime : Double(host) / 1e9 * queue.deviceRate
    } else if time.mFlags.contains(.sampleTimeValid) {
        samples = time.mSampleTime
        let ticks = max(samples / queue.deviceRate * 1e9, 0)
        guard ticks < 0x1p64 else { return kAudio_ParamError }
        host = UInt64(ticks)
    } else {
        return kAudio_ParamError
    }
    if outTime.pointee.mFlags.contains(.sampleTimeValid) { outTime.pointee.mSampleTime = samples }
    if outTime.pointee.mFlags.contains(.hostTimeValid) { outTime.pointee.mHostTime = host }
    if outTime.pointee.mFlags.contains(.rateScalarValid) { outTime.pointee.mRateScalar = 1 }
    return noErr
}

/// The soonest the device could start, from the time asked on.
@discardableResult
public func AudioQueueDeviceGetNearestStartTime(
    _ inAQ: AudioQueueRef, _ ioRequestedStartTime: UnsafeMutablePointer<AudioTimeStamp>, _ inFlags: UInt32
) -> OSStatus {
    var now = AudioTimeStamp()
    let status = AudioQueueDeviceGetCurrentTime(inAQ, &now)
    guard status == noErr else { return status }
    var asked = AudioTimeStamp()
    asked.mFlags = [.sampleTimeValid, .hostTimeValid]
    let translated = AudioQueueDeviceTranslateTime(inAQ, ioRequestedStartTime, &asked)
    guard translated == noErr else { return translated }
    // A buffer ahead of it.
    let soonest = now.mSampleTime + 1024
    if asked.mSampleTime < soonest {
        asked.mSampleTime = soonest
        let ticks = soonest / queue(inAQ).deviceRate * 1e9
        guard ticks >= 0, ticks < 0x1p64 else { return kAudio_ParamError }
        asked.mHostTime = UInt64(ticks)
    }
    asked.mRateScalar = 1
    asked.mFlags = [.sampleTimeValid, .hostTimeValid, .rateScalarValid]
    ioRequestedStartTime.pointee = asked
    return noErr
}
