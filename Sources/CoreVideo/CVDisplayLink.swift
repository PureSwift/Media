import Synchronization

/// A display's number. A program without a window has none to ask for on
/// Linux, so 1 is the main display, and any number is taken.
public typealias CGDirectDisplayID = UInt32

public typealias CGOpenGLDisplayMask = UInt32

/// What a display link calls for each picture, on a thread of its own, with
/// the time now and the time the picture is to show. A function, sendable,
/// rather than a C one, which non-capturing closures convert to alike.
public typealias CVDisplayLinkOutputCallback =
    @Sendable (
        CVDisplayLink, UnsafePointer<CVTimeStamp>, UnsafePointer<CVTimeStamp>, CVOptionFlags, UnsafeMutablePointer<CVOptionFlags>,
        UnsafeMutableRawPointer?
    ) -> CVReturn

public typealias CVDisplayLinkOutputHandler =
    @Sendable (CVDisplayLink, UnsafePointer<CVTimeStamp>, UnsafePointer<CVTimeStamp>, CVOptionFlags, UnsafeMutablePointer<CVOptionFlags>) -> CVReturn

/// Calls back for each picture a display shows.
///
/// Linux tells a display's refreshes to the windows on it only, so this
/// keeps a clock of 60 a second, the commonest, whatever the display's.
public final class CVDisplayLink: @unchecked Sendable {

    /// The nanoseconds from a picture to the next.
    static let period: Int64 = 16_666_667

    private let condition = NSCondition()

    private var handler: CVDisplayLinkOutputHandler?

    private var isRunning = false

    /// Which start it is, so a thread that's late to stop knows it's not
    /// the one that runs.
    private var generation = 0

    private var started: UInt64 = 0

    private var display: CGDirectDisplayID

    init(display: CGDirectDisplayID) {
        self.display = display
    }

    private func locked<Result>(_ body: () -> Result) -> Result {
        condition.lock()
        defer { condition.unlock() }
        return body()
    }

    var running: Bool { locked { isRunning } }

    var currentDisplay: CGDirectDisplayID {
        get { locked { display } }
        set { locked { display = newValue } }
    }

    func set(_ handler: CVDisplayLinkOutputHandler?) {
        locked { self.handler = handler }
    }

    func start() -> CVReturn {
        condition.lock()
        defer { condition.unlock() }
        guard handler != nil else { return kCVReturnDisplayLinkCallbacksNotSet }
        guard !isRunning else { return kCVReturnDisplayLinkAlreadyRunning }
        isRunning = true
        generation += 1
        started = CVGetCurrentHostTime()
        let thread = Thread { [weak self, generation, started] in Self.run({ self }, generation: generation, from: started) }
        thread.name = "CVDisplayLink"
        thread.qualityOfService = .userInteractive
        thread.start()
        return kCVReturnSuccess
    }

    func stop() -> CVReturn {
        condition.lock()
        defer { condition.unlock() }
        guard isRunning else { return kCVReturnDisplayLinkNotRunning }
        isRunning = false
        condition.broadcast()
        return kCVReturnSuccess
    }

    /// Calls back at each refresh until it's stopped, or let go of.
    private static func run(_ link: () -> CVDisplayLink?, generation: Int, from start: UInt64) {
        var picture: Int64 = 1
        while true {
            let due = start + UInt64(picture * period)
            let now = CVGetCurrentHostTime()
            if due > now {
                var wait = timespec(tv_sec: Int((due - now) / 1_000_000_000), tv_nsec: Int((due - now) % 1_000_000_000))
                nanosleep(&wait, nil)
            }
            guard let link = link() else { return }
            let handler = link.locked { link.isRunning && link.generation == generation ? link.handler : nil }
            guard let handler else { return }
            // A thread that's late, for a callback that took too long or a
            // busy machine, misses pictures rather than calling for each.
            let called = CVGetCurrentHostTime()
            picture = max(picture, Int64(called - start) / period)
            let next = start + UInt64((picture + 1) * period)
            var current = stamp(hostTime: called, videoTime: start + UInt64(picture * period))
            var output = stamp(hostTime: next, videoTime: next)
            var flags: CVOptionFlags = 0
            _ = handler(link, &current, &output, 0, &flags)
            picture += 1
        }
    }

    static func stamp(hostTime: UInt64, videoTime: UInt64) -> CVTimeStamp {
        CVTimeStamp(
            videoTime: CVTime(timeValue: Int64(videoTime), timeScale: 1_000_000_000), hostTime: hostTime, rateScaler: 1, videoRefreshPeriod: period)
    }

    /// The time of the picture that shows now.
    var now: CVTimeStamp? {
        locked {
            guard isRunning else { return nil }
            let now = CVGetCurrentHostTime()
            let pictures = (now - started) / UInt64(Self.period)
            return Self.stamp(hostTime: now, videoTime: started + pictures * UInt64(Self.period))
        }
    }
}

// MARK: - Making

/// A link to any of the displays there are.
@discardableResult
public func CVDisplayLinkCreateWithActiveCGDisplays(_ displayLinkOut: UnsafeMutablePointer<CVDisplayLink?>) -> CVReturn {
    CVDisplayLinkCreateWithCGDisplay(1, displayLinkOut)
}

@discardableResult
public func CVDisplayLinkCreateWithCGDisplay(_ displayID: CGDirectDisplayID, _ displayLinkOut: UnsafeMutablePointer<CVDisplayLink?>) -> CVReturn {
    displayLinkOut.pointee = CVDisplayLink(display: displayID)
    return kCVReturnSuccess
}

@discardableResult
public func CVDisplayLinkCreateWithCGDisplays(
    _ displayArray: UnsafeMutablePointer<CGDirectDisplayID>,
    _ count: CFIndex,
    _ displayLinkOut: UnsafeMutablePointer<CVDisplayLink?>
) -> CVReturn {
    guard count > 0 else { return kCVReturnInvalidArgument }
    return CVDisplayLinkCreateWithCGDisplay(displayArray[0], displayLinkOut)
}

@discardableResult
public func CVDisplayLinkCreateWithOpenGLDisplayMask(_ mask: CGOpenGLDisplayMask, _ displayLinkOut: UnsafeMutablePointer<CVDisplayLink?>) -> CVReturn {
    CVDisplayLinkCreateWithActiveCGDisplays(displayLinkOut)
}

// MARK: - Running

/// Sets what's called for each picture; a link with nothing to call doesn't
/// start.
@discardableResult
public func CVDisplayLinkSetOutputCallback(
    _ displayLink: CVDisplayLink, _ callback: CVDisplayLinkOutputCallback?, _ userInfo: UnsafeMutableRawPointer?
) -> CVReturn {
    guard let callback else {
        displayLink.set(nil)
        return kCVReturnSuccess
    }
    let context = UInt(bitPattern: userInfo)
    displayLink.set { callback($0, $1, $2, $3, $4, UnsafeMutableRawPointer(bitPattern: context)) }
    return kCVReturnSuccess
}

@discardableResult
public func CVDisplayLinkSetOutputHandler(_ displayLink: CVDisplayLink, _ handler: @escaping CVDisplayLinkOutputHandler) -> CVReturn {
    displayLink.set(handler)
    return kCVReturnSuccess
}

@discardableResult
public func CVDisplayLinkStart(_ displayLink: CVDisplayLink) -> CVReturn {
    displayLink.start()
}

/// Stops a link, which calls back once more at most, if it's about to.
@discardableResult
public func CVDisplayLinkStop(_ displayLink: CVDisplayLink) -> CVReturn {
    displayLink.stop()
}

@discardableResult
public func CVDisplayLinkIsRunning(_ displayLink: CVDisplayLink) -> Bool {
    displayLink.running
}

// MARK: - Displays and times

@discardableResult
public func CVDisplayLinkSetCurrentCGDisplay(_ displayLink: CVDisplayLink, _ displayID: CGDirectDisplayID) -> CVReturn {
    displayLink.currentDisplay = displayID
    return kCVReturnSuccess
}

@discardableResult
public func CVDisplayLinkGetCurrentCGDisplay(_ displayLink: CVDisplayLink) -> CGDirectDisplayID {
    displayLink.currentDisplay
}

/// Makes the link's display the one a context draws to: the one it has, as
/// there's one.
@discardableResult
public func CVDisplayLinkSetCurrentCGDisplayFromOpenGLContext(
    _ displayLink: CVDisplayLink, _ cglContext: CGLContextObj, _ cglPixelFormat: CGLPixelFormatObj
) -> CVReturn {
    kCVReturnSuccess
}

/// The time from a picture to the next, as the display says it.
@discardableResult
public func CVDisplayLinkGetNominalOutputVideoRefreshPeriod(_ displayLink: CVDisplayLink) -> CVTime {
    CVTime(timeValue: CVDisplayLink.period, timeScale: 1_000_000_000)
}

/// The seconds from a picture to the next, as measured; 0 until it runs.
@discardableResult
public func CVDisplayLinkGetActualOutputVideoRefreshPeriod(_ displayLink: CVDisplayLink) -> Double {
    displayLink.running ? Double(CVDisplayLink.period) / 1e9 : 0
}

/// The time from a picture's being ready to its showing: none is known.
@discardableResult
public func CVDisplayLinkGetOutputVideoLatency(_ displayLink: CVDisplayLink) -> CVTime {
    .zero
}

/// The time of the picture that shows now;
/// `kCVReturnDisplayLinkNotRunning` unless it runs.
@discardableResult
public func CVDisplayLinkGetCurrentTime(_ displayLink: CVDisplayLink, _ outTime: UnsafeMutablePointer<CVTimeStamp>) -> CVReturn {
    guard let now = displayLink.now else { return kCVReturnDisplayLinkNotRunning }
    outTime.pointee = now
    return kCVReturnSuccess
}

/// Gives the fields of `outTime` that its flags ask for, of the moment
/// `inTime` says, by the host's clock or the display's.
@discardableResult
public func CVDisplayLinkTranslateTime(
    _ displayLink: CVDisplayLink, _ inTime: UnsafePointer<CVTimeStamp>, _ outTime: UnsafeMutablePointer<CVTimeStamp>
) -> CVReturn {
    guard displayLink.running else { return kCVReturnDisplayLinkNotRunning }
    let given = inTime.pointee, asked = outTime.pointee.flagOptions
    let host: Double
    if given.flagOptions.contains(.hostTimeValid) {
        host = Double(given.hostTime)
    } else if given.flagOptions.contains(.videoTimeValid), given.videoTimeScale > 0 {
        host = Double(given.videoTime) / Double(given.videoTimeScale) * 1e9
    } else {
        return kCVReturnInvalidArgument
    }
    guard host >= 0, host < 0x1p62 else { return kCVReturnInvalidArgument }
    if asked.contains(.hostTimeValid) { outTime.pointee.hostTime = UInt64(host) }
    if asked.contains(.videoTimeValid) {
        if outTime.pointee.videoTimeScale <= 0 { outTime.pointee.videoTimeScale = 1_000_000_000 }
        outTime.pointee.videoTime = Int64(clamping: Int(host * Double(outTime.pointee.videoTimeScale) / 1e9))
    }
    if asked.contains(.rateScalarValid) { outTime.pointee.rateScalar = 1 }
    if asked.contains(.videoRefreshPeriodValid) { outTime.pointee.videoRefreshPeriod = CVDisplayLink.period }
    return kCVReturnSuccess
}

/// The number that says an object is a display link.
@discardableResult
public func CVDisplayLinkGetTypeID() -> CFTypeID {
    CFTypeID(bitPattern: ObjectIdentifier(CVDisplayLink.self).hashValue)
}
