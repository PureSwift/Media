// The types of Apple's AudioFile.h, laid out as they are there.

import CoreAudioTypes
import Foundation

public struct AudioFile_SMPTE_Time: @unchecked Sendable {

    public var mHours: Int8

    public var mMinutes: UInt8

    public var mSeconds: UInt8

    public var mFrames: UInt8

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
        mMinutes: UInt8,
        mSeconds: UInt8,
        mFrames: UInt8,
        mSubFrameSampleOffset: UInt32
    ) {
        self.mHours = mHours
        self.mMinutes = mMinutes
        self.mSeconds = mSeconds
        self.mFrames = mFrames
        self.mSubFrameSampleOffset = mSubFrameSampleOffset
    }
}

public struct AudioFileMarker: @unchecked Sendable {

    public var mFramePosition: Float64

    public var mName: Unmanaged<CFString>?

    public var mMarkerID: Int32

    public var mSMPTETime: AudioFile_SMPTE_Time

    public var mType: UInt32

    public var mReserved: UInt16

    public var mChannel: UInt16

    public init() {
        mFramePosition = 0
        mName = nil
        mMarkerID = 0
        mSMPTETime = AudioFile_SMPTE_Time()
        mType = 0
        mReserved = 0
        mChannel = 0
    }

    public init(
        mFramePosition: Float64,
        mName: Unmanaged<CFString>?,
        mMarkerID: Int32,
        mSMPTETime: AudioFile_SMPTE_Time,
        mType: UInt32,
        mReserved: UInt16,
        mChannel: UInt16
    ) {
        self.mFramePosition = mFramePosition
        self.mName = mName
        self.mMarkerID = mMarkerID
        self.mSMPTETime = mSMPTETime
        self.mType = mType
        self.mReserved = mReserved
        self.mChannel = mChannel
    }
}

public struct AudioFileMarkerList: @unchecked Sendable {

    public var mSMPTE_TimeType: UInt32

    public var mNumberMarkers: UInt32

    public var mMarkers: AudioFileMarker

    public init() {
        mSMPTE_TimeType = 0
        mNumberMarkers = 0
        mMarkers = AudioFileMarker()
    }

    public init(
        mSMPTE_TimeType: UInt32,
        mNumberMarkers: UInt32,
        mMarkers: AudioFileMarker
    ) {
        self.mSMPTE_TimeType = mSMPTE_TimeType
        self.mNumberMarkers = mNumberMarkers
        self.mMarkers = mMarkers
    }
}

public struct AudioFileRegionFlags: OptionSet, Hashable, Sendable {

    public var rawValue: UInt32

    public init(rawValue: UInt32) {
        self.rawValue = rawValue
    }

    public static var loopEnable: AudioFileRegionFlags { AudioFileRegionFlags(rawValue: 1) }
    public static var playForward: AudioFileRegionFlags { AudioFileRegionFlags(rawValue: 2) }
    public static var playBackward: AudioFileRegionFlags { AudioFileRegionFlags(rawValue: 4) }
}

public struct AudioFileRegion: @unchecked Sendable {

    public var mRegionID: UInt32

    public var mName: Unmanaged<CFString>

    public var mFlags: AudioFileRegionFlags

    public var mNumberMarkers: UInt32

    public var mMarkers: AudioFileMarker

    public init(
        mRegionID: UInt32,
        mName: Unmanaged<CFString>,
        mFlags: AudioFileRegionFlags,
        mNumberMarkers: UInt32,
        mMarkers: AudioFileMarker
    ) {
        self.mRegionID = mRegionID
        self.mName = mName
        self.mFlags = mFlags
        self.mNumberMarkers = mNumberMarkers
        self.mMarkers = mMarkers
    }
}

public struct AudioFileRegionList: @unchecked Sendable {

    public var mSMPTE_TimeType: UInt32

    public var mNumberRegions: UInt32

    public var mRegions: AudioFileRegion

    public init() {
        mSMPTE_TimeType = 0
        mNumberRegions = 0
        mRegions = AudioFileRegion(mRegionID: 0, mName: unsafeBitCast(0, to: Unmanaged<CFString>.self), mFlags: [], mNumberMarkers: 0, mMarkers: AudioFileMarker())
    }

    public init(
        mSMPTE_TimeType: UInt32,
        mNumberRegions: UInt32,
        mRegions: AudioFileRegion
    ) {
        self.mSMPTE_TimeType = mSMPTE_TimeType
        self.mNumberRegions = mNumberRegions
        self.mRegions = mRegions
    }
}

public struct AudioPacketRangeByteCountTranslation: @unchecked Sendable {

    public var mPacket: Int64

    public var mPacketCount: Int64

    public var mByteCountUpperBound: Int64

    public init() {
        mPacket = 0
        mPacketCount = 0
        mByteCountUpperBound = 0
    }

    public init(
        mPacket: Int64,
        mPacketCount: Int64,
        mByteCountUpperBound: Int64
    ) {
        self.mPacket = mPacket
        self.mPacketCount = mPacketCount
        self.mByteCountUpperBound = mByteCountUpperBound
    }
}

public struct AudioPacketRollDistanceTranslation: @unchecked Sendable {

    public var mPacket: Int64

    public var mRollDistance: Int64

    public init() {
        mPacket = 0
        mRollDistance = 0
    }

    public init(
        mPacket: Int64,
        mRollDistance: Int64
    ) {
        self.mPacket = mPacket
        self.mRollDistance = mRollDistance
    }
}

public struct AudioIndependentPacketTranslation: @unchecked Sendable {

    public var mPacket: Int64

    public var mIndependentlyDecodablePacket: Int64

    public init() {
        mPacket = 0
        mIndependentlyDecodablePacket = 0
    }

    public init(
        mPacket: Int64,
        mIndependentlyDecodablePacket: Int64
    ) {
        self.mPacket = mPacket
        self.mIndependentlyDecodablePacket = mIndependentlyDecodablePacket
    }
}

public struct AudioPacketDependencyInfoTranslation: @unchecked Sendable {

    public var mPacket: Int64

    public var mIsIndependentlyDecodable: UInt32

    public var mNumberPrerollPackets: UInt32

    public init() {
        mPacket = 0
        mIsIndependentlyDecodable = 0
        mNumberPrerollPackets = 0
    }

    public init(
        mPacket: Int64,
        mIsIndependentlyDecodable: UInt32,
        mNumberPrerollPackets: UInt32
    ) {
        self.mPacket = mPacket
        self.mIsIndependentlyDecodable = mIsIndependentlyDecodable
        self.mNumberPrerollPackets = mNumberPrerollPackets
    }
}

public typealias AudioFile_ReadProc = @Sendable (UnsafeMutableRawPointer, Int64, UInt32, UnsafeMutableRawPointer, UnsafeMutablePointer<UInt32>) -> OSStatus

public typealias AudioFile_WriteProc = @Sendable (UnsafeMutableRawPointer, Int64, UInt32, UnsafeRawPointer, UnsafeMutablePointer<UInt32>) -> OSStatus

public typealias AudioFile_GetSizeProc = @Sendable (UnsafeMutableRawPointer) -> Int64

public typealias AudioFile_SetSizeProc = @Sendable (UnsafeMutableRawPointer, Int64) -> OSStatus

public struct AudioFileTypeAndFormatID: @unchecked Sendable {

    public var mFileType: AudioFileTypeID

    public var mFormatID: UInt32

    public init() {
        mFileType = 0
        mFormatID = 0
    }

    public init(
        mFileType: AudioFileTypeID,
        mFormatID: UInt32
    ) {
        self.mFileType = mFileType
        self.mFormatID = mFormatID
    }
}
