import AVFoundation
import Foundation
import Testing
#if canImport(QuartzCore)
import QuartzCore
#endif

/// How an item steps, by Apple's own AVFoundation on its platforms and by
/// this package's on Linux.
///
/// Apple's steps by pictures only while something shows them, a layer or
/// a video output, and otherwise a quarter of a second a step, as it does
/// sound alone. This package's player always has a surface its pictures go
/// to, so here Apple's is given a layer.
@MainActor @Suite(.serialized) struct StepConformanceTests {

    private func time(_ seconds: Double) -> CMTime {
        CMTime(seconds: seconds, preferredTimescale: 600)
    }

    /// Something to show the player's pictures, kept while it plays.
    private func screen(for player: AVPlayer) -> AnyObject? {
        #if canImport(QuartzCore)
        let layer = AVPlayerLayer(player: player)
        layer.frame = CGRect(x: 0, y: 0, width: 64, height: 32)
        return layer
        #else
        return nil
        #endif
    }

    /// Whether the player comes to be at `seconds`.
    private func arrives(_ player: AVPlayer, at seconds: Double) async -> Bool {
        let arrived = await eventually(within: 3) { abs(player.currentTime().seconds - seconds) < 0.002 }
        if !arrived { Issue.record("At \(player.currentTime().seconds), not \(seconds)") }
        return arrived
    }

    /// Steps, and lets a step that should move nothing have the time to.
    private func stepsNowhere(_ item: AVPlayerItem, _ player: AVPlayer, by count: Int) async -> Bool {
        let before = player.currentTime()
        item.step(byCount: count)
        await wait(0.3)
        return player.currentTime() == before
    }

    @Test(arguments: [false, true]) func itStepsByPictures(sound: Bool) async throws {
        let movie = try await ConformanceMovie(sound: sound)
        let item = AVPlayerItem(url: movie.url)
        #expect(!item.canStepForward)
        #expect(!item.canStepBackward)
        // With no player, a step does nothing.
        item.step(byCount: 3)
        let player = AVPlayer(playerItem: item)
        player.isMuted = true
        let screen = screen(for: player)
        defer { _ = screen }
        #expect(await eventually { item.status == .readyToPlay })
        #expect(item.canStepForward)
        #expect(item.canStepBackward)
        await wait(0.3)
        #expect(player.currentTime() == .zero)

        // No further back than its start.
        #expect(await stepsNowhere(item, player, by: -1))
        #expect(await stepsNowhere(item, player, by: 0))

        // From within a picture: to where the next starts, or the one
        // before.
        #expect(await player.seek(to: time(0.51), toleranceBefore: .zero, toleranceAfter: .zero))
        item.step(byCount: 1)
        #expect(await arrives(player, at: 16.0 / 30))
        item.step(byCount: -1)
        #expect(await arrives(player, at: 15.0 / 30))
        item.step(byCount: -1)
        #expect(await arrives(player, at: 14.0 / 30))
        #expect(await player.seek(to: time(0.51), toleranceBefore: .zero, toleranceAfter: .zero))
        item.step(byCount: -1)
        #expect(await arrives(player, at: 14.0 / 30))
        item.step(byCount: 3)
        #expect(await arrives(player, at: 17.0 / 30))

        // One after another, each from where the last one led.
        item.step(byCount: 1)
        item.step(byCount: 1)
        item.step(byCount: -3)
        #expect(await arrives(player, at: 16.0 / 30))

        // No further than its start, or its end, which is after its last
        // picture.
        item.step(byCount: -100)
        #expect(await arrives(player, at: 0))
        item.step(byCount: 100)
        #expect(await arrives(player, at: item.duration.seconds))
        #expect(await stepsNowhere(item, player, by: 1))
        #expect(player.currentTime() == item.duration)
        item.step(byCount: -1)
        #expect(await arrives(player, at: 29.0 / 30))
        item.step(byCount: -1)
        #expect(await arrives(player, at: 28.0 / 30))
        #expect(player.rate == 0)

        // Playing, a step pauses, at a picture's start.
        #expect(await player.seek(to: time(0.2), toleranceBefore: .zero, toleranceAfter: .zero))
        player.play()
        #expect(await eventually(within: 3) { player.currentTime().seconds > 0.25 })
        let playing = player.currentTime().seconds
        item.step(byCount: 1)
        #expect(player.rate == 0)
        await wait(0.4)
        #expect(player.timeControlStatus == .paused)
        let stepped = player.currentTime().seconds
        #expect(stepped > playing && stepped < playing + 0.15, "\(playing) to \(stepped)")
        #expect(abs(stepped * 30 - (stepped * 30).rounded()) < 0.05, "\(stepped)")

        // And playing backward.
        player.rate = -1
        #expect(await eventually(within: 3) { player.currentTime().seconds < stepped - 0.05 })
        let backward = player.currentTime().seconds
        item.step(byCount: -1)
        #expect(player.rate == 0)
        await wait(0.4)
        let back = player.currentTime().seconds
        #expect(back < backward && back > backward - 0.15, "\(backward) to \(back)")
        #expect(abs(back * 30 - (back * 30).rounded()) < 0.05, "\(back)")

        // A step of none pauses too.
        player.play()
        #expect(await eventually(within: 3) { player.currentTime().seconds > back + 0.05 })
        item.step(byCount: 0)
        #expect(player.rate == 0)
        // Its time settles a moment after.
        await wait(0.2)
        let paused = player.currentTime()
        await wait(0.3)
        #expect(player.currentTime() == paused)
    }

    @Test func soundAloneStepsAQuarterOfASecond() async throws {
        let movie = try await ConformanceMovie(video: false, sound: true)
        let item = AVPlayerItem(url: movie.url)
        let player = AVPlayer(playerItem: item)
        player.isMuted = true
        #expect(await eventually { item.status == .readyToPlay })
        #expect(item.canStepForward)
        #expect(item.canStepBackward)
        await wait(0.3)

        #expect(await stepsNowhere(item, player, by: -1))
        item.step(byCount: 1)
        #expect(await arrives(player, at: 0.25))
        item.step(byCount: 2)
        #expect(await arrives(player, at: 0.75))
        item.step(byCount: -1)
        #expect(await arrives(player, at: 0.5))
        // From wherever it is.
        #expect(await player.seek(to: CMTime(value: 1, timescale: 60), toleranceBefore: .zero, toleranceAfter: .zero))
        item.step(byCount: 1)
        #expect(await arrives(player, at: 0.25 + 1.0 / 60))
        item.step(byCount: 5)
        #expect(await arrives(player, at: item.duration.seconds))
        #expect(await stepsNowhere(item, player, by: 1))
        item.step(byCount: -100)
        #expect(await arrives(player, at: 0))
    }
}
