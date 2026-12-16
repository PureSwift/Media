import CoreMedia
import Foundation
import Testing

/// Clocks and timebases, by Apple's CoreMedia on its platforms and by this
/// package's on Linux.
@Suite struct TimebaseConformanceTests {

    private func time(_ value: Int64) -> CMTime { CMTime(value: value, timescale: 10) }

    private func status(_ body: () throws -> Void) -> OSStatus {
        do {
            try body()
            return noErr
        } catch {
            return OSStatus((error as NSError).code)
        }
    }

    @Test func theHostsClockRuns() throws {
        let clock = CMClock.hostTimeClock
        #expect(clock === CMClockGetHostTimeClock())
        let first = clock.time
        #expect(first.timescale == 1_000_000_000 && clock.time >= first)
        #expect(!clock.mightDrift(relativeTo: clock))
        #expect(clock.rate(relativeTo: clock) == 1)
        #expect(clock.convertTime(time(60), to: clock) == time(60))
        #expect(CMClockConvertHostTimeToSystemUnits(.invalid) == 0)
        let units = CMClockConvertHostTimeToSystemUnits(CMTime(value: 2, timescale: 1))
        #expect(CMClockMakeHostTimeFromSystemUnits(units) == CMTime(value: 2, timescale: 1))
    }

    @Test func aTimebaseStopsAndRuns() throws {
        let timebase = try CMTimebase(sourceClock: .hostTimeClock)
        #expect(timebase.time == .zero && timebase.rate == 0 && timebase.effectiveRate == 0)
        #expect(timebase.sourceClock === CMClock.hostTimeClock && timebase.sourceTimebase == nil)
        try timebase.setTime(time(50))
        #expect(timebase.time == time(50))
        #expect(timebase.time(withTimescale: 1000).value == 5000)
        try timebase.setRate(1)
        usleep(50_000)
        #expect(timebase.time.seconds > 5.04 && timebase.rate == 1)
        try timebase.setRate(0)
        let stopped = timebase.time
        usleep(10_000)
        #expect(timebase.time == stopped)
    }

    @Test func itRefusesTimesThatArentNumbers() throws {
        let timebase = try CMTimebase(sourceClock: .hostTimeClock)
        try timebase.setTime(time(50))
        for wrong in [CMTime.invalid, .positiveInfinity, .indefinite] {
            #expect(status { try timebase.setTime(wrong) } == kCMTimebaseError_MissingRequiredParameter)
        }
        #expect(timebase.time == time(50))
    }

    @Test func itsAnchorSaysWhereItIs() throws {
        let clock = CMClock.hostTimeClock
        let timebase = try CMTimebase(sourceClock: clock)
        try timebase.setRateAndAnchorTime(rate: 2, anchorTime: time(100), referenceTime: time(50))
        #expect(clock.convertTime(time(60), to: timebase) == time(120))
        #expect(timebase.convertTime(time(120), to: clock) == time(60))
        #expect(!timebase.convertTime(.positiveInfinity, to: clock).isValid)
        #expect(timebase.rate(relativeTo: clock) == 2 && clock.rate(relativeTo: timebase) == 0.5)
        let anchor = try timebase.rateAndAnchorTime(relativeTo: clock)
        #expect(anchor.rate == 2 && clock.convertTime(anchor.referenceTime, to: timebase) == anchor.anchorTime)
        #expect(status { try timebase.setRateAndAnchorTime(rate: 1, anchorTime: .invalid, referenceTime: time(1)) } != noErr)
        #expect(timebase.rate == 2)
    }

    @Test func itsSourceCanBeATimebase() throws {
        let clock = CMClock.hostTimeClock
        let source = try CMTimebase(sourceClock: clock)
        let timebase = try CMTimebase(sourceTimebase: source)
        #expect(timebase.sourceClock == nil && timebase.sourceTimebase === source && timebase.ultimateSourceClock === clock)
        try source.setRate(2)
        try timebase.setRate(3)
        #expect(timebase.rate == 3 && timebase.effectiveRate == 6)
        #expect(timebase.rate(relativeTo: clock) == 6 && timebase.rate(relativeTo: source) == 3)
        #expect(source.rate(relativeTo: timebase) == 1.0 / 3)
        try source.setRate(0)
        #expect(timebase.effectiveRate == 0 && timebase.rate(relativeTo: source) == 3)
        #expect(clock.rate(relativeTo: source).isNaN)
        #expect(!source.convertTime(time(5), to: clock).isValid)
        #expect(status { _ = try clock.rateAndAnchorTime(relativeTo: source) } == kCMSyncError_RateMustBeNonZero)
    }

    @Test func itsTimersFireAtItsTimes() throws {
        let timebase = try CMTimebase(sourceClock: .hostTimeClock)
        nonisolated(unsafe) var fired: [Double] = []
        let timer = Timer(timeInterval: CMTimebase.veryLongTimeInterval, repeats: true) { _ in fired.append(timebase.time.seconds) }
        RunLoop.current.add(timer, forMode: .common)
        defer { timer.invalidate() }
        #expect(status { try timebase.setTimerNextFireTime(timer, fireTime: time(1)) } != noErr)
        try timebase.addTimer(timer, on: .current)
        try timebase.setRate(10)
        try timebase.setTimerNextFireTime(timer, fireTime: time(10))
        for _ in 0..<200 where fired.isEmpty { RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.01)) }
        #expect(fired.count == 1 && fired[0] >= 1)
        try timebase.removeTimer(timer)
        #expect(status { try timebase.removeTimer(timer) } != noErr)
    }
}
