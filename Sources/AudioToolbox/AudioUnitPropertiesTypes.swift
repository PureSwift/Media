// The types of Apple's AudioUnitProperties.h, laid out as they are there.

import CoreAudioTypes
import Foundation

public struct AudioUnitConnection: @unchecked Sendable {

    public var sourceAudioUnit: AudioUnit?

    public var sourceOutputNumber: UInt32

    public var destInputNumber: UInt32

    public init() {
        sourceAudioUnit = nil
        sourceOutputNumber = 0
        destInputNumber = 0
    }

    public init(
        sourceAudioUnit: AudioUnit?,
        sourceOutputNumber: UInt32,
        destInputNumber: UInt32
    ) {
        self.sourceAudioUnit = sourceAudioUnit
        self.sourceOutputNumber = sourceOutputNumber
        self.destInputNumber = destInputNumber
    }
}

public struct AUChannelInfo: @unchecked Sendable {

    public var inChannels: Int16

    public var outChannels: Int16

    public init() {
        inChannels = 0
        outChannels = 0
    }

    public init(
        inChannels: Int16,
        outChannels: Int16
    ) {
        self.inChannels = inChannels
        self.outChannels = outChannels
    }
}

public struct AudioUnitExternalBuffer: @unchecked Sendable {

    public var buffer: UnsafeMutablePointer<UInt8>

    public var size: UInt32

    public init(
        buffer: UnsafeMutablePointer<UInt8>,
        size: UInt32
    ) {
        self.buffer = buffer
        self.size = size
    }
}

public struct AUPreset: @unchecked Sendable {

    public var presetNumber: Int32

    public var presetName: Unmanaged<CFString>?

    public init() {
        presetNumber = 0
        presetName = nil
    }

    public init(
        presetNumber: Int32,
        presetName: Unmanaged<CFString>?
    ) {
        self.presetNumber = presetNumber
        self.presetName = presetName
    }
}

public struct AudioUnitFrequencyResponseBin: @unchecked Sendable {

    public var mFrequency: Float64

    public var mMagnitude: Float64

    public init() {
        mFrequency = 0
        mMagnitude = 0
    }

    public init(
        mFrequency: Float64,
        mMagnitude: Float64
    ) {
        self.mFrequency = mFrequency
        self.mMagnitude = mMagnitude
    }
}

public typealias HostCallback_GetBeatAndTempo = @Sendable (UnsafeMutableRawPointer?, UnsafeMutablePointer<Float64>?, UnsafeMutablePointer<Float64>?) -> OSStatus

public typealias HostCallback_GetMusicalTimeLocation = @Sendable (UnsafeMutableRawPointer?, UnsafeMutablePointer<UInt32>?, UnsafeMutablePointer<Float32>?, UnsafeMutablePointer<UInt32>?, UnsafeMutablePointer<Float64>?) -> OSStatus

public typealias HostCallback_GetTransportState = @Sendable (UnsafeMutableRawPointer?, UnsafeMutablePointer<DarwinBoolean>?, UnsafeMutablePointer<DarwinBoolean>?, UnsafeMutablePointer<Float64>?, UnsafeMutablePointer<DarwinBoolean>?, UnsafeMutablePointer<Float64>?, UnsafeMutablePointer<Float64>?) -> OSStatus

public typealias HostCallback_GetTransportState2 = @Sendable (UnsafeMutableRawPointer?, UnsafeMutablePointer<DarwinBoolean>?, UnsafeMutablePointer<DarwinBoolean>?, UnsafeMutablePointer<DarwinBoolean>?, UnsafeMutablePointer<Float64>?, UnsafeMutablePointer<DarwinBoolean>?, UnsafeMutablePointer<Float64>?, UnsafeMutablePointer<Float64>?) -> OSStatus

public struct HostCallbackInfo: @unchecked Sendable {

    public var hostUserData: UnsafeMutableRawPointer?

    public var beatAndTempoProc: HostCallback_GetBeatAndTempo?

    public var musicalTimeLocationProc: HostCallback_GetMusicalTimeLocation?

    public var transportStateProc: HostCallback_GetTransportState?

    public var transportStateProc2: HostCallback_GetTransportState2?

    public init() {
        hostUserData = nil
        beatAndTempoProc = nil
        musicalTimeLocationProc = nil
        transportStateProc = nil
        transportStateProc2 = nil
    }

    public init(
        hostUserData: UnsafeMutableRawPointer?,
        beatAndTempoProc: HostCallback_GetBeatAndTempo?,
        musicalTimeLocationProc: HostCallback_GetMusicalTimeLocation?,
        transportStateProc: HostCallback_GetTransportState?,
        transportStateProc2: HostCallback_GetTransportState2?
    ) {
        self.hostUserData = hostUserData
        self.beatAndTempoProc = beatAndTempoProc
        self.musicalTimeLocationProc = musicalTimeLocationProc
        self.transportStateProc = transportStateProc
        self.transportStateProc2 = transportStateProc2
    }
}

public struct AUDependentParameter: @unchecked Sendable {

    public var mScope: AudioUnitScope

    public var mParameterID: AudioUnitParameterID

    public init() {
        mScope = 0
        mParameterID = 0
    }

    public init(
        mScope: AudioUnitScope,
        mParameterID: AudioUnitParameterID
    ) {
        self.mScope = mScope
        self.mParameterID = mParameterID
    }
}

public struct AudioUnitCocoaViewInfo: @unchecked Sendable {

    public var mCocoaAUViewBundleLocation: Unmanaged<CFURL>

    public var mCocoaAUViewClass: Unmanaged<CFString>

    public init(
        mCocoaAUViewBundleLocation: Unmanaged<CFURL>,
        mCocoaAUViewClass: Unmanaged<CFString>
    ) {
        self.mCocoaAUViewBundleLocation = mCocoaAUViewBundleLocation
        self.mCocoaAUViewClass = mCocoaAUViewClass
    }
}

public struct AUHostVersionIdentifier: @unchecked Sendable {

    public var hostName: Unmanaged<CFString>

    public var hostVersion: UInt32

    public init(
        hostName: Unmanaged<CFString>,
        hostVersion: UInt32
    ) {
        self.hostName = hostName
        self.hostVersion = hostVersion
    }
}

public typealias AUMIDIOutputCallback = @Sendable (UnsafeMutableRawPointer?, UnsafePointer<AudioTimeStamp>, UInt32, UnsafePointer<MIDIPacketList>) -> OSStatus

public struct AUMIDIOutputCallbackStruct: @unchecked Sendable {

    public var midiOutputCallback: AUMIDIOutputCallback

    public var userData: UnsafeMutableRawPointer?

    public init(
        midiOutputCallback: @escaping AUMIDIOutputCallback,
        userData: UnsafeMutableRawPointer?
    ) {
        self.midiOutputCallback = midiOutputCallback
        self.userData = userData
    }
}

public struct AUInputSamplesInOutputCallbackStruct: @unchecked Sendable {

    public var inputToOutputCallback: AUInputSamplesInOutputCallback

    public var userData: UnsafeMutableRawPointer?

    public init(
        inputToOutputCallback: @escaping AUInputSamplesInOutputCallback,
        userData: UnsafeMutableRawPointer?
    ) {
        self.inputToOutputCallback = inputToOutputCallback
        self.userData = userData
    }
}

public struct AudioUnitParameterHistoryInfo: @unchecked Sendable {

    public var updatesPerSecond: Float32

    public var historyDurationInSeconds: Float32

    public init() {
        updatesPerSecond = 0
        historyDurationInSeconds = 0
    }

    public init(
        updatesPerSecond: Float32,
        historyDurationInSeconds: Float32
    ) {
        self.updatesPerSecond = updatesPerSecond
        self.historyDurationInSeconds = historyDurationInSeconds
    }
}

public typealias AUMIDIEventListBlock = (AUEventSampleTime, UInt8, UnsafePointer<MIDIEventList>) -> OSStatus

public enum AudioUnitParameterUnit: UInt32, Sendable {
    case generic = 0
    case indexed = 1
    case boolean = 2
    case percent = 3
    case seconds = 4
    case sampleFrames = 5
    case phase = 6
    case rate = 7
    case hertz = 8
    case cents = 9
    case relativeSemiTones = 10
    case midiNoteNumber = 11
    case midiController = 12
    case decibels = 13
    case linearGain = 14
    case degrees = 15
    case equalPowerCrossfade = 16
    case mixerFaderCurve1 = 17
    case pan = 18
    case meters = 19
    case absoluteCents = 20
    case octaves = 21
    case BPM = 22
    case beats = 23
    case milliseconds = 24
    case ratio = 25
    case customUnit = 26
    case midi2Controller = 27
}

public struct AudioUnitParameterOptions: OptionSet, Hashable, Sendable {

    public var rawValue: UInt32

    public init(rawValue: UInt32) {
        self.rawValue = rawValue
    }

    public static var flag_CFNameRelease: AudioUnitParameterOptions { AudioUnitParameterOptions(rawValue: 16) }
    public static var flag_OmitFromPresets: AudioUnitParameterOptions { AudioUnitParameterOptions(rawValue: 8192) }
    public static var flag_PlotHistory: AudioUnitParameterOptions { AudioUnitParameterOptions(rawValue: 16384) }
    public static var flag_MeterReadOnly: AudioUnitParameterOptions { AudioUnitParameterOptions(rawValue: 32768) }
    public static var flag_DisplayMask: AudioUnitParameterOptions { AudioUnitParameterOptions(rawValue: 4653056) }
    public static var flag_DisplaySquareRoot: AudioUnitParameterOptions { AudioUnitParameterOptions(rawValue: 65536) }
    public static var flag_DisplaySquared: AudioUnitParameterOptions { AudioUnitParameterOptions(rawValue: 131072) }
    public static var flag_DisplayCubed: AudioUnitParameterOptions { AudioUnitParameterOptions(rawValue: 196608) }
    public static var flag_DisplayCubeRoot: AudioUnitParameterOptions { AudioUnitParameterOptions(rawValue: 262144) }
    public static var flag_DisplayExponential: AudioUnitParameterOptions { AudioUnitParameterOptions(rawValue: 327680) }
    public static var flag_HasClump: AudioUnitParameterOptions { AudioUnitParameterOptions(rawValue: 1048576) }
    public static var flag_ValuesHaveStrings: AudioUnitParameterOptions { AudioUnitParameterOptions(rawValue: 2097152) }
    public static var flag_DisplayLogarithmic: AudioUnitParameterOptions { AudioUnitParameterOptions(rawValue: 4194304) }
    public static var flag_IsHighResolution: AudioUnitParameterOptions { AudioUnitParameterOptions(rawValue: 8388608) }
    public static var flag_NonRealTime: AudioUnitParameterOptions { AudioUnitParameterOptions(rawValue: 16777216) }
    public static var flag_CanRamp: AudioUnitParameterOptions { AudioUnitParameterOptions(rawValue: 33554432) }
    public static var flag_ExpertMode: AudioUnitParameterOptions { AudioUnitParameterOptions(rawValue: 67108864) }
    public static var flag_HasCFNameString: AudioUnitParameterOptions { AudioUnitParameterOptions(rawValue: 134217728) }
    public static var flag_IsGlobalMeta: AudioUnitParameterOptions { AudioUnitParameterOptions(rawValue: 268435456) }
    public static var flag_IsElementMeta: AudioUnitParameterOptions { AudioUnitParameterOptions(rawValue: 536870912) }
    public static var flag_IsReadable: AudioUnitParameterOptions { AudioUnitParameterOptions(rawValue: 1073741824) }
    public static var flag_IsWritable: AudioUnitParameterOptions { AudioUnitParameterOptions(rawValue: 2147483648) }
}

public struct AudioUnitParameterInfo: @unchecked Sendable {

    public var name: (CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar)

    public var unitName: Unmanaged<CFString>?

    public var clumpID: UInt32

    public var cfNameString: Unmanaged<CFString>?

    public var unit: AudioUnitParameterUnit

    public var minValue: AudioUnitParameterValue

    public var maxValue: AudioUnitParameterValue

    public var defaultValue: AudioUnitParameterValue

    public var flags: AudioUnitParameterOptions

    public init() {
        name = (CChar(), CChar(), CChar(), CChar(), CChar(), CChar(), CChar(), CChar(), CChar(), CChar(), CChar(), CChar(), CChar(), CChar(), CChar(), CChar(), CChar(), CChar(), CChar(), CChar(), CChar(), CChar(), CChar(), CChar(), CChar(), CChar(), CChar(), CChar(), CChar(), CChar(), CChar(), CChar(), CChar(), CChar(), CChar(), CChar(), CChar(), CChar(), CChar(), CChar(), CChar(), CChar(), CChar(), CChar(), CChar(), CChar(), CChar(), CChar(), CChar(), CChar(), CChar(), CChar())
        unitName = nil
        clumpID = 0
        cfNameString = nil
        unit = AudioUnitParameterUnit.generic
        minValue = 0
        maxValue = 0
        defaultValue = 0
        flags = AudioUnitParameterOptions()
    }

    public init(
        name: (CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar),
        unitName: Unmanaged<CFString>?,
        clumpID: UInt32,
        cfNameString: Unmanaged<CFString>?,
        unit: AudioUnitParameterUnit,
        minValue: AudioUnitParameterValue,
        maxValue: AudioUnitParameterValue,
        defaultValue: AudioUnitParameterValue,
        flags: AudioUnitParameterOptions
    ) {
        self.name = name
        self.unitName = unitName
        self.clumpID = clumpID
        self.cfNameString = cfNameString
        self.unit = unit
        self.minValue = minValue
        self.maxValue = maxValue
        self.defaultValue = defaultValue
        self.flags = flags
    }
}

public struct AudioUnitParameterNameInfo: @unchecked Sendable {

    public var inID: AudioUnitParameterID

    public var inDesiredLength: Int32

    public var outName: Unmanaged<CFString>?

    public init() {
        inID = 0
        inDesiredLength = 0
        outName = nil
    }

    public init(
        inID: AudioUnitParameterID,
        inDesiredLength: Int32,
        outName: Unmanaged<CFString>?
    ) {
        self.inID = inID
        self.inDesiredLength = inDesiredLength
        self.outName = outName
    }
}

public typealias AudioUnitParameterIDName = AudioUnitParameterNameInfo

public struct AudioUnitParameterStringFromValue: @unchecked Sendable {

    public var inParamID: AudioUnitParameterID

    public var inValue: UnsafePointer<AudioUnitParameterValue>

    public var outString: Unmanaged<CFString>?

    public init(
        inParamID: AudioUnitParameterID,
        inValue: UnsafePointer<AudioUnitParameterValue>,
        outString: Unmanaged<CFString>?
    ) {
        self.inParamID = inParamID
        self.inValue = inValue
        self.outString = outString
    }
}

public struct AudioUnitParameterValueFromString: @unchecked Sendable {

    public var inParamID: AudioUnitParameterID

    public var inString: Unmanaged<CFString>

    public var outValue: AudioUnitParameterValue

    public init(
        inParamID: AudioUnitParameterID,
        inString: Unmanaged<CFString>,
        outValue: AudioUnitParameterValue
    ) {
        self.inParamID = inParamID
        self.inString = inString
        self.outValue = outValue
    }
}

public enum AudioUnitRemoteControlEvent: UInt32, Sendable {
    case togglePlayPause = 1
    case toggleRecord = 2
    case rewind = 3
}

public typealias AudioUnitRemoteControlEventListener = (AudioUnitRemoteControlEvent) -> Void

public struct AUParameterMIDIMappingFlags: OptionSet, Hashable, Sendable {

    public var rawValue: UInt32

    public init(rawValue: UInt32) {
        self.rawValue = rawValue
    }

    public static var anyChannelFlag: AUParameterMIDIMappingFlags { AUParameterMIDIMappingFlags(rawValue: 1) }
    public static var anyNoteFlag: AUParameterMIDIMappingFlags { AUParameterMIDIMappingFlags(rawValue: 2) }
    public static var subRange: AUParameterMIDIMappingFlags { AUParameterMIDIMappingFlags(rawValue: 4) }
    public static var toggle: AUParameterMIDIMappingFlags { AUParameterMIDIMappingFlags(rawValue: 8) }
    public static var bipolar: AUParameterMIDIMappingFlags { AUParameterMIDIMappingFlags(rawValue: 16) }
    public static var bipolar_On: AUParameterMIDIMappingFlags { AUParameterMIDIMappingFlags(rawValue: 32) }
}

public struct AUParameterMIDIMapping: @unchecked Sendable {

    public var mScope: AudioUnitScope

    public var mElement: AudioUnitElement

    public var mParameterID: AudioUnitParameterID

    public var mFlags: AUParameterMIDIMappingFlags

    public var mSubRangeMin: AudioUnitParameterValue

    public var mSubRangeMax: AudioUnitParameterValue

    public var mStatus: UInt8

    public var mData1: UInt8

    public var reserved1: UInt8

    public var reserved2: UInt8

    public var reserved3: UInt32

    public init() {
        mScope = 0
        mElement = 0
        mParameterID = 0
        mFlags = AUParameterMIDIMappingFlags()
        mSubRangeMin = 0
        mSubRangeMax = 0
        mStatus = 0
        mData1 = 0
        reserved1 = 0
        reserved2 = 0
        reserved3 = 0
    }

    public init(
        mScope: AudioUnitScope,
        mElement: AudioUnitElement,
        mParameterID: AudioUnitParameterID,
        mFlags: AUParameterMIDIMappingFlags,
        mSubRangeMin: AudioUnitParameterValue,
        mSubRangeMax: AudioUnitParameterValue,
        mStatus: UInt8,
        mData1: UInt8,
        reserved1: UInt8,
        reserved2: UInt8,
        reserved3: UInt32
    ) {
        self.mScope = mScope
        self.mElement = mElement
        self.mParameterID = mParameterID
        self.mFlags = mFlags
        self.mSubRangeMin = mSubRangeMin
        self.mSubRangeMax = mSubRangeMax
        self.mStatus = mStatus
        self.mData1 = mData1
        self.reserved1 = reserved1
        self.reserved2 = reserved2
        self.reserved3 = reserved3
    }
}

public struct AUDistanceAttenuationData: @unchecked Sendable {

    public var inNumberOfPairs: UInt32

    public init() {
        inNumberOfPairs = 0
    }

    public init(
        inNumberOfPairs: UInt32
    ) {
        self.inNumberOfPairs = inNumberOfPairs
    }
}

public struct AudioUnitOtherPluginDesc: @unchecked Sendable {

    public var format: UInt32

    public var plugin: AudioClassDescription

    public init() {
        format = 0
        plugin = AudioClassDescription()
    }

    public init(
        format: UInt32,
        plugin: AudioClassDescription
    ) {
        self.format = format
        self.plugin = plugin
    }
}

public struct AudioUnitParameterValueTranslation: @unchecked Sendable {

    public var otherDesc: AudioUnitOtherPluginDesc

    public var otherParamID: UInt32

    public var otherValue: Float32

    public var auParamID: AudioUnitParameterID

    public var auValue: AudioUnitParameterValue

    public init() {
        otherDesc = AudioUnitOtherPluginDesc()
        otherParamID = 0
        otherValue = 0
        auParamID = 0
        auValue = 0
    }

    public init(
        otherDesc: AudioUnitOtherPluginDesc,
        otherParamID: UInt32,
        otherValue: Float32,
        auParamID: AudioUnitParameterID,
        auValue: AudioUnitParameterValue
    ) {
        self.otherDesc = otherDesc
        self.otherParamID = otherParamID
        self.otherValue = otherValue
        self.auParamID = auParamID
        self.auValue = auValue
    }
}

public struct AudioUnitPresetMAS_SettingData: @unchecked Sendable {

    public var isStockSetting: UInt32

    public var settingID: UInt32

    public var dataLen: UInt32

    public var data: UInt8

    public init() {
        isStockSetting = 0
        settingID = 0
        dataLen = 0
        data = 0
    }

    public init(
        isStockSetting: UInt32,
        settingID: UInt32,
        dataLen: UInt32,
        data: UInt8
    ) {
        self.isStockSetting = isStockSetting
        self.settingID = settingID
        self.dataLen = dataLen
        self.data = data
    }
}

public struct AudioUnitPresetMAS_Settings: @unchecked Sendable {

    public var manufacturerID: UInt32

    public var effectID: UInt32

    public var variantID: UInt32

    public var settingsVersion: UInt32

    public var numberOfSettings: UInt32

    public var settings: AudioUnitPresetMAS_SettingData

    public init() {
        manufacturerID = 0
        effectID = 0
        variantID = 0
        settingsVersion = 0
        numberOfSettings = 0
        settings = AudioUnitPresetMAS_SettingData()
    }

    public init(
        manufacturerID: UInt32,
        effectID: UInt32,
        variantID: UInt32,
        settingsVersion: UInt32,
        numberOfSettings: UInt32,
        settings: AudioUnitPresetMAS_SettingData
    ) {
        self.manufacturerID = manufacturerID
        self.effectID = effectID
        self.variantID = variantID
        self.settingsVersion = settingsVersion
        self.numberOfSettings = numberOfSettings
        self.settings = settings
    }
}

public struct AudioOutputUnitMIDICallbacks: @unchecked Sendable {

    public var userData: UnsafeMutableRawPointer?

    public var MIDIEventProc: @Sendable (UnsafeMutableRawPointer?, UInt32, UInt32, UInt32, UInt32) -> Void

    public var MIDISysExProc: @Sendable (UnsafeMutableRawPointer?, UnsafePointer<UInt8>, UInt32) -> Void

    public init(
        userData: UnsafeMutableRawPointer?,
        MIDIEventProc: @escaping @Sendable (UnsafeMutableRawPointer?, UInt32, UInt32, UInt32, UInt32) -> Void,
        MIDISysExProc: @escaping @Sendable (UnsafeMutableRawPointer?, UnsafePointer<UInt8>, UInt32) -> Void
    ) {
        self.userData = userData
        self.MIDIEventProc = MIDIEventProc
        self.MIDISysExProc = MIDISysExProc
    }
}

public struct AudioOutputUnitStartAtTimeParams: @unchecked Sendable {

    public var mTimestamp: AudioTimeStamp

    public var mFlags: UInt32

    public init() {
        mTimestamp = AudioTimeStamp()
        mFlags = 0
    }

    public init(
        mTimestamp: AudioTimeStamp,
        mFlags: UInt32
    ) {
        self.mTimestamp = mTimestamp
        self.mFlags = mFlags
    }
}

public enum AUVoiceIOSpeechActivityEvent: UInt32, Sendable {
    case hasStarted = 0
    case hasEnded = 1
}

public typealias AUVoiceIOMutedSpeechActivityEventListener = (AUVoiceIOSpeechActivityEvent) -> Void

public enum AUVoiceIOOtherAudioDuckingLevel: UInt32, Sendable {
    case `default` = 0
    case min = 10
    case mid = 20
    case max = 30
}

public struct AUVoiceIOOtherAudioDuckingConfiguration: @unchecked Sendable {

    public var mEnableAdvancedDucking: DarwinBoolean

    /// Four bytes, as C's, where Swift's enum is one.
    private var level: UInt32

    public var mDuckingLevel: AUVoiceIOOtherAudioDuckingLevel {
        get { AUVoiceIOOtherAudioDuckingLevel(rawValue: level) ?? .default }
        set { level = newValue.rawValue }
    }

    public init() {
        mEnableAdvancedDucking = false
        level = AUVoiceIOOtherAudioDuckingLevel.default.rawValue
    }

    public init(
        mEnableAdvancedDucking: DarwinBoolean,
        mDuckingLevel: AUVoiceIOOtherAudioDuckingLevel
    ) {
        self.mEnableAdvancedDucking = mEnableAdvancedDucking
        level = mDuckingLevel.rawValue
    }
}

public struct AudioUnitMeterClipping: @unchecked Sendable {

    public var peakValueSinceLastCall: Float32

    public var sawInfinity: DarwinBoolean

    public var sawNotANumber: DarwinBoolean

    public init() {
        peakValueSinceLastCall = 0
        sawInfinity = false
        sawNotANumber = false
    }

    public init(
        peakValueSinceLastCall: Float32,
        sawInfinity: DarwinBoolean,
        sawNotANumber: DarwinBoolean
    ) {
        self.peakValueSinceLastCall = peakValueSinceLastCall
        self.sawInfinity = sawInfinity
        self.sawNotANumber = sawNotANumber
    }
}

public enum AUSpatializationAlgorithm: UInt32, Sendable {
    case spatializationAlgorithm_EqualPowerPanning = 0
    case spatializationAlgorithm_SphericalHead = 1
    case spatializationAlgorithm_HRTF = 2
    case spatializationAlgorithm_SoundField = 3
    case spatializationAlgorithm_VectorBasedPanning = 4
    case spatializationAlgorithm_StereoPassThrough = 5
    case spatializationAlgorithm_HRTFHQ = 6
    case spatializationAlgorithm_UseOutputType = 7
}

public enum AUSpatialMixerSourceMode: UInt32, Sendable {
    case spatialMixerSourceMode_SpatializeIfMono = 0
    case spatialMixerSourceMode_Bypass = 1
    case spatialMixerSourceMode_PointSource = 2
    case spatialMixerSourceMode_AmbienceBed = 3
}

public enum AUReverbRoomType: UInt32, Sendable {
    case reverbRoomType_SmallRoom = 0
    case reverbRoomType_MediumRoom = 1
    case reverbRoomType_LargeRoom = 2
    case reverbRoomType_MediumHall = 3
    case reverbRoomType_LargeHall = 4
    case reverbRoomType_Plate = 5
    case reverbRoomType_MediumChamber = 6
    case reverbRoomType_LargeChamber = 7
    case reverbRoomType_Cathedral = 8
    case reverbRoomType_LargeRoom2 = 9
    case reverbRoomType_MediumHall2 = 10
    case reverbRoomType_MediumHall3 = 11
    case reverbRoomType_LargeHall2 = 12
    case reverbRoomType_OutdoorGeneral = 24
}

public enum AUSpatialMixerAttenuationCurve: UInt32, Sendable {
    case spatialMixerAttenuationCurve_Power = 0
    case spatialMixerAttenuationCurve_Exponential = 1
    case spatialMixerAttenuationCurve_Inverse = 2
    case spatialMixerAttenuationCurve_Linear = 3
}

public struct MixerDistanceParams: @unchecked Sendable {

    public var mReferenceDistance: Float32

    public var mMaxDistance: Float32

    public var mMaxAttenuation: Float32

    public init() {
        mReferenceDistance = 0
        mMaxDistance = 0
        mMaxAttenuation = 0
    }

    public init(
        mReferenceDistance: Float32,
        mMaxDistance: Float32,
        mMaxAttenuation: Float32
    ) {
        self.mReferenceDistance = mReferenceDistance
        self.mMaxDistance = mMaxDistance
        self.mMaxAttenuation = mMaxAttenuation
    }
}

public struct AUSpatialMixerRenderingFlags: OptionSet, Hashable, Sendable {

    public var rawValue: UInt32

    public init(rawValue: UInt32) {
        self.rawValue = rawValue
    }

    public static var spatialMixerRenderingFlags_InterAuralDelay: AUSpatialMixerRenderingFlags { AUSpatialMixerRenderingFlags(rawValue: 1) }
    public static var spatialMixerRenderingFlags_DistanceAttenuation: AUSpatialMixerRenderingFlags { AUSpatialMixerRenderingFlags(rawValue: 4) }
}

public enum AUSpatialMixerPersonalizedHRTFMode: UInt32, Sendable {
    case off = 0
    case on = 1
    case auto = 2
}

public enum AUSpatialMixerOutputType: UInt32, Sendable {
    case spatialMixerOutputType_Headphones = 1
    case spatialMixerOutputType_BuiltInSpeakers = 2
    case spatialMixerOutputType_ExternalSpeakers = 3
}

public enum AUSpatialMixerPointSourceInHeadMode: UInt32, Sendable {
    case spatialMixerPointSourceInHeadMode_Mono = 0
    case spatialMixerPointSourceInHeadMode_Bypass = 1
}

public struct AU3DMixerRenderingFlags: OptionSet, Hashable, Sendable {

    public var rawValue: UInt32

    public init(rawValue: UInt32) {
        self.rawValue = rawValue
    }

    public static var k3DMixerRenderingFlags_InterAuralDelay: AU3DMixerRenderingFlags { AU3DMixerRenderingFlags(rawValue: 1) }
    public static var k3DMixerRenderingFlags_DopplerShift: AU3DMixerRenderingFlags { AU3DMixerRenderingFlags(rawValue: 2) }
    public static var k3DMixerRenderingFlags_DistanceAttenuation: AU3DMixerRenderingFlags { AU3DMixerRenderingFlags(rawValue: 4) }
    public static var k3DMixerRenderingFlags_DistanceFilter: AU3DMixerRenderingFlags { AU3DMixerRenderingFlags(rawValue: 8) }
    public static var k3DMixerRenderingFlags_DistanceDiffusion: AU3DMixerRenderingFlags { AU3DMixerRenderingFlags(rawValue: 16) }
    public static var k3DMixerRenderingFlags_LinearDistanceAttenuation: AU3DMixerRenderingFlags { AU3DMixerRenderingFlags(rawValue: 32) }
    public static var k3DMixerRenderingFlags_ConstantReverbBlend: AU3DMixerRenderingFlags { AU3DMixerRenderingFlags(rawValue: 64) }
}

public enum AU3DMixerAttenuationCurve: UInt32, Sendable {
    case k3DMixerAttenuationCurve_Power = 0
    case k3DMixerAttenuationCurve_Exponential = 1
    case k3DMixerAttenuationCurve_Inverse = 2
    case k3DMixerAttenuationCurve_Linear = 3
}

public struct AUScheduledAudioSliceFlags: OptionSet, Hashable, Sendable {

    public var rawValue: UInt32

    public init(rawValue: UInt32) {
        self.rawValue = rawValue
    }

    public static var scheduledAudioSliceFlag_Complete: AUScheduledAudioSliceFlags { AUScheduledAudioSliceFlags(rawValue: 1) }
    public static var scheduledAudioSliceFlag_BeganToRender: AUScheduledAudioSliceFlags { AUScheduledAudioSliceFlags(rawValue: 2) }
    public static var scheduledAudioSliceFlag_BeganToRenderLate: AUScheduledAudioSliceFlags { AUScheduledAudioSliceFlags(rawValue: 4) }
    public static var scheduledAudioSliceFlag_Loop: AUScheduledAudioSliceFlags { AUScheduledAudioSliceFlags(rawValue: 8) }
    public static var scheduledAudioSliceFlag_Interrupt: AUScheduledAudioSliceFlags { AUScheduledAudioSliceFlags(rawValue: 16) }
    public static var scheduledAudioSliceFlag_InterruptAtLoop: AUScheduledAudioSliceFlags { AUScheduledAudioSliceFlags(rawValue: 32) }
}

public typealias ScheduledAudioSliceCompletionProc = @Sendable (UnsafeMutableRawPointer?, UnsafeMutablePointer<ScheduledAudioSlice>) -> Void

public struct ScheduledAudioSlice: @unchecked Sendable {

    public var mTimeStamp: AudioTimeStamp

    public var mCompletionProc: ScheduledAudioSliceCompletionProc?

    public var mCompletionProcUserData: UnsafeMutableRawPointer

    public var mFlags: AUScheduledAudioSliceFlags

    public var mReserved: UInt32

    public var mReserved2: UnsafeMutableRawPointer?

    public var mNumberFrames: UInt32

    public var mBufferList: UnsafeMutablePointer<AudioBufferList>

    public init(
        mTimeStamp: AudioTimeStamp,
        mCompletionProc: ScheduledAudioSliceCompletionProc?,
        mCompletionProcUserData: UnsafeMutableRawPointer,
        mFlags: AUScheduledAudioSliceFlags,
        mReserved: UInt32,
        mReserved2: UnsafeMutableRawPointer?,
        mNumberFrames: UInt32,
        mBufferList: UnsafeMutablePointer<AudioBufferList>
    ) {
        self.mTimeStamp = mTimeStamp
        self.mCompletionProc = mCompletionProc
        self.mCompletionProcUserData = mCompletionProcUserData
        self.mFlags = mFlags
        self.mReserved = mReserved
        self.mReserved2 = mReserved2
        self.mNumberFrames = mNumberFrames
        self.mBufferList = mBufferList
    }
}

public typealias ScheduledAudioFileRegionCompletionProc = @Sendable (UnsafeMutableRawPointer?, UnsafeMutablePointer<ScheduledAudioFileRegion>, OSStatus) -> Void

public struct ScheduledAudioFileRegion: @unchecked Sendable {

    public var mTimeStamp: AudioTimeStamp

    public var mCompletionProc: ScheduledAudioFileRegionCompletionProc?

    public var mCompletionProcUserData: UnsafeMutableRawPointer?

    public var mAudioFile: OpaquePointer

    public var mLoopCount: UInt32

    public var mStartFrame: Int64

    public var mFramesToPlay: UInt32

    public init(
        mTimeStamp: AudioTimeStamp,
        mCompletionProc: ScheduledAudioFileRegionCompletionProc?,
        mCompletionProcUserData: UnsafeMutableRawPointer?,
        mAudioFile: OpaquePointer,
        mLoopCount: UInt32,
        mStartFrame: Int64,
        mFramesToPlay: UInt32
    ) {
        self.mTimeStamp = mTimeStamp
        self.mCompletionProc = mCompletionProc
        self.mCompletionProcUserData = mCompletionProcUserData
        self.mAudioFile = mAudioFile
        self.mLoopCount = mLoopCount
        self.mStartFrame = mStartFrame
        self.mFramesToPlay = mFramesToPlay
    }
}

public struct AUSamplerInstrumentData: @unchecked Sendable {

    public var fileURL: Unmanaged<CFURL>

    public var instrumentType: UInt8

    public var bankMSB: UInt8

    public var bankLSB: UInt8

    public var presetID: UInt8

    public init(
        fileURL: Unmanaged<CFURL>,
        instrumentType: UInt8,
        bankMSB: UInt8,
        bankLSB: UInt8,
        presetID: UInt8
    ) {
        self.fileURL = fileURL
        self.instrumentType = instrumentType
        self.bankMSB = bankMSB
        self.bankLSB = bankLSB
        self.presetID = presetID
    }
}

public struct AUNumVersion: @unchecked Sendable {

    public var nonRelRev: UInt8

    public var stage: UInt8

    public var minorAndBugRev: UInt8

    public var majorRev: UInt8

    public init() {
        nonRelRev = 0
        stage = 0
        minorAndBugRev = 0
        majorRev = 0
    }

    public init(
        nonRelRev: UInt8,
        stage: UInt8,
        minorAndBugRev: UInt8,
        majorRev: UInt8
    ) {
        self.nonRelRev = nonRelRev
        self.stage = stage
        self.minorAndBugRev = minorAndBugRev
        self.majorRev = majorRev
    }
}

public struct AUHostIdentifier: @unchecked Sendable {

    public var hostName: Unmanaged<CFString>

    public var hostVersion: AUNumVersion

    public init(
        hostName: Unmanaged<CFString>,
        hostVersion: AUNumVersion
    ) {
        self.hostName = hostName
        self.hostVersion = hostVersion
    }
}

public struct AudioUnitMIDIControlMapping: @unchecked Sendable {

    public var midiNRPN: UInt16

    public var midiControl: UInt8

    public var scope: UInt8

    public var element: AudioUnitElement

    public var parameter: AudioUnitParameterID

    public init() {
        midiNRPN = 0
        midiControl = 0
        scope = 0
        element = 0
        parameter = 0
    }

    public init(
        midiNRPN: UInt16,
        midiControl: UInt8,
        scope: UInt8,
        element: AudioUnitElement,
        parameter: AudioUnitParameterID
    ) {
        self.midiNRPN = midiNRPN
        self.midiControl = midiControl
        self.scope = scope
        self.element = element
        self.parameter = parameter
    }
}

public struct AudioUnitParameterValueName: @unchecked Sendable {

    public var inParamID: AudioUnitParameterID

    public var inValue: UnsafePointer<Float32>

    public var outName: Unmanaged<CFString>

    public init(
        inParamID: AudioUnitParameterID,
        inValue: UnsafePointer<Float32>,
        outName: Unmanaged<CFString>
    ) {
        self.inParamID = inParamID
        self.inValue = inValue
        self.outName = outName
    }
}

public struct AUSamplerBankPresetData: @unchecked Sendable {

    public var bankURL: Unmanaged<CFURL>

    public var bankMSB: UInt8

    public var bankLSB: UInt8

    public var presetID: UInt8

    public var reserved: UInt8

    public init(
        bankURL: Unmanaged<CFURL>,
        bankMSB: UInt8,
        bankLSB: UInt8,
        presetID: UInt8,
        reserved: UInt8
    ) {
        self.bankURL = bankURL
        self.bankMSB = bankMSB
        self.bankLSB = bankLSB
        self.presetID = presetID
        self.reserved = reserved
    }
}
