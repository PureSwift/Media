/// A video time: a number of units, of which `timeScale` are a second.
public struct CVTime: Sendable {

    public var timeValue: Int64

    public var timeScale: Int32

    public var flags: Int32

    public init() {
        self.init(timeValue: 0, timeScale: 0, flags: 0)
    }

    public init(timeValue: Int64, timeScale: Int32, flags: Int32) {
        self.timeValue = timeValue
        self.timeScale = timeScale
        self.flags = flags
    }

    public init(timeValue: Int64, timeScale: Int32) {
        precondition(timeValue == 0 || timeScale > 0)
        self.init(timeValue: timeValue, timeScale: timeScale, flags: 0)
    }

    public var flagOptions: CVTimeFlags {
        get { CVTimeFlags(rawValue: flags) }
        set { flags = newValue.rawValue }
    }

    public static var zero: CVTime { kCVZeroTime }

    public static var indefinite: CVTime { kCVIndefiniteTime }
}

public struct CVTimeFlags: OptionSet, Hashable, Sendable {

    public var rawValue: Int32

    public init(rawValue: Int32) {
        self.rawValue = rawValue
    }

    public static let isIndefinite = CVTimeFlags(rawValue: 1)
}

public let kCVZeroTime = CVTime(timeValue: 0, timeScale: 0, flags: 0)

public let kCVIndefiniteTime = CVTime(timeValue: 0, timeScale: 0, flags: 1)

// MARK: - SMPTE times

public enum CVSMPTETimeType: UInt32, Sendable {
    case type24 = 0
    case type25 = 1
    case type30Drop = 2
    case type30 = 3
    case type2997 = 4
    case type2997Drop = 5
    case type60 = 6
    case type5994 = 7
}

public struct CVSMPTETimeFlags: OptionSet, Hashable, Sendable {

    public var rawValue: UInt32

    public init(rawValue: UInt32) {
        self.rawValue = rawValue
    }

    public static let valid = CVSMPTETimeFlags(rawValue: 1)
    public static let running = CVSMPTETimeFlags(rawValue: 2)
}

/// A time code, of hours, minutes, seconds and frames.
public struct CVSMPTETime: Sendable {

    public var subframes: Int16
    public var subframeDivisor: Int16
    public var counter: UInt32
    public var type: UInt32
    public var flags: UInt32
    public var hours: Int16
    public var minutes: Int16
    public var seconds: Int16
    public var frames: Int16

    public init() {
        self.init(subframes: 0, subframeDivisor: 0, counter: 0, type: 0, flags: 0, hours: 0, minutes: 0, seconds: 0, frames: 0)
    }

    public init(
        subframes: Int16, subframeDivisor: Int16, counter: UInt32, type: UInt32, flags: UInt32, hours: Int16, minutes: Int16, seconds: Int16,
        frames: Int16
    ) {
        self.subframes = subframes
        self.subframeDivisor = subframeDivisor
        self.counter = counter
        self.type = type
        self.flags = flags
        self.hours = hours
        self.minutes = minutes
        self.seconds = seconds
        self.frames = frames
    }

    public init(
        subframes: Int16, subframeDivisor: Int16, counter: UInt32, type: CVSMPTETimeType, flags: CVSMPTETimeFlags = .valid, hours: Int16,
        minutes: Int16, seconds: Int16, frames: Int16
    ) {
        self.init(
            subframes: subframes, subframeDivisor: subframeDivisor, counter: counter, type: type.rawValue, flags: flags.rawValue, hours: hours,
            minutes: minutes, seconds: seconds, frames: frames)
    }

    public var typeOptions: CVSMPTETimeType {
        get { CVSMPTETimeType(rawValue: type)! }
        set { type = newValue.rawValue }
    }

    public var flagOptions: CVSMPTETimeFlags {
        get { CVSMPTETimeFlags(rawValue: flags) }
        set { flags = newValue.rawValue }
    }
}

// MARK: - Time stamps

/// Which of a time stamp's fields say something.
public struct CVTimeStampFlags: OptionSet, Hashable, Sendable {

    public var rawValue: UInt64

    public init(rawValue: UInt64) {
        self.rawValue = rawValue
    }

    public static let videoTimeValid = CVTimeStampFlags(rawValue: 1 << 0)
    public static let hostTimeValid = CVTimeStampFlags(rawValue: 1 << 1)
    public static let smpteTimeValid = CVTimeStampFlags(rawValue: 1 << 2)
    public static let videoRefreshPeriodValid = CVTimeStampFlags(rawValue: 1 << 3)
    public static let rateScalarValid = CVTimeStampFlags(rawValue: 1 << 4)
    public static let topField = CVTimeStampFlags(rawValue: 1 << 16)
    public static let bottomField = CVTimeStampFlags(rawValue: 1 << 17)
    public static let videoHostTimeValid: CVTimeStampFlags = [.videoTimeValid, .hostTimeValid]
    public static let isInterlaced: CVTimeStampFlags = [.topField, .bottomField]
}

/// A moment, by a display's clock and by the machine's.
public struct CVTimeStamp: Sendable {

    public var version: UInt32
    public var videoTimeScale: Int32
    public var videoTime: Int64
    public var hostTime: UInt64
    public var rateScalar: Double
    public var videoRefreshPeriod: Int64
    public var smpteTime: CVSMPTETime
    public var flags: UInt64
    public var reserved: UInt64

    public init() {
        self.init(
            version: 0, videoTimeScale: 0, videoTime: 0, hostTime: 0, rateScalar: 0, videoRefreshPeriod: 0, smpteTime: CVSMPTETime(), flags: 0,
            reserved: 0)
    }

    public init(
        version: UInt32, videoTimeScale: Int32, videoTime: Int64, hostTime: UInt64, rateScalar: Double, videoRefreshPeriod: Int64,
        smpteTime: CVSMPTETime, flags: UInt64, reserved: UInt64
    ) {
        self.version = version
        self.videoTimeScale = videoTimeScale
        self.videoTime = videoTime
        self.hostTime = hostTime
        self.rateScalar = rateScalar
        self.videoRefreshPeriod = videoRefreshPeriod
        self.smpteTime = smpteTime
        self.flags = flags
        self.reserved = reserved
    }

    /// A time stamp of the fields given, its flags saying which they are.
    public init(
        videoTime: CVTime? = nil, hostTime: UInt64? = nil, rateScaler: Double? = nil, videoRefreshPeriod: Int64? = nil,
        smpteTime: CVSMPTETime? = nil, topField: Bool = false, bottomField: Bool = false
    ) {
        self.init()
        var flags: CVTimeStampFlags = []
        if let videoTime {
            self.videoTime = videoTime.timeValue
            videoTimeScale = videoTime.timeScale
            flags.insert(.videoTimeValid)
        }
        if let hostTime {
            self.hostTime = hostTime
            flags.insert(.hostTimeValid)
        }
        if let rateScaler {
            rateScalar = rateScaler
            flags.insert(.rateScalarValid)
        }
        if let videoRefreshPeriod {
            self.videoRefreshPeriod = videoRefreshPeriod
            flags.insert(.videoRefreshPeriodValid)
        }
        if let smpteTime {
            self.smpteTime = smpteTime
            flags.insert(.smpteTimeValid)
        }
        if topField { flags.insert(.topField) }
        if bottomField { flags.insert(.bottomField) }
        self.flags = flags.rawValue
    }

    public var flagOptions: CVTimeStampFlags {
        get { CVTimeStampFlags(rawValue: flags) }
        set { flags = newValue.rawValue }
    }
}
