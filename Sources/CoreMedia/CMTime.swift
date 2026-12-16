// On Linux, `import CoreMedia` resolves to this module, so sources written
// against Apple's compile unchanged: its times are MediaCore's. This
// target exists only on Linux; see the manifest. MediaCore comes with it, as
// sources that name a `CMTime` in their own declarations need its type, and
// CoreVideo and CoreAudioTypes, as Apple's brings them.

@_exported import CoreAudioTypes
@_exported import CoreVideo
@_exported import MediaCore

/// A time as a whole number of units of `1 / timescale` seconds.
public typealias CMTime = MediaTime

/// A span of time: a start and a duration.
public typealias CMTimeRange = MediaTimeRange

public typealias CMTimeValue = Int64

public typealias CMTimeScale = Int32

/// Which run of a timeline a time belongs to: a loop's second pass starts
/// over with a higher one. Usually 0.
public typealias CMTimeEpoch = Int64

public let kCMTimeMaxTimescale: Int = 2147483647

/// Whether a time is a number, or what it is instead.
public struct CMTimeFlags: OptionSet, Hashable, Sendable {

    public let rawValue: UInt32

    public init(rawValue: UInt32) {
        self.rawValue = rawValue
    }

    /// Without it a time is invalid, whatever else it has.
    public static let valid = CMTimeFlags(rawValue: 1)

    public static let hasBeenRounded = CMTimeFlags(rawValue: 2)

    public static let positiveInfinity = CMTimeFlags(rawValue: 4)

    public static let negativeInfinity = CMTimeFlags(rawValue: 8)

    public static let indefinite = CMTimeFlags(rawValue: 16)

    /// Those of times that aren't numbers: their values mean nothing.
    public static let impliedValueFlagsMask = CMTimeFlags(rawValue: 28)
}

/// A track's number in its asset.
public typealias CMPersistentTrackID = Int32

/// How a time is rounded to another timescale.
public enum CMTimeRoundingMethod: UInt32, Hashable, Sendable {
    case roundHalfAwayFromZero = 1
    case roundTowardZero = 2
    case roundAwayFromZero = 3
    case quickTime = 4
    case roundTowardPositiveInfinity = 5
    case roundTowardNegativeInfinity = 6

    public static let `default` = CMTimeRoundingMethod.roundHalfAwayFromZero

    /// QuickTime's rounds toward zero, but never a time that isn't zero
    /// to zero, which this doesn't keep.
    fileprivate var rounding: MediaTime.Rounding {
        switch self {
        case .roundHalfAwayFromZero: .halfAwayFromZero
        case .roundTowardZero, .quickTime: .towardZero
        case .roundAwayFromZero: .awayFromZero
        case .roundTowardPositiveInfinity: .towardPositiveInfinity
        case .roundTowardNegativeInfinity: .towardNegativeInfinity
        }
    }
}

extension MediaTime {

    /// An invalid time.
    public init() {
        self = .invalid
    }

    public init(value: CMTimeValue, timescale: CMTimeScale, flags: CMTimeFlags, epoch: CMTimeEpoch) {
        self = .invalid
        self.value = value
        self.timescale = timescale
        self.epoch = epoch
        self.flags = flags
    }

    public var flags: CMTimeFlags {
        get {
            var flags: CMTimeFlags =
                switch kind {
                case .numeric: .valid
                case .positiveInfinity: [.valid, .positiveInfinity]
                case .negativeInfinity: [.valid, .negativeInfinity]
                case .indefinite: [.valid, .indefinite]
                case .invalid: []
                }
            if hasBeenRounded { flags.insert(.hasBeenRounded) }
            return flags
        }
        set {
            kind =
                !newValue.contains(.valid)
                ? .invalid
                : newValue.contains(.positiveInfinity)
                    ? .positiveInfinity
                    : newValue.contains(.negativeInfinity) ? .negativeInfinity : newValue.contains(.indefinite) ? .indefinite : .numeric
            hasBeenRounded = newValue.contains(.hasBeenRounded)
        }
    }

    public var isPositiveInfinity: Bool { kind == .positiveInfinity }

    public var isNegativeInfinity: Bool { kind == .negativeInfinity }

    /// The time nearest `seconds` that `preferredTimescale` can hold.
    public init(seconds: Double, preferredTimescale: CMTimeScale) {
        self.init(seconds: seconds, timescale: preferredTimescale)
    }

    /// The time in another timescale, rounded.
    public func convertScale(_ newTimescale: Int32, method: CMTimeRoundingMethod) -> CMTime {
        converted(to: newTimescale, rounding: method.rounding)
    }
}

// MARK: - Functions

public let kCMTimeZero = CMTime.zero

public let kCMTimeInvalid = CMTime.invalid

public let kCMTimeIndefinite = CMTime.indefinite

public let kCMTimePositiveInfinity = CMTime.positiveInfinity

public let kCMTimeNegativeInfinity = CMTime.negativeInfinity

public func CMTimeMake(value: Int64, timescale: Int32) -> CMTime {
    CMTime(value: value, timescale: timescale)
}

public func CMTimeMakeWithSeconds(_ seconds: Float64, preferredTimescale: Int32) -> CMTime {
    CMTime(seconds: seconds, preferredTimescale: preferredTimescale)
}

public func CMTimeGetSeconds(_ time: CMTime) -> Float64 {
    time.seconds
}

public func CMTimeAdd(_ lhs: CMTime, _ rhs: CMTime) -> CMTime {
    lhs + rhs
}

public func CMTimeSubtract(_ lhs: CMTime, _ rhs: CMTime) -> CMTime {
    lhs - rhs
}

/// -1, 0 or 1, as `time1` is before, the same as, or after `time2`.
public func CMTimeCompare(_ time1: CMTime, _ time2: CMTime) -> Int32 {
    time1 < time2 ? -1 : (time1 == time2 ? 0 : 1)
}

public func CMTimeConvertScale(_ time: CMTime, timescale newTimescale: Int32, method: CMTimeRoundingMethod) -> CMTime {
    time.convertScale(newTimescale, method: method)
}

// MARK: - Tests

public func CMTIME_IS_VALID(_ time: CMTime) -> Bool { time.isValid }

public func CMTIME_IS_INVALID(_ time: CMTime) -> Bool { !time.isValid }

public func CMTIME_IS_POSITIVEINFINITY(_ time: CMTime) -> Bool { time.isPositiveInfinity }

public func CMTIME_IS_NEGATIVEINFINITY(_ time: CMTime) -> Bool { time.isNegativeInfinity }

public func CMTIME_IS_INDEFINITE(_ time: CMTime) -> Bool { time.isIndefinite }

public func CMTIME_IS_NUMERIC(_ time: CMTime) -> Bool { time.isNumeric }

public func CMTIME_HAS_BEEN_ROUNDED(_ time: CMTime) -> Bool { time.isNumeric && time.hasBeenRounded }
