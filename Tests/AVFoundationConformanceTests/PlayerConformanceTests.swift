import AVFoundation
import Foundation
import Testing

/// What a player does, by Apple's own AVFoundation on its platforms and by
/// this package's on Linux: the same tests, of what both declare, so that
/// one can't say what the other doesn't do.
@MainActor @Suite(.serialized) struct PlayerConformanceTests {

    /// Counts a notification about `object`, until the observer returned
    /// is removed.
    private func count(_ name: Notification.Name, of object: AnyObject, in count: Shared<Int>) -> NSObjectProtocol {
        NotificationCenter.default.addObserver(forName: name, object: object, queue: nil) { _ in
            count.update { $0 += 1 }
        }
    }

    private func time(_ seconds: Double) -> CMTime {
        CMTime(seconds: seconds, preferredTimescale: 600)
    }

    @Test func anItemIsOpened() async throws {
        let movie = try await ConformanceMovie()
        let item = AVPlayerItem(url: movie.url)
        #expect(item.status == .unknown)
        let player = AVPlayer(playerItem: item)
        #expect(player.currentItem === item)
        #expect(player.actionAtItemEnd == .pause)
        #expect(await eventually { item.status == .readyToPlay })
        #expect(abs(item.duration.seconds - 1) < 0.05)
        #expect(item.presentationSize == CGSize(width: 64, height: 32))
        #expect(item.error == nil)
        #expect(player.status == .readyToPlay)
        #expect(player.error == nil)
        #expect(player.rate == 0)
        #expect(player.defaultRate == 1)
        #expect(player.volume == 1)
        #expect(!player.isMuted)
        #expect(player.timeControlStatus == .paused)
        #expect(player.currentTime() == .zero)
        #expect(item.currentTime() == .zero)
    }

    @Test func aPlayerWithoutAnItem() async throws {
        let player = AVPlayer()
        #expect(player.currentItem == nil)
        #expect(player.rate == 0)
        #expect(player.timeControlStatus == .paused)
        #expect(!player.currentTime().isValid)
        #expect(await !player.seek(to: .zero))

        // Asked to play, it waits for something to.
        player.play()
        #expect(player.rate == 1)
        #expect(player.timeControlStatus == .waitingToPlayAtSpecifiedRate)
        let movie = try await ConformanceMovie()
        let item = AVPlayerItem(url: movie.url)
        player.replaceCurrentItem(with: item)
        #expect(player.currentItem === item)
        #expect(await eventually { player.timeControlStatus == .playing })
        #expect(await eventually { player.rate == 0 })

        player.replaceCurrentItem(with: nil)
        #expect(player.currentItem == nil)
        #expect(!player.currentTime().isValid)
    }

    @Test func itPlaysToItsEndAndPauses() async throws {
        let movie = try await ConformanceMovie()
        let player = AVPlayer(url: movie.url)
        let item = try #require(player.currentItem)
        let ended = Shared(0)
        let rateChanges = Shared(0)
        let observers = [
            count(AVPlayerItem.didPlayToEndTimeNotification, of: item, in: ended),
            count(AVPlayer.rateDidChangeNotification, of: player, in: rateChanges),
        ]
        defer { observers.forEach { NotificationCenter.default.removeObserver($0) } }

        let start = Date()
        player.play()
        #expect(player.rate == 1)
        #expect(player.timeControlStatus != .paused)
        #expect(await eventually { ended.value == 1 })
        #expect(await eventually { player.rate == 0 })
        #expect(Date().timeIntervalSince(start) > 0.9)
        #expect(player.timeControlStatus == .paused)
        #expect(player.currentItem === item)
        #expect(abs(player.currentTime().seconds - 1) < 0.05)
        #expect(await eventually { rateChanges.value == 2 })

        // At its end there's nothing to play: asked to, it's paused again.
        player.play()
        #expect(await eventually { rateChanges.value == 4 })
        #expect(player.rate == 0)
        #expect(player.timeControlStatus == .paused)
        #expect(abs(player.currentTime().seconds - 1) < 0.05)
        #expect(ended.value == 1)

        // Moved back, it plays again.
        #expect(await player.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero))
        #expect(player.currentTime() == .zero)
        #expect(player.rate == 0)
        player.play()
        #expect(await eventually { ended.value == 2 && player.rate == 0 })
    }

    @Test func itPlaysAtARate() async throws {
        let movie = try await ConformanceMovie()
        let player = AVPlayer(url: movie.url)
        let item = try #require(player.currentItem)
        #expect(await eventually { item.status == .readyToPlay })

        // Setting a rate plays, and zero pauses.
        player.rate = 0.5
        #expect(player.rate == 0.5)
        #expect(await eventually { player.timeControlStatus == .playing })
        await wait(0.4)
        player.rate = 0
        #expect(player.rate == 0)
        #expect(player.timeControlStatus == .paused)
        let slow = player.currentTime().seconds
        #expect(slow > 0.05 && slow < 0.35)

        // `play` plays at the default rate.
        player.defaultRate = 2
        #expect(player.defaultRate == 2)
        #expect(player.rate == 0)
        player.play()
        #expect(player.rate == 2)
        // Timed from when it starts to move, which may be a while after
        // it's told to.
        #expect(await eventually(within: 3) { player.currentTime().seconds > 0.05 })
        let start = Date(timeIntervalSinceNow: -player.currentTime().seconds / 2)
        #expect(await eventually { player.rate == 0 })
        let took = Date().timeIntervalSince(start)
        #expect(took > 0.25 && took < 0.8, "\(took) seconds")

        #expect(await player.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero))
        player.playImmediately(atRate: 1.5)
        #expect(player.rate == 1.5)
        player.pause()
        #expect(player.rate == 0)
        #expect(player.defaultRate == 2)
    }

    @Test func ratesFarFromItsOwn() async throws {
        let movie = try await ConformanceMovie()
        let player = AVPlayer(url: movie.url)
        let item = try #require(player.currentItem)
        #expect(await eventually { item.status == .readyToPlay })
        // It says the rate it was given, and plays at it.
        player.rate = 0.1
        #expect(player.rate == 0.1)
        await wait(0.3)
        #expect(player.currentTime().seconds < 0.1)
        player.pause()
        #expect(await player.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero))
        let start = Date()
        player.rate = 8
        #expect(player.rate == 8)
        #expect(await eventually { player.rate == 0 && player.currentTime().seconds > 0.9 })
        #expect(Date().timeIntervalSince(start) < 0.6)

        // `play` plays at the default rate, whatever it is: not at all,
        // at none.
        player.defaultRate = 16
        #expect(player.defaultRate == 16)
        player.defaultRate = 0
        #expect(player.defaultRate == 0)
        #expect(await player.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero))
        player.play()
        #expect(player.rate == 0)
        await wait(0.1)
        #expect(player.currentTime() == .zero)
        player.playImmediately(atRate: 0)
        #expect(player.rate == 0)
        #expect(player.timeControlStatus == .paused)
    }

    @Test func itPlaysBackward() async throws {
        let movie = try await ConformanceMovie()
        let player = AVPlayer(url: movie.url)
        let item = try #require(player.currentItem)
        #expect(await eventually { item.status == .readyToPlay })
        #expect(await player.seek(to: time(0.8), toleranceBefore: .zero, toleranceAfter: .zero))
        let ended = Shared(0)
        let observer = NotificationCenter.default.addObserver(
            forName: AVPlayerItem.didPlayToEndTimeNotification, object: item, queue: nil
        ) { _ in ended.update { $0 += 1 } }
        defer { NotificationCenter.default.removeObserver(observer) }
        player.rate = -1
        #expect(player.rate == -1)
        #expect(await eventually(within: 2) { player.currentTime().seconds < 0.5 })
        #expect(player.timeControlStatus == .playing)
        // To its start, where it's paused, and said to have played to
        // its end.
        #expect(await eventually(within: 2) { player.rate == 0 })
        #expect(abs(player.currentTime().seconds) < 0.05)
        #expect(await eventually { ended.value == 1 })

        // There's no further to play that way, and forward there is.
        player.rate = -4
        #expect(await eventually { player.rate == 0 })
        #expect(abs(player.currentTime().seconds) < 0.05)
        player.play()
        #expect(await eventually(within: 2) { player.currentTime().seconds > 0.3 })
        #expect(player.rate == 1)

        // From its end, it plays backward, and turns around on the way.
        #expect(await eventually(within: 3) { player.rate == 0 })
        #expect(abs(player.currentTime().seconds - 1) < 0.05)
        player.defaultRate = -2
        player.play()
        #expect(player.rate == -2)
        #expect(await eventually(within: 2) { player.currentTime().seconds < 0.7 })
        player.rate = 1
        let turned = player.currentTime().seconds
        #expect(await eventually(within: 2) { player.currentTime().seconds > turned + 0.1 })
        player.pause()
    }

    @Test func toldToDoNothingAtItsStartItsTimeRunsOnBackward() async throws {
        let movie = try await ConformanceMovie()
        let player = AVPlayer(url: movie.url)
        player.actionAtItemEnd = .none
        let item = try #require(player.currentItem)
        #expect(await eventually { item.status == .readyToPlay })
        #expect(await player.seek(to: time(0.3), toleranceBefore: .zero, toleranceAfter: .zero))
        player.rate = -1
        #expect(await eventually(within: 3) { player.currentTime().seconds < -0.2 })
        #expect(player.rate == -1)
        #expect(player.timeControlStatus == .playing)
        // Turned around, it plays from its start.
        player.rate = 1
        #expect(await eventually(within: 3) { player.currentTime().seconds > 0.2 })
        #expect(player.currentTime().seconds < 0.9)
        player.pause()
    }

    @Test func itsVolume() async throws {
        let player = AVPlayer()
        player.volume = 0.25
        #expect(player.volume == 0.25)
        player.isMuted = true
        #expect(player.isMuted)
        #expect(player.volume == 0.25)
        // It says the volume it was given.
        player.volume = 3
        #expect(player.volume == 3)
        player.volume = -1
        #expect(player.volume == -1)
    }

    @Test func itSeeks() async throws {
        let movie = try await ConformanceMovie()
        let player = AVPlayer(url: movie.url)
        let item = try #require(player.currentItem)

        // Before the item is ready, too, and exactly, with no tolerance.
        #expect(await player.seek(to: time(0.5), toleranceBefore: .zero, toleranceAfter: .zero))
        #expect(abs(player.currentTime().seconds - 0.5) < 0.001)
        #expect(player.timeControlStatus == .paused)
        #expect(await eventually { item.status == .readyToPlay })
        #expect(abs(item.currentTime().seconds - 0.5) < 0.001)

        // With a tolerance before, no later than asked, and no earlier
        // than the keyframe before, a sixth of a second apart.
        #expect(await player.seek(to: time(0.3), toleranceBefore: .positiveInfinity, toleranceAfter: .zero))
        let landed = player.currentTime().seconds
        #expect(landed <= 0.3001 && landed >= 0.1666)

        // Without one given, near it.
        #expect(await player.seek(to: time(0.7)))
        #expect(abs(player.currentTime().seconds - 0.7) < 0.2)

        // Past the end is the end, and before the start the start.
        #expect(await player.seek(to: time(5), toleranceBefore: .zero, toleranceAfter: .zero))
        #expect(abs(player.currentTime().seconds - 1) < 0.05)
        #expect(await player.seek(to: time(-5), toleranceBefore: .zero, toleranceAfter: .zero))
        #expect(player.currentTime().seconds == 0)

        // Not to a time that isn't one.
        let handled = Shared<[Bool]>([])
        player.seek(to: time(0.2), toleranceBefore: .zero, toleranceAfter: .zero) { done in handled.update { $0.append(done) } }
        #expect(await eventually { handled.value == [true] })

        // It plays on from where it's moved to.
        player.play()
        #expect(await player.seek(to: time(0.8), toleranceBefore: .zero, toleranceAfter: .zero))
        #expect(player.rate == 1)
        #expect(await eventually { player.rate == 0 })
        #expect(abs(player.currentTime().seconds - 1) < 0.05)
    }

    @Test func itTellsTheTimeAsItPlays() async throws {
        let movie = try await ConformanceMovie()
        let player = AVPlayer(url: movie.url)
        let item = try #require(player.currentItem)
        #expect(await eventually { item.status == .readyToPlay })
        let times = Shared([Double]())
        let token = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 10), queue: nil) { time in
            times.update { $0.append(time.seconds) }
        }
        player.play()
        #expect(await eventually { player.rate == 0 && player.currentTime().seconds > 0.9 })
        await wait(0.2)
        let told = times.value
        #expect(told.count >= 8 && told.count <= 20, "\(told)")
        // In order, to the millisecond, up to the end: Apple's may tell of
        // a time just past it, and then of the end itself.
        let within = told.map { min($0, 1) }
        #expect(!zip(within, within.dropFirst()).contains { $1 < $0 - 0.001 }, "\(told)")
        #expect(told.allSatisfy { $0 < 1.05 }, "\(told)")
        #expect(told.first.map { $0 < 0.15 } ?? false, "\(told)")
        #expect(told.last.map { $0 > 0.9 } ?? false, "\(told)")

        // Nothing more once it's removed.
        player.removeTimeObserver(token)
        #expect(await player.seek(to: time(0.5), toleranceBefore: .zero, toleranceAfter: .zero))
        await wait(0.2)
        #expect(times.value.count == told.count)
    }

    @Test func toldToDoNothingAtItsEndItsTimeRunsOn() async throws {
        let movie = try await ConformanceMovie()
        let player = AVPlayer(url: movie.url)
        let item = try #require(player.currentItem)
        let ended = Shared(0)
        let observer = count(AVPlayerItem.didPlayToEndTimeNotification, of: item, in: ended)
        defer { NotificationCenter.default.removeObserver(observer) }

        player.actionAtItemEnd = .none
        player.playImmediately(atRate: 2)
        #expect(await eventually { player.currentTime().seconds > 1.4 })
        #expect(ended.value == 1)
        #expect(player.rate == 2)
        #expect(player.timeControlStatus == .playing)
        #expect(player.currentItem === item)
        #expect(item.currentTime().seconds > 1.4)

        player.pause()
        #expect(player.rate == 0)
        await wait(0.1)
        let stopped = player.currentTime().seconds
        await wait(0.1)
        #expect(player.currentTime().seconds == stopped)
        player.play()
        #expect(await eventually { player.currentTime().seconds > stopped + 0.2 })
        #expect(ended.value == 1)

        // Moved back into the item, it plays to its end again, and on.
        #expect(await player.seek(to: time(0.5), toleranceBefore: .zero, toleranceAfter: .zero))
        #expect(player.rate == 1)
        #expect(await eventually { ended.value == 2 })
        #expect(await eventually { player.currentTime().seconds > 1.1 })
        player.pause()
    }

    @Test func anItemThatCannotBeOpened() async throws {
        let item = AVPlayerItem(url: ConformanceMovie.missing)
        let failed = Shared(0)
        let observer = count(AVPlayerItem.failedToPlayToEndTimeNotification, of: item, in: failed)
        defer { NotificationCenter.default.removeObserver(observer) }

        // Asked to play before it has the item: no longer, once it failed,
        // and waiting all the same, until it's paused.
        let player = AVPlayer()
        player.play()
        player.replaceCurrentItem(with: item)
        #expect(await eventually { item.status == .failed })
        #expect(item.error != nil)
        #expect(await eventually { player.rate == 0 })
        #expect(player.timeControlStatus == .waitingToPlayAtSpecifiedRate)
        #expect(player.currentItem === item)
        #expect(player.status == .readyToPlay)
        #expect(!item.duration.isNumeric)
        player.pause()
        #expect(player.timeControlStatus == .paused)

        // Asked to play once it has failed, it says it is, and waits.
        player.play()
        #expect(player.rate == 1)
        await wait(0.2)
        #expect(player.rate == 1)
        #expect(player.timeControlStatus == .waitingToPlayAtSpecifiedRate)
        #expect(failed.value == 0)

        // And plays what's put in its place.
        let movie = try await ConformanceMovie()
        let good = AVPlayerItem(url: movie.url)
        player.replaceCurrentItem(with: good)
        #expect(await eventually { player.timeControlStatus == .playing })
        #expect(await eventually { player.rate == 0 && good.currentTime().seconds > 0.9 })

        // One that failed while asked to play leaves what replaces it
        // paused.
        let other = AVPlayer()
        other.play()
        let bad = AVPlayerItem(url: ConformanceMovie.missing)
        other.replaceCurrentItem(with: bad)
        #expect(await eventually { bad.status == .failed && other.rate == 0 })
        let next = AVPlayerItem(url: movie.url)
        other.replaceCurrentItem(with: next)
        #expect(other.timeControlStatus == .paused)
        #expect(await eventually { next.status == .readyToPlay })
        #expect(other.rate == 0)
    }
}
