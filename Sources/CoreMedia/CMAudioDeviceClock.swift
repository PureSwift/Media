import CoreAudioTypes

// The clocks of audio devices. Linux has no CoreAudio devices: there's one
// here, number 2, for the default output, as AudioToolbox's hardware
// service has it.

private let defaultDevice: AudioDeviceID = 2

extension CMClock {

    /// The clock of the audio device with a UID, or with none, of the
    /// default output, whichever that comes to be.
    public convenience init(audioDeviceUID: String?) throws {
        guard audioDeviceUID == nil else { throw Error.invalidParameter }
        self.init(device: Device(uid: nil, id: defaultDevice, tracksDefault: true))
    }

    public convenience init(audioDeviceID: AudioDeviceID) throws {
        guard audioDeviceID == defaultDevice else { throw Error.invalidParameter }
        self.init(device: Device(uid: nil, id: audioDeviceID, tracksDefault: false))
    }

    /// Makes it another device's clock, or with no UID the default output's.
    public func setAudioDeviceUID(_ deviceUID: String?) throws {
        try check(CMAudioDeviceClockSetAudioDeviceUID(self, deviceUID: deviceUID.map { $0 as NSString }))
    }

    public func setAudioDeviceID(_ deviceID: AudioDeviceID) throws {
        try check(CMAudioDeviceClockSetAudioDeviceID(self, deviceID: deviceID))
    }

    /// The device it was made with, and whether it goes along when the
    /// default output changes.
    public func audioDevice() throws -> (deviceUID: String?, deviceID: AudioDeviceID, trackingDefaultDevice: Bool) {
        guard let device else { throw Error.invalidParameter }
        return (device.uid, device.id, device.tracksDefault)
    }
}

public func CMAudioDeviceClockCreate(allocator: CFAllocator?, deviceUID: CFString?, clockOut: UnsafeMutablePointer<CMClock?>) -> OSStatus {
    guard let clock = try? CMClock(audioDeviceUID: deviceUID.map { $0 as String }) else { return kCMClockError_InvalidParameter }
    clockOut.pointee = clock
    return noErr
}

public func CMAudioDeviceClockCreateFromAudioDeviceID(
    allocator: CFAllocator?, deviceID: AudioDeviceID, clockOut: UnsafeMutablePointer<CMClock?>
) -> OSStatus {
    guard let clock = try? CMClock(audioDeviceID: deviceID) else { return kCMClockError_InvalidParameter }
    clockOut.pointee = clock
    return noErr
}

public func CMAudioDeviceClockSetAudioDeviceUID(_ clock: CMClock, deviceUID: CFString?) -> OSStatus {
    guard !clock.isHost, deviceUID == nil else { return kCMClockError_InvalidParameter }
    clock.device = CMClock.Device(uid: nil, id: defaultDevice, tracksDefault: true)
    return noErr
}

public func CMAudioDeviceClockSetAudioDeviceID(_ clock: CMClock, deviceID: AudioDeviceID) -> OSStatus {
    guard !clock.isHost, deviceID == defaultDevice else { return kCMClockError_InvalidParameter }
    clock.device = CMClock.Device(uid: nil, id: deviceID, tracksDefault: false)
    return noErr
}

public func CMAudioDeviceClockGetAudioDevice(
    _ clock: CMClock,
    deviceUIDOut: UnsafeMutablePointer<CFString?>?,
    deviceIDOut: UnsafeMutablePointer<AudioDeviceID>?,
    trackingDefaultDeviceOut: UnsafeMutablePointer<DarwinBoolean>?
) -> OSStatus {
    guard let device = clock.device else { return kCMClockError_InvalidParameter }
    deviceUIDOut?.pointee = device.uid.map { $0 as NSString }
    deviceIDOut?.pointee = device.id
    trackingDefaultDeviceOut?.pointee = DarwinBoolean(device.tracksDefault)
    return noErr
}
