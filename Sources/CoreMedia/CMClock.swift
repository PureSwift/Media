import Foundation

/// A source of time that goes on by itself: the host's clock, or an audio
/// device's.
///
/// The host's is Linux's monotonic clock, in nanoseconds. An audio device's
/// is the same one here: SDL doesn't say how a device's drifts from it.
public final class CMClock: @unchecked Sendable {

    /// The audio device whose clock it is: nil for the host's.
    struct Device {
        var uid: String?
        var id: UInt32
        var tracksDefault: Bool
    }

    private let lock = NSLock()

    private var audio: Device?

    /// Whether it's the host's clock or an audio device's.
    let isHost: Bool

    init(device: Device?) {
        audio = device
        isHost = device == nil
    }

    var device: Device? {
        get { lock.withLock { audio } }
        set { lock.withLock { audio = newValue } }
    }

    /// The errors its methods throw: an `NSError` in `NSOSStatusErrorDomain`
    /// with the status as its code.
    public struct Error: Sendable {
        public static var missingRequiredParameter: NSError { osStatusError(kCMClockError_MissingRequiredParameter) }
        public static var invalidParameter: NSError { osStatusError(kCMClockError_InvalidParameter) }
        public static var allocationFailed: NSError { osStatusError(kCMClockError_AllocationFailed) }
        public static var unsupportedOperation: NSError { osStatusError(kCMClockError_UnsupportedOperation) }
        public static var preferredStartTimeNotAvailable: NSError { osStatusError(kCMClockError_PreferredStartTimeNotAvailable) }
    }

    public static var typeID: CFTypeID { CMClockGetTypeID() }

    private static let host = CMClock(device: nil)

    /// The host's clock: there's only one.
    public static var hostTimeClock: CMClock { host }

    /// A time of the host's clock as `AudioTimeStamp.mHostTime` counts it:
    /// in nanoseconds here. 0 for one that isn't a number.
    public static func convertHostTimeToSystemUnits(_ hostTime: CMTime) -> UInt64 {
        CMClockConvertHostTimeToSystemUnits(hostTime)
    }

    public static func convertSystemUnitsToHostTime(_ systemUnits: UInt64) -> CMTime {
        CMClockMakeHostTimeFromSystemUnits(systemUnits)
    }

    public var time: CMTime {
        CMTime(value: Int64(CVGetCurrentHostTime()), timescale: 1_000_000_000)
    }

    /// The clock's time, and its reference's at the same moment.
    public func anchorTime() throws -> (anchorTime: CMTime, referenceTime: CMTime) {
        let time = time
        return (time, time)
    }

    /// Whether the two can go at different speeds.
    public func mightDrift(relativeTo otherClock: CMClock) -> Bool {
        CMClockMightDrift(self, otherClock: otherClock)
    }

    /// Stops a clock that can stop. These go on.
    public func invalidate() {}

    // MARK: Preferred start times

    /// Whether what it times had better start at certain of its times, as a
    /// display's does.
    public var implementsPreferredStartTimePattern: Bool { false }

    /// Times it's best to start at: the first, and how far apart they are.
    public struct StartTimePattern: Sendable, Hashable {

        public var clockStartTime: CMTime

        public var hostClockStartTime: CMTime

        public var deltaBetweenPreferredStartTimes: CMTime

        public init(clockStartTime: CMTime, hostClockStartTime: CMTime, deltaBetweenPreferredStartTimes: CMTime) {
            self.clockStartTime = clockStartTime
            self.hostClockStartTime = hostClockStartTime
            self.deltaBetweenPreferredStartTimes = deltaBetweenPreferredStartTimes
        }
    }

    public func nextPreferredStartTimePattern() -> StartTimePattern? { nil }

    // MARK: Genlock

    /// The clock of a signal that displays are synchronized to: Linux has
    /// none.
    public static var genlockClock: CMClock? { nil }

    public static var isAnyDisplaySynchronizedToLockedGenlockSignal: Bool { false }

    /// What's posted when a display starts or stops being synchronized.
    public struct DisplayGenlockModeChangedMessage: NotificationCenter.MainActorMessage {

        public typealias Subject = CMClock

        public static var name: Notification.Name { Notification.Name(kCMGenlockClockNotification_DisplayGenlockModeChanged as String) }

        public let isAnyDisplaySynchronizedToLockedGenlockSignal: Bool

        @MainActor public static func makeMessage(_ notification: Notification) -> DisplayGenlockModeChangedMessage? {
            let key = kCMGenlockClockNotificationPayload_AnyDisplayIsSynchronizedToLockedGenlockSignal as String
            return (notification.userInfo?[key] as? Bool).map { DisplayGenlockModeChangedMessage(isAnyDisplaySynchronizedToLockedGenlockSignal: $0) }
        }
    }
}

extension NotificationCenter.MessageIdentifier where Self == NotificationCenter.BaseMessageIdentifier<CMClock.DisplayGenlockModeChangedMessage> {

    public static var displayGenlockModeChanged: NotificationCenter.BaseMessageIdentifier<CMClock.DisplayGenlockModeChangedMessage> { .init() }
}

/// The error for a status, as Apple's overlays throw it.
func osStatusError(_ status: OSStatus) -> NSError {
    NSError(domain: NSOSStatusErrorDomain, code: Int(status))
}

/// Throws a status that isn't success.
func check(_ status: OSStatus) throws {
    guard status == noErr else { throw osStatusError(status) }
}

// MARK: - Functions

public func CMClockGetTypeID() -> CFTypeID {
    CFTypeID(bitPattern: ObjectIdentifier(CMClock.self).hashValue)
}

public func CMClockGetHostTimeClock() -> CMClock {
    .hostTimeClock
}

public func CMClockConvertHostTimeToSystemUnits(_ hostTime: CMTime) -> UInt64 {
    guard hostTime.isNumeric else { return 0 }
    let units = hostTime.converted(to: 1_000_000_000)
    return units.isNumeric ? UInt64(max(units.value, 0)) : 0
}

public func CMClockMakeHostTimeFromSystemUnits(_ hostTime: UInt64) -> CMTime {
    CMTime(value: Int64(clamping: hostTime), timescale: 1_000_000_000)
}

public func CMClockGetTime(_ clock: CMClock) -> CMTime {
    clock.time
}

public func CMClockGetAnchorTime(
    _ clock: CMClock, clockTimeOut: UnsafeMutablePointer<CMTime>, referenceClockTimeOut: UnsafeMutablePointer<CMTime>
) -> OSStatus {
    let time = clock.time
    clockTimeOut.pointee = time
    referenceClockTimeOut.pointee = time
    return noErr
}

public func CMClockMightDrift(_ clock: CMClock, otherClock: CMClock) -> Bool {
    clock !== otherClock && (clock.device?.id != otherClock.device?.id)
}

public func CMClockInvalidate(_ clock: CMClock) {
    clock.invalidate()
}
