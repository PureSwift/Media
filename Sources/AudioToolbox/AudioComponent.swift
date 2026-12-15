import CoreAudioTypes
import CoreVideo
import Foundation

/// Makes a component of the process's, which `AudioComponentFindNext` finds
/// from then on. Its functions, found by selector through the interface
/// `inFactory` gives, are C functions that take pointers where Apple's
/// headers have them.
@discardableResult
public func AudioComponentRegister(
    _ inDesc: UnsafePointer<AudioComponentDescription>,
    _ inName: CFString,
    _ inVersion: UInt32,
    _ inFactory: @escaping AudioComponentFactoryFunction
) -> AudioComponent {
    let made = AudioUnitComponent(description: inDesc.pointee, name: inName as String, version: inVersion) { component in
        var description = component.description
        guard let interface = inFactory(&description) else {
            return .failure(AudioComponentError(status: kAudioComponentErr_UnsupportedType))
        }
        let instance = PlugInInstance(component, interface)
        let status = instance.open()
        return status == noErr ? .success(instance) : .failure(AudioComponentError(status: status))
    }
    AudioUnitComponent.register(made)
    return made.reference
}

/// Makes an instance without waiting for it. Every component's loads in the
/// process here, whatever `inOptions` asks for.
public func AudioComponentInstantiate(
    _ inComponent: AudioComponent,
    _ inOptions: AudioComponentInstantiationOptions,
    _ inCompletionHandler: @escaping @Sendable (AudioComponentInstance?, OSStatus) -> Void
) {
    var instance: AudioComponentInstance?
    let status = AudioComponentInstanceNew(inComponent, &instance)
    inCompletionHandler(instance, status)
}

/// Whether an instance has a function for a selector.
@discardableResult
public func AudioComponentInstanceCanDo(_ inInstance: AudioComponentInstance, _ inSelectorID: Int16) -> Bool {
    ComponentInstance.from(inInstance).canDo(inSelectorID)
}

/// What a component's units start with.
@discardableResult
public func AudioComponentCopyConfigurationInfo(
    _ inComponent: AudioComponent,
    _ outConfigurationInfo: UnsafeMutablePointer<Unmanaged<CFDictionary>?>
) -> OSStatus {
    var made: AudioComponentInstance?
    let status = AudioComponentInstanceNew(inComponent, &made)
    guard status == noErr, let made else { return status }
    defer { AudioComponentInstanceDispose(made) }
    func property<T>(_ id: AudioUnitPropertyID, _ scope: AudioUnitScope, _ value: T) -> T? {
        var value = value
        var size = UInt32(MemoryLayout<T>.size)
        let status = withUnsafeMutableBytes(of: &value) { AudioUnitGetProperty(made, id, scope, 0, $0.baseAddress!, &size) }
        return status == noErr ? value : nil
    }
    func writable(_ scope: AudioUnitScope) -> Int {
        var isWritable: DarwinBoolean = false
        _ = AudioUnitGetPropertyInfo(made, kAudioUnitProperty_ElementCount, scope, 0, nil, &isWritable)
        return isWritable.boolValue ? 1 : 0
    }
    func channels(_ scope: AudioUnitScope) -> [Int] {
        property(kAudioUnitProperty_StreamFormat, scope, AudioStreamBasicDescription()).map { [Int($0.mChannelsPerFrame)] } ?? []
    }
    var info: [String: Any] = [
        "BusCountWritable": [kAudioUnitScope_Global, kAudioUnitScope_Input, kAudioUnitScope_Output].map(writable),
        "HasCustomView": 0, "InitialInputs": channels(kAudioUnitScope_Input), "InitialOutputs": channels(kAudioUnitScope_Output),
        "MIDIProtocol": 0, "SupportedChannelLayoutTags": [String: Any](),
    ]
    if let supported = property(kAudioUnitProperty_SupportedNumChannels, kAudioUnitScope_Global, AUChannelInfo()) {
        info["ChannelConfigurations"] = [[Int(supported.inChannels), Int(supported.outChannels)]]
    }
    outConfigurationInfo.pointee = Unmanaged.passRetained(info as NSDictionary)
    return noErr
}

/// Opens a component, gets it ready and has it render: what it wrote, and
/// whether it could.
private func validate(_ reference: AudioComponent) -> (AudioComponentValidationResult, [String]) {
    let validated = component(reference)
    var output = ["VALIDATING AUDIO UNIT: \(validated.name)\n"]
    var made: AudioComponentInstance?
    var status = AudioComponentInstanceNew(reference, &made)
    guard status == noErr, let made else {
        output.append("Opening: FAIL (\(status))\n")
        return (.failed, output)
    }
    defer { AudioComponentInstanceDispose(made) }
    output.append("Opening: PASS\n")
    status = AudioUnitInitialize(made)
    guard status == noErr else {
        output.append("Initializing: FAIL (\(status))\n")
        return (.failed, output)
    }
    output.append("Initializing: PASS\n")
    var format = AudioStreamBasicDescription()
    var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
    status = AudioUnitGetProperty(made, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Output, 0, &format, &size)
    guard status == noErr else {
        output.append("Output format: FAIL (\(status))\n")
        return (.failed, output)
    }
    output.append("Output format: PASS\n")
    // Silence in, where it takes any.
    var callback = AURenderCallbackStruct(inputProc: { _, _, _, _, _, data in
        guard let data else { return kAudio_ParamError }
        for buffer in UnsafeMutableAudioBufferListPointer(data) {
            if let bytes = buffer.mData { memset(bytes, 0, Int(buffer.mDataByteSize)) }
        }
        return noErr
    }, inputProcRefCon: nil)
    withUnsafeBytes(of: &callback) {
        _ = AudioUnitSetProperty(made, kAudioUnitProperty_SetRenderCallback, kAudioUnitScope_Input, 0, $0.baseAddress, UInt32($0.count))
    }
    if let pcm = PCMFormat(format) {
        let frames = 64
        let buffers = AudioBufferList.allocate(maximumBuffers: pcm.bufferCount)
        let storage = (0..<pcm.bufferCount).map { _ in
            UnsafeMutableRawPointer.allocate(byteCount: frames * pcm.bytesPerFramePerBuffer, alignment: 16)
        }
        defer {
            for memory in storage { memory.deallocate() }
            free(buffers.unsafeMutablePointer)
        }
        for index in 0..<pcm.bufferCount {
            buffers[index] = AudioBuffer(mNumberChannels: pcm.isInterleaved ? UInt32(pcm.channels) : 1,
                                         mDataByteSize: UInt32(frames * pcm.bytesPerFramePerBuffer), mData: storage[index])
        }
        var flags = AudioUnitRenderActionFlags()
        var time = AudioTimeStamp()
        time.mFlags = .sampleTimeValid
        status = AudioUnitRender(made, &flags, &time, 0, UInt32(frames), buffers.unsafeMutablePointer)
        guard status == noErr else {
            output.append("Rendering: FAIL (\(status))\n")
            return (.failed, output)
        }
        output.append("Rendering: PASS\n")
    }
    return (.passed, output)
}

/// Tries a component: whether it opens, initializes and renders.
@discardableResult
public func AudioComponentValidate(
    _ inComponent: AudioComponent,
    _ inValidationParameters: CFDictionary?,
    _ outValidationResult: UnsafeMutablePointer<AudioComponentValidationResult>
) -> OSStatus {
    outValidationResult.pointee = validate(inComponent).0
    return noErr
}

/// Tries a component and gives what it did, as "Output", and "Result".
@discardableResult
public func AudioComponentValidateWithResults(
    _ inComponent: AudioComponent,
    _ inValidationParameters: CFDictionary?,
    _ inCompletionHandler: @escaping @Sendable (AudioComponentValidationResult, CFDictionary) -> Void
) -> OSStatus {
    nonisolated(unsafe) let component = inComponent
    DispatchQueue.global().async {
        let (result, output) = validate(component)
        inCompletionHandler(result, ["Output": output, "Result": Int(result.rawValue), "WasCached": 0] as NSDictionary)
    }
    return noErr
}

/// The components of an audio unit extension: there are no extensions here.
@discardableResult
public func AudioUnitExtensionCopyComponentList(_ extensionIdentifier: CFString) -> Unmanaged<CFArray>? {
    nil
}

/// Apple's error for an extension there isn't, which here is any.
@discardableResult
public func AudioUnitExtensionSetComponentList(_ extensionIdentifier: CFString, _ audioComponentInfo: CFArray?) -> OSStatus {
    0x626E_643F  // 'bnd?'
}
