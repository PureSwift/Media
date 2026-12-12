import CoreMedia
import Foundation

/// An asset as a player plays it: whether it's ready, how long it lasts,
/// how large its pictures are, and where playback is.
///
/// An item is opened by the player it's given to, on the player's thread,
/// so its values are unknown until its `status` is `.readyToPlay`. They
/// may be read from any thread. There is no key-value observing here: a
/// player's periodic time observer, the notifications below, or
/// `statusUpdates` tell when they change.
public class AVPlayerItem: NSObject, @unchecked Sendable {

    public enum Status: Int, Hashable, Sendable {
        /// Not opened yet.
        case unknown = 0
        case readyToPlay = 1
        /// Couldn't be opened or decoded; see `error`.
        case failed = 2
    }

    /// Posted, with the item as its object, when the item has played to
    /// its end, from the player's thread.
    public static let didPlayToEndTimeNotification = Notification.Name("AVPlayerItemDidPlayToEndTimeNotification")

    /// Posted, with the item as its object, when the item stopped before
    /// its end because it couldn't be read or decoded.
    public static let failedToPlayToEndTimeNotification = Notification.Name("AVPlayerItemFailedToPlayToEndTimeNotification")

    /// Posted, with the item as its object, when the item's time moves
    /// other than by playing: when it's ready, where it starts; when a
    /// seek or a step moves it; and when it pauses at its end. From the
    /// player's thread, where Apple's is from the main one.
    public static let timeJumpedNotification = Notification.Name("AVPlayerItemTimeJumpedNotification")

    public let asset: AVAsset

    /// What the player found, and where it is.
    package struct State {
        package var status = Status.unknown
        package var duration = CMTime.indefinite
        package var presentationSize = CGSize.zero
        package var error: Error?
        package var currentTime = CMTime.zero
        package var isHardwareDecoded = false
        package var tracks: [AVPlayerItemTrack] = []
        /// How many pictures a second it has; zero without video.
        package var frameRate = 0.0
    }

    private let lock = NSLock()

    private var state = State()

    /// The player that has it: an item plays in one player only.
    private var owner: ObjectIdentifier?

    /// That player, to seek in.
    private weak var player: AVPlayer?

    /// Where it was sought to while no player was playing it: where it
    /// starts, when one does.
    private var start: (time: CMTime, toleranceBefore: CMTime)?

    /// Where the last step moves it to, until it's there, and which step
    /// that was: the next one goes on from it.
    private var stepping: (target: CMTime, number: Int)?

    private var steps = 0

    /// Which of its tracks of sound it plays.
    package enum SoundChoice: Hashable, Sendable {
        case automatic
        case track(CMPersistentTrackID)
        case none
    }

    private var sound = SoundChoice.automatic

    private var forwardEnd = CMTime.invalid

    private var reverseEnd = CMTime.invalid

    /// Those told its status.
    private var statusFeeds: [ObjectIdentifier: UpdateFeed<Status>] = [:]

    public init(asset: AVAsset) {
        self.asset = asset
    }

    public convenience init(url: URL) {
        self.init(asset: AVURLAsset(url: url))
    }

    public var status: Status {
        read { $0.status }
    }

    /// How long the item lasts; indefinite before it's ready, and for a
    /// stream that doesn't say.
    public var duration: CMTime {
        read { $0.duration }
    }

    /// The size its pictures are shown at, in pixels, with square pixels;
    /// zero before it's ready, and without video.
    public var presentationSize: CGSize {
        read { $0.presentationSize }
    }

    /// Why it failed.
    public var error: Error? {
        read { $0.error }
    }

    /// Where playback is.
    public func currentTime() -> CMTime {
        read { $0.currentTime }
    }

    /// Its asset's tracks, as it plays them: none until it's ready.
    public var tracks: [AVPlayerItemTrack] {
        read { $0.tracks }
    }

    /// A track of its own was enabled or disabled: its player is told.
    package func tracksChanged() {
        lock.withLock { player }?.itemChangedTracks(self)
    }

    // MARK: Which sound is played

    /// Which option of each of its asset's groups it plays.
    public var currentMediaSelection: AVMediaSelection {
        AVMediaSelection(sound: soundChoice)
    }

    /// Plays `mediaSelectionOption` of `group`, in place of what it did, or
    /// none, for nil: another track of sound, or silence. Playing, it goes
    /// on from where it is.
    public func select(_ mediaSelectionOption: AVMediaSelectionOption?, in group: AVMediaSelectionGroup) {
        guard group.options.contains(where: { $0.mediaType == .audio }) else { return }
        let choice: SoundChoice
        if let mediaSelectionOption {
            guard group.options.contains(mediaSelectionOption) else { return }
            choice = .track(mediaSelectionOption.track.trackID)
        } else {
            guard group.allowsEmptySelection else { return }
            choice = .none
        }
        setSound(choice)
    }

    /// Plays what's played unless another is chosen: the default option.
    public func selectMediaOptionAutomatically(in group: AVMediaSelectionGroup) {
        guard group.options.contains(where: { $0.mediaType == .audio }) else { return }
        setSound(.automatic)
    }

    /// The session's: which of its tracks of sound to play.
    package var soundChoice: SoundChoice {
        lock.withLock { sound }
    }

    private func setSound(_ choice: SoundChoice) {
        let isChange = lock.withLock {
            defer { sound = choice }
            return sound != choice
        }
        if isChange { tracksChanged() }
    }

    // MARK: What can be played

    /// Whether it plays backward: once it's ready, it does, without sound.
    public var canPlayReverse: Bool { isReady }

    /// Whether it plays faster than its own rate.
    public var canPlayFastForward: Bool { isReady }

    /// Whether it plays slower than its own rate.
    public var canPlaySlowForward: Bool { isReady }

    /// Whether it plays backward faster than its own rate.
    public var canPlayFastReverse: Bool { isReady }

    /// Whether it plays backward slower than its own rate.
    public var canPlaySlowReverse: Bool { isReady }

    private var isReady: Bool {
        read { $0.status == .readyToPlay }
    }

    /// The times it can be sought to, as `NSValue`s of `CMTimeRange`: all
    /// of it once it's ready, and none before, or of a stream that doesn't
    /// say how long it lasts.
    public var seekableTimeRanges: [NSValue] {
        let duration = read { $0.status == .readyToPlay ? $0.duration : .invalid }
        guard duration.isNumeric else { return [] }
        return [NSValue(timeRange: CMTimeRange(start: .zero, duration: duration))]
    }

    /// The times it has ready to play. What's read isn't kept track of:
    /// it says all that can be sought to.
    public var loadedTimeRanges: [NSValue] {
        seekableTimeRanges
    }

    // MARK: Seeking

    /// Moves to `time`: in its player, when that's playing it, and
    /// otherwise where it starts once one does.
    public func seek(to time: CMTime, completionHandler: (@Sendable (Bool) -> Void)?) {
        seek(to: time, toleranceBefore: .positiveInfinity, toleranceAfter: .positiveInfinity, exactly: true, completionHandler: completionHandler)
    }

    /// Moves to `time`, or as much as `toleranceBefore` earlier, where
    /// that's sooner done, as the player's seek does.
    public func seek(
        to time: CMTime, toleranceBefore: CMTime, toleranceAfter: CMTime, completionHandler: (@Sendable (Bool) -> Void)?
    ) {
        seek(to: time, toleranceBefore: toleranceBefore, toleranceAfter: toleranceAfter, exactly: false, completionHandler: completionHandler)
    }

    /// Moves to `time`, and returns whether it did.
    @discardableResult
    public func seek(to time: CMTime) async -> Bool {
        await withCheckedContinuation { continuation in
            seek(to: time) { continuation.resume(returning: $0) }
        }
    }

    /// Moves to `time`, or as much as `toleranceBefore` earlier, and
    /// returns whether it did.
    @discardableResult
    public func seek(to time: CMTime, toleranceBefore: CMTime, toleranceAfter: CMTime) async -> Bool {
        await withCheckedContinuation { continuation in
            seek(to: time, toleranceBefore: toleranceBefore, toleranceAfter: toleranceAfter) { continuation.resume(returning: $0) }
        }
    }

    private func seek(
        to time: CMTime, toleranceBefore: CMTime, toleranceAfter: CMTime, exactly: Bool, completionHandler: (@Sendable (Bool) -> Void)?
    ) {
        guard time.isNumeric else {
            completionHandler?(false)
            return
        }
        let handler = completionHandler ?? { _ in }
        if let player = lock.withLock({ self.player }), player.currentItem === self {
            if exactly {
                player.seek(to: time, completionHandler: handler)
            } else {
                player.seek(to: time, toleranceBefore: toleranceBefore, toleranceAfter: toleranceAfter, completionHandler: handler)
            }
            return
        }
        // No player is playing it: it starts there.
        lock.lock()
        let from = max(time, .zero)
        start = (from, exactly ? .zero : toleranceBefore)
        state.currentTime = from
        lock.unlock()
        handler(true)
    }

    // MARK: Where playing ends

    /// Where playing forward ends, before the item's own end: there the
    /// player does as at the item's end, and the notification is posted.
    /// Invalid, as it is to begin with, for the item's end; so does a time
    /// at or past that count here. Told to play from exactly there, the
    /// player does nothing, and from past it, ends at once. Seeking and
    /// stepping go past it.
    public var forwardPlaybackEndTime: CMTime {
        get { lock.withLock { forwardEnd } }
        set { lock.withLock { forwardEnd = newValue } }
    }

    /// Where playing backward ends, after the item's start. Invalid for
    /// the item's start.
    public var reversePlaybackEndTime: CMTime {
        get { lock.withLock { reverseEnd } }
        set { lock.withLock { reverseEnd = newValue } }
    }

    // MARK: Stepping

    /// Whether it steps forward: once it's ready, it does.
    public var canStepForward: Bool { isReady }

    /// Whether it steps backward.
    public var canStepBackward: Bool { isReady }

    /// Pauses its player, and moves `stepCount` pictures on, or back when
    /// that's negative: to where each starts, and no further than its
    /// start or its end. Sound alone moves a quarter of a second a step.
    /// It does nothing in an item no player is playing.
    ///
    /// Pictures are counted by the video's frame rate, which is where
    /// they are when they're evenly spaced.
    public func step(byCount stepCount: Int) {
        guard let player = lock.withLock({ self.player }), player.currentItem === self, isReady else { return }
        player.pause()
        lock.lock()
        let from = stepping?.target ?? state.currentTime
        let end = state.duration
        let frameRate = state.frameRate
        var target: CMTime
        if frameRate > 0 {
            // The picture it's in, and that many from it.
            let picture = (from.seconds * frameRate + 0.001).rounded(.down) + Double(stepCount)
            target = CMTime(seconds: picture / frameRate, preferredTimescale: 90000)
        } else {
            target = from + CMTime(value: Int64(stepCount), timescale: 4)
        }
        target = max(target, .zero)
        if end.isNumeric { target = min(target, end) }
        guard stepCount != 0, target != from else {
            lock.unlock()
            return
        }
        steps += 1
        let number = steps
        stepping = (target, number)
        lock.unlock()
        player.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            guard let self else { return }
            self.lock.withLock {
                if self.stepping?.number == number { self.stepping = nil }
            }
        }
    }

    /// The session's, as it opens the item: where it was sought to before.
    package func takeStart() -> (time: CMTime, toleranceBefore: CMTime)? {
        lock.lock()
        defer { lock.unlock() }
        defer { start = nil }
        return start
    }

    /// Whether its last picture was decoded on the GPU, not in software.
    package var isHardwareDecoded: Bool {
        read { $0.isHardwareDecoded }
    }

    private func read<Value>(_ body: (State) -> Value) -> Value {
        lock.lock()
        defer { lock.unlock() }
        return body(state)
    }

    /// The player's: what it found, or where it is.
    package func update(_ body: (inout State) -> Void) {
        lock.lock()
        let old = state.status
        body(&state)
        let feeds = state.status == old ? [] : Array(statusFeeds.values)
        lock.unlock()
        feeds.forEach { feed in feed.send { status } }
    }

    /// The `status`: as it is now, then each time it changes, until the
    /// item goes away.
    public var statusUpdates: AsyncStream<Status> {
        let (stream, continuation) = AsyncStream<Status>.makeStream()
        let feed = UpdateFeed(continuation)
        let identifier = ObjectIdentifier(feed)
        lock.lock()
        statusFeeds[identifier] = feed
        lock.unlock()
        continuation.onTermination = { [weak self] _ in
            guard let self else { return }
            self.lock.lock()
            let feed = self.statusFeeds.removeValue(forKey: identifier)
            self.lock.unlock()
            // Let go of outside the lock.
            _ = feed
        }
        feed.send { status }
        return stream
    }

    /// The player's: takes the item, unless another player has it.
    package func claim(by player: AVPlayer) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        let identifier = ObjectIdentifier(player)
        guard owner == nil || owner == identifier else { return false }
        owner = identifier
        self.player = player
        return true
    }
}

extension NSValue {

    /// A value holding a time range, as `seekableTimeRanges` gives.
    public convenience init(timeRange: CMTimeRange) {
        var range = timeRange
        self.init(bytes: &range, objCType: NSValue.timeRangeType)
    }

    /// The time range it holds; invalid, when it holds something else.
    public var timeRangeValue: CMTimeRange {
        guard String(cString: objCType) == String(cString: NSValue.timeRangeType) else { return .invalid }
        var range = CMTimeRange.invalid
        getValue(&range)
        return range
    }

    /// A time range's bytes, to Foundation, which has no name for it.
    private static let timeRangeType: [CChar] = Array("[\(MemoryLayout<CMTimeRange>.size)c]".utf8CString)
}

extension Notification.Name {

    public static let AVPlayerItemDidPlayToEndTime = AVPlayerItem.didPlayToEndTimeNotification

    public static let AVPlayerItemFailedToPlayToEndTime = AVPlayerItem.failedToPlayToEndTimeNotification
}
