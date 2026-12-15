import CoreAudioTypes
import CoreVideo
import Foundation

/// The properties of a version 2 unit, by their values.
enum V2 {

    static func get<T>(_ unit: AudioUnit, _ id: AudioUnitPropertyID, _ scope: AudioUnitScope, _ element: AudioUnitElement, _ initial: T) -> T? {
        var value = initial
        var size = UInt32(MemoryLayout<T>.size)
        let status = withUnsafeMutablePointer(to: &value) { AudioUnitGetProperty(unit, id, scope, element, $0, &size) }
        return status == noErr ? value : nil
    }

    static func set<T>(_ unit: AudioUnit, _ id: AudioUnitPropertyID, _ scope: AudioUnitScope, _ element: AudioUnitElement, _ value: T) -> OSStatus {
        withUnsafePointer(to: value) { AudioUnitSetProperty(unit, id, scope, element, $0, UInt32(MemoryLayout<T>.size)) }
    }

    /// An array, of as many as the property has.
    static func array<T>(_ unit: AudioUnit, _ id: AudioUnitPropertyID, _ scope: AudioUnitScope, _ element: AudioUnitElement, _ type: T.Type) -> [T] {
        var size: UInt32 = 0
        guard AudioUnitGetPropertyInfo(unit, id, scope, element, &size, nil) == noErr, size >= MemoryLayout<T>.stride else { return [] }
        let bytes = UnsafeMutableRawBufferPointer.allocate(byteCount: Int(size), alignment: max(MemoryLayout<T>.alignment, 8))
        defer { bytes.deallocate() }
        guard AudioUnitGetProperty(unit, id, scope, element, bytes.baseAddress!, &size) == noErr else { return [] }
        return (0..<Int(size) / MemoryLayout<T>.stride).map { bytes.load(fromByteOffset: $0 * MemoryLayout<T>.stride, as: T.self) }
    }

    /// An object the caller has to release.
    static func object(_ unit: AudioUnit, _ id: AudioUnitPropertyID) -> AnyObject? {
        guard let found = get(unit, id, kAudioUnitScope_Global, 0, UnsafeRawPointer?.none), let pointer = found else { return nil }
        return Unmanaged<AnyObject>.fromOpaque(pointer).takeRetainedValue()
    }

    static func setObject(_ unit: AudioUnit, _ id: AudioUnitPropertyID, _ object: AnyObject) -> OSStatus {
        withExtendedLifetime(object) { set(unit, id, kAudioUnitScope_Global, 0, UnsafeRawPointer(Unmanaged.passUnretained(object).toOpaque())) }
    }
}

/// `invalidComponentID`, of Carbon's, which Apple's give for a description
/// of nothing.
private let audioUnitNotFound: OSStatus = -3000

/// What makes an `AUAudioUnit` of the class that's wanted.
///
/// Apple's initializer gives an object of another class: the one registered
/// for the component, or the bridge to a version 2 unit. Swift's can only
/// do that from a protocol.
public protocol _AUAudioUnitMaking {}

extension _AUAudioUnitMaking where Self: AUAudioUnit {

    /// The audio unit a description is of, in the class registered for it:
    /// `AUAudioUnitV2Bridge` for one that's in no class.
    public init(componentDescription: AudioComponentDescription) throws {
        let made = try AUAudioUnit.make(componentDescription, [])
        guard let made = made as? Self else { throw audioUnitError(kAudioUnitErr_InvalidProperty) }
        self = made
    }
}

/// An audio unit of version 3, to use or to subclass: what a version 2 unit
/// does with properties and functions, with Swift's.
///
/// A subclass gives its busses, its parameters and `internalRenderBlock`,
/// and is registered with `registerSubclass(_:as:name:version:)`; it can
/// then be used as a version 2 unit too. Any other component is used
/// through a bridge to the version 2 unit it is.
///
/// `AUAudioUnit(componentDescription:)` gives one of the registered class,
/// as Apple's does, or a bridge. With `options` given, unlike Apple's, it's
/// an `AUAudioUnit` whatever class is registered, and a bridge to the unit:
/// `instantiate(with:options:)` takes options and gives the class. A
/// subclass passes `options` to this initializer, for Swift to find it.
open class AUAudioUnit: NSObject, _AUAudioUnitMaking, @unchecked Sendable {

    /// The component's, once found.
    private let record: AudioUnitComponent
    private let description_: AudioComponentDescription

    /// The version 2 unit, if this is a bridge to one.
    let v2: AudioUnit?

    private let lock = NSLock()
    private var isAllocated = false
    private var maximumFrames: AUAudioFrameCount = 512
    private var tree: AUParameterTree?
    private var preset: AUAudioUnitPreset?
    private var storedInputs: AUAudioUnitBusArray?
    private var storedOutputs: AUAudioUnitBusArray?
    private var renderObservers: [(token: Int, observer: AURenderObserver)] = []
    private var lastToken = 1000
    private let events = AURenderEventQueue()

    /// What gives a bridge's input, in a render.
    private var pull: AURenderPullInputBlock?

    /// What has no more to it here than a value the host or a subclass
    /// keeps.
    private struct Values {
        var quality = 0
        var bypasses = false
        var offline = false
        var channelMap: [NSNumber]?
        var contextName: String?
        var musicalContext: AUHostMusicalContextBlock?
        var transportState: AUHostTransportStateBlock?
        var midiOutput: AUMIDIOutputEventBlock?
        var midiOutputList: AUMIDIEventListBlock?
        var profileChanged: AUMIDICIProfileChangedBlock?
        var hostProtocol: MIDIProtocolID?
        var midiOutputHint = 128
        var inputEnabled = false
        var outputEnabled = false
        var outputProvider: AURenderPullInputBlock?
        var inputHandler: AUInputHandler?
    }

    private var values = Values()

    private func value<T>(_ path: KeyPath<Values, T>) -> T { lock.withLock { values[keyPath: path] } }

    private func set<T>(_ path: WritableKeyPath<Values, T>, _ value: T) { lock.withLock { values[keyPath: path] = value } }

    // MARK: Making one

    /// What a subclass calls from its own.
    @_disfavoredOverload
    public init(componentDescription: AudioComponentDescription, options: AudioComponentInstantiationOptions = []) throws {
        guard let found = AudioUnitComponent.all.first(where: { $0.matches(componentDescription) }) else {
            throw audioUnitError(audioUnitNotFound)
        }
        record = found
        description_ = componentDescription
        if type(of: self) == AUAudioUnit.self || type(of: self) == AUAudioUnitV2Bridge.self {
            switch found.makeInstance() {
            case .success(let instance): v2 = instance.reference
            case .failure(let error): throw audioUnitError(error.status)
            }
        } else {
            v2 = nil
        }
        super.init()
        if v2 != nil { bridge() }
    }

    /// Called with a subclass, gives one of the subclass: Swift only lets a
    /// class that's known when compiling be made.
    @_silgen_name("media_AUAudioUnit_make")
    convenience init(making componentDescription: AudioComponentDescription, with options: AudioComponentInstantiationOptions) throws {
        try self.init(componentDescription: componentDescription, options: options)
    }

    static func make(_ description: AudioComponentDescription, _ options: AudioComponentInstantiationOptions) throws -> AUAudioUnit {
        guard let found = AudioUnitComponent.all.first(where: { $0.matches(description) }) else {
            throw audioUnitError(audioUnitNotFound)
        }
        return try (found.subclass ?? AUAudioUnitV2Bridge.self).construct(description, options)
    }

    /// Makes one, and calls back on another thread.
    open class func instantiate(
        with componentDescription: AudioComponentDescription, options: AudioComponentInstantiationOptions = [],
        completionHandler: @escaping @Sendable (AUAudioUnit?, (any Error)?) -> Void
    ) {
        DispatchQueue.global().async {
            do {
                completionHandler(try make(componentDescription, options), nil)
            } catch {
                completionHandler(nil, error)
            }
        }
    }

    open class func instantiate(
        with componentDescription: AudioComponentDescription, options: AudioComponentInstantiationOptions = []
    ) async throws -> AUAudioUnit {
        try make(componentDescription, options)
    }

    /// Registers a subclass in the process, as the audio unit a description
    /// is of. Its name is its maker's and its own: "Acme: Fuzz".
    open class func registerSubclass(_ cls: AnyClass, as componentDescription: AudioComponentDescription, name: String, version: UInt32) {
        guard let subclass = cls as? AUAudioUnit.Type else {
            preconditionFailure("\(cls) isn't a subclass of AUAudioUnit")
        }
        AudioUnitComponent.register(AudioUnitComponent(description: componentDescription, name: name, version: version, subclass: subclass) { component in
            do {
                return .success(AUAudioUnitInstance(component, try subclass.construct(component.description, [])))
            } catch {
                return .failure(AudioComponentError(status: (error as NSError).domain == NSOSStatusErrorDomain
                                                        ? OSStatus(truncatingIfNeeded: (error as NSError).code) : kAudioUnitErr_FailedInitialization))
            }
        })
    }

    deinit {
        if let v2 { AudioComponentInstanceDispose(v2) }
    }

    // MARK: What it is

    open var componentDescription: AudioComponentDescription { description_ }

    open var component: AudioComponent { record.reference }

    /// The component's name: "Apple: AULowpass".
    open var componentName: String? { record.name }

    /// The name without its maker's.
    open var audioUnitName: String? {
        guard let colon = record.name.range(of: ":") else { return record.name }
        return record.name[colon.upperBound...].trimmingCharacters(in: .whitespaces)
    }

    open var audioUnitShortName: String? { v2.flatMap { V2.object($0, kAudioUnitProperty_NickName) as? NSString } as String? }

    open var manufacturerName: String? {
        guard let colon = record.name.range(of: ":") else { return "" }
        return String(record.name[..<colon.lowerBound])
    }

    open var componentVersion: UInt32 { record.version }

    private var type_: OSType { record.description.componentType }

    private var takesMIDI: Bool { isMusicDeviceOrEffect || type_ == kAudioUnitType_MIDIProcessor }

    /// Whether it's an instrument, or an effect that's played.
    open var isMusicDeviceOrEffect: Bool { type_ == kAudioUnitType_MusicDevice || type_ == kAudioUnitType_MusicEffect }

    /// They all are, here.
    open var isLoadedInProcess: Bool { true }

    open var providesUserInterface: Bool { false }

    // MARK: Rendering

    open var inputBusses: AUAudioUnitBusArray { busses(.input, \.storedInputs, kAudioUnitScope_Input) }

    open var outputBusses: AUAudioUnitBusArray { busses(.output, \.storedOutputs, kAudioUnitScope_Output) }

    private func busses(_ type: AUAudioUnitBusType, _ path: ReferenceWritableKeyPath<AUAudioUnit, AUAudioUnitBusArray?>,
                        _ scope: AudioUnitScope) -> AUAudioUnitBusArray {
        if let made = lock.withLock({ self[keyPath: path] }) { return made }
        let made = if let v2 {
            AUAudioUnitBusArray(owner: self, busType: type, v2: .init(unit: v2, scope: scope))
        } else {
            AUAudioUnitBusArray(audioUnit: self, busType: type)
        }
        return lock.withLock {
            if let first = self[keyPath: path] { return first }
            self[keyPath: path] = made
            return made
        }
    }

    /// Whether a bus may take a format: not once the audio unit is ready to
    /// render. For a subclass to say more.
    open func shouldChange(to format: AVAudioFormat, for bus: AUAudioUnitBus) -> Bool { !renderResourcesAllocated }

    /// Gets ready to render. A subclass calls this and allocates its own.
    open func allocateRenderResources() throws {
        if let v2, !renderResourcesAllocated {
            let status = AudioUnitInitialize(v2)
            guard status == noErr else { throw audioUnitError(status) }
        }
        lock.withLock { isAllocated = true }
    }

    open func deallocateRenderResources() {
        if let v2, renderResourcesAllocated {
            stopHardware()
            AudioUnitUninitialize(v2)
        }
        events.removeAll()
        lock.withLock { isAllocated = false }
    }

    open var renderResourcesAllocated: Bool { lock.withLock { isAllocated } }

    /// For a subclass whose resources are allocated some other way.
    open func setRenderResourcesAllocated(_ flag: Bool) { lock.withLock { isAllocated = flag } }

    /// Forgets the audio so far and what's scheduled.
    open func reset() {
        events.removeAll()
        if let v2 { AudioUnitReset(v2, kAudioUnitScope_Global, 0) }
    }

    /// The most frames a render asks for. Not to be changed once the audio
    /// unit's ready to render.
    open var maximumFramesToRender: AUAudioFrameCount {
        get {
            if let v2 { return V2.get(v2, kAudioUnitProperty_MaximumFramesPerSlice, kAudioUnitScope_Global, 0, UInt32(0)) ?? 0 }
            return lock.withLock { maximumFrames }
        }
        set {
            guard !renderResourcesAllocated else { return }
            if let v2 { _ = V2.set(v2, kAudioUnitProperty_MaximumFramesPerSlice, kAudioUnitScope_Global, 0, newValue) }
            lock.withLock { maximumFrames = newValue }
        }
    }

    /// What renders, for a subclass to give. It's given the events of the
    /// frames it renders, in order.
    open var internalRenderBlock: AUInternalRenderBlock { { _, _, _, _, _, _, _ in unimpErr } }

    /// What the host renders with. To be taken before the audio thread uses
    /// it.
    open var renderBlock: AURenderBlock {
        let render: AURenderBlock
        if let v2 {
            render = { [weak self] flags, time, frames, bus, data, pull in
                guard let self else { return kAudioUnitErr_Uninitialized }
                let before = self.lock.withLock {
                    defer { self.pull = pull }
                    return self.pull
                }
                defer { self.lock.withLock { self.pull = before } }
                return AudioUnitRender(v2, flags, time, UInt32(truncatingIfNeeded: bus), frames, data)
            }
        } else {
            let block = internalRenderBlock
            let events = events
            render = { flags, time, frames, bus, data, pull in
                let due = events.take(from: AUEventSampleTime(time.pointee.mSampleTime), frames: frames)
                defer { AURenderEventQueue.free(due) }
                return block(flags, time, frames, bus, data, due.map { UnsafePointer($0) }, pull)
            }
        }
        return { [weak self] flags, time, frames, bus, data, pull in
            let observers = self.map { unit in unit.lock.withLock { unit.renderObservers } } ?? []
            for (_, observer) in observers { observer(.unitRenderAction_PreRender, time, frames, bus) }
            let status = render(flags, time, frames, bus, data, pull)
            let after: AudioUnitRenderActionFlags = status == noErr
                ? .unitRenderAction_PostRender : [.unitRenderAction_PostRender, .unitRenderAction_PostRenderError]
            for (_, observer) in observers { observer(after, time, frames, bus) }
            return status
        }
    }

    /// Calls `observer` before and after each render, on the thread that
    /// renders.
    open func token(byAddingRenderObserver observer: @escaping AURenderObserver) -> Int {
        lock.withLock {
            lastToken += 1
            renderObservers.append((lastToken, observer))
            return lastToken
        }
    }

    open func removeRenderObserver(_ token: Int) {
        lock.withLock { renderObservers.removeAll { $0.token == token } }
    }

    // MARK: Scheduling

    /// Schedules a parameter's value for a sample time, or
    /// `AUEventSampleTimeImmediate` and so many frames into the next
    /// render.
    open var scheduleParameterBlock: AUScheduleParameterBlock {
        if let v2 {
            return { time, ramp, address, value in
                var event = AudioUnitParameterEvent()
                event.scope = AudioUnitScope(address >> 61)
                event.element = AudioUnitElement(address >> 32 & 0x1FFF_FFFF)
                event.parameter = AudioUnitParameterID(truncatingIfNeeded: address)
                let offset = AURenderEventQueue.offset(of: time) ?? 0
                if ramp > 0 {
                    var start: AudioUnitParameterValue = 0
                    AudioUnitGetParameter(v2, event.parameter, event.scope, event.element, &start)
                    event.eventType = .parameterEvent_Ramped
                    event.eventValues.ramp = .init(startBufferOffset: Int32(clamping: offset), durationInFrames: ramp, startValue: start, endValue: value)
                } else {
                    event.eventType = .parameterEvent_Immediate
                    event.eventValues.immediate = .init(bufferOffset: UInt32(clamping: offset), value: value)
                }
                AudioUnitScheduleParameters(v2, &event, 1)
            }
        }
        let events = events
        return { time, ramp, address, value in
            var event = AUParameterEvent()
            event.eventType = ramp > 0 ? .parameterRamp : .parameter
            event.rampDurationSampleFrames = ramp
            event.parameterAddress = address
            event.value = value
            events.add(AURenderEvent(parameter: event), at: time)
        }
    }

    /// Schedules bytes of MIDI, as many messages as there are; nil for an
    /// audio unit that takes none.
    open var scheduleMIDIEventBlock: AUScheduleMIDIEventBlock? {
        guard takesMIDI else { return nil }
        if let v2 {
            return { time, _, length, bytes in
                let offset = UInt32(clamping: AURenderEventQueue.offset(of: time) ?? 0)
                for message in AURenderEventQueue.messages(UnsafeBufferPointer(start: bytes, count: length)) {
                    if message[0] == 0xF0 {
                        _ = message.withUnsafeBufferPointer { MusicDeviceSysEx(v2, $0.baseAddress!, UInt32($0.count)) }
                    } else {
                        _ = MusicDeviceMIDIEvent(v2, UInt32(message[0]), message.count > 1 ? UInt32(message[1]) : 0,
                                                 message.count > 2 ? UInt32(message[2]) : 0, offset)
                    }
                }
            }
        }
        let events = events
        return { time, cable, length, bytes in events.addMIDI(UnsafeBufferPointer(start: bytes, count: length), cable: cable, at: time) }
    }

    /// Schedules packets of MIDI.
    open var scheduleMIDIEventListBlock: AUMIDIEventListBlock? {
        guard takesMIDI else { return nil }
        if let v2 {
            return { time, _, list in MusicDeviceMIDIEventList(v2, UInt32(clamping: AURenderEventQueue.offset(of: time) ?? 0), list) }
        }
        let events = events
        return { time, cable, list in
            events.addList(list, cable: cable, at: time)
            return noErr
        }
    }

    // MARK: Parameters

    /// The audio unit's parameters, or nil if it has none. A subclass sets
    /// it.
    open var parameterTree: AUParameterTree? {
        get { lock.withLock { tree } }
        set { lock.withLock { tree = newValue } }
    }

    /// Only there to be observed; there's nothing to observe it with here.
    open var allParameterValues: Bool { false }

    /// The addresses of the `count` parameters that say the most.
    open func parametersForOverview(withCount count: Int) -> [NSNumber] {
        guard let v2 else { return [] }
        let chosen = V2.array(v2, kAudioUnitProperty_ParametersForOverview, kAudioUnitScope_Global, 0, AudioUnitParameterID.self)
        let addresses = chosen.isEmpty ? (parameterTree?.allParameters.map(\.address) ?? []) : chosen.map { AUParameterAddress($0) }
        return addresses.prefix(max(count, 0)).map { NSNumber(value: $0) }
    }

    // MARK: Presets and state

    open var factoryPresets: [AUAudioUnitPreset]? {
        guard let v2, let array = V2.object(v2, kAudioUnitProperty_FactoryPresets) as? NSArray else { return nil }
        return array.compactMap { $0 as? AUAudioUnitPreset }
    }

    /// The preset that's chosen. One of the user's is read as it's chosen,
    /// if the audio unit supports them.
    open var currentPreset: AUAudioUnitPreset? {
        get {
            if let chosen = lock.withLock({ preset }) { return chosen }
            guard let v2, let present = V2.get(v2, kAudioUnitProperty_PresentPreset, kAudioUnitScope_Global, 0, AUPreset()) else { return nil }
            return AUAudioUnitPreset(number: Int(present.presetNumber), name: (present.presetName?.takeRetainedValue() as String?) ?? "")
        }
        set {
            if let v2, let newValue {
                let name = newValue.name as NSString
                withExtendedLifetime(name) {
                    _ = V2.set(v2, kAudioUnitProperty_PresentPreset, kAudioUnitScope_Global, 0,
                               AUPreset(presetNumber: Int32(clamping: newValue.number), presetName: .passUnretained(name)))
                }
            }
            if let newValue, newValue.number < 0, supportsUserPresets, let state = try? presetState(for: newValue) { fullState = state }
            lock.withLock { preset = newValue }
        }
    }

    /// Whether `saveUserPreset(_:)` and the like work: a subclass says so.
    open var supportsUserPresets: Bool { false }

    /// The presets the user's saved.
    open var userPresets: [AUAudioUnitPreset] {
        guard supportsUserPresets else { return [] }
        let names = (try? FileManager.default.contentsOfDirectory(atPath: presetFolder.path)) ?? []
        return names.filter { $0.hasSuffix(".aupreset") }.sorted().enumerated().map { index, name in
            let state = (try? Data(contentsOf: presetFolder.appendingPathComponent(name))).flatMap {
                try? PropertyListSerialization.propertyList(from: $0, format: nil) as? [String: Any]
            }
            let number = (state?[kAUPresetNumberKey] as? Int) ?? -(index + 1)
            return AUAudioUnitPreset(number: number, name: String(name.dropLast(".aupreset".count)))
        }
    }

    /// Where the user's presets are: under the user's data, as Apple's are
    /// under the user's Library.
    private var presetFolder: URL {
        let environment = ProcessInfo.processInfo.environment
        let data = environment["XDG_DATA_HOME"].flatMap { $0.hasPrefix("/") ? URL(fileURLWithPath: $0) : nil }
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".local/share")
        func part(_ name: String?, _ code: OSType) -> String {
            let name = (name ?? "").replacingOccurrences(of: "/", with: ":")
            return name.isEmpty || name.hasPrefix(".") ? String(format: "%08x", code) : name
        }
        return data.appendingPathComponent("Audio/Presets")
            .appendingPathComponent(part(manufacturerName, record.description.componentManufacturer))
            .appendingPathComponent(part(audioUnitName, record.description.componentSubType))
    }

    /// The file of one of the user's presets, whose name can't leave the
    /// folder.
    private func presetFile(_ preset: AUAudioUnitPreset) throws -> URL {
        guard supportsUserPresets else { throw audioUnitError(kAudioUnitErr_InvalidProperty) }
        guard preset.number < 0, !preset.name.isEmpty else { throw audioUnitError(kAudioUnitErr_InvalidPropertyValue) }
        return presetFolder.appendingPathComponent(preset.name.replacingOccurrences(of: "/", with: ":") + ".aupreset")
    }

    /// Saves the state there is as one of the user's presets, whose number
    /// is less than 0.
    open func saveUserPreset(_ userPreset: AUAudioUnitPreset) throws {
        let file = try presetFile(userPreset)
        var state = fullStateForDocument ?? [:]
        state[kAUPresetNameKey] = userPreset.name
        state[kAUPresetNumberKey] = userPreset.number
        try FileManager.default.createDirectory(at: presetFolder, withIntermediateDirectories: true)
        try PropertyListSerialization.data(fromPropertyList: state, format: .xml, options: 0).write(to: file, options: .atomic)
    }

    open func deleteUserPreset(_ userPreset: AUAudioUnitPreset) throws {
        try FileManager.default.removeItem(at: try presetFile(userPreset))
    }

    open func presetState(for userPreset: AUAudioUnitPreset) throws -> [String: Any] {
        let data = try Data(contentsOf: try presetFile(userPreset))
        guard let state = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
            throw audioUnitError(kAudioUnitErr_InvalidPropertyValue)
        }
        return state
    }

    /// All there is to save: what the component is, and its parameters'
    /// values. A subclass with more adds its own.
    open var fullState: [String: Any]? {
        get {
            if let v2 { return V2.object(v2, kAudioUnitProperty_ClassInfo) as? NSDictionary as? [String: Any] }
            return [
                kAUPresetTypeKey: Int(record.description.componentType), kAUPresetSubtypeKey: Int(record.description.componentSubType),
                kAUPresetManufacturerKey: Int(record.description.componentManufacturer), kAUPresetVersionKey: Int(record.version),
                kAUPresetDataKey: AUParameterState.data(parameterTree),
            ]
        }
        set {
            guard let newValue else { return }
            if let v2 {
                _ = V2.setObject(v2, kAudioUnitProperty_ClassInfo, newValue as NSDictionary)
            } else if let data = newValue[kAUPresetDataKey] as? Data {
                AUParameterState.restore(data, to: parameterTree)
            }
        }
    }

    /// What's saved in a document of the host's: `fullState`, unless a
    /// subclass has less to save there.
    open var fullStateForDocument: [String: Any]? {
        get { fullState }
        set { fullState = newValue }
    }

    // MARK: How it renders

    /// A property's value on a bridge; the one kept on others.
    private func number<T>(_ id: AudioUnitPropertyID, _ initial: T, _ path: KeyPath<Values, T>) -> T {
        v2.flatMap { V2.get($0, id, kAudioUnitScope_Global, 0, initial) } ?? value(path)
    }

    open var latency: TimeInterval { v2.flatMap { V2.get($0, kAudioUnitProperty_Latency, kAudioUnitScope_Global, 0, 0.0) } ?? 0 }

    /// How long it sounds for once its input stops.
    open var tailTime: TimeInterval { v2.flatMap { V2.get($0, kAudioUnitProperty_TailTime, kAudioUnitScope_Global, 0, 0.0) } ?? 0 }

    /// From 0, the least, to 127.
    open var renderQuality: Int {
        get { v2.flatMap { V2.get($0, kAudioUnitProperty_RenderQuality, kAudioUnitScope_Global, 0, UInt32(0)) }.map { Int($0) } ?? value(\.quality) }
        set {
            set(\.quality, newValue)
            if let v2 { _ = V2.set(v2, kAudioUnitProperty_RenderQuality, kAudioUnitScope_Global, 0, UInt32(clamping: newValue)) }
        }
    }

    /// Whether the input goes to the output as it is.
    open var shouldBypassEffect: Bool {
        get { flag(kAudioUnitProperty_BypassEffect) ?? value(\.bypasses) }
        set {
            set(\.bypasses, newValue)
            if let v2 { _ = V2.set(v2, kAudioUnitProperty_BypassEffect, kAudioUnitScope_Global, 0, UInt32(newValue ? 1 : 0)) }
        }
    }

    /// Whether its output can be in its input's buffers.
    open var canProcessInPlace: Bool { flag(kAudioUnitProperty_InPlaceProcessing) ?? false }

    /// Whether what's rendered isn't for now, so can take as long as it
    /// takes.
    open var isRenderingOffline: Bool {
        get { flag(kAudioUnitProperty_OfflineRender) ?? value(\.offline) }
        set {
            set(\.offline, newValue)
            if let v2 { _ = V2.set(v2, kAudioUnitProperty_OfflineRender, kAudioUnitScope_Global, 0, UInt32(newValue ? 1 : 0)) }
        }
    }

    private func flag(_ id: AudioUnitPropertyID) -> Bool? {
        v2.flatMap { V2.get($0, id, kAudioUnitScope_Global, 0, UInt32(0)) }.map { $0 != 0 }
    }

    /// The channels it can take and give, by twos: -1 for any number, and
    /// -2 for any other. Nil if it takes as many as it gives.
    open var channelCapabilities: [NSNumber]? {
        guard let v2 else { return nil }
        let pairs = V2.array(v2, kAudioUnitProperty_SupportedNumChannels, kAudioUnitScope_Global, 0, AUChannelInfo.self)
        return pairs.isEmpty ? nil : pairs.flatMap { [NSNumber(value: $0.inChannels), NSNumber(value: $0.outChannels)] }
    }

    /// Which of an output unit's input channels each of its output's is.
    open var channelMap: [NSNumber]? {
        get { value(\.channelMap) }
        set {
            set(\.channelMap, newValue)
            guard let v2, let map = newValue?.map(\.int32Value) else { return }
            map.withUnsafeBytes { bytes in
                guard let base = bytes.baseAddress else { return }
                AudioUnitSetProperty(v2, kAudioOutputUnitProperty_ChannelMap, kAudioUnitScope_Global, 0, base, UInt32(bytes.count))
            }
        }
    }

    // MARK: The host

    /// What the host calls where the audio unit is, as a track's name.
    open var contextName: String? {
        get { value(\.contextName) }
        set {
            set(\.contextName, newValue)
            if let v2, let newValue { _ = V2.setObject(v2, kAudioUnitProperty_ContextName, newValue as NSString) }
        }
    }

    /// What the audio unit asks the host its tempo and beat with.
    open var musicalContextBlock: AUHostMusicalContextBlock? {
        get { value(\.musicalContext) }
        set { set(\.musicalContext, newValue) }
    }

    /// What the audio unit asks the host whether it's playing with.
    open var transportStateBlock: AUHostTransportStateBlock? {
        get { value(\.transportState) }
        set { set(\.transportState, newValue) }
    }

    /// What older plug-ins the audio unit replaces.
    open var migrateFromPlugin: [Any] {
        v2.flatMap { V2.object($0, kAudioUnitMigrateProperty_FromPlugin) as? NSArray }.map { $0.map { $0 } } ?? []
    }

    open func messageChannel(for channelName: String) -> any AUMessageChannel { AUSilentMessageChannel() }

    // MARK: MIDI

    open var virtualMIDICableCount: Int { 0 }

    open var midiOutputNames: [String] { [] }

    /// What the audio unit gives the MIDI it makes to.
    open var midiOutputEventBlock: AUMIDIOutputEventBlock? {
        get { value(\.midiOutput) }
        set { set(\.midiOutput, newValue) }
    }

    open var midiOutputEventListBlock: AUMIDIEventListBlock? {
        get { value(\.midiOutputList) }
        set { set(\.midiOutputList, newValue) }
    }

    open var midiOutputBufferSizeHint: Int {
        get { value(\.midiOutputHint) }
        set { set(\.midiOutputHint, newValue) }
    }

    /// The MIDI its events are in: none said, for one that doesn't say.
    open var audioUnitMIDIProtocol: MIDIProtocolID { AUAudioUnit.noProtocol }

    open var hostMIDIProtocol: MIDIProtocolID {
        get { value(\.hostProtocol) ?? AUAudioUnit.noProtocol }
        set { set(\.hostProtocol, newValue) }
    }

    /// Whether each note has its own controls.
    open var supportsMPE: Bool { flag(kAudioUnitProperty_SupportsMPE) ?? false }

    open func profileState(forCable cable: UInt8, channel: MIDIChannelNumber) -> MIDICIProfileState {
        MIDICIProfileState(channel: channel, enabledProfiles: [], disabledProfiles: [])
    }

    /// Only an audio unit with profiles has any to enable.
    open func enable(_ profile: MIDICIProfile, cable: UInt8, onChannel channel: MIDIChannelNumber) throws {
        throw audioUnitError(kAudioUnitErr_InvalidProperty)
    }

    open func disableProfile(_ profile: MIDICIProfile, cable: UInt8, onChannel channel: MIDIChannelNumber) throws {
        throw audioUnitError(kAudioUnitErr_InvalidProperty)
    }

    open var profileChangedBlock: AUMIDICIProfileChangedBlock? {
        get { value(\.profileChanged) }
        set { set(\.profileChanged, newValue) }
    }

    // MARK: Output units

    /// Units here only play: there's no input to one, as an audio queue
    /// has.
    open var canPerformInput: Bool { false }

    open var canPerformOutput: Bool { v2 != nil && record.isDevice }

    open var isInputEnabled: Bool {
        get { value(\.inputEnabled) }
        set { set(\.inputEnabled, newValue) }
    }

    open var isOutputEnabled: Bool {
        get { value(\.outputEnabled) }
        set { set(\.outputEnabled, newValue) }
    }

    /// What gives an output unit what it plays.
    open var outputProvider: AURenderPullInputBlock? {
        get { value(\.outputProvider) }
        set { set(\.outputProvider, newValue) }
    }

    /// Told that an input unit has recorded, which none here do.
    open var inputHandler: AUInputHandler? {
        get { value(\.inputHandler) }
        set { set(\.inputHandler, newValue) }
    }

    /// The device an output unit plays on: the one that's the default.
    open var deviceID: AUAudioObjectID { canPerformOutput ? Self.defaultDevice : 0 }

    private static let defaultDevice: AUAudioObjectID = 2

    open func setDeviceID(_ deviceID: AUAudioObjectID) throws {
        guard canPerformOutput else { throw audioUnitError(kAudioUnitErr_InvalidProperty) }
        guard deviceID == Self.defaultDevice else { throw audioUnitError(kAudioUnitErr_InvalidPropertyValue) }
    }

    open var deviceInputLatency: TimeInterval { 0 }

    open var deviceOutputLatency: TimeInterval { 0 }

    open var isRunning: Bool {
        guard let v2 else { return false }
        return V2.get(v2, kAudioOutputUnitProperty_IsRunning, kAudioUnitScope_Global, 0, UInt32(0)).map { $0 != 0 } ?? false
    }

    /// Starts an output unit's device, which asks `outputProvider` for what
    /// to play.
    open func startHardware() throws {
        guard let v2 else { throw audioUnitError(unimpErr) }
        let status = AudioOutputUnitStart(v2)
        guard status == noErr else { throw audioUnitError(status) }
    }

    open func stopHardware() {
        if let v2, isRunning { AudioOutputUnitStop(v2) }
    }
}

extension AUAudioUnit {

    /// `init(making:with:)`, of the class it's called on.
    @_silgen_name("media_AUAudioUnit_make")
    static func construct(_ description: AudioComponentDescription, _ options: AudioComponentInstantiationOptions) throws -> AUAudioUnit

    /// Apple's say 0, which isn't one of the protocols.
    fileprivate static let noProtocol = MIDIProtocolID._1_0
}

// MARK: - The bridge

extension AUAudioUnit {

    /// Gives the version 2 unit its callbacks, and its parameters a tree.
    fileprivate func bridge() {
        if record.isDevice { setCallback(0, true) }
        makeTree()
    }

    /// An input bus that's enabled is asked for its audio.
    func enable(_ bus: AUAudioUnitBus, _ flag: Bool) {
        if bus.busType == .input, !record.isDevice { setCallback(AudioUnitElement(bus.index), flag) }
    }

    private func setCallback(_ element: AudioUnitElement, _ flag: Bool) {
        guard let v2 else { return }
        let proc: AURenderCallback = { [weak self] _, flags, time, bus, frames, data in
            guard let self, let data else { return kAudioUnitErr_NoConnection }
            let (pull, provider) = self.lock.withLock { (self.pull, self.values.outputProvider) }
            guard let pull = pull ?? provider else { return kAudioUnitErr_NoConnection }
            return pull(flags, time, frames, Int(bus), data)
        }
        _ = V2.set(v2, kAudioUnitProperty_SetRenderCallback, kAudioUnitScope_Input, element,
                   AURenderCallbackStruct(inputProc: flag ? proc : nil, inputProcRefCon: nil))
    }

    private func makeTree() {
        guard let v2 else { return }
        var groups: [AUParameterNode] = []
        for (scope, name) in [(kAudioUnitScope_Global, "global"), (kAudioUnitScope_Input, "input"), (kAudioUnitScope_Output, "output")] {
            let count = scope == kAudioUnitScope_Global ? 1
                : V2.get(v2, kAudioUnitProperty_ElementCount, scope, 0, UInt32(0)) ?? 0
            let elements = (0..<count).map { parameters(v2, scope, $0) }
            guard elements.contains(where: { !$0.isEmpty }) else { continue }
            let children = elements.count == 1 ? elements[0] : elements.enumerated().map { index, parameters in
                AUParameterTree.createGroup(withIdentifier: String(index), name: String(index), children: parameters)
            }
            groups.append(AUParameterTree.createGroup(withIdentifier: name, name: name, children: children))
        }
        guard !groups.isEmpty else { return }
        let tree = AUParameterTree.createTree(withChildren: groups)
        tree.isBridge = true
        tree.implementorValueProvider = { parameter in
            var value: AudioUnitParameterValue = 0
            AudioUnitGetParameter(v2, AudioUnitParameterID(truncatingIfNeeded: parameter.address), AudioUnitScope(parameter.address >> 61),
                                  AudioUnitElement(parameter.address >> 32 & 0x1FFF_FFFF), &value)
            return value
        }
        tree.implementorValueObserver = { parameter, value in
            AudioUnitSetParameter(v2, AudioUnitParameterID(truncatingIfNeeded: parameter.address), AudioUnitScope(parameter.address >> 61),
                                  AudioUnitElement(parameter.address >> 32 & 0x1FFF_FFFF), value, 0)
        }
        parameterTree = tree
    }

    private func parameters(_ v2: AudioUnit, _ scope: AudioUnitScope, _ element: AudioUnitElement) -> [AUParameterNode] {
        V2.array(v2, kAudioUnitProperty_ParameterList, scope, element, AudioUnitParameterID.self).compactMap { id in
            guard let info = V2.get(v2, kAudioUnitProperty_ParameterInfo, scope, id, AudioUnitParameterInfo()) else { return nil }
            let name = info.flags.contains(.flag_HasCFNameString) ? info.cfNameString?.takeUnretainedValue() as String? : nil
            let plain = withUnsafeBytes(of: info.name) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
            if info.flags.contains(.flag_CFNameRelease) { info.cfNameString?.release() }
            let strings = info.unit == .indexed
                ? (V2.get(v2, kAudioUnitProperty_ParameterValueStrings, scope, id, UnsafeRawPointer?.none) ?? nil).flatMap {
                    Unmanaged<AnyObject>.fromOpaque($0).takeRetainedValue() as? NSArray
                }?.compactMap { $0 as? String } : nil
            return AUParameterTree.createParameter(
                withIdentifier: String(id), name: name ?? plain, address: AUParameterTree.address(id, scope, element),
                min: info.minValue, max: info.maxValue, unit: info.unit, unitName: info.unitName?.takeUnretainedValue() as String?,
                flags: info.flags, valueStrings: strings, dependentParameters: nil)
        }
    }
}

/// An `AUAudioUnit` over a version 2 unit.
open class AUAudioUnitV2Bridge: AUAudioUnit, @unchecked Sendable {

    /// The version 2 unit, for as long as this object is kept.
    open var audioUnit: AudioUnit { v2! }
}

// MARK: - State

/// The values of a tree's parameters as data: each one's path and value.
enum AUParameterState {

    static func data(_ tree: AUParameterTree?) -> Data {
        var data = Data(count: 4)
        for parameter in tree?.allParameters ?? [] {
            let path = Array(parameter.keyPath.utf16)
            withUnsafeBytes(of: UInt32(path.count).littleEndian) { data.append(contentsOf: $0) }
            for unit in path { withUnsafeBytes(of: unit.littleEndian) { data.append(contentsOf: $0) } }
            withUnsafeBytes(of: parameter.value.bitPattern.littleEndian) { data.append(contentsOf: $0) }
        }
        data.append(0xFF)
        return data
    }

    static func restore(_ data: Data, to tree: AUParameterTree?) {
        guard let tree else { return }
        let parameters = Dictionary(tree.allParameters.map { ($0.keyPath, $0) }, uniquingKeysWith: { first, _ in first })
        let bytes = [UInt8](data)
        var offset = 4
        func word(_ at: Int) -> UInt32 { (0..<4).reduce(0) { $0 | UInt32(bytes[at + $1]) << (8 * UInt32($1)) } }
        while offset + 4 <= bytes.count {
            let count = Int(word(offset))
            offset += 4
            guard count <= (bytes.count - offset - 4) / 2 else { return }
            let path = String(decoding: (0..<count).map { UInt16(bytes[offset + $0 * 2]) | UInt16(bytes[offset + $0 * 2 + 1]) << 8 }, as: UTF16.self)
            offset += count * 2
            parameters[path]?.value = AUValue(bitPattern: word(offset))
            offset += 4
        }
    }
}
