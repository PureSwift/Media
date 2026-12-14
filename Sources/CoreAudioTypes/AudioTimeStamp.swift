/// Which of a time stamp's times are set.
public struct AudioTimeStampFlags: OptionSet, Hashable, Sendable {

    public var rawValue: UInt32

    public init(rawValue: UInt32) {
        self.rawValue = rawValue
    }

    public static let sampleTimeValid = AudioTimeStampFlags(rawValue: 1 << 0)

    public static let hostTimeValid = AudioTimeStampFlags(rawValue: 1 << 1)

    public static let rateScalarValid = AudioTimeStampFlags(rawValue: 1 << 2)

    public static let wordClockTimeValid = AudioTimeStampFlags(rawValue: 1 << 3)

    public static let smpteTimeValid = AudioTimeStampFlags(rawValue: 1 << 4)

    public static let sampleHostTimeValid: AudioTimeStampFlags = [.sampleTimeValid, .hostTimeValid]
}

/// Frames a second of a SMPTE time, and whether frames are dropped.
public enum SMPTETimeType: UInt32, Sendable {
    case type24 = 0
    case type25 = 1
    case type30Drop = 2
    case type30 = 3
    case type2997 = 4
    case type2997Drop = 5
    case type60 = 6
    case type5994 = 7
    case type60Drop = 8
    case type5994Drop = 9
    case type50 = 10
    case type2398 = 11
}

public struct SMPTETimeFlags: OptionSet, Hashable, Sendable {

    public var rawValue: UInt32

    public init(rawValue: UInt32) {
        self.rawValue = rawValue
    }

    public static let valid = SMPTETimeFlags(rawValue: 1 << 0)

    public static let running = SMPTETimeFlags(rawValue: 1 << 1)
}

/// A time as film and television count it: hours, minutes, seconds and
/// frames.
public struct SMPTETime: Hashable, Sendable {

    public var mSubframes: Int16

    public var mSubframeDivisor: Int16

    public var mCounter: UInt32

    public var mType: SMPTETimeType

    public var mFlags: SMPTETimeFlags

    public var mHours: Int16

    public var mMinutes: Int16

    public var mSeconds: Int16

    public var mFrames: Int16

    public init() {
        self.init(mSubframes: 0, mSubframeDivisor: 0, mCounter: 0, mType: .type24, mFlags: [], mHours: 0, mMinutes: 0, mSeconds: 0, mFrames: 0)
    }

    public init(mSubframes: Int16, mSubframeDivisor: Int16, mCounter: UInt32, mType: SMPTETimeType, mFlags: SMPTETimeFlags,
                mHours: Int16, mMinutes: Int16, mSeconds: Int16, mFrames: Int16) {
        self.mSubframes = mSubframes
        self.mSubframeDivisor = mSubframeDivisor
        self.mCounter = mCounter
        self.mType = mType
        self.mFlags = mFlags
        self.mHours = mHours
        self.mMinutes = mMinutes
        self.mSeconds = mSeconds
        self.mFrames = mFrames
    }
}

/// When audio is, as frames of a stream and as the host's clock: which of
/// its times hold is in `mFlags`.
public struct AudioTimeStamp: Hashable, Sendable {

    /// Frames from the stream's start.
    public var mSampleTime: Float64

    /// The host's clock, in nanoseconds here.
    public var mHostTime: UInt64

    /// How much faster than its nominal rate the stream plays.
    public var mRateScalar: Float64

    public var mWordClockTime: UInt64

    public var mSMPTETime: SMPTETime

    public var mFlags: AudioTimeStampFlags

    public var mReserved: UInt32

    public init() {
        self.init(mSampleTime: 0, mHostTime: 0, mRateScalar: 0, mWordClockTime: 0, mSMPTETime: SMPTETime(), mFlags: [], mReserved: 0)
    }

    public init(mSampleTime: Float64, mHostTime: UInt64, mRateScalar: Float64, mWordClockTime: UInt64, mSMPTETime: SMPTETime,
                mFlags: AudioTimeStampFlags, mReserved: UInt32) {
        self.mSampleTime = mSampleTime
        self.mHostTime = mHostTime
        self.mRateScalar = mRateScalar
        self.mWordClockTime = mWordClockTime
        self.mSMPTETime = mSMPTETime
        self.mFlags = mFlags
        self.mReserved = mReserved
    }
}
