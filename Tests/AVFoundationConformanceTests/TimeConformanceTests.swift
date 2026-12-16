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

    @Test func secondsThatAreLeftOverAreDropped() {
        #expect(same(CMTime(seconds: 0.29, preferredTimescale: 100), 28, 100, rounded: true))
        #expect(same(CMTime(seconds: -0.29, preferredTimescale: 100), -28, 100, rounded: true))
        #expect(same(CMTime(seconds: 1001.0 / 30000, preferredTimescale: 90000), 3003, 90000))
        #expect(same(CMTimeMakeWithSeconds(1e18, preferredTimescale: 600), 9_000_000_000_000_000_000, 9))
        #expect(same(CMTimeMakeWithSeconds(.nan, preferredTimescale: 600), 0, 600, rounded: true))
        #expect(CMTimeMakeWithSeconds(1e30, preferredTimescale: 600) == .positiveInfinity)
        #expect(!CMTime(seconds: 1, preferredTimescale: 0).isValid)
    }

    @Test func timesAreAddedUp() {
        #expect(same(time(1, 1_000_000_007) + time(1, 999_999_937), 2, 1_000_000_000, rounded: true))
        #expect(same(time(.max, 600) + time(1, 600), 4_611_686_018_427_387_905, 300, rounded: true))
        #expect(same(time(0, 7) + time(1), 1, 10) && same(time(0, 7) - time(1), -1, 10))
        #expect(same(time(0, 7) - time(0, 3), 0, 7) && same(time(0, 7) + time(0, 3), 0, 3))
        #expect(same(time(0, 600) - time(.min, 600), 4_611_686_018_427_387_904, 300))
        #expect(CMTime.indefinite + .positiveInfinity == .positiveInfinity)
        #expect(!(CMTime.positiveInfinity - .positiveInfinity).isValid)
        let late = CMTimeMakeWithEpoch(value: 1, timescale: 10, epoch: 1)
        #expect((late + late).epoch == 0 && (late + time(1)).epoch == 1 && (late - late).epoch == 0)
    }

    @Test func timesComeInOrder() {
        let ordered: [CMTime] = [.negativeInfinity, time(-1), .zero, time(1), CMTimeMakeWithEpoch(value: -5, timescale: 1, epoch: 1),
            .indefinite, .positiveInfinity, .invalid]
        for (first, second) in zip(ordered, ordered.dropFirst()) {
            #expect(first < second && CMTimeCompare(first, second) == -1 && CMTimeCompare(second, first) == 1)
        }
        #expect(CMTimeMinimum(time(1), time(2, 20)).timescale == 20 && CMTimeMaximum(time(1), time(2, 20)).timescale == 10)
    }

    @Test func quickTimeRoundsByTheTimescales() {
        #expect(same(time(1, 600).convertScale(601, method: .quickTime), 2, 601, rounded: true))
        #expect(same(time(599, 600).convertScale(1, method: .quickTime), 0, 1, rounded: true))
        #expect(same(time(-1, 600).convertScale(1, method: .quickTime), -1, 1, rounded: true))
        #expect(same(time(-7, 30).convertScale(8, method: .quickTime), -1, 8, rounded: true))
    }

    @Test func rangesWithoutAnEnd() {
        let everything = CMTimeRange(start: .negativeInfinity, duration: .positiveInfinity)
        let endless = CMTimeRange(start: time(3), duration: .positiveInfinity)
        let unknown = CMTimeRange(start: time(1), duration: .indefinite)
        #expect(everything.isValid && !everything.end.isValid && everything.containsTime(.positiveInfinity))
        #expect(endless.end == .positiveInfinity && endless.containsTime(.indefinite) && !endless.containsTime(.positiveInfinity))
        #expect(unknown.isIndefinite && unknown.containsTime(time(100)) && !unknown.containsTime(.indefinite))
        #expect(endless.intersection(range(0, 10)) == range(3, 7))
        #expect(endless.union(range(0, 10)) == CMTimeRange(start: .zero, duration: .positiveInfinity))
        #expect(range(0, 10).intersection(range(20, 5)) == .zero)
        #expect(!CMTimeRange(start: time(5), end: time(2)).isValid)
        #expect(!CMTimeRange(start: time(1), end: CMTimeMakeWithEpoch(value: 5, timescale: 10, epoch: 1)).isValid)
        #expect(CMTimeRange(start: time(3), duration: .negativeInfinity).isValid)
        #expect(!range(5, -3).isValid && !range(5, -3).isEmpty)
    }
}
