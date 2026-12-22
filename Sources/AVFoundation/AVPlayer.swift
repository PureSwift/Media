import CacaoRender
import CoreMedia
import Foundation
import MediaPlayback

/// Plays an item: its pictures to a surface a `VideoPlayer` shows, in step
/// with its sound, which goes to SDL's default playback device.
///
/// The item is opened, read and decoded on a thread of the player's, so
/// nothing here waits for it, and all of it may be called from any thread.
/// There is no key-value observing: a periodic time observer tells where
/// playback is, the item's notifications when it ends, and the streams of
/// updates what the player is doing as it changes.
///
/// An item plays at a thirty-second of its own rate to thirty-two times
/// it, its sound at the same pitch, and backward at those rates, its sound
/// reversed. As with Apple's, `play` at an item's end plays
/// nothing, and the player is paused again at once: seek back first.
public class AVPlayer: NSObject, @unchecked Sendable {

    public enum Status: Int, Hashable, Sendable {
        case unknown = 0
        case readyToPlay = 1
        case failed = 2
    }

    public enum TimeControlStatus: Int, Hashable, Sendable {
        case paused = 0
        /// Asked to play, with an item that isn't ready yet.
        case waitingToPlayAtSpecifiedRate = 1
        case playing = 2
    }

    public enum ActionAtItemEnd: Int, Hashable, Sendable {
        /// An `AVQueuePlayer` goes on to its next item, playing. Not for a
        /// player without a queue, where setting it stops the program, as
        /// Apple's throws.
        case advance = 0
        /// Pauses at the item's end.
        case pause = 1
        /// Stays on the item, still playing: its time runs on past its
        /// end, as Apple's does, until it's paused or moved.
        case none = 2
    }

    /// Posted, with the player as its object, when `rate` has changed:
    /// from the thread that changed it, or the player's own when the item
    /// ended or failed.
    public static let rateDidChangeNotification = Notification.Name("AVPlayerRateDidChangeNotification")

    /// Where the item's pictures are published, for a view to show.
    package let surface = ExternalSurface()

    private let lock = NSLock()

    // Guarded by the lock.
    private var session: PlaybackSession?
    /// The items to play after the current one, in a player with a queue.
    private var upcoming: [AVPlayerItem] = []
    /// The first of them, opened ahead of its turn.
    private var prerolled: PlaybackSession?
    /// Whether to play, while there's no item to.
    private var wantsPlay = false
    /// The rate it plays at, when it plays, and the rate `play` plays at.
    private var playRate: Float = 1
    private var playDefaultRate: Float = 1
    private var playVolume: Float = 1
    private var playMuted = false
    private var endAction = ActionAtItemEnd.pause
    private var timeObservers: [TimeObserver] = []
    private var changeHandlers: [ObjectIdentifier: @Sendable () -> Void] = [:]
    /// The rate its observers were last told.
    private var toldRate: Float = 0

    /// What the sound goes to, in place of SDL's device.
    private let makeOutput: PlaybackSession.OutputMaker?

    /// Creates a player with no item.
    public override init() {
        makeOutput = nil
        super.init()
    }

    /// Creates a player for the media at `url`.
    public convenience init(url: URL) {
        self.init(playerItem: AVPlayerItem(url: url))
    }

    public init(playerItem item: AVPlayerItem?) {
        makeOutput = nil
        super.init()
        replaceCurrentItem(with: item)
    }

    /// Creates a player whose sound goes to what `audioOutput` makes, on
    /// the player's thread, for each item, or nowhere when it makes
    /// nothing: for a test to hear it.
    package init(playerItem item: AVPlayerItem?, audioOutput: @escaping @Sendable () -> (any AudioOutput)?) {
        makeOutput = audioOutput
        super.init()
        replaceCurrentItem(with: item)
    }

    deinit {
        prerolled?.cancel()
        session?.cancel()
    }

    // MARK: Item

    public var currentItem: AVPlayerItem? {
        locked { session?.item }
    }

    /// Plays `item` in place of the current one, or nothing. An item plays
    /// in one player only. In a player with a queue, the items after the
    /// current one stay, and the next is played in place of nothing.
    public func replaceCurrentItem(with item: AVPlayerItem?) {
        if let item { claim(item) }
        updateQueue { queue in
            guard queue.first !== item else { return nil }
            guard let item else {
                queue.removeFirst()
                return nil
            }
            queue.removeAll { $0 === item }
            if queue.isEmpty {
                queue = [item]
            } else {
                queue[0] = item
            }
            return nil
        }
    }

    /// Takes the item for this player: one plays in one player only.
    internal func claim(_ item: AVPlayerItem) {
        precondition(item.claim(by: self), "An AVPlayerItem cannot be associated with more than one instance of AVPlayer")
    }

    /// The current item, and those to play after it.
    internal var queuedItems: [AVPlayerItem] {
        locked { (session.map { [$0.item] } ?? []) + upcoming }
    }

    /// Whether it has a queue, and goes on to the next item at one's end.
    internal var hasQueue: Bool { false }

    /// Changes the current item and those after it, as one list, and plays
    /// the first where that's another than before: playing or not as
    /// `change` returns, or as it was, for nil.
    ///
    /// At an item's end, the next goes on as it was opened ahead; any
    /// other change starts it afresh.
    internal func updateQueue(atItemEnd: Bool = false, _ change: (inout [AVPlayerItem]) -> Bool?) {
        var stale: PlaybackSession?
        var promoted: Bool?
        let (old, new): (PlaybackSession?, PlaybackSession?) = locked {
            var queue = (session.map { [$0.item] } ?? []) + upcoming
            let plays = change(&queue)
            upcoming = Array(queue.dropFirst())
            let item = queue.first
            guard session?.item !== item else {
                // Another item may be next now.
                if let ahead = prerolled, ahead.item !== upcoming.first {
                    stale = ahead
                    prerolled = nil
                }
                return (nil, nil)
            }
            let old = session
            let playing = plays ?? old?.isPlayRequested ?? wantsPlay
            wantsPlay = playing
            if atItemEnd, let ahead = prerolled, ahead.item === item {
                prerolled = nil
                session = ahead
                promoted = playing
                for index in timeObservers.indices { timeObservers[index].last = nil }
                return (old, ahead)
            }
            stale = prerolled
            prerolled = nil
            session = item.map {
                PlaybackSession(
                    item: $0, surface: surface, owner: self, wantsPlay: playing, rate: heardRate,
                    volume: heardVolume, isMuted: playMuted,
                    lane: OutputLane(make: makeOutput ?? PlaybackSession.sdlOutput)
                )
            }
            for index in timeObservers.indices { timeObservers[index].last = nil }
            return (old, session)
        }
        stale?.cancel()
        if let promoted {
            old?.retire()
            new?.promote(playing: promoted)
        } else {
            old?.cancel()
            new?.start()
        }
        if old != nil, new == nil {
            // Nothing to show: a clear pixel.
            withUnsafeBytes(of: UInt32(0)) { surface.publish(pixels: $0, width: 1, height: 1) }
        }
        if old != nil || new != nil { notifyChange() }
    }

    /// Always ready: whether there's something to play is the item's
    /// `status`.
    public var status: Status { .readyToPlay }

    public var error: Error? { nil }

    // MARK: Playing

    /// Plays at `defaultRate`; not at all, when that's zero.
    public func play() {
        rate = defaultRate
    }

    /// Plays at `rate` times the item's own rate, now.
    public func playImmediately(atRate rate: Float) {
        self.rate = rate
    }

    public func pause() {
        setPlaying(false)
    }

    /// The rate it plays at while playing, or asked to, where 1 is the
    /// item's own, and 0 while paused. Setting a rate plays at it,
    /// backward below zero, with its sound reversed, and zero pauses. As
    /// Apple's, it says the rate it was given; one whose size is outside
    /// `AVPlayer.rates` is played at the nearest within.
    public var rate: Float {
        get { locked { (session?.isPlayRequested ?? wantsPlay) ? playRate : 0 } }
        set { newValue != 0 && !newValue.isNaN ? setPlaying(true, atRate: newValue) : setPlaying(false) }
    }

    /// The rate `play` plays at: 1, the item's own, unless set.
    public var defaultRate: Float {
        get { locked { playDefaultRate } }
        set { locked { playDefaultRate = newValue } }
    }

    /// The rates an item plays at: a thirty-second of its own, to
    /// thirty-two times.
    public static let rates: ClosedRange<Float> = (1.0 / 32)...32

    /// The rate the item is played at, for the rate asked for. Called
    /// with the lock.
    private var heardRate: Double {
        let size = Double(min(max(abs(playRate), AVPlayer.rates.lowerBound), AVPlayer.rates.upperBound))
        return playRate < 0 ? -size : size
    }

    /// How loud the item is played, for the volume asked for: no louder
    /// than it is. Called with the lock.
    private var heardVolume: Double {
        Double(min(max(playVolume, 0), 1))
    }

    /// How loud the sound plays: as the item has it at 1, the loudest,
    /// down to silent at 0. As Apple's, it says the volume it was given;
    /// one outside those is played as the nearest of them.
    public var volume: Float {
        get { locked { playVolume } }
        set { setSound { playVolume = newValue.isNaN ? playVolume : newValue } }
    }

    /// Whether the sound isn't heard, whatever the `volume`, which is kept.
    public var isMuted: Bool {
        get { locked { playMuted } }
        set { setSound { playMuted = newValue } }
    }

    /// An item of its own had a track enabled or disabled.
    internal func itemChangedTracks(_ item: AVPlayerItem) {
        let (session, ahead) = locked { (self.session, prerolled) }
        session?.wake()
        ahead?.wake()
    }

    private func setSound(_ change: () -> Void) {
        let (session, ahead, volume, muted) = locked {
            change()
            return (self.session, prerolled, heardVolume, playMuted)
        }
        session?.setVolume(volume, isMuted: muted)
        ahead?.setVolume(volume, isMuted: muted)
        notifyChange()
    }

    public var timeControlStatus: TimeControlStatus {
        let (item, playing, waits) = locked {
            (session?.item, session?.isPlayRequested ?? wantsPlay, session?.isWaitingAfterFailure ?? false)
        }
        // An item that failed while asked to play still waits, as
        // Apple's, though its rate is 0.
        guard playing || waits else { return .paused }
        return item?.status == .readyToPlay ? .playing : .waitingToPlayAtSpecifiedRate
    }

    /// What happens when the item ends: the player pauses, unless told to
    /// stay, or, with a queue, to go on.
    public var actionAtItemEnd: ActionAtItemEnd {
        get { locked { endAction } }
        set {
            precondition(newValue != .advance || hasQueue, "AVPlayerActionAtItemEndAdvance is not allowed for a player of class AVPlayer")
            locked { endAction = newValue }
            if newValue != .advance { dropPrerolled() }
        }
    }

    private var isPlayRequested: Bool {
        locked { session?.isPlayRequested ?? wantsPlay }
    }

    private func setPlaying(_ playing: Bool, atRate rate: Float? = nil) {
        let (session, heard, rateChanged, tells): (PlaybackSession?, Double, Bool, Bool) = locked {
            wantsPlay = playing
            let old = self.playRate
            if let rate { self.playRate = rate }
            // The rate asked for is told of now, whatever the item makes
            // of it: at its end it's paused again at once, and told of
            // again.
            let asked = playing ? self.playRate : 0
            defer { toldRate = asked }
            return (self.session, heardRate, self.playRate != old, asked != toldRate)
        }
        if tells {
            NotificationCenter.default.post(name: AVPlayer.rateDidChangeNotification, object: self)
        }
        // What was queued is queued again at the new rate.
        if rateChanged { dropPrerolled() }
        if rate != nil { session?.setRate(heard) }
        session?.setPlaying(playing)
        notifyChange()
    }

    // MARK: Time

    /// Where playback is; not a time, with no item, as Apple's.
    public func currentTime() -> CMTime {
        currentItem?.currentTime() ?? .invalid
    }

    /// Moves to `time`, showing the picture then: exactly, unlike Apple's,
    /// which may land near it. The seeks that take tolerances land early
    /// where that's sooner done.
    public func seek(to time: CMTime) {
        seek(to: time) { _ in }
    }

    /// Moves to `time`, then calls the handler, on the player's thread,
    /// with whether it did: not when another seek came first, or with no
    /// item.
    public func seek(to time: CMTime, completionHandler: @escaping @Sendable (Bool) -> Void) {
        guard time.isNumeric, let session = locked({ self.session }) else {
            completionHandler(false)
            return
        }
        dropPrerolled()
        session.seek(to: time, handler: completionHandler)
    }

    /// Moves to `time`, or as much as `toleranceBefore` earlier, where
    /// that's sooner done: to the keyframe at or before `time`, when it's
    /// that near, which shows a picture without decoding those before it,
    /// as scrubbing wants. It never lands after `time`, whatever
    /// `toleranceAfter` is.
    public func seek(to time: CMTime, toleranceBefore: CMTime, toleranceAfter: CMTime) {
        seek(to: time, toleranceBefore: toleranceBefore, toleranceAfter: toleranceAfter) { _ in }
    }

    /// Moves to `time`, or as much as `toleranceBefore` earlier, then calls
    /// the handler, on the player's thread, with whether it did.
    public func seek(
        to time: CMTime,
        toleranceBefore: CMTime,
        toleranceAfter: CMTime,
        completionHandler: @escaping @Sendable (Bool) -> Void
    ) {
        guard time.isNumeric, let session = locked({ self.session }) else {
            completionHandler(false)
            return
        }
        dropPrerolled()
        session.seek(to: time, toleranceBefore: toleranceBefore, handler: completionHandler)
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

    // MARK: Observing time

    private struct TimeObserver {
        let token: TimeObserverToken
        let interval: CMTime
        let queue: DispatchQueue
        let block: @Sendable (CMTime) -> Void
        /// The time it was last told.
        var last: CMTime?
    }

    private final class TimeObserverToken: NSObject, @unchecked Sendable {}

    /// Calls `block` on `queue`, or the main queue, as playback passes each
    /// `interval`, and when it starts, stops or jumps. Returns what
    /// `removeTimeObserver` takes.
    public func addPeriodicTimeObserver(
        forInterval interval: CMTime,
        queue: DispatchQueue?,
        using block: @escaping @Sendable (CMTime) -> Void
    ) -> Any {
        let token = TimeObserverToken()
        locked {
            timeObservers.append(TimeObserver(token: token, interval: interval, queue: queue ?? .main, block: block))
        }
        return token
    }

    public func removeTimeObserver(_ observer: Any) {
        guard let token = observer as? TimeObserverToken else { return }
        locked { timeObservers.removeAll { $0.token === token } }
    }

    // MARK: The session's

    /// The item became ready, or failed.
    internal func sessionChanged(_ session: PlaybackSession) {
        guard locked({ self.session === session }) else { return }
        notifyChange()
    }

    /// The session's item played to its end. Returns what the player does:
    /// goes on from it, to the next in its queue, playing, or to nothing
    /// after the last, still asked to play, as Apple's is, and the
    /// session is done with; or pauses; or stays on it, playing. Played
    /// backward to its start, it only pauses or stays.
    internal func sessionEnded(_ session: PlaybackSession, backward: Bool) -> PlaybackSession.AtEnd {
        let action = actionAtItemEnd
        guard action != .none else { return .stays }
        guard hasQueue, action == .advance, !backward else { return .pauses }
        var advanced = false
        updateQueue(atItemEnd: true) { queue in
            guard endAction == .advance, queue.first === session.item else { return nil }
            queue.removeFirst()
            // Past any that couldn't be opened ahead.
            while let next = queue.first, next.status == .failed { queue.removeFirst() }
            advanced = true
            return true
        }
        return advanced ? .advanced : .pauses
    }

    /// The session's item can't be played. Returns whether the player
    /// went on from it, as a queue does: to the next, playing if it was
    /// asked to, or to nothing after the last.
    internal func sessionFailed(_ session: PlaybackSession) -> Bool {
        guard hasQueue else { return false }
        var advanced = false
        updateQueue { queue in
            guard endAction == .advance, queue.first === session.item else { return nil }
            queue.removeFirst()
            advanced = true
            return wantsPlay
        }
        return advanced
    }

    /// The session's item is near its end, playing: the next in the queue
    /// is opened, to stand by.
    internal func sessionNearsEnd(_ session: PlaybackSession) {
        let ahead: PlaybackSession? = locked {
            guard hasQueue, endAction == .advance, self.session === session, prerolled == nil else { return nil }
            guard let next = upcoming.first else { return nil }
            let ahead = PlaybackSession(
                item: next, surface: surface, owner: self, wantsPlay: false, rate: heardRate,
                volume: heardVolume, isMuted: playMuted,
                lane: OutputLane(after: session.lane), isStandby: true
            )
            prerolled = ahead
            return ahead
        }
        ahead?.start()
    }

    /// The session's item has queued the last of its sound: the next
    /// item's may follow it.
    internal func sessionGaveItsSound(_ session: PlaybackSession) {
        locked { self.session === session ? prerolled : nil }?.goLive()
    }

    /// The session's sound starts over: the item opened ahead is let go,
    /// to be opened again.
    internal func sessionReset(_ session: PlaybackSession) {
        guard locked({ self.session === session }) else { return }
        dropPrerolled()
    }

    /// Lets go of the item opened ahead, whose sound may be queued behind
    /// sound that's about to be dropped, or isn't to play next after all.
    private func dropPrerolled() {
        let stale: PlaybackSession? = locked {
            defer { prerolled = nil }
            return prerolled
        }
        stale?.cancel()
    }

    /// Playback is at `time`, having started, stopped or been moved there
    /// when it's a jump.
    internal func sessionMoved(_ session: PlaybackSession, to time: CMTime, isJump: Bool) {
        let due: [TimeObserver]? = locked { () -> [TimeObserver]? in
            guard self.session === session else { return nil }
            var due: [TimeObserver] = []
            for index in timeObservers.indices {
                let observer = timeObservers[index]
                if !isJump, let last = observer.last, observer.interval.isNumeric {
                    let passed = time - last
                    guard passed >= observer.interval || passed < .zero else { continue }
                }
                timeObservers[index].last = time
                due.append(observer)
            }
            return due
        }
        guard let due else { return }
        for observer in due {
            observer.queue.async { observer.block(time) }
        }
        if isJump { notifyChange() }
    }

    // MARK: Changes

    /// Calls `handler`, on any thread, when the item, its status, how loud
    /// it is, or whether the player is playing changes, until the object returned
    /// goes away: what a view shows the player with, in place of key-value
    /// observing.
    package func observeChanges(_ handler: @escaping @Sendable () -> Void) -> AnyObject {
        observation(of: handler)
    }

    private func observation(of handler: @escaping @Sendable () -> Void) -> ChangeObservation {
        let observation = ChangeObservation { [weak self] observation in
            guard let self else { return }
            self.locked { self.changeHandlers[ObjectIdentifier(observation)] = nil }
        }
        locked { changeHandlers[ObjectIdentifier(observation)] = handler }
        return observation
    }

    private final class ChangeObservation: @unchecked Sendable {

        private let remove: (ChangeObservation) -> Void

        init(remove: @escaping (ChangeObservation) -> Void) {
            self.remove = remove
        }

        deinit {
            remove(self)
        }
    }

    private func notifyChange() {
        let (handlers, rateChanged): ([@Sendable () -> Void], Bool) = locked {
            let rate = (session?.isPlayRequested ?? wantsPlay) ? playRate : 0
            defer { toldRate = rate }
            return (Array(changeHandlers.values), rate != toldRate)
        }
        handlers.forEach { $0() }
        if rateChanged {
            NotificationCenter.default.post(name: AVPlayer.rateDidChangeNotification, object: self)
        }
    }

    // MARK: Updates

    /// Whether it's playing, paused or waiting to play: as it is now, then
    /// each time it changes, until the player goes away.
    public var timeControlStatusUpdates: AsyncStream<TimeControlStatus> {
        updates { $0.timeControlStatus }
    }

    /// The `rate`: as it is now, then each time it changes, as when the
    /// item ends, until the player goes away.
    public var rateUpdates: AsyncStream<Float> {
        updates { $0.rate }
    }

    /// The `currentItem`: as it is now, then each time it's replaced, until
    /// the player goes away.
    public var currentItemUpdates: AsyncStream<AVPlayerItem?> {
        updates { $0.currentItem }
    }

    private func updates<Value: Equatable & Sendable>(
        of value: @escaping @Sendable (AVPlayer) -> Value
    ) -> AsyncStream<Value> {
        let (stream, continuation) = AsyncStream<Value>.makeStream()
        let feed = UpdateFeed(continuation)
        // The stream doesn't keep the player; the player keeps the feed,
        // until the stream is done with.
        let observation = observation { [weak self] in
            guard let self else { return }
            feed.send { value(self) }
        }
        continuation.onTermination = { _ in _ = observation }
        feed.send { value(self) }
        return stream
    }

    private func locked<Result>(_ body: () -> Result) -> Result {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }
}
