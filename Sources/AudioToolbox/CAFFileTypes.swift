// The types of Apple's CAFFile.h, laid out as they are there.

import CoreAudioTypes
import Foundation

public struct CAFFileHeader: @unchecked Sendable {

    public var mFileType: UInt32

    public var mFileVersion: UInt16

    public var mFileFlags: UInt16

    public init() {
        mFileType = 0
        mFileVersion = 0
        mFileFlags = 0
    }

    public init(
        mFileType: UInt32,
        mFileVersion: UInt16,
        mFileFlags: UInt16
    ) {
        self.mFileType = mFileType
        self.mFileVersion = mFileVersion
        self.mFileFlags = mFileFlags
    }
}

public struct CAFChunkHeader: @unchecked Sendable {

    public var mChunkType: UInt32

    private var mChunkSizeWords: CAFPacked<Int64>

    public var mChunkSize: Int64 {
        get { mChunkSizeWords.value }
        set { mChunkSizeWords.value = newValue }
    }

    public init() {
        mChunkType = 0
        mChunkSizeWords = CAFPacked(0)
    }

    public init(
        mChunkType: UInt32,
        mChunkSize: Int64
    ) {
        self.mChunkType = mChunkType
        self.mChunkSizeWords = CAFPacked(mChunkSize)
    }
}

public struct CAF_UUID_ChunkHeader: @unchecked Sendable {

    public var mHeader: CAFChunkHeader

    public var mUUID: (UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8)

    public init() {
        mHeader = CAFChunkHeader()
        mUUID = (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)
    }

    public init(
        mHeader: CAFChunkHeader,
        mUUID: (UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8)
    ) {
        self.mHeader = mHeader
        self.mUUID = mUUID
    }
}

public struct CAFFormatFlags: OptionSet, Hashable, Sendable {

    public var rawValue: UInt32

    public init(rawValue: UInt32) {
        self.rawValue = rawValue
    }

    public static var linearPCMFormatFlagIsFloat: CAFFormatFlags { CAFFormatFlags(rawValue: 1) }
    public static var linearPCMFormatFlagIsLittleEndian: CAFFormatFlags { CAFFormatFlags(rawValue: 2) }
}

public struct CAFAudioDescription: @unchecked Sendable {

    public var mSampleRate: Float64

    public var mFormatID: UInt32

    public var mFormatFlags: CAFFormatFlags

    public var mBytesPerPacket: UInt32

    public var mFramesPerPacket: UInt32

    public var mChannelsPerFrame: UInt32

    public var mBitsPerChannel: UInt32

    public init() {
        mSampleRate = 0
        mFormatID = 0
        mFormatFlags = CAFFormatFlags()
        mBytesPerPacket = 0
        mFramesPerPacket = 0
        mChannelsPerFrame = 0
        mBitsPerChannel = 0
    }

    public init(
        mSampleRate: Float64,
        mFormatID: UInt32,
        mFormatFlags: CAFFormatFlags,
        mBytesPerPacket: UInt32,
        mFramesPerPacket: UInt32,
        mChannelsPerFrame: UInt32,
        mBitsPerChannel: UInt32
    ) {
        self.mSampleRate = mSampleRate
        self.mFormatID = mFormatID
        self.mFormatFlags = mFormatFlags
        self.mBytesPerPacket = mBytesPerPacket
        self.mFramesPerPacket = mFramesPerPacket
        self.mChannelsPerFrame = mChannelsPerFrame
        self.mBitsPerChannel = mBitsPerChannel
    }
}

public struct CAFAudioFormatListItem: @unchecked Sendable {

    public var mFormat: CAFAudioDescription

    public var mChannelLayoutTag: UInt32

    public init() {
        mFormat = CAFAudioDescription()
        mChannelLayoutTag = 0
    }

    public init(
        mFormat: CAFAudioDescription,
        mChannelLayoutTag: UInt32
    ) {
        self.mFormat = mFormat
        self.mChannelLayoutTag = mChannelLayoutTag
    }
}

public struct CAFPacketTableHeader: @unchecked Sendable {

    public var mNumberPackets: Int64

    public var mNumberValidFrames: Int64

    public var mPrimingFrames: Int32

    public var mRemainderFrames: Int32

    public var mPacketDescriptions: UInt8

    public init() {
        mNumberPackets = 0
        mNumberValidFrames = 0
        mPrimingFrames = 0
        mRemainderFrames = 0
        mPacketDescriptions = 0
    }

    public init(
        mNumberPackets: Int64,
        mNumberValidFrames: Int64,
        mPrimingFrames: Int32,
        mRemainderFrames: Int32,
        mPacketDescriptions: UInt8
    ) {
        self.mNumberPackets = mNumberPackets
        self.mNumberValidFrames = mNumberValidFrames
        self.mPrimingFrames = mPrimingFrames
        self.mRemainderFrames = mRemainderFrames
        self.mPacketDescriptions = mPacketDescriptions
    }
}

public struct CAFDataChunk: @unchecked Sendable {

    public var mEditCount: UInt32

    public var mData: UInt8

    public init() {
        mEditCount = 0
        mData = 0
    }

    public init(
        mEditCount: UInt32,
        mData: UInt8
    ) {
        self.mEditCount = mEditCount
        self.mData = mData
    }
}

public struct CAF_SMPTE_Time: @unchecked Sendable {

    public var mHours: Int8

    public var mMinutes: Int8

    public var mSeconds: Int8

    public var mFrames: Int8

    public var mSubFrameSampleOffset: UInt32

    public init() {
        mHours = 0
        mMinutes = 0
        mSeconds = 0
        mFrames = 0
        mSubFrameSampleOffset = 0
    }

    public init(
        mHours: Int8,
        mMinutes: Int8,
        mSeconds: Int8,
        mFrames: Int8,
        mSubFrameSampleOffset: UInt32
    ) {
        self.mHours = mHours
        self.mMinutes = mMinutes
        self.mSeconds = mSeconds
        self.mFrames = mFrames
        self.mSubFrameSampleOffset = mSubFrameSampleOffset
    }
}

public struct CAFMarker: @unchecked Sendable {

    public var mType: UInt32

    private var mFramePositionWords: CAFPacked<Float64>

    public var mFramePosition: Float64 {
        get { mFramePositionWords.value }
        set { mFramePositionWords.value = newValue }
    }

    public var mMarkerID: UInt32

    public var mSMPTETime: CAF_SMPTE_Time

    public var mChannel: UInt32

    public init() {
        mType = 0
        mFramePositionWords = CAFPacked(0)
        mMarkerID = 0
        mSMPTETime = CAF_SMPTE_Time()
        mChannel = 0
    }

    public init(
        mType: UInt32,
        mFramePosition: Float64,
        mMarkerID: UInt32,
        mSMPTETime: CAF_SMPTE_Time,
        mChannel: UInt32
    ) {
        self.mType = mType
        self.mFramePositionWords = CAFPacked(mFramePosition)
        self.mMarkerID = mMarkerID
        self.mSMPTETime = mSMPTETime
        self.mChannel = mChannel
    }
}

public struct CAFMarkerChunk: @unchecked Sendable {

    public var mSMPTE_TimeType: UInt32

    public var mNumberMarkers: UInt32

    public var mMarkers: CAFMarker

    public init() {
        mSMPTE_TimeType = 0
        mNumberMarkers = 0
        mMarkers = CAFMarker()
    }

    public init(
        mSMPTE_TimeType: UInt32,
        mNumberMarkers: UInt32,
        mMarkers: CAFMarker
    ) {
        self.mSMPTE_TimeType = mSMPTE_TimeType
        self.mNumberMarkers = mNumberMarkers
        self.mMarkers = mMarkers
    }
}

public struct CAFRegionFlags: OptionSet, Hashable, Sendable {

    public var rawValue: UInt32

    public init(rawValue: UInt32) {
        self.rawValue = rawValue
    }

    public static var loopEnable: CAFRegionFlags { CAFRegionFlags(rawValue: 1) }
    public static var playForward: CAFRegionFlags { CAFRegionFlags(rawValue: 2) }
    public static var playBackward: CAFRegionFlags { CAFRegionFlags(rawValue: 4) }
}

public struct CAFRegion: @unchecked Sendable {

    public var mRegionID: UInt32

    public var mFlags: CAFRegionFlags

    public var mNumberMarkers: UInt32

    public var mMarkers: CAFMarker

    public init() {
        mRegionID = 0
        mFlags = CAFRegionFlags()
        mNumberMarkers = 0
        mMarkers = CAFMarker()
    }

    public init(
        mRegionID: UInt32,
        mFlags: CAFRegionFlags,
        mNumberMarkers: UInt32,
        mMarkers: CAFMarker
    ) {
        self.mRegionID = mRegionID
        self.mFlags = mFlags
        self.mNumberMarkers = mNumberMarkers
        self.mMarkers = mMarkers
    }
}

public struct CAFRegionChunk: @unchecked Sendable {

    public var mSMPTE_TimeType: UInt32

    public var mNumberRegions: UInt32

    public var mRegions: CAFRegion

    public init() {
        mSMPTE_TimeType = 0
        mNumberRegions = 0
        mRegions = CAFRegion()
    }

    public init(
        mSMPTE_TimeType: UInt32,
        mNumberRegions: UInt32,
        mRegions: CAFRegion
    ) {
        self.mSMPTE_TimeType = mSMPTE_TimeType
        self.mNumberRegions = mNumberRegions
        self.mRegions = mRegions
    }
}

public struct CAFInstrumentChunk: @unchecked Sendable {

    public var mBaseNote: Float32

    public var mMIDILowNote: UInt8

    public var mMIDIHighNote: UInt8

    public var mMIDILowVelocity: UInt8

    public var mMIDIHighVelocity: UInt8

    public var mdBGain: Float32

    public var mStartRegionID: UInt32

    public var mSustainRegionID: UInt32

    public var mReleaseRegionID: UInt32

    public var mInstrumentID: UInt32

    public init() {
        mBaseNote = 0
        mMIDILowNote = 0
        mMIDIHighNote = 0
        mMIDILowVelocity = 0
        mMIDIHighVelocity = 0
        mdBGain = 0
        mStartRegionID = 0
        mSustainRegionID = 0
        mReleaseRegionID = 0
        mInstrumentID = 0
    }

    public init(
        mBaseNote: Float32,
        mMIDILowNote: UInt8,
        mMIDIHighNote: UInt8,
        mMIDILowVelocity: UInt8,
        mMIDIHighVelocity: UInt8,
        mdBGain: Float32,
        mStartRegionID: UInt32,
        mSustainRegionID: UInt32,
        mReleaseRegionID: UInt32,
        mInstrumentID: UInt32
    ) {
        self.mBaseNote = mBaseNote
        self.mMIDILowNote = mMIDILowNote
        self.mMIDIHighNote = mMIDIHighNote
        self.mMIDILowVelocity = mMIDILowVelocity
        self.mMIDIHighVelocity = mMIDIHighVelocity
        self.mdBGain = mdBGain
        self.mStartRegionID = mStartRegionID
        self.mSustainRegionID = mSustainRegionID
        self.mReleaseRegionID = mReleaseRegionID
        self.mInstrumentID = mInstrumentID
    }
}

public struct CAFStringID: @unchecked Sendable {

    public var mStringID: UInt32

    private var mStringStartByteOffsetWords: CAFPacked<Int64>

    public var mStringStartByteOffset: Int64 {
        get { mStringStartByteOffsetWords.value }
        set { mStringStartByteOffsetWords.value = newValue }
    }

    public init() {
        mStringID = 0
        mStringStartByteOffsetWords = CAFPacked(0)
    }

    public init(
        mStringID: UInt32,
        mStringStartByteOffset: Int64
    ) {
        self.mStringID = mStringID
        self.mStringStartByteOffsetWords = CAFPacked(mStringStartByteOffset)
    }
}

public struct CAFStrings: @unchecked Sendable {

    public var mNumEntries: UInt32

    public var mStringsIDs: CAFStringID

    public init() {
        mNumEntries = 0
        mStringsIDs = CAFStringID()
    }

    public init(
        mNumEntries: UInt32,
        mStringsIDs: CAFStringID
    ) {
        self.mNumEntries = mNumEntries
        self.mStringsIDs = mStringsIDs
    }
}

public struct CAFInfoStrings: @unchecked Sendable {

    public var mNumEntries: UInt32

    public init() {
        mNumEntries = 0
    }

    public init(
        mNumEntries: UInt32
    ) {
        self.mNumEntries = mNumEntries
    }
}

public struct CAFPositionPeak: @unchecked Sendable {

    public var mValue: Float32

    private var mFrameNumberWords: CAFPacked<UInt64>

    public var mFrameNumber: UInt64 {
        get { mFrameNumberWords.value }
        set { mFrameNumberWords.value = newValue }
    }

    public init() {
        mValue = 0
        mFrameNumberWords = CAFPacked(0)
    }

    public init(
        mValue: Float32,
        mFrameNumber: UInt64
    ) {
        self.mValue = mValue
        self.mFrameNumberWords = CAFPacked(mFrameNumber)
    }
}

public struct CAFPeakChunk: @unchecked Sendable {

    public var mEditCount: UInt32

    public var mPeaks: CAFPositionPeak

    public init() {
        mEditCount = 0
        mPeaks = CAFPositionPeak()
    }

    public init(
        mEditCount: UInt32,
        mPeaks: CAFPositionPeak
    ) {
        self.mEditCount = mEditCount
        self.mPeaks = mPeaks
    }
}

public struct CAFOverviewSample: @unchecked Sendable {

    public var mMinValue: Int16

    public var mMaxValue: Int16

    public init() {
        mMinValue = 0
        mMaxValue = 0
    }

    public init(
        mMinValue: Int16,
        mMaxValue: Int16
    ) {
        self.mMinValue = mMinValue
        self.mMaxValue = mMaxValue
    }
}

public struct CAFOverviewChunk: @unchecked Sendable {

    public var mEditCount: UInt32

    public var mNumFramesPerOVWSample: UInt32

    public var mData: CAFOverviewSample

    public init() {
        mEditCount = 0
        mNumFramesPerOVWSample = 0
        mData = CAFOverviewSample()
    }

    public init(
        mEditCount: UInt32,
        mNumFramesPerOVWSample: UInt32,
        mData: CAFOverviewSample
    ) {
        self.mEditCount = mEditCount
        self.mNumFramesPerOVWSample = mNumFramesPerOVWSample
        self.mData = mData
    }
}

public struct CAFUMIDChunk: @unchecked Sendable {

    public var mBytes: (UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8)

    public init() {
        mBytes = (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)
    }

    public init(
        mBytes: (UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8)
    ) {
        self.mBytes = mBytes
    }
}

/// Eight bytes at any multiple of four, as in a file: Swift would leave
/// room before them.
struct CAFPacked<Value: BitwiseCopyable> {

    private var words: (UInt32, UInt32) = (0, 0)

    init(_ value: Value) {
        self.value = value
    }

    var value: Value {
        get { withUnsafeBytes(of: words) { $0.loadUnaligned(as: Value.self) } }
        set { withUnsafeMutableBytes(of: &words) { $0.storeBytes(of: newValue, as: Value.self) } }
    }
}
