import AudioToolbox
import Foundation
import Testing

/// What Apple's Core Audio clocks do, by Apple's AudioToolbox on its
/// platforms, and by this package's on Linux.
@Suite(.serialized) struct CoreAudioClockConformanceTests {

    private func make() throws -> CAClockRef {
        var clock: CAClockRef?
        #expect(CAClockNew(0, &clock) == noErr)
        return try #require(clock)
    }

    private func time(_ format: CAClockTimeFormat, _ value: Double) -> CAClockTime {
        var time = CAClockTime()
        time.format = format
        time.time.seconds = value
        return time
    }

    private func translate(_ clock: CAClockRef, _ value: Double, _ from: CAClockTimeFormat, _ to: CAClockTimeFormat) -> Double {
        var input = time(from, value)
        var output = CAClockTime()
        #expect(CAClockTranslateTime(clock, &input, to, &output) == noErr)
        return output.time.seconds
    }

    @Test func itsPropertiesStartAsTheyDo() throws {
        let clock = try make()
        defer { CAClockDispose(clock) }
        var size: UInt32 = 0
        var writable: DarwinBoolean = false
        #expect(CAClockGetPropertyInfo(clock, .smpteOffset, &size, &writable) == noErr)
        #expect(size == 8 && writable.boolValue)
        #expect(CAClockGetPropertyInfo(clock, .timebaseSource, &size, &writable) == kCAClock_InvalidTimebaseSourceError)
        #expect(CAClockGetPropertyInfo(clock, .syncSource, &size, &writable) == kCAClock_InvalidSyncModeError)

        var map = [CATempoMapEntry](repeating: CATempoMapEntry(), count: 2)
        size = 32
        #expect(CAClockGetProperty(clock, .tempoMap, &size, &map) == noErr)
        #expect(size == 16 && map[0].tempoBPM == 120)
        var offset = 0.0
        size = 4
        #expect(CAClockGetProperty(clock, .smpteOffset, &size, &offset) == kCAClock_InvalidPropertySizeError)
    }

    @Test func aStoppedOneTranslatesTimes() throws {
        let clock = try make()
        defer { CAClockDispose(clock) }
        #expect(translate(clock, 3, .beats, .seconds) == 1.5)
        #expect(translate(clock, 3, .seconds, .beats) == 6)
        var input = time(.seconds, 1)
        var output = CAClockTime()
        #expect(CAClockSetCurrentTime(clock, &input) == noErr)
        #expect(CAClockGetCurrentTime(clock, .beats, &output) == noErr)
        #expect(output.time.beats == 2)
    }

    @Test func itRunsAtItsRateAndTempo() throws {
        let clock = try make()
        defer { CAClockDispose(clock) }
        #expect(CAClockStart(clock) == noErr)
        usleep(100_000)
        var now = CAClockTime()
        #expect(CAClockGetCurrentTime(clock, .seconds, &now) == noErr)
        #expect(now.time.seconds >= 0.1 && now.time.seconds < 1)
        var zero = time(.beats, 0)
        #expect(CAClockSetCurrentTime(clock, &zero) == kCAClock_CannotSetTimeError)
        #expect(CAClockSetPlayRate(clock, 2) == noErr)
        #expect(CAClockSetPlayRate(clock, 0) == kCAClock_InvalidPlayRateError)
        #expect(CAClockSetCurrentTempo(clock, 60, nil) == noErr)
        var tempo = 0.0
        #expect(CAClockGetCurrentTempo(clock, &tempo, nil) == noErr)
        #expect(tempo == 60)
        #expect(CAClockStop(clock) == noErr)
        var (first, second) = (CAClockTime(), CAClockTime())
        CAClockGetCurrentTime(clock, .seconds, &first)
        usleep(20_000)
        CAClockGetCurrentTime(clock, .seconds, &second)
        #expect(first.time.seconds == second.time.seconds)
    }

    @Test func beatsAreCountedByItsMeters() throws {
        let clock = try make()
        defer { CAClockDispose(clock) }
        var meters = [CAMeterTrackEntry(beats: 0, meterNumer: 3, meterDenom: 4), CAMeterTrackEntry(beats: 6, meterNumer: 6, meterDenom: 8)]
        let size = UInt32(MemoryLayout<CAMeterTrackEntry>.stride * 2)
        #expect(CAClockSetProperty(clock, .meterTrack, size, &meters) == noErr)
        for (beats, bar, beat, subbeat) in [(0.0, 1, 1, 0), (3.5, 2, 1, 240), (6, 3, 1, 0), (7.25, 3, 3, 120), (9, 4, 1, 0)] {
            var time = CABarBeatTime()
            #expect(CAClockBeatsToBarBeatTime(clock, beats, 480, &time) == noErr)
            let counted = [Int(time.bar), Int(time.beat), Int(time.subbeat)]
            #expect(counted == [bar, beat, subbeat])
            var back = 0.0
            #expect(CAClockBarBeatTimeToBeats(clock, &time, &back) == noErr)
            #expect(back == beats)
        }
    }

    @Test func secondsAreSMPTETimes() throws {
        let clock = try make()
        defer { CAClockDispose(clock) }
        // Set from a variable of its own type, four bytes as C's say it is.
        let cases: [(CAClockSMPTEFormat, Double, [Int])] = [
            (.type24, 3661.25, [1, 1, 1, 6, 0]), (.type25, 1.5, [0, 0, 1, 12, 40]),
            (.type30Drop, 3661.25, [1, 1, 4, 27, 40]), (.type60, 600, [0, 10, 0, 0, 0])
        ]
        for (format, seconds, expected) in cases {
            var format = format
            #expect(CAClockSetProperty(clock, .smpteFormat, 4, &format) == noErr)
            var time = SMPTETime()
            #expect(CAClockSecondsToSMPTETime(clock, seconds, 80, &time) == noErr)
            let counted = [Int(time.mHours), Int(time.mMinutes), Int(time.mSeconds), Int(time.mFrames), Int(time.mSubframes)]
            #expect(counted == expected)
            var back = 0.0
            #expect(CAClockSMPTETimeToSeconds(clock, &time, &back) == noErr)
            #expect(abs(back - seconds) < 1e-6)
        }
        var wrong: UInt32 = 99
        #expect(CAClockSetProperty(clock, .smpteFormat, 4, &wrong) == kCAClock_InvalidSMPTEFormatError)
    }
}
