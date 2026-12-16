import CoreMedia
import Foundation
import Testing

/// Times, ranges and mappings of them, by Apple's CoreMedia on its platforms
/// and by this package's on Linux.
@Suite struct TimeConformanceTests {

    private func time(_ value: Int64, _ timescale: CMTimeScale = 10) -> CMTime { CMTime(value: value, timescale: timescale) }

    private func range(_ start: Int64, _ duration: Int64) -> CMTimeRange { CMTimeRange(start: time(start), duration: time(duration)) }

    /// Whether they're the same numbers, and not only the same time.
    private func same(_ time: CMTime, _ value: Int64, _ timescale: Int32, rounded: Bool = false) -> Bool {
        time.value == value && time.timescale == timescale && time.flags == (rounded ? [.valid, .hasBeenRounded] : .valid)
    }

    @Test func itIsMultiplied() {
        #expect(same(CMTimeMultiplyByRatio(time(7, 30), multiplier: 1, divisor: 3), 7, 90))
        #expect(same(CMTimeMultiplyByRatio(time(7, 30), multiplier: 10, divisor: 20), 7, 60))
        #expect(same(CMTimeMultiplyByRatio(time(7, 1_000_000), multiplier: 1, divisor: 10000), 1, 1_000_000_000, rounded: true))
        #expect(!CMTimeMultiplyByRatio(time(7, 30), multiplier: 0, divisor: 0).isValid)
        #expect(same(CMTimeMultiplyByFloat64(time(7, 30), multiplier: 2), 14, 30))
        #expect(same(CMTimeMultiplyByFloat64(time(7, 30), multiplier: 1.5), 350_000_000, 1_000_000_000, rounded: true))
        #expect(same(CMTimeMultiply(time(7, 30), multiplier: -2), -14, 30))
    }

    @Test func itIsDescribedAndWrittenDown() {
        #expect(CMTimeCopyDescription(allocator: nil, time: time(5)) as String? == "{5/10 = 0.500}")
        #expect(CMTimeCopyDescription(allocator: nil, time: .indefinite) as String? == "{INDEFINITE}")
        #expect(CMTimeRangeCopyDescription(allocator: nil, range: range(5, 10)) as String? == "{{5/10 = 0.500}, {10/10 = 1.000}}")
        #expect(CMTimeMakeFromDictionary(CMTimeCopyAsDictionary(time(5), allocator: nil)) == time(5))
        #expect(CMTimeRangeMakeFromDictionary(CMTimeRangeCopyAsDictionary(range(1, 2), allocator: nil)!) == range(1, 2))
        let mapping = CMTimeMapping(source: range(1, 2), target: range(3, 4))
        let again = CMTimeMappingMakeFromDictionary(CMTimeMappingCopyAsDictionary(mapping, allocator: nil)!)
        #expect(again.source == mapping.source && again.target == mapping.target)
    }

    @Test func rangesJoinAndMeet() {
        #expect(range(0, 10).union(range(20, 5)) == range(0, 25))
        #expect(range(0, 10).intersection(range(5, 10)) == range(5, 5))
        #expect(CMTimeRangeGetIntersection(range(0, 10), otherRange: range(20, 5)) == .zero)
        #expect(range(5, 10).containsTime(time(14)) && !range(5, 10).containsTime(time(15)))
        #expect(range(0, 10).containsTimeRange(range(2, 3)) && !range(0, 10).containsTimeRange(range(5, 10)))
        #expect(CMTimeClampToRange(time(100), range: range(5, 10)) == time(15))
        #expect(CMTimeClampToRange(.negativeInfinity, range: range(5, 10)) == time(5))
        #expect(CMTimeRangeFromTimeToTime(start: time(2), end: time(5)) == range(2, 3))
    }

    @Test func timesAreMappedFromRangeToRange() {
        let from = range(0, 100), to = range(1000, 50)
        #expect(CMTimeMapTimeFromRangeToRange(time(50), fromRange: from, toRange: to) == time(1025))
        #expect(CMTimeMapDurationFromRangeToRange(time(50), fromRange: from, toRange: to) == time(25))
        #expect(CMTimeFoldIntoRange(time(27), foldRange: range(5, 10)) == time(7))
        let empty = CMTimeMappingMakeEmpty(target: to)
        #expect(!empty.source.start.isValid && empty.target == to)
    }
}
