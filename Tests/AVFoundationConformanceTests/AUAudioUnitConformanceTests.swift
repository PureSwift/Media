#if canImport(Darwin)
import AVFoundation
#endif
import AudioToolbox
import Foundation
import Testing

/// What Apple's `AUAudioUnit` does, for units of its own and a program's,
/// by Apple's AudioToolbox on its platforms, and by this package's on
/// Linux.
@Suite(.serialized) struct AUAudioUnitConformanceTests {

    init() {
        #if os(Linux)
        setenv("SDL_AUDIO_DRIVER", "dummy", 1)
        #endif
        AUAudioUnit.registerSubclass(Gain.self, as: Self.gain, name: "Demo: My Gain", version: 0x10203)
    }

    static func description(_ type: OSType, _ subType: OSType, _ manufacturer: OSType = kAudioUnitManufacturer_Apple) -> AudioComponentDescription {
        AudioComponentDescription(componentType: type, componentSubType: subType, componentManufacturer: manufacturer, componentFlags: 0,
                                  componentFlagsMask: 0)
    }

    // 'gain' by 'Demo'.
    static let gain = description(kAudioUnitType_Effect, 0x6761696E, 0x44656D6F)

    private static let stereo = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2)!

    private func status(_ body: () throws -> Void) -> Int {
        do {
            try body()
            return 0
        } catch {
            return (error as NSError).code
        }
    }

    /// Buffers for a stereo render, and the list of them.
    private final class Buffers {
        let list = AudioBufferList.allocate(maximumBuffers: 2)
        let channels = (0..<2).map { _ in UnsafeMutablePointer<Float>.allocate(capacity: 512) }
        init(frames: Int = 128) {
            for index in 0..<2 {
                channels[index].initialize(repeating: 0, count: 512)
                list[index] = AudioBuffer(mNumberChannels: 1, mDataByteSize: UInt32(frames * 4), mData: channels[index])
            }
        }
        deinit {
            channels.forEach { $0.deallocate() }
            free(list.unsafeMutablePointer)
        }
    }

    private let ones: AURenderPullInputBlock = { _, _, frames, _, data in
        for buffer in UnsafeMutableAudioBufferListPointer(data) {
            let samples = buffer.mData!.assumingMemoryBound(to: Float.self)
            for frame in 0..<Int(frames) { samples[frame] = 1 }
        }
        return noErr
    }

    @Test func thereIsNoneForAMissingComponent() {
        #expect(status { _ = try AUAudioUnit(componentDescription: Self.description(kAudioUnitType_Effect, 0x7A7A7A7A, 0x7A7A7A7A)) } == -3000)
    }

    @Test func anAppleUnitRendersWhatItPulls() throws {
        let unit = try AUAudioUnit(componentDescription: Self.description(kAudioUnitType_FormatConverter, kAudioUnitSubType_AUConverter))
        #expect(unit.inputBusses.count == 1 && unit.outputBusses.count == 1)
        #expect(unit.inputBusses[0].busType == .input)
        #expect(!unit.renderResourcesAllocated)
        try unit.inputBusses[0].setFormat(Self.stereo)
        try unit.outputBusses[0].setFormat(Self.stereo)
        #expect(unit.inputBusses[0].format == Self.stereo)
        try unit.allocateRenderResources()
        #expect(unit.renderResourcesAllocated)

        unit.inputBusses[0].isEnabled = true
        let buffers = Buffers()
        var flags = AudioUnitRenderActionFlags()
        var time = AudioTimeStamp()
        time.mFlags = .sampleTimeValid
        #expect(unit.renderBlock(&flags, &time, 128, 0, buffers.list.unsafeMutablePointer, ones) == noErr)
        #expect(buffers.channels[1][100] == 1)
        #expect(unit.renderBlock(&flags, &time, 100_000, 0, buffers.list.unsafeMutablePointer, ones) == kAudioUnitErr_TooManyFramesToProcess)
        unit.deallocateRenderResources()
        #expect(!unit.renderResourcesAllocated)
        #expect(unit.renderBlock(&flags, &time, 128, 0, buffers.list.unsafeMutablePointer, ones) == kAudioUnitErr_Uninitialized)
    }

    @Test func aProgramsHasItsNamesAndValues() throws {
        let unit = try AUAudioUnit(componentDescription: Self.gain)
        #expect(unit.componentName == "Demo: My Gain")
        #expect(unit.audioUnitName == "My Gain")
        #expect(unit.manufacturerName == "Demo")
        #expect(unit.componentVersion == 0x10203)
        #expect(unit.maximumFramesToRender == 512)
        #expect(!unit.isMusicDeviceOrEffect)
        #expect(unit.scheduleMIDIEventBlock == nil)
        let parameter = try #require(unit.parameterTree?.parameter(withAddress: 3))
        parameter.value = 0.5
        let state = try #require(unit.fullState)
        parameter.value = 2
        unit.fullState = state
        #expect(parameter.value == 0.5)
    }

    @Test func aProgramsRendersWithWhatsScheduled() throws {
        let unit = try AUAudioUnit(componentDescription: Self.gain)
        try unit.allocateRenderResources()
        unit.scheduleParameterBlock(50, 0, 3, 0.25)
        unit.scheduleParameterBlock(AUEventSampleTimeImmediate, 0, 3, 0.5)
        unit.scheduleParameterBlock(1000, 0, 3, 0.75)
        let buffers = Buffers()
        var flags = AudioUnitRenderActionFlags()
        var time = AudioTimeStamp()
        time.mFlags = .sampleTimeValid
        #expect(unit.renderBlock(&flags, &time, 128, 0, buffers.list.unsafeMutablePointer, ones) == noErr)
        // In order of time, the last 50 frames in; the third isn't yet.
        #expect(buffers.channels[0][0] == 0.25)
        #expect(unit.renderBlock(&flags, &time, 128, 0, buffers.list.unsafeMutablePointer, { _, _, _, _, _ in -77 }) == -77)
        unit.deallocateRenderResources()
    }

    @Test func aProgramsIsAnAudioUnitOfVersionTwoAlso() throws {
        var wanted = Self.gain
        let component = try #require(AudioComponentFindNext(nil, &wanted))
        var made: AudioUnit?
        #expect(AudioComponentInstanceNew(component, &made) == noErr)
        let unit = try #require(made)
        defer { AudioComponentInstanceDispose(unit) }
        var id: AudioUnitParameterID = 0
        var size: UInt32 = 4
        #expect(AudioUnitGetProperty(unit, kAudioUnitProperty_ParameterList, kAudioUnitScope_Global, 0, &id, &size) == noErr)
        #expect(AudioUnitInitialize(unit) == noErr)
        #expect(AudioUnitSetParameter(unit, id, kAudioUnitScope_Global, 0, 0.25, 0) == noErr)
        var value: AudioUnitParameterValue = 0
        #expect(AudioUnitGetParameter(unit, id, kAudioUnitScope_Global, 0, &value) == noErr)
        #expect(value == 0.25)
        var callback = AURenderCallbackStruct(inputProc: { _, _, _, _, frames, data in
            for buffer in UnsafeMutableAudioBufferListPointer(data!) {
                let samples = buffer.mData!.assumingMemoryBound(to: Float.self)
                for frame in 0..<Int(frames) { samples[frame] = 1 }
            }
            return noErr
        }, inputProcRefCon: nil)
        #expect(AudioUnitSetProperty(unit, kAudioUnitProperty_SetRenderCallback, kAudioUnitScope_Input, 0, &callback,
                                     UInt32(MemoryLayout<AURenderCallbackStruct>.size)) == noErr)
        let buffers = Buffers()
        var flags = AudioUnitRenderActionFlags()
        var time = AudioTimeStamp()
        time.mFlags = .sampleTimeValid
        #expect(AudioUnitRender(unit, &flags, &time, 0, 128, buffers.list.unsafeMutablePointer) == noErr)
        #expect(buffers.channels[0][5] == 0.25)
        AudioUnitUninitialize(unit)
    }

    @Test func bussesAreObserved() throws {
        let unit = try AUAudioUnit(componentDescription: Self.gain)
        let first = try AUAudioUnitBus(format: Self.stereo), second = try AUAudioUnitBus(format: Self.stereo)
        let busses = AUAudioUnitBusArray(audioUnit: unit, busType: .input, busses: [first, second])
        let observer = Observer()
        busses.addObserver(toAllBusses: observer, forKeyPath: "name", options: [.new, .old], context: nil)
        first.name = "a"
        second.name = "b"
        second.name = "c"
        #expect(observer.seen == ["name 0 nil a", "name 1 nil b", "name 1 b c"])
        // Those that replace them are observed too.
        let third = try AUAudioUnitBus(format: Self.stereo)
        busses.replaceBusses([first, third])
        observer.seen = []
        third.name = "d"
        second.name = "e"
        #expect(observer.seen == ["name 1 nil d"])
        busses.removeObserver(fromAllBusses: observer, forKeyPath: "name", context: nil)
        first.name = "f"
        #expect(observer.seen.count == 1)

        observer.seen = []
        busses.addObserver(toAllBusses: observer, forKeyPath: "name", options: [.initial, .new], context: nil)
        #expect(observer.seen == ["name 0 nil f", "name 1 nil d"])
        busses.removeObserver(fromAllBusses: observer, forKeyPath: "name", context: nil)
        busses.addObserver(toAllBusses: observer, forKeyPath: "name", options: [.prior, .old], context: nil)
        observer.seen = []
        first.name = "g"
        #expect(observer.seen == ["name 0 f nil prior", "name 0 f nil"])
        busses.removeObserver(fromAllBusses: observer, forKeyPath: "name", context: nil)
    }

    @Test func formatsAreDescribed() throws {
        #expect(Self.stereo.commonFormat == .pcmFormatFloat32)
        #expect(Self.stereo.isStandard && !Self.stereo.isInterleaved)
        #expect(Self.stereo.channelCount == 2)
        #expect(AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 3) == nil)
        let integers = try #require(AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 8000, channels: 2, interleaved: true))
        #expect(integers.streamDescription.pointee.mBytesPerFrame == 4)
        #expect(!integers.isStandard)
        let surround = try #require(AVAudioChannelLayout(layoutTag: kAudioChannelLayoutTag_MPEG_5_1_A))
        #expect(surround.channelCount == 6)
        #expect(AVAudioFormat(standardFormatWithSampleRate: 48000, channelLayout: surround).channelCount == 6)
    }
}

/// What's told of changes.
private final class Observer: NSObject {

    var seen: [String] = []

    private func see(_ key: String?, _ object: Any?, _ change: [NSKeyValueChangeKey: Any]?) {
        func text(_ key: NSKeyValueChangeKey) -> String { change?[key] as? String ?? "nil" }
        let isPrior = change?[.notificationIsPriorKey] != nil
        seen.append("\(key ?? "") \((object as? AUAudioUnitBus)?.index ?? -1) \(text(.oldKey)) \(text(.newKey))\(isPrior ? " prior" : "")")
    }

    #if canImport(Darwin)
    override func observeValue(
        forKeyPath keyPath: String?, of object: Any?, change: [NSKeyValueChangeKey: Any]?, context: UnsafeMutableRawPointer?
    ) {
        see(keyPath, object, change)
    }
    #endif
}

#if !canImport(Darwin)
extension Observer: NSKeyValueObserver {

    func observeValue(
        forKeyPath keyPath: String?, of object: Any?, change: [NSKeyValueChangeKey: Any]?, context: UnsafeMutableRawPointer?
    ) {
        see(keyPath, object, change)
    }
}
#endif

/// An effect that multiplies.
private final class Gain: AUAudioUnit {

    private var inputs: AUAudioUnitBusArray!
    private var outputs: AUAudioUnitBusArray!
    private let value = UnsafeMutablePointer<AUValue>.allocate(capacity: 1)

    override init(componentDescription: AudioComponentDescription, options: AudioComponentInstantiationOptions = []) throws {
        value.initialize(to: 1)
        try super.init(componentDescription: componentDescription, options: options)
        let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2)!
        inputs = AUAudioUnitBusArray(audioUnit: self, busType: .input, busses: [try AUAudioUnitBus(format: format)])
        outputs = AUAudioUnitBusArray(audioUnit: self, busType: .output, busses: [try AUAudioUnitBus(format: format)])
        let parameter = AUParameterTree.createParameter(
            withIdentifier: "gain", name: "Gain", address: 3, min: 0, max: 2, unit: .linearGain, unitName: nil,
            flags: [.flag_IsReadable, .flag_IsWritable], valueStrings: nil, dependentParameters: nil)
        let tree = AUParameterTree.createTree(withChildren: [parameter])
        nonisolated(unsafe) let value = value
        tree.implementorValueObserver = { value.pointee = $1 }
        tree.implementorValueProvider = { _ in value.pointee }
        parameterTree = tree
    }

    override var inputBusses: AUAudioUnitBusArray { inputs }

    override var outputBusses: AUAudioUnitBusArray { outputs }

    override var internalRenderBlock: AUInternalRenderBlock {
        nonisolated(unsafe) let value = value
        return { _, time, frames, _, output, events, pull in
            var event = events
            while let next = event {
                if next.pointee.head.eventType == .parameter { value.pointee = next.pointee.parameter.value }
                event = UnsafePointer(next.pointee.head.next)
            }
            guard let pull else { return kAudioUnitErr_NoConnection }
            var flags = AudioUnitRenderActionFlags()
            let status = pull(&flags, time, frames, 0, output)
            guard status == noErr else { return status }
            for buffer in UnsafeMutableAudioBufferListPointer(output) {
                let samples = buffer.mData!.assumingMemoryBound(to: Float.self)
                for frame in 0..<Int(frames) { samples[frame] *= value.pointee }
            }
            return noErr
        }
    }
}
