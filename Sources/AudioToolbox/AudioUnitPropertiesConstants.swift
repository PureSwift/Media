// The constants of Apple's AudioUnitProperties.h, with its values.

public let kAudioUnitScope_Part: AudioUnitScope = 4
public let kAudioUnitScope_Note: AudioUnitScope = 5
public let kAudioUnitScope_Layer: AudioUnitScope = 6
public let kAudioUnitScope_LayerItem: AudioUnitScope = 7

public let kAUParameterListener_AnyParameter: AudioUnitParameterID = 4294967295

public let kAudioUnitProperty_FastDispatch: AudioUnitPropertyID = 5

public let kAudioUnitProperty_SetExternalBuffer: AudioUnitPropertyID = 15

public let kAudioUnitProperty_ParameterValueStrings: AudioUnitPropertyID = 16

public let kAudioUnitProperty_GetUIComponentList: AudioUnitPropertyID = 18

public let kAudioUnitProperty_SupportedChannelLayoutTags: AudioUnitPropertyID = 32

public let kAudioUnitProperty_ElementName: AudioUnitPropertyID = 30

public let kAudioUnitProperty_CocoaUI: AudioUnitPropertyID = 31

public let kAudioUnitProperty_ParameterIDName: AudioUnitPropertyID = 34

public let kAudioUnitProperty_ParameterClumpName: AudioUnitPropertyID = 35

public let kAudioUnitParameterFlag_HasName: Int = 2097152

public let kAudioUnitProperty_ParameterValueFromString: AudioUnitPropertyID = 38

public let kAudioUnitProperty_IconLocation: AudioUnitPropertyID = 39

public let kAudioUnitProperty_DependentParameters: AudioUnitPropertyID = 45

public let kAudioUnitProperty_AUHostIdentifier: AudioUnitPropertyID = 46

public let kAudioUnitProperty_InputSamplesInOutput: AudioUnitPropertyID = 49

public let kAudioUnitProperty_FrequencyResponse: AudioUnitPropertyID = 52

public let kNumberOfResponseFrequencies: Int = 1024
public let kAudioUnitProperty_ParameterHistoryInfo: AudioUnitPropertyID = 53

public let kAudioUnitProperty_NickName: AudioUnitPropertyID = 54

public let kAudioUnitProperty_RequestViewController: AudioUnitPropertyID = 56

public let kAudioUnitProperty_LastRenderSampleTime: AudioUnitPropertyID = 61

public let kAudioUnitProperty_LoadedOutOfProcess: AudioUnitPropertyID = 62

public let kAudioUnitProperty_RemoteControlEventListener: AudioUnitPropertyID = 100

public let kAudioUnitProperty_PeerURL: AudioUnitPropertyID = 102

public let kAUPresetRenderQualityKey: String = "render-quality"
public let kAUPresetCPULoadKey: String = "cpu-load"
public let kAUPresetElementNameKey: String = "element-name"
public let kAUPresetExternalFileRefs: String = "file-references"
public let kAUPresetVSTDataKey: String = "vstdata"
public let kAUPresetVSTPresetKey: String = "vstpreset"
public let kAUPresetMASDataKey: String = "masdata"
public let kAUPresetPartKey: String = "part"

public let kRenderQuality_Max: Int = 127
public let kRenderQuality_High: Int = 96
public let kRenderQuality_Medium: Int = 64
public let kRenderQuality_Low: Int = 32
public let kRenderQuality_Min: Int = 0

public let kAudioUnitClumpID_System: Int = 0

public let kAudioUnitParameterName_Full: Int = -1

public let kAudioUnitConfigurationInfo_HasCustomView: String = "HasCustomView"
public let kAudioUnitConfigurationInfo_ChannelConfigurations: String = "ChannelConfigurations"

public let kAudioUnitConfigurationInfo_InitialInputs: String = "InitialInputs"

public let kAudioUnitConfigurationInfo_InitialOutputs: String = "InitialOutputs"

public let kAudioUnitConfigurationInfo_IconURL: String = "IconURL"
public let kAudioUnitConfigurationInfo_BusCountWritable: String = "BusCountWritable"

public let kAudioUnitConfigurationInfo_SupportedChannelLayoutTags: String = "SupportedChannelLayoutTags"

public let kAudioUnitConfigurationInfo_MIDIProtocol: String = "MIDIProtocol"

public let kAudioUnitConfigurationInfo_MigrateFromPlugin: String = "MigrateFromPlugin"

public let kAudioUnitConfigurationInfo_AvailableArchitectures: String = "AvailableArchitectures"

public let kAudioUnitProperty_AllParameterMIDIMappings: AudioUnitPropertyID = 41

public let kAudioUnitProperty_AddParameterMIDIMapping: AudioUnitPropertyID = 42

public let kAudioUnitProperty_RemoveParameterMIDIMapping: AudioUnitPropertyID = 43

public let kAudioUnitProperty_HotMapParameterMIDIMapping: AudioUnitPropertyID = 44

public let kMusicDeviceProperty_MIDIXMLNames: AudioUnitPropertyID = 1006

public let kMusicDeviceProperty_PartGroup: AudioUnitPropertyID = 1010

public let kMusicDeviceProperty_DualSchedulingMode: AudioUnitPropertyID = 1013

public let kMusicDeviceSampleFrameMask_SampleOffset: Int = 16777215
public let kMusicDeviceSampleFrameMask_IsScheduled: Int = 16777216

public let kMusicDeviceProperty_SupportsStartStopNote: AudioUnitPropertyID = 1014

public let kAudioUnitOfflineProperty_InputSize: AudioUnitPropertyID = 3020

public let kAudioUnitOfflineProperty_OutputSize: AudioUnitPropertyID = 3021

public let kAudioUnitOfflineProperty_StartOffset: AudioUnitPropertyID = 3022

public let kAudioUnitOfflineProperty_PreflightRequirements: AudioUnitPropertyID = 3023

public let kAudioUnitOfflineProperty_PreflightName: AudioUnitPropertyID = 3024

public let kOfflinePreflight_NotRequired: Int = 0
public let kOfflinePreflight_Optional: Int = 1
public let kOfflinePreflight_Required: Int = 2

public let kAudioUnitProperty_DistanceAttenuationData: AudioUnitPropertyID = 3600

public let kAudioUnitMigrateProperty_OldAutomation: AudioUnitPropertyID = 4001

public let kOtherPluginFormat_Undefined: UInt32 = 0
public let kOtherPluginFormat_kMAS: UInt32 = 1
public let kOtherPluginFormat_kVST: UInt32 = 2
public let kOtherPluginFormat_AU: UInt32 = 3

public let kAudioUnitProperty_SampleRateConverterComplexity: AudioUnitPropertyID = 3014

public let kAudioUnitSampleRateConverterComplexity_Normal: UInt32 = 0x6E6F_726D  // 'norm'
public let kAudioUnitSampleRateConverterComplexity_Mastering: UInt32 = 0x6261_7473  // 'bats'
public let kAudioUnitSampleRateConverterComplexity_Linear: UInt32 = 0x6C69_6E65  // 'line'

public let kAudioOutputUnitProperty_MIDICallbacks: AudioUnitPropertyID = 2010

public let kAudioOutputUnitProperty_HostReceivesRemoteControlEvents: AudioUnitPropertyID = 2011
public let kAudioOutputUnitProperty_RemoteControlToHost: AudioUnitPropertyID = 2012

public let kAudioOutputUnitProperty_HostTransportState: AudioUnitPropertyID = 2013

public let kAudioOutputUnitProperty_NodeComponentDescription: AudioUnitPropertyID = 2014

public let kAUVoiceIOProperty_BypassVoiceProcessing: AudioUnitPropertyID = 2100

public let kAUVoiceIOProperty_VoiceProcessingEnableAGC: AudioUnitPropertyID = 2101

public let kAUVoiceIOProperty_MuteOutput: AudioUnitPropertyID = 2104

public let kAUVoiceIOProperty_MutedSpeechActivityEventListener: AudioUnitPropertyID = 2106

public let kAUVoiceIOProperty_OtherAudioDuckingConfiguration: AudioUnitPropertyID = 2108

public let kAUVoiceIOProperty_VoiceProcessingQuality: AudioUnitPropertyID = 2103

public let kAUNBandEQProperty_MaxNumberOfBands: AudioUnitPropertyID = 2201

public let kAUNBandEQProperty_BiquadCoefficients: AudioUnitPropertyID = 2203

public let kAUVoiceIOErr_UnexpectedNumberOfInputChannels: OSStatus = -66784

public let kAudioUnitProperty_MeteringMode: AudioUnitPropertyID = 3007

public let kAudioUnitProperty_MatrixDimensions: AudioUnitPropertyID = 3009

public let kAudioUnitProperty_MeterClipping: AudioUnitPropertyID = 3011

public let kAudioUnitProperty_InputAnchorTimeStamp: AudioUnitPropertyID = 3016

public let kAudioUnitProperty_ReverbRoomType: AudioUnitPropertyID = 10
public let kAudioUnitProperty_UsesInternalReverb: AudioUnitPropertyID = 1005
public let kAudioUnitProperty_SpatializationAlgorithm: AudioUnitPropertyID = 3000

public let kAudioUnitProperty_SpatialMixerRenderingFlags: AudioUnitPropertyID = 3003

public let kAudioUnitProperty_SpatialMixerSourceMode: AudioUnitPropertyID = 3005

public let kAudioUnitProperty_SpatialMixerDistanceParams: AudioUnitPropertyID = 3010
public let kAudioUnitProperty_SpatialMixerAttenuationCurve: AudioUnitPropertyID = 3013
public let kAudioUnitProperty_SpatialMixerOutputType: AudioUnitPropertyID = 3100

public let kAudioUnitProperty_SpatialMixerPointSourceInHeadMode: AudioUnitPropertyID = 3103

public let kAudioUnitProperty_SpatialMixerEnableHeadTracking: AudioUnitPropertyID = 3111

public let kAudioUnitProperty_SpatialMixerPersonalizedHRTFMode: AudioUnitPropertyID = 3113

public let kAudioUnitProperty_SpatialMixerAnyInputIsUsingPersonalizedHRTF: AudioUnitPropertyID = 3116

public let kAUAudioMixProperty_SpatialAudioMixMetadata: AudioUnitPropertyID = 5000

public let kAUAudioMixProperty_EnableSpatialization: AudioUnitPropertyID = 5001

public let kAudioUnitProperty_DopplerShift: AudioUnitPropertyID = 3002

public let kAudioUnitProperty_3DMixerRenderingFlags: AudioUnitPropertyID = 3003

public let kAudioUnitProperty_3DMixerDistanceAtten: AudioUnitPropertyID = 3004
public let kAudioUnitProperty_3DMixerDistanceParams: AudioUnitPropertyID = 3010
public let kAudioUnitProperty_ReverbPreset: AudioUnitPropertyID = 3012
public let kAudioUnitProperty_3DMixerAttenuationCurve: AudioUnitPropertyID = 3013

public let kAudioUnitProperty_ScheduleAudioSlice: AudioUnitPropertyID = 3300
public let kAudioUnitProperty_ScheduleStartTimeStamp: AudioUnitPropertyID = 3301

public let kAudioUnitProperty_CurrentPlayTime: AudioUnitPropertyID = 3302

public let kAudioUnitProperty_ScheduledFileIDs: AudioUnitPropertyID = 3310

public let kAudioUnitProperty_ScheduledFileRegion: AudioUnitPropertyID = 3311

public let kAudioUnitProperty_ScheduledFilePrime: AudioUnitPropertyID = 3312

public let kAudioUnitProperty_ScheduledFileBufferSizeFrames: AudioUnitPropertyID = 3313
public let kAudioUnitProperty_ScheduledFileNumberBuffers: AudioUnitPropertyID = 3314

public let kMusicDeviceProperty_SoundBankData: AudioUnitPropertyID = 1008
public let kMusicDeviceProperty_StreamFromDisk: AudioUnitPropertyID = 1011
public let kMusicDeviceProperty_SoundBankFSRef: AudioUnitPropertyID = 1012

public let kMusicDeviceProperty_UsesInternalReverb: AudioUnitPropertyID = 1005

public let kMusicDeviceProperty_InstrumentName: AudioUnitPropertyID = 1001
public let kMusicDeviceProperty_InstrumentNumber: AudioUnitPropertyID = 1004

public let kMusicDeviceProperty_InstrumentCount: AudioUnitPropertyID = 1000

public let kMusicDeviceProperty_BankName: AudioUnitPropertyID = 1007
public let kMusicDeviceProperty_SoundBankURL: AudioUnitPropertyID = 1100

public let kAUMIDISynthProperty_EnablePreload: AudioUnitPropertyID = 4119

public let kAUSamplerProperty_LoadInstrument: AudioUnitPropertyID = 4102
public let kAUSamplerProperty_LoadAudioFiles: AudioUnitPropertyID = 4101

public let kInstrumentType_DLSPreset: Int = 1
public let kInstrumentType_SF2Preset: Int = 1
public let kAUSampler_DefaultMelodicBankMSB: Int = 121
public let kAUSampler_DefaultPercussionBankMSB: Int = 120

public let kAUSampler_DefaultBankLSB: Int = 0

public let kInstrumentType_AUPreset: Int = 2
public let kInstrumentType_Audiofile: Int = 3
public let kInstrumentType_EXS24: Int = 4

public let kAudioUnitProperty_DeferredRendererPullSize: AudioUnitPropertyID = 3320

public let kAudioUnitProperty_DeferredRendererExtraLatency: AudioUnitPropertyID = 3321

public let kAudioUnitProperty_DeferredRendererWaitFrames: AudioUnitPropertyID = 3322

public let kAUNetReceiveProperty_Hostname: AudioUnitPropertyID = 3511

public let kAUNetReceiveProperty_Password: AudioUnitPropertyID = 3512

public let kAUNetSendProperty_PortNum: AudioUnitPropertyID = 3513
public let kAUNetSendProperty_TransmissionFormat: AudioUnitPropertyID = 3514
public let kAUNetSendProperty_TransmissionFormatIndex: AudioUnitPropertyID = 3515

public let kAUNetSendProperty_ServiceName: AudioUnitPropertyID = 3516

public let kAUNetSendProperty_Disconnect: AudioUnitPropertyID = 3517

public let kAUNetSendProperty_Password: AudioUnitPropertyID = 3518

public let kAUNetSendPresetFormat_PCMFloat32: AudioUnitPropertyID = 0
public let kAUNetSendPresetFormat_PCMInt24: AudioUnitPropertyID = 1
public let kAUNetSendPresetFormat_PCMInt16: AudioUnitPropertyID = 2
public let kAUNetSendPresetFormat_Lossless24: AudioUnitPropertyID = 3
public let kAUNetSendPresetFormat_Lossless16: AudioUnitPropertyID = 4
public let kAUNetSendPresetFormat_ULaw: AudioUnitPropertyID = 5
public let kAUNetSendPresetFormat_IMA4: AudioUnitPropertyID = 6
public let kAUNetSendPresetFormat_AAC_128kbpspc: AudioUnitPropertyID = 7
public let kAUNetSendPresetFormat_AAC_96kbpspc: AudioUnitPropertyID = 8
public let kAUNetSendPresetFormat_AAC_80kbpspc: AudioUnitPropertyID = 9
public let kAUNetSendPresetFormat_AAC_64kbpspc: AudioUnitPropertyID = 10
public let kAUNetSendPresetFormat_AAC_48kbpspc: AudioUnitPropertyID = 11
public let kAUNetSendPresetFormat_AAC_40kbpspc: AudioUnitPropertyID = 12
public let kAUNetSendPresetFormat_AAC_32kbpspc: AudioUnitPropertyID = 13
public let kAUNetSendNumPresetFormats: AudioUnitPropertyID = 18

public let kAUNetSendPresetFormat_AAC_LD_64kbpspc: AudioUnitPropertyID = 14
public let kAUNetSendPresetFormat_AAC_LD_48kbpspc: AudioUnitPropertyID = 15
public let kAUNetSendPresetFormat_AAC_LD_40kbpspc: AudioUnitPropertyID = 16
public let kAUNetSendPresetFormat_AAC_LD_32kbpspc: AudioUnitPropertyID = 17

public let kAudioUnitParameterFlag_Global: Int = 1
public let kAudioUnitParameterFlag_Input: Int = 2
public let kAudioUnitParameterFlag_Output: Int = 4
public let kAudioUnitParameterFlag_Group: Int = 8

public let kAudioUnitProperty_SRCAlgorithm: AudioUnitPropertyID = 9
public let kAudioUnitProperty_MIDIControlMapping: AudioUnitPropertyID = 17
public let kAudioUnitProperty_CurrentPreset: AudioUnitPropertyID = 28
public let kAudioUnitProperty_ParameterValueName: AudioUnitPropertyID = 33
public let kAudioUnitProperty_BusCount: AudioUnitPropertyID = 11
public let kAudioOfflineUnitProperty_InputSize: AudioUnitPropertyID = 3020
public let kAudioOfflineUnitProperty_OutputSize: AudioUnitPropertyID = 3021
public let kAudioUnitSRCAlgorithm_Polyphase: UInt32 = 0x706F_6C79  // 'poly'
public let kAudioUnitSRCAlgorithm_MediumQuality: UInt32 = 0x6373_7263  // 'csrc'

public let kMusicDeviceProperty_GroupOutputBus: AudioUnitPropertyID = 1002
public let kMusicDeviceProperty_SoundBankFSSpec: AudioUnitPropertyID = 1003
public let kAudioUnitProperty_PannerMode: AudioUnitPropertyID = 3008
public let kAudioUnitProperty_SpeakerConfiguration: AudioUnitPropertyID = 3001
public let kSpeakerConfiguration_HeadPhones: Int = 0
public let kSpeakerConfiguration_Stereo: Int = 1
public let kSpeakerConfiguration_Quad: Int = 2
public let kSpeakerConfiguration_5_0: Int = 3
public let kSpeakerConfiguration_5_1: Int = 3

public let kAUSamplerProperty_LoadPresetFromBank: AudioUnitPropertyID = 4100
public let kAUSamplerProperty_BankAndPreset: AudioUnitPropertyID = 4100
