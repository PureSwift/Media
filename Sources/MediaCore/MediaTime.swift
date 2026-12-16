/// A point or length in media time: a whole number of units, `value`, of
/// `1 / timescale` seconds each. A frame of 30 fps video is `1/30`, and
/// 48 kHz audio counts in `1/48000`.
///
/// Times are exact: `1/2` equals `2/4`, adding times of different scales
/// keeps them exact when it can, and a conversion to another scale rounds
/// only as asked. They add up, compare and round as Apple's `CMTime` does.
/// Besides numbers, a time can be positive or negative
/// infinity, indefinite (a live stream's duration), or invalid (nothing
/// known).
public struct MediaTime: Sendable {

    /// What kind of time this is.
    public enum Kind: Hashable, Sendable {
        /// `value / timescale` seconds.
        case numeric
        case positiveInfinity
        case negativeInfinity
        /// A time that exists but isn't known, as a live stream's duration.
        case indefinite
        /// No time at all.
        case invalid
    }

    /// The number of units. Meaningful only for numeric times.
    public var value: Int64

    /// The units per second. Positive for numeric times.
    public var timescale: Int32

    public var kind: Kind

    /// Whether arithmetic or a conversion rounded on the way to this time.
    public var hasBeenRounded: Bool

    /// Which run of the timeline a number belongs to: a loop's second pass
    /// starts over with a higher epoch. Numbers of a later epoch come after
    /// all those of an earlier one. Nearly every time's is 0.
    public var epoch: Int64

    /// `value / timescale` seconds; invalid if `timescale` isn't positive.
    public init(value: Int64, timescale: Int32) {
        guard timescale > 0 else {
            self = .invalid
            return
        }
        self.value = value
        self.timescale = timescale
        self.kind = .numeric
        self.hasBeenRounded = false
        self.epoch = 0
    }

    /// The nearest time to `seconds` in units of `1 / timescale`; infinite
    /// or invalid for infinite or NaN seconds.
    public init(seconds: Double, timescale: Int32) {
        guard timescale > 0, !seconds.isNaN else {
            self = .invalid
            return
        }
        guard seconds.isFinite else {
            self = seconds > 0 ? .positiveInfinity : .negativeInfinity
            return
        }
        let scaled = (seconds * Double(timescale)).rounded()
        guard scaled.magnitude < 0x1p63 else {
            self = scaled > 0 ? .positiveInfinity : .negativeInfinity
            return
        }
        self.init(value: Int64(scaled), timescale: timescale)
        hasBeenRounded = scaled != seconds * Double(timescale)
    }

    private init(kind: Kind) {
        self.value = 0
        self.timescale = 0
        self.kind = kind
        self.hasBeenRounded = false
        self.epoch = 0
    }

    public static let zero = MediaTime(value: 0, timescale: 1)
    public static let invalid = MediaTime(kind: .invalid)
    public static let indefinite = MediaTime(kind: .indefinite)
    public static let positiveInfinity = MediaTime(kind: .positiveInfinity)
    public static let negativeInfinity = MediaTime(kind: .negativeInfinity)

    public var isValid: Bool { kind != .invalid }
    public var isNumeric: Bool { kind == .numeric }
    public var isIndefinite: Bool { kind == .indefinite }
    public var isInfinite: Bool { kind == .positiveInfinity || kind == .negativeInfinity }

    /// The time in seconds: infinite for infinities, NaN when it isn't a
    /// number.
    public var seconds: Double {
        switch kind {
        case .numeric: Double(value) / Double(timescale)
        case .positiveInfinity: .infinity
        case .negativeInfinity: -.infinity
        case .indefinite, .invalid: .nan
        }
    }
}

// MARK: - Converting

extension MediaTime {

    /// How a time that falls between two units goes to one of them.
    public enum Rounding: Hashable, Sendable {
        /// To the nearer, and away from zero when it's halfway.
        case halfAwayFromZero
        case towardZero
        case awayFromZero
        case towardPositiveInfinity
        case towardNegativeInfinity
    }

    /// The time in units of `1 / timescale`, rounded as asked when it falls
    /// between two of them. Times that aren't numbers keep their kind; an
    /// invalid scale makes an invalid time, and a value too large for the
    /// scale an infinity.
    public func converted(to timescale: Int32, rounding: Rounding = .halfAwayFromZero) -> MediaTime {
        guard isNumeric else { return self }
        guard timescale > 0, self.timescale > 0 else { return .invalid }
        guard timescale != self.timescale else { return self }
        guard let (scaled, exact) = MediaTime.scale(value, by: Int64(timescale), over: Int64(self.timescale), rounding: rounding) else {
            return value < 0 ? .negativeInfinity : .positiveInfinity
        }
        var time = MediaTime(value: scaled, timescale: timescale)
        time.hasBeenRounded = hasBeenRounded || !exact
        time.epoch = epoch
        return time
    }

    /// `value * multiplier / divisor`, rounded, and whether it was exact;
    /// nil if it doesn't fit 64 bits. `divisor` is positive.
    package static func scale(_ value: Int64, by multiplier: Int64, over divisor: Int64, rounding: Rounding) -> (Int64, Bool)? {
        let product = value.multipliedFullWidth(by: multiplier)
        let negative = product.high < 0
        // The magnitude, divided as unsigned 128 bits.
        var high = UInt64(bitPattern: product.high), low = product.low
        if negative {
            low = ~low &+ 1
            high = ~high &+ (low == 0 ? 1 : 0)
        }
        let divisor = UInt64(divisor)
        guard high < divisor else { return nil }
        let (quotient, remainder) = divisor.dividingFullWidth((high, low))
        var magnitude = quotient
        if remainder != 0 {
            let up: Bool = switch rounding {
            case .halfAwayFromZero: remainder >= divisor - remainder
            case .towardZero: false
            case .awayFromZero: true
            case .towardPositiveInfinity: !negative
            case .towardNegativeInfinity: negative
            }
            if up { magnitude += 1 }
        }
        if negative {
            guard magnitude <= UInt64(Int64.max) + 1 else { return nil }
            return (magnitude == UInt64(Int64.max) + 1 ? Int64.min : -Int64(magnitude), remainder == 0)
        }
        guard magnitude <= UInt64(Int64.max) else { return nil }
        return (Int64(magnitude), remainder == 0)
    }
}

// MARK: - Arithmetic

extension MediaTime {

    package static func gcd(_ a: Int64, _ b: Int64) -> Int64 {
        var (a, b) = (a.magnitude, b.magnitude)
        while b != 0 { (a, b) = (b, a % b) }
        return Int64(a)
    }

    /// The sum. Infinities absorb numbers and indefinite times, and
    /// indefinite times numbers; opposite infinities, and anything with an
    /// invalid time, make an invalid time. It's in the smallest scale that
    /// holds both exactly, or else in billionths of a second, or in half as
    /// many units until it fits. One too large for any is an infinity.
    public static func + (lhs: MediaTime, rhs: MediaTime) -> MediaTime {
        if let special = specialSum(lhs, rhs) { return special }
        return numericSum(lhs, rhs, negating: false)
    }

    /// The sum if either isn't a number; nil if both are.
    private static func specialSum(_ a: MediaTime, _ b: MediaTime) -> MediaTime? {
        switch (a.kind, b.kind) {
        case (.numeric, .numeric): nil
        case (.invalid, _), (_, .invalid): .invalid
        case (.positiveInfinity, .negativeInfinity), (.negativeInfinity, .positiveInfinity): .invalid
        case (.positiveInfinity, _), (_, .positiveInfinity): .positiveInfinity
        case (.negativeInfinity, _), (_, .negativeInfinity): .negativeInfinity
        case (.indefinite, _), (_, .indefinite): .indefinite
        }
    }

    /// The sum of two numbers, or their difference.
    private static func numericSum(_ a: MediaTime, _ b: MediaTime, negating: Bool) -> MediaTime {
        // Numbers of two epochs can't be added. One that has none is a
        // length, and so is what two of the same epoch make.
        guard a.epoch == b.epoch || a.epoch == 0 || b.epoch == 0 else { return .invalid }
        let epoch = a.epoch == b.epoch ? 0 : a.epoch == 0 ? b.epoch : a.epoch
        let rounded = a.hasBeenRounded || b.hasBeenRounded

        // What's added to nothing keeps its scale, as does what nothing is
        // taken from.
        if a.value == 0, !(negating && (b.value == 0 || b.value == .min)) {
            var sum = b
            if negating { sum.value = -b.value }
            sum.epoch = epoch
            sum.hasBeenRounded = rounded
            return sum
        }
        if b.value == 0 {
            var sum = a
            sum.epoch = epoch
            sum.hasBeenRounded = rounded
            return sum
        }

        guard a.timescale > 0, b.timescale > 0 else { return .invalid }
        let multiple = Int64(a.timescale) / gcd(Int64(a.timescale), Int64(b.timescale)) * Int64(b.timescale)
        var timescale = multiple <= Int64(Int32.max) ? Int32(multiple) : 1_000_000_000
        while timescale > 0 {
            let x = a.converted(to: timescale), y = b.converted(to: timescale)
            if x.isNumeric, y.isNumeric {
                let (value, overflow) = negating ? x.value.subtractingReportingOverflow(y.value) : x.value.addingReportingOverflow(y.value)
                if !overflow {
                    var sum = MediaTime(value: value, timescale: timescale)
                    sum.epoch = epoch
                    sum.hasBeenRounded = x.hasBeenRounded || y.hasBeenRounded
                    return sum
                }
            }
            timescale /= 2
        }
        let seconds = negating ? a.seconds - b.seconds : a.seconds + b.seconds
        return seconds < 0 ? .negativeInfinity : .positiveInfinity
    }

    public static prefix func - (time: MediaTime) -> MediaTime {
        switch time.kind {
        case .numeric:
            guard time.value != .min else { return .positiveInfinity }
            var negated = time
            negated.value = -time.value
            return negated
        case .positiveInfinity: return .negativeInfinity
        case .negativeInfinity: return .positiveInfinity
        case .indefinite, .invalid: return time
        }
    }

    public static func - (lhs: MediaTime, rhs: MediaTime) -> MediaTime {
        if let special = specialSum(lhs, rhs.isNumeric ? rhs : -rhs) { return special }
        return numericSum(lhs, rhs, negating: true)
    }

    public static func += (lhs: inout MediaTime, rhs: MediaTime) {
        lhs = lhs + rhs
    }

    public static func -= (lhs: inout MediaTime, rhs: MediaTime) {
        lhs = lhs - rhs
    }

    /// The time `multiplier` times over, in the same scale.
    public static func * (lhs: MediaTime, multiplier: Int64) -> MediaTime {
        switch lhs.kind {
        case .numeric:
            let (product, overflow) = lhs.value.multipliedReportingOverflow(by: multiplier)
            guard !overflow else { return (lhs.value < 0) != (multiplier < 0) ? .negativeInfinity : .positiveInfinity }
            var time = lhs
            time.value = product
            return time
        case .positiveInfinity, .negativeInfinity:
            if multiplier == 0 { return .invalid }
            return multiplier < 0 ? -lhs : lhs
        case .indefinite, .invalid:
            return lhs
        }
    }
}

// MARK: - Comparing

extension MediaTime: Comparable, Hashable {

    /// Times compare by what they mean, whatever their scales: negative
    /// infinity, then numbers, by their epochs first, indefinite times,
    /// positive infinity and invalid times, which equal each other.
    public static func < (lhs: MediaTime, rhs: MediaTime) -> Bool {
        compare(lhs, rhs) < 0
    }

    public static func == (lhs: MediaTime, rhs: MediaTime) -> Bool {
        compare(lhs, rhs) == 0
    }

    /// -1, 0 or 1.
    package static func compare(_ lhs: MediaTime, _ rhs: MediaTime) -> Int {
        func rank(_ kind: Kind) -> Int {
            switch kind {
            case .negativeInfinity: 0
            case .numeric: 1
            case .indefinite: 2
            case .positiveInfinity: 3
            case .invalid: 4
            }
        }
        let ranks = (rank(lhs.kind), rank(rhs.kind))
        guard ranks.0 == 1, ranks.1 == 1 else { return ranks.0 < ranks.1 ? -1 : ranks.0 > ranks.1 ? 1 : 0 }
        guard lhs.epoch == rhs.epoch else { return lhs.epoch < rhs.epoch ? -1 : 1 }
        // a/b against c/d: a*d against c*b, exactly.
        let left = lhs.value.multipliedFullWidth(by: Int64(rhs.timescale))
        let right = rhs.value.multipliedFullWidth(by: Int64(lhs.timescale))
        if left.high != right.high { return left.high < right.high ? -1 : 1 }
        if left.low != right.low { return left.low < right.low ? -1 : 1 }
        return 0
    }

    /// Equal times hash alike: a number by its value in lowest terms.
    public func hash(into hasher: inout Hasher) {
        hasher.combine(kind)
        guard isNumeric else { return }
        hasher.combine(epoch)
        let divisor = max(MediaTime.gcd(value, Int64(timescale)), 1)
        hasher.combine(value / divisor)
        hasher.combine(Int64(timescale) / divisor)
    }
}

extension MediaTime: CustomStringConvertible {

    public var description: String {
        switch kind {
        case .numeric: "\(value)/\(timescale)\(hasBeenRounded ? " (rounded)" : "")"
        case .positiveInfinity: "+infinity"
        case .negativeInfinity: "-infinity"
        case .indefinite: "indefinite"
        case .invalid: "invalid"
        }
    }
}
