// The constants of Apple's AudioHardwareService.h, with its values.

/// Which of an audio device's properties.
public typealias AudioObjectPropertySelector = UInt32

public let kAudioHardwareServiceProperty_ServiceRestarted: AudioObjectPropertySelector = 0x7372_7374  // 'srst'
public let kAudioHardwareServiceDeviceProperty_VirtualMainVolume: AudioObjectPropertySelector = 0x766D_7663  // 'vmvc'

public let kAudioHardwareServiceDeviceProperty_VirtualMainBalance: AudioObjectPropertySelector = 0x766D_6263  // 'vmbc'
