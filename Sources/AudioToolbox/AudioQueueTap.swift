import CoreAudioTypes
import CoreVideo
import Foundation

/// What a program hears a queue's audio with, or changes it, as Apple's
/// `AudioQueueProcessingTap`.
final class AudioQueueTap {

    /// A queue keeps its tap, and a tap goes before its queue.
    private unowned let queue: AudioQueue
    private let callback: AudioQueueProcessingTapCallback
    private let clientData: UnsafeMutableRawPointer
    private let flags: AudioQueueProcessingTapFlags

    /// Where in the callback it is.
    private enum Stage { case outside, hearing, asked, given }

    private var stage = Stage.outside

    /// What's come and not been taken, each channel's apart.
    private var source: [[Float]] = []
    private var sourceTime = 0.0
    private var givenTime = 0.0
    private var givenFrames: UInt32 = 0
    private var ended = false
    private var started = false
    /// Where each channel's audio is given, 4096 frames.
    private var planes: [UnsafeMutablePointer<Float>] = []

    static let maximumFrames = 4096

    var reference: AudioQueueProcessingTapRef { OpaquePointer(Unmanaged.passUnretained(self).toOpaque()) }

    init(queue: AudioQueue, callback: @escaping AudioQueueProcessingTapCallback, clientData: UnsafeMutableRawPointer?,
         flags: AudioQueueProcessingTapFlags) {
        self.queue = queue
        self.callback = callback
        // Apple's callback is imported as always having some.
        self.clientData = clientData ?? UnsafeMutableRawPointer(bitPattern: 1)!
        self.flags = flags
    }

    deinit {
        planes.forEach { $0.deallocate() }
    }

    static func from(_ reference: AudioQueueProcessingTapRef) -> AudioQueueTap {
        Unmanaged<AudioQueueTap>.fromOpaque(UnsafeRawPointer(reference)).takeUnretainedValue()
    }

    func dispose() {
        queue.removeTap(self)
        Unmanaged.passUnretained(self).release()
    }

    /// Calls back with `frames` of interleaved `samples`, up to 4096 at a
    /// time, and puts what it leaves in their place.
    func process(_ samples: UnsafeMutablePointer<Float>, _ frames: Int, _ channels: Int, at start: Int64, ended: Bool) -> Int {
        while planes.count < channels { planes.append(.allocate(capacity: Self.maximumFrames)) }
        if source.count != channels { source = Array(repeating: [], count: channels) }
        let list = AudioBufferList.allocate(maximumBuffers: channels)
        defer { free(list.unsafeMutablePointer) }
        var (read, written) = (0, 0)
        while read < frames {
            let count = min(frames - read, Self.maximumFrames)
            var time = AudioTimeStamp()
            time.mSampleTime = Double(start + Int64(read))
            time.mHostTime = AudioQueue.hostTime()
            time.mRateScalar = 1
            time.mFlags = [.sampleTimeValid, .hostTimeValid, .rateScalarValid]
            var flags = flags.subtracting(.siphon)
            var left = UInt32(count)
            let siphons = self.flags.contains(.siphon)
            if siphons {
                for channel in 0..<channels {
                    for frame in 0..<count { planes[channel][frame] = samples[(read + frame) * channels + channel] }
                    list[channel] = AudioBuffer(mNumberChannels: 1, mDataByteSize: UInt32(count * 4), mData: planes[channel])
                }
                flags = []
                stage = .hearing
            } else {
                if source[0].isEmpty { sourceTime = time.mSampleTime }
                for channel in 0..<channels {
                    source[channel] += (0..<count).map { samples[(read + $0) * channels + channel] }
                    list[channel] = AudioBuffer(mNumberChannels: 1, mDataByteSize: 0, mData: nil)
                }
                left = 0
                self.ended = ended && read + count == frames
                stage = .asked
            }
            callback(clientData, reference, UInt32(count), &time, &flags, &left, list.unsafeMutablePointer)
            stage = .outside
            read += count
            if siphons {
                written = read
                continue
            }
            // It may give less than it heard, not more.
            let kept = min(Int(left), count)
            for channel in 0..<channels {
                let data = list[channel].mData?.assumingMemoryBound(to: Float.self)
                for frame in 0..<kept {
                    samples[(written + frame) * channels + channel] = frame * 4 < Int(list[channel].mDataByteSize) ? data?[frame] ?? 0 : 0
                }
            }
            written += kept
        }
        return written
    }

    func sourceAudio(
        _ frames: UInt32, _ time: UnsafeMutablePointer<AudioTimeStamp>, _ outFlags: UnsafeMutablePointer<AudioQueueProcessingTapFlags>,
        _ outFrames: UnsafeMutablePointer<UInt32>, _ data: UnsafeMutablePointer<AudioBufferList>
    ) -> OSStatus {
        switch stage {
        case .outside: return kAudio_ParamError
        case .hearing:
            (outFlags.pointee, outFrames.pointee) = (.startOfStream, 0)
            return kAudioQueueErr_InvalidTapContext
        case .asked, .given: break
        }
        let list = UnsafeMutableAudioBufferListPointer(data)
        guard list.count >= source.count else { return kAudio_ParamError }
        let count = min(Int(frames), source[0].count, Self.maximumFrames)
        for channel in source.indices {
            if list[channel].mData == nil { list[channel].mData = UnsafeMutableRawPointer(planes[channel]) }
            let data = list[channel].mData!.assumingMemoryBound(to: Float.self)
            source[channel].withUnsafeBufferPointer { data.update(from: $0.baseAddress!, count: count) }
            source[channel].removeFirst(count)
            list[channel].mDataByteSize = UInt32(count * 4)
        }
        time.pointee.mSampleTime = sourceTime
        (givenTime, givenFrames, stage) = (sourceTime, UInt32(count), .given)
        sourceTime += Double(count)
        outFlags.pointee = started ? [] : .startOfStream
        started = true
        if ended, source[0].isEmpty { outFlags.pointee.insert(.endOfStream) }
        outFrames.pointee = UInt32(count)
        return noErr
    }

    func queueTime(_ time: UnsafeMutablePointer<Float64>, _ frames: UnsafeMutablePointer<UInt32>) -> OSStatus {
        switch stage {
        case .outside: return kAudioUnitErr_CannotDoInCurrentContext
        case .hearing: return kAudioQueueErr_InvalidTapContext
        case .asked:
            (time.pointee, frames.pointee) = (-1, 0)
            return kAudioQueueErr_InvalidRunState
        case .given:
            (time.pointee, frames.pointee) = (givenTime, givenFrames)
            return noErr
        }
    }
}

// MARK: - Functions

private func queue(_ reference: AudioQueueRef) -> AudioQueue {
    Unmanaged<AudioQueue>.fromOpaque(UnsafeRawPointer(reference)).takeUnretainedValue()
}

/// Has `inCallback` hear a queue's audio, with `.siphon`, or change it, as
/// floats, each channel's apart, before its volume. A queue has
/// one: `kAudioQueueErr_TooManyTaps` for another.
@discardableResult
public func AudioQueueProcessingTapNew(
    _ inAQ: AudioQueueRef,
    _ inCallback: @escaping AudioQueueProcessingTapCallback,
    _ inClientData: UnsafeMutableRawPointer?,
    _ inFlags: AudioQueueProcessingTapFlags,
    _ outMaxFrames: UnsafeMutablePointer<UInt32>,
    _ outProcessingFormat: UnsafeMutablePointer<AudioStreamBasicDescription>,
    _ outAQTap: UnsafeMutablePointer<AudioQueueProcessingTapRef?>
) -> OSStatus {
    guard inFlags.contains(.preEffects) != inFlags.contains(.postEffects) else { return kAudio_ParamError }
    let queue = queue(inAQ)
    let tap = AudioQueueTap(queue: queue, callback: inCallback, clientData: inClientData, flags: inFlags)
    let status = queue.setTap(tap)
    guard status == noErr else { return status }
    outMaxFrames.pointee = UInt32(AudioQueueTap.maximumFrames)
    outProcessingFormat.pointee = queue.tapFormat
    outAQTap.pointee = OpaquePointer(Unmanaged.passRetained(tap).toOpaque())
    return noErr
}

@discardableResult
public func AudioQueueProcessingTapDispose(_ inAQTap: AudioQueueProcessingTapRef) -> OSStatus {
    AudioQueueTap.from(inAQTap).dispose()
    return noErr
}

/// Gives a tap's callback its audio: `kAudioQueueErr_InvalidTapContext`
/// for one that siphons, which has it.
@discardableResult
public func AudioQueueProcessingTapGetSourceAudio(
    _ inAQTap: AudioQueueProcessingTapRef,
    _ inNumberFrames: UInt32,
    _ ioTimeStamp: UnsafeMutablePointer<AudioTimeStamp>,
    _ outFlags: UnsafeMutablePointer<AudioQueueProcessingTapFlags>,
    _ outNumberFrames: UnsafeMutablePointer<UInt32>,
    _ ioData: UnsafeMutablePointer<AudioBufferList>
) -> OSStatus {
    AudioQueueTap.from(inAQTap).sourceAudio(inNumberFrames, ioTimeStamp, outFlags, outNumberFrames, ioData)
}

/// The queue's time of the audio a tap's callback was last given.
@discardableResult
public func AudioQueueProcessingTapGetQueueTime(
    _ inAQTap: AudioQueueProcessingTapRef,
    _ outQueueSampleTime: UnsafeMutablePointer<Float64>,
    _ outQueueFrameCount: UnsafeMutablePointer<UInt32>
) -> OSStatus {
    AudioQueueTap.from(inAQTap).queueTime(outQueueSampleTime, outQueueFrameCount)
}
