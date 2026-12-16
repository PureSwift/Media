import Foundation

/// Each input uses the regular unit converter for its format, rate and
/// connection. Mix in float, then let the output converter pack the result.
final class MixingUnit: AudioUnitInstance, @unchecked Sendable {
    private final class Input {
        let unit: AudioUnitInstance
        var gain: DeviceGain
        var pan: DeviceGain
        var enabled = DeviceGain()
        var rate: Float = 1

        init(_ component: AudioUnitComponent, spatial: Bool, stereo: Bool) {
            unit = AudioUnitInstance(component)
            gain = DeviceGain(value: spatial ? 0 : 1)
            pan = DeviceGain(value: stereo ? 0.5 : 0)
        }
    }

    private var inputs: [Input] = []
    private var subtype: UInt32 { component.description.componentSubType }
    private var spatial: Bool { subtype == kAudioUnitSubType_3DMixer || subtype == kAudioUnitSubType_SpatialMixer }
    private var stereo: Bool { subtype == kAudioUnitSubType_StereoMixer }
    private var speedOnly: Bool { subtype == kAudioUnitSubType_Varispeed }
    private var master = DeviceGain()
    private var mixFormat: AudioStreamBasicDescription {
        .linearPCM(rate: outputFormat.mSampleRate, channels: outputFormat.mChannelsPerFrame, bits: 32, float: true)
    }

    override init(_ component: AudioUnitComponent) {
        super.init(component)
        if spatial { master.value = 0 }
        var callback = AURenderCallbackStruct(inputProc: { [weak self] _, flags, time, _, frames, data in
            guard let self, let data else { return kAudio_ParamError }
            return self.mix(flags, time, frames, data)
        }, inputProcRefCon: nil)
        _ = super.setProperty(kAudioUnitProperty_SetRenderCallback, kAudioUnitScope_Input, 0, &callback,
                              UInt32(MemoryLayout<AURenderCallbackStruct>.size))
        _ = resize(speedOnly ? 1 : 8)
    }

    private func resize(_ count: Int) -> OSStatus {
        guard count <= 128 else { return kAudioUnitErr_InvalidPropertyValue }
        if count < inputs.count { inputs.removeLast(inputs.count - count) }
        while inputs.count < count {
            let input = Input(component, spatial: spatial, stereo: stereo)
            inputs.append(input)
            if isInitialized {
                let status = input.unit.initialize()
                if status != noErr { inputs.removeLast(); return status }
            }
        }
        return configure()
    }

    private func configure() -> OSStatus {
        var format = mixFormat
        let bytes = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        var status = super.setProperty(kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input, 0, &format, bytes)
        guard status == noErr else { return status }
        for input in inputs {
            var limit = maximumFrames
            status = input.unit.setProperty(kAudioUnitProperty_MaximumFramesPerSlice, kAudioUnitScope_Global, 0, &limit, 4)
            guard status == noErr else { return status }
            status = input.unit.setProperty(kAudioUnitProperty_StreamFormat, kAudioUnitScope_Output, 0, &format, bytes)
            guard status == noErr else { return status }
        }
        return noErr
    }

    override func initialize() -> OSStatus {
        lock.lock()
        defer { lock.unlock() }
        for input in inputs {
            let status = input.unit.initialize()
            if status != noErr { _ = uninitialize(); return status }
        }
        let status = super.initialize()
        if status != noErr { _ = uninitialize() }
        return status
    }

    override func uninitialize() -> OSStatus {
        lock.lock()
        defer { lock.unlock() }
        _ = reset(kAudioUnitScope_Global, 0)
        for input in inputs { _ = input.unit.uninitialize() }
        return super.uninitialize()
    }

    override func reset(_ scope: UInt32, _ element: UInt32) -> OSStatus {
        lock.lock()
        defer { lock.unlock() }
        master.reset()
        for input in inputs {
            input.gain.reset()
            input.pan.reset()
            input.enabled.reset()
            _ = input.unit.reset(scope, 0)
        }
        return super.reset(scope, element)
    }

    override func property(_ id: UInt32, _ scope: UInt32, _ element: UInt32) -> (OSStatus, [UInt8], Bool) {
        lock.lock()
        defer { lock.unlock() }
        if id == kAudioUnitProperty_ParameterInfo {
            var info = AudioUnitParameterInfo()
            info.flags = [.flag_IsReadable, .flag_IsWritable]
            let name: String
            if speedOnly && scope == kAudioUnitScope_Global && element == 1 {
                name = "Playback Cents"
                info.unit = .cents
                info.minValue = -2400
                info.maxValue = 2400
            } else if (speedOnly && scope == kAudioUnitScope_Global && element == 0) ||
                      (spatial && scope == kAudioUnitScope_Input && element == 4) {
                name = "Playback Rate"
                info.unit = .rate
                info.minValue = 0.25
                info.maxValue = 4
                info.defaultValue = 1
            } else {
                guard !speedOnly && (scope == kAudioUnitScope_Input || scope == kAudioUnitScope_Output) else {
                    return (kAudioUnitErr_InvalidParameter, [], false)
                }
                info.flags.insert(.flag_CanRamp)
                if element == (spatial ? 3 : 0) {
                    name = spatial ? "Gain" : "Volume"
                    info.unit = spatial ? .decibels : .linearGain
                    info.minValue = spatial ? -120 : 0
                    info.maxValue = spatial ? 20 : 1
                    info.defaultValue = spatial ? 0 : 1
                } else if scope == kAudioUnitScope_Input && element == (spatial ? 0 : stereo ? 1 : 2) {
                    name = spatial ? "Azimuth" : "Pan"
                    info.unit = spatial ? .degrees : .pan
                    info.minValue = spatial ? -180 : stereo ? 0 : -1
                    info.maxValue = spatial ? 180 : 1
                    info.defaultValue = stereo ? 0.5 : 0
                } else if scope == kAudioUnitScope_Input && !spatial && !stereo && element == 1 {
                    name = "Enable"
                    info.unit = .boolean
                    info.maxValue = 1
                    info.defaultValue = 1
                } else { return (kAudioUnitErr_InvalidParameter, [], false) }
            }
            withUnsafeMutableBytes(of: &info.name) { $0.copyBytes(from: name.utf8) }
            return (noErr, AudioQueue.bytes(info), false)
        }
        if id == kAudioUnitProperty_ParameterList {
            let ids: [UInt32]
            if speedOnly { ids = scope == kAudioUnitScope_Global ? [0, 1] : [] }
            else if scope == kAudioUnitScope_Output { ids = [spatial ? 3 : 0] }
            else if scope == kAudioUnitScope_Input { ids = spatial ? [0, 3, 4] : stereo ? [0, 1] : [0, 1, 2] }
            else { ids = [] }
            return (noErr, ids.flatMap { AudioQueue.bytes($0) }, false)
        }
        if scope == kAudioUnitScope_Input {
            if id == kAudioUnitProperty_ElementCount { return (noErr, AudioQueue.bytes(UInt32(inputs.count)), !speedOnly) }
            guard Int(element) < inputs.count else { return (kAudioUnitErr_InvalidElement, [], false) }
            return inputs[Int(element)].unit.property(id, scope, 0)
        }
        return super.property(id, scope, element)
    }

    override func setProperty(_ id: UInt32, _ scope: UInt32, _ element: UInt32, _ data: UnsafeRawPointer?, _ size: UInt32) -> OSStatus {
        lock.lock()
        defer { lock.unlock() }
        if scope == kAudioUnitScope_Input {
            if id == kAudioUnitProperty_ElementCount {
                guard !speedOnly else { return kAudioUnitErr_PropertyNotWritable }
                guard let data, size >= 4 else { return kAudio_ParamError }
                return resize(Int(data.loadUnaligned(as: UInt32.self)))
            }
            guard Int(element) < inputs.count else { return kAudioUnitErr_InvalidElement }
            let unit = inputs[Int(element)].unit
            if id == kAudioUnitProperty_SetRenderCallback, let data, size >= MemoryLayout<AURenderCallbackStruct>.size {
                var callback = data.assumingMemoryBound(to: AURenderCallbackStruct.self).pointee
                if let proc = callback.inputProc {
                    callback.inputProc = { user, flags, time, _, frames, list in proc(user, flags, time, element, frames, list) }
                }
                return unit.setProperty(id, scope, 0, &callback, size)
            }
            return unit.setProperty(id, scope, 0, data, size)
        }
        let status = super.setProperty(id, scope, element, data, size)
        if status == noErr, [kAudioUnitProperty_StreamFormat, kAudioUnitProperty_SampleRate,
                             kAudioUnitProperty_MaximumFramesPerSlice].contains(id) { return configure() }
        return status
    }

    private func control(_ id: UInt32, _ scope: UInt32, _ element: UInt32, _ body: (inout DeviceGain) -> Void) -> OSStatus {
        guard !speedOnly else { return kAudioUnitErr_InvalidParameter }
        if scope == kAudioUnitScope_Output, element == 0, id == (spatial ? 3 : 0) { body(&master); return noErr }
        guard scope == kAudioUnitScope_Input, Int(element) < inputs.count else { return kAudioUnitErr_InvalidElement }
        let input = inputs[Int(element)]
        if id == (spatial ? 3 : 0) { body(&input.gain) }
        else if id == (spatial ? 0 : stereo ? 1 : 2) { body(&input.pan) }
        else if !stereo && !spatial && id == 1 { body(&input.enabled) }
        else { return kAudioUnitErr_InvalidParameter }
        return noErr
    }

    private func rateInput(_ id: UInt32, _ scope: UInt32, _ element: UInt32) -> Input? {
        if speedOnly && scope == kAudioUnitScope_Global && element == 0 && id <= 1 { return inputs.first }
        if spatial && scope == kAudioUnitScope_Input && id == 4 && Int(element) < inputs.count { return inputs[Int(element)] }
        return nil
    }

    override func getParameter(_ id: UInt32, _ scope: UInt32, _ element: UInt32, _ value: UnsafeMutablePointer<Float>) -> OSStatus {
        lock.lock()
        defer { lock.unlock() }
        if let input = rateInput(id, scope, element) {
            value.pointee = id == 1 ? 1200 * log2(input.rate) : input.rate
            return noErr
        }
        return control(id, scope, element) { value.pointee = $0.value }
    }

    override func setParameter(_ id: UInt32, _ scope: UInt32, _ element: UInt32, _ value: Float, offset: UInt32) -> OSStatus {
        lock.lock()
        defer { lock.unlock() }
        guard value.isFinite else { return kAudioUnitErr_InvalidParameter }
        if let input = rateInput(id, scope, element) {
            guard offset == 0 else { return kAudioUnitErr_InvalidParameter }
            let rate = id == 1 ? pow(2, value / 1200) : value
            let status = input.unit.setSpeed(Double(rate))
            if status == noErr { input.rate = rate }
            return status
        }
        return control(id, scope, element) {
            if offset == 0 { $0 = DeviceGain(value: value) }
            else { $0.enqueue(offset: Int64(offset), duration: 0, start: value, end: value) }
        }
    }

    override func schedule(_ events: UnsafeBufferPointer<AudioUnitParameterEvent>) -> OSStatus {
        lock.lock()
        defer { lock.unlock() }
        for event in events {
            let status = control(event.parameter, event.scope, event.element) { $0.schedule(event) }
            if status != noErr { return status }
        }
        return noErr
    }

    private func mix(_ flags: UnsafeMutablePointer<AudioUnitRenderActionFlags>, _ time: UnsafePointer<AudioTimeStamp>,
                     _ frames: UInt32, _ data: UnsafeMutablePointer<AudioBufferList>) -> OSStatus {
        guard let format = PCMFormat(mixFormat) else { return kAudioUnitErr_FormatNotSupported }
        let channels = format.channels
        var samples = [Float](repeating: 0, count: Int(frames) * channels)
        var list = AudioBufferList(mNumberBuffers: 1, mBuffers: AudioBuffer())
        for input in inputs {
            list.mBuffers = AudioBuffer()
            let status = input.unit.render(flags, time, bus: 0, frames: frames, &list)
            if status == kAudioUnitErr_NoConnection { continue }
            guard status == noErr else { return status }
            guard let bytes = list.mBuffers.mData, Int(list.mBuffers.mDataByteSize) >= samples.count * 4 else { return kAudio_ParamError }
            let source = bytes.assumingMemoryBound(to: Float.self)
            for frame in 0..<Int(frames) {
                let volume = input.gain.next(), pan = input.pan.next()
                if input.enabled.next() == 0 { continue }
                let gain = spatial ? pow(10, volume / 20) : volume
                let balance = spatial ? sin(pan * .pi / 180) : stereo ? pan * 2 - 1 : pan
                for channel in 0..<channels {
                    let scale = channels == 2 ? min(1, max(0, 1 + (channel == 0 ? -balance : balance))) : 1
                    let index = frame * channels + channel
                    samples[index] += source[index] * gain * scale
                }
            }
        }
        for frame in 0..<Int(frames) {
            let level = master.next()
            let scale = spatial ? pow(10, level / 20) : level
            for channel in 0..<channels { samples[frame * channels + channel] *= scale }
        }
        format.write(samples[...], to: UnsafeMutableAudioBufferListPointer(data))
        return noErr
    }
}
