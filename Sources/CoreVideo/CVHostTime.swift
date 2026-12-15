// The machine's clock, as `AudioTimeStamp`'s host times count it: Linux's
// monotonic one, in nanoseconds.

@discardableResult
public func CVGetCurrentHostTime() -> UInt64 {
    var now = timespec()
    clock_gettime(CLOCK_MONOTONIC, &now)
    return UInt64(now.tv_sec) * 1_000_000_000 + UInt64(now.tv_nsec)
}

/// The host clock's units in a second.
@discardableResult
public func CVGetHostClockFrequency() -> Double {
    1_000_000_000
}

/// The fewest units the host clock goes up by.
@discardableResult
public func CVGetHostClockMinimumTimeDelta() -> UInt32 {
    var resolution = timespec()
    clock_getres(CLOCK_MONOTONIC, &resolution)
    return UInt32(clamping: max(resolution.tv_nsec, 1))
}
