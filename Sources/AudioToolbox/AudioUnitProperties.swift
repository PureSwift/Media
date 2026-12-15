// The types, properties and results of audio components and units, as
// Apple names them.

/// A kind of audio unit there is, as C code holds it.
public typealias AudioComponent = OpaquePointer

/// What an audio unit made is to C code: nothing to read.
public struct ComponentInstanceRecord {

    public var data: (Int)

    public init() {
        data = 0
    }

    public init(data: (Int)) {
        self.data = data
    }
}

/// An audio unit made, as C code holds it.
public typealias AudioComponentInstance = UnsafeMutablePointer<ComponentInstanceRecord>

public typealias AudioUnit = AudioComponentInstance

public typealias AudioUnitPropertyID = UInt32

/// Which side of a unit a property is of: its inputs, its outputs, or the
/// whole of it.
public typealias AudioUnitScope = UInt32

/// Which of a scope's buses.
public typealias AudioUnitElement = UInt32

public typealias AudioUnitParameterID = UInt32

public typealias AudioUnitParameterValue = Float32

/// What a kind of audio unit is, to find it by: 0 in a field of one looked
/// for matches any.
public struct AudioComponentDescription: Hashable, Sendable {

    public var componentType: OSType

    public var componentSubType: OSType

    public var componentManufacturer: OSType

    public var componentFlags: UInt32

    public var componentFlagsMask: UInt32

    public init() {
        self.init(componentType: 0, componentSubType: 0, componentManufacturer: 0, componentFlags: 0, componentFlagsMask: 0)
    }

    public init(componentType: OSType, componentSubType: OSType, componentManufacturer: OSType, componentFlags: UInt32,
                componentFlagsMask: UInt32) {
        self.componentType = componentType
        self.componentSubType = componentSubType
        self.componentManufacturer = componentManufacturer
        self.componentFlags = componentFlags
        self.componentFlagsMask = componentFlagsMask
    }
}

/// What a render is: told to a render callback and to those notified of
/// renders.
public struct AudioUnitRenderActionFlags: OptionSet, Hashable, Sendable {

    public var rawValue: UInt32

    public init(rawValue: UInt32) {
        self.rawValue = rawValue
    }

    public static let unitRenderAction_PreRender = AudioUnitRenderActionFlags(rawValue: 1 << 2)

    public static let unitRenderAction_PostRender = AudioUnitRenderActionFlags(rawValue: 1 << 3)

    /// The buffers hold silence.
    public static let unitRenderAction_OutputIsSilence = AudioUnitRenderActionFlags(rawValue: 1 << 4)

    public static let offlineUnitRenderAction_Preflight = AudioUnitRenderActionFlags(rawValue: 1 << 5)

    public static let offlineUnitRenderAction_Render = AudioUnitRenderActionFlags(rawValue: 1 << 6)

    public static let offlineUnitRenderAction_Complete = AudioUnitRenderActionFlags(rawValue: 1 << 7)

    public static let unitRenderAction_PostRenderError = AudioUnitRenderActionFlags(rawValue: 1 << 8)

    public static let unitRenderAction_DoNotCheckRenderArgs = AudioUnitRenderActionFlags(rawValue: 1 << 9)
}

/// Asked for `inNumberFrames` frames of a unit's input as of `inTimeStamp`,
/// into `ioData`'s buffers; or told of a render. Apple's is a C function;
/// here, as for converters, a Swift one, which the same functions and
/// non-capturing closures convert to.
public typealias AURenderCallback = @Sendable (
    _ inRefCon: UnsafeMutableRawPointer,
    _ ioActionFlags: UnsafeMutablePointer<AudioUnitRenderActionFlags>,
    _ inTimeStamp: UnsafePointer<AudioTimeStamp>,
    _ inBusNumber: UInt32,
    _ inNumberFrames: UInt32,
    _ ioData: UnsafeMutablePointer<AudioBufferList>?
) -> OSStatus

/// Where a unit's input comes from: `kAudioUnitProperty_SetRenderCallback`.
public struct AURenderCallbackStruct {

    public var inputProc: AURenderCallback?

    public var inputProcRefCon: UnsafeMutableRawPointer?

    public init() {
        self.init(inputProc: nil, inputProcRefCon: nil)
    }

    public init(inputProc: AURenderCallback?, inputProcRefCon: UnsafeMutableRawPointer?) {
        self.inputProc = inputProc
        self.inputProcRefCon = inputProcRefCon
    }
}

/// Told that a unit's property changed.
public typealias AudioUnitPropertyListenerProc = @Sendable (
    _ inRefCon: UnsafeMutableRawPointer,
    _ inUnit: AudioUnit,
    _ inID: AudioUnitPropertyID,
    _ inScope: AudioUnitScope,
    _ inElement: AudioUnitElement
) -> Void

// MARK: Components

public let kAudioUnitType_Output: OSType = 0x6175_6F75  // 'auou'
public let kAudioUnitType_FormatConverter: OSType = 0x6175_6663  // 'aufc'
public let kAudioUnitType_Effect: OSType = 0x6175_6678  // 'aufx'
public let kAudioUnitType_Mixer: OSType = 0x6175_6D78  // 'aumx'
public let kAudioUnitType_Generator: OSType = 0x6175_676E  // 'augn'

/// The system's output device.
public let kAudioUnitSubType_DefaultOutput: OSType = 0x6465_6620  // 'def '
/// The output device of the system's alerts and sounds.
public let kAudioUnitSubType_SystemOutput: OSType = 0x7379_7320  // 'sys '
/// An output device chosen.
public let kAudioUnitSubType_HALOutput: OSType = 0x6168_616C  // 'ahal'
/// An output to no device, rendered by asking.
public let kAudioUnitSubType_GenericOutput: OSType = 0x6765_6E72  // 'genr'
public let kAudioUnitSubType_VoiceProcessingIO: OSType = 0x7670_696F  // 'vpio'
/// Converts between formats of linear PCM.
public let kAudioUnitSubType_AUConverter: OSType = 0x636F_6E76  // 'conv'
public let kAudioUnitSubType_MultiChannelMixer: OSType = 0x6D63_6D78  // 'mcmx'

public let kAudioUnitManufacturer_Apple: OSType = 0x6170_706C  // 'appl'

public let kAudioComponentFlag_Unsearchable: UInt32 = 1
public let kAudioComponentFlag_SandboxSafe: UInt32 = 2
public let kAudioComponentFlag_IsV3AudioUnit: UInt32 = 4
public let kAudioComponentFlag_RequiresAsyncInstantiation: UInt32 = 8
public let kAudioComponentFlag_CanLoadInProcess: UInt32 = 0x10

// MARK: Scopes

public let kAudioUnitScope_Global: AudioUnitScope = 0
public let kAudioUnitScope_Input: AudioUnitScope = 1
public let kAudioUnitScope_Output: AudioUnitScope = 2

// MARK: Properties

public let kAudioUnitProperty_ClassInfo: AudioUnitPropertyID = 0
public let kAudioUnitProperty_MakeConnection: AudioUnitPropertyID = 1
/// A scope's rate: a `Float64`.
public let kAudioUnitProperty_SampleRate: AudioUnitPropertyID = 2
public let kAudioUnitProperty_ParameterList: AudioUnitPropertyID = 3
public let kAudioUnitProperty_ParameterInfo: AudioUnitPropertyID = 4
public let kAudioUnitProperty_CPULoad: AudioUnitPropertyID = 6
/// A scope's audio: an `AudioStreamBasicDescription`.
public let kAudioUnitProperty_StreamFormat: AudioUnitPropertyID = 8
/// How many buses a scope has: a `UInt32`.
public let kAudioUnitProperty_ElementCount: AudioUnitPropertyID = 11
/// Seconds its output lags its input: a `Float64`.
public let kAudioUnitProperty_Latency: AudioUnitPropertyID = 12
public let kAudioUnitProperty_SupportedNumChannels: AudioUnitPropertyID = 13
/// The most frames a render may ask for: a `UInt32`.
public let kAudioUnitProperty_MaximumFramesPerSlice: AudioUnitPropertyID = 14
public let kAudioUnitProperty_AudioChannelLayout: AudioUnitPropertyID = 19
/// Seconds it sounds on after its input ends: a `Float64`.
public let kAudioUnitProperty_TailTime: AudioUnitPropertyID = 20
public let kAudioUnitProperty_BypassEffect: AudioUnitPropertyID = 21
/// What its last render failed with: an `OSStatus`.
public let kAudioUnitProperty_LastRenderError: AudioUnitPropertyID = 22
/// Where its input comes from: an `AURenderCallbackStruct`.
public let kAudioUnitProperty_SetRenderCallback: AudioUnitPropertyID = 23
public let kAudioUnitProperty_RenderQuality: AudioUnitPropertyID = 26
public let kAudioUnitProperty_InPlaceProcessing: AudioUnitPropertyID = 29
public let kAudioUnitProperty_OfflineRender: AudioUnitPropertyID = 37
/// Whether it gives buffers to a render that gives none: a `UInt32`.
public let kAudioUnitProperty_ShouldAllocateBuffer: AudioUnitPropertyID = 51
public let kAudioUnitProperty_IsInterAppConnected: AudioUnitPropertyID = 101

public let kAudioOutputUnitProperty_CurrentDevice: AudioUnitPropertyID = 2000
/// Whether an output unit is started: a `UInt32`, 1 or 0.
public let kAudioOutputUnitProperty_IsRunning: AudioUnitPropertyID = 2001
/// For each output channel, the input channel it is, or -1 for silence:
/// `Int32`s.
public let kAudioOutputUnitProperty_ChannelMap: AudioUnitPropertyID = 2002
public let kAudioOutputUnitProperty_EnableIO: AudioUnitPropertyID = 2003
public let kAudioOutputUnitProperty_StartTime: AudioUnitPropertyID = 2004
public let kAudioOutputUnitProperty_SetInputCallback: AudioUnitPropertyID = 2005
public let kAudioOutputUnitProperty_HasIO: AudioUnitPropertyID = 2006
public let kAudioOutputUnitProperty_StartTimestampsAtZero: AudioUnitPropertyID = 2007

// MARK: Parameters

/// How loud an output device unit plays, from 0 to 1, in the global scope.
public let kHALOutputParam_Volume: AudioUnitParameterID = 14

// MARK: Results

public let kAudioUnitErr_InvalidProperty: OSStatus = -10879
public let kAudioUnitErr_InvalidParameter: OSStatus = -10878
public let kAudioUnitErr_InvalidElement: OSStatus = -10877
public let kAudioUnitErr_NoConnection: OSStatus = -10876
public let kAudioUnitErr_FailedInitialization: OSStatus = -10875
public let kAudioUnitErr_TooManyFramesToProcess: OSStatus = -10874
public let kAudioUnitErr_InvalidFile: OSStatus = -10871
public let kAudioUnitErr_UnknownFileType: OSStatus = -10870
public let kAudioUnitErr_FileNotSpecified: OSStatus = -10869
public let kAudioUnitErr_FormatNotSupported: OSStatus = -10868
public let kAudioUnitErr_Uninitialized: OSStatus = -10867
public let kAudioUnitErr_InvalidScope: OSStatus = -10866
public let kAudioUnitErr_PropertyNotWritable: OSStatus = -10865
public let kAudioUnitErr_CannotDoInCurrentContext: OSStatus = -10863
public let kAudioUnitErr_InvalidPropertyValue: OSStatus = -10851
public let kAudioUnitErr_PropertyNotInUse: OSStatus = -10850
public let kAudioUnitErr_Initialized: OSStatus = -10849
public let kAudioUnitErr_InvalidOfflineRender: OSStatus = -10848
public let kAudioUnitErr_Unauthorized: OSStatus = -10847

public let kAudioComponentErr_InstanceInvalidated: OSStatus = -66749
public let kAudioComponentErr_DuplicateDescription: OSStatus = -66752
public let kAudioComponentErr_UnsupportedType: OSStatus = -66751
public let kAudioComponentErr_TooManyInstances: OSStatus = -66750
public let kAudioComponentErr_NotPermitted: OSStatus = -66748

/// A function there isn't: what a format converter says to being started.
public let unimpErr: OSStatus = -4
