// The constants of Apple's AudioCodec.h, with its values.

/// Which of a codec's properties.
public typealias AudioCodecPropertyID = UInt32

public let kAudioCodecStateError: OSStatus = 0x2173_7474  // '!stt'

public let kAudioCodecPropertyFormatList: AudioCodecPropertyID = 0x6163_666C  // 'acfl'

public let kAudioDecoderComponentType: UInt32 = 0x6164_6563  // 'adec'
public let kAudioEncoderComponentType: UInt32 = 0x6165_6E63  // 'aenc'
public let kAudioUnityCodecComponentType: UInt32 = 0x6163_6463  // 'acdc'

public let kAudioCodecPropertySupportedInputFormats: AudioCodecPropertyID = 0x6966_6D23  // 'ifm#'
public let kAudioCodecPropertySupportedOutputFormats: AudioCodecPropertyID = 0x6F66_6D23  // 'ofm#'
public let kAudioCodecPropertyAvailableInputSampleRates: AudioCodecPropertyID = 0x6169_7372  // 'aisr'
public let kAudioCodecPropertyApplicableInputSampleRates: AudioCodecPropertyID = 0x6973_7261  // 'isra'
public let kAudioCodecPropertyAvailableOutputSampleRates: AudioCodecPropertyID = 0x616F_7372  // 'aosr'
public let kAudioCodecPropertyApplicableOutputSampleRates: AudioCodecPropertyID = 0x6F73_7261  // 'osra'
public let kAudioCodecPropertyAvailableBitRateRange: AudioCodecPropertyID = 0x6162_7274  // 'abrt'
public let kAudioCodecPropertyApplicableBitRateRange: AudioCodecPropertyID = 0x6272_7461  // 'brta'
public let kAudioCodecPropertyMinimumNumberInputPackets: AudioCodecPropertyID = 0x6D6E_6970  // 'mnip'
public let kAudioCodecPropertyMinimumNumberOutputPackets: AudioCodecPropertyID = 0x6D6E_6F70  // 'mnop'
public let kAudioCodecPropertyAvailableNumberChannels: AudioCodecPropertyID = 0x636D_6E63  // 'cmnc'
public let kAudioCodecPropertyDoesSampleRateConversion: AudioCodecPropertyID = 0x6C6D_7263  // 'lmrc'
public let kAudioCodecPropertyAvailableInputChannelLayoutTags: AudioCodecPropertyID = 0x6169_636C  // 'aicl'
public let kAudioCodecPropertyAvailableOutputChannelLayoutTags: AudioCodecPropertyID = 0x616F_636C  // 'aocl'
public let kAudioCodecPropertyInputFormatsForOutputFormat: AudioCodecPropertyID = 0x6966_346F  // 'if4o'
public let kAudioCodecPropertyOutputFormatsForInputFormat: AudioCodecPropertyID = 0x6F66_3469  // 'of4i'
public let kAudioCodecPropertyFormatInfo: AudioCodecPropertyID = 0x6163_6669  // 'acfi'

public let kAudioCodecPropertyInputBufferSize: AudioCodecPropertyID = 0x7462_7566  // 'tbuf'
public let kAudioCodecPropertyPacketFrameSize: AudioCodecPropertyID = 0x7061_6B66  // 'pakf'

public let kAudioCodecPropertyHasVariablePacketByteSizes: AudioCodecPropertyID = 0x7670_6B3F  // 'vpk?'
public let kAudioCodecPropertyMaximumPacketByteSize: AudioCodecPropertyID = 0x7061_6B62  // 'pakb'
public let kAudioCodecPropertyEmploysDependentPackets: AudioCodecPropertyID = 0x6470_6B3F  // 'dpk?'

public let kAudioCodecPropertyPacketSizeLimitForVBR: AudioCodecPropertyID = 0x7061_6B6C  // 'pakl'
public let kAudioCodecPropertySoundQualityForVBR: AudioCodecPropertyID = 0x7662_7271  // 'vbrq'
public let kAudioCodecPropertyCurrentInputFormat: AudioCodecPropertyID = 0x6966_6D74  // 'ifmt'
public let kAudioCodecPropertyCurrentOutputFormat: AudioCodecPropertyID = 0x6F66_6D74  // 'ofmt'
public let kAudioCodecPropertyMagicCookie: AudioCodecPropertyID = 0x6B75_6B69  // 'kuki'

public let kAudioCodecPropertyUsedInputBufferSize: AudioCodecPropertyID = 0x7562_7566  // 'ubuf'
public let kAudioCodecPropertyIsInitialized: AudioCodecPropertyID = 0x696E_6974  // 'init'
public let kAudioCodecPropertyCurrentTargetBitRate: AudioCodecPropertyID = 0x6272_6174  // 'brat'
public let kAudioCodecBitRateControlMode_Variable: UInt32 = 3
public let kAudioCodecPropertyCurrentInputSampleRate: AudioCodecPropertyID = 0x6369_7372  // 'cisr'
public let kAudioCodecPropertyCurrentOutputSampleRate: AudioCodecPropertyID = 0x636F_7372  // 'cosr'
public let kAudioCodecPropertyQualitySetting: AudioCodecPropertyID = 0x7372_6371  // 'srcq'

public let kAudioCodecPropertyRecommendedBitRateRange: AudioCodecPropertyID = 0x6272_7472  // 'brtr'

public let kAudioCodecPropertyPaddedZeros: AudioCodecPropertyID = 0x7061_6430  // 'pad0'
public let kAudioCodecPropertyPrimeMethod: AudioCodecPropertyID = 0x7072_6D6D  // 'prmm'
public let kAudioCodecPropertyPrimeInfo: AudioCodecPropertyID = 0x7072_696D  // 'prim'
public let kAudioCodecPropertyCurrentInputChannelLayout: AudioCodecPropertyID = 0x6963_6C20  // 'icl '
public let kAudioCodecPropertyCurrentOutputChannelLayout: AudioCodecPropertyID = 0x6F63_6C20  // 'ocl '
public let kAudioCodecPropertySettings: AudioCodecPropertyID = 0x6163_7320  // 'acs '

public let kAudioCodecPropertyBitRateControlMode: AudioCodecPropertyID = 0x6163_6266  // 'acbf'

public let kAudioCodecPropertyBitRateForVBR: AudioCodecPropertyID = 0x7662_7262  // 'vbrb'
public let kAudioCodecPropertyDelayMode: AudioCodecPropertyID = 0x646D_6F64  // 'dmod'
public let kAudioCodecPropertyAdjustLocalQuality: AudioCodecPropertyID = 0x5E71_616C  // '^qal'
public let kAudioCodecPropertyDynamicRangeControlMode: AudioCodecPropertyID = 0x6D64_7263  // 'mdrc'
public let kDynamicRangeControlMode_None: UInt32 = 0
public let kAudioCodecPropertyAdjustCompressionProfile: AudioCodecPropertyID = 0x5E70_726F  // '^pro'
public let kDynamicRangeCompressionProfile_None: UInt32 = 0
public let kAudioCodecPropertyProgramTargetLevelConstant: AudioCodecPropertyID = 0x7074_6C63  // 'ptlc'
public let kProgramTargetLevel_None: UInt32 = 0
public let kAudioCodecPropertyAdjustTargetLevelConstant: AudioCodecPropertyID = 0x5E74_6C63  // '^tlc'
public let kAudioCodecPropertyProgramTargetLevel: AudioCodecPropertyID = 0x7070_746C  // 'pptl'
public let kAudioCodecPropertyAdjustTargetLevel: AudioCodecPropertyID = 0x5E70_746C  // '^ptl'
public let kAudioCodecPropertyDynamicRangeControlConfiguration: AudioCodecPropertyID = 0x6364_7263  // 'cdrc'
public let kAudioCodecDynamicRangeControlConfiguration_Capture: UInt32 = 4
public let kAudioCodecDynamicRangeControlConfiguration_None: UInt32 = 0
public let kAudioCodecPropertyContentSource: AudioCodecPropertyID = 0x6373_7263  // 'csrc'
public let kAudioCodecPropertyASPFrequency: AudioCodecPropertyID = 0x6173_7066  // 'aspf'

public let kAudioCodecQuality_Max: UInt32 = 127
public let kAudioCodecQuality_High: UInt32 = 96
public let kAudioCodecQuality_Medium: UInt32 = 64
public let kAudioCodecQuality_Low: UInt32 = 32
public let kAudioCodecQuality_Min: UInt32 = 0

public let kAudioCodecPrimeMethod_Pre: UInt32 = 0
public let kAudioCodecPrimeMethod_Normal: UInt32 = 1
public let kAudioCodecPrimeMethod_None: UInt32 = 2

public let kAudioCodecBitRateControlMode_Constant: UInt32 = 0

public let kAudioCodecBitRateControlMode_LongTermAverage: UInt32 = 1

public let kAudioCodecBitRateControlMode_VariableConstrained: UInt32 = 2

public let kAudioCodecDelayMode_Compatibility: UInt32 = 0
public let kAudioCodecDelayMode_Minimum: UInt32 = 1
public let kAudioCodecDelayMode_Optimal: UInt32 = 2

public let kProgramTargetLevel_Minus31dB: UInt32 = 1
public let kProgramTargetLevel_Minus23dB: UInt32 = 2
public let kProgramTargetLevel_Minus20dB: UInt32 = 3

public let kDynamicRangeControlMode_Light: UInt32 = 1
public let kDynamicRangeControlMode_Heavy: UInt32 = 2

public let kDynamicRangeCompressionProfile_LateNight: UInt32 = 1
public let kDynamicRangeCompressionProfile_NoisyEnvironment: UInt32 = 2
public let kDynamicRangeCompressionProfile_LimitedPlaybackRange: UInt32 = 3
public let kDynamicRangeCompressionProfile_GeneralCompression: UInt32 = 6

public let kAudioCodecDynamicRangeControlConfiguration_Music: UInt32 = 1
public let kAudioCodecDynamicRangeControlConfiguration_Speech: UInt32 = 2
public let kAudioCodecDynamicRangeControlConfiguration_Movie: UInt32 = 3

public let kAudioCodecContentSource_Unspecified: Int32 = -1
public let kAudioCodecContentSource_Reserved: Int32 = 0
public let kAudioCodecContentSource_AppleCapture_Traditional: Int32 = 1
public let kAudioCodecContentSource_AppleCapture_Spatial: Int32 = 2
public let kAudioCodecContentSource_AppleCapture_Spatial_Enhanced: Int32 = 3
public let kAudioCodecContentSource_AppleMusic_Traditional: Int32 = 4
public let kAudioCodecContentSource_AppleMusic_Spatial: Int32 = 5
public let kAudioCodecContentSource_AppleAV_Traditional_Offline: Int32 = 6
public let kAudioCodecContentSource_AppleAV_Spatial_Offline: Int32 = 7
public let kAudioCodecContentSource_AppleAV_Traditional_Live: Int32 = 8
public let kAudioCodecContentSource_AppleAV_Spatial_Live: Int32 = 9
public let kAudioCodecContentSource_ApplePassthrough: Int32 = 10
public let kAudioCodecContentSource_Capture_Traditional: Int32 = 33
public let kAudioCodecContentSource_Capture_Spatial: Int32 = 34
public let kAudioCodecContentSource_Capture_Spatial_Enhanced: Int32 = 35
public let kAudioCodecContentSource_Music_Traditional: Int32 = 36
public let kAudioCodecContentSource_Music_Spatial: Int32 = 37
public let kAudioCodecContentSource_AV_Traditional_Offline: Int32 = 38
public let kAudioCodecContentSource_AV_Spatial_Offline: Int32 = 39
public let kAudioCodecContentSource_AV_Traditional_Live: Int32 = 40
public let kAudioCodecContentSource_AV_Spatial_Live: Int32 = 41
public let kAudioCodecContentSource_Passthrough: Int32 = 42

public let kAudioSettings_TopLevelKey: String = "name"
public let kAudioSettings_Version: String = "version"
public let kAudioSettings_Parameters: String = "parameters"
public let kAudioSettings_SettingKey: String = "key"
public let kAudioSettings_SettingName: String = "name"
public let kAudioSettings_ValueType: String = "value type"
public let kAudioSettings_AvailableValues: String = "available values"
public let kAudioSettings_LimitedValues: String = "limited values"
public let kAudioSettings_CurrentValue: String = "current value"
public let kAudioSettings_Summary: String = "summary"
public let kAudioSettings_Hint: String = "hint"
public let kAudioSettings_Unit: String = "unit"

public let kAudioCodecProduceOutputPacketFailure: UInt32 = 1
public let kAudioCodecProduceOutputPacketSuccess: UInt32 = 2
public let kAudioCodecProduceOutputPacketSuccessHasMore: UInt32 = 3
public let kAudioCodecProduceOutputPacketNeedsMoreInputData: UInt32 = 4
public let kAudioCodecProduceOutputPacketAtEOF: UInt32 = 5
public let kAudioCodecProduceOutputPacketSuccessConcealed: UInt32 = 6

public let kAudioCodecGetPropertyInfoSelect: UInt32 = 1
public let kAudioCodecGetPropertySelect: UInt32 = 2
public let kAudioCodecSetPropertySelect: UInt32 = 3
public let kAudioCodecInitializeSelect: UInt32 = 4
public let kAudioCodecUninitializeSelect: UInt32 = 5
public let kAudioCodecAppendInputDataSelect: UInt32 = 6
public let kAudioCodecProduceOutputDataSelect: UInt32 = 7
public let kAudioCodecResetSelect: UInt32 = 8
public let kAudioCodecAppendInputBufferListSelect: UInt32 = 9
public let kAudioCodecProduceOutputBufferListSelect: UInt32 = 10

public let kAudioCodecNoError: OSStatus = 0
public let kAudioCodecUnspecifiedError: OSStatus = 0x7768_6174  // 'what'
public let kAudioCodecUnknownPropertyError: OSStatus = 0x7768_6F3F  // 'who?'
public let kAudioCodecBadPropertySizeError: OSStatus = 0x2173_697A  // '!siz'
public let kAudioCodecIllegalOperationError: OSStatus = 0x6E6F_7065  // 'nope'
public let kAudioCodecNotEnoughBufferSpaceError: OSStatus = 0x2162_7566  // '!buf'

public let kAudioCodecPropertyMinimumDelayMode: AudioCodecPropertyID = 0x6D64_656C  // 'mdel'

public let kAudioCodecPropertyNameCFString: AudioCodecPropertyID = 0x6C6E_616D  // 'lnam'
public let kAudioCodecPropertyManufacturerCFString: AudioCodecPropertyID = 0x6C6D_616B  // 'lmak'
public let kAudioCodecPropertyFormatCFString: AudioCodecPropertyID = 0x6C66_6F72  // 'lfor'

public let kAudioCodecPropertyRequiresPacketDescription: AudioCodecPropertyID = 0x7061_6B64  // 'pakd'

public let kAudioCodecPropertyAvailableBitRates: AudioCodecPropertyID = 0x6272_7423  // 'brt#'
public let kAudioCodecExtendFrequencies: AudioCodecPropertyID = 0x6163_6566  // 'acef'
public let kAudioCodecUseRecommendedSampleRate: AudioCodecPropertyID = 0x7572_7372  // 'ursr'

public let kAudioCodecOutputPrecedence: AudioCodecPropertyID = 0x6F70_7072  // 'oppr'
public let kAudioCodecDoesSampleRateConversion: AudioCodecPropertyID = 0x6C6D_7263  // 'lmrc'
public let kAudioCodecBitRateFormat: AudioCodecPropertyID = 0x6163_6266  // 'acbf'
public let kAudioCodecInputFormatsForOutputFormat: AudioCodecPropertyID = 0x6966_346F  // 'if4o'
public let kAudioCodecOutputFormatsForInputFormat: AudioCodecPropertyID = 0x6F66_3469  // 'of4i'
public let kAudioCodecPropertyInputChannelLayout: AudioCodecPropertyID = 0x6963_6C20  // 'icl '
public let kAudioCodecPropertyOutputChannelLayout: AudioCodecPropertyID = 0x6F63_6C20  // 'ocl '
public let kAudioCodecPropertyZeroFramesPadded: AudioCodecPropertyID = 0x7061_6430  // 'pad0'

public let kAudioCodecPropertyAvailableInputChannelLayouts: AudioCodecPropertyID = 0x6169_636C  // 'aicl'
public let kAudioCodecPropertyAvailableOutputChannelLayouts: AudioCodecPropertyID = 0x616F_636C  // 'aocl'

public let kAudioCodecBitRateFormat_CBR: UInt32 = 0
public let kAudioCodecBitRateFormat_ABR: UInt32 = 1
public let kAudioCodecBitRateFormat_VBR: UInt32 = 2

public let kAudioCodecOutputPrecedenceNone: UInt32 = 0
public let kAudioCodecOutputPrecedenceBitRate: UInt32 = 1
public let kAudioCodecOutputPrecedenceSampleRate: UInt32 = 2

public let kHintBasic: UInt32 = 0
public let kHintAdvanced: UInt32 = 1
public let kHintHidden: UInt32 = 2
