import AudioToolbox
import Foundation
import Testing

/// What Apple's output and converter audio units do, by Apple's
/// AudioToolbox on its platforms, and by this package's on Linux, where
/// they play through SDL's dummy driver.
@Suite(.serialized) struct AudioUnitConformanceTests {

    init() {
        #if os(Linux)
        setenv("SDL_AUDIO_DRIVER", "dummy", 1)
        #endif
    }

    private static func pcm(_ rate: Double = 44100, _ channels: UInt32 = 2, float: Bool = false, bits: UInt32 = 16,
                            interleaved: Bool = true) -> AudioStreamBasicDescription {
        var flags: AudioFormatFlags = (float ? kAudioFormatFlagIsFloat : kAudioFormatFlagIsSignedInteger) | kAudioFormatFlagIsPacked
        if !interleaved { flags |= kAudioFormatFlagIsNonInterleaved }
        let bytes = interleaved ? bits / 8 * channels : bits / 8
        return AudioStreamBasicDescription(
            mSampleRate: rate, mFormatID: kAudioFormatLinearPCM, mFormatFlags: flags, mBytesPerPacket: bytes, mFramesPerPacket: 1,
            mBytesPerFrame: bytes, mChannelsPerFrame: channels, mBitsPerChannel: bits, mReserved: 0
        )
    }

    private static let size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)

    private func description(_ subType: OSType, type: OSType = kAudioUnitType_Output) -> AudioComponentDescription {
        AudioComponentDescription(componentType: type, componentSubType: subType, componentManufacturer: kAudioUnitManufacturer_Apple,
                                  componentFlags: 0, componentFlagsMask: 0)
    }

    private func make(_ subType: OSType, type: OSType = kAudioUnitType_Output) throws -> AudioUnit {
        var wanted = description(subType, type: type)
        let component = try #require(AudioComponentFindNext(nil, &wanted))
        var unit: AudioUnit?
        #expect(AudioComponentInstanceNew(component, &unit) == noErr)
        return try #require(unit)
    }

    private func format(_ unit: AudioUnit, _ scope: AudioUnitScope, _ element: AudioUnitElement = 0) -> (OSStatus, AudioStreamBasicDescription) {
        var format = AudioStreamBasicDescription()
        var size = Self.size
        let status = AudioUnitGetProperty(unit, kAudioUnitProperty_StreamFormat, scope, element, &format, &size)
        return (status, format)
    }

    private func set(_ unit: AudioUnit, _ format: AudioStreamBasicDescription, _ scope: AudioUnitScope, _ element: AudioUnitElement = 0) -> OSStatus {
        var format = format
        return AudioUnitSetProperty(unit, kAudioUnitProperty_StreamFormat, scope, element, &format, Self.size)
    }

    private func uint32(_ unit: AudioUnit, _ id: AudioUnitPropertyID, _ scope: AudioUnitScope = kAudioUnitScope_Global) -> (OSStatus, UInt32) {
        var value: UInt32 = 0
        var size = UInt32(4)
        let status = AudioUnitGetProperty(unit, id, scope, 0, &value, &size)
        return (status, value)
    }

    // MARK: Components

    @Test func itFindsApplesUnits() throws {
        let units: [(OSType, OSType, String)] = [
            (kAudioUnitType_Output, kAudioUnitSubType_DefaultOutput, "Apple: DefaultOutputUnit"),
            (kAudioUnitType_Output, kAudioUnitSubType_SystemOutput, "Apple: SystemOutputUnit"),
            (kAudioUnitType_Output, kAudioUnitSubType_GenericOutput, "Apple: GenericOutput"),
            (kAudioUnitType_Output, kAudioUnitSubType_HALOutput, "Apple: AudioDeviceOutput"),
            (kAudioUnitType_FormatConverter, kAudioUnitSubType_AUConverter, "Apple: AUConverter"),
        ]
        for (type, subType, name) in units {
            var wanted = description(subType, type: type)
            #expect(AudioComponentCount(&wanted) == 1)
            let component = try #require(AudioComponentFindNext(nil, &wanted))
            var found: Unmanaged<CFString>?
            #expect(AudioComponentCopyName(component, &found) == noErr)
            #expect(found?.takeRetainedValue() as String? == name)
            var described = AudioComponentDescription()
            #expect(AudioComponentGetDescription(component, &described) == noErr)
            #expect(described.componentType == type)
            #expect(described.componentSubType == subType)
            #expect(described.componentManufacturer == kAudioUnitManufacturer_Apple)
            #expect(AudioComponentFindNext(component, &wanted) == nil)
        }
        // Any output unit: the default, generic and device outputs among them.
        var outputs = AudioComponentDescription(componentType: kAudioUnitType_Output, componentSubType: 0, componentManufacturer: 0,
                                                componentFlags: 0, componentFlagsMask: 0)
        var subTypes: [OSType] = []
        var component: AudioComponent?
        while let next = AudioComponentFindNext(component, &outputs) {
            var described = AudioComponentDescription()
            AudioComponentGetDescription(next, &described)
            subTypes.append(described.componentSubType)
            component = next
        }
        #expect(Set(subTypes).isSuperset(of: [kAudioUnitSubType_DefaultOutput, kAudioUnitSubType_GenericOutput, kAudioUnitSubType_HALOutput,
                                               kAudioUnitSubType_SystemOutput]))
        #expect(subTypes == subTypes.sorted())
    }

    // MARK: Formats

    @Test func itStartsWithCanonicalFormats() throws {
        let canonical = Self.pcm(float: true, bits: 32, interleaved: false)
        for (type, subType) in [(kAudioUnitType_Output, kAudioUnitSubType_GenericOutput), (kAudioUnitType_FormatConverter, kAudioUnitSubType_AUConverter)] {
            let unit = try make(subType, type: type)
            defer { AudioComponentInstanceDispose(unit) }
            for scope in [kAudioUnitScope_Input, kAudioUnitScope_Output, kAudioUnitScope_Global] {
                let (status, found) = format(unit, scope)
                #expect(status == noErr)
                #expect(found.mSampleRate == 44100)
                #expect(found.mFormatFlags == canonical.mFormatFlags)
                #expect(found.mBytesPerFrame == 4)
                #expect(found.mChannelsPerFrame == 2)
                #expect(found.mBitsPerChannel == 32)
            }
            #expect(uint32(unit, kAudioUnitProperty_MaximumFramesPerSlice) == (noErr, 1156))
            #expect(uint32(unit, kAudioUnitProperty_ElementCount, kAudioUnitScope_Input) == (noErr, 1))
            #expect(uint32(unit, kAudioUnitProperty_ElementCount, kAudioUnitScope_Output) == (noErr, 1))
        }
        let output = try make(kAudioUnitSubType_DefaultOutput)
        defer { AudioComponentInstanceDispose(output) }
        #expect(format(output, kAudioUnitScope_Input).1.mFormatFlags == canonical.mFormatFlags)
        // The device's side: interleaved float.
        let device = format(output, kAudioUnitScope_Output).1
        #expect(device.mFormatFlags == kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked)
        #expect(device.mBitsPerChannel == 32)
        #expect(device.mSampleRate > 0)
        #expect(uint32(output, kAudioUnitProperty_MaximumFramesPerSlice) == (noErr, 512))
    }

    @Test func itRefusesWhatItHasnt() throws {
        let unit = try make(kAudioUnitSubType_GenericOutput)
        defer { AudioComponentInstanceDispose(unit) }
        #expect(format(unit, kAudioUnitScope_Input, 1).0 == kAudioUnitErr_InvalidElement)
        #expect(format(unit, kAudioUnitScope_Output, 1).0 == kAudioUnitErr_InvalidElement)
        #expect(uint32(unit, 0x7A7A_7A7A).0 == kAudioUnitErr_InvalidProperty)
        #expect(uint32(unit, kAudioUnitProperty_MaximumFramesPerSlice, 9).0 == kAudioUnitErr_InvalidScope)
        #expect(uint32(unit, kAudioOutputUnitProperty_EnableIO, kAudioUnitScope_Output).0 == kAudioUnitErr_InvalidProperty)
        #expect(uint32(unit, kAudioOutputUnitProperty_IsRunning) == (noErr, 0))
        var volume: AudioUnitParameterValue = -1
        #expect(AudioUnitGetParameter(unit, kHALOutputParam_Volume, kAudioUnitScope_Global, 0, &volume) == kAudioUnitErr_InvalidParameter)

        var aac = AudioStreamBasicDescription()
        aac.mSampleRate = 44100
        aac.mFormatID = kAudioFormatMPEG4AAC
        aac.mFramesPerPacket = 1024
        aac.mChannelsPerFrame = 2
        #expect(set(unit, aac, kAudioUnitScope_Input) == kAudioUnitErr_FormatNotSupported)
        #expect(set(unit, Self.pcm(), kAudioUnitScope_Input, 1) == kAudioUnitErr_InvalidElement)
        var short = Self.pcm()
        #expect(AudioUnitSetProperty(unit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input, 0, &short, 8) == kAudioUnitErr_InvalidPropertyValue)

        var size: UInt32 = 0
        var writable: DarwinBoolean = false
        #expect(AudioUnitGetPropertyInfo(unit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input, 0, &size, &writable) == noErr)
        #expect(size == 40)
        #expect(writable.boolValue)
        #expect(AudioUnitGetPropertyInfo(unit, kAudioUnitProperty_SetRenderCallback, kAudioUnitScope_Input, 0, &size, &writable) == noErr)
        #expect(size == UInt32(MemoryLayout<AURenderCallbackStruct>.size))
        #expect(writable.boolValue)

        let converter = try make(kAudioUnitSubType_AUConverter, type: kAudioUnitType_FormatConverter)
        defer { AudioComponentInstanceDispose(converter) }
        #expect(uint32(converter, kAudioOutputUnitProperty_IsRunning).0 == kAudioUnitErr_InvalidProperty)
        #expect(AudioOutputUnitStart(converter) == unimpErr)

        let output = try make(kAudioUnitSubType_DefaultOutput)
        defer { AudioComponentInstanceDispose(output) }
        #expect(AudioUnitGetParameter(output, kHALOutputParam_Volume, kAudioUnitScope_Global, 0, &volume) == noErr)
        #expect(volume == 1)
    }

    @Test func itsFormatsCanChangeOnceInitialized() throws {
        let unit = try make(kAudioUnitSubType_GenericOutput)
        defer { AudioComponentInstanceDispose(unit) }
        #expect(AudioUnitInitialize(unit) == noErr)
        #expect(AudioUnitInitialize(unit) == noErr)
        #expect(set(unit, Self.pcm(22050, 1), kAudioUnitScope_Input) == noErr)
        var frames: UInt32 = 512
        #expect(AudioUnitSetProperty(unit, kAudioUnitProperty_MaximumFramesPerSlice, kAudioUnitScope_Global, 0, &frames, 4) == noErr)
        #expect(uint32(unit, kAudioUnitProperty_MaximumFramesPerSlice) == (noErr, 512))
        #expect(AudioUnitUninitialize(unit) == noErr)
    }

    // MARK: Rendering

    /// The input a render callback gives: frames numbered from where the
    /// last left off, negated on a second channel; and what it was asked.
    final class Source: @unchecked Sendable {
        let format: AudioStreamBasicDescription
        var next = 0
        var asks: [String] = []
        var pointers: [UnsafeMutableRawPointer?] = []
        var fails: OSStatus = noErr

        init(_ format: AudioStreamBasicDescription) {
            self.format = format
        }
    }

    private static let render: AURenderCallback = { refCon, flags, time, bus, frames, data in
        let source = Unmanaged<Source>.fromOpaque(refCon).takeUnretainedValue()
        let buffers = UnsafeMutableAudioBufferListPointer(data!)
        var ask = "bus \(bus) frames \(frames) at \(Int(time.pointee.mSampleTime)) flags \(flags.pointee.rawValue)"
        for buffer in buffers { ask += " [\(buffer.mNumberChannels) \(buffer.mDataByteSize)]" }
        source.asks.append(ask)
        source.pointers = buffers.map(\.mData)
        guard source.fails == noErr else { return source.fails }
        let channels = Int(source.format.mChannelsPerFrame)
        let interleaved = source.format.mFormatFlags & kAudioFormatFlagIsNonInterleaved == 0
        let float = source.format.mFormatFlags & kAudioFormatFlagIsFloat != 0
        for frame in 0..<Int(frames) {
            for channel in 0..<channels {
                let value = (source.next + frame) * (channel == 0 ? 1 : -1)
                let index = interleaved ? frame * channels + channel : frame
                let buffer = buffers[interleaved ? 0 : channel].mData!
                if float {
                    buffer.assumingMemoryBound(to: Float.self)[index] = Float(value) / 32768
                } else {
                    buffer.assumingMemoryBound(to: Int16.self)[index] = Int16(value)
                }
            }
        }
        source.next += Int(frames)
        return noErr
    }

    /// A unit of `subType` from `input` to `output`, given by a source.
    private func renderer(_ input: AudioStreamBasicDescription?, _ output: AudioStreamBasicDescription?,
                          subType: OSType = kAudioUnitSubType_GenericOutput) throws -> (AudioUnit, Source) {
        let type = subType == kAudioUnitSubType_AUConverter ? kAudioUnitType_FormatConverter : kAudioUnitType_Output
        let unit = try make(subType, type: type)
        if let input { #expect(set(unit, input, kAudioUnitScope_Input) == noErr) }
        if let output { #expect(set(unit, output, kAudioUnitScope_Output) == noErr) }
        let source = Source(input ?? format(unit, kAudioUnitScope_Input).1)
        var callback = AURenderCallbackStruct(inputProc: Self.render, inputProcRefCon: Unmanaged.passRetained(source).toOpaque())
        #expect(AudioUnitSetProperty(unit, kAudioUnitProperty_SetRenderCallback, kAudioUnitScope_Input, 0, &callback,
                                     UInt32(MemoryLayout<AURenderCallbackStruct>.size)) == noErr)
        return (unit, source)
    }

    /// Output buffers for `frames` frames of the unit's output, or none.
    final class Output {
        let list: UnsafeMutableAudioBufferListPointer
        let storage: [UnsafeMutableRawPointer]
        let format: AudioStreamBasicDescription
        let frames: Int

        init(_ format: AudioStreamBasicDescription, frames: Int, given: Bool = true) {
            self.format = format
            self.frames = frames
            let planar = format.mFormatFlags & kAudioFormatFlagIsNonInterleaved != 0
            let count = planar ? Int(format.mChannelsPerFrame) : 1
            list = AudioBufferList.allocate(maximumBuffers: count)
            storage = (0..<count).map { _ in UnsafeMutableRawPointer.allocate(byteCount: max(frames * Int(format.mBytesPerFrame), 1), alignment: 16) }
            for index in 0..<count {
                list[index] = AudioBuffer(mNumberChannels: planar ? 1 : format.mChannelsPerFrame, mDataByteSize: UInt32(frames * Int(format.mBytesPerFrame)),
                                          mData: given ? storage[index] : nil)
            }
        }

        deinit {
            free(list.unsafeMutablePointer)
            for pointer in storage { pointer.deallocate() }
        }

        /// Gives the buffers their whole sizes again, which a render cuts to
        /// what it rendered.
        func restore() {
            for index in list.indices { list[index].mDataByteSize = UInt32(frames * Int(format.mBytesPerFrame)) }
        }

        /// A buffer's samples, as 16-bit values.
        func samples(_ index: Int = 0) -> [Int] {
            let buffer = list[index]
            guard let data = buffer.mData else { return [] }
            if format.mFormatFlags & kAudioFormatFlagIsFloat != 0 {
                return (0..<(Int(buffer.mDataByteSize) / 4)).map { Int((data.assumingMemoryBound(to: Float.self)[$0] * 32768).rounded()) }
            }
            return (0..<(Int(buffer.mDataByteSize) / 2)).map { Int(data.assumingMemoryBound(to: Int16.self)[$0]) }
        }
    }

    private func pull(_ unit: AudioUnit, _ output: Output, at time: Double, _ frames: UInt32) -> OSStatus {
        var stamp = AudioTimeStamp()
        stamp.mSampleTime = time
        stamp.mFlags = .sampleTimeValid
        var flags = AudioUnitRenderActionFlags()
        return AudioUnitRender(unit, &flags, &stamp, 0, frames, output.list.unsafeMutablePointer)
    }

    @Test func itNeedsInitializingToRender() throws {
        let (unit, _) = try renderer(nil, nil)
        defer { AudioComponentInstanceDispose(unit) }
        let output = Output(format(unit, kAudioUnitScope_Output).1, frames: 64)
        #expect(pull(unit, output, at: 0, 64) == kAudioUnitErr_Uninitialized)
        // The generic output says it runs, without a device.
        #expect(AudioOutputUnitStart(unit) == noErr)
        #expect(uint32(unit, kAudioOutputUnitProperty_IsRunning) == (noErr, 1))
        AudioOutputUnitStop(unit)

        let device = try make(kAudioUnitSubType_DefaultOutput)
        defer { AudioComponentInstanceDispose(device) }
        #expect(AudioOutputUnitStart(device) == kAudioUnitErr_Uninitialized)
    }

    @Test func itRendersIntoTheCallersBuffersWhenNothingConverts() throws {
        let (unit, source) = try renderer(nil, nil)
        defer { AudioComponentInstanceDispose(unit) }
        #expect(AudioUnitInitialize(unit) == noErr)
        let output = Output(format(unit, kAudioUnitScope_Output).1, frames: 100)
        #expect(pull(unit, output, at: 0, 64) == noErr)
        #expect(output.list[0].mDataByteSize == 256)
        output.restore()
        #expect(pull(unit, output, at: 64, 100) == noErr)
        #expect(source.asks == ["bus 0 frames 64 at 0 flags 0 [1 256] [1 256]", "bus 0 frames 100 at 64 flags 0 [1 400] [1 400]"])
        #expect(source.pointers == output.storage.map { Optional($0) })
        #expect(output.samples(0) == Array(64..<164))
        #expect(output.samples(1) == (64..<164).map { -$0 })
        #expect(output.list[0].mData == output.storage[0])
    }

    @Test func itGivesBuffersOfItsOwnWhenGivenNone() throws {
        let (unit, _) = try renderer(nil, nil)
        defer { AudioComponentInstanceDispose(unit) }
        AudioUnitInitialize(unit)
        let output = Output(format(unit, kAudioUnitScope_Output).1, frames: 64, given: false)
        #expect(pull(unit, output, at: 0, 64) == noErr)
        #expect(output.list[0].mData != nil)
        #expect(output.list[0].mData != output.storage[0])
        #expect(output.samples(0) == Array(0..<64))
    }

    @Test func itConvertsItsInput() throws {
        // Mono to stereo: each channel the mono.
        do {
            let (unit, source) = try renderer(Self.pcm(44100, 1), Self.pcm())
            defer { AudioComponentInstanceDispose(unit) }
            #expect(AudioUnitInitialize(unit) == noErr)
            let output = Output(Self.pcm(), frames: 64)
            #expect(pull(unit, output, at: 0, 64) == noErr)
            #expect(source.asks == ["bus 0 frames 64 at 0 flags 0 [1 128]"])
            #expect(output.samples() == (0..<64).flatMap { [$0, $0] })
        }
        // Stereo to mono: the first channel.
        do {
            let (unit, _) = try renderer(Self.pcm(), Self.pcm(44100, 1))
            defer { AudioComponentInstanceDispose(unit) }
            AudioUnitInitialize(unit)
            let output = Output(Self.pcm(44100, 1), frames: 64)
            #expect(pull(unit, output, at: 0, 64) == noErr)
            #expect(output.samples() == Array(0..<64))
        }
        // 16-bit mono to the canonical float, through the converter unit.
        do {
            let (unit, source) = try renderer(Self.pcm(44100, 1), nil, subType: kAudioUnitSubType_AUConverter)
            defer { AudioComponentInstanceDispose(unit) }
            AudioUnitInitialize(unit)
            let output = Output(format(unit, kAudioUnitScope_Output).1, frames: 64)
            #expect(pull(unit, output, at: 0, 64) == noErr)
            #expect(source.asks == ["bus 0 frames 64 at 0 flags 0 [1 128]"])
            #expect(output.samples(0) == Array(0..<64))
            #expect(output.samples(1) == Array(0..<64))
        }
    }

    @Test func itAsksForTheInputItsRateMakes() throws {
        let (unit, source) = try renderer(Self.pcm(22050, 1), nil)
        defer { AudioComponentInstanceDispose(unit) }
        #expect(AudioUnitInitialize(unit) == noErr)
        let output = Output(format(unit, kAudioUnitScope_Output).1, frames: 512)
        var time = 0.0
        for frames: UInt32 in [64, 100, 512] {
            output.restore()
            #expect(pull(unit, output, at: time, frames) == noErr)
            #expect(output.list[0].mDataByteSize == frames * 4)
            time += Double(frames)
        }
        #expect(source.asks == ["bus 0 frames 32 at 0 flags 0 [1 64]", "bus 0 frames 50 at 32 flags 0 [1 100]", "bus 0 frames 256 at 82 flags 0 [1 512]"])
    }

    @Test func itRefusesMoreThanASlice() throws {
        let (unit, _) = try renderer(nil, nil)
        defer { AudioComponentInstanceDispose(unit) }
        AudioUnitInitialize(unit)
        let output = Output(format(unit, kAudioUnitScope_Output).1, frames: 1157)
        #expect(pull(unit, output, at: 0, 1156) == noErr)
        #expect(pull(unit, output, at: 1156, 1157) == kAudioUnitErr_TooManyFramesToProcess)
    }

    @Test func itRefusesBuffersTooSmall() throws {
        for input in [nil, Self.pcm(44100, 1)] {
            let (unit, source) = try renderer(input, nil)
            defer { AudioComponentInstanceDispose(unit) }
            AudioUnitInitialize(unit)
            let output = Output(format(unit, kAudioUnitScope_Output).1, frames: 64)
            #expect(pull(unit, output, at: 0, 65) == kAudio_ParamError)
            #expect(source.asks.isEmpty)
        }
    }

    @Test func itPassesOnItsInputsFailure() throws {
        let (unit, source) = try renderer(nil, nil)
        defer { AudioComponentInstanceDispose(unit) }
        AudioUnitInitialize(unit)
        source.fails = -1234
        let output = Output(format(unit, kAudioUnitScope_Output).1, frames: 64)
        #expect(pull(unit, output, at: 0, 64) == -1234)
    }

    // MARK: Playing

    final class Events: @unchecked Sendable {
        private let lock = NSLock()
        private var events: [String] = []

        func add(_ event: String) { lock.withLock { events.append(event) } }

        func take() -> [String] {
            lock.withLock {
                defer { events.removeAll() }
                return events
            }
        }
    }

    @Test func itPlaysWhatItsAskedForOnTheDevice() throws {
        let (unit, source) = try renderer(Self.pcm(44100, 2, float: true, bits: 32), nil, subType: kAudioUnitSubType_DefaultOutput)
        defer { AudioComponentInstanceDispose(unit) }
        let events = Events()
        let listener: AudioUnitPropertyListenerProc = { refCon, unit, id, _, _ in
            var running: UInt32 = 0
            var size = UInt32(4)
            AudioUnitGetProperty(unit, id, kAudioUnitScope_Global, 0, &running, &size)
            Unmanaged<Events>.fromOpaque(refCon).takeUnretainedValue().add("running \(running)")
        }
        #expect(AudioUnitAddPropertyListener(unit, kAudioOutputUnitProperty_IsRunning, listener, Unmanaged.passUnretained(events).toOpaque()) == noErr)
        #expect(AudioUnitInitialize(unit) == noErr)
        #expect(AudioOutputUnitStart(unit) == noErr)
        let end = Date().addingTimeInterval(2)
        while source.next < 4410, Date() < end { Thread.sleep(forTimeInterval: 0.01) }
        #expect(source.next >= 4410)
        #expect(uint32(unit, kAudioOutputUnitProperty_IsRunning) == (noErr, 1))
        #expect(AudioOutputUnitStop(unit) == noErr)
        #expect(uint32(unit, kAudioOutputUnitProperty_IsRunning) == (noErr, 0))
        Thread.sleep(forTimeInterval: 0.1)
        #expect(events.take() == ["running 1", "running 0"])
    }
}
