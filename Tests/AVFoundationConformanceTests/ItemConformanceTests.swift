import AVFoundation
import Foundation
import Testing

/// What an asset and an item say of themselves, by Apple's own
/// AVFoundation on its platforms and by this package's on Linux.
@MainActor @Suite(.serialized) struct ItemConformanceTests {

    private func time(_ seconds: Double) -> CMTime {
        CMTime(seconds: seconds, preferredTimescale: 600)
    }

    /// The ranges, as seconds: where each starts, and how long it lasts.
    private func seconds(_ ranges: [NSValue]) -> [[Double]] {
        ranges.map { [$0.timeRangeValue.start.seconds, ($0.timeRangeValue.duration.seconds * 100).rounded() / 100] }
    }

    @Test func anAssetIsLoaded() async throws {
        let movie = try await ConformanceMovie()
        let asset = AVURLAsset(url: movie.url)
        #expect(asset.url == movie.url)
        let duration = try await asset.load(.duration)
        #expect(abs(duration.seconds - 1) < 0.05)
        #expect(try await asset.load(.isPlayable))

        let tracks = try await asset.load(.tracks)
        #expect(tracks.count == 1)
        let track = try #require(tracks.first)
        #expect(track.mediaType == .video)
        #expect(track.trackID == 1)
        #expect(try await track.load(.naturalSize) == CGSize(width: 64, height: 32))
        #expect(abs(try await track.load(.nominalFrameRate) - 30) < 0.5)
        let range = try await track.load(.timeRange)
        #expect(range.start == .zero)
        #expect(abs(range.duration.seconds - 1) < 0.05)

        // Several at once, and the tracks of a kind.
        let (again, playable) = try await asset.load(.duration, .isPlayable)
        #expect(again == duration)
        #expect(playable)
        let (size, rate) = try await track.load(.naturalSize, .nominalFrameRate)
        #expect(size == CGSize(width: 64, height: 32))
        #expect(abs(rate - 30) < 0.5)
        #expect(try await asset.loadTracks(withMediaType: .video).count == 1)
        #expect(try await asset.loadTracks(withMediaType: .audio).isEmpty)
    }

    @Test func anAssetThatCannotBeOpened() async throws {
        let asset = AVURLAsset(url: ConformanceMovie.missing)
        await #expect(throws: (any Error).self) { _ = try await asset.load(.duration) }
        await #expect(throws: (any Error).self) { _ = try await asset.load(.tracks) }
        await #expect(throws: (any Error).self) { _ = try await asset.load(.isPlayable) }
        await #expect(throws: (any Error).self) { _ = try await asset.loadTracks(withMediaType: .video) }
    }

    @Test func anItemBeforeAPlayerHasIt() async throws {
        let movie = try await ConformanceMovie()
        let item = AVPlayerItem(url: movie.url)
        #expect((item.asset as? AVURLAsset)?.url == movie.url)
        #expect(item.status == .unknown)
        #expect(item.duration.isIndefinite)
        #expect(item.presentationSize == .zero)
        #expect(item.currentTime() == .zero)
        #expect(item.error == nil)
        #expect(item.seekableTimeRanges.isEmpty)
        #expect(item.loadedTimeRanges.isEmpty)
        #expect(!item.canPlayReverse)
        #expect(!item.canPlayFastForward)
        #expect(!item.canPlaySlowForward)
        #expect(!item.canPlayFastReverse)
        #expect(!item.canPlaySlowReverse)
        // Nothing opens it but a player.
        await wait(0.3)
        #expect(item.status == .unknown)
        #expect(item.duration.isIndefinite)
    }

    @Test func anItemOnceItIsReady() async throws {
        let movie = try await ConformanceMovie()
        let item = AVPlayerItem(asset: AVURLAsset(url: movie.url))
        let player = AVPlayer(playerItem: item)
        #expect(await eventually { item.status == .readyToPlay })
        #expect(item.canPlayReverse)
        #expect(item.canPlayFastForward)
        #expect(item.canPlaySlowForward)
        #expect(item.canPlayFastReverse)
        #expect(item.canPlaySlowReverse)
        #expect(seconds(item.seekableTimeRanges) == [[0, 1]])
        #expect(await eventually { seconds(item.loadedTimeRanges) == [[0, 1]] })
        #expect(player.currentItem === item)
    }

    @Test func anItemIsSoughtIn() async throws {
        let movie = try await ConformanceMovie()
        let item = AVPlayerItem(url: movie.url)
        let player = AVPlayer(playerItem: item)
        #expect(await eventually { item.status == .readyToPlay })
        #expect(await item.seek(to: time(0.5), toleranceBefore: .zero, toleranceAfter: .zero))
        #expect(abs(item.currentTime().seconds - 0.5) < 0.02)
        #expect(abs(player.currentTime().seconds - 0.5) < 0.02)
        // With a handler, and none.
        let sought = Shared<Bool?>(nil)
        item.seek(to: time(0.2), toleranceBefore: .zero, toleranceAfter: .zero) { done in sought.update { $0 = done } }
        #expect(await eventually { sought.value == true })
        #expect(abs(item.currentTime().seconds - 0.2) < 0.02)
        item.seek(to: time(0.7), toleranceBefore: .zero, toleranceAfter: .zero, completionHandler: nil)
        #expect(await eventually { abs(item.currentTime().seconds - 0.7) < 0.02 })
        // No further than its end.
        #expect(await item.seek(to: time(9)))
        #expect(abs(item.currentTime().seconds - 1) < 0.05)
    }

    @Test func anItemSoughtBeforeAPlayerHasItStartsThere() async throws {
        let movie = try await ConformanceMovie()
        let item = AVPlayerItem(url: movie.url)
        #expect(await item.seek(to: time(0.5), toleranceBefore: .zero, toleranceAfter: .zero))
        #expect(abs(item.currentTime().seconds - 0.5) < 0.02)
        #expect(item.status == .unknown)

        let player = AVPlayer(playerItem: item)
        #expect(await eventually { item.status == .readyToPlay })
        #expect(abs(item.currentTime().seconds - 0.5) < 0.02)
        #expect(abs(player.currentTime().seconds - 0.5) < 0.02)
        player.play()
        #expect(await eventually(within: 3) { player.rate == 0 })
        #expect(abs(player.currentTime().seconds - 1) < 0.05)

        // In a queue, an item waiting its turn starts where it was sought
        // to as well.
        let first = AVPlayerItem(url: movie.url), second = AVPlayerItem(url: movie.url)
        let queue = AVQueuePlayer(items: [first, second])
        #expect(await eventually { first.status == .readyToPlay })
        #expect(await second.seek(to: time(0.6), toleranceBefore: .zero, toleranceAfter: .zero))
        queue.advanceToNextItem()
        #expect(await eventually { queue.currentItem === second && second.status == .readyToPlay })
        #expect(abs(queue.currentTime().seconds - 0.6) < 0.02)
    }
}
