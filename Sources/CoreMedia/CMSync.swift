// What clocks and timebases have in common: how the times of one are those
// of another.

/// A `CMClock` or a `CMTimebase`.
public typealias CMClockOrTimebase = CFTypeRef

/// A clock or a timebase.
public protocol CMSyncProtocol: Sendable {

    /// How fast it goes as a multiple of another's speed: NaN if the other
    /// is stopped.
    func rate<T>(relativeTo clockOrTimebase: T) -> Double where T: CMSyncProtocol

    /// Its rate relative to another, and a time of each at one moment.
    /// Throws if the other is stopped.
    func rateAndAnchorTime<T>(relativeTo clockOrTimebase: T) throws -> (rate: Double, anchorTime: CMTime, referenceTime: CMTime)
    where T: CMSyncProtocol

    /// What another's time is when its own is `time`; invalid if it's
    /// stopped.
    func convertTime<T>(_ time: CMTime, to clockOrTimebase: T) -> CMTime where T: CMSyncProtocol

    /// Whether the two can go at different speeds with the rates they have.
    func mightDrift<T>(relativeTo clockOrTimebase: T) -> Bool where T: CMSyncProtocol

    var time: CMTime { get }
}

/// Holds the errors of `rateAndAnchorTime(relativeTo:)`.
public struct CMSync: Sendable {

    public struct Error: Sendable {
        public static var missingRequiredParameter: NSError { osStatusError(kCMSyncError_MissingRequiredParameter) }
        public static var invalidParameter: NSError { osStatusError(kCMSyncError_InvalidParameter) }
        public static var allocationFailed: NSError { osStatusError(kCMSyncError_AllocationFailed) }
        public static var rateMustBeNonZero: NSError { osStatusError(kCMSyncError_RateMustBeNonZero) }
    }
}

extension CMSyncProtocol where Self: AnyObject {

    public func rate<T>(relativeTo relativeToClockOrTimebase: T) -> Double where T: CMSyncProtocol {
        CMSyncGetRelativeRate(self, relativeTo: relativeToClockOrTimebase as AnyObject)
    }

    public func rateAndAnchorTime<T>(relativeTo clockOrTimebase: T) throws -> (rate: Double, anchorTime: CMTime, referenceTime: CMTime)
    where T: CMSyncProtocol {
        var rate = 0.0, anchor = CMTime(), reference = CMTime()
        try check(
            CMSyncGetRelativeRateAndAnchorTime(
                self, relativeTo: clockOrTimebase as AnyObject, relativeRateOut: &rate, anchorTimeOut: &anchor,
                relativeToAnchorTimeOut: &reference))
        return (rate, anchor, reference)
    }

    public func convertTime<T>(_ time: CMTime, to clockOrTimebase: T) -> CMTime where T: CMSyncProtocol {
        CMSyncConvertTime(time, from: self, to: clockOrTimebase as AnyObject)
    }

    public func mightDrift<T>(relativeTo clockOrTimebase: T) -> Bool where T: CMSyncProtocol {
        CMSyncMightDrift(self, clockOrTimebase as AnyObject)
    }
}

extension CMClock: CMSyncProtocol {}

extension CMTimebase: CMSyncProtocol {}

// MARK: - Functions

/// The timebases from each of two up to what both follow: a timebase or a
/// clock, as the clocks all go together here.
private func paths(_ a: CMClockOrTimebase, _ b: CMClockOrTimebase) -> (up: [CMTimebase], down: [CMTimebase]) {
    func ancestors(_ object: CMClockOrTimebase) -> [CMTimebase] {
        var result: [CMTimebase] = [], object = object
        while let timebase = object as? CMTimebase {
            result.append(timebase)
            object = CMTimebaseCopySource(timebase)
        }
        return result
    }
    var up = ancestors(a), down = ancestors(b)
    while let x = up.last, let y = down.last, x === y {
        up.removeLast()
        down.removeLast()
    }
    return (up, down)
}

public func CMSyncGetTime(_ clockOrTimebase: CMClockOrTimebase) -> CMTime {
    (clockOrTimebase as? any CMSyncProtocol)?.time ?? .invalid
}

public func CMSyncGetRelativeRate(_ ofClockOrTimebase: CMClockOrTimebase, relativeTo relativeToClockOrTimebase: CMClockOrTimebase) -> Float64 {
    CMTimebase.lock.withLock {
        let (up, down) = paths(ofClockOrTimebase, relativeToClockOrTimebase)
        let divisor = down.reduce(1) { $0 * $1.rate }
        return divisor == 0 ? .nan : up.reduce(1) { $0 * $1.rate } / divisor
    }
}

public func CMSyncGetRelativeRateAndAnchorTime(
    _ ofClockOrTimebase: CMClockOrTimebase,
    relativeTo relativeToClockOrTimebase: CMClockOrTimebase,
    relativeRateOut outRelativeRate: UnsafeMutablePointer<Float64>?,
    anchorTimeOut outOfClockOrTimebaseAnchorTime: UnsafeMutablePointer<CMTime>?,
    relativeToAnchorTimeOut outRelativeToClockOrTimebaseAnchorTime: UnsafeMutablePointer<CMTime>?
) -> OSStatus {
    CMTimebase.lock.withLock {
        let rate = CMSyncGetRelativeRate(ofClockOrTimebase, relativeTo: relativeToClockOrTimebase)
        guard !rate.isNaN else { return kCMSyncError_RateMustBeNonZero }
        let (up, down) = paths(ofClockOrTimebase, relativeToClockOrTimebase)
        var anchor = CMTime(), reference = CMTime()
        if let first = up.first {
            // The anchor of the first, and what the other's time is then.
            (anchor, reference) = first.anchors
            reference = convert(reference, up: Array(up.dropFirst()), down: down)
        } else if let last = down.first {
            (reference, anchor) = last.anchors
            anchor = convert(anchor, up: Array(down.dropFirst()), down: [])
        } else {
            (anchor, reference) = (.zero, .zero)
        }
        outRelativeRate?.pointee = rate
        outOfClockOrTimebaseAnchorTime?.pointee = anchor
        outRelativeToClockOrTimebaseAnchorTime?.pointee = reference
        return noErr
    }
}

private func convert(_ time: CMTime, up: [CMTimebase], down: [CMTimebase]) -> CMTime {
    let common = up.reduce(time) { $1.sourceTime(at: $0) }
    return down.reversed().reduce(common) { $1.time(atSource: $0) }
}

public func CMSyncConvertTime(
    _ time: CMTime, from fromClockOrTimebase: CMClockOrTimebase, to toClockOrTimebase: CMClockOrTimebase
) -> CMTime {
    guard fromClockOrTimebase !== toClockOrTimebase else { return time }
    guard time.isNumeric else { return .invalid }
    return CMTimebase.lock.withLock {
        let (up, down) = paths(fromClockOrTimebase, toClockOrTimebase)
        return convert(time, up: up, down: down)
    }
}

public func CMSyncMightDrift(_ clockOrTimebase1: CMClockOrTimebase, _ clockOrTimebase2: CMClockOrTimebase) -> Bool {
    func clock(_ object: CMClockOrTimebase) -> CMClock? { (object as? CMTimebase)?.ultimateSourceClock ?? object as? CMClock }
    guard let a = clock(clockOrTimebase1), let b = clock(clockOrTimebase2) else { return false }
    return a.mightDrift(relativeTo: b)
}
