// The types, properties, parameters and results of audio queues, as Apple
// names them.

/// An audio queue, as C code holds it.
public typealias AudioQueueRef = OpaquePointer

/// A queue's timeline, which says when its time has jumped.
public typealias AudioQueueTimelineRef = OpaquePointer

public typealias AudioQueuePropertyID = UInt32

public typealias AudioQueueParameterID = UInt32

public typealias AudioQueueParameterValue = Float32

/// Audio for a queue to play, or that it recorded, in memory the queue
/// gave: as many bytes as `mAudioDataByteSize` says, up to its capacity.
public struct AudioQueueBuffer {

    public let mAudioDataBytesCapacity: UInt32

    public let mAudioData: UnsafeMutableRawPointer

    public var mAudioDataByteSize: UInt32

    public var mUserData: UnsafeMutableRawPointer?

    public let mPacketDescriptionCapacity: UInt32

    public let mPacketDescriptions: UnsafeMutablePointer<AudioStreamPacketDescription>?

    public var mPacketDescriptionCount: UInt32

    init(capacity: UInt32, data: UnsafeMutableRawPointer, packetDescriptionCapacity: UInt32,
         packetDescriptions: UnsafeMutablePointer<AudioStreamPacketDescription>?) {
        self.mAudioDataBytesCapacity = capacity
        self.mAudioData = data
        self.mAudioDataByteSize = 0
        self.mUserData = nil
        self.mPacketDescriptionCapacity = packetDescriptionCapacity
        self.mPacketDescriptions = packetDescriptions
        self.mPacketDescriptionCount = 0
    }

    public init(
        mAudioDataBytesCapacity: UInt32, mAudioData: UnsafeMutableRawPointer, mAudioDataByteSize: UInt32,
        mUserData: UnsafeMutableRawPointer?, mPacketDescriptionCapacity: UInt32,
        mPacketDescriptions: UnsafeMutablePointer<AudioStreamPacketDescription>?, mPacketDescriptionCount: UInt32
    ) {
        self.mAudioDataBytesCapacity = mAudioDataBytesCapacity
        self.mAudioData = mAudioData
        self.mAudioDataByteSize = mAudioDataByteSize
        self.mUserData = mUserData
        self.mPacketDescriptionCapacity = mPacketDescriptionCapacity
        self.mPacketDescriptions = mPacketDescriptions
        self.mPacketDescriptionCount = mPacketDescriptionCount
    }
}

public typealias AudioQueueBufferRef = UnsafeMutablePointer<AudioQueueBuffer>

/// A parameter's value, to take effect with a buffer.
public struct AudioQueueParameterEvent: Hashable, Sendable {

    public var mID: AudioQueueParameterID

    public var mValue: AudioQueueParameterValue

    public init() {
        self.init(mID: 0, mValue: 0)
    }

    public init(mID: AudioQueueParameterID, mValue: AudioQueueParameterValue) {
        self.mID = mID
        self.mValue = mValue
    }
}

/// How loud a channel was: its mean power and its peak, from 0 to 1, or
/// in decibels.
public struct AudioQueueLevelMeterState: Hashable, Sendable {

    public var mAveragePower: Float32

    public var mPeakPower: Float32

    public init() {
        self.init(mAveragePower: 0, mPeakPower: 0)
    }

    public init(mAveragePower: Float32, mPeakPower: Float32) {
        self.mAveragePower = mAveragePower
        self.mPeakPower = mPeakPower
    }
}

/// Given back a buffer the queue has played, to fill and enqueue again.
/// Apple's is a C function; here, as for converters, a Swift one, which the
/// same functions and non-capturing closures convert to.
public typealias AudioQueueOutputCallback = @Sendable (
    _ inUserData: UnsafeMutableRawPointer?,
    _ inAQ: AudioQueueRef,
    _ inBuffer: AudioQueueBufferRef
) -> Void

/// Given a buffer the queue has recorded into: when its audio started, and
/// for coded audio, its packets.
public typealias AudioQueueInputCallback = @Sendable (
    _ inUserData: UnsafeMutableRawPointer?,
    _ inAQ: AudioQueueRef,
    _ inBuffer: AudioQueueBufferRef,
    _ inStartTime: UnsafePointer<AudioTimeStamp>,
    _ inNumberPacketDescriptions: UInt32,
    _ inPacketDescs: UnsafePointer<AudioStreamPacketDescription>?
) -> Void

public typealias AudioQueueOutputCallbackBlock = (_ inAQ: AudioQueueRef, _ inBuffer: AudioQueueBufferRef) -> Void

public typealias AudioQueueInputCallbackBlock = (
    _ inAQ: AudioQueueRef,
    _ inBuffer: AudioQueueBufferRef,
    _ inStartTime: UnsafePointer<AudioTimeStamp>,
    _ inNumberPacketDescriptions: UInt32,
    _ inPacketDescs: UnsafePointer<AudioStreamPacketDescription>?
) -> Void

/// Told that a queue's property changed.
public typealias AudioQueuePropertyListenerProc = @Sendable (
    _ inUserData: UnsafeMutableRawPointer?,
    _ inAQ: AudioQueueRef,
    _ inID: AudioQueuePropertyID
) -> Void

// MARK: Properties

/// Whether it's playing or recording: a `UInt32`, 1 or 0.
public let kAudioQueueProperty_IsRunning: AudioQueuePropertyID = 0x6171_726E  // 'aqrn'
/// The rate of the device it plays on: a `Float64`.
public let kAudioQueueDeviceProperty_SampleRate: AudioQueuePropertyID = 0x6171_7372  // 'aqsr'
/// The channels of the device it plays on: a `UInt32`.
public let kAudioQueueDeviceProperty_NumberChannels: AudioQueuePropertyID = 0x6171_6463  // 'aqdc'
/// The device it plays on, by its identifier: a `CFString`, nil for the
/// system's.
public let kAudioQueueProperty_CurrentDevice: AudioQueuePropertyID = 0x6171_6364  // 'aqcd'
/// What a decoder needs to know of coded audio: bytes.
public let kAudioQueueProperty_MagicCookie: AudioQueuePropertyID = 0x6171_6D63  // 'aqmc'
public let kAudioQueueProperty_MaximumOutputPacketSize: AudioQueuePropertyID = 0x786F_7073  // 'xops'
/// The audio it takes: an `AudioStreamBasicDescription`.
public let kAudioQueueProperty_StreamDescription: AudioQueuePropertyID = 0x6171_6674  // 'aqft'
public let kAudioQueueProperty_ChannelLayout: AudioQueuePropertyID = 0x6171_636C  // 'aqcl'
/// Whether it measures how loud it plays: a `UInt32`, 1 or 0.
public let kAudioQueueProperty_EnableLevelMetering: AudioQueuePropertyID = 0x6171_6D65  // 'aqme'
/// How loud each channel played last, from 0 to 1: `AudioQueueLevelMeterState`s.
public let kAudioQueueProperty_CurrentLevelMeter: AudioQueuePropertyID = 0x6171_6D76  // 'aqmv'
/// How loud each channel played last, in decibels.
public let kAudioQueueProperty_CurrentLevelMeterDB: AudioQueuePropertyID = 0x6171_6D64  // 'aqmd'
/// How many frames it decodes ahead: a `UInt32`.
public let kAudioQueueProperty_DecodeBufferSizeFrames: AudioQueuePropertyID = 0x6463_6266  // 'dcbf'
public let kAudioQueueProperty_ConverterError: AudioQueuePropertyID = 0x7163_7665  // 'qcve'
/// Whether `kAudioQueueParam_PlayRate` changes its speed and not its pitch:
/// a `UInt32`, 1 or 0.
public let kAudioQueueProperty_EnableTimePitch: AudioQueuePropertyID = 0x715F_7470  // 'q_tp'
public let kAudioQueueProperty_TimePitchAlgorithm: AudioQueuePropertyID = 0x7174_7061  // 'qtpa'
public let kAudioQueueProperty_TimePitchBypass: AudioQueuePropertyID = 0x7174_7062  // 'qtpb'

public let kAudioQueueTimePitchAlgorithm_Spectral: UInt32 = 0x7370_6563  // 'spec'
public let kAudioQueueTimePitchAlgorithm_TimeDomain: UInt32 = 0x7469_646F  // 'tido'
public let kAudioQueueTimePitchAlgorithm_Varispeed: UInt32 = 0x7673_7064  // 'vspd'

// MARK: Parameters

/// How loud it plays: 1 as given, 0 silent.
public let kAudioQueueParam_Volume: AudioQueueParameterID = 1
/// How fast it plays, with time-pitch on: from a half to twice.
public let kAudioQueueParam_PlayRate: AudioQueueParameterID = 2
/// Cents it shifts the pitch, with time-pitch on.
public let kAudioQueueParam_Pitch: AudioQueueParameterID = 3
/// Seconds a change of volume takes.
public let kAudioQueueParam_VolumeRampTime: AudioQueueParameterID = 4
/// Where it plays between the speakers: -1 left, 1 right.
public let kAudioQueueParam_Pan: AudioQueueParameterID = 13

// MARK: Results

public let kAudioQueueErr_InvalidBuffer: OSStatus = -66687
public let kAudioQueueErr_BufferEmpty: OSStatus = -66686
public let kAudioQueueErr_DisposalPending: OSStatus = -66685
public let kAudioQueueErr_InvalidProperty: OSStatus = -66684
public let kAudioQueueErr_InvalidPropertySize: OSStatus = -66683
public let kAudioQueueErr_InvalidParameter: OSStatus = -66682
public let kAudioQueueErr_CannotStart: OSStatus = -66681
public let kAudioQueueErr_InvalidDevice: OSStatus = -66680
public let kAudioQueueErr_BufferInQueue: OSStatus = -66679
public let kAudioQueueErr_InvalidRunState: OSStatus = -66678
public let kAudioQueueErr_InvalidQueueType: OSStatus = -66677
public let kAudioQueueErr_Permissions: OSStatus = -66676
public let kAudioQueueErr_InvalidPropertyValue: OSStatus = -66675
public let kAudioQueueErr_PrimeTimedOut: OSStatus = -66674
public let kAudioQueueErr_CodecNotFound: OSStatus = -66673
public let kAudioQueueErr_InvalidCodecAccess: OSStatus = -66672
public let kAudioQueueErr_QueueInvalidated: OSStatus = -66671
public let kAudioQueueErr_TooManyTaps: OSStatus = -66670
public let kAudioQueueErr_InvalidTapContext: OSStatus = -66669
public let kAudioQueueErr_RecordUnderrun: OSStatus = -66668
public let kAudioQueueErr_InvalidTapType: OSStatus = -66667
public let kAudioQueueErr_BufferEnqueuedTwice: OSStatus = -66666
public let kAudioQueueErr_CannotStartYet: OSStatus = -66665
public let kAudioQueueErr_EnqueueDuringReset: OSStatus = -66632
public let kAudioQueueErr_InvalidOfflineMode: OSStatus = -66626
