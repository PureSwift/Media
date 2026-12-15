import AVFoundation
import Foundation
import Testing

/// Where an item's playing ends when it's told to end before its own end,
/// or backward after its start, by Apple's own AVFoundation on its
/// platforms and by this package's on Linux.
///
/// An end time past the item's end isn't tested: Apple's player's time
/// runs on to it, past how long the item lasts, which this package's
/// doesn't.
@MainActor @Suite(.serialized) struct EndTimeConformanceTests {

    private func time(_ seconds: Double) -> CMTime {
        CMTime(seconds: seconds, preferredTimescale: 600)
    }

    /// Counts the times `item` plays to its end, until the observer
    /// returned is removed.
    private func countEnds(of item: AVPlayerItem, in count: Shared<Int>) -> NSObjectProtocol {
        NotificationCenter.default.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification, object: item, queue: nil) { _ in
            count.update { $0 += 1 }
        }
    }

    /// A player with the movie, ready, and what counts its ends.
    private func ready(_ movie: ConformanceMovie, _ ended: Shared<Int>) async -> (AVPlayer, AVPlayerItem, NSObjectProtocol) {
        let item = AVPlayerItem(url: movie.url)
        let player = AVPlayer(playerItem: item)
        player.isMuted = true
        let observer = countEnds(of: item, in: ended)
        #expect(await eventually { item.status == .readyToPlay })
        return (player, item, observer)
    }

    @Test func anItemHasNoEndTimesOfItsOwn() async throws {
        let movie = try await ConformanceMovie()
        let item = AVPlayerItem(url: movie.url)
        #expect(!item.forwardPlaybackEndTime.isValid)
        #expect(!item.reversePlaybackEndTime.isValid)
        item.forwardPlaybackEndTime = time(0.5)
        item.reversePlaybackEndTime = time(0.25)
        #expect(item.forwardPlaybackEndTime == time(0.5))
        #expect(item.reversePlaybackEndTime == time(0.25))
        item.forwardPlaybackEndTime = .invalid
        #expect(!item.forwardPlaybackEndTime.isValid)
    }

    @Test(arguments: [false, true]) func itPlaysToItsForwardEndTime(sound: Bool) async throws {
        let movie = try await ConformanceMovie(sound: sound)
        let ended = Shared(0)
        let (player, item, observer) = await ready(movie, ended)
        defer { NotificationCenter.default.removeObserver(observer) }
        item.forwardPlaybackEndTime = time(0.5)
        // It lasts as long as it did, all of it to seek in.
        #expect(abs(item.duration.seconds - 1) < 0.05)
        #expect(item.seekableTimeRanges.map(\.timeRangeValue.duration) == [item.duration])

        player.play()
        #expect(await eventually(within: 3) { player.currentTime().seconds > 0.1 })
        // Not before its end, which a busy machine may have let it reach.
        let ends = ended.value
        #expect(ends == 0 || player.currentTime() == time(0.5))
        #expect(await eventually(within: 3) { ended.value == 1 })
        #expect(await eventually { player.rate == 0 })
        #expect(player.timeControlStatus == .paused)
        #expect(player.currentTime() == time(0.5), "\(player.currentTime().seconds) seconds")

        // There, there's nothing to play: forward.
        player.play()
        await wait(0.3)
        #expect(player.rate == 0)
        #expect(player.currentTime() == time(0.5), "\(player.currentTime().seconds) seconds")
        #expect(ended.value == 1)
        player.rate = -1
        #expect(await eventually(within: 3) { player.currentTime().seconds < 0.4 })
        player.pause()

        // Sought past it, it ends where it is.
        #expect(await player.seek(to: time(0.8), toleranceBefore: .zero, toleranceAfter: .zero))
        #expect(player.currentTime() == time(0.8), "\(player.currentTime().seconds) seconds")
        player.play()
        #expect(await eventually(within: 3) { ended.value == 2 })
        #expect(await eventually { player.rate == 0 })
        #expect(player.currentTime() == time(0.8), "\(player.currentTime().seconds) seconds")

        // With none, it plays on to its own end.
        item.forwardPlaybackEndTime = .invalid
        player.play()
        #expect(await eventually(within: 3) { ended.value == 3 })
        #expect(await eventually { player.rate == 0 })
        #expect(player.currentTime() == item.duration)
    }

    @Test func anEndTimeSetBehindWherePlayingIsEndsItThere() async throws {
        let movie = try await ConformanceMovie()
        let ended = Shared(0)
        let (player, item, observer) = await ready(movie, ended)
        defer { NotificationCenter.default.removeObserver(observer) }
        player.play()
        #expect(await eventually(within: 3) { player.currentTime().seconds > 0.3 })
        item.forwardPlaybackEndTime = time(0.2)
        #expect(await eventually(within: 3) { ended.value == 1 })
        #expect(await eventually { player.rate == 0 })
        let stopped = player.currentTime().seconds
        #expect(stopped > 0.3 && stopped < 0.7, "\(stopped) seconds")
    }

    @Test func itPlaysBackwardToItsReverseEndTime() async throws {
        let movie = try await ConformanceMovie()
        let ended = Shared(0)
        let (player, item, observer) = await ready(movie, ended)
        defer { NotificationCenter.default.removeObserver(observer) }
        item.reversePlaybackEndTime = time(0.5)
        #expect(await player.seek(to: time(0.9), toleranceBefore: .zero, toleranceAfter: .zero))
        player.rate = -1
        #expect(await eventually(within: 3) { ended.value == 1 })
        #expect(await eventually { player.rate == 0 })
        #expect(player.currentTime() == time(0.5), "\(player.currentTime().seconds) seconds")

        // There, there's nothing to play backward, and forward there is.
        player.rate = -1
        await wait(0.3)
        #expect(player.rate == 0)
        #expect(player.currentTime() == time(0.5), "\(player.currentTime().seconds) seconds")
        #expect(ended.value == 1)
        player.play()
        #expect(await eventually(within: 3) { player.currentTime().seconds > 0.6 })
        player.pause()

        // Sought before it, it ends where it is.
        #expect(await player.seek(to: time(0.2), toleranceBefore: .zero, toleranceAfter: .zero))
        player.rate = -1
        #expect(await eventually(within: 3) { ended.value == 2 })
        #expect(await eventually { player.rate == 0 })
        #expect(player.currentTime() == time(0.2), "\(player.currentTime().seconds) seconds")
    }

    @Test func toldToDoNothingAtItsEndItsTimeRunsOnPastItsEndTime() async throws {
        let movie = try await ConformanceMovie()
        let ended = Shared(0)
        let (player, item, observer) = await ready(movie, ended)
        defer { NotificationCenter.default.removeObserver(observer) }
        player.actionAtItemEnd = .none
        item.forwardPlaybackEndTime = time(0.3)
        player.play()
        #expect(await eventually(within: 3) { ended.value == 1 })
        #expect(await eventually(within: 3) { player.currentTime().seconds > 0.6 })
        #expect(player.rate == 1)
        #expect(ended.value == 1)
        player.pause()
    }

    @Test func aQueueGoesOnAtAnItemsEndTime() async throws {
        let movie = try await ConformanceMovie()
        let first = AVPlayerItem(url: movie.url)
        let second = AVPlayerItem(url: movie.url)
        first.forwardPlaybackEndTime = time(0.3)
        let ended = Shared(0)
        let observer = countEnds(of: first, in: ended)
        defer { NotificationCenter.default.removeObserver(observer) }
        let player = AVQueuePlayer(items: [first, second])
        player.isMuted = true
        #expect(await eventually { first.status == .readyToPlay })
        let start = Date()
        player.play()
        #expect(await eventually(within: 3) { player.currentItem === second })
        let took = Date().timeIntervalSince(start)
        #expect(took < 0.9, "\(took) seconds")
        // Told of just after the player goes on.
        #expect(await eventually { ended.value == 1 })
        #expect(player.rate == 1)
        #expect(await eventually(within: 3) { second.currentTime().seconds > 0.1 })
        player.pause()
    }
}
