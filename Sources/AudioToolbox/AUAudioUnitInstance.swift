import CoreAudioTypes
import CoreVideo
import Foundation

/// A version 2 unit over an `AUAudioUnit` of a registered subclass, as
/// Apple's gives: so it can be in a graph, or opened as a component.
final class AUAudioUnitInstance: ComponentInstance, @unchecked Sendable {

    private let audioUnit: AUAudioUnit
    private let lock = NSRecursiveLock()
    private var block: AURenderBlock?
    private var callbacks: [UInt32: AURenderCallbackStruct] = [:]
    private var listeners: [(id: AudioUnitPropertyID, proc: AudioUnitPropertyListenerProc, userData: UnsafeMutableRawPointer?)] = []
    private var notifies: [(proc: AURenderCallback, userData: UnsafeMutableRawPointer?)] = []
    private var lastRenderError: OSStatus = noErr

    /// The parameters by the ID a version 2 unit has for them: the address
    /// if it fits.
    private lazy var parameters: [(id: AudioUnitParameterID, parameter: AUParameter)] = {
        var used: Set<AudioUnitParameterID> = []
        return (audioUnit.parameterTree?.allParameters ?? []).map { parameter in
            var id = AudioUnitParameterID(truncatingIfNeeded: parameter.address ^ parameter.address >> 32)
            while !used.insert(id).inserted { id &+= 1 }
            return (id, parameter)
        }
    }()

    init(_ component: AudioUnitComponent, _ audioUnit: AUAudioUnit) {
        self.audioUnit = audioUnit
        super.init(component)
    }

    override func canDo(_ selector: Int16) -> Bool {
        switch Int(selector) {
        case 1...7, 9...11, 14...18: true
        default: false
        }
    }

    private static func status(_ error: any Error) -> OSStatus {
        let error = error as NSError
        return error.domain == NSOSStatusErrorDomain ? OSStatus(truncatingIfNeeded: error.code) : kAudioUnitErr_FailedInitialization
    }

    override func initialize() -> OSStatus {
        do {
            try audioUnit.allocateRenderResources()
        } catch {
            return Self.status(error)
        }
        let made = audioUnit.renderBlock
        lock.withLock { block = made }
        return noErr
    }

    override func uninitialize() -> OSStatus {
        lock.withLock { block = nil }
        if audioUnit.renderResourcesAllocated { audioUnit.deallocateRenderResources() }
        return noErr
    }

    override func reset(_ scope: AudioUnitScope, _ element: AudioUnitElement) -> OSStatus {
        audioUnit.reset()
        return noErr
    }

    override func dispose() -> OSStatus {
        _ = uninitialize()
        return super.dispose()
    }

    // MARK: Rendering

    override func render(_ flags: UnsafeMutablePointer<AudioUnitRenderActionFlags>, _ time: UnsafePointer<AudioTimeStamp>, bus: UInt32,
                         frames: UInt32, _ data: UnsafeMutablePointer<AudioBufferList>) -> OSStatus {
        let (block, callbacks, notifies) = lock.withLock { (self.block, self.callbacks, self.notifies) }
        guard let block else { return kAudioUnitErr_Uninitialized }
        guard bus < audioUnit.outputBusses.count else { return kAudioUnitErr_InvalidElement }
        guard frames <= audioUnit.maximumFramesToRender else { return kAudioUnitErr_TooManyFramesToProcess }
        func tell(_ action: AudioUnitRenderActionFlags) {
            for notify in notifies {
                var flags = action
                _ = notify.proc(notify.userData ?? UnsafeMutableRawPointer(bitPattern: 1)!, &flags, time, bus, frames, data)
            }
        }
        tell(.unitRenderAction_PreRender)
        let status = block(flags, time, frames, Int(bus), data) { flags, time, frames, bus, data in
            guard let callback = callbacks[UInt32(truncatingIfNeeded: bus)], let proc = callback.inputProc else { return kAudioUnitErr_NoConnection }
            return proc(callback.inputProcRefCon ?? UnsafeMutableRawPointer(bitPattern: 1)!, flags, time, UInt32(truncatingIfNeeded: bus), frames, data)
        }
        lock.withLock { lastRenderError = status }
        tell(status == noErr ? .unitRenderAction_PostRender : [.unitRenderAction_PostRender, .unitRenderAction_PostRenderError])
        return status
    }

    // MARK: Properties

    private func busses(_ scope: AudioUnitScope) -> AUAudioUnitBusArray? {
        switch scope {
        case kAudioUnitScope_Input: audioUnit.inputBusses
        case kAudioUnitScope_Output: audioUnit.outputBusses
        default: nil
        }
    }

    private func bus(_ scope: AudioUnitScope, _ element: AudioUnitElement) -> Result<AUAudioUnitBus, AudioComponentError> {
        guard let busses = busses(scope == kAudioUnitScope_Global ? kAudioUnitScope_Output : scope) else {
            return .failure(AudioComponentError(status: kAudioUnitErr_InvalidScope))
        }
        guard element < busses.count else { return .failure(AudioComponentError(status: kAudioUnitErr_InvalidElement)) }
        return .success(busses[Int(element)])
    }

    private func info(_ id: AudioUnitParameterID, _ parameter: AUParameter) -> AudioUnitParameterInfo {
        var info = AudioUnitParameterInfo()
        withUnsafeMutableBytes(of: &info.name) { $0.copyBytes(from: parameter.displayName.utf8.prefix($0.count - 1)) }
        // The caller's to release, as the flags say.
        info.cfNameString = .passRetained(parameter.displayName as NSString)
        info.minValue = parameter.minValue
        info.maxValue = parameter.maxValue
        info.defaultValue = parameter.value
        info.unit = parameter.unit
        info.flags = parameter.flags.union([.flag_HasCFNameString, .flag_CFNameRelease])
        return info
    }

    private func flag(_ value: Bool) -> [UInt8] { AudioQueue.bytes(UInt32(value ? 1 : 0)) }

    private func isObject(_ id: AudioUnitPropertyID) -> Bool {
        [kAudioUnitProperty_ClassInfo, kAudioUnitProperty_FactoryPresets, kAudioUnitProperty_ContextName, kAudioUnitProperty_ParameterValueStrings]
            .contains(id)
    }

    /// A property's bytes, and whether it's written; an object's retained.
    private func property(_ id: AudioUnitPropertyID, _ scope: AudioUnitScope, _ element: AudioUnitElement) -> (OSStatus, [UInt8], Bool) {
        func object(_ object: AnyObject?, _ writable: Bool) -> (OSStatus, [UInt8], Bool) {
            guard let object else { return (kAudioUnitErr_InvalidProperty, [], false) }
            return (noErr, AudioQueue.bytes(UnsafeRawPointer(Unmanaged.passRetained(object).toOpaque())), writable)
        }
        switch id {
        case kAudioUnitProperty_StreamFormat, kAudioUnitProperty_SampleRate:
            switch bus(scope, element) {
            case .failure(let error): return (error.status, [], false)
            case .success(let bus):
                let format = bus.format.streamDescription.pointee
                return (noErr, id == kAudioUnitProperty_SampleRate ? AudioQueue.bytes(format.mSampleRate) : AudioQueue.bytes(format), true)
            }
        case kAudioUnitProperty_ElementCount:
            if scope == kAudioUnitScope_Global { return (noErr, AudioQueue.bytes(UInt32(1)), false) }
            guard let busses = busses(scope) else { return (kAudioUnitErr_InvalidScope, [], false) }
            return (noErr, AudioQueue.bytes(UInt32(busses.count)), busses.isCountChangeable)
        case kAudioUnitProperty_SetRenderCallback:
            return (noErr, Array(repeating: 0, count: MemoryLayout<AURenderCallbackStruct>.size), true)
        case kAudioUnitProperty_MakeConnection:
            return (noErr, Array(repeating: 0, count: MemoryLayout<AudioUnitConnection>.size), true)
        case kAudioUnitProperty_ParameterList:
            return (noErr, scope == kAudioUnitScope_Global ? parameters.flatMap { AudioQueue.bytes($0.id) } : [], false)
        case kAudioUnitProperty_ParameterInfo:
            guard scope == kAudioUnitScope_Global, let (id, parameter) = parameters.first(where: { $0.id == element }) else {
                return (kAudioUnitErr_InvalidParameter, [], false)
            }
            return (noErr, AudioQueue.bytes(info(id, parameter)), false)
        case kAudioUnitProperty_ParameterValueStrings:
            return object(parameters.first { $0.id == element }?.parameter.valueStrings.map { $0.map { $0 as NSString } as NSArray }, false)
        case kAudioUnitProperty_MaximumFramesPerSlice: return (noErr, AudioQueue.bytes(audioUnit.maximumFramesToRender), true)
        case kAudioUnitProperty_Latency: return (noErr, AudioQueue.bytes(audioUnit.latency), false)
        case kAudioUnitProperty_TailTime: return (noErr, AudioQueue.bytes(audioUnit.tailTime), false)
        case kAudioUnitProperty_LastRenderError: return (noErr, AudioQueue.bytes(lock.withLock { lastRenderError }), false)
        case kAudioUnitProperty_BypassEffect: return (noErr, flag(audioUnit.shouldBypassEffect), true)
        case kAudioUnitProperty_OfflineRender: return (noErr, flag(audioUnit.isRenderingOffline), true)
        case kAudioUnitProperty_InPlaceProcessing: return (noErr, flag(audioUnit.canProcessInPlace), false)
        case kAudioUnitProperty_SupportsMPE: return (noErr, flag(audioUnit.supportsMPE), false)
        case kAudioUnitProperty_RenderQuality: return (noErr, AudioQueue.bytes(UInt32(clamping: audioUnit.renderQuality)), true)
        case kAudioUnitProperty_SupportedNumChannels:
            guard let pairs = audioUnit.channelCapabilities, !pairs.isEmpty else { return (kAudioUnitErr_InvalidProperty, [], false) }
            return (noErr, pairs.flatMap { AudioQueue.bytes($0.int16Value) }, false)
        case kAudioUnitProperty_ClassInfo: return object(audioUnit.fullState as NSDictionary?, true)
        case kAudioUnitProperty_ContextName: return object(audioUnit.contextName as NSString?, true)
        case kAudioUnitProperty_FactoryPresets: return object(audioUnit.factoryPresets as NSArray?, false)
        case kAudioUnitProperty_PresentPreset:
            let preset = audioUnit.currentPreset
            return (noErr, AudioQueue.bytes(AUPreset(presetNumber: Int32(clamping: preset?.number ?? -1),
                                                     presetName: .passRetained((preset?.name ?? "Untitled") as NSString))), true)
        default: return (kAudioUnitErr_InvalidProperty, [], false)
        }
    }

    /// Releases what reading a property for its size retained.
    private func release(_ id: AudioUnitPropertyID, _ bytes: [UInt8]) {
        if isObject(id) {
            let pointer = bytes.withUnsafeBytes { $0.loadUnaligned(as: UnsafeRawPointer.self) }
            Unmanaged<AnyObject>.fromOpaque(pointer).release()
        } else if id == kAudioUnitProperty_PresentPreset {
            bytes.withUnsafeBytes { $0.loadUnaligned(as: AUPreset.self) }.presetName?.release()
        } else if id == kAudioUnitProperty_ParameterInfo {
            bytes.withUnsafeBytes { $0.loadUnaligned(as: AudioUnitParameterInfo.self) }.cfNameString?.release()
        }
    }

    override func propertyInfo(_ id: AudioUnitPropertyID, _ scope: AudioUnitScope, _ element: AudioUnitElement,
                               _ size: UnsafeMutablePointer<UInt32>?, _ writable: UnsafeMutablePointer<DarwinBoolean>?) -> OSStatus {
        if id == kAudioUnitProperty_ParameterInfo {
            // Its size is the same without which.
            size?.pointee = UInt32(MemoryLayout<AudioUnitParameterInfo>.size)
            writable?.pointee = false
            return noErr
        }
        let (status, bytes, isWritable) = property(id, scope, element)
        guard status == noErr else { return status }
        release(id, bytes)
        size?.pointee = UInt32(bytes.count)
        writable?.pointee = DarwinBoolean(isWritable)
        return noErr
    }

    override func getProperty(_ id: AudioUnitPropertyID, _ scope: AudioUnitScope, _ element: AudioUnitElement,
                              _ data: UnsafeMutableRawPointer, _ size: UnsafeMutablePointer<UInt32>) -> OSStatus {
        guard id != kAudioUnitProperty_SetRenderCallback, id != kAudioUnitProperty_MakeConnection else { return kAudioUnitErr_InvalidProperty }
        let (status, bytes, _) = property(id, scope, element)
        guard status == noErr else { return status }
        guard Int(size.pointee) >= bytes.count else {
            release(id, bytes)
            return kAudioUnitErr_InvalidPropertyValue
        }
        if !bytes.isEmpty { bytes.withUnsafeBytes { data.copyMemory(from: $0.baseAddress!, byteCount: $0.count) } }
        size.pointee = UInt32(bytes.count)
        return noErr
    }

    override func setProperty(_ id: AudioUnitPropertyID, _ scope: AudioUnitScope, _ element: AudioUnitElement, _ data: UnsafeRawPointer?,
                              _ size: UInt32) -> OSStatus {
        let status = set(id, scope, element, data, Int(size))
        if status == noErr {
            for listener in lock.withLock({ listeners.filter { $0.id == id } }) {
                listener.proc(listener.userData ?? UnsafeMutableRawPointer(bitPattern: 1)!, reference, id, scope, element)
            }
        }
        return status
    }

    private func set(_ id: AudioUnitPropertyID, _ scope: AudioUnitScope, _ element: AudioUnitElement, _ data: UnsafeRawPointer?,
                     _ size: Int) -> OSStatus {
        func value<T>(_ type: T.Type) -> T? {
            guard let data, size >= MemoryLayout<T>.size else { return nil }
            return data.loadUnaligned(as: T.self)
        }
        func object() -> AnyObject? {
            (value(UnsafeRawPointer?.self) ?? nil).map { Unmanaged<AnyObject>.fromOpaque($0).takeUnretainedValue() }
        }
        switch id {
        case kAudioUnitProperty_StreamFormat, kAudioUnitProperty_SampleRate:
            switch bus(scope, element) {
            case .failure(let error): return error.status
            case .success(let bus):
                var format = bus.format.streamDescription.pointee
                var layout = bus.format.channelLayout
                if id == kAudioUnitProperty_SampleRate {
                    guard let rate = value(Float64.self) else { return kAudioUnitErr_InvalidPropertyValue }
                    format.mSampleRate = rate
                } else {
                    guard let given = value(AudioStreamBasicDescription.self) else { return kAudioUnitErr_InvalidPropertyValue }
                    if given.mChannelsPerFrame != format.mChannelsPerFrame {
                        layout = given.mChannelsPerFrame > 2
                            ? AVAudioChannelLayout(layoutTag: kAudioChannelLayoutTag_DiscreteInOrder | given.mChannelsPerFrame) : nil
                    }
                    format = given
                }
                guard let made = AVAudioFormat(streamDescription: &format, channelLayout: layout) else { return kAudioUnitErr_FormatNotSupported }
                do {
                    try bus.setFormat(made)
                    return noErr
                } catch {
                    return Self.status(error)
                }
            }
        case kAudioUnitProperty_SetRenderCallback, kAudioUnitProperty_MakeConnection:
            guard scope == kAudioUnitScope_Input else { return kAudioUnitErr_InvalidScope }
            guard element < audioUnit.inputBusses.count else { return kAudioUnitErr_InvalidElement }
            var callback: AURenderCallbackStruct?
            if id == kAudioUnitProperty_SetRenderCallback {
                guard let data, size >= MemoryLayout<AURenderCallbackStruct>.size else { return kAudioUnitErr_InvalidPropertyValue }
                callback = data.assumingMemoryBound(to: AURenderCallbackStruct.self).pointee
            } else {
                guard let data, size >= MemoryLayout<AudioUnitConnection>.size else { return kAudioUnitErr_InvalidPropertyValue }
                let connection = data.assumingMemoryBound(to: AudioUnitConnection.self).pointee
                if let source = connection.sourceAudioUnit {
                    nonisolated(unsafe) let unit = source
                    let bus = connection.sourceOutputNumber
                    callback = AURenderCallbackStruct(inputProc: { _, flags, time, _, frames, data in
                        guard let data else { return kAudio_ParamError }
                        return ComponentInstance.from(unit).render(flags, time, bus: bus, frames: frames, data)
                    }, inputProcRefCon: nil)
                }
            }
            if callback?.inputProc == nil { callback = nil }
            lock.withLock { callbacks[element] = callback }
            audioUnit.inputBusses[Int(element)].isEnabled = callback != nil
            return noErr
        case kAudioUnitProperty_ElementCount:
            guard let busses = busses(scope) else { return kAudioUnitErr_InvalidScope }
            guard let count = value(UInt32.self) else { return kAudioUnitErr_InvalidPropertyValue }
            do {
                try busses.setBusCount(Int(count))
                return noErr
            } catch {
                return Self.status(error)
            }
        case kAudioUnitProperty_MaximumFramesPerSlice:
            guard let frames = value(UInt32.self) else { return kAudioUnitErr_InvalidPropertyValue }
            guard !audioUnit.renderResourcesAllocated else { return kAudioUnitErr_Initialized }
            audioUnit.maximumFramesToRender = frames
            return noErr
        case kAudioUnitProperty_BypassEffect:
            guard let flag = value(UInt32.self) else { return kAudioUnitErr_InvalidPropertyValue }
            audioUnit.shouldBypassEffect = flag != 0
            return noErr
        case kAudioUnitProperty_OfflineRender:
            guard let flag = value(UInt32.self) else { return kAudioUnitErr_InvalidPropertyValue }
            audioUnit.isRenderingOffline = flag != 0
            return noErr
        case kAudioUnitProperty_RenderQuality:
            guard let quality = value(UInt32.self) else { return kAudioUnitErr_InvalidPropertyValue }
            audioUnit.renderQuality = Int(quality)
            return noErr
        case kAudioUnitProperty_ClassInfo:
            guard let info = object() as? NSDictionary as? [String: Any] else { return kAudioUnitErr_InvalidPropertyValue }
            audioUnit.fullState = info
            return noErr
        case kAudioUnitProperty_ContextName:
            guard let name = object() as? NSString else { return kAudioUnitErr_InvalidPropertyValue }
            audioUnit.contextName = name as String
            return noErr
        case kAudioUnitProperty_PresentPreset:
            guard let preset = value(AUPreset.self) else { return kAudioUnitErr_InvalidPropertyValue }
            audioUnit.currentPreset = AUAudioUnitPreset(number: Int(preset.presetNumber), name: (preset.presetName?.takeUnretainedValue() as String?) ?? "")
            return noErr
        default:
            let (status, bytes, _) = property(id, scope, element)
            guard status == noErr else { return status }
            release(id, bytes)
            return kAudioUnitErr_PropertyNotWritable
        }
    }

    // MARK: Parameters

    private func parameter(_ id: AudioUnitParameterID, _ scope: AudioUnitScope) -> AUParameter? {
        scope == kAudioUnitScope_Global ? lock.withLock { parameters }.first { $0.id == id }?.parameter : nil
    }

    override func getParameter(_ id: AudioUnitParameterID, _ scope: AudioUnitScope, _ element: AudioUnitElement,
                               _ value: UnsafeMutablePointer<AudioUnitParameterValue>) -> OSStatus {
        guard let parameter = parameter(id, scope) else { return kAudioUnitErr_InvalidParameter }
        value.pointee = parameter.value
        return noErr
    }

    override func setParameter(_ id: AudioUnitParameterID, _ scope: AudioUnitScope, _ element: AudioUnitElement,
                               _ value: AudioUnitParameterValue, offset: UInt32) -> OSStatus {
        guard let parameter = parameter(id, scope) else { return kAudioUnitErr_InvalidParameter }
        if offset == 0 {
            parameter.value = value
        } else {
            audioUnit.scheduleParameterBlock(AUEventSampleTimeImmediate + AUEventSampleTime(offset), 0, parameter.address, value)
        }
        return noErr
    }

    override func schedule(_ events: UnsafeBufferPointer<AudioUnitParameterEvent>) -> OSStatus {
        let schedule = audioUnit.scheduleParameterBlock
        for event in events {
            guard let parameter = parameter(event.parameter, event.scope) else { continue }
            if event.eventType == .parameterEvent_Ramped {
                let ramp = event.eventValues.ramp
                schedule(AUEventSampleTimeImmediate + AUEventSampleTime(max(ramp.startBufferOffset, 0)), ramp.durationInFrames, parameter.address, ramp.endValue)
            } else {
                let immediate = event.eventValues.immediate
                schedule(AUEventSampleTimeImmediate + AUEventSampleTime(immediate.bufferOffset), 0, parameter.address, immediate.value)
            }
        }
        return noErr
    }

    // MARK: MIDI

    override func midiEvent(_ status: UInt32, _ data1: UInt32, _ data2: UInt32, offset: UInt32) -> OSStatus {
        guard let schedule = audioUnit.scheduleMIDIEventBlock else { return unimpErr }
        let bytes = [UInt8(truncatingIfNeeded: status), UInt8(data1 & 0x7F), UInt8(data2 & 0x7F)]
        let length = switch bytes[0] {
        case 0xC0..<0xE0, 0xF1, 0xF3: 2
        case 0xF4...0xFF: 1
        default: 3
        }
        bytes.withUnsafeBufferPointer { schedule(AUEventSampleTimeImmediate + AUEventSampleTime(offset), 0, length, $0.baseAddress!) }
        return noErr
    }

    override func midiEvents(_ list: UnsafePointer<MIDIEventList>, offset: UInt32) -> OSStatus {
        audioUnit.scheduleMIDIEventListBlock?(AUEventSampleTimeImmediate + AUEventSampleTime(offset), 0, list) ?? unimpErr
    }

    override func sysEx(_ data: UnsafePointer<UInt8>, _ length: UInt32) -> OSStatus {
        guard let schedule = audioUnit.scheduleMIDIEventBlock else { return unimpErr }
        schedule(AUEventSampleTimeImmediate, 0, Int(length), data)
        return noErr
    }

    // MARK: Listeners

    override func addListener(_ id: AudioUnitPropertyID, _ proc: @escaping AudioUnitPropertyListenerProc,
                              _ userData: UnsafeMutableRawPointer?) -> OSStatus {
        lock.withLock { listeners.append((id, proc, userData)) }
        return noErr
    }

    override func removeListener(_ id: AudioUnitPropertyID, _ userData: UnsafeMutableRawPointer?, all: Bool) -> OSStatus {
        lock.withLock { listeners.removeAll { $0.id == id && (all || $0.userData == userData) } }
        return noErr
    }

    override func addNotify(_ proc: @escaping AURenderCallback, _ userData: UnsafeMutableRawPointer?) -> OSStatus {
        lock.withLock { notifies.append((proc, userData)) }
        return noErr
    }

    override func removeNotify(_ userData: UnsafeMutableRawPointer?) -> OSStatus {
        lock.withLock { notifies.removeAll { $0.userData == userData } }
        return noErr
    }
}
