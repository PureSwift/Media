// The constants of Apple's AUComponent.h, with its values.

import CoreVideo

public let kAudioUnitType_MusicDevice: UInt32 = 0x6175_6D75  // 'aumu'
public let kAudioUnitType_MusicEffect: UInt32 = 0x6175_6D66  // 'aumf'
public let kAudioUnitType_Panner: UInt32 = 0x6175_706E  // 'aupn'
public let kAudioUnitType_OfflineEffect: UInt32 = 0x6175_6F6C  // 'auol'

public let AU_SUPPORT_INTERAPP_AUDIO: Int32 = 1

public let kAudioUnitType_MIDIProcessor: UInt32 = 0x6175_6D69  // 'aumi'
public let kAudioUnitType_SpeechSynthesizer: UInt32 = 0x6175_7370  // 'ausp'
public let kAudioUnitType_HeadTrackingBinauralRenderer: UInt32 = 0x6175_6874  // 'auht'

public let kAudioUnitType_RemoteEffect: UInt32 = 0x6175_7278  // 'aurx'
public let kAudioUnitType_RemoteGenerator: UInt32 = 0x6175_7267  // 'aurg'
public let kAudioUnitType_RemoteInstrument: UInt32 = 0x6175_7269  // 'auri'
public let kAudioUnitType_RemoteMusicEffect: UInt32 = 0x6175_726D  // 'aurm'

public let kAudioUnitSubType_DLSSynth: UInt32 = 0x646C_7320  // 'dls '
public let kAudioUnitSubType_Sampler: UInt32 = 0x7361_6D70  // 'samp'
public let kAudioUnitSubType_MIDISynth: UInt32 = 0x6D73_796E  // 'msyn'

public let kAudioUnitSubType_Varispeed: UInt32 = 0x7661_7269  // 'vari'
public let kAudioUnitSubType_DeferredRenderer: UInt32 = 0x6465_6672  // 'defr'
public let kAudioUnitSubType_Splitter: UInt32 = 0x7370_6C74  // 'splt'
public let kAudioUnitSubType_MultiSplitter: UInt32 = 0x6D73_706C  // 'mspl'

public let kAudioUnitSubType_Merger: UInt32 = 0x6D65_7267  // 'merg'
public let kAudioUnitSubType_NewTimePitch: UInt32 = 0x6E75_7470  // 'nutp'
public let kAudioUnitSubType_TimePitch: UInt32 = 0x746D_7074  // 'tmpt'
public let kAudioUnitSubType_AUiPodTimeOther: UInt32 = 0x6970_746F  // 'ipto'
public let kAudioUnitSubType_AUAudioMix: UInt32 = 0x616D_6978  // 'amix'

public let kAudioUnitSubType_RoundTripAAC: UInt32 = 0x7261_6163  // 'raac'

public let kAudioUnitSubType_Delay: UInt32 = 0x6465_6C79  // 'dely'
public let kAudioUnitSubType_LowPassFilter: UInt32 = 0x6C70_6173  // 'lpas'
public let kAudioUnitSubType_HighPassFilter: UInt32 = 0x6870_6173  // 'hpas'
public let kAudioUnitSubType_BandPassFilter: UInt32 = 0x6270_6173  // 'bpas'
public let kAudioUnitSubType_HighShelfFilter: UInt32 = 0x6873_6866  // 'hshf'
public let kAudioUnitSubType_LowShelfFilter: UInt32 = 0x6C73_6866  // 'lshf'
public let kAudioUnitSubType_ParametricEQ: UInt32 = 0x706D_6571  // 'pmeq'
public let kAudioUnitSubType_PeakLimiter: UInt32 = 0x6C6D_7472  // 'lmtr'
public let kAudioUnitSubType_DynamicsProcessor: UInt32 = 0x6463_6D70  // 'dcmp'
public let kAudioUnitSubType_SampleDelay: UInt32 = 0x7364_6C79  // 'sdly'
public let kAudioUnitSubType_Distortion: UInt32 = 0x6469_7374  // 'dist'
public let kAudioUnitSubType_NBandEQ: UInt32 = 0x6E62_6571  // 'nbeq'
public let kAudioUnitSubType_Reverb2: UInt32 = 0x7276_6232  // 'rvb2'
public let kAudioUnitSubType_AUSoundIsolation: UInt32 = 0x766F_6973  // 'vois'

public let kAudioUnitSubType_GraphicEQ: UInt32 = 0x6772_6571  // 'greq'
public let kAudioUnitSubType_MultiBandCompressor: UInt32 = 0x6D63_6D70  // 'mcmp'
public let kAudioUnitSubType_MatrixReverb: UInt32 = 0x6D72_6576  // 'mrev'
public let kAudioUnitSubType_Pitch: UInt32 = 0x746D_7074  // 'tmpt'
public let kAudioUnitSubType_AUFilter: UInt32 = 0x6669_6C74  // 'filt'
public let kAudioUnitSubType_NetSend: UInt32 = 0x6E73_6E64  // 'nsnd'
public let kAudioUnitSubType_RogerBeep: UInt32 = 0x726F_6772  // 'rogr'

public let kAudioUnitSubType_SpatialMixer: UInt32 = 0x3364_656D  // '3dem'
public let kAudioUnitSubType_MatrixMixer: UInt32 = 0x6D78_6D78  // 'mxmx'

public let kAudioUnitSubType_StereoMixer: UInt32 = 0x736D_7872  // 'smxr'
public let kAudioUnitSubType_3DMixer: UInt32 = 0x3364_6D78  // '3dmx'

public let kAudioUnitSubType_SphericalHeadPanner: UInt32 = 0x7370_6872  // 'sphr'
public let kAudioUnitSubType_VectorPanner: UInt32 = 0x7662_6173  // 'vbas'
public let kAudioUnitSubType_SoundFieldPanner: UInt32 = 0x616D_6269  // 'ambi'
public let kAudioUnitSubType_HRTFPanner: UInt32 = 0x6872_7466  // 'hrtf'

public let kAudioUnitSubType_ScheduledSoundPlayer: UInt32 = 0x7373_706C  // 'sspl'
public let kAudioUnitSubType_AudioFilePlayer: UInt32 = 0x6166_706C  // 'afpl'
public let kAudioUnitSubType_NetReceive: UInt32 = 0x6E72_6376  // 'nrcv'

public let kAudioUnitErr_RenderTimeout: OSStatus = -66745
public let kAudioUnitErr_ExtensionNotFound: OSStatus = -66744
public let kAudioUnitErr_InvalidParameterValue: OSStatus = -66743

public let kAudioUnitErr_ComponentManagerNotSupported: OSStatus = -66740
public let kAudioUnitErr_MultipleVoiceProcessors: OSStatus = -66635

public let kAudioComponentErr_InstanceTimedOut: OSStatus = -66754

public let kAudioComponentErr_InitializationTimedOut: OSStatus = -66747
public let kAudioComponentErr_InvalidFormat: OSStatus = -66746

public nonisolated(unsafe) let kAudioComponentRegistrationsChangedNotification: CFString = "com.apple.coreaudio.AudioComponentRegistrationsChanged"

public nonisolated(unsafe) let kAudioComponentInstanceInvalidationNotification: CFString = "com.apple.coreaudio.AudioComponentInstanceInvalidated"

public let kAudioUnitRange: Int = 0
public let kAudioUnitInitializeSelect: Int = 1
public let kAudioUnitUninitializeSelect: Int = 2
public let kAudioUnitGetPropertyInfoSelect: Int = 3
public let kAudioUnitGetPropertySelect: Int = 4
public let kAudioUnitSetPropertySelect: Int = 5
public let kAudioUnitAddPropertyListenerSelect: Int = 10
public let kAudioUnitRemovePropertyListenerSelect: Int = 11
public let kAudioUnitRemovePropertyListenerWithUserDataSelect: Int = 18
public let kAudioUnitAddRenderNotifySelect: Int = 15
public let kAudioUnitRemoveRenderNotifySelect: Int = 16
public let kAudioUnitGetParameterSelect: Int = 6
public let kAudioUnitSetParameterSelect: Int = 7
public let kAudioUnitScheduleParametersSelect: Int = 17
public let kAudioUnitRenderSelect: Int = 14
public let kAudioUnitResetSelect: Int = 9
public let kAudioUnitComplexRenderSelect: Int = 19
public let kAudioUnitProcessSelect: Int = 20
public let kAudioUnitProcessMultipleSelect: Int = 21

public let kAudioUnitErr_IllegalInstrument: OSStatus = -10873
public let kAudioUnitErr_InstrumentTypeNotFound: OSStatus = -10872
