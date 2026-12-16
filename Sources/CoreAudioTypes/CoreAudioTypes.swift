// On Linux, `import CoreAudioTypes` resolves to this module: the structures
// and constants that describe audio, which CoreMedia's audio format
// descriptions carry and, on Apple's platforms, CoreAudio and AudioToolbox
// take. This target exists only on Linux; see the manifest.

public typealias AudioFormatID = UInt32

public typealias AudioFormatFlags = UInt32

public typealias AudioChannelLayoutTag = UInt32

public typealias AudioChannelLabel = UInt32

public typealias AudioSampleType = Float32

public typealias AudioUnitSampleType = Float32

/// The version of Apple's module this one matches.
public let COREAUDIOTYPES_VERSION: Int32 = 20_211_130

/// What a stream of audio is: its rate, its codec, and for linear PCM how
/// its samples are laid out. A field that doesn't apply is 0.
public struct AudioStreamBasicDescription: Hashable, Sendable {

    /// Frames a second.
    public var mSampleRate: Float64

    public var mFormatID: AudioFormatID

    public var mFormatFlags: AudioFormatFlags

    /// The bytes in a packet; 0 when packets vary.
    public var mBytesPerPacket: UInt32

    /// The frames in a packet: 1 for linear PCM, 1024 for AAC; 0 when
    /// packets vary.
    public var mFramesPerPacket: UInt32

    /// The bytes in a frame of every channel, for linear PCM; 0 otherwise.
    public var mBytesPerFrame: UInt32

    public var mChannelsPerFrame: UInt32

    /// The bits of each channel's sample, for linear PCM; 0 otherwise.
    public var mBitsPerChannel: UInt32

    public var mReserved: UInt32

    /// Every field 0.
    public init() {
        self.init(
            mSampleRate: 0, mFormatID: 0, mFormatFlags: 0, mBytesPerPacket: 0, mFramesPerPacket: 0, mBytesPerFrame: 0,
            mChannelsPerFrame: 0, mBitsPerChannel: 0, mReserved: 0
        )
    }

    public init(
        mSampleRate: Float64,
        mFormatID: AudioFormatID,
        mFormatFlags: AudioFormatFlags,
        mBytesPerPacket: UInt32,
        mFramesPerPacket: UInt32,
        mBytesPerFrame: UInt32,
        mChannelsPerFrame: UInt32,
        mBitsPerChannel: UInt32,
        mReserved: UInt32
    ) {
        self.mSampleRate = mSampleRate
        self.mFormatID = mFormatID
        self.mFormatFlags = mFormatFlags
        self.mBytesPerPacket = mBytesPerPacket
        self.mFramesPerPacket = mFramesPerPacket
        self.mBytesPerFrame = mBytesPerFrame
        self.mChannelsPerFrame = mChannelsPerFrame
        self.mBitsPerChannel = mBitsPerChannel
        self.mReserved = mReserved
    }
}

/// Where a packet of audio whose packets vary is, in the bytes of a
/// buffer, and how many frames it holds.
public struct AudioStreamPacketDescription: Hashable, Sendable {

    public var mStartOffset: Int64

    /// The frames in this packet, when the format's packets vary in
    /// frames; 0 otherwise.
    public var mVariableFramesInPacket: UInt32

    public var mDataByteSize: UInt32

    public init() {
        self.init(mStartOffset: 0, mVariableFramesInPacket: 0, mDataByteSize: 0)
    }

    public init(mStartOffset: Int64, mVariableFramesInPacket: UInt32, mDataByteSize: UInt32) {
        self.mStartOffset = mStartOffset
        self.mVariableFramesInPacket = mVariableFramesInPacket
        self.mDataByteSize = mDataByteSize
    }
}

/// A range of values, such as the rates an encoder takes: its ends the
/// same for a single one.
public struct AudioValueRange: Hashable, Sendable {

    public var mMinimum: Float64

    public var mMaximum: Float64

    public init() {
        self.init(mMinimum: 0, mMaximum: 0)
    }

    public init(mMinimum: Float64, mMaximum: Float64) {
        self.mMinimum = mMinimum
        self.mMaximum = mMaximum
    }
}

/// Values to translate, and where their translations go.
public struct AudioValueTranslation {

    public var mInputData: UnsafeMutableRawPointer

    public var mInputDataSize: UInt32

    public var mOutputData: UnsafeMutableRawPointer

    public var mOutputDataSize: UInt32

    public init(mInputData: UnsafeMutableRawPointer, mInputDataSize: UInt32, mOutputData: UnsafeMutableRawPointer, mOutputDataSize: UInt32) {
        self.mInputData = mInputData
        self.mInputDataSize = mInputDataSize
        self.mOutputData = mOutputData
        self.mOutputDataSize = mOutputDataSize
    }
}

/// One of the formats a stream can be decoded as, and its channels' layout:
/// HE-AAC is also AAC at half the rate.
public struct AudioFormatListItem: Hashable, Sendable {

    public var mASBD: AudioStreamBasicDescription

    public var mChannelLayoutTag: AudioChannelLayoutTag

    /// C's structure ends at a multiple of eight bytes.
    private var padding: UInt32 = 0

    public init() {
        self.init(mASBD: AudioStreamBasicDescription(), mChannelLayoutTag: 0)
    }

    public init(mASBD: AudioStreamBasicDescription, mChannelLayoutTag: AudioChannelLayoutTag) {
        self.mASBD = mASBD
        self.mChannelLayoutTag = mChannelLayoutTag
    }
}

/// MPEG-4's numbers for its audio codecs, `mFormatFlags` in AAC's
/// descriptions.
public enum MPEG4ObjectID: Int, Sendable {
    case aac_Main = 1
    case AAC_LC = 2
    case AAC_SSR = 3
    case AAC_LTP = 4
    case AAC_SBR = 5
    case aac_Scalable = 6
    case twinVQ = 7
    case CELP = 8
    case HVXC = 9
}

/// The speakers a layout's channels are for, as bits.
public struct AudioChannelBitmap: OptionSet, Hashable, Sendable {

    public var rawValue: UInt32

    public init(rawValue: UInt32) {
        self.rawValue = rawValue
    }

    public static let bit_Left = AudioChannelBitmap(rawValue: 1 << 0)
    public static let bit_Right = AudioChannelBitmap(rawValue: 1 << 1)
    public static let bit_Center = AudioChannelBitmap(rawValue: 1 << 2)
    public static let bit_LFEScreen = AudioChannelBitmap(rawValue: 1 << 3)
    public static let bit_LeftSurround = AudioChannelBitmap(rawValue: 1 << 4)
    public static let bit_RightSurround = AudioChannelBitmap(rawValue: 1 << 5)
    public static let bit_LeftCenter = AudioChannelBitmap(rawValue: 1 << 6)
    public static let bit_RightCenter = AudioChannelBitmap(rawValue: 1 << 7)
    public static let bit_CenterSurround = AudioChannelBitmap(rawValue: 1 << 8)
    public static let bit_LeftSurroundDirect = AudioChannelBitmap(rawValue: 1 << 9)
    public static let bit_RightSurroundDirect = AudioChannelBitmap(rawValue: 1 << 10)
    public static let bit_TopCenterSurround = AudioChannelBitmap(rawValue: 1 << 11)
    public static let bit_VerticalHeightLeft = AudioChannelBitmap(rawValue: 1 << 12)
    public static let bit_VerticalHeightCenter = AudioChannelBitmap(rawValue: 1 << 13)
    public static let bit_VerticalHeightRight = AudioChannelBitmap(rawValue: 1 << 14)
    public static let bit_TopBackLeft = AudioChannelBitmap(rawValue: 1 << 15)
    public static let bit_TopBackCenter = AudioChannelBitmap(rawValue: 1 << 16)
    public static let bit_TopBackRight = AudioChannelBitmap(rawValue: 1 << 17)
    public static let bit_LeftTopFront = AudioChannelBitmap(rawValue: 1 << 12)
    public static let bit_CenterTopFront = AudioChannelBitmap(rawValue: 1 << 13)
    public static let bit_RightTopFront = AudioChannelBitmap(rawValue: 1 << 14)
    public static let bit_LeftTopMiddle = AudioChannelBitmap(rawValue: 1 << 21)
    public static let bit_CenterTopMiddle = AudioChannelBitmap(rawValue: 1 << 11)
    public static let bit_RightTopMiddle = AudioChannelBitmap(rawValue: 1 << 23)
    public static let bit_LeftTopRear = AudioChannelBitmap(rawValue: 1 << 24)
    public static let bit_CenterTopRear = AudioChannelBitmap(rawValue: 1 << 25)
    public static let bit_RightTopRear = AudioChannelBitmap(rawValue: 1 << 26)
}

/// How a channel's coordinates are measured: along three axes, or as angles
/// and a distance; and whether lengths are in metres.
public struct AudioChannelFlags: OptionSet, Hashable, Sendable {

    public var rawValue: UInt32

    public init(rawValue: UInt32) {
        self.rawValue = rawValue
    }

    public static let rectangularCoordinates = AudioChannelFlags(rawValue: 1 << 0)

    public static let sphericalCoordinates = AudioChannelFlags(rawValue: 1 << 1)

    public static let meters = AudioChannelFlags(rawValue: 1 << 2)
}

/// Which of a channel's three coordinates is which.
public enum AudioChannelCoordinateIndex: UInt32, Sendable {
    case coordinates_LeftRight = 0
    case coordinates_BackFront = 1
    case coordinates_DownUp = 2

    public static var coordinates_Azimuth: AudioChannelCoordinateIndex { .coordinates_LeftRight }

    public static var coordinates_Elevation: AudioChannelCoordinateIndex { .coordinates_BackFront }

    public static var coordinates_Distance: AudioChannelCoordinateIndex { .coordinates_DownUp }
}

/// One channel of a layout that describes its channels one by one.
public struct AudioChannelDescription: Hashable, Sendable {

    public var mChannelLabel: AudioChannelLabel

    public var mChannelFlags: AudioChannelFlags

    public var mCoordinates: (Float32, Float32, Float32)

    public init() {
        self.init(mChannelLabel: 0, mChannelFlags: [], mCoordinates: (0, 0, 0))
    }

    public init(mChannelLabel: AudioChannelLabel, mChannelFlags: AudioChannelFlags, mCoordinates: (Float32, Float32, Float32)) {
        self.mChannelLabel = mChannelLabel
        self.mChannelFlags = mChannelFlags
        self.mCoordinates = mCoordinates
    }

    public static func == (lhs: AudioChannelDescription, rhs: AudioChannelDescription) -> Bool {
        lhs.mChannelLabel == rhs.mChannelLabel && lhs.mChannelFlags == rhs.mChannelFlags
            && lhs.mCoordinates == rhs.mCoordinates
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(mChannelLabel)
        hasher.combine(mChannelFlags)
    }
}

/// The speakers a stream's channels are for: by a tag, by a bitmap, or one
/// by one. Like C's, it is followed in memory by the rest of its
/// descriptions when it has more than one.
public struct AudioChannelLayout: Sendable {

    public var mChannelLayoutTag: AudioChannelLayoutTag

    public var mChannelBitmap: AudioChannelBitmap

    public var mNumberChannelDescriptions: UInt32

    public var mChannelDescriptions: AudioChannelDescription

    public init() {
        self.init(mChannelLayoutTag: 0, mChannelBitmap: [], mNumberChannelDescriptions: 0, mChannelDescriptions: AudioChannelDescription())
    }

    public init(
        mChannelLayoutTag: AudioChannelLayoutTag,
        mChannelBitmap: AudioChannelBitmap,
        mNumberChannelDescriptions: UInt32,
        mChannelDescriptions: AudioChannelDescription
    ) {
        self.mChannelLayoutTag = mChannelLayoutTag
        self.mChannelBitmap = mChannelBitmap
        self.mNumberChannelDescriptions = mNumberChannelDescriptions
        self.mChannelDescriptions = mChannelDescriptions
    }
}

// MARK: - Formats

public let kAudioFormatLinearPCM: AudioFormatID = 0x6C70_636D  // 'lpcm'
public let kAudioFormatMPEG4AAC: AudioFormatID = 0x6161_6320  // 'aac '
public let kAudioFormatMPEG4AAC_HE: AudioFormatID = 0x6161_6368  // 'aach'
public let kAudioFormatMPEG4AAC_HE_V2: AudioFormatID = 0x6161_6370  // 'aacp'
public let kAudioFormatAppleLossless: AudioFormatID = 0x616C_6163  // 'alac'
public let kAudioFormatOpus: AudioFormatID = 0x6F70_7573  // 'opus'
public let kAudioFormatFLAC: AudioFormatID = 0x666C_6163  // 'flac'
public let kAudioFormatAC3: AudioFormatID = 0x6163_2D33  // 'ac-3'
public let kAudioFormatEnhancedAC3: AudioFormatID = 0x6563_2D33  // 'ec-3'
public let kAudioFormatMPEGLayer3: AudioFormatID = 0x2E6D_7033  // '.mp3'
public let kAudioFormatMPEGLayer2: AudioFormatID = 0x2E6D_7032  // '.mp2'
public let kAudioFormatULaw: AudioFormatID = 0x756C_6177  // 'ulaw'
public let kAudioFormatALaw: AudioFormatID = 0x616C_6177  // 'alaw'
public let kAudioFormat60958AC3: AudioFormatID = 0x6361_6333  // 'cac3'
public let kAudioFormatAES3: AudioFormatID = 0x6165_7333  // 'aes3'
public let kAudioFormatAMR: AudioFormatID = 0x7361_6D72  // 'samr'
public let kAudioFormatAMR_WB: AudioFormatID = 0x7361_7762  // 'sawb'
public let kAudioFormatAPAC: AudioFormatID = 0x6170_6163  // 'apac'
public let kAudioFormatAppleIMA4: AudioFormatID = 0x696D_6134  // 'ima4'
public let kAudioFormatAudible: AudioFormatID = 0x4155_4442  // 'AUDB'
public let kAudioFormatDVIIntelIMA: AudioFormatID = 0x6D73_0011  // "ms" and WAVE's number for it
public let kAudioFormatMACE3: AudioFormatID = 0x4D41_4333  // 'MAC3'
public let kAudioFormatMACE6: AudioFormatID = 0x4D41_4336  // 'MAC6'
public let kAudioFormatMIDIStream: AudioFormatID = 0x6D69_6469  // 'midi'
public let kAudioFormatMPEG4AAC_ELD: AudioFormatID = 0x6161_6365  // 'aace'
public let kAudioFormatMPEG4AAC_ELD_SBR: AudioFormatID = 0x6161_6366  // 'aacf'
public let kAudioFormatMPEG4AAC_ELD_V2: AudioFormatID = 0x6161_6367  // 'aacg'
public let kAudioFormatMPEG4AAC_LD: AudioFormatID = 0x6161_636C  // 'aacl'
public let kAudioFormatMPEG4AAC_Spatial: AudioFormatID = 0x6161_6373  // 'aacs'
public let kAudioFormatMPEG4CELP: AudioFormatID = 0x6365_6C70  // 'celp'
public let kAudioFormatMPEG4HVXC: AudioFormatID = 0x6876_7863  // 'hvxc'
public let kAudioFormatMPEG4TwinVQ: AudioFormatID = 0x7477_7671  // 'twvq'
public let kAudioFormatMPEGD_USAC: AudioFormatID = 0x7573_6163  // 'usac'
public let kAudioFormatMPEGLayer1: AudioFormatID = 0x2E6D_7031  // '.mp1'
public let kAudioFormatMicrosoftGSM: AudioFormatID = 0x6D73_0031  // "ms" and WAVE's number for it
public let kAudioFormatParameterValueStream: AudioFormatID = 0x6170_7673  // 'apvs'
public let kAudioFormatQDesign: AudioFormatID = 0x5144_4D43  // 'QDMC'
public let kAudioFormatQDesign2: AudioFormatID = 0x5144_4D32  // 'QDM2'
public let kAudioFormatQUALCOMM: AudioFormatID = 0x5163_6C70  // 'Qclp'
public let kAudioFormatTimeCode: AudioFormatID = 0x7469_6D65  // 'time'
public let kAudioFormatiLBC: AudioFormatID = 0x696C_6263  // 'ilbc'

// MARK: - Format flags

public let kAudioFormatFlagIsFloat: AudioFormatFlags = 1 << 0
public let kAudioFormatFlagIsBigEndian: AudioFormatFlags = 1 << 1
public let kAudioFormatFlagIsSignedInteger: AudioFormatFlags = 1 << 2
public let kAudioFormatFlagIsPacked: AudioFormatFlags = 1 << 3
public let kAudioFormatFlagIsAlignedHigh: AudioFormatFlags = 1 << 4
public let kAudioFormatFlagIsNonInterleaved: AudioFormatFlags = 1 << 5
public let kAudioFormatFlagIsNonMixable: AudioFormatFlags = 1 << 6
public let kAudioFormatFlagsAreAllClear: AudioFormatFlags = 0x8000_0000

/// The flags of this machine's byte order: little-endian, so none.
public let kAudioFormatFlagsNativeEndian: AudioFormatFlags = 0

/// Packed floats in this machine's byte order.
public let kAudioFormatFlagsNativeFloatPacked: AudioFormatFlags =
    kAudioFormatFlagIsFloat | kAudioFormatFlagsNativeEndian | kAudioFormatFlagIsPacked

/// What an app's samples are in when nothing says otherwise: packed floats.
public let kAudioFormatFlagsCanonical: AudioFormatFlags = kAudioFormatFlagsNativeFloatPacked

/// What an audio unit's are: the same, each channel in a buffer of its own.
public let kAudioFormatFlagsAudioUnitCanonical: AudioFormatFlags =
    kAudioFormatFlagsNativeFloatPacked | kAudioFormatFlagIsNonInterleaved

public let kLinearPCMFormatFlagIsFloat = kAudioFormatFlagIsFloat
public let kLinearPCMFormatFlagIsBigEndian = kAudioFormatFlagIsBigEndian
public let kLinearPCMFormatFlagIsSignedInteger = kAudioFormatFlagIsSignedInteger
public let kLinearPCMFormatFlagIsPacked = kAudioFormatFlagIsPacked
public let kLinearPCMFormatFlagIsAlignedHigh = kAudioFormatFlagIsAlignedHigh
public let kLinearPCMFormatFlagIsNonInterleaved = kAudioFormatFlagIsNonInterleaved
public let kLinearPCMFormatFlagIsNonMixable = kAudioFormatFlagIsNonMixable
public let kLinearPCMFormatFlagsAreAllClear = kAudioFormatFlagsAreAllClear

/// Where a fixed-point sample's count of fraction bits is in its flags.
public let kLinearPCMFormatFlagsSampleFractionShift: AudioFormatFlags = 7
public let kLinearPCMFormatFlagsSampleFractionMask: AudioFormatFlags = 0x3F << kLinearPCMFormatFlagsSampleFractionShift

/// How many bits the samples that Apple Lossless packed had.
public let kAppleLosslessFormatFlag_16BitSourceData: AudioFormatFlags = 1
public let kAppleLosslessFormatFlag_20BitSourceData: AudioFormatFlags = 2
public let kAppleLosslessFormatFlag_24BitSourceData: AudioFormatFlags = 3
public let kAppleLosslessFormatFlag_32BitSourceData: AudioFormatFlags = 4

/// A rate that says any will do, where a format is asked for.
public let kAudioStreamAnyRate: Float64 = 0

// MARK: - Channel layouts

public let kAudioChannelLayoutTag_UseChannelDescriptions: AudioChannelLayoutTag = 0
public let kAudioChannelLayoutTag_UseChannelBitmap: AudioChannelLayoutTag = 1 << 16
public let kAudioChannelLayoutTag_Mono: AudioChannelLayoutTag = (100 << 16) | 1
public let kAudioChannelLayoutTag_Stereo: AudioChannelLayoutTag = (101 << 16) | 2
public let kAudioChannelLayoutTag_MPEG_3_0_B: AudioChannelLayoutTag = (114 << 16) | 3
public let kAudioChannelLayoutTag_MPEG_4_0_B: AudioChannelLayoutTag = (116 << 16) | 4
public let kAudioChannelLayoutTag_MPEG_5_0_D: AudioChannelLayoutTag = (120 << 16) | 5
public let kAudioChannelLayoutTag_MPEG_5_1_A: AudioChannelLayoutTag = (121 << 16) | 6
public let kAudioChannelLayoutTag_MPEG_5_1_D: AudioChannelLayoutTag = (124 << 16) | 6
public let kAudioChannelLayoutTag_MPEG_7_1_B: AudioChannelLayoutTag = (127 << 16) | 8
public let kAudioChannelLayoutTag_MPEG_7_1_C: AudioChannelLayoutTag = (128 << 16) | 8
public let kAudioChannelLayoutTag_DiscreteInOrder: AudioChannelLayoutTag = 147 << 16
public let kAudioChannelLayoutTag_AAC_3_0 = kAudioChannelLayoutTag_MPEG_3_0_B
public let kAudioChannelLayoutTag_AAC_4_0 = kAudioChannelLayoutTag_MPEG_4_0_B
public let kAudioChannelLayoutTag_AAC_5_0 = kAudioChannelLayoutTag_MPEG_5_0_D
public let kAudioChannelLayoutTag_AAC_5_1 = kAudioChannelLayoutTag_MPEG_5_1_D
public let kAudioChannelLayoutTag_AAC_7_1 = kAudioChannelLayoutTag_MPEG_7_1_B

/// The channels a layout tag says it has, in its low 16 bits.
public func AudioChannelLayoutTag_GetNumberOfChannels(_ inLayoutTag: AudioChannelLayoutTag) -> UInt32 {
    inLayoutTag & 0xFFFF
}

/// A codec there is on the system.
public struct AudioClassDescription: Sendable {

    public var mType: UInt32

    public var mSubType: UInt32

    public var mManufacturer: UInt32

    public init() {
        self.init(mType: 0, mSubType: 0, mManufacturer: 0)
    }

    public init(mType: UInt32, mSubType: UInt32, mManufacturer: UInt32) {
        self.mType = mType
        self.mSubType = mSubType
        self.mManufacturer = mManufacturer
    }
}

/// What a packet of audio needs decoded before it: whether it can be
/// decoded alone, and how many packets to decode from such a one first.
public struct AudioStreamPacketDependencyDescription: Hashable, Sendable {

    public var mIsIndependentlyDecodable: UInt32

    public var mPreRollCount: UInt32

    public var mFlags: UInt32

    public var mReserved: UInt32

    public init() {
        self.init(mIsIndependentlyDecodable: 0, mPreRollCount: 0, mFlags: 0, mReserved: 0)
    }

    public init(mIsIndependentlyDecodable: UInt32, mPreRollCount: UInt32, mFlags: UInt32, mReserved: UInt32) {
        self.mIsIndependentlyDecodable = mIsIndependentlyDecodable
        self.mPreRollCount = mPreRollCount
        self.mFlags = mFlags
        self.mReserved = mReserved
    }
}
