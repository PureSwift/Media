import Foundation

extension MediaTimeRange {

    /// An invalid range.
    public init() {
        self = .invalid
    }

    /// Whether it's a valid range whose start or length isn't known.
    public var isIndefinite: Bool {
        isValid && (start.isIndefinite || duration.isIndefinite)
    }

    public func containsTime(_ time: CMTime) -> Bool {
        contains(time)
    }

    public func containsTimeRange(_ range: CMTimeRange) -> Bool {
        contains(range)
    }

    /// Apple's test: a length that is a number can't be negative, nor have
    /// an epoch.
    var isAppleValid: Bool {
        start.isValid && duration.isValid && !(duration.isNumeric && (duration.value < 0 || duration.epoch != 0))
    }

    var isAppleEmpty: Bool { isAppleValid && duration.isNumeric && duration.value == 0 }

    var appleEnd: CMTime { CMTime.sum(start, duration) }

    /// Whether times can be mapped from or to it: it starts at a number and
    /// has a length that is one.
    var isMappable: Bool { isAppleValid && start.isNumeric && duration.isNumeric && duration.value > 0 }
}

public func CMTIMERANGE_IS_VALID(_ range: CMTimeRange) -> Bool { range.isAppleValid }

public func CMTIMERANGE_IS_INVALID(_ range: CMTimeRange) -> Bool { !range.isAppleValid }

public func CMTIMERANGE_IS_INDEFINITE(_ range: CMTimeRange) -> Bool {
    range.isAppleValid && (range.start.isIndefinite || range.duration.isIndefinite)
}

public func CMTIMERANGE_IS_EMPTY(_ range: CMTimeRange) -> Bool { range.isAppleEmpty }

// MARK: - Making ranges

public func CMTimeRangeMake(start: CMTime, duration: CMTime) -> CMTimeRange {
    CMTimeRange(start: start, duration: duration)
}

/// From one time up to another; invalid if the second is before the first.
public func CMTimeRangeFromTimeToTime(start: CMTime, end: CMTime) -> CMTimeRange {
    guard start.isValid, end.isValid, CMTime.appleCompare(end, start) >= 0 else { return .invalid }
    return CMTimeRange(start: start, duration: CMTime.difference(end, start))
}

public func CMTimeRangeGetEnd(_ range: CMTimeRange) -> CMTime {
    range.appleEnd
}

/// The smallest range holding both.
public func CMTimeRangeGetUnion(_ range: CMTimeRange, otherRange: CMTimeRange) -> CMTimeRange {
    guard range.start.epoch == otherRange.start.epoch else { return .invalid }
    let start = CMTime.earlier(otherRange.start, range.start)
    let end = CMTime.later(otherRange.appleEnd, range.appleEnd)
    return CMTimeRange(start: start, duration: CMTime.difference(end, start))
}

/// What the two have in common: the range at zero of no length if that's
/// nothing.
public func CMTimeRangeGetIntersection(_ range: CMTimeRange, otherRange: CMTimeRange) -> CMTimeRange {
    guard range.start.epoch == otherRange.start.epoch else { return .invalid }
    let start = CMTime.later(otherRange.start, range.start)
    let end = CMTime.earlier(otherRange.appleEnd, range.appleEnd)
    guard CMTime.appleCompare(end, start) > 0 else { return .zero }
    return CMTimeRange(start: start, duration: CMTime.difference(end, start))
}

// MARK: - Testing ranges

public func CMTimeRangeEqual(_ range1: CMTimeRange, _ range2: CMTimeRange) -> Bool {
    CMTime.appleCompare(range1.start, range2.start) == 0 && CMTime.appleCompare(range1.duration, range2.duration) == 0
}

public func CMTimeRangeContainsTime(_ range: CMTimeRange, time: CMTime) -> Bool {
    range.contains(time)
}

public func CMTimeRangeContainsTimeRange(_ range: CMTimeRange, otherRange: CMTimeRange) -> Bool {
    let end = range.appleEnd, otherEnd = otherRange.appleEnd
    return otherRange.start.isValid && range.start.epoch == otherRange.start.epoch
        && CMTime.appleCompare(range.start, otherRange.start) <= 0 && CMTime.appleCompare(otherRange.start, end) < 0
        && CMTime.appleCompare(range.start, otherEnd) <= 0 && CMTime.appleCompare(otherEnd, end) <= 0
}

// MARK: - Mapping times

/// A part of one timeline, and the part of another that plays it.
public struct CMTimeMapping: @unchecked Sendable {

    public var source: CMTimeRange

    public var target: CMTimeRange

    public init() {
        self.init(source: .invalid, target: .invalid)
    }

    public init(source: CMTimeRange, target: CMTimeRange) {
        self.source = source
        self.target = target
    }

    public static let invalid = CMTimeMapping()
}

public func CMTimeMappingMake(source: CMTimeRange, target: CMTimeRange) -> CMTimeMapping {
    CMTimeMapping(source: source, target: target)
}

/// A mapping of nothing: what plays in the target is a gap.
public func CMTimeMappingMakeEmpty(target: CMTimeRange) -> CMTimeMapping {
    CMTimeMapping(source: .invalid, target: target)
}

/// The time as far through `toRange` as `t` is through `fromRange`, or
/// beyond it as far.
public func CMTimeMapTimeFromRangeToRange(_ t: CMTime, fromRange: CMTimeRange, toRange: CMTimeRange) -> CMTime {
    guard fromRange.isMappable, toRange.isMappable else { return .invalid }
    guard t.isNumeric else { return t }
    guard t != fromRange.start else { return toRange.start }
    let offset = CMTime.difference(t, fromRange.start)
    return CMTime.sum(toRange.start, CMTimeMapDurationFromRangeToRange(offset, fromRange: fromRange, toRange: toRange))
}

public func CMTimeMapDurationFromRangeToRange(_ dur: CMTime, fromRange: CMTimeRange, toRange: CMTimeRange) -> CMTime {
    guard fromRange.isMappable, toRange.isMappable else { return .invalid }
    guard dur.isNumeric else { return dur }
    return dur.multiplied(by: toRange.duration.seconds / fromRange.duration.seconds)
}

/// The nearest time in the range; its end counts as in it.
public func CMTimeClampToRange(_ time: CMTime, range: CMTimeRange) -> CMTime {
    let length = range.duration
    guard range.isAppleValid, !range.isAppleEmpty, range.start.isNumeric, !length.isNegativeInfinity else { return .invalid }
    guard time.isValid, !time.isIndefinite else { return time }
    return CMTime.earlier(CMTime.later(time, range.start), range.appleEnd)
}

/// The time in the range that a time past its end comes to if it starts over
/// whenever it ends.
public func CMTimeFoldIntoRange(_ time: CMTime, foldRange: CMTimeRange) -> CMTime {
    guard time.isNumeric, foldRange.isMappable else { return .invalid }
    let offset = CMTime.difference(time, foldRange.start)
    let multiple = Int64(offset.timescale) / CMTime.gcd(Int64(offset.timescale), Int64(foldRange.duration.timescale))
        * Int64(foldRange.duration.timescale)
    guard let timescale = Int32(exactly: multiple) else { return .invalid }
    let position = offset.converted(to: timescale), length = foldRange.duration.converted(to: timescale)
    guard position.isNumeric, length.isNumeric, length.value > 0 else { return .invalid }
    var folded = position
    folded.value = position.value % length.value
    if folded.value < 0 { folded.value += length.value }
    return CMTime.sum(folded, foldRange.start)
}

// MARK: - Dictionaries and descriptions

public func CMTimeRangeCopyAsDictionary(_ range: CMTimeRange, allocator: CFAllocator?) -> CFDictionary? {
    let items = NSMutableDictionary()
    items[kCMTimeRangeStartKey] = CMTimeCopyAsDictionary(range.start, allocator: allocator)
    items[kCMTimeRangeDurationKey] = CMTimeCopyAsDictionary(range.duration, allocator: allocator)
    return items
}

/// The range a dictionary holds; invalid if it lacks a key.
public func CMTimeRangeMakeFromDictionary(_ dictionaryRepresentation: CFDictionary) -> CMTimeRange {
    CMTimeRange(
        start: CMTimeMakeFromDictionary(dictionaryRepresentation.object(forKey: kCMTimeRangeStartKey) as? NSDictionary),
        duration: CMTimeMakeFromDictionary(dictionaryRepresentation.object(forKey: kCMTimeRangeDurationKey) as? NSDictionary))
}

public func CMTimeRangeCopyDescription(allocator: CFAllocator?, range: CMTimeRange) -> CFString? {
    func text(_ time: CMTime) -> String { (CMTimeCopyDescription(allocator: allocator, time: time) ?? "") as String }
    return "{\(text(range.start)), \(text(range.duration))}" as NSString
}

/// Prints the range, for debugging.
public func CMTimeRangeShow(_ range: CMTimeRange) {
    show(CMTimeRangeCopyDescription(allocator: nil, range: range))
}

public func CMTimeMappingCopyAsDictionary(_ mapping: CMTimeMapping, allocator: CFAllocator?) -> CFDictionary? {
    let items = NSMutableDictionary()
    items[kCMTimeMappingSourceKey] = CMTimeRangeCopyAsDictionary(mapping.source, allocator: allocator)
    items[kCMTimeMappingTargetKey] = CMTimeRangeCopyAsDictionary(mapping.target, allocator: allocator)
    return items
}

public func CMTimeMappingMakeFromDictionary(_ dictionaryRepresentation: CFDictionary) -> CMTimeMapping {
    func range(_ key: CFString) -> CMTimeRange {
        (dictionaryRepresentation.object(forKey: key) as? NSDictionary).map(CMTimeRangeMakeFromDictionary) ?? .invalid
    }
    return CMTimeMapping(source: range(kCMTimeMappingSourceKey), target: range(kCMTimeMappingTargetKey))
}

public func CMTimeMappingCopyDescription(allocator: CFAllocator?, mapping: CMTimeMapping) -> CFString? {
    func text(_ range: CMTimeRange) -> String { (CMTimeRangeCopyDescription(allocator: allocator, range: range) ?? "") as String }
    return "{\(text(mapping.source)), \(text(mapping.target))}" as NSString
}

/// Prints the mapping, for debugging.
public func CMTimeMappingShow(_ mapping: CMTimeMapping) {
    show(CMTimeMappingCopyDescription(allocator: nil, mapping: mapping))
}

extension MediaTimeRange: CVAttachmentValueRepresentable {

    public static func makeFromRawAttachmentValue(_ repr: CVAttachmentRawValue) -> CMTimeRange? {
        guard let items = repr.object as? NSDictionary else { return nil }
        let range = CMTimeRangeMakeFromDictionary(items)
        return range.start.isValid && range.duration.isValid ? range : nil
    }

    public var rawAttachmentValueRepresentation: CVAttachmentRawValue {
        CVAttachmentRawValue(CMTimeRangeCopyAsDictionary(self, allocator: nil) ?? NSDictionary())
    }
}
