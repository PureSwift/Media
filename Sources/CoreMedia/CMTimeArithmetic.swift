import Foundation

// What Apple's functions of times give for infinities, indefinite times and
// times too large for their scale, where MediaCore's operators differ.

extension MediaTime {

    /// Apple's order: an indefinite time is before positive infinity.
    private static func rank(_ kind: Kind) -> Int {
        switch kind {
        case .negativeInfinity: 0
        case .numeric: 1
        case .indefinite: 2
        case .positiveInfinity: 3
        case .invalid: 4
        }
    }

    static func appleCompare(_ a: CMTime, _ b: CMTime) -> Int32 {
        guard a.isNumeric, b.isNumeric else {
            let (a, b) = (rank(a.kind), rank(b.kind))
            return a < b ? -1 : a > b ? 1 : 0
        }
        return a < b ? -1 : a == b ? 0 : 1
    }

    static func earlier(_ a: CMTime, _ b: CMTime) -> CMTime { appleCompare(a, b) <= 0 ? a : b }

    static func later(_ a: CMTime, _ b: CMTime) -> CMTime { appleCompare(a, b) >= 0 ? a : b }

    static func sum(_ a: CMTime, _ b: CMTime) -> CMTime {
        switch (a.kind, b.kind) {
        case (.invalid, _), (_, .invalid): return .invalid
        case (.positiveInfinity, .negativeInfinity), (.negativeInfinity, .positiveInfinity): return .invalid
        case (.positiveInfinity, _), (_, .positiveInfinity): return .positiveInfinity
        case (.negativeInfinity, _), (_, .negativeInfinity): return .negativeInfinity
        case (.indefinite, _), (_, .indefinite): return .indefinite
        case (.numeric, .numeric): break
        }
        guard a.epoch == b.epoch || a.epoch == 0 || b.epoch == 0 else { return .invalid }
        let multiple = Int64(a.timescale) / gcd(Int64(a.timescale), Int64(b.timescale)) * Int64(b.timescale)
        let exact = multiple <= Int64(Int32.max)
        var timescale = exact ? Int32(multiple) : 1_000_000_000
        var rounded = a.hasBeenRounded || b.hasBeenRounded || !exact
        while timescale > 0 {
            let x = a.converted(to: timescale), y = b.converted(to: timescale)
            if x.isNumeric, y.isNumeric {
                let (value, overflow) = x.value.addingReportingOverflow(y.value)
                if !overflow {
                    var sum = CMTime(value: value, timescale: timescale)
                    sum.hasBeenRounded = rounded
                    sum.epoch = a.epoch == 0 ? b.epoch : a.epoch
                    return sum
                }
            }
            rounded = true
            timescale /= 2
        }
        return a.value < 0 ? .negativeInfinity : .positiveInfinity
    }

    static func difference(_ a: CMTime, _ b: CMTime) -> CMTime {
        var negated = b
        switch b.kind {
        case .positiveInfinity: negated.kind = .negativeInfinity
        case .negativeInfinity: negated.kind = .positiveInfinity
        case .numeric: negated.value = b.value == .min ? .max : -b.value
        case .indefinite, .invalid: break
        }
        var result = sum(a, negated)
        if a.isNumeric, b.isNumeric, a.epoch == b.epoch { result.epoch = 0 }
        return result
    }

    /// An infinity's, with its sign changed for a negative multiplier.
    private func signed(_ negative: Bool) -> CMTime {
        switch kind {
        case .positiveInfinity: negative ? .negativeInfinity : .positiveInfinity
        case .negativeInfinity: negative ? .positiveInfinity : .negativeInfinity
        case .numeric: (value < 0) != negative ? .negativeInfinity : .positiveInfinity
        case .indefinite, .invalid: self
        }
    }

    func multiplied(by multiplier: Int64) -> CMTime {
        guard isNumeric else { return signed(multiplier < 0) }
        return ratio(Int128(value) * Int128(multiplier), over: Int128(timescale), preferring: timescale, exact: true)
    }

    /// `numerator / denominator` seconds in `preferred` units, or in half as
    /// many until it fits; `exact` unless that rounds.
    private func ratio(_ numerator: Int128, over denominator: Int128, preferring preferred: Int32, exact: Bool) -> CMTime {
        var timescale = preferred, rounded = hasBeenRounded || !exact
        while timescale > 0 {
            let (whole, overflow) = numerator.multipliedReportingOverflow(by: Int128(timescale))
            let half = denominator / 2
            let scaled = whole < 0 ? (whole - half) / denominator : (whole + half) / denominator
            if !overflow, let value = Int64(exactly: scaled) {
                var time = CMTime(value: value, timescale: timescale)
                time.hasBeenRounded = rounded
                time.epoch = epoch
                return time
            }
            rounded = true
            timescale /= 2
        }
        return numerator < 0 ? .negativeInfinity : .positiveInfinity
    }

    func multiplied(by multiplier: Double) -> CMTime {
        switch kind {
        case .indefinite, .invalid: return self
        case .positiveInfinity, .negativeInfinity: return signed(!(multiplier >= 0))
        case .numeric: break
        }
        guard !multiplier.isNaN else { return .invalid }
        guard multiplier.isFinite else { return signed(multiplier < 0) }
        if let whole = Int64(exactly: multiplier) { return multiplied(by: whole) }
        var timescale = max(1_000_000_000, self.timescale), halved = false
        while timescale > 0 {
            let time = converted(to: timescale)
            if time.isNumeric {
                let product = (Double(time.value) * multiplier).rounded()
                if product.magnitude < 0x1p63 {
                    var result = CMTime(value: Int64(product), timescale: timescale)
                    result.hasBeenRounded = halved || time.hasBeenRounded
                    result.epoch = epoch
                    return result
                }
            }
            halved = true
            timescale /= 2
        }
        return signed(multiplier < 0)
    }

    func multiplied(by multiplier: Int32, over divisor: Int32) -> CMTime {
        guard divisor != 0 else { return isValid && !isIndefinite && multiplier != 0 ? signed(multiplier < 0) : (isIndefinite ? self : .invalid) }
        let common = MediaTime.gcd(Int64(multiplier), Int64(divisor))
        var times = Int64(multiplier) / common, over = Int64(divisor) / common
        if over < 0 { (times, over) = (-times, -over) }
        guard isNumeric else { return signed(times < 0) }
        let scale = Int64(timescale) * over
        let numerator = Int128(value) * Int128(times)
        if scale <= Int64(Int32.max) {
            if Int64(exactly: numerator) != nil || times == 0 {
                return ratio(numerator, over: Int128(scale), preferring: Int32(scale), exact: true)
            }
            let reduced = Int32(scale / MediaTime.gcd(times, scale))
            return ratio(numerator, over: Int128(scale), preferring: reduced, exact: true)
        }
        return ratio(numerator, over: Int128(scale), preferring: 1_000_000_000, exact: false)
    }
}

// MARK: - Functions

public func CMTimeMakeWithEpoch(value: Int64, timescale: Int32, epoch: Int64) -> CMTime {
    var time = CMTime(value: value, timescale: timescale)
    if time.isNumeric { time.epoch = epoch }
    return time
}

/// The time `multiplier` times over, in its scale if it fits that.
public func CMTimeMultiply(_ time: CMTime, multiplier: Int32) -> CMTime {
    time.multiplied(by: Int64(multiplier))
}

/// The time `multiplier` times over: in units of a billionth of a second
/// unless the multiplier is whole.
public func CMTimeMultiplyByFloat64(_ time: CMTime, multiplier: Float64) -> CMTime {
    time.multiplied(by: multiplier)
}

/// The time `multiplier / divisor` times over, exact if a timescale can
/// hold it.
public func CMTimeMultiplyByRatio(_ time: CMTime, multiplier: Int32, divisor: Int32) -> CMTime {
    time.multiplied(by: multiplier, over: divisor)
}

public func CMTimeAbsoluteValue(_ time: CMTime) -> CMTime {
    switch time.kind {
    case .negativeInfinity: return .positiveInfinity
    case .numeric where time.value < 0 && time.value != .min:
        var absolute = time
        absolute.value = -time.value
        return absolute
    default: return time
    }
}

public func CMTimeMinimum(_ time1: CMTime, _ time2: CMTime) -> CMTime {
    CMTime.earlier(time1, time2)
}

public func CMTimeMaximum(_ time1: CMTime, _ time2: CMTime) -> CMTime {
    CMTime.later(time1, time2)
}

// MARK: - Dictionaries and descriptions

/// Its value, timescale, flags and epoch by their keys, as a property list
/// can hold them.
public func CMTimeCopyAsDictionary(_ time: CMTime, allocator: CFAllocator?) -> CFDictionary? {
    let items = NSMutableDictionary()
    items[kCMTimeValueKey] = NSNumber(value: time.value)
    items[kCMTimeScaleKey] = NSNumber(value: time.timescale)
    items[kCMTimeFlagsKey] = NSNumber(value: time.flags.rawValue)
    items[kCMTimeEpochKey] = NSNumber(value: time.epoch)
    return items
}

/// The time a dictionary holds; invalid if it lacks any of the four keys.
public func CMTimeMakeFromDictionary(_ dictionaryRepresentation: CFDictionary?) -> CMTime {
    func number(_ key: CFString) -> NSNumber? { dictionaryRepresentation?.object(forKey: key) as? NSNumber }
    guard let value = number(kCMTimeValueKey), let scale = number(kCMTimeScaleKey), let flags = number(kCMTimeFlagsKey),
        let epoch = number(kCMTimeEpochKey)
    else { return .invalid }
    return CMTime(
        value: value.int64Value, timescale: scale.int32Value, flags: CMTimeFlags(rawValue: flags.uint32Value), epoch: epoch.int64Value)
}

public func CMTimeCopyDescription(allocator: CFAllocator?, time: CMTime) -> CFString? {
    let text: String =
        switch time.kind {
        case .invalid: "{INVALID}"
        case .indefinite: "{INDEFINITE}"
        case .positiveInfinity: "{+INFINITY}"
        case .negativeInfinity: "{-INFINITY}"
        case .numeric:
            "{\(time.value)/\(time.timescale) = \(String(format: "%.3f", time.seconds))"
                + (time.epoch == 0 ? "" : ", epoch=\(time.epoch)") + (time.hasBeenRounded ? ", rounded" : "") + "}"
        }
    return text as NSString
}

/// Writes a line to standard error.
func show(_ text: CFString?) {
    FileHandle.standardError.write(Data(((text.map { $0 as String } ?? "") + "\n").utf8))
}

/// Prints the time, for debugging.
public func CMTimeShow(_ time: CMTime) {
    show(CMTimeCopyDescription(allocator: nil, time: time))
}

extension MediaTime: CVAttachmentValueRepresentable {

    public static func makeFromRawAttachmentValue(_ repr: CVAttachmentRawValue) -> CMTime? {
        guard let items = repr.object as? NSDictionary else { return nil }
        let time = CMTimeMakeFromDictionary(items)
        return time.isValid ? time : nil
    }

    public var rawAttachmentValueRepresentation: CVAttachmentRawValue {
        CVAttachmentRawValue(CMTimeCopyAsDictionary(self, allocator: nil) ?? NSDictionary())
    }
}
