import AudioToolbox
import Foundation
import Testing

/// What Apple's audio queues' processing taps do, by Apple's AudioToolbox
/// on its platforms, and by this package's on Linux.
@Suite(.serialized) struct AudioQueueTapConformanceTests {

    private final class Heard {
        var frames: [UInt32] = []
        var first: Float?
        var status: OSStatus = noErr
    }

    /// A queue that renders offline, at half its volume, 1000 frames of 0.5.
    private func render(_ flags: AudioQueueProcessingTapFlags, _ callback: @escaping AudioQueueProcessingTapCallback) throws -> (Heard, [Int16]) {
        var format = AudioStreamBasicDescription(
            mSampleRate: 44100, mFormatID: kAudioFormatLinearPCM, mFormatFlags: kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked,
            mBytesPerPacket: 2, mFramesPerPacket: 1, mBytesPerFrame: 2, mChannelsPerFrame: 1, mBitsPerChannel: 16, mReserved: 0)
        var made: AudioQueueRef?
        #expect(AudioQueueNewOutput(&format, { _, _, _ in }, nil, nil, nil, 0, &made) == noErr)
        let queue = try #require(made)
        defer { AudioQueueDispose(queue, true) }
        let heard = Heard()
        var maximum: UInt32 = 0
        var processing = AudioStreamBasicDescription()
        var tap: AudioQueueProcessingTapRef?
        #expect(AudioQueueProcessingTapNew(queue, callback, Unmanaged.passUnretained(heard).toOpaque(), flags, &maximum, &processing, &tap) == noErr)
        #expect(maximum == 4096)
        #expect(processing.mBitsPerChannel == 32 && processing.mFormatFlags & kAudioFormatFlagIsFloat != 0)
        var another: AudioQueueProcessingTapRef?
        #expect(AudioQueueProcessingTapNew(queue, callback, nil, flags, &maximum, &processing, &another) == kAudioQueueErr_TooManyTaps)

        #expect(AudioQueueSetOfflineRenderFormat(queue, &format, nil) == noErr)
        var (buffer, output): (AudioQueueBufferRef?, AudioQueueBufferRef?)
        AudioQueueAllocateBuffer(queue, 2000, &buffer)
        AudioQueueAllocateBuffer(queue, 2000, &output)
        let input = try #require(buffer)
        input.pointee.mAudioData.assumingMemoryBound(to: Int16.self).update(repeating: 16384, count: 1000)
        input.pointee.mAudioDataByteSize = 2000
        AudioQueueEnqueueBuffer(queue, input, 0, nil)
        AudioQueueSetParameter(queue, kAudioQueueParam_Volume, 0.5)
        AudioQueueStart(queue, nil)
        var time = AudioTimeStamp()
        time.mFlags = .sampleTimeValid
        let rendered = try #require(output)
        #expect(AudioQueueOfflineRender(queue, &time, rendered, 0) == noErr)
        #expect(AudioQueueOfflineRender(queue, &time, rendered, 400) == noErr)
        let samples = UnsafeBufferPointer(start: rendered.pointee.mAudioData.assumingMemoryBound(to: Int16.self),
                                          count: Int(rendered.pointee.mAudioDataByteSize) / 2)
        let result = Array(samples)
        #expect(AudioQueueProcessingTapDispose(try #require(tap)) == noErr)
        return (heard, result)
    }

    @Test(arguments: [AudioQueueProcessingTapFlags.preEffects, .postEffects])
    func itChangesTheAudioBeforeTheVolume(_ flags: AudioQueueProcessingTapFlags) throws {
        let (heard, samples) = try render(flags) { data, tap, frames, time, flags, outFrames, list in
            let heard = Unmanaged<Heard>.fromOpaque(data).takeUnretainedValue()
            heard.frames.append(frames)
            heard.status = AudioQueueProcessingTapGetSourceAudio(tap, frames, time, flags, outFrames, list)
            guard heard.status == noErr else { return }
            let values = UnsafeMutableAudioBufferListPointer(list)[0].mData!.assumingMemoryBound(to: Float.self)
            heard.first = values[0]
            for frame in 0..<Int(outFrames.pointee) { values[frame] *= 0.5 }
        }
        #expect(heard.status == noErr)
        #expect(heard.frames == [400])
        #expect(heard.first == 0.5)
        #expect(samples.count == 400 && samples.allSatisfy { $0 == 4096 })
    }

    @Test func oneThatSiphonsOnlyHears() throws {
        let (heard, samples) = try render([.preEffects, .siphon]) { data, tap, frames, time, flags, outFrames, list in
            let heard = Unmanaged<Heard>.fromOpaque(data).takeUnretainedValue()
            heard.frames.append(frames)
            heard.first = UnsafeMutableAudioBufferListPointer(list)[0].mData?.load(as: Float.self)
            heard.status = AudioQueueProcessingTapGetSourceAudio(tap, frames, time, flags, outFrames, list)
        }
        // It may not ask for the audio. Apple's nearly always refuses with
        // this error, but has given -1 too.
        #if os(Linux)
        #expect(heard.status == kAudioQueueErr_InvalidTapContext)
        #else
        #expect(heard.status != noErr)
        #endif
        #expect(heard.first == 0.5)
        #expect(samples.count == 400 && samples.allSatisfy { $0 == 8192 })
    }
}
