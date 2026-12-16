import CoreAudioTypes
import CoreVideo
import Foundation

/// An instance of a component: one of this module's units, or a plug-in's.
/// What an instance doesn't do is `unimpErr`, as Apple's dispatch gives for
/// a selector a component has no function for.
class ComponentInstance: @unchecked Sendable {

    let component: AudioUnitComponent

    init(_ component: AudioUnitComponent) {
        self.component = component
    }

    final var reference: AudioComponentInstance { Unmanaged.passUnretained(self).toOpaque().assumingMemoryBound(to: ComponentInstanceRecord.self) }

    static func from(_ reference: AudioComponentInstance) -> ComponentInstance {
        Unmanaged<ComponentInstance>.fromOpaque(UnsafeRawPointer(reference)).takeUnretainedValue()
    }

    func dispose() -> OSStatus {
        Unmanaged.passUnretained(self).release()
        return noErr
    }

    func canDo(_ selector: Int16) -> Bool { false }

    func initialize() -> OSStatus { unimpErr }

    func uninitialize() -> OSStatus { unimpErr }

    func reset(_ scope: AudioUnitScope, _ element: AudioUnitElement) -> OSStatus { unimpErr }

    func propertyInfo(_ id: AudioUnitPropertyID, _ scope: AudioUnitScope, _ element: AudioUnitElement,
                      _ size: UnsafeMutablePointer<UInt32>?, _ writable: UnsafeMutablePointer<DarwinBoolean>?) -> OSStatus { unimpErr }

    func getProperty(_ id: AudioUnitPropertyID, _ scope: AudioUnitScope, _ element: AudioUnitElement,
                     _ data: UnsafeMutableRawPointer, _ size: UnsafeMutablePointer<UInt32>) -> OSStatus { unimpErr }

    func setProperty(_ id: AudioUnitPropertyID, _ scope: AudioUnitScope, _ element: AudioUnitElement, _ data: UnsafeRawPointer?,
                     _ size: UInt32) -> OSStatus { unimpErr }

    func getParameter(_ id: AudioUnitParameterID, _ scope: AudioUnitScope, _ element: AudioUnitElement,
                      _ value: UnsafeMutablePointer<AudioUnitParameterValue>) -> OSStatus { unimpErr }

    func setParameter(_ id: AudioUnitParameterID, _ scope: AudioUnitScope, _ element: AudioUnitElement,
                      _ value: AudioUnitParameterValue, offset: UInt32) -> OSStatus { unimpErr }

    func schedule(_ events: UnsafeBufferPointer<AudioUnitParameterEvent>) -> OSStatus { unimpErr }

    func render(_ flags: UnsafeMutablePointer<AudioUnitRenderActionFlags>, _ time: UnsafePointer<AudioTimeStamp>, bus: UInt32,
                frames: UInt32, _ data: UnsafeMutablePointer<AudioBufferList>) -> OSStatus { unimpErr }

    func process(_ flags: UnsafeMutablePointer<AudioUnitRenderActionFlags>?, _ time: UnsafePointer<AudioTimeStamp>, frames: UInt32,
                 _ data: UnsafeMutablePointer<AudioBufferList>) -> OSStatus { unimpErr }

    func processMultiple(
        _ flags: UnsafeMutablePointer<AudioUnitRenderActionFlags>?, _ time: UnsafePointer<AudioTimeStamp>, frames: UInt32,
        _ inputCount: UInt32, _ inputs: UnsafeMutablePointer<UnsafePointer<AudioBufferList>>,
        _ outputCount: UInt32, _ outputs: UnsafeMutablePointer<UnsafeMutablePointer<AudioBufferList>>
    ) -> OSStatus { unimpErr }

    func start() -> OSStatus { unimpErr }

    func stop() -> OSStatus { unimpErr }

    func addListener(_ id: AudioUnitPropertyID, _ proc: @escaping AudioUnitPropertyListenerProc,
                     _ userData: UnsafeMutableRawPointer?) -> OSStatus { unimpErr }

    func removeListener(_ id: AudioUnitPropertyID, _ userData: UnsafeMutableRawPointer?, all: Bool) -> OSStatus { unimpErr }

    func addNotify(_ proc: @escaping AURenderCallback, _ userData: UnsafeMutableRawPointer?) -> OSStatus { unimpErr }

    func removeNotify(_ userData: UnsafeMutableRawPointer?) -> OSStatus { unimpErr }

    func midiEvent(_ status: UInt32, _ data1: UInt32, _ data2: UInt32, offset: UInt32) -> OSStatus { unimpErr }

    func midiEvents(_ list: UnsafePointer<MIDIEventList>, offset: UInt32) -> OSStatus { unimpErr }

    func sysEx(_ data: UnsafePointer<UInt8>, _ length: UInt32) -> OSStatus { unimpErr }

    func startNote(_ instrument: UInt32, _ group: UInt32, _ note: UnsafeMutablePointer<NoteInstanceID>, offset: UInt32,
                   _ parameters: UnsafePointer<MusicDeviceNoteParams>) -> OSStatus { unimpErr }

    func stopNote(_ group: UInt32, _ note: NoteInstanceID, offset: UInt32) -> OSStatus { unimpErr }
}

/// An instance of a component a process registered with
/// `AudioComponentRegister`: its functions are C's, found by their selectors
/// in its `AudioComponentPlugInInterface`, and take the interface first.
///
/// The functions Apple's headers give pointers to structs take raw ones
/// here, at the same places.
final class PlugInInstance: ComponentInstance, @unchecked Sendable {

    private let interface: UnsafeMutablePointer<AudioComponentPlugInInterface>
    var hasExternalMethodContext: Bool { interface.pointee.methodContext != nil }
    private let methods: [Int16: AudioComponentMethod]

    /// What C functions are given in place of Swift ones, which they call
    /// with the box that has one.
    private final class Box {
        let id: AudioUnitPropertyID
        let listener: AudioUnitPropertyListenerProc?
        let callback: AURenderCallback?
        let userData: UnsafeMutableRawPointer?

        init(id: AudioUnitPropertyID = 0, listener: AudioUnitPropertyListenerProc? = nil, callback: AURenderCallback? = nil,
             userData: UnsafeMutableRawPointer?) {
            self.id = id
            self.listener = listener
            self.callback = callback
            self.userData = userData
        }
    }

    private let lock = NSLock()
    private var listeners: [Box] = []
    private var notifies: [Box] = []
    private var inputs: [AudioUnitElement: Box] = [:]

    private static let selectors: [Int16] = Array(1...30) + [0x101, 0x102, 0x103, 0x104, 0x105, 0x106, 0x107, 0x201, 0x202]

    init(_ component: AudioUnitComponent, _ interface: UnsafeMutablePointer<AudioComponentPlugInInterface>) {
        self.interface = interface
        var methods: [Int16: AudioComponentMethod] = [:]
        for selector in Self.selectors { methods[selector] = interface.pointee.Lookup(selector) }
        self.methods = methods
        super.init(component)
    }

    private var kept: [AnyObject] = []

    /// Keeps what the component was given for as long as it's there.
    func keep(_ object: AnyObject) {
        lock.withLock { kept.append(object) }
    }

    func open() -> OSStatus { interface.pointee.Open(interface, reference) }

    override func dispose() -> OSStatus {
        let status = interface.pointee.Close(interface)
        _ = super.dispose()
        return status
    }

    /// The component's C function for `selector`, as `type`, and what it
    /// takes first.
    func method<T>(_ selector: Int, as type: T.Type) -> (T, UnsafeMutableRawPointer)? {
        guard let method = methods[Int16(selector)] else { return nil }
        return (unsafeBitCast(method, to: type), interface.pointee.methodContext ?? UnsafeMutableRawPointer(interface))
    }

    override func canDo(_ selector: Int16) -> Bool { methods[selector] != nil }

    private typealias Plain = @convention(c) (UnsafeMutableRawPointer) -> OSStatus

    func call(_ selector: Int) -> OSStatus {
        guard let (function, this) = method(selector, as: Plain.self) else { return unimpErr }
        return function(this)
    }

    override func initialize() -> OSStatus { call(kAudioUnitInitializeSelect) }

    override func uninitialize() -> OSStatus { call(kAudioUnitUninitializeSelect) }

    override func start() -> OSStatus { call(kAudioOutputUnitStartSelect) }

    override func stop() -> OSStatus { call(kAudioOutputUnitStopSelect) }

    override func reset(_ scope: AudioUnitScope, _ element: AudioUnitElement) -> OSStatus {
        typealias Function = @convention(c) (UnsafeMutableRawPointer, UInt32, UInt32) -> OSStatus
        guard let (function, this) = method(kAudioUnitResetSelect, as: Function.self) else { return unimpErr }
        return function(this, scope, element)
    }

    // MARK: Properties

    override func propertyInfo(_ id: AudioUnitPropertyID, _ scope: AudioUnitScope, _ element: AudioUnitElement,
                               _ size: UnsafeMutablePointer<UInt32>?, _ writable: UnsafeMutablePointer<DarwinBoolean>?) -> OSStatus {
        typealias Function = @convention(c) (UnsafeMutableRawPointer, UInt32, UInt32, UInt32, UnsafeMutableRawPointer?,
                                             UnsafeMutableRawPointer?) -> OSStatus
        guard let (function, this) = method(kAudioUnitGetPropertyInfoSelect, as: Function.self) else { return unimpErr }
        return function(this, id, scope, element, size, writable)
    }

    override func getProperty(_ id: AudioUnitPropertyID, _ scope: AudioUnitScope, _ element: AudioUnitElement,
                              _ data: UnsafeMutableRawPointer, _ size: UnsafeMutablePointer<UInt32>) -> OSStatus {
        typealias Function = @convention(c) (UnsafeMutableRawPointer, UInt32, UInt32, UInt32, UnsafeMutableRawPointer,
                                             UnsafeMutableRawPointer) -> OSStatus
        guard let (function, this) = method(kAudioUnitGetPropertySelect, as: Function.self) else { return unimpErr }
        return function(this, id, scope, element, data, size)
    }

    /// A render callback as C has it.
    private struct RenderCallback {
        var function: (@convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, UnsafeRawPointer?, UInt32, UInt32,
                                       UnsafeMutableRawPointer?) -> OSStatus)?
        var refCon: UnsafeMutableRawPointer?
    }

    private static let renderTrampoline: @convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, UnsafeRawPointer?, UInt32,
                                                         UInt32, UnsafeMutableRawPointer?) -> OSStatus = {
        box, flags, time, bus, frames, data in
        let box = Unmanaged<Box>.fromOpaque(box!).takeUnretainedValue()
        return box.callback!(
            box.userData ?? UnsafeMutableRawPointer(bitPattern: 1)!, flags!.assumingMemoryBound(to: AudioUnitRenderActionFlags.self),
            time!.assumingMemoryBound(to: AudioTimeStamp.self), bus, frames, data?.assumingMemoryBound(to: AudioBufferList.self))
    }

    private static let listenerTrampoline: @convention(c) (UnsafeMutableRawPointer?, OpaquePointer, UInt32, UInt32, UInt32) -> Void = {
        box, unit, id, scope, element in
        let box = Unmanaged<Box>.fromOpaque(box!).takeUnretainedValue()
        box.listener!(box.userData ?? UnsafeMutableRawPointer(bitPattern: 1)!, AudioComponentInstance(unit), id, scope, element)
    }

    override func setProperty(_ id: AudioUnitPropertyID, _ scope: AudioUnitScope, _ element: AudioUnitElement, _ data: UnsafeRawPointer?,
                              _ size: UInt32) -> OSStatus {
        typealias Function = @convention(c) (UnsafeMutableRawPointer, UInt32, UInt32, UInt32, UnsafeRawPointer?, UInt32) -> OSStatus
        guard let (function, this) = method(kAudioUnitSetPropertySelect, as: Function.self) else { return unimpErr }
        // A callback is a Swift function: the component is given one of C's
        // that calls it.
        guard id == kAudioUnitProperty_SetRenderCallback, let data, Int(size) == MemoryLayout<AURenderCallbackStruct>.size else {
            return function(this, id, scope, element, data, size)
        }
        let given = data.assumingMemoryBound(to: AURenderCallbackStruct.self).pointee
        var callback = RenderCallback()
        var box: Box?
        if let proc = given.inputProc {
            let made = Box(callback: proc, userData: given.inputProcRefCon)
            callback = RenderCallback(function: Self.renderTrampoline, refCon: Unmanaged.passUnretained(made).toOpaque())
            box = made
        }
        let status = function(this, id, scope, element, &callback, UInt32(MemoryLayout<RenderCallback>.size))
        if status == noErr { lock.withLock { inputs[element] = box } }
        return status
    }

    override func addListener(_ id: AudioUnitPropertyID, _ proc: @escaping AudioUnitPropertyListenerProc,
                              _ userData: UnsafeMutableRawPointer?) -> OSStatus {
        typealias Function = @convention(c) (
            UnsafeMutableRawPointer, UInt32, @convention(c) (UnsafeMutableRawPointer?, OpaquePointer, UInt32, UInt32, UInt32) -> Void,
            UnsafeMutableRawPointer?) -> OSStatus
        guard let (function, this) = method(kAudioUnitAddPropertyListenerSelect, as: Function.self) else { return unimpErr }
        let box = Box(id: id, listener: proc, userData: userData)
        lock.withLock { listeners.append(box) }
        return function(this, id, Self.listenerTrampoline, Unmanaged.passUnretained(box).toOpaque())
    }

    override func removeListener(_ id: AudioUnitPropertyID, _ userData: UnsafeMutableRawPointer?, all: Bool) -> OSStatus {
        typealias Function = @convention(c) (
            UnsafeMutableRawPointer, UInt32, @convention(c) (UnsafeMutableRawPointer?, OpaquePointer, UInt32, UInt32, UInt32) -> Void,
            UnsafeMutableRawPointer?) -> OSStatus
        guard let (function, this) = method(kAudioUnitRemovePropertyListenerWithUserDataSelect, as: Function.self) else { return unimpErr }
        let removed = lock.withLock { listeners.filter { $0.id == id && (all || $0.userData == userData) } }
        var status = noErr
        for box in removed { status = function(this, id, Self.listenerTrampoline, Unmanaged.passUnretained(box).toOpaque()) }
        lock.withLock { listeners.removeAll { box in removed.contains { $0 === box } } }
        return status
    }

    private typealias NotifyFunction = @convention(c) (
        UnsafeMutableRawPointer,
        @convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, UnsafeRawPointer?, UInt32, UInt32,
                        UnsafeMutableRawPointer?) -> OSStatus,
        UnsafeMutableRawPointer?) -> OSStatus

    override func addNotify(_ proc: @escaping AURenderCallback, _ userData: UnsafeMutableRawPointer?) -> OSStatus {
        guard let (function, this) = method(kAudioUnitAddRenderNotifySelect, as: NotifyFunction.self) else { return unimpErr }
        let box = Box(callback: proc, userData: userData)
        lock.withLock { notifies.append(box) }
        return function(this, Self.renderTrampoline, Unmanaged.passUnretained(box).toOpaque())
    }

    override func removeNotify(_ userData: UnsafeMutableRawPointer?) -> OSStatus {
        guard let (function, this) = method(kAudioUnitRemoveRenderNotifySelect, as: NotifyFunction.self) else { return unimpErr }
        let removed = lock.withLock { notifies.filter { $0.userData == userData } }
        var status = noErr
        for box in removed { status = function(this, Self.renderTrampoline, Unmanaged.passUnretained(box).toOpaque()) }
        lock.withLock { notifies.removeAll { $0.userData == userData } }
        return status
    }

    // MARK: Parameters

    override func getParameter(_ id: AudioUnitParameterID, _ scope: AudioUnitScope, _ element: AudioUnitElement,
                               _ value: UnsafeMutablePointer<AudioUnitParameterValue>) -> OSStatus {
        typealias Function = @convention(c) (UnsafeMutableRawPointer, UInt32, UInt32, UInt32, UnsafeMutableRawPointer) -> OSStatus
        guard let (function, this) = method(kAudioUnitGetParameterSelect, as: Function.self) else { return unimpErr }
        return function(this, id, scope, element, value)
    }

    override func setParameter(_ id: AudioUnitParameterID, _ scope: AudioUnitScope, _ element: AudioUnitElement,
                               _ value: AudioUnitParameterValue, offset: UInt32) -> OSStatus {
        typealias Function = @convention(c) (UnsafeMutableRawPointer, UInt32, UInt32, UInt32, Float, UInt32) -> OSStatus
        guard let (function, this) = method(kAudioUnitSetParameterSelect, as: Function.self) else { return unimpErr }
        return function(this, id, scope, element, value, offset)
    }

    override func schedule(_ events: UnsafeBufferPointer<AudioUnitParameterEvent>) -> OSStatus {
        typealias Function = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer?, UInt32) -> OSStatus
        guard let (function, this) = method(kAudioUnitScheduleParametersSelect, as: Function.self) else { return unimpErr }
        return function(this, events.baseAddress, UInt32(events.count))
    }

    // MARK: Rendering

    override func render(_ flags: UnsafeMutablePointer<AudioUnitRenderActionFlags>, _ time: UnsafePointer<AudioTimeStamp>, bus: UInt32,
                         frames: UInt32, _ data: UnsafeMutablePointer<AudioBufferList>) -> OSStatus {
        typealias Function = @convention(c) (UnsafeMutableRawPointer, UnsafeMutableRawPointer, UnsafeRawPointer, UInt32, UInt32,
                                             UnsafeMutableRawPointer) -> OSStatus
        guard let (function, this) = method(kAudioUnitRenderSelect, as: Function.self) else { return unimpErr }
        return function(this, flags, time, bus, frames, data)
    }

    override func process(_ flags: UnsafeMutablePointer<AudioUnitRenderActionFlags>?, _ time: UnsafePointer<AudioTimeStamp>, frames: UInt32,
                          _ data: UnsafeMutablePointer<AudioBufferList>) -> OSStatus {
        typealias Function = @convention(c) (UnsafeMutableRawPointer, UnsafeMutableRawPointer?, UnsafeRawPointer, UInt32,
                                             UnsafeMutableRawPointer) -> OSStatus
        guard let (function, this) = method(kAudioUnitProcessSelect, as: Function.self) else { return unimpErr }
        return function(this, flags, time, frames, data)
    }

    override func processMultiple(
        _ flags: UnsafeMutablePointer<AudioUnitRenderActionFlags>?, _ time: UnsafePointer<AudioTimeStamp>, frames: UInt32,
        _ inputCount: UInt32, _ inputs: UnsafeMutablePointer<UnsafePointer<AudioBufferList>>,
        _ outputCount: UInt32, _ outputs: UnsafeMutablePointer<UnsafeMutablePointer<AudioBufferList>>
    ) -> OSStatus {
        typealias Function = @convention(c) (UnsafeMutableRawPointer, UnsafeMutableRawPointer?, UnsafeRawPointer, UInt32, UInt32,
                                             UnsafeMutableRawPointer, UInt32, UnsafeMutableRawPointer) -> OSStatus
        guard let (function, this) = method(kAudioUnitProcessMultipleSelect, as: Function.self) else { return unimpErr }
        return function(this, flags, time, frames, inputCount, inputs, outputCount, outputs)
    }

    // MARK: Music devices

    override func midiEvent(_ status: UInt32, _ data1: UInt32, _ data2: UInt32, offset: UInt32) -> OSStatus {
        typealias Function = @convention(c) (UnsafeMutableRawPointer, UInt32, UInt32, UInt32, UInt32) -> OSStatus
        guard let (function, this) = method(kMusicDeviceMIDIEventSelect, as: Function.self) else { return unimpErr }
        return function(this, status, data1, data2, offset)
    }

    override func midiEvents(_ list: UnsafePointer<MIDIEventList>, offset: UInt32) -> OSStatus {
        typealias Function = @convention(c) (UnsafeMutableRawPointer, UInt32, UnsafeRawPointer) -> OSStatus
        guard let (function, this) = method(kMusicDeviceMIDIEventListSelect, as: Function.self) else { return unimpErr }
        return function(this, offset, list)
    }

    override func sysEx(_ data: UnsafePointer<UInt8>, _ length: UInt32) -> OSStatus {
        typealias Function = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, UInt32) -> OSStatus
        guard let (function, this) = method(kMusicDeviceSysExSelect, as: Function.self) else { return unimpErr }
        return function(this, data, length)
    }

    override func startNote(_ instrument: UInt32, _ group: UInt32, _ note: UnsafeMutablePointer<NoteInstanceID>, offset: UInt32,
                            _ parameters: UnsafePointer<MusicDeviceNoteParams>) -> OSStatus {
        typealias Function = @convention(c) (UnsafeMutableRawPointer, UInt32, UInt32, UnsafeMutableRawPointer, UInt32,
                                             UnsafeRawPointer) -> OSStatus
        guard let (function, this) = method(kMusicDeviceStartNoteSelect, as: Function.self) else { return unimpErr }
        return function(this, instrument, group, note, offset, parameters)
    }

    override func stopNote(_ group: UInt32, _ note: NoteInstanceID, offset: UInt32) -> OSStatus {
        typealias Function = @convention(c) (UnsafeMutableRawPointer, UInt32, UInt32, UInt32) -> OSStatus
        guard let (function, this) = method(kMusicDeviceStopNoteSelect, as: Function.self) else { return unimpErr }
        return function(this, group, note, offset)
    }
}

/// The component instance, if it's a plug-in's: what there is of codecs and
/// file components are.
func plugIn(_ reference: AudioComponentInstance) -> PlugInInstance? {
    ComponentInstance.from(reference) as? PlugInInstance
}
