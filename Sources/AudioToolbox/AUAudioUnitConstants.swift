// The constants of Apple's AUAudioUnit.h, with its values.

/// When an event happens, in samples.
public typealias AUEventSampleTime = Int64

public let AUEventSampleTimeImmediate: AUEventSampleTime = -4294967296

public let kAudioUnitProperty_ParametersForOverview: AudioUnitPropertyID = 57

public let kAudioUnitProperty_MIDIOutputCallbackInfo: AudioUnitPropertyID = 47

public let kAudioUnitProperty_MIDIOutputCallback: AudioUnitPropertyID = 48

public let kAudioUnitProperty_MIDIOutputEventListCallback: AudioUnitPropertyID = 63

public let kAudioUnitProperty_AudioUnitMIDIProtocol: AudioUnitPropertyID = 64

public let kAudioUnitProperty_HostMIDIProtocol: AudioUnitPropertyID = 65

public let kAudioUnitProperty_ClassInfoFromDocument: AudioUnitPropertyID = 50

public let kAudioUnitProperty_FactoryPresets: AudioUnitPropertyID = 24

public let kAudioUnitErr_InvalidFilePath: OSStatus = -66742
public let kAudioUnitErr_MissingKey: OSStatus = -66741

public let kAUPresetTypeKey: String = "type"
public let kAUPresetSubtypeKey: String = "subtype"
public let kAUPresetManufacturerKey: String = "manufacturer"
public let kAUPresetVersionKey: String = "version"
public let kAUPresetNameKey: String = "name"
public let kAUPresetNumberKey: String = "preset-number"
public let kAUPresetDataKey: String = "data"

public let kAudioUnitProperty_PresentPreset: AudioUnitPropertyID = 36

public let kAudioUnitProperty_HostCallbacks: AudioUnitPropertyID = 27

public let kAudioUnitProperty_ContextName: AudioUnitPropertyID = 25

public let kAudioUnitMigrateProperty_FromPlugin: AudioUnitPropertyID = 4000

public let kAudioUnitProperty_SupportsMPE: AudioUnitPropertyID = 58

public let kAudioUnitProperty_PresentationLatency: AudioUnitPropertyID = 40
