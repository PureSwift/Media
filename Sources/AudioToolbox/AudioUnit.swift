import Foundation
import Glibc
import MediaSDL

/// A kind of audio unit there is: Apple's output units, which play through
/// SDL, the generic output, which renders when asked, and the converter.
final class AudioUnitComponent: @unchecked Sendable {

    let description: AudioComponentDescription
    let name: String

    private init(subType: OSType, type: OSType = kAudioUnitType_Output, name: String) {
        self.description = AudioComponentDescription(
            componentType: type, componentSubType: subType, componentManufacturer: kAudioUnitManufacturer_Apple,
            componentFlags: kAudioComponentFlag_SandboxSafe, componentFlagsMask: 0)
        self.name = name
    }

    /// Those there are, by type and subtype, as Apple's are found.
    static let all: [AudioUnitComponent] = [
        AudioUnitComponent(subType: kAudioUnitSubType_HALOutput, name: "Apple: AudioDeviceOutput"),
        AudioUnitComponent(subType: kAudioUnitSubType_DefaultOutput, name: "Apple: DefaultOutputUnit"),
        AudioUnitComponent(subType: kAudioUnitSubType_GenericOutput, name: "Apple: GenericOutput"),
        AudioUnitComponent(subType: kAudioUnitSubType_SystemOutput, name: "Apple: SystemOutputUnit"),
        AudioUnitComponent(subType: kAudioUnitSubType_AUConverter, type: kAudioUnitType_FormatConverter, name: "Apple: AUConverter"),
    ]

    /// Apple's version: 1.6.0.
    let version: UInt32 = 0x1_0600

    var reference: AudioComponent { AudioComponent(Unmanaged.passUnretained(self).toOpaque()) }

    func matches(_ wanted: AudioComponentDescription) -> Bool {
        (wanted.componentType == 0 || wanted.componentType == description.componentType)
            && (wanted.componentSubType == 0 || wanted.componentSubType == description.componentSubType)
            && (wanted.componentManufacturer == 0 || wanted.componentManufacturer == description.componentManufacturer)
            && description.componentFlags & wanted.componentFlagsMask == wanted.componentFlags & wanted.componentFlagsMask
    }

    var isOutput: Bool { description.componentType == kAudioUnitType_Output }

    /// Whether it plays on a device.
    var isDevice: Bool { isOutput && description.componentSubType != kAudioUnitSubType_GenericOutput }
}

/// An audio unit, as Apple's output and converter units are: its input,
/// from a render callback, converted to its output's format on an
/// `AudioConverter`, given when rendered, or to SDL once an output device
/// unit is started.
///
/// As with Apple's, both sides start as 44.1 kHz stereo non-interleaved
/// float, a device's output as the device is; a render asks the callback
/// for as many frames of input as the output's frames make, into the
/// caller's buffers when nothing is converted and its own when something
/// is; and more frames than the slice's most are refused.
final class AudioUnitInstance: @unchecked Sendable {

    struct Listener {
        let id: AudioUnitPropertyID
        let proc: AudioUnitPropertyListenerProc
        let userData: UnsafeMutableRawPointer?
    }

    struct Notify {
        let proc: AURenderCallback
        let userData: UnsafeMutableRawPointer?
    }

    let component: AudioUnitComponent

    /// Held to change it and to render; a render's callbacks may call back
    /// in.
    private let lock = NSRecursiveLock()

    private var inputFormat: AudioStreamBasicDescription
    private var outputFormat: AudioStreamBasicDescription
    private var maximumFrames: UInt32
    private var renderCallback: AURenderCallbackStruct?
    private var channelMap: [Int32]?
    private var isInitialized = false
    private var isRunning = false
    private var lastRenderError: OSStatus = noErr
    private var volume: AudioUnitParameterValue = 1
    private var listeners: [Listener] = []
    private var notifies: [Notify] = []

    private var converter: AudioConverterRef?
    /// The input's buffers, when the converter asks for it.
    private var inputStorage: [UnsafeMutableRawPointer] = []
    private var inputCapacity = 0
    /// The output's buffers, for a render that gives none.
    private var outputStorage: [UnsafeMutableRawPointer] = []
    private var outputCapacity = 0
    /// Where the input is, as the converter asks for it in a render.
    private var inputTime = AudioTimeStamp()
    private var inputStatus: OSStatus = noErr

    private var renderer: SDLAudioRenderer?
    private var deviceTime: Double = 0

    var reference: AudioUnit { AudioUnit(Unmanaged.passUnretained(self).toOpaque()) }

    init(_ component: AudioUnitComponent) {
        self.component = component
        let canonical = AudioStreamBasicDescription.linearPCM(rate: 44100, channels: 2, bits: 32, float: true).nonInterleaved
        self.inputFormat = canonical
        if component.isDevice {
            let device = SDLAudioRenderer.defaultDeviceFormat() ?? (48000, 2)
            self.outputFormat = .linearPCM(rate: Double(device.sampleRate), channels: UInt32(device.channels), bits: 32, float: true)
            self.maximumFrames = 512
        } else {
            self.outputFormat = canonical
            self.maximumFrames = 1156
        }
    }

    deinit {
        if let converter { AudioConverterDispose(converter) }
        for storage in inputStorage + outputStorage { storage.deallocate() }
    }

    // MARK: Initializing

    func initialize() -> OSStatus {
        lock.withLock {
            let status = makeConverter()
            if status == noErr { isInitialized = true }
            return status
        }
    }

    func uninitialize() -> OSStatus {
        lock.withLock {
            isInitialized = false
            if let converter { AudioConverterDispose(converter) }
            converter = nil
        }
        return noErr
    }

    /// The converter from input to output, if they differ. Called with the
    /// lock held.
    private func makeConverter() -> OSStatus {
        if let converter { AudioConverterDispose(converter) }
        converter = nil
        var input = inputFormat
        var output = outputFormat
        // A rate of 0 is the other side's.
        if input.mSampleRate == 0 { input.mSampleRate = output.mSampleRate }
        if output.mSampleRate == 0 { output.mSampleRate = input.mSampleRate }
        guard input != output || channelMap != nil else { return noErr }
        var made: AudioConverterRef?
        guard AudioConverterNew(&input, &output, &made) == noErr, let made else { return kAudioUnitErr_FormatNotSupported }
        // A change of rate starts at once, as Apple's units do: its
        // filter's delay as silence, not frames held back.
        var none = kConverterPrimeMethod_None
        _ = AudioConverterSetProperty(made, kAudioConverterPrimeMethod, 4, &none)
        if let channelMap {
            channelMap.withUnsafeBytes { _ = AudioConverterSetProperty(made, kAudioConverterChannelMap, UInt32($0.count), $0.baseAddress!) }
        }
        converter = made
        return noErr
    }

    // MARK: Rendering

    func render(_ flags: UnsafeMutablePointer<AudioUnitRenderActionFlags>, _ time: UnsafePointer<AudioTimeStamp>, bus: UInt32,
                frames: UInt32, _ data: UnsafeMutablePointer<AudioBufferList>) -> OSStatus {
        lock.lock()
        defer { lock.unlock() }
        guard isInitialized else { return kAudioUnitErr_Uninitialized }
        guard bus == 0 else { return kAudioUnitErr_InvalidElement }
        guard frames <= maximumFrames else { return kAudioUnitErr_TooManyFramesToProcess }
        guard let callback = renderCallback, let proc = callback.inputProc else { return kAudioUnitErr_NoConnection }
        let buffers = UnsafeMutableAudioBufferListPointer(data)
        guard let output = PCMFormat(outputFormat), buffers.count >= output.bufferCount else { return kAudio_ParamError }
        let bytes = Int(frames) * output.bytesPerFramePerBuffer
        // A buffer given has to hold what's rendered.
        guard (0..<output.bufferCount).allSatisfy({ buffers[$0].mData == nil || Int(buffers[$0].mDataByteSize) >= bytes }) else {
            return kAudio_ParamError
        }
        // Buffers of its own, for a render that gives none.
        if (0..<output.bufferCount).contains(where: { buffers[$0].mData == nil }) {
            if outputCapacity < bytes || outputStorage.count < output.bufferCount {
                for storage in outputStorage { storage.deallocate() }
                outputStorage = (0..<output.bufferCount).map { _ in .allocate(byteCount: max(bytes, 16), alignment: 16) }
                outputCapacity = bytes
            }
            for index in 0..<output.bufferCount { buffers[index].mData = outputStorage[index] }
        }
        for index in 0..<output.bufferCount {
            buffers[index].mNumberChannels = output.isInterleaved ? UInt32(output.channels) : 1
            buffers[index].mDataByteSize = UInt32(bytes)
        }
        tell(notifies, .unitRenderAction_PreRender, time, frames, data)
        var status: OSStatus
        if let converter {
            status = convert(converter, proc, callback.inputProcRefCon, time, frames, buffers)
        } else {
            var actionFlags = AudioUnitRenderActionFlags()
            status = proc(callback.inputProcRefCon ?? UnsafeMutableRawPointer(bitPattern: 1)!, &actionFlags, time, 0, frames, data)
        }
        lastRenderError = status
        tell(notifies, status == noErr ? .unitRenderAction_PostRender : [.unitRenderAction_PostRender, .unitRenderAction_PostRenderError],
             time, frames, data)
        return status
    }

    /// Renders through the converter, which asks the callback for input as
    /// of the time the output's makes at the input's rate.
    private func convert(_ converter: AudioConverterRef, _ proc: @escaping AURenderCallback, _ refCon: UnsafeMutableRawPointer?,
                         _ time: UnsafePointer<AudioTimeStamp>, _ frames: UInt32,
                         _ buffers: UnsafeMutableAudioBufferListPointer) -> OSStatus {
        let inputRate = inputFormat.mSampleRate == 0 ? outputFormat.mSampleRate : inputFormat.mSampleRate
        let outputRate = outputFormat.mSampleRate == 0 ? inputRate : outputFormat.mSampleRate
        inputTime = AudioTimeStamp()
        inputTime.mSampleTime = time.pointee.mSampleTime * inputRate / outputRate
        inputTime.mFlags = .sampleTimeValid
        inputStatus = noErr
        let context = InputContext(unit: self, proc: proc, refCon: refCon)
        var packets = frames
        let status = withUnsafePointer(to: context) { context in
            AudioConverterFillComplexBuffer(converter, Self.input, UnsafeMutableRawPointer(mutating: context), &packets,
                                            buffers.unsafeMutablePointer, nil)
        }
        if inputStatus != noErr { return inputStatus }
        if status != noErr { return status }
        // What the input didn't give is silence.
        if let output = PCMFormat(outputFormat), packets < frames {
            for index in 0..<output.bufferCount {
                let start = Int(packets) * output.bytesPerFramePerBuffer
                let size = Int(frames) * output.bytesPerFramePerBuffer
                (buffers[index].mData! + start).initializeMemory(as: UInt8.self, repeating: 0, count: size - start)
                buffers[index].mDataByteSize = UInt32(size)
            }
        }
        return noErr
    }

    private struct InputContext {
        let unit: AudioUnitInstance
        let proc: AURenderCallback
        let refCon: UnsafeMutableRawPointer?
    }

    private static let input: AudioConverterComplexInputDataProc = { _, ioPackets, ioData, _, userData in
        let context = userData!.assumingMemoryBound(to: InputContext.self).pointee
        return context.unit.supply(context, ioPackets, UnsafeMutableAudioBufferListPointer(ioData))
    }

    /// Asks the callback for the converter's input.
    private func supply(_ context: InputContext, _ ioPackets: UnsafeMutablePointer<UInt32>,
                        _ buffers: UnsafeMutableAudioBufferListPointer) -> OSStatus {
        guard let input = PCMFormat(inputFormat) else { return kAudioUnitErr_FormatNotSupported }
        let frames = Int(ioPackets.pointee)
        let bytes = frames * input.bytesPerFramePerBuffer
        if inputCapacity < bytes || inputStorage.count < input.bufferCount {
            for storage in inputStorage { storage.deallocate() }
            inputStorage = (0..<input.bufferCount).map { _ in .allocate(byteCount: max(bytes, 16), alignment: 16) }
            inputCapacity = bytes
        }
        for index in 0..<min(input.bufferCount, buffers.count) {
            buffers[index] = AudioBuffer(mNumberChannels: input.isInterleaved ? UInt32(input.channels) : 1, mDataByteSize: UInt32(bytes),
                                         mData: inputStorage[index])
        }
        var flags = AudioUnitRenderActionFlags()
        var time = inputTime
        let status = context.proc(context.refCon ?? UnsafeMutableRawPointer(bitPattern: 1)!, &flags, &time, 0, UInt32(frames),
                                  buffers.unsafeMutablePointer)
        guard status == noErr else {
            inputStatus = status
            ioPackets.pointee = 0
            return status
        }
        inputTime.mSampleTime += Double(frames)
        return noErr
    }

    private func tell(_ notifies: [Notify], _ action: AudioUnitRenderActionFlags, _ time: UnsafePointer<AudioTimeStamp>,
                      _ frames: UInt32, _ data: UnsafeMutablePointer<AudioBufferList>) {
        for notify in notifies {
            var flags = action
            _ = notify.proc(notify.userData ?? UnsafeMutableRawPointer(bitPattern: 1)!, &flags, time, 0, frames, data)
        }
    }

    func reset() -> OSStatus {
        lock.withLock {
            if let converter { AudioConverterReset(converter) }
        }
        return noErr
    }

    // MARK: Output devices

    func start() -> OSStatus {
        guard component.isOutput else { return unimpErr }
        lock.lock()
        if component.isDevice {
            guard isInitialized else {
                lock.unlock()
                return kAudioUnitErr_Uninitialized
            }
            if renderer == nil {
                let context = Unmanaged.passUnretained(self)
                do {
                    renderer = try SDLAudioRenderer(sampleRate: Int(outputFormat.mSampleRate.rounded()),
                                                    channels: Int(outputFormat.mChannelsPerFrame)) { samples, frames in
                        context.takeUnretainedValue().renderDevice(samples, frames)
                    }
                } catch {
                    lock.unlock()
                    return kAudioUnitErr_FailedInitialization
                }
            }
            renderer?.isPaused = false
        }
        let changed = !isRunning
        isRunning = true
        lock.unlock()
        if changed { changedProperty(kAudioOutputUnitProperty_IsRunning, kAudioUnitScope_Global, 0) }
        return noErr
    }

    func stop() -> OSStatus {
        guard component.isOutput else { return unimpErr }
        lock.lock()
        let renderer = renderer
        self.renderer = nil
        let changed = isRunning
        isRunning = false
        lock.unlock()
        renderer?.close()
        if changed { changedProperty(kAudioOutputUnitProperty_IsRunning, kAudioUnitScope_Global, 0) }
        return noErr
    }

    /// What SDL asks for, in slices: on SDL's audio thread.
    private func renderDevice(_ out: UnsafeMutablePointer<Float>, _ frames: Int) {
        let channels = Int(outputFormat.mChannelsPerFrame)
        let list = AudioBufferList.allocate(maximumBuffers: 1)
        defer { Glibc.free(list.unsafeMutablePointer) }
        var done = 0
        while done < frames {
            let slice = min(frames - done, Int(maximumFrames))
            list[0] = AudioBuffer(mNumberChannels: UInt32(channels), mDataByteSize: UInt32(slice * channels * 4),
                                  mData: UnsafeMutableRawPointer(out + done * channels))
            var time = AudioTimeStamp()
            time.mSampleTime = deviceTime
            time.mHostTime = AudioQueue.hostTime()
            time.mRateScalar = 1
            time.mFlags = [.sampleTimeValid, .hostTimeValid, .rateScalarValid]
            var flags = AudioUnitRenderActionFlags()
            let status = render(&flags, &time, bus: 0, frames: UInt32(slice), list.unsafeMutablePointer)
            let gain = lock.withLock { min(max(volume, 0), 1) }
            for index in (done * channels)..<((done + slice) * channels) {
                out[index] = status == noErr ? out[index] * gain : 0
            }
            deviceTime += Double(slice)
            done += slice
        }
    }

    // MARK: Properties

    private func format(_ scope: AudioUnitScope, _ element: AudioUnitElement) -> (OSStatus, AudioStreamBasicDescription) {
        guard element == 0 else { return (kAudioUnitErr_InvalidElement, AudioStreamBasicDescription()) }
        switch scope {
        case kAudioUnitScope_Input: return (noErr, inputFormat)
        case kAudioUnitScope_Output, kAudioUnitScope_Global: return (noErr, outputFormat)
        default: return (kAudioUnitErr_InvalidScope, AudioStreamBasicDescription())
        }
    }

    /// A property's bytes and whether it's written, or why there are none.
    func property(_ id: AudioUnitPropertyID, _ scope: AudioUnitScope, _ element: AudioUnitElement) -> (OSStatus, [UInt8], Bool) {
        lock.lock()
        defer { lock.unlock() }
        guard scope <= kAudioUnitScope_Output else { return (kAudioUnitErr_InvalidScope, [], false) }
        switch id {
        case kAudioUnitProperty_StreamFormat:
            let (status, format) = format(scope, element)
            return (status, AudioQueue.bytes(format), true)
        case kAudioUnitProperty_SampleRate:
            let (status, format) = format(scope, element)
            return (status, AudioQueue.bytes(format.mSampleRate), true)
        case kAudioUnitProperty_SetRenderCallback:
            guard scope == kAudioUnitScope_Input else { return (kAudioUnitErr_InvalidScope, [], false) }
            guard element == 0 else { return (kAudioUnitErr_InvalidElement, [], false) }
            return (noErr, Array(repeating: 0, count: MemoryLayout<AURenderCallbackStruct>.size), true)
        case kAudioUnitProperty_MaximumFramesPerSlice:
            return (noErr, AudioQueue.bytes(maximumFrames), true)
        case kAudioUnitProperty_ElementCount:
            return (noErr, AudioQueue.bytes(UInt32(1)), false)
        case kAudioUnitProperty_Latency, kAudioUnitProperty_TailTime:
            return (noErr, AudioQueue.bytes(Float64(0)), false)
        case kAudioUnitProperty_LastRenderError:
            return (noErr, AudioQueue.bytes(lastRenderError), false)
        case kAudioUnitProperty_ShouldAllocateBuffer:
            return (noErr, AudioQueue.bytes(UInt32(1)), true)
        case kAudioOutputUnitProperty_ChannelMap:
            let map = channelMap ?? (0..<Int32(outputFormat.mChannelsPerFrame)).map { $0 < Int32(inputFormat.mChannelsPerFrame) ? $0 : -1 }
            return (noErr, map.flatMap { AudioQueue.bytes($0) }, true)
        case kAudioOutputUnitProperty_IsRunning where component.isOutput:
            return (noErr, AudioQueue.bytes(UInt32(isRunning ? 1 : 0)), false)
        default:
            return (kAudioUnitErr_InvalidProperty, [], false)
        }
    }

    func setProperty(_ id: AudioUnitPropertyID, _ scope: AudioUnitScope, _ element: AudioUnitElement, _ data: UnsafeRawPointer?,
                     _ size: UInt32) -> OSStatus {
        lock.lock()
        guard scope <= kAudioUnitScope_Output else {
            lock.unlock()
            return kAudioUnitErr_InvalidScope
        }
        let status = set(id, scope, element, data, Int(size))
        lock.unlock()
        if status == noErr { changedProperty(id, scope, element) }
        return status
    }

    /// Called with the lock held.
    private func set(_ id: AudioUnitPropertyID, _ scope: AudioUnitScope, _ element: AudioUnitElement, _ data: UnsafeRawPointer?,
                     _ size: Int) -> OSStatus {
        func value<T>(_ type: T.Type) -> T? {
            guard let data, size >= MemoryLayout<T>.size else { return nil }
            return data.loadUnaligned(as: T.self)
        }
        switch id {
        case kAudioUnitProperty_StreamFormat, kAudioUnitProperty_SampleRate:
            let (status, current) = format(scope, element)
            guard status == noErr else { return status }
            var format = current
            if id == kAudioUnitProperty_SampleRate {
                guard let rate = value(Float64.self) else { return kAudioUnitErr_InvalidPropertyValue }
                format.mSampleRate = rate
            } else {
                guard let given = value(AudioStreamBasicDescription.self) else { return kAudioUnitErr_InvalidPropertyValue }
                format = given
            }
            guard PCMFormat(format) != nil else { return kAudioUnitErr_FormatNotSupported }
            if scope == kAudioUnitScope_Input { inputFormat = format } else { outputFormat = format }
            return isInitialized ? makeConverter() : noErr
        case kAudioUnitProperty_SetRenderCallback:
            guard scope == kAudioUnitScope_Input else { return kAudioUnitErr_InvalidScope }
            guard element == 0 else { return kAudioUnitErr_InvalidElement }
            guard let data, size >= MemoryLayout<AURenderCallbackStruct>.size else { return kAudioUnitErr_InvalidPropertyValue }
            let callback = data.assumingMemoryBound(to: AURenderCallbackStruct.self).pointee
            renderCallback = callback.inputProc == nil ? nil : callback
            return noErr
        case kAudioUnitProperty_MaximumFramesPerSlice:
            guard let frames = value(UInt32.self) else { return kAudioUnitErr_InvalidPropertyValue }
            maximumFrames = frames
            return noErr
        case kAudioOutputUnitProperty_ChannelMap:
            guard let data else { return kAudioUnitErr_InvalidPropertyValue }
            channelMap = Array(UnsafeBufferPointer(start: data.assumingMemoryBound(to: Int32.self), count: size / 4))
            return isInitialized ? makeConverter() : noErr
        case kAudioUnitProperty_ShouldAllocateBuffer:
            return noErr
        case kAudioUnitProperty_ElementCount, kAudioUnitProperty_Latency, kAudioUnitProperty_TailTime, kAudioUnitProperty_LastRenderError:
            return kAudioUnitErr_PropertyNotWritable
        case kAudioOutputUnitProperty_IsRunning where component.isOutput:
            return kAudioUnitErr_PropertyNotWritable
        default:
            return kAudioUnitErr_InvalidProperty
        }
    }

    func parameter(_ id: AudioUnitParameterID, _ scope: AudioUnitScope, _ element: AudioUnitElement) -> AudioUnitParameterValue? {
        lock.withLock {
            guard component.isDevice, id == kHALOutputParam_Volume, scope == kAudioUnitScope_Global else { return nil }
            return volume
        }
    }

    func setParameter(_ id: AudioUnitParameterID, _ scope: AudioUnitScope, _ element: AudioUnitElement,
                      _ value: AudioUnitParameterValue) -> OSStatus {
        lock.withLock {
            guard component.isDevice, id == kHALOutputParam_Volume, scope == kAudioUnitScope_Global else { return kAudioUnitErr_InvalidParameter }
            volume = value
            return noErr
        }
    }

    // MARK: Listeners

    func addListener(_ id: AudioUnitPropertyID, _ proc: @escaping AudioUnitPropertyListenerProc, _ userData: UnsafeMutableRawPointer?) {
        lock.withLock { listeners.append(Listener(id: id, proc: proc, userData: userData)) }
    }

    /// Apple's matches the function as well; a Swift function can't be
    /// compared, so here it's the property and the user data.
    func removeListener(_ id: AudioUnitPropertyID, _ userData: UnsafeMutableRawPointer?, all: Bool) {
        lock.withLock { listeners.removeAll { $0.id == id && (all || $0.userData == userData) } }
    }

    func addNotify(_ proc: @escaping AURenderCallback, _ userData: UnsafeMutableRawPointer?) {
        lock.withLock { notifies.append(Notify(proc: proc, userData: userData)) }
    }

    func removeNotify(_ userData: UnsafeMutableRawPointer?) {
        lock.withLock { notifies.removeAll { $0.userData == userData } }
    }

    private func changedProperty(_ id: AudioUnitPropertyID, _ scope: AudioUnitScope, _ element: AudioUnitElement) {
        let reference = reference
        for listener in lock.withLock({ listeners.filter { $0.id == id } }) {
            // Apple's gives a listener its user data, which can't be nil.
            listener.proc(listener.userData ?? UnsafeMutableRawPointer(bitPattern: 1)!, reference, id, scope, element)
        }
    }

    func dispose() {
        _ = stop()
        Unmanaged.passUnretained(self).release()
    }
}

extension AudioStreamBasicDescription {

    /// The same PCM, a buffer to each channel.
    var nonInterleaved: AudioStreamBasicDescription {
        var format = self
        format.mFormatFlags |= kAudioFormatFlagIsNonInterleaved
        format.mBytesPerFrame /= max(format.mChannelsPerFrame, 1)
        format.mBytesPerPacket = format.mBytesPerFrame
        return format
    }
}

// MARK: - Functions

private func unit(_ reference: AudioUnit) -> AudioUnitInstance {
    Unmanaged<AudioUnitInstance>.fromOpaque(UnsafeRawPointer(reference)).takeUnretainedValue()
}

private func component(_ reference: AudioComponent) -> AudioUnitComponent {
    Unmanaged<AudioUnitComponent>.fromOpaque(UnsafeRawPointer(reference)).takeUnretainedValue()
}

/// The next kind of unit after `inComponent`, or the first with nil, that
/// `inDesc` describes.
public func AudioComponentFindNext(_ inComponent: AudioComponent?, _ inDesc: UnsafePointer<AudioComponentDescription>) -> AudioComponent? {
    var candidates = AudioUnitComponent.all[...]
    if let inComponent, let index = AudioUnitComponent.all.firstIndex(where: { $0 === component(inComponent) }) {
        candidates = AudioUnitComponent.all[(index + 1)...]
    }
    return candidates.first { $0.matches(inDesc.pointee) }?.reference
}

/// How many kinds of unit `inDesc` describes.
public func AudioComponentCount(_ inDesc: UnsafePointer<AudioComponentDescription>) -> UInt32 {
    UInt32(AudioUnitComponent.all.filter { $0.matches(inDesc.pointee) }.count)
}

public func AudioComponentGetDescription(_ inComponent: AudioComponent, _ outDesc: UnsafeMutablePointer<AudioComponentDescription>) -> OSStatus {
    outDesc.pointee = component(inComponent).description
    return noErr
}

/// A kind of unit's name, as Apple's: "Apple: GenericOutput".
public func AudioComponentCopyName(_ inComponent: AudioComponent, _ outName: UnsafeMutablePointer<Unmanaged<CFString>?>) -> OSStatus {
    outName.pointee = Unmanaged.passRetained(component(inComponent).name as NSString)
    return noErr
}

public func AudioComponentGetVersion(_ inComponent: AudioComponent, _ outVersion: UnsafeMutablePointer<UInt32>) -> OSStatus {
    outVersion.pointee = component(inComponent).version
    return noErr
}

/// A unit of a kind, uninitialized.
public func AudioComponentInstanceNew(_ inComponent: AudioComponent, _ outInstance: UnsafeMutablePointer<AudioComponentInstance?>) -> OSStatus {
    let made = AudioUnitInstance(component(inComponent))
    _ = Unmanaged.passRetained(made)
    outInstance.pointee = made.reference
    return noErr
}

/// Ends a unit, stopping it first.
@discardableResult
public func AudioComponentInstanceDispose(_ inInstance: AudioComponentInstance) -> OSStatus {
    unit(inInstance).dispose()
    return noErr
}

public func AudioComponentInstanceGetComponent(_ inInstance: AudioComponentInstance) -> AudioComponent {
    unit(inInstance).component.reference
}

/// Gets a unit ready to render: `kAudioUnitErr_FormatNotSupported` if it
/// can't convert its input to its output.
public func AudioUnitInitialize(_ inUnit: AudioUnit) -> OSStatus {
    unit(inUnit).initialize()
}

@discardableResult
public func AudioUnitUninitialize(_ inUnit: AudioUnit) -> OSStatus {
    unit(inUnit).uninitialize()
}

/// The bytes a property takes, and whether it can be set.
public func AudioUnitGetPropertyInfo(
    _ inUnit: AudioUnit,
    _ inID: AudioUnitPropertyID,
    _ inScope: AudioUnitScope,
    _ inElement: AudioUnitElement,
    _ outDataSize: UnsafeMutablePointer<UInt32>?,
    _ outWritable: UnsafeMutablePointer<DarwinBoolean>?
) -> OSStatus {
    let (status, bytes, writable) = unit(inUnit).property(inID, inScope, inElement)
    guard status == noErr else { return status }
    outDataSize?.pointee = UInt32(bytes.count)
    outWritable?.pointee = DarwinBoolean(writable)
    return noErr
}

/// A property's value: `kAudioUnitErr_InvalidPropertyValue` if it doesn't
/// fit, and the size it took.
public func AudioUnitGetProperty(
    _ inUnit: AudioUnit,
    _ inID: AudioUnitPropertyID,
    _ inScope: AudioUnitScope,
    _ inElement: AudioUnitElement,
    _ outData: UnsafeMutableRawPointer,
    _ ioDataSize: UnsafeMutablePointer<UInt32>
) -> OSStatus {
    guard inID != kAudioUnitProperty_SetRenderCallback else { return kAudioUnitErr_InvalidProperty }
    let (status, bytes, _) = unit(inUnit).property(inID, inScope, inElement)
    guard status == noErr else { return status }
    guard Int(ioDataSize.pointee) >= bytes.count else { return kAudioUnitErr_InvalidPropertyValue }
    bytes.withUnsafeBytes { outData.copyMemory(from: $0.baseAddress!, byteCount: $0.count) }
    ioDataSize.pointee = UInt32(bytes.count)
    return noErr
}

@discardableResult
public func AudioUnitSetProperty(
    _ inUnit: AudioUnit,
    _ inID: AudioUnitPropertyID,
    _ inScope: AudioUnitScope,
    _ inElement: AudioUnitElement,
    _ inData: UnsafeRawPointer?,
    _ inDataSize: UInt32
) -> OSStatus {
    unit(inUnit).setProperty(inID, inScope, inElement, inData, inDataSize)
}

@discardableResult
public func AudioUnitAddPropertyListener(
    _ inUnit: AudioUnit,
    _ inID: AudioUnitPropertyID,
    _ inProc: @escaping AudioUnitPropertyListenerProc,
    _ inProcUserData: UnsafeMutableRawPointer?
) -> OSStatus {
    unit(inUnit).addListener(inID, inProc, inProcUserData)
    return noErr
}

/// Stops calling the listeners of the property.
@discardableResult
public func AudioUnitRemovePropertyListener(_ inUnit: AudioUnit, _ inID: AudioUnitPropertyID, _ inProc: @escaping AudioUnitPropertyListenerProc) -> OSStatus {
    unit(inUnit).removeListener(inID, nil, all: true)
    return noErr
}

/// Stops calling a listener of the property with this user data.
@discardableResult
public func AudioUnitRemovePropertyListenerWithUserData(
    _ inUnit: AudioUnit,
    _ inID: AudioUnitPropertyID,
    _ inProc: @escaping AudioUnitPropertyListenerProc,
    _ inProcUserData: UnsafeMutableRawPointer?
) -> OSStatus {
    unit(inUnit).removeListener(inID, inProcUserData, all: false)
    return noErr
}

/// Calls `inProc` before and after each render.
@discardableResult
public func AudioUnitAddRenderNotify(_ inUnit: AudioUnit, _ inProc: @escaping AURenderCallback, _ inProcUserData: UnsafeMutableRawPointer?) -> OSStatus {
    unit(inUnit).addNotify(inProc, inProcUserData)
    return noErr
}

@discardableResult
public func AudioUnitRemoveRenderNotify(_ inUnit: AudioUnit, _ inProc: @escaping AURenderCallback, _ inProcUserData: UnsafeMutableRawPointer?) -> OSStatus {
    unit(inUnit).removeNotify(inProcUserData)
    return noErr
}

/// A parameter: an output device unit's `kHALOutputParam_Volume`.
public func AudioUnitGetParameter(
    _ inUnit: AudioUnit,
    _ inID: AudioUnitParameterID,
    _ inScope: AudioUnitScope,
    _ inElement: AudioUnitElement,
    _ outValue: UnsafeMutablePointer<AudioUnitParameterValue>
) -> OSStatus {
    guard let value = unit(inUnit).parameter(inID, inScope, inElement) else { return kAudioUnitErr_InvalidParameter }
    outValue.pointee = value
    return noErr
}

@discardableResult
public func AudioUnitSetParameter(
    _ inUnit: AudioUnit,
    _ inID: AudioUnitParameterID,
    _ inScope: AudioUnitScope,
    _ inElement: AudioUnitElement,
    _ inValue: AudioUnitParameterValue,
    _ inBufferOffsetInFrames: UInt32
) -> OSStatus {
    unit(inUnit).setParameter(inID, inScope, inElement, inValue)
}

/// Renders `inNumberFrames` frames of output into `ioData`'s buffers, or
/// buffers of the unit's where they have none.
public func AudioUnitRender(
    _ inUnit: AudioUnit,
    _ ioActionFlags: UnsafeMutablePointer<AudioUnitRenderActionFlags>?,
    _ inTimeStamp: UnsafePointer<AudioTimeStamp>,
    _ inOutputBusNumber: UInt32,
    _ inNumberFrames: UInt32,
    _ ioData: UnsafeMutablePointer<AudioBufferList>
) -> OSStatus {
    if let ioActionFlags {
        return unit(inUnit).render(ioActionFlags, inTimeStamp, bus: inOutputBusNumber, frames: inNumberFrames, ioData)
    }
    var flags = AudioUnitRenderActionFlags()
    return unit(inUnit).render(&flags, inTimeStamp, bus: inOutputBusNumber, frames: inNumberFrames, ioData)
}

/// Drops what a unit holds, as before a seek.
@discardableResult
public func AudioUnitReset(_ inUnit: AudioUnit, _ inScope: AudioUnitScope, _ inElement: AudioUnitElement) -> OSStatus {
    unit(inUnit).reset()
}

/// Starts an output unit: a device's plays what it renders, the generic
/// output's only says it's running. `unimpErr` for a converter.
public func AudioOutputUnitStart(_ ci: AudioUnit) -> OSStatus {
    unit(ci).start()
}

@discardableResult
public func AudioOutputUnitStop(_ ci: AudioUnit) -> OSStatus {
    unit(ci).stop()
}
