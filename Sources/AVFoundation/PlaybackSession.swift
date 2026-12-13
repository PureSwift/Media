import CacaoRender
import CoreMedia
import Foundation
import MediaCore
import MediaFiles
import MediaPlayback
import MediaSDL
import PixelBuffers
import VideoCodec

/// One item playing in a player: a thread that opens the item, decodes it,
/// keeps its pictures in step with its sound, and publishes each picture
/// to the player's surface: in the GPU's own buffers when it was decoded
/// there and the compositor shows them, and converted to BGRA when not.
///
/// In a queue, the item after the one playing is opened ahead of its turn,
/// and stands by: its first picture decoded and its sound ready, nothing
/// shown. Its sound is queued behind the last of the sound before it where
/// the two can share a stream, and when its turn comes it's playing
/// already.
///
/// The player tells it what to do from any thread; everything of
/// PureSwift/Media's is made and used on the session's thread only.
internal final class PlaybackSession: @unchecked Sendable {

    typealias SeekHandler = @Sendable (Bool) -> Void

    /// What the player does when its item has played to its end.
    enum AtEnd {
        /// It went on to the next in its queue: the session is done with.
        case advanced
        /// It pauses, at the item's end.
        case pauses
        /// It stays on the item, still playing, its time running on.
        case stays
    }

    let item: AVPlayerItem

    /// Where its sound goes.
    let lane: OutputLane

    private let surface: ExternalSurface

    /// The player, told what happens.
    private weak var owner: AVPlayer?

    private let condition = NSCondition()

    // Guarded by the condition.
    private var isCancelled = false
    /// Opened ahead of its turn, which hasn't come.
    private var isStandby: Bool
    /// Its turn just came.
    private var isPromoted = false
    /// Standing by, its sound may follow the sound before it.
    private var goesLive = false
    private var wantsPlay: Bool
    /// It failed while asked to play, and hasn't been told otherwise since.
    private var waitsAfterFailure = false
    private var rate: Double
    private var volume: Double
    private var isMuted: Bool
    /// Whether the volume or muting was set since the thread last looked.
    private var soundChanged = false
    private var seeks: [(time: CMTime, toleranceBefore: CMTime, handler: SeekHandler?)] = []

    /// How long the thread sleeps between looks at the clock while playing.
    private static let tick: TimeInterval = 0.004

    /// How long it sleeps, paused, between looks at whether the compositor
    /// took a picture in the GPU's buffers.
    private static let importTick: TimeInterval = 0.1

    /// How long before an item's end the next is opened, as the clock
    /// runs.
    private static let lead: TimeInterval = 1

    /// Makes what the sound goes to, in place of SDL's device, or nothing
    /// for none.
    typealias OutputMaker = OutputLane.Maker

    /// SDL's default playback device.
    static let sdlOutput: OutputMaker = { try? SDLAudioOutput() }

    init(
        item: AVPlayerItem, surface: ExternalSurface, owner: AVPlayer, wantsPlay: Bool,
        rate: Double = 1, volume: Double = 1, isMuted: Bool = false, lane: OutputLane, isStandby: Bool = false
    ) {
        self.volume = volume
        self.isMuted = isMuted
        self.lane = lane
        self.isStandby = isStandby
        self.item = item
        self.surface = surface
        self.owner = owner
        self.wantsPlay = wantsPlay
        self.rate = rate
    }

    func start() {
        let thread = Thread { [self] in run() }
        thread.name = "AVPlayer"
        thread.start()
    }

    // MARK: The player's

    /// Whether it's playing, or will once it's ready: not after its end,
    /// or once it failed.
    var isPlayRequested: Bool {
        condition.lock()
        defer { condition.unlock() }
        return wantsPlay
    }

    /// Asked to play or not: kept also by one that failed, which says it's
    /// asked to, and plays nothing, as Apple's.
    func setPlaying(_ playing: Bool) {
        condition.lock()
        wantsPlay = playing
        waitsAfterFailure = false
        condition.signal()
        condition.unlock()
    }

    /// Whether it failed while asked to play: no longer asked to, and
    /// still waiting, as Apple's is, until it's paused or played.
    var isWaitingAfterFailure: Bool {
        condition.lock()
        defer { condition.unlock() }
        return waitsAfterFailure
    }

    /// Plays at `rate` times the item's own rate, from where it is.
    func setRate(_ rate: Double) {
        condition.lock()
        self.rate = rate
        condition.signal()
        condition.unlock()
    }

    /// Looks again at what its item wants shown and heard.
    func wake() {
        condition.lock()
        soundChanged = true
        condition.signal()
        condition.unlock()
    }

    /// Plays the sound so loud, from 0 to 1, or not at all, muted.
    func setVolume(_ volume: Double, isMuted: Bool) {
        condition.lock()
        self.volume = volume
        self.isMuted = isMuted
        soundChanged = true
        condition.signal()
        condition.unlock()
    }

    /// Moves to `time`, or up to `toleranceBefore` earlier, where a
    /// keyframe is.
    func seek(to time: CMTime, toleranceBefore: CMTime = .zero, handler: SeekHandler?) {
        condition.lock()
        let cancelled = isCancelled
        if !cancelled {
            seeks.append((time, toleranceBefore, handler))
            condition.signal()
        }
        condition.unlock()
        if cancelled { handler?(false) }
    }

    /// Standing by: the item before it has queued the last of its sound,
    /// and this one's may follow.
    func goLive() {
        condition.lock()
        if isStandby, !isCancelled {
            goesLive = true
            condition.signal()
        }
        condition.unlock()
    }

    /// Its turn has come: it shows its pictures, and plays or not as told.
    func promote(playing: Bool) {
        lane.becomeCurrent()
        condition.lock()
        isStandby = false
        isPromoted = true
        if !isCancelled { wantsPlay = playing }
        condition.signal()
        condition.unlock()
    }

    /// Its turn is over, and the next item has the sound.
    func retire() {
        lane.retire()
        cancel()
    }

    /// Stops the thread, and the sound with it.
    func cancel() {
        condition.lock()
        isCancelled = true
        let standby = isStandby
        condition.signal()
        condition.unlock()
        if standby { lane.drop() }
    }

    // MARK: The thread's

    /// A player for the media, with sound through its lane where there's a
    /// device for it, and silent where there isn't.
    private func open(_ url: URL, exportsDMABuffers: Bool) throws -> Player {
        let location = url.isFileURL ? url.path : url.absoluteString
        var decoder = PlaybackSession.videoDecoder
        decoder.exportsDMABuffers = exportsDMABuffers && decoder.hardware != .none
        let options = Player.Options(videoDecoder: decoder, sound: sound)
        if let player = try? Player(url: location, audioOutput: lane, options: options) {
            return player
        }
        return try Player(url: location, options: options)
    }

    /// The track of sound its item has chosen, as the player's own: an
    /// asset's track is numbered one more than the file's.
    private var sound: Player.Sound {
        switch item.soundChoice {
        case .automatic: .automatic
        case .track(let id): .track(Int(id) - 1)
        case .none: .none
        }
    }

    /// How pictures are decoded: on the GPU, with VA-API, where there's one
    /// that decodes the video, and in software where there isn't.
    ///
    /// `MEDIA_HARDWARE_DECODING=0` in the environment keeps to software, for
    /// a driver that misbehaves.
    private static var videoDecoder: VideoDecoder.Options {
        guard ProcessInfo.processInfo.environment["MEDIA_HARDWARE_DECODING"] != "0" else { return VideoDecoder.Options() }
        return VideoDecoder.Options(hardware: .vaapi())
    }

    private func run() {
        // Pictures stay in the GPU's buffers while the surface takes them.
        var exports = surface.acceptsPlanarFrames
        var player: Player
        do {
            player = try open(item.asset.location, exportsDMABuffers: exports)
        } catch {
            fail(error)
            return
        }
        let converter = try? PixelConverter(to: .bgra8)
        var size = CGSize.zero
        if case .video(let format)? = player.videoTrack?.format {
            let (horizontal, vertical) = format.pixelAspectRatio
            let widen = horizontal > 0 && vertical > 0 ? CGFloat(horizontal) / CGFloat(vertical) : 1
            size = CGSize(width: (CGFloat(format.width) * widen).rounded(), height: CGFloat(format.height))
        }
        if let start = item.takeStart() {
            // Sought to before it was opened: no further than its end.
            let end = player.duration
            player.seek(to: end.isNumeric ? min(start.time, end) : start.time, toleranceBefore: start.toleranceBefore)
        }
        let frameRate = player.videoTrack?.frameRate ?? 0
        let item = item
        let tracks = item.asset.tracks(asReadBy: player.tracks, lasting: player.duration).map { track in
            // Of its sound, the one played; with none, the one that would be.
            let played = player.audioTrack.map { CMPersistentTrackID($0.id + 1) }
                ?? item.currentMediaSelection.selectedMediaOption(in: item.asset.audibleGroup ?? AVMediaSelectionGroup(options: []))?.track.trackID
            let isEnabled = track.mediaType == .audio ? track.trackID == played : track.isEnabled
            return AVPlayerItemTrack(assetTrack: track, isEnabled: isEnabled) { [weak item] in item?.tracksChanged() }
        }
        let time = player.currentTime
        item.update { state in
            state.status = .readyToPlay
            state.duration = player.duration.isNumeric ? player.duration : .indefinite
            state.presentationSize = size
            state.currentTime = time
            state.frameRate = frameRate
            state.tracks = tracks
        }
        owner?.sessionChanged(self)
        NotificationCenter.default.post(name: AVPlayerItem.timeJumpedNotification, object: item)

        var shown: PixelBuffer?
        // Its pictures' track is disabled, and a clear pixel shown.
        var hidden = false
        var isPlaying = false
        // The first pass shows the first picture, paused.
        var isSettled = false
        // A picture in the GPU's buffers couldn't be published.
        var mustCopy = false
        // Standing by, its sound can't follow the sound before it.
        var staysHeld = false
        // Played to its end, or backward to its start, and still playing:
        // where its time has run on to, when that was, and which way.
        var pastEnd: (time: MediaTime, since: Date, backward: Bool)?
        // Where it was a pass ago, to tell playing across an end time
        // from starting past one.
        var lastTime = time
        // Whether to play: standing by, once its sound may follow.
        func wanted() -> Bool { isStandby ? goesLive && !staysHeld : wantsPlay }
        while true {
            // A picture in the GPU's buffers that the compositor hasn't
            // taken yet may still be refused: looked at again shortly.
            let awaitsImport = exports && surface.hasNewFrame
            condition.lock()
            while !isCancelled, seeks.isEmpty, !wanted(), !isPlaying, isSettled, !soundChanged, !isPromoted {
                guard awaitsImport else {
                    condition.wait()
                    continue
                }
                _ = condition.wait(until: Date(timeIntervalSinceNow: PlaybackSession.importTick))
                break
            }
            if !isCancelled, seeks.isEmpty, wanted(), isPlaying, !isPromoted {
                _ = condition.wait(until: Date(timeIntervalSinceNow: PlaybackSession.tick))
            }
            let cancelled = isCancelled
            let pending = seeks
            seeks = []
            let standby = isStandby
            let promoted = isPromoted
            isPromoted = false
            var wants = wanted()
            let rate = rate
            let volume = volume
            let isMuted = isMuted
            soundChanged = false
            condition.unlock()
            guard !cancelled else {
                pending.forEach { $0.handler?(false) }
                break
            }

            // The compositor can't show the GPU's buffers: the item is
            // opened again where it is, its pictures copied into memory.
            let copies = exports && (!surface.acceptsPlanarFrames || mustCopy)
            if !standby, copies {
                let time = player.currentTime
                // Its stream is opened again: nothing may be queued behind.
                owner?.sessionReset(self)
                do {
                    let reopened = try open(item.asset.location, exportsDMABuffers: false)
                    player.pause()
                    player = reopened
                } catch {
                    pending.forEach { $0.handler?(false) }
                    fail(error)
                    NotificationCenter.default.post(name: AVPlayerItem.failedToPlayToEndTimeNotification, object: item)
                    break
                }
                exports = false
                mustCopy = false
                player.seek(to: time)
                if isPlaying { player.play() }
                shown = nil
            }

            // Another track of sound chosen: played from where it is.
            if !standby, player.sound != sound {
                do {
                    try player.selectSound(sound)
                } catch {
                    pending.forEach { $0.handler?(false) }
                    fail(error)
                    NotificationCenter.default.post(name: AVPlayerItem.failedToPlayToEndTimeNotification, object: item)
                    break
                }
            }

            // The rate asked for, also of a player just opened again; where
            // the sound can't be played at it, the rate stays as it was.
            if player.rate != rate { try? player.setRate(rate) }
            if player.volume != volume { player.volume = volume }
            // The tracks it plays, unless the item's are disabled: an
            // asset's track is numbered one more than the file's.
            func isTurnedOff(_ played: MediaReader.Track?) -> Bool {
                guard let played else { return false }
                return tracks.first { $0.assetTrack?.trackID == CMPersistentTrackID(played.id + 1) }?.isTurnedOff ?? false
            }
            let showsPictures = !isTurnedOff(player.videoTrack)
            let silenced = isMuted || isTurnedOff(player.audioTrack)
            if player.isMuted != silenced { player.isMuted = silenced }
            if !standby, !showsPictures, !hidden {
                withUnsafeBytes(of: UInt32(0)) { surface.publish(pixels: $0, width: 1, height: 1) }
            }
            if hidden != !showsPictures {
                hidden = !showsPictures
                shown = nil
            }

            // Paused and sought at once, it's paused first: sought while
            // still playing, its time would have moved on from there.
            if !wants, isPlaying, pastEnd == nil, !pending.isEmpty { player.pause() }
            // Only the last of several seeks is made.
            pending.dropLast().forEach { $0.handler?(false) }
            // Whether a seek moved its time, which is told of.
            var jumped = false
            if let seek = pending.last {
                let from = pastEnd?.time ?? player.currentTime
                defer { jumped = player.currentTime != from }
                // No further than its end, as Apple's.
                let end = player.duration
                let time = end.isNumeric && seek.time.isNumeric ? min(seek.time, end) : seek.time
                player.seek(to: time, toleranceBefore: seek.toleranceBefore)
                lastTime = player.currentTime
                if pastEnd != nil {
                    // Back in the item, playing as it was.
                    pastEnd = nil
                    if isPlaying { player.play() }
                }
            }
            if let past = pastEnd, past.backward != (player.rate < 0) {
                // Turned around, it's in the item again.
                pastEnd = nil
                if isPlaying { player.play() }
            }
            if var past = pastEnd {
                let date = Date()
                if isPlaying {
                    let passed = date.timeIntervalSince(past.since) * player.rate
                    past.time = past.time + MediaTime(seconds: passed, timescale: 1_000_000)
                }
                past.since = date
                pastEnd = past
            }
            // At its end there's nothing to play, nor backward at its
            // start: asked to, it's paused again at once, as Apple's is.
            var refused = false
            let atItsStart = player.rate < 0 && player.state != .ended && player.currentTime <= .zero
            // The item's own times for playing to end at, within it.
            let whole = player.duration
            var forwardEnd = item.forwardPlaybackEndTime
            if !forwardEnd.isNumeric || (whole.isNumeric && forwardEnd >= whole) { forwardEnd = .invalid }
            var reverseEnd = item.reversePlaybackEndTime
            if !reverseEnd.isNumeric || reverseEnd <= .zero { reverseEnd = .invalid }
            let endTime = player.rate < 0 ? reverseEnd : forwardEnd
            let atAnEndTime = endTime.isNumeric && player.currentTime == endTime
            if !standby, wants, !isPlaying, pastEnd == nil, !player.hasMoreToPlay || atItsStart || atAnEndTime {
                condition.lock()
                wantsPlay = false
                condition.unlock()
                wants = false
                refused = true
            }
            if standby, wants, !lane.isLive, !lane.goLive() {
                // A stream of its own: it starts when its turn comes.
                staysHeld = true
                wants = false
            }
            // Told to play from past an end time, it ends where it is.
            var endsAtOnce = false
            if !standby, wants, !isPlaying, pastEnd == nil, endTime.isNumeric {
                let time = player.currentTime
                endsAtOnce = player.rate < 0 ? time < endTime : time > endTime
            }
            let changed = wants != isPlaying
            if changed {
                // Past its end only its time runs, or stops.
                if pastEnd == nil, !endsAtOnce { wants ? player.play() : player.pause() }
                isPlaying = wants
            }
            do {
                try player.update()
            } catch {
                pending.last?.handler?(false)
                fail(error)
                NotificationCenter.default.post(name: AVPlayerItem.failedToPlayToEndTimeNotification, object: item)
                break
            }
            if !standby, !hidden, let picture = player.picture?.image as? PixelBuffer, picture !== shown {
                if publish(picture, with: converter) {
                    shown = picture
                } else {
                    mustCopy = exports
                }
            }
            // Played to an end time of the item's: it stops there, when it
            // played across it, and where it is, when it started past it.
            var reachedEndTime = endsAtOnce
            if !standby, isPlaying, pastEnd == nil, player.state == .playing, endTime.isNumeric {
                let backward = player.rate < 0
                let time = player.currentTime
                if backward ? time <= endTime : time >= endTime {
                    reachedEndTime = true
                    player.pause()
                    if backward ? lastTime > endTime : lastTime < endTime {
                        player.seek(to: endTime)
                        _ = try? player.update()
                    }
                }
            }
            // Its sound may end just past how long the file says it lasts:
            // its time doesn't, until it's left to run on past its end.
            var now = pastEnd?.time ?? (player.duration.isNumeric ? min(player.currentTime, player.duration) : player.currentTime)
            let isHardwareDecoded = player.isHardwareAccelerated
            item.update { state in
                state.currentTime = now
                state.isHardwareDecoded = isHardwareDecoded
            }
            if jumped { NotificationCenter.default.post(name: AVPlayerItem.timeJumpedNotification, object: item) }
            pending.last?.handler?(true)

            let ended = !standby && isPlaying && pastEnd == nil && (player.state == .ended || reachedEndTime)
            lastTime = now
            let backward = player.rate < 0
            if ended, !backward, !reachedEndTime, player.duration.isNumeric, now != player.duration {
                // At its end, its time is how long it lasts, as Apple's is,
                // where its pictures end a little before.
                now = player.duration
                item.update { $0.currentTime = now }
            }
            let atEnd: AtEnd? = ended ? owner?.sessionEnded(self, backward: backward) ?? .pauses : nil
            if atEnd == .advanced {
                // The player went on to its next item: this one is done.
                NotificationCenter.default.post(name: AVPlayerItem.didPlayToEndTimeNotification, object: item)
                break
            }
            if ended { lane.dropWhatFollows() }
            if atEnd == .stays {
                pastEnd = (now, Date(), backward)
            } else if ended {
                isPlaying = false
                condition.lock()
                wantsPlay = false
                condition.unlock()
            }
            if !standby {
                let paused = atEnd == .pauses
                owner?.sessionMoved(self, to: now, isJump: changed || paused || promoted || refused || !pending.isEmpty)
            }
            if !standby, isPlaying, pastEnd == nil, !backward {
                // Near its end, the next item is opened; once the last of
                // its sound is queued, the next item's may follow.
                let last = player.soundRunsToItsEnd
                let end = forwardEnd.isNumeric ? forwardEnd : player.duration
                let left = end.isNumeric ? (end - now).seconds : .infinity
                if last || left <= PlaybackSession.lead * player.rate { owner?.sessionNearsEnd(self) }
                if last { owner?.sessionGaveItsSound(self) }
            }
            if ended {
                if atEnd == .pauses { NotificationCenter.default.post(name: AVPlayerItem.timeJumpedNotification, object: item) }
                NotificationCenter.default.post(name: AVPlayerItem.didPlayToEndTimeNotification, object: item)
            }
            isSettled = true
        }
        player.pause()
    }

    /// Whether the picture was published: not when it's in the GPU's
    /// buffers and the surface doesn't take them, or it can't be converted.
    private func publish(_ picture: PixelBuffer, with converter: PixelConverter?) -> Bool {
        guard picture.isInMemory else {
            guard let frame = ExternalSurface.PlanarFrame(picture) else { return false }
            return surface.publish(frame: frame)
        }
        guard let converter, let converted = try? converter.convert(picture) else { return false }
        converted.withPlane(0) { pixels in
            surface.publish(
                pixels: pixels,
                width: converted.width,
                height: converted.height,
                bytesPerRow: converted.planes[0].bytesPerRow,
                format: .bgra,
                rowOrder: .topFirst,
                isOpaque: true
            )
        }
        return true
    }

    /// The item can't be played, or can't go on.
    private func fail(_ error: Error) {
        item.update { state in
            state.status = .failed
            state.error = error
        }
        condition.lock()
        isCancelled = true
        waitsAfterFailure = wantsPlay
        wantsPlay = false
        let pending = seeks
        seeks = []
        condition.unlock()
        pending.forEach { $0.handler?(false) }
        // A queue goes on to its next item.
        if owner?.sessionFailed(self) != true { owner?.sessionChanged(self) }
    }
}
