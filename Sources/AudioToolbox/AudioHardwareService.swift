import CoreAudioTypes
import CoreVideo
import Foundation
import MediaSDL

// Apple's deprecated way to a device's volume. Linux has no CoreAudio
// devices: there's one here, number 2, for the default output, and its
// volume is that of what this program plays.

private let defaultOutput: AudioObjectID = 2

/// 'dOut' and 'sOut', the system object's default outputs.
private let defaultOutputSelectors: [AudioObjectPropertySelector] = [0x644F_7574, 0x734F_7574]

/// 'outp', a device's output.
private let outputScope: AudioObjectPropertyScope = 0x6F75_7470

private struct Listener {
    let object: AudioObjectID
    let address: AudioObjectPropertyAddress
    let proc: AudioObjectPropertyListenerProc
    let data: UnsafeMutableRawPointer?
}

private final class Listeners: @unchecked Sendable {
    static let shared = Listeners()
    private let lock = NSLock()
    private var all: [Listener] = []

    func add(_ listener: Listener) { lock.withLock { all.append(listener) } }

    /// The function isn't compared, as a Swift one can't be.
    func remove(_ object: AudioObjectID, _ address: AudioObjectPropertyAddress, _ data: UnsafeMutableRawPointer?) {
        lock.withLock { all.removeAll { $0.object == object && $0.address.mSelector == address.mSelector && $0.data == data } }
    }

    func tell(_ object: AudioObjectID, _ address: AudioObjectPropertyAddress) {
        let listening = lock.withLock { all.filter { $0.object == object && $0.address.mSelector == address.mSelector } }
        var address = address
        for listener in listening { _ = listener.proc(object, 1, &address, listener.data) }
    }
}

private func property(_ object: AudioObjectID, _ address: AudioObjectPropertyAddress) -> (OSStatus, [UInt8]) {
    switch object {
    case kAudioObjectSystemObject:
        return defaultOutputSelectors.contains(address.mSelector) ? (noErr, AudioQueue.bytes(defaultOutput)) : (kAudioHardwareUnknownPropertyError, [])
    case defaultOutput:
        guard address.mScope == outputScope, address.mSelector == kAudioHardwareServiceDeviceProperty_VirtualMainVolume else {
            return (kAudioHardwareUnknownPropertyError, [])
        }
        return (noErr, AudioQueue.bytes(SDLAudioRenderer.volume))
    default:
        return (kAudioHardwareBadObjectError, [])
    }
}

@available(*, deprecated, message: "no longer supported")
public func AudioHardwareServiceHasProperty(_ inObjectID: AudioObjectID, _ inAddress: UnsafePointer<AudioObjectPropertyAddress>!) -> Bool {
    property(inObjectID, inAddress.pointee).0 == noErr
}

@available(*, deprecated, message: "no longer supported")
@discardableResult
public func AudioHardwareServiceIsPropertySettable(
    _ inObjectID: AudioObjectID, _ inAddress: UnsafePointer<AudioObjectPropertyAddress>!, _ outIsSettable: UnsafeMutablePointer<DarwinBoolean>!
) -> OSStatus {
    let status = property(inObjectID, inAddress.pointee).0
    if status == noErr { outIsSettable.pointee = DarwinBoolean(inObjectID == defaultOutput) }
    return status
}

@available(*, deprecated, message: "no longer supported")
@discardableResult
public func AudioHardwareServiceGetPropertyDataSize(
    _ inObjectID: AudioObjectID,
    _ inAddress: UnsafePointer<AudioObjectPropertyAddress>!,
    _ inQualifierDataSize: UInt32,
    _ inQualifierData: UnsafeRawPointer!,
    _ outDataSize: UnsafeMutablePointer<UInt32>!
) -> OSStatus {
    let (status, bytes) = property(inObjectID, inAddress.pointee)
    outDataSize.pointee = status == noErr ? UInt32(bytes.count) : 0
    return status
}

/// The default output of the system object, 1, or that device's volume.
@available(*, deprecated, message: "no longer supported")
@discardableResult
public func AudioHardwareServiceGetPropertyData(
    _ inObjectID: AudioObjectID,
    _ inAddress: UnsafePointer<AudioObjectPropertyAddress>!,
    _ inQualifierDataSize: UInt32,
    _ inQualifierData: UnsafeRawPointer!,
    _ ioDataSize: UnsafeMutablePointer<UInt32>!,
    _ outData: UnsafeMutableRawPointer!
) -> OSStatus {
    let (status, bytes) = property(inObjectID, inAddress.pointee)
    guard status == noErr else {
        ioDataSize.pointee = 0
        return status
    }
    guard Int(ioDataSize.pointee) >= bytes.count else { return kAudioHardwareBadPropertySizeError }
    bytes.withUnsafeBytes { outData.copyMemory(from: $0.baseAddress!, byteCount: $0.count) }
    ioDataSize.pointee = UInt32(bytes.count)
    return noErr
}

/// Sets the default output's volume, 0 to 1: that of what this program
/// plays.
@available(*, deprecated, message: "no longer supported")
@discardableResult
public func AudioHardwareServiceSetPropertyData(
    _ inObjectID: AudioObjectID,
    _ inAddress: UnsafePointer<AudioObjectPropertyAddress>!,
    _ inQualifierDataSize: UInt32,
    _ inQualifierData: UnsafeRawPointer!,
    _ inDataSize: UInt32,
    _ inData: UnsafeRawPointer!
) -> OSStatus {
    let status = property(inObjectID, inAddress.pointee).0
    guard status == noErr else { return status }
    guard inObjectID == defaultOutput else { return kAudioHardwareIllegalOperationError }
    guard inDataSize == 4 else { return kAudioHardwareBadPropertySizeError }
    SDLAudioRenderer.volume = min(max(inData.loadUnaligned(as: Float32.self), 0), 1)
    Listeners.shared.tell(inObjectID, inAddress.pointee)
    return noErr
}

@available(*, deprecated, message: "no longer supported")
@discardableResult
public func AudioHardwareServiceAddPropertyListener(
    _ inObjectID: AudioObjectID,
    _ inAddress: UnsafePointer<AudioObjectPropertyAddress>!,
    _ inListener: AudioObjectPropertyListenerProc!,
    _ inClientData: UnsafeMutableRawPointer!
) -> OSStatus {
    let status = property(inObjectID, inAddress.pointee).0
    guard status == noErr, let inListener else { return status }
    Listeners.shared.add(Listener(object: inObjectID, address: inAddress.pointee, proc: inListener, data: inClientData))
    return noErr
}

@available(*, deprecated, message: "no longer supported")
@discardableResult
public func AudioHardwareServiceRemovePropertyListener(
    _ inObjectID: AudioObjectID,
    _ inAddress: UnsafePointer<AudioObjectPropertyAddress>!,
    _ inListener: AudioObjectPropertyListenerProc!,
    _ inClientData: UnsafeMutableRawPointer!
) -> OSStatus {
    let status = property(inObjectID, inAddress.pointee).0
    if status == noErr { Listeners.shared.remove(inObjectID, inAddress.pointee, inClientData) }
    return status
}
