import CoreAudioTypes
import CoreVideo
import Foundation
import Glibc

// Those who change a unit's parameters tell those who show them, here as in
// Apple's: not the unit, so a parameter set with `AudioUnitSetParameter`
// tells no one.

/// A listener: what it's told of, and what it has yet to be.
///
/// What happens is told after the interval, on the listener's queue or run
/// loop, and a parameter's changes since as its latest value.
final class EventListener: @unchecked Sendable {

    /// What's listened for, whatever it is of: a unit's parameter or its
    /// property.
    struct Key: Hashable {
        let type: UInt32
        let unit: AudioUnit
        let id: UInt32
        let scope: UInt32
        let element: UInt32

        init(_ event: AudioUnitEvent) {
            type = event.mEventType.rawValue
            if event.mEventType == .propertyChange {
                let property = event.mArgument.mProperty
                (unit, id, scope, element) = (property.mAudioUnit, property.mPropertyID, property.mScope, property.mElement)
            } else {
                let parameter = event.mArgument.mParameter
                (unit, id, scope, element) = (parameter.mAudioUnit, parameter.mParameterID, parameter.mScope, parameter.mElement)
            }
        }
    }

    final class Registration: @unchecked Sendable {
        let object: UnsafeMutableRawPointer?
        let key: Key

        init(object: UnsafeMutableRawPointer?, key: Key) {
            self.object = object
            self.key = key
        }
    }

    struct Pending {
        let registration: Registration
        let event: AudioUnitEvent
        var hostTime: UInt64
        var value: AudioUnitParameterValue
    }

    typealias Handler = (UnsafeMutableRawPointer?, UnsafePointer<AudioUnitEvent>, UInt64, AudioUnitParameterValue) -> Void

    let interval: TimeInterval
    let granularity: UInt64
    let handler: Handler
    /// Runs something after a delay.
    let schedule: (TimeInterval, @escaping @Sendable () -> Void) -> Void

    private let lock = NSLock()
    private var registrations: [Registration] = []
    private var pending: [Pending] = []
    private var isScheduled = false
    private var isDisposed = false

    init(interval: Float32, granularity: Float32, handler: @escaping Handler,
         schedule: @escaping (TimeInterval, @escaping @Sendable () -> Void) -> Void) {
        self.interval = interval.isFinite ? min(max(TimeInterval(interval), 0), Double(Int64.max / 1_000_000_000)) : 0
        self.granularity = granularity > 0 ? UInt64(exactly: (Double(granularity) * 1e9).rounded()) ?? .max : 0
        self.handler = handler
        self.schedule = schedule
    }

    static func from(_ reference: AUEventListenerRef) -> EventListener {
        Unmanaged<EventListener>.fromOpaque(UnsafeRawPointer(reference)).takeUnretainedValue()
    }

    // Every listener there is, to be told.
    private static let allLock = NSLock()
    nonisolated(unsafe) private static var all: [EventListener] = []

    func register() -> AUEventListenerRef {
        Self.allLock.withLock { Self.all.append(self) }
        return AUEventListenerRef(Unmanaged.passRetained(self).toOpaque())
    }

    func dispose() {
        Self.allLock.withLock { Self.all.removeAll { $0 === self } }
        let registrations = lock.withLock {
            isDisposed = true
            pending = []
            defer { self.registrations = [] }
            return self.registrations
        }
        for registration in registrations { stopListening(to: registration) }
        Unmanaged.passUnretained(self).release()
    }

    // MARK: What's listened for

    func add(_ object: UnsafeMutableRawPointer?, _ event: AudioUnitEvent) -> OSStatus {
        let registration = Registration(object: object, key: Key(event))
        let added = lock.withLock {
            guard !isDisposed else { return false }
            registrations.append(registration)
            return true
        }
        guard added else { return kAudio_ParamError }
        guard event.mEventType == .propertyChange else { return noErr }
        // Use a distinct token per registration. Removal matches the
        // property and token, including when scopes share a property ID.
        let status = AudioUnitAddPropertyListener(registration.key.unit, registration.key.id,
            { [weak self, weak registration] _, _, _, scope, element in
                guard let registration, scope == registration.key.scope, element == registration.key.element else { return }
                self?.tell(event, value: 0, only: registration)
            }, Unmanaged.passUnretained(registration).toOpaque())
        if status != noErr {
            lock.withLock { registrations.removeAll { $0 === registration } }
        }
        return status
    }

    /// A unit may be disposed before its listeners.
    static func detach(_ unit: AudioUnit) {
        for listener in allLock.withLock({ all }) {
            listener.lock.withLock {
                listener.registrations.removeAll { $0.key.unit == unit }
                listener.pending.removeAll { $0.registration.key.unit == unit }
            }
        }
    }

    func remove(_ object: UnsafeMutableRawPointer?, _ event: AudioUnitEvent) -> OSStatus {
        let key = Key(event)
        let removed: Registration? = lock.withLock {
            guard let index = registrations.firstIndex(where: { $0.object == object && $0.key == key }) else { return nil }
            let registration = registrations.remove(at: index)
            pending.removeAll { $0.registration === registration }
            return registration
        }
        guard let removed else { return kAudio_ParamError }
        stopListening(to: removed)
        return noErr
    }

    private func stopListening(to registration: Registration) {
        guard registration.key.type == AudioUnitEventType.propertyChange.rawValue else { return }
        AudioUnitRemovePropertyListenerWithUserData(
            registration.key.unit, registration.key.id, { _, _, _, _, _ in }, Unmanaged.passUnretained(registration).toOpaque())
    }

    // MARK: Telling

    /// Tells every listener of an event, but the one that sent it, for the
    /// object it did.
    static func notify(_ sender: AUEventListenerRef?, _ object: UnsafeMutableRawPointer?, _ event: AudioUnitEvent) {
        var value: AudioUnitParameterValue = 0
        if event.mEventType == .parameterValueChange {
            let parameter = event.mArgument.mParameter
            _ = AudioUnitGetParameter(parameter.mAudioUnit, parameter.mParameterID, parameter.mScope, parameter.mElement, &value)
        }
        let sender = sender.map(from)
        for listener in allLock.withLock({ all }) {
            listener.tell(event, value: value, skipping: listener === sender ? .some(object) : nil)
        }
    }

    func tell(_ event: AudioUnitEvent, value: AudioUnitParameterValue, skipping sender: UnsafeMutableRawPointer?? = nil,
              only target: Registration? = nil) {
        let key = Key(event)
        let now = AudioQueue.hostTime()
        lock.lock()
        for registration in registrations where registration.key == key {
            if let target, target !== registration { continue }
            if let sender, sender == registration.object { continue }
            // A parameter's value takes the place of one told of just
            // before, with nothing in between.
            if event.mEventType == .parameterValueChange,
               let index = pending.lastIndex(where: { $0.registration.object == registration.object && Self.isSameParameter($0.event, key) }),
               pending[index].event.mEventType == .parameterValueChange,
               granularity == 0 || now &- pending[index].hostTime < granularity {
                pending[index].value = value
            } else {
                pending.append(Pending(registration: registration, event: event, hostTime: now, value: value))
            }
        }
        let isNeeded = !pending.isEmpty && !isScheduled && !isDisposed
        if isNeeded { isScheduled = true }
        lock.unlock()
        if isNeeded { schedule(interval) { self.deliver() } }
    }

    private static func isSameParameter(_ event: AudioUnitEvent, _ key: Key) -> Bool {
        guard event.mEventType != .propertyChange else { return false }
        let parameter = event.mArgument.mParameter
        return parameter.mAudioUnit == key.unit && parameter.mParameterID == key.id && parameter.mScope == key.scope
            && parameter.mElement == key.element
    }

    private func deliver() {
        let events: [Pending] = lock.withLock {
            isScheduled = false
            defer { pending = [] }
            return isDisposed ? [] : pending
        }
        for item in events {
            // An earlier callback may remove a registration or dispose the listener.
            guard lock.withLock({ !isDisposed && registrations.contains { $0 === item.registration } }) else { continue }
            var event = item.event
            handler(item.registration.object, &event, item.hostTime, item.value)
        }
    }
}

private func onQueue(_ queue: DispatchQueue) -> (TimeInterval, @escaping @Sendable () -> Void) -> Void {
    { delay, work in queue.asyncAfter(deadline: .now() + delay, execute: work) }
}

/// A run loop is told with a timer in its mode; the current one, with none.
private func onRunLoop(_ runLoop: CFRunLoop?, _ mode: CFString?) -> (TimeInterval, @escaping @Sendable () -> Void) -> Void {
    let runLoop = runLoop ?? RunLoop.current
    let mode = mode.map { CFRunLoopMode($0).runLoopMode } ?? .default
    return { delay, work in runLoop.add(Timer(timeInterval: max(delay, 1e-4), repeats: false) { _ in work() }, forMode: mode) }
}

private func event(_ parameter: AudioUnitParameter) -> AudioUnitEvent {
    AudioUnitEvent(mEventType: .parameterValueChange, mArgument: .init(mParameter: parameter))
}

// MARK: - Listeners of parameters

/// A listener to parameters, told on a queue at most each interval.
@discardableResult
public func AUListenerCreateWithDispatchQueue(
    _ outListener: UnsafeMutablePointer<AUParameterListenerRef?>,
    _ inNotificationInterval: Float32,
    _ inDispatchQueue: DispatchQueue,
    _ inBlock: @escaping AUParameterListenerBlock
) -> OSStatus {
    outListener.pointee = EventListener(interval: inNotificationInterval, granularity: 0, handler: { object, event, _, value in
        var parameter = event.pointee.mArgument.mParameter
        inBlock(object, &parameter, value)
    }, schedule: onQueue(inDispatchQueue)).register()
    return noErr
}

/// A listener to parameters, told on a run loop at most each interval.
@discardableResult
public func AUListenerCreate(
    _ inProc: @escaping AUParameterListenerProc,
    _ inUserData: UnsafeMutableRawPointer,
    _ inRunLoop: CFRunLoop?,
    _ inRunLoopMode: CFString?,
    _ inNotificationInterval: Float32,
    _ outListener: UnsafeMutablePointer<AUParameterListenerRef?>
) -> OSStatus {
    outListener.pointee = EventListener(interval: inNotificationInterval, granularity: 0, handler: { object, event, _, value in
        var parameter = event.pointee.mArgument.mParameter
        inProc(inUserData, object, &parameter, value)
    }, schedule: onRunLoop(inRunLoop, inRunLoopMode)).register()
    return noErr
}

/// Ends a listener, of either kind.
@discardableResult
public func AUListenerDispose(_ inListener: AUParameterListenerRef) -> OSStatus {
    EventListener.from(inListener).dispose()
    return noErr
}

/// Listens to a parameter, for an object that's given when it changes.
@discardableResult
public func AUListenerAddParameter(
    _ inListener: AUParameterListenerRef,
    _ inObject: UnsafeMutableRawPointer?,
    _ inParameter: UnsafePointer<AudioUnitParameter>
) -> OSStatus {
    EventListener.from(inListener).add(inObject, event(inParameter.pointee))
}

/// Stops listening to a parameter: `kAudio_ParamError` if it wasn't.
@discardableResult
public func AUListenerRemoveParameter(
    _ inListener: AUParameterListenerRef,
    _ inObject: UnsafeMutableRawPointer?,
    _ inParameter: UnsafePointer<AudioUnitParameter>
) -> OSStatus {
    EventListener.from(inListener).remove(inObject, event(inParameter.pointee))
}

/// Sets a parameter and tells its listeners, but the one that set it. One
/// that's already so is told to no one.
@discardableResult
public func AUParameterSet(
    _ inSendingListener: AUParameterListenerRef?,
    _ inSendingObject: UnsafeMutableRawPointer?,
    _ inParameter: UnsafePointer<AudioUnitParameter>,
    _ inValue: AudioUnitParameterValue,
    _ inBufferOffsetInFrames: UInt32
) -> OSStatus {
    let parameter = inParameter.pointee
    var current: AudioUnitParameterValue = 0
    var status = AudioUnitGetParameter(parameter.mAudioUnit, parameter.mParameterID, parameter.mScope, parameter.mElement, &current)
    if status == noErr, current == inValue { return noErr }
    status = AudioUnitSetParameter(
        parameter.mAudioUnit, parameter.mParameterID, parameter.mScope, parameter.mElement, inValue, inBufferOffsetInFrames)
    guard status == noErr else { return status }
    return AUParameterListenerNotify(inSendingListener, inSendingObject, inParameter)
}

/// Tells a parameter's listeners that it changed.
@discardableResult
public func AUParameterListenerNotify(
    _ inSendingListener: AUParameterListenerRef?,
    _ inSendingObject: UnsafeMutableRawPointer?,
    _ inParameter: UnsafePointer<AudioUnitParameter>
) -> OSStatus {
    EventListener.notify(inSendingListener, inSendingObject, event(inParameter.pointee))
    return noErr
}

// MARK: - Listeners of events

/// Schedule the delivery itself on a host runtime's queue or run loop.
/// The host must execute each submitted closure once, even after disposal.
@_spi(CAudioComponent)
public func AUEventListenerCreateWithScheduler(
    _ result: UnsafeMutablePointer<AUEventListenerRef?>, _ interval: Float32, _ granularity: Float32,
    _ schedule: @escaping (TimeInterval, @escaping @Sendable () -> Void) -> Void,
    _ handler: @escaping AUEventListenerBlock
) -> OSStatus {
    result.pointee = nil
    guard interval.isFinite, interval >= 0, granularity.isFinite, granularity >= 0 else { return kAudio_ParamError }
    result.pointee = EventListener(interval: interval, granularity: granularity, handler: handler, schedule: schedule).register()
    return noErr
}

/// A listener to parameters, their gestures and properties, told on a queue.
/// A parameter's changes closer than the granularity are told as one.
@discardableResult
public func AUEventListenerCreateWithDispatchQueue(
    _ outListener: UnsafeMutablePointer<AUEventListenerRef?>,
    _ inNotificationInterval: Float32,
    _ inValueChangeGranularity: Float32,
    _ inDispatchQueue: DispatchQueue,
    _ inBlock: @escaping AUEventListenerBlock
) -> OSStatus {
    outListener.pointee = EventListener(
        interval: inNotificationInterval, granularity: inValueChangeGranularity, handler: inBlock, schedule: onQueue(inDispatchQueue)
    ).register()
    return noErr
}

/// A listener to parameters, their gestures and properties, told on a run
/// loop.
@discardableResult
public func AUEventListenerCreate(
    _ inProc: @escaping AUEventListenerProc,
    _ inUserData: UnsafeMutableRawPointer?,
    _ inRunLoop: CFRunLoop?,
    _ inRunLoopMode: CFString?,
    _ inNotificationInterval: Float32,
    _ inValueChangeGranularity: Float32,
    _ outListener: UnsafeMutablePointer<AUEventListenerRef?>
) -> OSStatus {
    outListener.pointee = EventListener(
        interval: inNotificationInterval, granularity: inValueChangeGranularity,
        handler: { object, event, time, value in inProc(inUserData, object, event, time, value) },
        schedule: onRunLoop(inRunLoop, inRunLoopMode)
    ).register()
    return noErr
}

@discardableResult
public func AUEventListenerAddEventType(
    _ inListener: AUEventListenerRef,
    _ inObject: UnsafeMutableRawPointer?,
    _ inEvent: UnsafePointer<AudioUnitEvent>
) -> OSStatus {
    EventListener.from(inListener).add(inObject, inEvent.pointee)
}

@discardableResult
public func AUEventListenerRemoveEventType(
    _ inListener: AUEventListenerRef,
    _ inObject: UnsafeMutableRawPointer?,
    _ inEvent: UnsafePointer<AudioUnitEvent>
) -> OSStatus {
    EventListener.from(inListener).remove(inObject, inEvent.pointee)
}

/// Tells an event's listeners that it happened.
@discardableResult
public func AUEventListenerNotify(
    _ inSendingListener: AUEventListenerRef?,
    _ inSendingObject: UnsafeMutableRawPointer?,
    _ inEvent: UnsafePointer<AudioUnitEvent>
) -> OSStatus {
    EventListener.notify(inSendingListener, inSendingObject, inEvent.pointee)
    return noErr
}

// MARK: - Values

/// What a unit says of a parameter.
private func information(_ parameter: AudioUnitParameter) -> AudioUnitParameterInfo? {
    var info = AudioUnitParameterInfo()
    var size = UInt32(MemoryLayout<AudioUnitParameterInfo>.size)
    let status = withUnsafeMutableBytes(of: &info) {
        AudioUnitGetProperty(parameter.mAudioUnit, kAudioUnitProperty_ParameterInfo, parameter.mScope, parameter.mParameterID,
                             $0.baseAddress!, &size)
    }
    return status == noErr ? info : nil
}

/// How a parameter's range is drawn out along a control.
enum ParameterCurve {

    static func value(_ linear: Double, _ low: Double, _ high: Double, _ flags: AudioUnitParameterOptions) -> Double {
        let place = min(max(linear, 0), 1)
        if flags.contains(.flag_DisplayLogarithmic) {
            let start = log(max(low, 1e-5))
            return exp(start + place * (log(max(high, 1e-5)) - start))
        }
        if displayType(flags) == .flag_DisplayExponential {
            return log(place * (exp(high) - exp(low)) + exp(low))
        }
        let drawn = switch displayType(flags) {
        case .flag_DisplaySquareRoot: place * place
        case .flag_DisplaySquared: place.squareRoot()
        case .flag_DisplayCubed: cbrt(place)
        case .flag_DisplayCubeRoot: place * place * place
        default: place
        }
        return low + drawn * (high - low)
    }

    static func linear(_ value: Double, _ low: Double, _ high: Double, _ flags: AudioUnitParameterOptions) -> Double {
        guard high > low else { return 0 }
        let value = min(max(value, low), high)
        if flags.contains(.flag_DisplayLogarithmic) {
            let start = log(max(low, 1e-5))
            return (log(max(value, 1e-5)) - start) / (log(max(high, 1e-5)) - start)
        }
        if displayType(flags) == .flag_DisplayExponential {
            return (exp(value) - exp(low)) / (exp(high) - exp(low))
        }
        let place = (value - low) / (high - low)
        return switch displayType(flags) {
        case .flag_DisplaySquareRoot: place.squareRoot()
        case .flag_DisplaySquared: place * place
        case .flag_DisplayCubed: place * place * place
        case .flag_DisplayCubeRoot: cbrt(place)
        default: place
        }
    }

    private static func displayType(_ flags: AudioUnitParameterOptions) -> AudioUnitParameterOptions {
        flags.intersection(.flag_DisplayMask).subtracting(.flag_DisplayLogarithmic)
    }
}

/// Where a parameter's value is along a control, from 0 to 1.
@discardableResult
public func AUParameterValueToLinear(_ inParameterValue: AudioUnitParameterValue, _ inParameter: UnsafePointer<AudioUnitParameter>) -> Float32 {
    guard let info = information(inParameter.pointee) else { return 0 }
    return Float32(ParameterCurve.linear(Double(inParameterValue), Double(info.minValue), Double(info.maxValue), info.flags))
}

/// A parameter's value at a place along a control, from 0 to 1.
@discardableResult
public func AUParameterValueFromLinear(_ inLinearValue: Float32, _ inParameter: UnsafePointer<AudioUnitParameter>) -> AudioUnitParameterValue {
    guard let info = information(inParameter.pointee) else { return 0 }
    return Float32(ParameterCurve.value(Double(inLinearValue), Double(info.minValue), Double(info.maxValue), info.flags))
}

/// A parameter's value as text, in `inTextBuffer`, with as many digits as
/// its range asks for: those its largest value takes, or the value's own
/// where it's shown as a logarithm, are left of the point.
@discardableResult
public func AUParameterFormatValue(
    _ inParameterValue: Float64,
    _ inParameter: UnsafePointer<AudioUnitParameter>,
    _ inTextBuffer: UnsafeMutablePointer<CChar>,
    _ inDigits: UInt32
) -> UnsafeMutablePointer<CChar> {
    inTextBuffer.pointee = 0
    guard let info = information(inParameter.pointee) else { return inTextBuffer }
    let largest = info.flags.contains(.flag_DisplayLogarithmic)
        ? abs(inParameterValue) : Double(max(abs(info.minValue), abs(info.maxValue)))
    let whole = !largest.isFinite || largest < 1 ? 1 : Int(log10(largest)) + 1
    // The caller supplies a 32-byte buffer. Use scientific notation when
    // the whole part alone would exceed it.
    var text = String(format: "%.*f", max(Int(min(inDigits, 28)) - whole, 0), inParameterValue)
    if text.utf8.count >= 32 { text = String(format: "%.16e", inParameterValue) }
    _ = text.withCString { strcpy(inTextBuffer, $0) }
    return inTextBuffer
}

/// How a parameter's flags say it's shown.
@discardableResult
public func GetAudioUnitParameterDisplayType(_ flags: AudioUnitParameterOptions) -> AudioUnitParameterOptions {
    flags.intersection(.flag_DisplayMask)
}

/// A parameter's flags with how it's shown.
@discardableResult
public func SetAudioUnitParameterDisplayType(
    _ flags: AudioUnitParameterOptions,
    _ displayType: AudioUnitParameterOptions
) -> AudioUnitParameterOptions {
    flags.subtracting(.flag_DisplayMask).union(displayType)
}
