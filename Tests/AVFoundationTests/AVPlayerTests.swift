import AVFoundation
import CacaoRender
import Foundation
import MediaCore
import PixelBuffers
import Testing
import VideoCodec

/// Plays a second of gray pictures, each lighter than the last, and reads
/// what the player publishes to its surface.
@Suite(.serialized) struct AVPlayerTests {

    /// The gray of the frame on the player's surface, from its middle
    /// pixel, and the frame's size.
    private func shown(_ player: AVPlayer) -> (gray: Int, width: Int, height: Int)? {
        guard let frame = player.surface.takeFrame(), frame.width > 1 else { return nil }
        let offset = frame.height / 2 * frame.bytesPerRow + frame.width / 2 * 4
        #expect(frame.format == .bgra)
        #expect(frame.rowOrder == .topFirst)
        #expect(frame.isOpaque)
        return (Int(frame.pixels[frame.pixels.startIndex + offset + 1]), frame.width, frame.height)
    }

    private func near(_ value: Int?, _ expected: Int, within tolerance: Int = 8) -> Bool {
        value.map { abs($0 - expected) <= tolerance } ?? false
    }

    @Test func anItemIsOpenedAndItsFirstPictureShown() async throws {
        let movie = try Movie()
        let item = AVPlayerItem(url: movie.url)
        #expect(item.status == .unknown)
        #expect(item.duration.isIndefinite)
        #expect((item.asset as? AVURLAsset)?.url == movie.url)

        let player = AVPlayer(playerItem: item)
        #expect(player.currentItem === item)
        #expect(await eventually { item.status == .readyToPlay && player.surface.hasNewFrame })
        #expect(abs(item.duration.seconds - 1) < 0.05)
        #expect(item.presentationSize == CGSize(width: 64, height: 32))
        #expect(item.error == nil)
        #expect(player.status == .readyToPlay)
        #expect(player.timeControlStatus == .paused)
        #expect(player.rate == 0)
        #expect(player.currentTime() == .zero)

        let frame = shown(player)
        #expect(frame?.width == 64)
        #expect(frame?.height == 32)
        #expect(near(frame?.gray, Movie.gray(ofFrame: 0)))
    }

    @Test func itPlaysToTheEndAndTellsItsObservers() async throws {
        let movie = try Movie()
        let player = AVPlayer(url: movie.url)
        let item = try #require(player.currentItem)

        let ended = Shared(0)
        let observer = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: nil
        ) { _ in ended.update { $0 += 1 } }
        defer { NotificationCenter.default.removeObserver(observer) }
        let times = Shared([Double]())
        let queue = DispatchQueue(label: "AVPlayerTests")
        let token = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 10), queue: queue) { time in
            times.update { $0.append(time.seconds) }
        }

        player.play()
        #expect(player.rate == 1)
        #expect(player.timeControlStatus != .paused)
        #expect(await eventually { item.status == .readyToPlay })
        #expect(player.timeControlStatus == .playing || ended.value == 1)
        #expect(await eventually { ended.value == 1 })

        #expect(player.rate == 0)
        #expect(player.timeControlStatus == .paused)
        #expect(abs(player.currentTime().seconds - 1) < 0.1)
        #expect(near(shown(player)?.gray, Movie.gray(ofFrame: 29)))
        // A tenth of a second apart, and at the start and the end.
        queue.sync {}
        let told = times.value
        #expect(told.count >= 8 && told.count <= 16, "\(told)")
        #expect(told == told.sorted())
        #expect(told.first.map { $0 < 0.1 } ?? false)
        #expect(told.last.map { $0 > 0.9 } ?? false)

        // Nothing more once it's removed.
        player.removeTimeObserver(token)
        #expect(await player.seek(to: CMTime(value: 1, timescale: 2)))
        queue.sync {}
        #expect(times.value.count == told.count)
        #expect(ended.value == 1)
    }

    @Test func itSeeksWhilePaused() async throws {
        let movie = try Movie()
        let player = AVPlayer(url: movie.url)
        // Before the item is ready, too.
        #expect(await player.seek(to: CMTime(value: 15, timescale: 30)))
        #expect(abs(player.currentTime().seconds - 0.5) < 0.01)
        #expect(player.timeControlStatus == .paused)
        #expect(near(shown(player)?.gray, Movie.gray(ofFrame: 15)))

        #expect(await player.seek(to: CMTime(value: 5, timescale: 30), toleranceBefore: .zero, toleranceAfter: .zero))
        #expect(near(shown(player)?.gray, Movie.gray(ofFrame: 5)))
        #expect(await !player.seek(to: .invalid))
    }

    @Test func itPlaysOnFromASeekAndPauses() async throws {
        let movie = try Movie()
        let player = AVPlayer(url: movie.url)
        #expect(await player.seek(to: CMTime(value: 1, timescale: 2)))
        player.play()
        #expect(await eventually { player.currentTime().seconds > 0.6 })
        player.pause()
        #expect(player.rate == 0)
        #expect(player.timeControlStatus == .paused)
        // A seek is made in turn, so the pause before it has been by now.
        #expect(await player.seek(to: player.currentTime()))
        let paused = player.currentTime()
        try await Task.sleep(nanoseconds: 100_000_000)
        #expect(player.currentTime() == paused)
        #expect(paused.seconds < 1)
    }

    @Test func itSeeksToAKeyframeWithinATolerance() async throws {
        let movie = try Movie(onlyTheMiddleChanges: true)
        let player = AVPlayer(url: movie.url)
        let item = try #require(player.currentItem)
        #expect(await eventually { item.status == .readyToPlay && player.surface.hasNewFrame })
        // Frame 22 decodes from the keyframe at 20: shown, when that's
        // near enough.
        let time = CMTime(value: 22, timescale: 30)
        #expect(await player.seek(to: time, toleranceBefore: CMTime(value: 1, timescale: 5), toleranceAfter: .zero))
        #expect(abs(player.currentTime().seconds - 20.0 / 30) < 0.01)
        #expect(near(shown(player)?.gray, Movie.gray(ofFrame: 20)))
        // And frame 22 itself, when it isn't.
        #expect(await player.seek(to: time, toleranceBefore: CMTime(value: 1, timescale: 100), toleranceAfter: .zero))
        #expect(abs(player.currentTime().seconds - 22.0 / 30) < 0.01)
        #expect(near(shown(player)?.gray, Movie.gray(ofFrame: 22)))
        // Any keyframe before will do.
        #expect(await player.seek(to: CMTime(value: 14, timescale: 30), toleranceBefore: .positiveInfinity, toleranceAfter: .positiveInfinity))
        #expect(near(shown(player)?.gray, Movie.gray(ofFrame: 10)))
    }

    /// How much of the item plays in a second, measured over `span` of it.
    private func speed(of player: AVPlayer, from start: Double, over span: Double) async -> Double? {
        guard await eventually({ player.currentTime().seconds >= start }) else { return nil }
        let (began, from) = (Date(), player.currentTime().seconds)
        guard await eventually({ player.currentTime().seconds >= start + span }) else { return nil }
        let (elapsed, to) = (Date().timeIntervalSince(began), player.currentTime().seconds)
        return elapsed > 0 ? (to - from) / elapsed : nil
    }

    @Test func itPlaysAtARate() async throws {
        let movie = try Movie()
        let player = AVPlayer(url: movie.url)
        #expect(player.defaultRate == 1)
        #expect(player.rate == 0)

        // Half as fast as the clock.
        player.rate = 0.5
        #expect(player.rate == 0.5)
        #expect(player.timeControlStatus != .paused)
        let slow = try #require(await speed(of: player, from: 0.1, over: 0.2))
        #expect(slow > 0.3 && slow < 0.75, "\(slow) of its own rate")

        // Twice as fast, from there, without a pause.
        player.playImmediately(atRate: 2)
        #expect(player.rate == 2)
        let fast = try #require(await speed(of: player, from: 0.4, over: 0.4))
        #expect(fast > 1.4 && fast < 2.8, "\(fast) of its own rate")

        // Paused, it has no rate; played, the rate `play` plays at.
        player.pause()
        #expect(player.rate == 0)
        player.defaultRate = 0.25
        player.play()
        #expect(player.rate == 0.25)
        player.rate = 0
        #expect(player.rate == 0)
        #expect(player.timeControlStatus == .paused)

        // It says the rate it was given, as Apple's, also one it plays
        // only the nearest to.
        player.rate = 64
        #expect(player.rate == 64)
        player.defaultRate = 0.01
        #expect(player.defaultRate == 0.01)
        player.pause()
        // A default of none plays nothing.
        player.defaultRate = 0
        player.play()
        #expect(player.rate == 0)
    }

    /// H.264 at a size a GPU decodes. With `MEDIA_TEST_VAAPI=1` it must be
    /// decoded on one, and published in the GPU's own buffers; without, in
    /// software where there's none.
    @Test func picturesDecodedOnTheGPUAreShown() async throws {
        let movie: Movie
        do {
            movie = try Movie(codec: .h264, width: 320, height: 240)
        } catch VideoCodecError.unsupportedCodec {
            return
        }
        let item = AVPlayerItem(url: movie.url)
        let player = AVPlayer(playerItem: item)
        #expect(await eventually { item.status == .readyToPlay && player.surface.hasNewFrame })
        #expect(item.presentationSize == CGSize(width: 320, height: 240))
        let requiresHardware = ProcessInfo.processInfo.environment["MEDIA_TEST_VAAPI"] == "1"
        if requiresHardware {
            #expect(item.isHardwareDecoded)
            #expect(player.surface.usesPlanarFrames)
        }
        if let planar = player.surface.takePlanarFrame()?.frame {
            // In the GPU's buffers, as NV12: nothing was copied.
            #expect(item.isHardwareDecoded)
            #expect(planar.width == 320)
            #expect(planar.height == 240)
            #expect(planar.fourCC == ExternalSurface.PlanarFrame.nv12)
            #expect(planar.planes.count == 2)
            #expect(planar.planes.allSatisfy { $0.fileDescriptor >= 0 && $0.stride >= 320 })
            #expect(player.surface.takeFrame() == nil)
            // A compositor that can't show them says so, and the player
            // publishes pixels in their place, from where it was.
            player.surface.failPlanarFrames()
            #expect(await eventually { (player.surface.takeFrame()?.width ?? 0) > 1 })
            #expect(!player.surface.usesPlanarFrames)
            #expect(item.error == nil)
            #expect(player.currentTime() == .zero)
        }
        let first = shown(player)
        #expect(first?.width == 320)
        #expect(first?.height == 240)
        #expect(near(first?.gray, Movie.gray(ofFrame: 0)))

        // And after a seek, which starts the decoder again.
        #expect(await player.seek(to: CMTime(value: 20, timescale: 30)))
        #expect(await eventually { player.surface.hasNewFrame })
        #expect(near(shown(player)?.gray, Movie.gray(ofFrame: 20)))
        #expect(item.error == nil)
    }

    /// A picture in dma-bufs as the frame a surface shows without copying,
    /// which keeps the picture until it's released.
    @Test func aPictureInGPUBuffersIsAPlanarFrame() throws {
        // Pipes stand in for the dma-bufs: descriptors the picture closes.
        var luma: [Int32] = [0, 0], chroma: [Int32] = [0, 0]
        #expect(pipe(&luma) == 0)
        #expect(pipe(&chroma) == 0)
        defer { for descriptor in [luma[1], chroma[1]] { close(descriptor) } }
        let released = Shared(0)
        let frame: ExternalSurface.PlanarFrame
        do {
            let picture = PixelBuffer(
                width: 1280, height: 720, format: .nv12,
                color: ColorInfo(matrix: .unspecified, range: .full),
                dmaBuffer: DMABuffer(planes: [
                    .init(fileDescriptor: luma[0], bytesPerRow: 1280),
                    .init(fileDescriptor: chroma[0], offset: 4096, bytesPerRow: 1280),
                ], modifier: 0x0100_0000_0000_0002, identifier: 42),
                release: { released.update { $0 += 1 } }
            )
            frame = try #require(ExternalSurface.PlanarFrame(picture))
        }
        #expect(frame.fourCC == ExternalSurface.PlanarFrame.nv12)
        #expect(frame.width == 1280)
        #expect(frame.height == 720)
        #expect(frame.modifier == 0x0100_0000_0000_0002)
        #expect(frame.planes == [
            .init(fileDescriptor: luma[0], stride: 1280),
            .init(fileDescriptor: chroma[0], offset: 4096, stride: 1280),
        ])
        // It doesn't say its matrix: BT.709, at this size.
        #expect(frame.matrix == .bt709)
        #expect(frame.isFullRange)
        #expect(frame.isOpaque)
        #expect(frame.rowOrder == .topFirst)
        // Which buffers it's in, so they're imported once.
        #expect(frame.identifier == 42)

        // The frame keeps the picture, and its buffers, until released.
        #expect(released.value == 0)
        #expect(fcntl(luma[0], F_GETFD) != -1)
        frame.release()
        #expect(released.value == 1)
        #expect(fcntl(luma[0], F_GETFD) == -1)

        // A picture in memory isn't one.
        #expect(ExternalSurface.PlanarFrame(PixelBuffer(width: 64, height: 32, format: .nv12)) == nil)
    }

    /// What a stream gives, up to `limit` values, or until it ends.
    private func values<Value: Sendable>(
        of stream: AsyncStream<Value>, upTo limit: Int = .max
    ) async -> [Value] {
        var values: [Value] = []
        for await value in stream {
            values.append(value)
            if values.count >= limit { break }
        }
        return values
    }

    @Test func itsUpdatesTellWhatItDoes() async throws {
        let movie = try Movie()
        let item = AVPlayerItem(url: movie.url)
        let itemStatuses = item.statusUpdates
        let rateChanges = Shared(0)
        let statuses: AsyncStream<AVPlayer.TimeControlStatus>
        let rates: AsyncStream<Float>
        let items: AsyncStream<AVPlayerItem?>
        do {
            let player = AVPlayer()
            statuses = player.timeControlStatusUpdates
            rates = player.rateUpdates
            items = player.currentItemUpdates
            let observer = NotificationCenter.default.addObserver(
                forName: AVPlayer.rateDidChangeNotification, object: player, queue: nil
            ) { _ in rateChanges.update { $0 += 1 } }
            defer { NotificationCenter.default.removeObserver(observer) }

            player.replaceCurrentItem(with: item)
            player.playImmediately(atRate: 2)
            #expect(await eventually { player.rate == 0 && item.currentTime().seconds > 0.9 })
            // Told from the player's thread, maybe just after its rate reads 0.
            #expect(await eventually { rateChanges.value == 2 })
            player.replaceCurrentItem(with: nil)
        }
        // The player is gone, and its streams end: each gave what was,
        // then every change, and nothing twice over.
        #expect(await values(of: rates) == [0, 2, 0])
        #expect(await values(of: items) == [nil, item, nil])
        let told = await values(of: statuses)
        #expect(told.first == .paused)
        #expect(told.last == .paused)
        #expect(told.contains(.playing))
        #expect(!zip(told, told.dropFirst()).contains { $0 == $1 })
        #expect(rateChanges.value == 2)

        // The item is still here, and its stream open.
        #expect(await values(of: itemStatuses, upTo: 2) == [.unknown, .readyToPlay])
        #expect(await values(of: item.statusUpdates, upTo: 1) == [.readyToPlay])
    }

    @Test func itsSoundIsAsLoudAsToldAndAtItsRate() async throws {
        let movie = try Movie(sound: true)
        let output = HeardOutput()
        let item = AVPlayerItem(url: movie.url)
        let player = AVPlayer(playerItem: item, audioOutput: { output })
        #expect(player.volume == 1)
        #expect(!player.isMuted)
        #expect(await eventually { item.status == .readyToPlay })

        // Paused, the output is told all the same.
        player.volume = 0.5
        #expect(await eventually { output.gain == 0.5 })
        player.isMuted = true
        #expect(await eventually { output.gain == 0 })
        #expect(player.volume == 0.5)
        player.isMuted = false
        #expect(await eventually { output.gain == 0.5 })
        // It says the volume it was given, as Apple's, and is no louder
        // than the item.
        player.volume = 3
        #expect(player.volume == 3)
        #expect(await eventually { output.gain == 1 })
        player.volume = -1
        #expect(player.volume == -1)
        #expect(await eventually { output.gain == 0 })
        player.volume = 0.25

        // Twice as fast, the second of sound lasts half of one, and the
        // tone is what the movie has: the volume is the output's to apply.
        let start = Date()
        player.playImmediately(atRate: 2)
        #expect(await eventually { player.rate == 0 && item.currentTime().seconds > 0.9 })
        // No sooner than the output plays it.
        #expect(Date().timeIntervalSince(start) > 0.4)
        #expect(output.seconds > 0.4 && output.seconds < 0.65)
        #expect(output.peak > 0.2 && output.peak < 0.5)
        #expect(output.gain == 0.25)

        // The next item is as loud.
        let next = HeardOutput()
        let other = AVPlayer(playerItem: nil, audioOutput: { next })
        other.volume = 0.75
        other.isMuted = true
        other.replaceCurrentItem(with: AVPlayerItem(url: movie.url))
        #expect(await eventually { other.currentItem?.status == .readyToPlay })
        other.isMuted = false
        #expect(await eventually { next.gain == 0.75 })
    }

    @Test func anItemThatCannotBeOpenedFails() async throws {
        let item = AVPlayerItem(url: URL(fileURLWithPath: "/nonexistent/movie.mkv"))
        let statuses = item.statusUpdates
        // Asked to play before it has the item, so before it fails.
        let player = AVPlayer()
        player.play()
        player.replaceCurrentItem(with: item)
        #expect(await eventually { item.status == .failed })
        #expect(item.error != nil)
        // As Apple's: no longer asked to play, and waiting all the same,
        // until it's paused.
        #expect(await eventually { player.rate == 0 })
        #expect(player.timeControlStatus == .waitingToPlayAtSpecifiedRate)
        #expect(await !player.seek(to: .zero))
        #expect(!player.surface.hasNewFrame)
        #expect(await values(of: statuses, upTo: 2) == [.unknown, .failed])
        player.pause()
        #expect(player.timeControlStatus == .paused)

        // Asked to play once it has failed, it says it is, and waits.
        player.play()
        #expect(player.rate == 1)
        #expect(player.timeControlStatus == .waitingToPlayAtSpecifiedRate)
        try? await Task.sleep(nanoseconds: 50_000_000)
        #expect(player.rate == 1)
        // And plays what's put in its place.
        let movie = try Movie()
        let good = AVPlayerItem(url: movie.url)
        player.replaceCurrentItem(with: good)
        #expect(await eventually { player.timeControlStatus == .playing })
        #expect(await eventually { player.rate == 0 && good.currentTime().seconds > 0.9 })

        // One that fails while asked to play leaves what replaces it
        // paused.
        let other = AVPlayer()
        other.play()
        other.replaceCurrentItem(with: AVPlayerItem(url: URL(fileURLWithPath: "/nonexistent/movie.mkv")))
        #expect(await eventually { other.currentItem?.status == .failed && other.rate == 0 })
        let next = AVPlayerItem(url: movie.url)
        other.replaceCurrentItem(with: next)
        #expect(other.timeControlStatus == .paused)
        #expect(await eventually { next.status == .readyToPlay })
        #expect(other.rate == 0)
    }

    @Test func playAtAnItemsEndPlaysNothing() async throws {
        let movie = try Movie()
        let player = AVPlayer(url: movie.url)
        let item = try #require(player.currentItem)
        let ended = Shared(0)
        let observer = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: nil
        ) { _ in ended.update { $0 += 1 } }
        defer { NotificationCenter.default.removeObserver(observer) }
        let rateChanges = Shared(0)
        let rateObserver = NotificationCenter.default.addObserver(
            forName: AVPlayer.rateDidChangeNotification, object: player, queue: nil
        ) { _ in rateChanges.update { $0 += 1 } }
        defer { NotificationCenter.default.removeObserver(rateObserver) }

        player.playImmediately(atRate: 4)
        #expect(await eventually { ended.value == 1 && player.rate == 0 })
        #expect(rateChanges.value == 2)

        // As Apple's: its rate is set, and back at once, where it was.
        player.play()
        #expect(await eventually { rateChanges.value == 4 })
        #expect(player.rate == 0)
        #expect(player.timeControlStatus == .paused)
        #expect(abs(player.currentTime().seconds - 1) < 0.1)
        #expect(ended.value == 1)

        // Moved back, it plays.
        #expect(await player.seek(to: .zero))
        #expect(player.rate == 0)
        player.playImmediately(atRate: 4)
        #expect(await eventually { ended.value == 2 && player.rate == 0 })

        // A seek and a play together, too.
        player.seek(to: CMTime(value: 1, timescale: 2)) { _ in }
        player.playImmediately(atRate: 4)
        #expect(await eventually { ended.value == 3 && player.rate == 0 })
    }

    @Test func toldToDoNothingAtItsEndItsTimeRunsOn() async throws {
        let movie = try Movie()
        let player = AVPlayer(url: movie.url)
        let item = try #require(player.currentItem)
        let ended = Shared(0)
        let observer = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: nil
        ) { _ in ended.update { $0 += 1 } }
        defer { NotificationCenter.default.removeObserver(observer) }

        // As Apple's: still playing past its end, at its rate.
        player.actionAtItemEnd = .none
        player.playImmediately(atRate: 2)
        #expect(await eventually { player.currentTime().seconds > 1.4 })
        #expect(ended.value == 1)
        #expect(player.rate == 2)
        #expect(player.timeControlStatus == .playing)
        #expect(player.currentItem === item)
        #expect(near(shown(player)?.gray, Movie.gray(ofFrame: 29)))

        // Paused, it stops where it is, and goes on from there.
        player.pause()
        #expect(player.rate == 0)
        try? await Task.sleep(nanoseconds: 50_000_000)
        let stopped = player.currentTime().seconds
        try? await Task.sleep(nanoseconds: 100_000_000)
        #expect(player.currentTime().seconds == stopped)
        #expect(stopped > 1.4)
        player.play()
        #expect(await eventually { player.currentTime().seconds > stopped + 0.2 })
        #expect(ended.value == 1)

        // Moved back into the item, it plays to its end again, and on.
        #expect(await player.seek(to: CMTime(value: 1, timescale: 2)))
        #expect(player.rate == 1)
        #expect(await eventually { ended.value == 2 })
        #expect(await eventually { player.currentTime().seconds > 1.1 })
        player.pause()
    }

    @Test func aDisabledTrackIsntShownOrHeard() async throws {
        let movie = try Movie(sound: true)
        let output = HeardOutput()
        let item = AVPlayerItem(url: movie.url)
        let player = AVPlayer(playerItem: item, audioOutput: { output })
        #expect(await eventually { item.status == .readyToPlay && player.surface.hasNewFrame })
        #expect(await eventually { output.gain == 1 })
        let pictures = try #require(item.tracks.first { $0.assetTrack?.mediaType == .video })
        let sound = try #require(item.tracks.first { $0.assetTrack?.mediaType == .audio })

        // Paused, too: a clear pixel in place of its pictures.
        pictures.isEnabled = false
        #expect(await eventually { player.surface.pixelSize == CGSize(width: 1, height: 1) })
        #expect(!player.surface.isOpaque)
        #expect(output.gain == 1)
        sound.isEnabled = false
        #expect(await eventually { output.gain == 0 })

        // And playing, none of its pictures are shown.
        player.play()
        #expect(await eventually { player.currentTime().seconds > 0.3 })
        #expect(player.surface.pixelSize == CGSize(width: 1, height: 1))
        player.pause()

        pictures.isEnabled = true
        #expect(await eventually { player.surface.pixelSize == CGSize(width: 64, height: 32) })
        sound.isEnabled = true
        #expect(await eventually { output.gain == 1 })
        // Muted, it stays so with its track enabled.
        player.isMuted = true
        #expect(await eventually { output.gain == 0 })
        sound.isEnabled = false
        sound.isEnabled = true
        try? await Task.sleep(nanoseconds: 200_000_000)
        #expect(output.gain == 0)
    }

    @Test func theSoundChosenIsHeard() async throws {
        let movie = try Movie(sound: true, louderSecondSound: true)
        let output = HeardOutput()
        let item = AVPlayerItem(url: movie.url)
        let player = AVPlayer(playerItem: item, audioOutput: { output })
        #expect(await eventually { item.status == .readyToPlay })
        let group = try #require(try await item.asset.loadMediaSelectionGroup(for: .audible))
        #expect(group.options.count == 2)
        #expect(item.currentMediaSelection.selectedMediaOption(in: group) == group.options.first)

        // What the file has play: the quieter.
        player.play()
        #expect(await eventually { player.currentTime().seconds > 0.3 })
        #expect(abs(output.peak - Float(Movie.loudness)) < 0.05, "\(output.peak)")

        // The louder, from where it was.
        let opens = output.opens
        let before = player.currentTime().seconds
        item.select(group.options[1], in: group)
        #expect(await eventually { output.peak > Float(Movie.loudness) * 1.5 })
        #expect(output.opens > opens)
        #expect(player.currentTime().seconds >= before)
        #expect(player.rate == 1)
        #expect(item.currentMediaSelection.selectedMediaOption(in: group) == group.options[1])

        // None: it plays on, by the clock, to its end.
        let given = output.seconds
        item.select(nil, in: group)
        #expect(await eventually { player.rate == 0 })
        #expect(player.currentTime() == item.duration, "\(player.currentTime().seconds) of \(item.duration.seconds)")
        #expect(output.seconds - given < 0.6, "\(output.seconds - given) seconds more given")
    }

    @Test func anItemIsReplaced() async throws {
        let movie = try Movie()
        let player = AVPlayer()
        #expect(player.currentItem == nil)
        #expect(await !player.seek(to: .zero))
        player.play()
        #expect(player.timeControlStatus == .waitingToPlayAtSpecifiedRate)
        player.pause()

        let changes = Shared(0)
        let observation = player.observeChanges { changes.update { $0 += 1 } }
        let item = AVPlayerItem(url: movie.url)
        player.replaceCurrentItem(with: item)
        #expect(player.currentItem === item)
        #expect(await eventually { item.status == .readyToPlay && player.surface.hasNewFrame })
        #expect(shown(player)?.width == 64)
        #expect(await eventually { changes.value >= 2 })

        player.replaceCurrentItem(with: nil)
        #expect(player.currentItem == nil)
        #expect(!player.currentTime().isValid)
        // A clear pixel in place of the last picture.
        #expect(player.surface.pixelSize == CGSize(width: 1, height: 1))
        #expect(!player.surface.isOpaque)
        _ = observation
    }
}
