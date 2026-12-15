// The constants of Apple's AudioServices.h, with its values.

/// A short sound made ready to play, or one the system has.
public typealias SystemSoundID = UInt32

/// Which of a system sound's properties.
public typealias AudioServicesPropertyID = UInt32

public let kAudioServicesNoError: OSStatus = 0
public let kAudioServicesUnsupportedPropertyError: OSStatus = 0x7074_793F  // 'pty?'
public let kAudioServicesBadPropertySizeError: OSStatus = 0x2173_697A  // '!siz'
public let kAudioServicesBadSpecifierSizeError: OSStatus = 0x2173_7063  // '!spc'
public let kAudioServicesSystemSoundUnspecifiedError: OSStatus = -1500
public let kAudioServicesSystemSoundClientTimedOutError: OSStatus = -1501
public let kAudioServicesSystemSoundExceededMaximumDurationError: OSStatus = -1502

public let kSystemSoundID_UserPreferredAlert: SystemSoundID = 4096
public let kSystemSoundID_FlashScreen: SystemSoundID = 4094

public let kUserPreferredAlert: SystemSoundID = 4096
public let kSystemSoundID_Vibrate: SystemSoundID = 4095

public let kAudioServicesPropertyIsUISound: AudioServicesPropertyID = 0x6973_7569  // 'isui'

public let kAudioServicesPropertyCompletePlaybackIfAppDies: AudioServicesPropertyID = 0x6966_6469  // 'ifdi'
