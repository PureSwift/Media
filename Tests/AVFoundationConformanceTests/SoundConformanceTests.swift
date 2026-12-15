import AVFoundation
import Foundation
import Testing

/// What an asset, an item and a player do with sound, by Apple's own
/// AVFoundation on its platforms and by this package's on Linux: what they
/// say of it, and when it plays, not what's heard. Each player is muted,
/// where there's a device to play to.
@MainActor @Suite(.serialized) struct SoundConformanceTests {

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

    @Test func anAssetWithSoundTellsItsTracks() async throws {
        let movie = try await ConformanceMovie(sound: true)
        let asset = AVURLAsset(url: movie.url)
        let (duration, tracks) = try await asset.load(.duration, .tracks)
        #expect(abs(duration.seconds - 1) < 0.05)
        #expect(tracks.map(\.mediaType) == [.video, .audio])
        #expect(tracks.map(\.trackID) == [1, 2])
        let sound = try #require(try await asset.loadTracks(withMediaType: .audio).first)
        #expect(sound.trackID == 2)
        let (size, rate, range) = try await sound.load(.naturalSize, .nominalFrameRate, .timeRange)
        #expect(size == .zero)
        // Its packets a second: 1024 samples each, of 48000.
        #expect(abs(rate - 46.875) < 0.5)
        #expect(range.start == .zero)
        #expect(abs(range.duration.seconds - 1) < 0.05)
        #expect(try await asset.loadTracks(withMediaType: .video).count == 1)
    }

    @Test func anAssetOfSoundAlone() async throws {
        let movie = try await ConformanceMovie(video: false, sound: true)
        let asset = AVURLAsset(url: movie.url)
        let (duration, tracks, playable) = try await asset.load(.duration, .tracks, .isPlayable)
        #expect(playable)
        #expect(tracks.map(\.mediaType) == [.audio])
        #expect(tracks.map(\.trackID) == [1])
        #expect(try await asset.loadTracks(withMediaType: .video).isEmpty)
        #expect(abs(duration.seconds - 1) < 0.05)
        // Apple's takes AAC to start with 2112 samples that aren't sound.
        // This file says 1024 and has them left out, as it reads the track
        // itself, all 48000 samples of it: but the other 1088 it takes
        // off the end of how long the asset lasts, and stops playing there.
        await knownDifference("Sound alone lasts as long as the file says, a few hundredths of a second more than by Apple's") {
            #expect(abs(duration.seconds - 0.977) < 0.005)
        }
    }

    @Test(arguments: [true, false]) func itPlaysWithSound(video: Bool) async throws {
        let movie = try await ConformanceMovie(video: video, sound: true)
        let item = AVPlayerItem(url: movie.url)
        let player = AVPlayer(playerItem: item)
        player.isMuted = true
        let ended = Shared(0)
        let observer = countEnds(of: item, in: ended)
        defer { NotificationCenter.default.removeObserver(observer) }
        #expect(await eventually { item.status == .readyToPlay })
        #expect(abs(item.duration.seconds - 1) < 0.05)
        #expect(item.presentationSize == (video ? CGSize(width: 64, height: 32) : .zero))
        #expect(item.canPlayReverse)
        #expect(item.canPlayFastForward)
        #expect(item.seekableTimeRanges.map(\.timeRangeValue.duration) == [item.duration])

        // To its end, in about as long as it lasts.
        // Timed from when it starts to move, which with sound may be a
        // while after it's told to.
        player.play()
        #expect(await eventually(within: 3) { player.currentTime().seconds > 0.1 })
        let start = Date(timeIntervalSinceNow: -player.currentTime().seconds)
        #expect(await eventually(within: 3) { player.rate == 0 })
        let took = Date().timeIntervalSince(start)
        #expect(took > 0.8 && took < 1.6, "\(took) seconds")
        #expect(abs(player.currentTime().seconds - 1) < 0.05)
        #expect(await eventually { ended.value == 1 })
        #expect(player.currentTime() == item.duration)

        // Half as fast.
        #expect(await player.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero))
        player.rate = 0.5
        await wait(0.6)
        #expect(player.rate == 0.5)
        let slow = player.currentTime().seconds
        #expect(slow > 0.15 && slow < 0.4, "\(slow) seconds")
        player.pause()

        // Four times as fast, to its end.
        #expect(await player.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero))
        let fast = Date()
        player.rate = 4
        #expect(await eventually(within: 3) { player.rate == 0 })
        #expect(Date().timeIntervalSince(fast) < 0.7)
        #expect(abs(player.currentTime().seconds - 1) < 0.05)
        #expect(await eventually { ended.value == 2 })

        // Backward, to its start.
        #expect(await player.seek(to: time(0.8), toleranceBefore: .zero, toleranceAfter: .zero))
        let back = Date()
        player.rate = -1
        #expect(player.rate == -1)
        #expect(await eventually(within: 3) { player.rate == 0 })
        let backTook = Date().timeIntervalSince(back)
        #expect(backTook > 0.6 && backTook < 1.5, "\(backTook) seconds")
        #expect(abs(player.currentTime().seconds) < 0.05)
        #expect(await eventually { ended.value == 3 })

        // And forward again from there, with its sound.
        player.play()
        #expect(await eventually(within: 2) { player.currentTime().seconds > 0.3 })
        #expect(player.rate == 1)
        player.pause()
    }

    @Test func itsVolumeIsKeptWithSound() async throws {
        let movie = try await ConformanceMovie(sound: true)
        let player = AVPlayer(url: movie.url)
        player.isMuted = true
        player.volume = 0.5
        let item = try #require(player.currentItem)
        #expect(await eventually { item.status == .readyToPlay })
        player.play()
        #expect(await eventually(within: 3) { player.rate == 0 })
        #expect(player.isMuted)
        #expect(player.volume == 0.5)
        // Another item plays as loud.
        let next = AVPlayerItem(url: movie.url)
        player.replaceCurrentItem(with: next)
        #expect(await eventually { next.status == .readyToPlay })
        #expect(player.isMuted)
        #expect(player.volume == 0.5)
    }
}
