import CoreAudioTypes
import CoreVideo
import Foundation

// A single process-local session. Preferences do not reconfigure hardware.
private final class AudioSessionState: @unchecked Sendable {
    static let shared = AudioSessionState()
    let lock = NSLock()
    var initialized = false
    var active = false

    final class Listener {
        let callback: AudioSessionPropertyListener
        let context: UnsafeMutableRawPointer?
        init(_ callback: @escaping AudioSessionPropertyListener, _ context: UnsafeMutableRawPointer?) {
            self.callback = callback
            self.context = context
        }

        func matches(_ proc: AudioSessionPropertyListener, _ data: UnsafeMutableRawPointer?) -> Bool {
            context == data && unsafeBitCast(callback, to: UInt.self) == unsafeBitCast(proc, to: UInt.self)
        }
    }

    var listeners: [Int: [Listener]] = [:]
    var preferences: [Int: Data] = [
        kAudioSessionProperty_AudioCategory: bytes(UInt32(kAudioSessionCategory_SoloAmbientSound)),
        kAudioSessionProperty_Mode: bytes(UInt32(kAudioSessionMode_Default)),
        kAudioSessionProperty_PreferredHardwareSampleRate: bytes(44100.0),
        kAudioSessionProperty_PreferredHardwareIOBufferDuration: bytes(Float(0.0116)),
        kAudioSessionProperty_OverrideAudioRoute: bytes(UInt32(0)),
        kAudioSessionProperty_OverrideCategoryMixWithOthers: bytes(UInt32(0)),
        kAudioSessionProperty_OverrideCategoryDefaultToSpeaker: bytes(UInt32(0)),
        kAudioSessionProperty_OverrideCategoryEnableBluetoothInput: bytes(UInt32(0)),
        kAudioSessionProperty_OtherMixableAudioShouldDuck: bytes(UInt32(0))
    ]
    let hardware: [Int: Data] = [
        kAudioSessionProperty_CurrentHardwareSampleRate: bytes(44100.0),
        kAudioSessionProperty_CurrentHardwareIOBufferDuration: bytes(Float(0.0116)),
        kAudioSessionProperty_CurrentHardwareInputNumberChannels: bytes(UInt32(0)),
        kAudioSessionProperty_CurrentHardwareOutputNumberChannels: bytes(UInt32(2)),
        kAudioSessionProperty_CurrentHardwareOutputVolume: bytes(Float(1)),
        kAudioSessionProperty_OtherAudioIsPlaying: bytes(UInt32(0)),
        kAudioSessionProperty_AudioInputAvailable: bytes(UInt32(0))
    ]

    private static func bytes<T>(_ value: T) -> Data { withUnsafeBytes(of: value) { Data($0) } }

    func size(_ id: Int) -> Int? {
        if id == kAudioSessionProperty_AudioRoute { return MemoryLayout<UnsafeRawPointer>.size }
        return preferences[id]?.count ?? hardware[id]?.count
    }
}

private let session = AudioSessionState.shared
private let unsupported = OSStatus(kAudioSessionUnsupportedPropertyError)
private let wrongSize = OSStatus(kAudioSessionBadPropertySizeError)

/// The virtual session has no external interruption source.
@discardableResult
public func AudioSessionInitialize(_ runLoop: CFRunLoop?, _ mode: CFString?,
                                   _ interruption: AudioSessionInterruptionListener?, _ context: UnsafeMutableRawPointer?) -> OSStatus {
    session.lock.withLock {
        guard !session.initialized else { return OSStatus(kAudioSessionAlreadyInitialized) }
        session.initialized = true
        return noErr
    }
}

@discardableResult
public func AudioSessionSetActive(_ active: Bool) -> OSStatus {
    AudioSessionSetActiveWithFlags(active, 0)
}

@discardableResult
public func AudioSessionSetActiveWithFlags(_ active: Bool, _ flags: UInt32) -> OSStatus {
    guard flags & ~UInt32(kAudioSessionSetActiveFlag_NotifyOthersOnDeactivation) == 0 else { return kAudio_ParamError }
    session.lock.withLock { session.active = active }
    return noErr
}

@discardableResult
public func AudioSessionGetPropertySize(_ id: AudioSessionPropertyID, _ size: UnsafeMutablePointer<UInt32>) -> OSStatus {
    guard let count = session.lock.withLock({ session.size(Int(id)) }) else { return unsupported }
    size.pointee = UInt32(count)
    return noErr
}

@discardableResult
public func AudioSessionGetProperty(_ id: AudioSessionPropertyID, _ size: UnsafeMutablePointer<UInt32>,
                                    _ output: UnsafeMutableRawPointer) -> OSStatus {
    let key = Int(id)
    let capacity = size.pointee
    let status = AudioSessionGetPropertySize(id, size)
    guard status == noErr else { return status }
    guard capacity >= size.pointee else { return wrongSize }
    if key == kAudioSessionProperty_AudioRoute {
        let route = Unmanaged.passRetained("Speaker" as NSString).toOpaque()
        output.storeBytes(of: route, as: UnsafeMutableRawPointer.self)
    } else {
        let data = session.lock.withLock { session.preferences[key] ?? session.hardware[key] }
        guard let data else { return unsupported }
        data.copyBytes(to: output.assumingMemoryBound(to: UInt8.self), count: data.count)
    }
    return noErr
}

@discardableResult
public func AudioSessionSetProperty(_ id: AudioSessionPropertyID, _ size: UInt32, _ value: UnsafeRawPointer) -> OSStatus {
    let key = Int(id)
    guard let count = session.lock.withLock({ session.preferences[key]?.count }) else { return unsupported }
    guard count == size else { return wrongSize }
    if key == kAudioSessionProperty_PreferredHardwareSampleRate {
        let rate = value.loadUnaligned(as: Double.self)
        guard rate.isFinite && rate > 0 else { return kAudio_ParamError }
    }
    if key == kAudioSessionProperty_PreferredHardwareIOBufferDuration {
        let duration = value.loadUnaligned(as: Float.self)
        guard duration.isFinite && duration > 0 else { return kAudio_ParamError }
    }
    let data = Data(bytes: value, count: count)
    let listeners: [AudioSessionState.Listener] = session.lock.withLock {
        guard session.preferences[key] != data else { return [] }
        session.preferences[key] = data
        return session.listeners[key] ?? []
    }
    // Call outside the lock so a listener can query the value or remove itself.
    for listener in listeners {
        guard session.lock.withLock({ session.listeners[key]?.contains { $0 === listener } == true }) else { continue }
        data.withUnsafeBytes { listener.callback(listener.context, id, size, $0.baseAddress) }
    }
    return noErr
}

@discardableResult
public func AudioSessionAddPropertyListener(_ id: AudioSessionPropertyID, _ proc: @escaping AudioSessionPropertyListener,
                                            _ context: UnsafeMutableRawPointer?) -> OSStatus {
    session.lock.withLock {
        let key = Int(id)
        guard session.size(key) != nil else { return unsupported }
        if session.listeners[key]?.contains(where: { $0.matches(proc, context) }) != true {
            session.listeners[key, default: []].append(.init(proc, context))
        }
        return noErr
    }
}

@discardableResult
public func AudioSessionRemovePropertyListener(_ id: AudioSessionPropertyID) -> OSStatus {
    session.lock.withLock {
        guard session.size(Int(id)) != nil else { return unsupported }
        session.listeners[Int(id)] = nil
        return noErr
    }
}

@discardableResult
public func AudioSessionRemovePropertyListenerWithUserData(_ id: AudioSessionPropertyID,
    _ proc: AudioSessionPropertyListener, _ context: UnsafeMutableRawPointer?) -> OSStatus {
    session.lock.withLock {
        guard session.size(Int(id)) != nil else { return unsupported }
        session.listeners[Int(id)]?.removeAll { $0.matches(proc, context) }
        return noErr
    }
}
