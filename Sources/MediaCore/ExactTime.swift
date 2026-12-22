/// A time, or a ratio of two, as a fraction of 128-bit whole numbers: what a
/// timeline counts in, so that cutting and stretching never round.
///
/// `MediaTime`'s scale has 31 bits, which a stretch by 7/11 of a third of a
/// frame soon needs more than. 128 hold several such in a row; past them,
/// a result is rounded to a trillionth of a second.
package struct ExactTime: Hashable, Comparable, Sendable {

    /// In lowest terms, with a positive denominator, so equal times are the
    /// same.
    package let numerator: Int128
    package let denominator: Int128

    package static let zero = ExactTime(reduced: 0, 1)
    package static let one = ExactTime(reduced: 1, 1)

    private init(reduced numerator: Int128, _ denominator: Int128) {
        self.numerator = numerator
        self.denominator = denominator
    }

    /// `denominator` is positive.
    package init(_ numerator: Int128, _ denominator: Int128) {
        let divisor = ExactTime.gcd(numerator, denominator)
        self.init(reduced: numerator / divisor, denominator / divisor)
    }

    /// Nil for a time that isn't a number.
    package init?(_ time: MediaTime) {
        guard time.isNumeric, time.timescale > 0 else { return nil }
        self.init(Int128(time.value), Int128(time.timescale))
    }

    /// The time, exact when a `MediaTime` scale can hold it, and otherwise
    /// to the nearest billionth of a second, marked as rounded.
    package var mediaTime: MediaTime { mediaTime(rounding: .nearest) }

    /// The time, rounded as asked where no `MediaTime` scale can hold it.
    package func mediaTime(rounding: Rounding) -> MediaTime {
        if denominator <= Int128(Int32.max), let value = Int64(exactly: numerator) {
            return MediaTime(value: value, timescale: Int32(denominator))
        }
        var scale: Int32 = 1_000_000_000
        while scale > 0 {
            if let value = Int64(exactly: scaled(to: Int128(scale), rounding)) {
                var time = MediaTime(value: value, timescale: scale)
                time.hasBeenRounded = true
                return time
            }
            scale /= 2
        }
        return numerator < 0 ? .negativeInfinity : .positiveInfinity
    }

    package var seconds: Double {
        // The whole part apart, which a large fraction would lose.
        let (whole, rest) = numerator.quotientAndRemainder(dividingBy: denominator)
        return Double(whole) + Double(rest) / Double(denominator)
    }

    package enum Rounding {
        case down, nearest, up
    }

    /// How many units of `1 / scale` it is, rounded as asked.
    package func scaled(to scale: Int128, _ rounding: Rounding) -> Int128 {
        let (whole, rest) = ExactTime.floor(numerator, denominator)
        let (product, overflow) = rest.multipliedReportingOverflow(by: scale)
        let fraction: Int128
        if overflow {
            fraction = Int128((Double(rest) / Double(denominator) * Double(scale)).rounded())
        } else {
            let (units, left) = ExactTime.floor(product, denominator)
            switch rounding {
            case .down: fraction = units
            case .nearest: fraction = left >= denominator - left ? units + 1 : units
            case .up: fraction = left > 0 ? units + 1 : units
            }
        }
        return whole * scale + fraction
    }

    // MARK: Arithmetic

    package static func + (a: ExactTime, b: ExactTime) -> ExactTime {
        let divisor = gcd(a.denominator, b.denominator)
        let (left, first) = a.numerator.multipliedReportingOverflow(by: b.denominator / divisor)
        let (right, second) = b.numerator.multipliedReportingOverflow(by: a.denominator / divisor)
        let (sum, third) = left.addingReportingOverflow(right)
        let (denominator, fourth) = (a.denominator / divisor).multipliedReportingOverflow(by: b.denominator)
        guard !first, !second, !third, !fourth else { return a.rounded + b.rounded }
        return ExactTime(sum, denominator)
    }

    package static prefix func - (a: ExactTime) -> ExactTime {
        ExactTime(reduced: -a.numerator, a.denominator)
    }

    package static func - (a: ExactTime, b: ExactTime) -> ExactTime {
        a + -b
    }

    package static func * (a: ExactTime, b: ExactTime) -> ExactTime {
        let first = gcd(a.numerator, b.denominator), second = gcd(b.numerator, a.denominator)
        let (numerator, over) = (a.numerator / first).multipliedReportingOverflow(by: b.numerator / second)
        let (denominator, under) = (a.denominator / second).multipliedReportingOverflow(by: b.denominator / first)
        guard !over, !under else { return a.rounded * b.rounded }
        return ExactTime(numerator, denominator)
    }

    /// `b` isn't zero.
    package static func / (a: ExactTime, b: ExactTime) -> ExactTime {
        a * (b.numerator < 0 ? ExactTime(reduced: -b.denominator, -b.numerator) : ExactTime(reduced: b.denominator, b.numerator))
    }

    /// To a trillionth, when 128 bits have run out.
    private var rounded: ExactTime {
        let scale: Int128 = 1_000_000_000_000
        guard denominator > scale else { return self }
        return ExactTime(scaled(to: scale, .nearest), scale)
    }

    // MARK: Comparing

    package static func < (a: ExactTime, b: ExactTime) -> Bool {
        // By their whole parts, and then by what's left turned over, as
        // products of the two may not fit.
        var (a, b) = ((a.numerator, a.denominator), (b.numerator, b.denominator))
        while true {
            let (first, left) = floor(a.0, a.1), (second, right) = floor(b.0, b.1)
            if first != second { return first < second }
            if right == 0 { return false }
            if left == 0 { return true }
            (a, b) = ((b.1, right), (a.1, left))
        }
    }

    private static func floor(_ numerator: Int128, _ denominator: Int128) -> (Int128, Int128) {
        let (quotient, remainder) = numerator.quotientAndRemainder(dividingBy: denominator)
        return remainder < 0 ? (quotient - 1, remainder + denominator) : (quotient, remainder)
    }

    /// At least 1.
    private static func gcd(_ a: Int128, _ b: Int128) -> Int128 {
        var (a, b) = (a.magnitude, b.magnitude)
        while b != 0 { (a, b) = (b, a % b) }
        return max(Int128(a), 1)
    }
}
