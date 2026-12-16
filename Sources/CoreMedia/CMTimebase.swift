import Dispatch
import Foundation

/// A dispatch source as C's functions take it.
public typealias dispatch_source_t = any DispatchSourceProtocol

/// A timeline that an app controls: it goes on at a rate of a clock's, or of
/// another timebase's, and can be stopped and set.
///
/// Timers can be set to fire at its times, and stay right when its rate or
/// time changes.
public final class CMTimebase: @unchecked Sendable {

    /// Held while any timebase is read or changed, as a change to one is a
    /// change to those that follow it.
    static let lock = NSRecursiveLock()

    /// Notifications are posted from here, in order.
    private static let notifications = DispatchQueue(label: "CMTimebase.notifications")

    /// A timer it sets, and the time it's to fire at.
    private final class Scheduled {
        let object: AnyObject
        /// Sets when it fires, in seconds from now; nil for never.
        let schedule: (Double?) -> Void
        var fireTime: CMTime?
        /// When it's to fire by the host's clock, in nanoseconds.
        var due: Double?

        init(_ object: AnyObject, schedule: @escaping (Double?) -> Void) {
            self.object = object
            self.schedule = schedule
        }
    }

    private struct Follower {
        weak var timebase: CMTimebase?
    }

    /// What it follows: a `CMClock`, or another of these.
    fileprivate var parent: CMClockOrTimebase

    /// Its time when its parent's was `reference`.
    fileprivate var anchor: CMTime = .zero

    fileprivate var reference: CMTime

    fileprivate var ownRate = 0.0

    private var followers: [Follower] = []

    private var timers: [Scheduled] = []

    private init(parent: CMClockOrTimebase) {
        self.parent = parent
        reference = .zero
        CMTimebase.lock.withLock {
            reference = CMTimebase.time(of: parent)
            (parent as? CMTimebase)?.followers.append(Follower(timebase: self))
        }
    }

    /// A timebase that follows a clock, stopped at zero.
    public convenience init(sourceClock: CMClock) throws {
        self.init(parent: sourceClock)
    }

    /// A timebase that follows another, stopped at zero.
    public convenience init(sourceTimebase: CMTimebase) throws {
        self.init(parent: sourceTimebase)
    }

    @available(*, deprecated, renamed: "init(sourceClock:)")
    public convenience init(masterClock: CMClock) throws {
        self.init(parent: masterClock)
    }

    @available(*, deprecated, renamed: "init(sourceTimebase:)")
    public convenience init(masterTimebase: CMTimebase) throws {
        self.init(parent: masterTimebase)
    }

    // MARK: Time

    /// The time of a clock or timebase at a time of the host's clock, which
    /// is now if it's not given.
    fileprivate static func time(of object: CMClockOrTimebase, at now: CMTime = CMClock.hostTimeClock.time) -> CMTime {
        guard let timebase = object as? CMTimebase else { return now }
        return timebase.time(whenParentIs: time(of: timebase.parent, at: now))
    }

    fileprivate func time(whenParentIs time: CMTime) -> CMTime {
        guard ownRate != 0, time != reference else { return anchor }
        return CMTime.sum(anchor, CMTime.difference(time, reference).multiplied(by: ownRate))
    }

    /// The parent's time when this one's is `time`; invalid if it's stopped.
    fileprivate func parentTime(when time: CMTime) -> CMTime {
        guard ownRate != 0 else { return .invalid }
        guard time != anchor else { return reference }
        return CMTime.sum(reference, CMTime.difference(time, anchor).multiplied(by: 1 / ownRate))
    }

    func sourceTime(at time: CMTime) -> CMTime { time.isNumeric ? parentTime(when: time) : .invalid }

    func time(atSource time: CMTime) -> CMTime { time.isNumeric ? self.time(whenParentIs: time) : .invalid }

    var anchors: (time: CMTime, source: CMTime) { (anchor, reference) }

    /// Its rate and those of all it follows, together.
    fileprivate var totalRate: Double {
        ownRate * ((parent as? CMTimebase)?.totalRate ?? 1)
    }

    /// It and all that follow it.
    private var family: [CMTimebase] {
        [self] + followers.flatMap { $0.timebase?.family ?? [] }
    }

    // MARK: Changing

    /// Makes a change, sets the timers of every timebase it changes, and
    /// tells of those whose rate changed or whose time jumped.
    private func change(_ body: (_ now: CMTime) -> OSStatus) -> OSStatus {
        CMTimebase.lock.withLock {
            let now = CMClock.hostTimeClock.time
            let family = family
            let before = family.map { ($0.totalRate, CMTimebase.time(of: $0, at: now)) }
            let status = body(now)
            guard status == noErr else { return status }
            let after = family.map { ($0.totalRate, CMTimebase.time(of: $0, at: now)) }
            for (index, timebase) in family.enumerated() where after[index].0 != before[index].0 {
                timebase.post(CMTimebase.effectiveRateChanged, at: after[index].1)
            }
            for (index, timebase) in family.enumerated() where CMTime.appleCompare(after[index].1, before[index].1) != 0 {
                timebase.post(CMTimebase.timeJumped, at: after[index].1)
            }
            for timebase in family {
                for timer in timebase.timers { timebase.set(timer, now: now) }
            }
            return noErr
        }
    }

    private func post(_ name: NSNotification.Name, at time: CMTime) {
        CMTimebase.notifications.async { [self] in
            let time = CMTimeCopyAsDictionary(time, allocator: nil) as Any
            NotificationCenter.default.post(name: name, object: self, userInfo: [kCMTimebaseNotificationKey_EventTime as String: time])
        }
    }

    /// Waits until every notification of a change made before this has been
    /// posted.
    public func notificationBarrier() throws {
        CMTimebase.notifications.sync {}
    }

    fileprivate func set(rate: Double?, anchor: CMTime?, reference: CMTime?) -> OSStatus {
        change { now in
            let parentTime = CMTimebase.time(of: parent, at: now)
            let time = anchor ?? self.time(whenParentIs: parentTime)
            self.anchor = time
            self.reference = reference ?? parentTime
            if let rate { ownRate = rate }
            return noErr
        }
    }

    fileprivate func follow(_ newParent: CMClockOrTimebase) -> OSStatus {
        change { now in
            var ancestor: CMClockOrTimebase? = newParent
            while let timebase = ancestor as? CMTimebase {
                guard timebase !== self else { return kCMTimebaseError_InvalidParameter }
                ancestor = timebase.parent
            }
            anchor = CMTimebase.time(of: self, at: now)
            (parent as? CMTimebase)?.followers.removeAll { $0.timebase == nil || $0.timebase === self }
            parent = newParent
            (newParent as? CMTimebase)?.followers.append(Follower(timebase: self))
            reference = CMTimebase.time(of: newParent, at: now)
            return noErr
        }
    }

    // MARK: Timers

    fileprivate func add(_ object: AnyObject, schedule: @escaping (Double?) -> Void) -> OSStatus {
        CMTimebase.lock.withLock {
            if !timers.contains(where: { $0.object === object }) {
                timers.append(Scheduled(object, schedule: schedule))
                schedule(nil)
            }
            return noErr
        }
    }

    fileprivate func remove(_ object: AnyObject) -> OSStatus {
        CMTimebase.lock.withLock {
            guard let index = timers.firstIndex(where: { $0.object === object }) else { return kCMTimebaseError_InvalidParameter }
            timers.remove(at: index)
            return noErr
        }
    }

    /// Sets when a timer fires; nil for now, whatever the rate.
    fileprivate func fire(_ object: AnyObject, at time: CMTime?) -> OSStatus {
        CMTimebase.lock.withLock {
            guard let timer = timers.first(where: { $0.object === object }) else { return kCMTimebaseError_InvalidParameter }
            timer.fireTime = time
            timer.due = nil
            if time == nil { timer.schedule(0) } else { set(timer, now: CMClock.hostTimeClock.time) }
            return noErr
        }
    }

    /// Schedules a timer by the rate and time as they are. It never fires
    /// while the timebase is stopped. One that has fired doesn't again until
    /// it's given another time.
    private func set(_ timer: Scheduled, now: CMTime) {
        guard let fireTime = timer.fireTime else { return }
        let host = Double(now.value)
        if let due = timer.due, due <= host {
            timer.fireTime = nil
            timer.due = nil
            return
        }
        let rate = totalRate
        guard fireTime.isNumeric, rate != 0, rate.isFinite else {
            timer.due = nil
            return timer.schedule(nil)
        }
        let delay = max(CMTime.difference(fireTime, CMTimebase.time(of: self, at: now)).seconds / rate, 0)
        timer.due = host + delay * 1e9
        timer.schedule(delay)
    }
}

// MARK: - Swift

extension CMTimebase {

    /// The errors its methods throw: an `NSError` in `NSOSStatusErrorDomain`
    /// with the status as its code.
    public struct Error: Sendable {
        public static var missingRequiredParameter: NSError { osStatusError(kCMTimebaseError_MissingRequiredParameter) }
        public static var invalidParameter: NSError { osStatusError(kCMTimebaseError_InvalidParameter) }
        public static var allocationFailed: NSError { osStatusError(kCMTimebaseError_AllocationFailed) }
        public static var timerIntervalTooShort: NSError { osStatusError(kCMTimebaseError_TimerIntervalTooShort) }
        public static var readOnly: NSError { osStatusError(kCMTimebaseError_ReadOnly) }
    }

    /// The keys of its notifications' information.
    public struct NotificationKey: RawRepresentable, Hashable, @unchecked Sendable {

        public var rawValue: CFString

        public init(rawValue: CFString) {
            self.rawValue = rawValue
        }

        /// The timebase's time at the change, as a dictionary.
        public static let eventTime = NotificationKey(rawValue: kCMTimebaseNotificationKey_EventTime)
    }

    public static let effectiveRateChanged = NSNotification.Name(kCMTimebaseNotification_EffectiveRateChanged as String)

    /// Posted when its time changes other than by going on.
    public static let timeJumped = NSNotification.Name(kCMTimebaseNotification_TimeJumped as String)

    public static var typeID: CFTypeID { CMTimebaseGetTypeID() }

    public var sourceTimebase: CMTimebase? { CMTimebase.lock.withLock { parent as? CMTimebase } }

    public var sourceClock: CMClock? { CMTimebase.lock.withLock { parent as? CMClock } }

    /// The clock or timebase it follows. Setting another keeps its time and
    /// its rate; one that follows it is not taken.
    public var source: any CMSyncProtocol {
        get { sourceTimebase ?? sourceClock ?? CMClock.hostTimeClock }
        set { _ = follow(newValue as AnyObject) }
    }

    /// The clock that all it follows comes to.
    public var ultimateSourceClock: CMClock {
        CMTimebase.lock.withLock { (parent as? CMTimebase)?.ultimateSourceClock ?? parent as? CMClock ?? .hostTimeClock }
    }

    @available(*, deprecated, renamed: "sourceTimebase")
    public var masterTimebase: CMTimebase? { sourceTimebase }

    @available(*, deprecated, renamed: "sourceClock")
    public var masterClock: CMClock? { sourceClock }

    @available(*, deprecated, renamed: "source")
    public var master: any CMSyncProtocol {
        get { source }
        set { source = newValue }
    }

    @available(*, deprecated, renamed: "ultimateSourceClock")
    public var ultimateMasterClock: CMClock { ultimateSourceClock }

    public var time: CMTime { CMTimebaseGetTime(self) }

    public func time(withTimescale timescale: CMTimeScale, rounding: CMTimeRoundingMethod = .default) -> CMTime {
        time.convertScale(timescale, method: rounding)
    }

    /// Makes its time now `time`, which must be a number.
    public func setTime(_ time: CMTime) throws {
        try check(CMTimebaseSetTime(self, time: time))
    }

    /// Makes its time `anchorTime` when its source's is `referenceTime`.
    public func setAnchorTime(_ anchorTime: CMTime, referenceTime: CMTime) throws {
        try check(CMTimebaseSetAnchorTime(self, timebaseTime: anchorTime, immediateSourceTime: referenceTime))
    }

    /// How fast it goes, as a multiple of its source's speed.
    public var rate: Double { CMTimebaseGetRate(self) }

    /// Both at one moment.
    public var timeAndRate: (time: CMTime, rate: Double) {
        CMTimebase.lock.withLock { (CMTimebase.time(of: self), ownRate) }
    }

    public func setRate(_ rate: Double) throws {
        try check(CMTimebaseSetRate(self, rate: rate))
    }

    public func setRateAndAnchorTime(rate: Double, anchorTime: CMTime, referenceTime: CMTime) throws {
        try check(CMTimebaseSetRateAndAnchorTime(self, rate: rate, anchorTime: anchorTime, immediateSourceTime: referenceTime))
    }

    /// How fast it goes as a multiple of its clock's speed.
    public var effectiveRate: Double { CMTimebaseGetEffectiveRate(self) }

    /// An interval a timer must have at least, for the timebase to set it.
    public static let veryLongTimeInterval: CFTimeInterval = 256 * 365 * 24 * 60 * 60

    public static let farFuture: CFAbsoluteTime = veryLongTimeInterval

    /// Takes over when a timer fires. It must repeat, at
    /// `veryLongTimeInterval` at least, and be in the run loop already.
    public func addTimer(_ timer: Timer, on runloop: RunLoop) throws {
        try check(CMTimebaseAddTimer(self, timer: timer, runloop: runloop))
    }

    public func removeTimer(_ timer: Timer) throws {
        try check(CMTimebaseRemoveTimer(self, timer: timer))
    }

    /// Makes a timer fire once, when the timebase comes to a time. It
    /// doesn't while the timebase is stopped.
    public func setTimerNextFireTime(_ timer: Timer, fireTime: CMTime) throws {
        try check(CMTimebaseSetTimerNextFireTime(self, timer: timer, fireTime: fireTime, flags: 0))
    }

    public func setTimerToFireImmediately(_ timer: Timer) throws {
        try check(CMTimebaseSetTimerToFireImmediately(self, timer: timer))
    }

    public func addTimer<T>(_ timer: T) throws where T: DispatchSourceTimer {
        try check(CMTimebaseAddTimerDispatchSource(self, timerSource: timer))
    }

    public func removeTimer<T>(_ timer: T) throws where T: DispatchSourceTimer {
        try check(CMTimebaseRemoveTimerDispatchSource(self, timerSource: timer))
    }

    public func setTimerNextFireTime<T>(_ timer: T, fireTime: CMTime) throws where T: DispatchSourceTimer {
        try check(CMTimebaseSetTimerDispatchSourceNextFireTime(self, timerSource: timer, fireTime: fireTime, flags: 0))
    }

    public func setTimerToFireImmediately<T>(_ timer: T) throws where T: DispatchSourceTimer {
        try check(CMTimebaseSetTimerDispatchSourceToFireImmediately(self, timerSource: timer))
    }
}

// MARK: - Functions

public func CMTimebaseGetTypeID() -> CFTypeID {
    CFTypeID(bitPattern: ObjectIdentifier(CMTimebase.self).hashValue)
}

public func CMTimebaseCreateWithSourceClock(
    allocator: CFAllocator?, sourceClock: CMClock, timebaseOut: UnsafeMutablePointer<CMTimebase?>
) -> OSStatus {
    timebaseOut.pointee = try? CMTimebase(sourceClock: sourceClock)
    return noErr
}

public func CMTimebaseCreateWithSourceTimebase(
    allocator: CFAllocator?, sourceTimebase: CMTimebase, timebaseOut: UnsafeMutablePointer<CMTimebase?>
) -> OSStatus {
    timebaseOut.pointee = try? CMTimebase(sourceTimebase: sourceTimebase)
    return noErr
}

@available(*, deprecated, renamed: "CMTimebaseCreateWithSourceClock(allocator:sourceClock:timebaseOut:)")
public func CMTimebaseCreateWithMasterClock(
    allocator: CFAllocator?, masterClock: CMClock, timebaseOut: UnsafeMutablePointer<CMTimebase?>
) -> OSStatus {
    CMTimebaseCreateWithSourceClock(allocator: allocator, sourceClock: masterClock, timebaseOut: timebaseOut)
}

@available(*, deprecated, renamed: "CMTimebaseCreateWithSourceTimebase(allocator:sourceTimebase:timebaseOut:)")
public func CMTimebaseCreateWithMasterTimebase(
    allocator: CFAllocator?, masterTimebase: CMTimebase, timebaseOut: UnsafeMutablePointer<CMTimebase?>
) -> OSStatus {
    CMTimebaseCreateWithSourceTimebase(allocator: allocator, sourceTimebase: masterTimebase, timebaseOut: timebaseOut)
}

public func CMTimebaseCopySource(_ timebase: CMTimebase) -> CMClockOrTimebase {
    CMTimebase.lock.withLock { timebase.parent }
}

public func CMTimebaseCopySourceTimebase(_ timebase: CMTimebase) -> CMTimebase? { timebase.sourceTimebase }

public func CMTimebaseCopySourceClock(_ timebase: CMTimebase) -> CMClock? { timebase.sourceClock }

public func CMTimebaseCopyUltimateSourceClock(_ timebase: CMTimebase) -> CMClock { timebase.ultimateSourceClock }

@available(*, deprecated, renamed: "CMTimebaseCopySource(_:)")
public func CMTimebaseCopyMaster(_ timebase: CMTimebase) -> CMClockOrTimebase { CMTimebaseCopySource(timebase) }

@available(*, deprecated, renamed: "CMTimebaseCopySourceTimebase(_:)")
public func CMTimebaseCopyMasterTimebase(_ timebase: CMTimebase) -> CMTimebase? { timebase.sourceTimebase }

@available(*, deprecated, renamed: "CMTimebaseCopySourceClock(_:)")
public func CMTimebaseCopyMasterClock(_ timebase: CMTimebase) -> CMClock? { timebase.sourceClock }

@available(*, deprecated, renamed: "CMTimebaseCopyUltimateSourceClock(_:)")
public func CMTimebaseCopyUltimateMasterClock(_ timebase: CMTimebase) -> CMClock { timebase.ultimateSourceClock }

@available(*, deprecated, renamed: "CMTimebaseCopySource(_:)")
public func CMTimebaseGetMaster(_ timebase: CMTimebase) -> CMClockOrTimebase? { CMTimebaseCopySource(timebase) }

@available(*, deprecated, renamed: "CMTimebaseCopySourceTimebase(_:)")
public func CMTimebaseGetMasterTimebase(_ timebase: CMTimebase) -> CMTimebase? { timebase.sourceTimebase }

@available(*, deprecated, renamed: "CMTimebaseCopySourceClock(_:)")
public func CMTimebaseGetMasterClock(_ timebase: CMTimebase) -> CMClock? { timebase.sourceClock }

@available(*, deprecated, renamed: "CMTimebaseCopyUltimateSourceClock(_:)")
public func CMTimebaseGetUltimateMasterClock(_ timebase: CMTimebase) -> CMClock? { timebase.ultimateSourceClock }

@discardableResult
public func CMTimebaseSetSourceClock(_ timebase: CMTimebase, _ newSourceClock: CMClock) -> OSStatus {
    timebase.follow(newSourceClock)
}

@discardableResult
public func CMTimebaseSetSourceTimebase(_ timebase: CMTimebase, _ newSourceTimebase: CMTimebase) -> OSStatus {
    timebase.follow(newSourceTimebase)
}

@available(*, deprecated, renamed: "CMTimebaseSetSourceClock(_:_:)")
@discardableResult
public func CMTimebaseSetMasterClock(_ timebase: CMTimebase, _ newMasterClock: CMClock) -> OSStatus {
    timebase.follow(newMasterClock)
}

@available(*, deprecated, renamed: "CMTimebaseSetSourceTimebase(_:_:)")
@discardableResult
public func CMTimebaseSetMasterTimebase(_ timebase: CMTimebase, _ newMasterTimebase: CMTimebase) -> OSStatus {
    timebase.follow(newMasterTimebase)
}

public func CMTimebaseGetTime(_ timebase: CMTimebase) -> CMTime {
    CMTimebase.lock.withLock { CMTimebase.time(of: timebase) }
}

public func CMTimebaseGetTimeWithTimeScale(_ timebase: CMTimebase, timescale: CMTimeScale, method: CMTimeRoundingMethod) -> CMTime {
    timebase.time(withTimescale: timescale, rounding: method)
}

public func CMTimebaseGetRate(_ timebase: CMTimebase) -> Float64 {
    CMTimebase.lock.withLock { timebase.ownRate }
}

public func CMTimebaseGetEffectiveRate(_ timebase: CMTimebase) -> Float64 {
    CMTimebase.lock.withLock { timebase.totalRate }
}

public func CMTimebaseGetTimeAndRate(
    _ timebase: CMTimebase, timeOut: UnsafeMutablePointer<CMTime>?, rateOut: UnsafeMutablePointer<Float64>?
) -> OSStatus {
    let (time, rate) = timebase.timeAndRate
    timeOut?.pointee = time
    rateOut?.pointee = rate
    return noErr
}

@discardableResult
public func CMTimebaseSetTime(_ timebase: CMTimebase, time: CMTime) -> OSStatus {
    guard time.isNumeric else { return kCMTimebaseError_MissingRequiredParameter }
    return timebase.set(rate: nil, anchor: time, reference: nil)
}

@discardableResult
public func CMTimebaseSetRate(_ timebase: CMTimebase, rate: Float64) -> OSStatus {
    timebase.set(rate: rate, anchor: nil, reference: nil)
}

@discardableResult
public func CMTimebaseSetAnchorTime(_ timebase: CMTimebase, timebaseTime: CMTime, immediateSourceTime: CMTime) -> OSStatus {
    guard timebaseTime.isValid, immediateSourceTime.isValid else { return kCMTimebaseError_InvalidParameter }
    return timebase.set(rate: nil, anchor: timebaseTime, reference: immediateSourceTime)
}

@discardableResult
public func CMTimebaseSetRateAndAnchorTime(
    _ timebase: CMTimebase, rate: Float64, anchorTime timebaseTime: CMTime, immediateSourceTime: CMTime
) -> OSStatus {
    guard timebaseTime.isValid, immediateSourceTime.isValid else { return kCMTimebaseError_InvalidParameter }
    return timebase.set(rate: rate, anchor: timebaseTime, reference: immediateSourceTime)
}

@available(*, deprecated, renamed: "CMTimebaseSetAnchorTime(_:timebaseTime:immediateSourceTime:)")
public func CMTimebaseSetAnchorTime(_ timebase: CMTimebase, timebaseTime: CMTime, immediateMasterTime: CMTime) {
    CMTimebaseSetAnchorTime(timebase, timebaseTime: timebaseTime, immediateSourceTime: immediateMasterTime)
}

@available(*, deprecated, renamed: "CMTimebaseSetRateAndAnchorTime(_:rate:anchorTime:immediateSourceTime:)")
public func CMTimebaseSetRateAndAnchorTime(_ timebase: CMTimebase, rate: Double, anchorTime: CMTime, immediateMasterTime: CMTime) {
    CMTimebaseSetRateAndAnchorTime(timebase, rate: rate, anchorTime: anchorTime, immediateSourceTime: immediateMasterTime)
}

public func CMTimebaseNotificationBarrier(_ timebase: CMTimebase) -> OSStatus {
    try? timebase.notificationBarrier()
    return noErr
}

// MARK: Timers

/// Takes over when a timer fires. It must repeat, at
/// `CMTimebase.veryLongTimeInterval` at least, and be in the run loop
/// already.
@discardableResult
public func CMTimebaseAddTimer(_ timebase: CMTimebase, timer: CFRunLoopTimer, runloop: CFRunLoop) -> OSStatus {
    guard timer.timeInterval >= CMTimebase.veryLongTimeInterval else { return kCMTimebaseError_TimerIntervalTooShort }
    return timebase.add(timer) { [weak timer] delay in
        timer?.fireDate = delay.map { Date(timeIntervalSinceNow: $0) } ?? Date(timeIntervalSinceReferenceDate: CMTimebase.farFuture)
        // The loop may be asleep until what was the next timer.
        if runloop !== RunLoop.current { runloop.perform {} }
    }
}

@discardableResult
public func CMTimebaseRemoveTimer(_ timebase: CMTimebase, timer: CFRunLoopTimer) -> OSStatus {
    timebase.remove(timer)
}

/// `flags` must be 0.
@discardableResult
public func CMTimebaseSetTimerNextFireTime(_ timebase: CMTimebase, timer: CFRunLoopTimer, fireTime: CMTime, flags: UInt32) -> OSStatus {
    timebase.fire(timer, at: fireTime)
}

@discardableResult
public func CMTimebaseSetTimerToFireImmediately(_ timebase: CMTimebase, timer: CFRunLoopTimer) -> OSStatus {
    timebase.fire(timer, at: nil)
}

@discardableResult
public func CMTimebaseAddTimerDispatchSource(_ timebase: CMTimebase, timerSource: dispatch_source_t) -> OSStatus {
    guard let timer = timerSource as? any DispatchSourceTimer else { return kCMTimebaseError_InvalidParameter }
    return timebase.add(timerSource as AnyObject) { delay in
        timer.schedule(deadline: delay.map { .now() + min($0, 1e9) } ?? .distantFuture, leeway: .nanoseconds(0))
    }
}

@discardableResult
public func CMTimebaseRemoveTimerDispatchSource(_ timebase: CMTimebase, timerSource: dispatch_source_t) -> OSStatus {
    timebase.remove(timerSource as AnyObject)
}

/// `flags` must be 0.
@discardableResult
public func CMTimebaseSetTimerDispatchSourceNextFireTime(
    _ timebase: CMTimebase, timerSource: dispatch_source_t, fireTime: CMTime, flags: UInt32
) -> OSStatus {
    timebase.fire(timerSource as AnyObject, at: fireTime)
}

@discardableResult
public func CMTimebaseSetTimerDispatchSourceToFireImmediately(_ timebase: CMTimebase, timerSource: dispatch_source_t) -> OSStatus {
    timebase.fire(timerSource as AnyObject, at: nil)
}
