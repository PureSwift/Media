import AVFoundation
import Foundation
import Testing

/// An item's tracks, by Apple's own AVFoundation on its platforms and by
/// this package's on Linux. What's seen and heard with one disabled isn't
/// compared: only that the item plays on as it did.
@MainActor @Suite(.serialized) struct TrackConformanceTests {

    @Test func anItemHasItsAssetsTracksOnceItsReady() async throws {
        let movie = try await ConformanceMovie(sound: true)
        let item = AVPlayerItem(url: movie.url)
        #expect(item.tracks.isEmpty)
        let player = AVPlayer(playerItem: item)
        player.isMuted = true
        #expect(await eventually { item.status == .readyToPlay })
        let tracks = item.tracks
        #expect(tracks.map { $0.assetTrack?.mediaType } == [.video, .audio])
        #expect(tracks.map { $0.assetTrack?.trackID } == [1, 2])
        #expect(tracks.map { $0.isEnabled } == [true, true])
        // The same each time, and of the asset's own tracks.
        #expect(zip(tracks, item.tracks).allSatisfy { $0 === $1 })
        let assetTracks = try await item.asset.load(.tracks)
        #expect(assetTracks.count == 2)
        #expect(zip(tracks, assetTracks).allSatisfy { $0.assetTrack === $1 })

        // They're kept when the player lets go of it.
        tracks[0].isEnabled = false
        player.replaceCurrentItem(with: nil)
        await wait(0.2)
        #expect(item.tracks.count == 2)
        #expect(!item.tracks[0].isEnabled)
        #expect(item.tracks[1].isEnabled)
    }

    @Test func soundAloneHasOneTrack() async throws {
        let movie = try await ConformanceMovie(video: false, sound: true)
        let item = AVPlayerItem(url: movie.url)
        let player = AVPlayer(playerItem: item)
        player.isMuted = true
        #expect(await eventually { item.status == .readyToPlay })
        #expect(item.tracks.map { $0.assetTrack?.mediaType } == [.audio])
        #expect(item.tracks.map { $0.assetTrack?.trackID } == [1])
    }

    /// Which tracks are disabled: the pictures', the sound's, or both.
    @Test(arguments: [[0], [1], [0, 1]]) func withTracksDisabledItPlaysOnAsItDid(disabled: [Int]) async throws {
        let movie = try await ConformanceMovie(sound: true)
        let item = AVPlayerItem(url: movie.url)
        let player = AVPlayer(playerItem: item)
        player.isMuted = true
        let ended = Shared(0)
        let observer = NotificationCenter.default.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification, object: item, queue: nil) { _ in
            ended.update { $0 += 1 }
        }
        defer { NotificationCenter.default.removeObserver(observer) }
        #expect(await eventually { item.status == .readyToPlay })

        // Disabled as it plays, and then from its start.
        player.play()
        #expect(await eventually(within: 3) { player.currentTime().seconds > 0.2 })
        for index in disabled { item.tracks[index].isEnabled = false }
        #expect(disabled.allSatisfy { !item.tracks[$0].isEnabled })
        let before = player.currentTime().seconds
        #expect(await eventually(within: 3) { player.currentTime().seconds > before + 0.2 })
        #expect(player.rate == 1)
        #expect(item.presentationSize == CGSize(width: 64, height: 32))
        #expect(await eventually(within: 3) { ended.value == 1 })
        #expect(await eventually { player.rate == 0 })
        #expect(player.currentTime() == item.duration)

        #expect(await player.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero))
        player.play()
        #expect(await eventually(within: 3) { player.currentTime().seconds > 0.1 })
        let start = Date(timeIntervalSinceNow: -player.currentTime().seconds)
        #expect(await eventually(within: 3) { ended.value == 2 })
        let took = Date().timeIntervalSince(start)
        #expect(took > 0.8 && took < 1.6, "\(took) seconds")

        // Enabled again, it still plays.
        for index in disabled { item.tracks[index].isEnabled = true }
        #expect(await player.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero))
        player.play()
        #expect(await eventually(within: 3) { ended.value == 3 })
    }
}
