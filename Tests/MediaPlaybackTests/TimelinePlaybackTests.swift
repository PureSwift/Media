import MediaCore
import MediaFiles
import MediaPlayback
import Testing

/// Plays timelines as `PlayerTests` plays files.
@Suite struct TimelinePlaybackTests {

    private let movieLength: Int64 = 20

    /// Pictures 7 to 9, then two of nothing, then 0 to 4.
    private func timeline(sound: Bool = false) throws -> MediaTimeline {
        let movie = try TestMovie(count: 20, soundFrames: sound ? 5333 : 0)
        var timeline = MediaTimeline()
        timeline.insert(.frames(7..<10), of: try movie.timeline(), at: .zero)
        timeline.insertEmpty(at: .frame(3), duration: .frame(2))
        timeline.insert(.frames(0..<5), of: try movie.timeline(), at: .frame(5))
        return timeline
    }

    private let expected: [Int?] = [7, 8, 9, nil, nil, 0, 1, 2, 3, 4]

    @Test func playsForwardByTheHostClock() throws {
        let clock = ManualClock()
        let player = try Player(timeline: timeline(), clock: clock)
        #expect(player.url.isEmpty && player.source == nil && player.tracks.isEmpty && player.timeline != nil)
        #expect(player.duration == .frame(10))
        #expect(try TestMovie.number(player.update()) == 7)
        player.play()
        for (index, number) in expected.enumerated() {
            clock.now = .frame(Int64(index))
            #expect(try TestMovie.number(player.update()) == number)
            #expect(player.state == .playing)
        }
        clock.now = .frame(10)
        // The last stays, once it's over.
        #expect(try TestMovie.number(player.update()) == 4 && player.state == .ended)
        #expect(!player.hasMoreToPlay)
        player.play()
        #expect(try TestMovie.number(player.update()) == 7 && player.state == .playing)
    }

    @Test func playsBackward() throws {
        let clock = ManualClock()
        let player = try Player(timeline: timeline(), clock: clock)
        try player.setRate(-1)
        player.seek(to: player.duration)
        #expect(try TestMovie.number(player.update()) == 4)
        player.play()
        for (index, number) in expected.reversed().enumerated() {
            clock.now = MediaTime(value: Int64(index) * 2 + 1, timescale: 60)
            #expect(try TestMovie.number(player.update()) == number)
        }
        clock.now = .frame(11)
        #expect(try TestMovie.number(player.update()) == 7 && player.state == .ended)
        #expect(player.currentTime == .zero && !player.hasMoreToPlay)
        try player.setRate(1)
        #expect(player.hasMoreToPlay)
        player.play()
        clock.now = .frame(12)
        #expect(try TestMovie.number(player.update()) == 8)
    }

    @Test func seeksToAnyPicture() throws {
        let player = try Player(timeline: timeline(), clock: ManualClock())
        for index in [9, 2, 5, 3, 0, 8] {
            player.seek(to: .frame(Int64(index)), toleranceBefore: .positiveInfinity)
            #expect(player.currentTime == .frame(Int64(index)))
            #expect(try TestMovie.number(player.update()) == expected[index])
        }
        player.seek(to: MediaTime(value: 5, timescale: 1))
        #expect(try TestMovie.number(player.update()) == 4)
    }

    @Test func followsItsSound() throws {
        let clock = ManualClock(), output = TestAudioOutput()
        let player = try Player(timeline: timeline(sound: true), audioOutput: output, clock: clock)
        #expect(output.format?.sampleRate == 8000 && player.audioFormat != nil)
        player.play()
        _ = try player.update()
        // A third of a second is all there is, silent in the middle.
        let queued = output.enqueued.flatMap { TestMovie.numbers($0) }
        #expect(queued.count == 2667)
        #expect(queued[0] == 1867 || queued[0] == 1868)
        #expect(queued[800..<1333].allSatisfy { $0 == 0 })
        #expect(abs(queued[1400] - 67) <= 1)
        output.play(MediaTime(value: 2, timescale: 30))
        #expect(try TestMovie.number(player.update()) == 9)
        output.play(MediaTime(value: 4, timescale: 30))
        #expect(try TestMovie.number(player.update()) == 1)
        #expect(player.soundRunsToItsEnd)
        output.play(MediaTime(value: 1, timescale: 1))
        _ = try player.update()
        clock.now = .frame(1)
        _ = try player.update()
        #expect(player.state == .ended)
    }

    @Test func choosesItsSound() throws {
        let output = TestAudioOutput()
        let timeline = try timeline(sound: true)
        let audio = try #require(timeline.tracks.first { $0.mediaType == .audio }).id
        let player = try Player(timeline: timeline, audioOutput: output, clock: ManualClock(), options: .init(sound: .none))
        _ = try player.update()
        #expect(output.enqueued.isEmpty && player.audioFormat == nil)
        try player.selectSound(.track(audio))
        _ = try player.update()
        #expect(!output.enqueued.isEmpty)
        try player.selectSound(.none)
        #expect(output.enqueued.isEmpty)
    }

    @Test func changesItsRateWithItsSound() throws {
        let output = TestAudioOutput()
        let player = try Player(timeline: timeline(sound: true), audioOutput: output, clock: ManualClock())
        _ = try player.update()
        player.play()
        try player.setRate(2)
        _ = try player.update()
        // Half as long to play, less what the tempo's windows overlap.
        #expect(abs(output.queued.seconds - 1.0 / 6) < 0.04)
        output.play(MediaTime(value: 1, timescale: 10))
        #expect(abs(player.currentTime.seconds - 0.2) < 0.01)
        // Backward, with its sound, from there.
        let forward = try TimelineReader(timeline(sound: true)).sound(from: .zero, frameCount: 1600)
        try player.setRate(-1)
        #expect(output.enqueued.isEmpty)
        _ = try player.update()
        let heard = output.enqueued.flatMap { TestMovie.numbers($0) }
        let frames = Int((player.currentTime.seconds * 8000).rounded())
        #expect(abs(heard.count - frames) <= 1 && abs(frames - 1600) <= 80)
        #expect(Array(heard.reversed().prefix(1500)) == Array(TestMovie.numbers(forward).prefix(1500)))
        output.play(MediaTime(value: 1, timescale: 10))
        #expect(abs(player.currentTime.seconds - 0.1) < 0.01)
    }

    @Test func playsFromMemory() throws {
        let movie = try TestMovie(count: 10)
        let player = try Player(source: movie.source, clock: ManualClock())
        #expect(player.source == movie.source && player.videoTrack != nil)
        player.seek(to: .frame(7))
        #expect(try TestMovie.number(player.update()) == 7)
    }

    @Test func aSourceThatCantBeOpenedThrowsWhenNeeded() throws {
        var timeline = MediaTimeline()
        let id = timeline.addTrack(.video)
        timeline[track: id]!.append(.url("/nonexistent/movie.mov"), track: 0, range: .frames(0..<5))
        let player = try Player(timeline: timeline)
        #expect(throws: MediaFilesError.self) { try player.update() }
    }
}
