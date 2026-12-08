import CacaoRender
import CoreMedia
import Foundation
import MediaCore
import MediaPlayback
import MediaSDL
import PixelBuffers
import VideoCodec

/// One item playing in a player: a thread that opens the item, decodes it,
/// keeps its pictures in step with its sound, and publishes each picture
/// to the player's surface: in the GPU's own buffers when it was decoded
/// there and the compositor shows them, and converted to BGRA when not.
///
/// The player tells it what to do from any thread; everything of
/// PureSwift/Media's is made and used on the session's thread only.
internal final class PlaybackSession: @unchecked Sendable {

    typealias SeekHandler = @Sendable (Bool) -> Void

    let item: AVPlayerItem

    private let surface: ExternalSurface

    /// The player, told what happens.
    private weak var owner: AVPlayer?

    private let condition = NSCondition()

    // Guarded by the condition.
    private var isCancelled = false
    private var wantsPlay: Bool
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

    /// Makes what the sound goes to, in place of SDL's device, or nothing
    /// for none.
    typealias OutputMaker = @Sendable () -> (any AudioOutput)?

    private let makeOutput: OutputMaker?

    init(
        item: AVPlayerItem, surface: ExternalSurface, owner: AVPlayer, wantsPlay: Bool,
        rate: Double = 1, volume: Double = 1, isMuted: Bool = false, makeOutput: OutputMaker? = nil
    ) {
        self.volume = volume
        self.isMuted = isMuted
        self.makeOutput = makeOutput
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

    func setPlaying(_ playing: Bool) {
        condition.lock()
        if !isCancelled {
            wantsPlay = playing
            condition.signal()
        }
        condition.unlock()
    }

    /// Plays at `rate` times the item's own rate, from where it is.
    func setRate(_ rate: Double) {
        condition.lock()
        self.rate = rate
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

    /// Stops the thread, and the sound with it.
    func cancel() {
        condition.lock()
        isCancelled = true
        condition.signal()
        condition.unlock()
    }

    // MARK: The thread's

    /// A player for the media, with sound through SDL where there's a
    /// device for it, and silent where there isn't.
    private func open(_ url: URL, exportsDMABuffers: Bool) throws -> Player {
        let location = url.isFileURL ? url.path : url.absoluteString
        var decoder = PlaybackSession.videoDecoder
        decoder.exportsDMABuffers = exportsDMABuffers && decoder.hardware != .none
        let options = Player.Options(videoDecoder: decoder)
        let output: (any AudioOutput)? = if let makeOutput { makeOutput() } else { try? SDLAudioOutput() }
        if let output, let player = try? Player(url: location, audioOutput: output, options: options) {
            return player
        }
        return try Player(url: location, options: options)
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
        item.update { state in
            state.status = .readyToPlay
            state.duration = player.duration.isNumeric ? player.duration : .indefinite
            state.presentationSize = size
        }
        owner?.sessionChanged(self)

        var shown: PixelBuffer?
        var isPlaying = false
        // The first pass shows the first picture, paused.
        var isSettled = false
        // A picture in the GPU's buffers couldn't be published.
        var mustCopy = false
        while true {
            // A picture in the GPU's buffers that the compositor hasn't
            // taken yet may still be refused: looked at again shortly.
            let awaitsImport = exports && surface.hasNewFrame
            condition.lock()
            while !isCancelled, seeks.isEmpty, !wantsPlay, !isPlaying, isSettled, !soundChanged {
                guard awaitsImport else {
                    condition.wait()
                    continue
                }
                _ = condition.wait(until: Date(timeIntervalSinceNow: PlaybackSession.importTick))
                break
            }
            if !isCancelled, seeks.isEmpty, wantsPlay, isPlaying {
                _ = condition.wait(until: Date(timeIntervalSinceNow: PlaybackSession.tick))
            }
            let cancelled = isCancelled
            let pending = seeks
            seeks = []
            let wants = wantsPlay
            let rate = rate
            let volume = volume
            let isMuted = isMuted
            soundChanged = false
            condition.unlock()
            guard !cancelled else {
                pending.forEach { $0.handler?(false) }
                break
            }

            if exports, !surface.acceptsPlanarFrames || mustCopy {
                // The compositor can't show the GPU's buffers: the item is
                // opened again where it is, its pictures copied into memory.
                let time = player.currentTime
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

            // The rate asked for, also of a player just opened again; where
            // the sound can't be played at it, the rate stays as it was.
            if player.rate != rate { try? player.setRate(rate) }
            if player.volume != volume { player.volume = volume }
            if player.isMuted != isMuted { player.isMuted = isMuted }

            // Only the last of several seeks is made.
            pending.dropLast().forEach { $0.handler?(false) }
            if let seek = pending.last {
                player.seek(to: seek.time, toleranceBefore: seek.toleranceBefore)
            }
            let changed = wants != isPlaying
            if changed {
                wants ? player.play() : player.pause()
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
            if let picture = player.picture?.image as? PixelBuffer, picture !== shown {
                if publish(picture, with: converter) {
                    shown = picture
                } else {
                    mustCopy = exports
                }
            }
            let now = player.currentTime
            let isHardwareDecoded = player.isHardwareAccelerated
            item.update { state in
                state.currentTime = now
                state.isHardwareDecoded = isHardwareDecoded
            }
            pending.last?.handler?(true)

            let ended = isPlaying && player.state == .ended
            if ended, owner?.sessionEnded(self) == true {
                // The player went on to its next item: this one is done.
                NotificationCenter.default.post(name: AVPlayerItem.didPlayToEndTimeNotification, object: item)
                break
            }
            if ended {
                isPlaying = false
                condition.lock()
                wantsPlay = false
                condition.unlock()
            }
            owner?.sessionMoved(self, to: now, isJump: changed || ended || !pending.isEmpty)
            if ended {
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
        wantsPlay = false
        let pending = seeks
        seeks = []
        condition.unlock()
        pending.forEach { $0.handler?(false) }
        owner?.sessionChanged(self)
    }
}
