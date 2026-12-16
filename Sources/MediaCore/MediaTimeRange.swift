/// A stretch of media time: where it starts and how long it lasts. It
/// includes its start and not its end.
public struct MediaTimeRange: Hashable, Sendable {

    public var start: MediaTime

    public var duration: MediaTime

    public init(start: MediaTime, duration: MediaTime) {
        self.start = start
        self.duration = duration
    }

    /// From `start` up to `end`; invalid if that's before it, or has an
    /// epoch where `start` has none.
    public init(start: MediaTime, end: MediaTime) {
        let duration = end - start
        guard start.isValid, end >= start, !duration.isNumeric || duration.epoch == 0 else {
            self = .invalid
            return
        }
        self.init(start: start, duration: duration)
    }

    public static let zero = MediaTimeRange(start: .zero, duration: .zero)

    public static let invalid = MediaTimeRange(start: .invalid, duration: .invalid)

    /// From the start of time on, without end.
    public static let everything = MediaTimeRange(start: .negativeInfinity, duration: .positiveInfinity)

    /// The first time after the range. One of everything has none: an
    /// invalid time, which is after all others. Nor has one whose duration
    /// has an epoch.
    public var end: MediaTime { duration.isNumeric && duration.epoch != 0 ? .invalid : start + duration }

    /// Whether its start and duration are valid, and the duration isn't a
    /// negative number or one with an epoch.
    public var isValid: Bool {
        start.isValid && duration.isValid && !(duration.isNumeric && (duration.value < 0 || duration.epoch != 0))
    }

    /// Whether it's valid and holds no time.
    public var isEmpty: Bool { isValid && duration.isNumeric && duration.value == 0 }

    /// Whether `time` falls in it: at or after its start, and before its
    /// end.
    public func contains(_ time: MediaTime) -> Bool {
        time.isValid && start <= time && time < end
    }

    /// Whether all of `range` falls in it. An empty one at its end doesn't.
    public func contains(_ range: MediaTimeRange) -> Bool {
        let end = end, otherEnd = range.end
        return range.start.isValid && start.epoch == range.start.epoch
            && start <= range.start && range.start < end && start <= otherEnd && otherEnd <= end
    }

    /// What the two have in common: no time at zero when they don't meet,
    /// and an invalid range when their starts have different epochs.
    public func intersection(_ other: MediaTimeRange) -> MediaTimeRange {
        guard start.epoch == other.start.epoch else { return .invalid }
        let start = MediaTime.later(other.start, self.start)
        let end = MediaTime.earlier(other.end, self.end)
        guard end > start else { return .zero }
        return MediaTimeRange(start: start, duration: end - start)
    }

    /// The smallest range holding both; invalid when their starts have
    /// different epochs.
    public func union(_ other: MediaTimeRange) -> MediaTimeRange {
        guard start.epoch == other.start.epoch else { return .invalid }
        let start = MediaTime.earlier(other.start, self.start)
        let end = MediaTime.later(other.end, self.end)
        return MediaTimeRange(start: start, duration: end - start)
    }
}

extension MediaTimeRange: CustomStringConvertible {

    public var description: String { "[\(start), \(end))" }
}

extension MediaTime {

    /// The first of two times, or `a` if they're equal.
    package static func earlier(_ a: MediaTime, _ b: MediaTime) -> MediaTime { a <= b ? a : b }

    /// The last of two times, or `a` if they're equal.
    package static func later(_ a: MediaTime, _ b: MediaTime) -> MediaTime { a >= b ? a : b }
}
