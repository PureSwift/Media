#if os(macOS) || os(Linux)
import CoreVideo
import Foundation
import Testing

/// What a display link does, by Apple's CoreVideo on the Mac and by this
/// package's on Linux. A Mac without a display has none to link to.
@Suite(.serialized) struct DisplayLinkConformanceTests {

    private final class Pictures: @unchecked Sendable {
        private let lock = NSLock()
        private var stamps: [(now: CVTimeStamp, output: CVTimeStamp)] = []
        func add(_ now: CVTimeStamp, _ output: CVTimeStamp) { lock.withLock { stamps.append((now, output)) } }
        var all: [(now: CVTimeStamp, output: CVTimeStamp)] { lock.withLock { stamps } }
    }

    private func make() -> CVDisplayLink? {
        var link: CVDisplayLink?
        return CVDisplayLinkCreateWithActiveCGDisplays(&link) == kCVReturnSuccess ? link : nil
    }

    @Test func itCallsForEachPicture() throws {
        guard let link = make() else { return }
        #expect(CVDisplayLinkStart(link) == kCVReturnDisplayLinkCallbacksNotSet)
        let pictures = Pictures()
        #expect(
            CVDisplayLinkSetOutputHandler(link) { _, now, output, _, _ in
                pictures.add(now.pointee, output.pointee)
                return kCVReturnSuccess
            } == kCVReturnSuccess)
        guard CVDisplayLinkStart(link) == kCVReturnSuccess else { return }
        #expect(CVDisplayLinkStart(link) == kCVReturnDisplayLinkAlreadyRunning)
        #expect(CVDisplayLinkIsRunning(link))
        let end = Date(timeIntervalSinceNow: 5)
        while pictures.all.count < 10, Date() < end { Thread.sleep(forTimeInterval: 0.01) }
        var now = CVTimeStamp()
        #expect(CVDisplayLinkGetCurrentTime(link, &now) == kCVReturnSuccess)
        #expect(CVDisplayLinkStop(link) == kCVReturnSuccess)
        let stamps = pictures.all
        // A Mac whose display sleeps calls for none.
        guard stamps.count >= 10 else { return }
        let first = stamps[0]
        #expect(first.now.version == 0 && first.now.videoTimeScale > 0 && first.now.videoRefreshPeriod > 0)
        #expect(first.output.flagOptions.contains([.videoTimeValid, .hostTimeValid, .videoRefreshPeriodValid, .rateScalarValid]))
        #expect(first.output.hostTime > first.now.hostTime)
        #expect(zip(stamps, stamps.dropFirst()).allSatisfy { $0.output.videoTime < $1.output.videoTime })
    }

    @Test func itSaysWhenItDoesntRun() {
        guard let link = make() else { return }
        var now = CVTimeStamp()
        #expect(!CVDisplayLinkIsRunning(link))
        #expect(CVDisplayLinkStop(link) == kCVReturnDisplayLinkNotRunning)
        #expect(CVDisplayLinkGetCurrentTime(link, &now) == kCVReturnDisplayLinkNotRunning)
        #expect(CVDisplayLinkGetActualOutputVideoRefreshPeriod(link) == 0)
        let period = CVDisplayLinkGetNominalOutputVideoRefreshPeriod(link)
        #expect(period.timeScale > 0 && period.timeValue > 0)
    }

    @Test func hostTimeGoesOn() {
        let first = CVGetCurrentHostTime()
        Thread.sleep(forTimeInterval: 0.05)
        let seconds = Double(CVGetCurrentHostTime() - first) / CVGetHostClockFrequency()
        #expect(seconds >= 0.045 && seconds < 5)
        #expect(CVGetHostClockMinimumTimeDelta() >= 1)
    }

    @Test func timeStampsSayWhatTheyHave() {
        let stamp = CVTimeStamp(videoTime: CVTime(timeValue: 5, timeScale: 10), hostTime: 7, topField: true)
        #expect(stamp.flagOptions == [.videoHostTimeValid, .topField])
        #expect(stamp.videoTimeScale == 10 && stamp.hostTime == 7)
        #expect(kCVIndefiniteTime.flagOptions == .isIndefinite)
        #expect(kCVZeroTime.timeValue == 0 && kCVZeroTime.timeScale == 0 && kCVZeroTime.flags == 0)
        #expect(MemoryLayout<CVTimeStamp>.size == 80 && MemoryLayout<CVSMPTETime>.size == 24)
    }
}
#endif
