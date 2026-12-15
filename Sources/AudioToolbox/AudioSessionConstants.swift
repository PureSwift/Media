// The constants of Apple's AudioSession.h, with its values.

public let kAudioSessionNoError: Int = 0
public let kAudioSessionNotInitialized: Int = 0x2169_6E69  // '!ini'
public let kAudioSessionAlreadyInitialized: Int = 0x696E_6974  // 'init'
public let kAudioSessionInitializationError: Int = 0x696E_693F  // 'ini?'
public let kAudioSessionUnsupportedPropertyError: Int = 0x7074_793F  // 'pty?'

public let kAudioSessionBadPropertySizeError: Int = 0x2173_697A  // '!siz'
public let kAudioSessionNotActiveError: Int = 0x2161_6374  // '!act'
public let kAudioSessionNoCategorySet: Int = 0x3F63_6174  // '?cat'
public let kAudioSessionIncompatibleCategory: Int = 0x2163_6174  // '!cat'
public let kAudioSessionUnspecifiedError: Int = 0x7768_6174  // 'what'

public let kAudioServicesNoHardwareError: Int = 0x6E6F_6877  // 'nohw'

public let kAudioSessionBeginInterruption: Int = 1
public let kAudioSessionEndInterruption: Int = 0

public let kAudioSessionProperty_AudioCategory: Int = 0x6163_6174  // 'acat'
public let kAudioSessionCategory_AmbientSound: Int = 0x616D_6269  // 'ambi'
public let kAudioSessionCategory_SoloAmbientSound: Int = 0x736F_6C6F  // 'solo'
public let kAudioSessionCategory_MediaPlayback: Int = 0x6D65_6469  // 'medi'
public let kAudioSessionCategory_RecordAudio: Int = 0x7265_6361  // 'reca'
public let kAudioSessionCategory_PlayAndRecord: Int = 0x706C_6172  // 'plar'
public let kAudioSessionCategory_AudioProcessing: Int = 0x7072_6F63  // 'proc'

public let kAudioSessionProperty_OverrideAudioRoute: Int = 0x6F76_7264  // 'ovrd'
public let kAudioSessionOverrideAudioRoute_None: Int = 0
public let kAudioSessionOverrideAudioRoute_Speaker: Int = 0x7370_6B72  // 'spkr'

public let kAudioSessionProperty_AudioRoute: Int = 0x726F_7574  // 'rout'
public let kAudioSessionRouteChangeReason_Unknown: Int = 0
public let kAudioSessionRouteChangeReason_NewDeviceAvailable: Int = 1
public let kAudioSessionRouteChangeReason_OldDeviceUnavailable: Int = 2
public let kAudioSessionRouteChangeReason_CategoryChange: Int = 3
public let kAudioSessionRouteChangeReason_Override: Int = 4
public let kAudioSessionRouteChangeReason_WakeFromSleep: Int = 6
public let kAudioSessionRouteChangeReason_NoSuitableRouteForCategory: Int = 7
public let kAudioSessionRouteChangeReason_RouteConfigurationChange: Int = 8

public let kAudioSessionProperty_AudioRouteChange: Int = 0x726F_6368  // 'roch'
public let kAudioSession_AudioRouteChangeKey_Reason: String = "OutputDeviceDidChange_Reason"

public let kAudioSessionProperty_AudioRouteDescription: Int = 0x6372_6172  // 'crar'

public let kAudioSessionProperty_InputSources: Int = 0x7372_6373  // 'srcs'
public let kAudioSessionProperty_OutputDestinations: Int = 0x6473_7473  // 'dsts'

public let kAudioSessionProperty_InterruptionType: Int = 0x7479_7065  // 'type'
public let kAudioSessionInterruptionType_ShouldResume: Int = 0x6972_736D  // 'irsm'
public let kAudioSessionInterruptionType_ShouldNotResume: Int = 0x2172_736D  // '!rsm'

public let kAudioSessionMode_Default: Int = 0x6466_6C74  // 'dflt'
public let kAudioSessionMode_VoiceChat: Int = 0x7663_6374  // 'vcct'
public let kAudioSessionProperty_OverrideCategoryEnableBluetoothInput: Int = 0x6362_6C75  // 'cblu'
public let kAudioSessionMode_VideoRecording: Int = 0x7672_6364  // 'vrcd'
public let kAudioSessionMode_Measurement: Int = 0x6D73_6D74  // 'msmt'
public let kAudioSessionMode_GameChat: Int = 0x676D_6374  // 'gmct'

public let kAudioSessionProperty_PreferredHardwareSampleRate: Int = 0x6877_7372  // 'hwsr'
public let kAudioSessionProperty_PreferredHardwareIOBufferDuration: Int = 0x696F_6264  // 'iobd'

public let kAudioSessionProperty_CurrentHardwareSampleRate: Int = 0x6368_7372  // 'chsr'
public let kAudioSessionProperty_CurrentHardwareInputNumberChannels: Int = 0x6368_6963  // 'chic'
public let kAudioSessionProperty_CurrentHardwareOutputNumberChannels: Int = 0x6368_6F63  // 'choc'
public let kAudioSessionProperty_CurrentHardwareOutputVolume: Int = 0x6368_6F76  // 'chov'
public let kAudioSessionProperty_CurrentHardwareInputLatency: Int = 0x6369_6C74  // 'cilt'
public let kAudioSessionProperty_CurrentHardwareOutputLatency: Int = 0x636F_6C74  // 'colt'
public let kAudioSessionProperty_CurrentHardwareIOBufferDuration: Int = 0x6368_6264  // 'chbd'
public let kAudioSessionProperty_OtherAudioIsPlaying: Int = 0x6F74_6872  // 'othr'
public let kAudioSessionProperty_AudioInputAvailable: Int = 0x6169_6176  // 'aiav'
public let kAudioSessionProperty_ServerDied: Int = 0x6469_6564  // 'died'
public let kAudioSessionProperty_OtherMixableAudioShouldDuck: Int = 0x6475_636B  // 'duck'

public let kAudioSessionProperty_OverrideCategoryMixWithOthers: Int = 0x636D_6978  // 'cmix'

public let kAudioSessionProperty_OverrideCategoryDefaultToSpeaker: Int = 0x6373_706B  // 'cspk'

public let kAudioSessionProperty_Mode: Int = 0x6D6F_6465  // 'mode'

public let kAudioSessionProperty_InputSource: Int = 0x6973_7263  // 'isrc'
public let kAudioSessionProperty_OutputDestination: Int = 0x6F64_7374  // 'odst'
public let kAudioSessionProperty_InputGainAvailable: Int = 0x6967_6176  // 'igav'
public let kAudioSessionProperty_InputGainScalar: Int = 0x6967_7363  // 'igsc'

public let kAudioSessionSetActiveFlag_NotifyOthersOnDeactivation: Int = 1

public let kAudioSessionCategory_UserInterfaceSoundEffects: Int = 0x7569_6678  // 'uifx'
public let kAudioSessionCategory_LiveAudio: Int = 0x6C69_7665  // 'live'

public let kAudioSession_AudioRouteChangeKey_OldRoute: String = "OutputDeviceDidChange_OldRoute"
