import Cacao
import Testing
@testable import AVKit

/// What the view that shows a player's surface reads from it. The view's
/// layout isn't tested here: Cacao's view graph is its own package's.
@Suite(.serialized) struct VideoPlayerTests {

    @Test func timesAreWrittenAsMinutesAndSeconds() {
        #expect(VideoPlayerTime.text(0) == "0:00")
        #expect(VideoPlayerTime.text(59.9) == "0:59")
        #expect(VideoPlayerTime.text(75) == "1:15")
        #expect(VideoPlayerTime.text(3725) == "1:02:05")
        #expect(VideoPlayerTime.text(.nan) == "0:00")
    }

    @Test func theModelReadsThePlayer() async throws {
        let movie = try Movie()
        let player = AVPlayer(url: movie.url)
        let model = PlayerModel(player: player)
        let changes = Shared(0)
        let subscription = model.objectWillChange.subscribe { changes.update { $0 += 1 } }
        #expect(await eventually { model.duration != nil })
        #expect(model.aspectRatio == 2)
        #expect(!model.isPlaying)
        model.seek(to: 0.5)
        #expect(await eventually { model.time == 0.5 })
        model.togglePlaying()
        #expect(model.isPlaying)
        model.togglePlaying()
        #expect(!model.isPlaying)
        #expect(changes.value >= 3)

        // At the item's end, the button plays it from the start.
        player.playImmediately(atRate: 4)
        #expect(await eventually { !model.isPlaying && model.time > 0.9 })
        model.togglePlaying()
        #expect(model.isPlaying)
        #expect(await eventually { model.time < 0.5 })
        #expect(await eventually { !model.isPlaying && model.time > 0.9 })
        _ = subscription
    }

    @Test func theModelMutesAndSetsTheVolume() async throws {
        let player = AVPlayer()
        let model = PlayerModel(player: player)
        let changes = Shared(0)
        let subscription = model.objectWillChange.subscribe { changes.update { $0 += 1 } }
        #expect(!model.isMuted)
        #expect(model.volume == 1)
        #expect(model.speaker == "speaker.wave.2.fill")

        model.toggleMuted()
        #expect(player.isMuted)
        #expect(model.speaker == "speaker.slash.fill")
        // The volume is kept, for when it's heard again.
        #expect(model.volume == 1)
        model.toggleMuted()
        #expect(!player.isMuted)

        model.setVolume(0.25)
        #expect(player.volume == 0.25)
        #expect(model.speaker == "speaker.wave.1.fill")
        // Set while muted, it's heard.
        player.isMuted = true
        model.setVolume(0.75)
        #expect(!player.isMuted)
        #expect(model.speaker == "speaker.wave.2.fill")

        // None is muted, and unmuting none is all of it.
        model.setVolume(0)
        #expect(player.isMuted)
        #expect(model.speaker == "speaker.slash.fill")
        model.toggleMuted()
        #expect(!player.isMuted)
        #expect(player.volume == 1)

        // The view is told of each, also when the player's set elsewhere.
        let before = changes.value
        #expect(before >= 6)
        player.volume = 0.5
        #expect(changes.value > before)
        _ = subscription
    }
}
