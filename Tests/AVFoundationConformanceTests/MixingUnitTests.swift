#if os(Linux)
import AudioToolbox
import Testing

@Suite struct MixingUnitTests {
    private func make(_ subtype: UInt32, inputs: UInt32) throws -> AudioUnit {
        let speed = subtype == kAudioUnitSubType_Varispeed
        var desc = AudioComponentDescription(componentType: speed ? kAudioUnitType_FormatConverter : kAudioUnitType_Mixer,
            componentSubType: subtype, componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0)
        let component = try #require(AudioComponentFindNext(nil, &desc))
        var handle: AudioUnit?
        #expect(AudioComponentInstanceNew(component, &handle) == noErr)
        let unit = try #require(handle)
        var format = AudioStreamBasicDescription(mSampleRate: 48000, mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked, mBytesPerPacket: 8, mFramesPerPacket: 1,
            mBytesPerFrame: 8, mChannelsPerFrame: 2, mBitsPerChannel: 32, mReserved: 0)
        if !speed {
            var count = inputs
            #expect(AudioUnitSetProperty(unit, kAudioUnitProperty_ElementCount, kAudioUnitScope_Input, 0, &count, 4) == noErr)
        }
        #expect(AudioUnitSetProperty(unit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Output, 0, &format, 40) == noErr)
        for bus in 0..<inputs {
            #expect(AudioUnitSetProperty(unit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input, bus, &format, 40) == noErr)
            var callback = AURenderCallbackStruct(inputProc: { _, _, _, index, frames, list in
                guard let data = list?.pointee.mBuffers.mData else { return kAudio_ParamError }
                data.assumingMemoryBound(to: Float.self).update(repeating: Float(index + 1) / 4, count: Int(frames) * 2)
                return noErr
            }, inputProcRefCon: nil)
            let size = UInt32(MemoryLayout<AURenderCallbackStruct>.size)
            #expect(AudioUnitSetProperty(unit, kAudioUnitProperty_SetRenderCallback, kAudioUnitScope_Input, bus, &callback, size) == noErr)
        }
        #expect(AudioUnitInitialize(unit) == noErr)
        return unit
    }

    private func render(_ unit: AudioUnit) throws -> [Float] {
        var list = AudioBufferList(mNumberBuffers: 1, mBuffers: AudioBuffer())
        var time = AudioTimeStamp()
        var flags = AudioUnitRenderActionFlags()
        #expect(AudioUnitRender(unit, &flags, &time, 0, 4, &list) == noErr)
        let data = try #require(list.mBuffers.mData)
        return Array(UnsafeBufferPointer(start: data.assumingMemoryBound(to: Float.self), count: 8))
    }

    @Test func busesAndRamp() throws {
        let unit = try make(kAudioUnitSubType_MultiChannelMixer, inputs: 2)
        defer { AudioComponentInstanceDispose(unit) }
        #expect(try render(unit) == Array(repeating: Float(0.75), count: 8))
        var event = AudioUnitParameterEvent()
        event.scope = kAudioUnitScope_Input
        event.element = 1
        event.parameter = kMultiChannelMixerParam_Volume
        event.eventType = .parameterEvent_Ramped
        event.eventValues.ramp = .init(startBufferOffset: 1, durationInFrames: 2, startValue: 1, endValue: 0)
        #expect(AudioUnitScheduleParameters(unit, &event, 1) == noErr)
        #expect(try render(unit) == [0.75, 0.75, 0.75, 0.75, 0.5, 0.5, 0.25, 0.25])
    }

    @Test func panning() throws {
        for subtype in [kAudioUnitSubType_StereoMixer, kAudioUnitSubType_3DMixer, kAudioUnitSubType_SpatialMixer] {
            let unit = try make(subtype, inputs: 1)
            defer { AudioComponentInstanceDispose(unit) }
            let stereo = subtype == kAudioUnitSubType_StereoMixer
            let id = stereo ? kStereoMixerParam_Pan : k3DMixerParam_Azimuth
            #expect(AudioUnitSetParameter(unit, id, kAudioUnitScope_Input, 0, stereo ? 1 : 90, 0) == noErr)
            #expect(try render(unit) == [0, 0.25, 0, 0.25, 0, 0.25, 0, 0.25])
        }
    }

    @Test func varispeed() throws {
        let unit = try make(kAudioUnitSubType_Varispeed, inputs: 1)
        defer { AudioComponentInstanceDispose(unit) }
        #expect(AudioUnitSetParameter(unit, kVarispeedParam_PlaybackCents, kAudioUnitScope_Global, 0, 1200, 0) == noErr)
        var rate: Float = 0
        #expect(AudioUnitGetParameter(unit, kVarispeedParam_PlaybackRate, kAudioUnitScope_Global, 0, &rate) == noErr)
        #expect(rate == 2)
        _ = try render(unit)
    }
}
#endif
