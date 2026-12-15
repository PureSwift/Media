import AVFoundation
import Foundation
import Testing

/// Choosing which of an asset's tracks of sound is played, by Apple's own
/// AVFoundation on its platforms and by this package's on Linux. Which one
/// is heard isn't compared: only what each says is chosen, and that the
/// item plays on as it did.
@MainActor @Suite(.serialized) struct SelectionConformanceTests {

    private func time(_ seconds: Double) -> CMTime {
        CMTime(seconds: seconds, preferredTimescale: 600)
    }

    @Test func anAssetsSoundIsAChoiceOfItsLanguages() async throws {
        let movie = try await ConformanceMovie(languages: ["eng", "fra"])
        let asset = AVURLAsset(url: movie.url)
        let tracks = try await asset.load(.tracks)
        #expect(tracks.map(\.mediaType) == [.video, .audio, .audio])
        var languages: [String?] = []
        var enabled: [Bool] = []
        for track in tracks {
            languages.append(try await track.load(.languageCode))
            enabled.append(try await track.load(.isEnabled))
            #expect(try await track.load(.extendedLanguageTag) == nil)
        }
        #expect(languages == ["und", "eng", "fra"])
        // Of its tracks of sound, the file has the first play.
        #expect(enabled == [true, true, false])

        let group = try #require(try await asset.loadMediaSelectionGroup(for: .audible))
        #expect(group.allowsEmptySelection)
        #expect(group.options.count == 2)
        #expect(group.options.map(\.mediaType) == [.audio, .audio])
        #expect(group.options.map(\.extendedLanguageTag) == ["en", "fr"])
        #expect(group.options.map(\.locale?.identifier) == ["en", "fr"])
        #expect(group.options.map(\.displayName) == ["en", "fr"].map { Locale.current.localizedString(forLanguageCode: $0) ?? $0 })
        #expect(group.options.map { $0.isPlayable } == [true, true])
        #expect(group.defaultOption == group.options.first)
        #expect(try await asset.loadMediaSelectionGroup(for: .visual) == nil)
    }

    @Test func soundOfNoLanguageIsAChoiceOfOne() async throws {
        let movie = try await ConformanceMovie(sound: true)
        let group = try #require(try await AVURLAsset(url: movie.url).loadMediaSelectionGroup(for: .audible))
        #expect(group.options.map(\.extendedLanguageTag) == ["und"])
        #expect(group.defaultOption == group.options.first)

        let silent = try await ConformanceMovie()
        #expect(try await AVURLAsset(url: silent.url).loadMediaSelectionGroup(for: .audible) == nil)
    }

    @Test func anItemPlaysTheSoundChosen() async throws {
        let movie = try await ConformanceMovie(languages: ["eng", "fra"])
        let asset = AVURLAsset(url: movie.url)
        let group = try #require(try await asset.loadMediaSelectionGroup(for: .audible))
        let (english, french) = (group.options[0], group.options[1])
        let item = AVPlayerItem(asset: asset)
        let ended = Shared(0)
        let observer = NotificationCenter.default.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification, object: item, queue: nil) { _ in
            ended.update { $0 += 1 }
        }
        defer { NotificationCenter.default.removeObserver(observer) }

        // Chosen before a player has it, it's what's chosen once one does.
        #expect(item.currentMediaSelection.selectedMediaOption(in: group) == english)
        item.select(french, in: group)
        #expect(item.currentMediaSelection.selectedMediaOption(in: group) == french)
        let player = AVPlayer(playerItem: item)
        player.isMuted = true
        #expect(await eventually { item.status == .readyToPlay })
        #expect(item.currentMediaSelection.selectedMediaOption(in: group) == french)
        // Its tracks say the sound chosen as it opened, and not since.
        #expect(item.tracks.map(\.isEnabled) == [true, false, true])

        // Chosen as it plays, it plays on from where it is.
        player.play()
        #expect(await eventually(within: 3) { player.currentTime().seconds > 0.2 })
        let start = Date(timeIntervalSinceNow: -player.currentTime().seconds)
        let before = player.currentTime().seconds
        item.select(english, in: group)
        #expect(item.currentMediaSelection.selectedMediaOption(in: group) == english)
        await wait(0.1)
        #expect(player.currentTime().seconds >= before)
        #expect(player.rate == 1)
        #expect(await eventually(within: 3) { player.currentTime().seconds > before + 0.2 })
        #expect(await eventually(within: 3) { ended.value == 1 })
        let took = Date().timeIntervalSince(start)
        #expect(took > 0.8 && took < 1.6, "\(took) seconds")
        #expect(player.currentTime() == item.duration)

        // None: it plays silent, as long as it lasts.
        item.select(nil, in: group)
        #expect(item.currentMediaSelection.selectedMediaOption(in: group) == nil)
        #expect(await player.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero))
        player.play()
        #expect(await eventually(within: 3) { player.currentTime().seconds > 0.1 })
        let silentStart = Date(timeIntervalSinceNow: -player.currentTime().seconds)
        #expect(await eventually(within: 3) { ended.value == 2 })
        let silentTook = Date().timeIntervalSince(silentStart)
        #expect(silentTook > 0.8 && silentTook < 1.6, "\(silentTook) seconds")
        #expect(await eventually { player.rate == 0 })
        #expect(player.currentTime() == item.duration, "\(player.currentTime().seconds) of \(item.duration.seconds)")

        // And back to what the file has play.
        // Apple's settles on it a moment later.
        item.selectMediaOptionAutomatically(in: group)
        #expect(await eventually(within: 3) { item.currentMediaSelection.selectedMediaOption(in: group) == english })
        #expect(item.tracks.map(\.isEnabled) == [true, false, true])
        #expect(await player.seek(to: time(0.5), toleranceBefore: .zero, toleranceAfter: .zero))
        player.play()
        #expect(await eventually(within: 3) { ended.value == 3 })
    }
}
