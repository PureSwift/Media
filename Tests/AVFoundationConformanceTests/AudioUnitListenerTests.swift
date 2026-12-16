#if os(Linux)
@_spi(CAudioComponent) import AudioToolbox
import Testing

@Suite struct AudioUnitListenerTests {
    private func mixer() throws -> AudioUnit {
        var description = AudioComponentDescription(componentType: kAudioUnitType_Mixer,
            componentSubType: kAudioUnitSubType_MultiChannelMixer, componentManufacturer: kAudioUnitManufacturer_Apple,
            componentFlags: 0, componentFlagsMask: 0)
        let component = try #require(AudioComponentFindNext(nil, &description))
        var result: AudioUnit?
        #expect(AudioComponentInstanceNew(component, &result) == noErr)
        return try #require(result)
    }

    @Test func propertyRegistrationsAreIndependent() throws {
        let unit = try mixer()
        defer { AudioComponentInstanceDispose(unit) }
        var listener: AUEventListenerRef?
        var work: (@Sendable () -> Void)?
        var calls = 0
        let status = AUEventListenerCreateWithScheduler(&listener, 0, 0, { _, deliver in work = deliver },
                                                       { _, _, _, _ in calls += 1 })
        #expect(status == noErr)
        let ref = try #require(listener)
        defer { AUListenerDispose(ref) }
        let id = kAudioUnitProperty_MaximumFramesPerSlice
        let property = AudioUnitProperty(mAudioUnit: unit, mPropertyID: id, mScope: kAudioUnitScope_Global, mElement: 0)
        var event = AudioUnitEvent(mEventType: .propertyChange, mArgument: .init(mProperty: property))
        let other = UnsafeMutableRawPointer(bitPattern: 2)
        #expect(AUEventListenerAddEventType(ref, nil, &event) == noErr)
        #expect(AUEventListenerAddEventType(ref, other, &event) == noErr)
        var frames: UInt32 = 512
        #expect(AudioUnitSetProperty(unit, id, kAudioUnitScope_Global, 0, &frames, 4) == noErr)
        let deliver = try #require(work)
        deliver()
        #expect(calls == 2)
        #expect(AUEventListenerRemoveEventType(ref, other, &event) == noErr)
        frames = 1024
        #expect(AudioUnitSetProperty(unit, id, kAudioUnitScope_Global, 0, &frames, 4) == noErr)
        let again = try #require(work)
        again()
        #expect(calls == 3)
    }

    @Test func removalDuringDelivery() throws {
        let unit = try mixer()
        defer { AudioComponentInstanceDispose(unit) }
        var listener: AUEventListenerRef?
        var work: (@Sendable () -> Void)?
        var values: [Float] = []
        var parameter = AudioUnitParameter(mAudioUnit: unit, mParameterID: kMultiChannelMixerParam_Volume,
                                          mScope: kAudioUnitScope_Input, mElement: 0)
        let other = UnsafeMutableRawPointer(bitPattern: 2)
        let status = AUEventListenerCreateWithScheduler(&listener, 0, 0, { _, deliver in work = deliver }) { _, _, _, value in
            values.append(value)
            AUListenerDispose(listener!)
        }
        #expect(status == noErr)
        let ref = try #require(listener)
        #expect(AUListenerAddParameter(ref, nil, &parameter) == noErr)
        #expect(AUListenerAddParameter(ref, other, &parameter) == noErr)
        #expect(AUParameterSet(nil, nil, &parameter, 0.25, 0) == noErr)
        #expect(AUParameterSet(nil, nil, &parameter, 0.5, 0) == noErr)
        let deliver = try #require(work)
        deliver()
        #expect(values == [0.5])
    }

    @Test func removalCancelsQueuedEvents() throws {
        let unit = try mixer()
        var listener: AUEventListenerRef?
        var work: (@Sendable () -> Void)?
        var calls = 0
        #expect(AUEventListenerCreateWithScheduler(&listener, 0, 0, { _, deliver in work = deliver },
                                                   { _, _, _, _ in calls += 1 }) == noErr)
        let ref = try #require(listener)
        defer { AUListenerDispose(ref) }
        var parameter = AudioUnitParameter(mAudioUnit: unit, mParameterID: kMultiChannelMixerParam_Volume,
                                          mScope: kAudioUnitScope_Input, mElement: 0)
        #expect(AUListenerAddParameter(ref, nil, &parameter) == noErr)
        #expect(AUParameterListenerNotify(nil, nil, &parameter) == noErr)
        #expect(AUListenerRemoveParameter(ref, nil, &parameter) == noErr)
        #expect(AUListenerAddParameter(ref, nil, &parameter) == noErr)
        let first = try #require(work)
        first()
        #expect(calls == 0)
        work = nil
        #expect(AUParameterListenerNotify(nil, nil, &parameter) == noErr)
        #expect(AudioComponentInstanceDispose(unit) == noErr)
        let second = try #require(work)
        second()
        #expect(calls == 0)
    }
}
#endif
