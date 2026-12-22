import AudioCodec
import Foundation
import MediaCore
import MediaFiles
import MediaPlayback
import PixelBuffers
import Testing
import VideoCodec

/// A clock the test moves.
final class ManualClock: HostClock {
    var now: MediaTime = .zero
}

/// An output that plays only when the test says, and keeps what it's given.
final class TestAudioOutput: AudioOutput {
    var format: AudioFormat?
    var enqueued: [SampleBuffer] = []
    var queued: MediaTime = .zero
    var isPaused = true
    var gain: Double = 0.5
    var flushes = 0

    func open(_ format: AudioFormat) throws { self.format = format }

    func enqueue(_ pcm: SampleBuffer) throws {
        enqueued.append(pcm)
        queued = queued + pcm.duration
    }

    var queuedDuration: MediaTime { queued }

    func flush() {
        queued = .zero
        enqueued = []
        flushes += 1
    }

    /// Plays `duration` of what's queued, unless paused.
    func play(_ duration: MediaTime) {
        guard !isPaused else { return }
        queued = max(.zero, queued - duration)
    }
}

/// Plays a second of 30 pictures a second, a keyframe every five and the
/// others coded from the picture before, and a second of AAC, from a
/// Matroska file.
@Suite struct PlayerTests {

    private static func seconds(_ milliseconds: Int64) -> MediaTime {
        MediaTime(value: milliseconds, timescale: 1000)
    }

    /// Whether two times are within two milliseconds: Matroska rounds to
    /// one.
    private func near(_ time: MediaTime?, _ milliseconds: Int64) -> Bool {
        guard let time else { return false }
        return abs(time.seconds - Double(milliseconds) / 1000) < 0.002
    }

    /// A picture's frame number, at 30 a second.
    private func frame(_ picture: SampleBuffer?) -> Int? {
        picture.map { Int(($0.presentationTime.seconds * 30).rounded()) }
    }

    /// Writes the file to a directory of its own, and plays it with `body`.
    private func withMovie<T>(
        video hasVideo: Bool = true, audio: Bool = true, named name: String = "movie.mkv", keepsPriming: Bool = false,
        soundTracks: Int = 1, defaultSoundTrack: Int? = nil,
        _ body: (String) throws -> T
    ) throws -> T {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("PlayerTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let path = directory.appendingPathComponent(name).path

        let video = try VideoEncoder(settings: VideoEncoder.Settings(
            codec: .mpeg4Video, width: 32, height: 32, timescale: 30, keyframeInterval: 5
        ))
        var pictures: [SampleBuffer] = []
        for index in 0..<(hasVideo ? 30 : 0) {
            let picture = PixelBuffer(width: 32, height: 32, format: .i420)
            // One corner changes from picture to picture, so that those
            // between keyframes are coded as changes from the one before.
            picture.withMutablePlane(0) { luma in
                for offset in luma.indices { luma[offset] = 128 }
                for row in 0..<16 {
                    for column in 0..<16 { luma[row * picture.planes[0].bytesPerRow + column] = UInt8(truncatingIfNeeded: index * 8) }
                }
            }
            pictures += try video.encode(picture, presentationTime: MediaTime(value: Int64(index), timescale: 30), keyframe: index % 5 == 0)
        }
        if hasVideo { pictures += try video.finish() }

        let writer = try MediaWriter(url: path)
        let videoTrack = hasVideo ? try writer.addTrack(.video(video.format), timescale: 30) : 0
        var sound: [SampleBuffer] = []
        var audioTrack = 0
        if audio {
            let encoder = try AudioEncoder(settings: AudioEncoder.Settings(codec: .aac, sampleRate: 48000, channelLayout: .stereo))
            let pcm = AudioFormat.linearPCM(sampleRate: 48000, channelLayout: .stereo, layout: .float32)
            for chunk in 0..<10 {
                var bytes: [UInt8] = []
                for frame in 0..<4800 {
                    let value = Float(0.3 * sin(Double(chunk * 4800 + frame) * 0.05))
                    withUnsafeBytes(of: value.bitPattern.littleEndian) { bytes += $0; bytes += $0 }
                }
                sound += try encoder.encode(SampleBuffer(
                    content: .data(BlockBuffer(bytes: bytes)), format: .audio(pcm),
                    timing: SampleTiming(presentationTime: MediaTime(value: Int64(chunk * 4800), timescale: 48000)),
                    sampleCount: 4800, flags: .sync
                ))
            }
            sound += try encoder.finish()
            // AAC's priming packet is timed before zero, which Matroska can't
            // keep: libavformat would move everything later to fit it.
            // An MP4 keeps it, in an edit list, with how long the sound is.
            if !keepsPriming { sound.removeAll { $0.presentationTime < .zero } }
            audioTrack = try writer.addTrack(.audio(encoder.format), timescale: 48000, isDefault: defaultSoundTrack == 0)
            for index in 1..<max(soundTracks, 1) {
                _ = try writer.addTrack(.audio(encoder.format), timescale: 48000, isDefault: defaultSoundTrack == index)
            }
        }
        for picture in pictures { try writer.write(picture, to: videoTrack) }
        for track in audio ? audioTrack..<(audioTrack + max(soundTracks, 1)) : 0..<0 {
            for packet in sound { try writer.write(packet, to: track) }
        }
        try writer.finish()
        return try body(path)
    }

    @Test func decodesAsItsOptionsSay() throws {
        try withMovie(audio: false) { path in
            // No such device: libavcodec decodes in software, and the player
            // plays as it would have.
            let hardware = VideoDecoder.Options(hardware: .vaapi(device: "/nonexistent/renderD128"))
            let clock = ManualClock()
            let player = try Player(url: path, clock: clock, options: Player.Options(videoDecoder: hardware))
            #expect(player.options.videoDecoder.hardware == hardware.hardware)
            #expect(frame(try player.update()) == 0)
            #expect(!player.isHardwareAccelerated)
            #expect((player.picture?.image as? PixelBuffer)?.isInMemory == true)
            player.play()
            clock.now = PlayerTests.seconds(500)
            #expect(frame(try player.update()) == 15)
            // And by default, in software.
            #expect(try Player(url: path).options.videoDecoder.hardware == VideoDecoder.Hardware.none)
        }
    }

    @Test func opensPausedAtTheFirstPicture() throws {
        try withMovie { path in
            let output = TestAudioOutput()
            let player = try Player(url: path, audioOutput: output, clock: ManualClock())
            #expect(player.videoTrack != nil)
            #expect(player.audioTrack != nil)
            #expect(output.format == .linearPCM(sampleRate: 48000, channelLayout: .stereo, layout: .float32))
            #expect(abs(player.duration.seconds - 1) < 0.1)
            #expect(frame(try player.update()) == 0)
            #expect(player.state == .paused)
            #expect(near(player.currentTime, 0))
            // Sound is queued ahead, from the start, and held.
            #expect(output.isPaused)
            #expect(output.queued >= player.options.audioAhead)
            #expect(near(output.enqueued.first?.presentationTime, 0))
        }
    }

    @Test func followsTheSound() throws {
        try withMovie { path in
            let output = TestAudioOutput()
            let player = try Player(url: path, audioOutput: output, clock: ManualClock())
            try player.update()
            player.play()
            #expect(!output.isPaused)
            output.play(Self.seconds(200))
            #expect(frame(try player.update()) == 6)
            #expect(near(player.currentTime, 200))
            // Still queued ahead.
            #expect(output.queued >= player.options.audioAhead)

            player.pause()
            #expect(output.isPaused)
            output.play(Self.seconds(300))
            #expect(frame(try player.update()) == 6)
            #expect(near(player.currentTime, 200))
        }
    }

    @Test func seeks() throws {
        try withMovie { path in
            let output = TestAudioOutput()
            let player = try Player(url: path, audioOutput: output, clock: ManualClock())
            try player.update()
            // Frame 15 is a keyframe; 22 decodes from 20.
            for (time, expected) in [(500, 15), (740, 22), (100, 3)] {
                player.seek(to: Self.seconds(Int64(time)))
                #expect(frame(try player.update()) == expected)
                #expect(near(player.currentTime, Int64(time)))
                // Sound starts there, not at the packet before.
                #expect(near(output.enqueued.first?.presentationTime, Int64(time)))
            }
            #expect(output.flushes == 3)
        }
    }

    @Test func seeksToAKeyframeWithinATolerance() throws {
        try withMovie { path in
            let output = TestAudioOutput()
            let player = try Player(url: path, audioOutput: output, clock: ManualClock())
            try player.update()
            // Frame 22 decodes from the keyframe at 20, 73 milliseconds
            // before: near enough, playback starts there, sound too.
            player.seek(to: Self.seconds(740), toleranceBefore: Self.seconds(200))
            #expect(near(player.currentTime, 740))
            #expect(frame(try player.update()) == 20)
            #expect(near(player.currentTime, 667))
            #expect(near(output.enqueued.first?.presentationTime, 667))
            player.play()
            output.play(Self.seconds(100))
            #expect(frame(try player.update()) == 23)
            #expect(near(player.currentTime, 767))
            player.pause()

            // Too far for the tolerance: exactly, as without one.
            player.seek(to: Self.seconds(740), toleranceBefore: Self.seconds(50))
            #expect(frame(try player.update()) == 22)
            #expect(near(player.currentTime, 740))
            #expect(near(output.enqueued.first?.presentationTime, 740))

            // Any keyframe before will do.
            player.seek(to: Self.seconds(460), toleranceBefore: .positiveInfinity)
            #expect(frame(try player.update()) == 10)
            #expect(near(player.currentTime, 333))

            // A keyframe asked for is where it lands.
            player.seek(to: Self.seconds(500), toleranceBefore: Self.seconds(200))
            #expect(frame(try player.update()) == 15)
            #expect(near(player.currentTime, 500))
            #expect(near(output.enqueued.first?.presentationTime, 500))
        }
    }

    @Test func seeksToAKeyframeByTheHostClock() throws {
        try withMovie(audio: false) { path in
            let clock = ManualClock()
            let player = try Player(url: path, clock: clock)
            player.play()
            player.seek(to: Self.seconds(900), toleranceBefore: Self.seconds(100))
            #expect(frame(try player.update()) == 25)
            #expect(near(player.currentTime, 833))
            clock.now = Self.seconds(100)
            #expect(frame(try player.update()) == 28)
        }
    }

    @Test func soundAloneWithNoOutputEndsByTheHostClock() throws {
        try withMovie(video: false) { path in
            let clock = ManualClock()
            let player = try Player(url: path, clock: clock)
            player.play()
            #expect(try player.update() == nil)
            clock.now = Self.seconds(500)
            try player.update()
            #expect(player.state == .playing)
            #expect(near(player.currentTime, 500))
            clock.now = player.duration + Self.seconds(10)
            try player.update()
            #expect(player.state == .ended)
            // Backward from there, to its start.
            try player.setRate(-1)
            player.play()
            #expect(player.state == .playing)
            clock.now = clock.now + player.duration + Self.seconds(10)
            try player.update()
            #expect(player.state == .ended)
            #expect(player.currentTime == .zero)
        }
    }

    @Test func anEncodersPaddingAtTheEndIsntPlayed() throws {
        try withMovie(named: "movie.mp4", keepsPriming: true) { path in
            let output = TestAudioOutput()
            let player = try Player(url: path, audioOutput: output, clock: ManualClock())
            #expect(player.duration == Self.seconds(1000))
            player.play()
            var given = MediaTime.zero
            for _ in 0..<200 where player.state == .playing {
                try player.update()
                for pcm in output.enqueued { given = given + pcm.duration }
                output.enqueued = []
                output.play(Self.seconds(20))
            }
            #expect(player.state == .ended)
            // The second that was encoded, to the sample, and not the
            // rest of its last packet.
            #expect(given == MediaTime(value: 48000, timescale: 48000))
            #expect(player.currentTime == player.duration)
        }
    }

    @Test func playsTheSoundTrackChosen() throws {
        // Tracks 1, 2 and 3 are sound; the file has the second play.
        try withMovie(soundTracks: 3, defaultSoundTrack: 1) { path in
            #expect(try Player(url: path, audioOutput: TestAudioOutput()).audioTrack?.id == 2)
            let chosen = try Player(url: path, audioOutput: TestAudioOutput(), options: Player.Options(sound: .track(3)))
            #expect(chosen.audioTrack?.id == 3)
            // A track that isn't sound plays none.
            #expect(try Player(url: path, audioOutput: TestAudioOutput(), options: Player.Options(sound: .track(0))).audioTrack == nil)

            let output = TestAudioOutput()
            let silent = try Player(url: path, audioOutput: output, clock: ManualClock(), options: Player.Options(sound: .none))
            #expect(silent.audioTrack == nil)
            silent.play()
            try silent.update()
            #expect(output.enqueued.isEmpty)
        }
    }

    @Test func switchesItsSoundTrackFromWhereItIs() throws {
        try withMovie(soundTracks: 3, defaultSoundTrack: 1) { path in
            let output = TestAudioOutput()
            let clock = ManualClock()
            let player = try Player(url: path, audioOutput: output, clock: clock)
            #expect(player.audioTrack?.id == 2)
            #expect(player.sound == .automatic)
            player.play()
            for _ in 0..<20 {
                try player.update()
                output.play(Self.seconds(20))
            }
            let now = player.currentTime
            #expect(near(now, 400))
            let flushes = output.flushes

            // Another: what was queued of the one before is dropped, and
            // the new one's starts where it was.
            try player.selectSound(.track(3))
            #expect(player.sound == .track(3))
            #expect(player.audioTrack?.id == 3)
            #expect(output.flushes > flushes)
            #expect(!output.isPaused)
            output.enqueued = []
            try player.update()
            #expect(near(output.enqueued.first?.presentationTime, 400))
            #expect(near(player.currentTime, 400))
            #expect(player.state == .playing)

            // None: it plays on by the clock, to its end.
            try player.selectSound(.none)
            #expect(player.audioTrack == nil)
            #expect(output.isPaused)
            output.enqueued = []
            try player.update()
            #expect(output.enqueued.isEmpty)
            #expect(near(player.currentTime, 400))
            clock.now = clock.now + Self.seconds(300)
            try player.update()
            #expect(near(player.currentTime, 700))
            clock.now = clock.now + Self.seconds(400)
            try player.update()
            #expect(player.state == .ended)

            // Chosen at its end, it stays ended; then plays from its start.
            try player.selectSound(.automatic)
            #expect(player.state == .ended)
            #expect(player.audioTrack?.id == 2)
            player.play()
            #expect(player.state == .playing)
            #expect(player.currentTime == .zero)
        }
    }

    @Test func playsToTheEnd() throws {
        try withMovie { path in
            let output = TestAudioOutput()
            let player = try Player(url: path, audioOutput: output, clock: ManualClock())
            player.play()
            var shown: [Int] = []
            for _ in 0..<100 where player.state == .playing {
                if let number = frame(try player.update()), shown.last != number { shown.append(number) }
                output.play(Self.seconds(20))
            }
            #expect(player.state == .ended)
            #expect(shown.first == 0)
            #expect(shown.last == 29)
            #expect(shown == shown.sorted())
            // Playing again starts over.
            player.play()
            #expect(frame(try player.update()) == 0)
        }
    }

    @Test func followsTheHostClockWithoutSound() throws {
        try withMovie(audio: false) { path in
            let clock = ManualClock()
            let player = try Player(url: path, clock: clock)
            #expect(player.audioTrack == nil)
            #expect(frame(try player.update()) == 0)
            player.play()
            clock.now = Self.seconds(400)
            #expect(frame(try player.update()) == 12)
            player.pause()
            clock.now = Self.seconds(900)
            #expect(frame(try player.update()) == 12)
            player.play()
            clock.now = Self.seconds(2000)
            #expect(frame(try player.update()) == 29)
            #expect(player.state == .ended)
        }
    }

    @Test func playsBackwardByTheHostClock() throws {
        try withMovie(audio: false) { path in
            let clock = ManualClock()
            let player = try Player(url: path, clock: clock)
            player.seek(to: Self.seconds(800))
            #expect(frame(try player.update()) == 24)
            try player.setRate(-1)
            #expect(player.rate == -1)
            #expect(player.hasMoreToPlay)
            player.play()
            // As far back as the clock went on: through a keyframe, and
            // pictures coded from those before them.
            for (milliseconds, picture) in [(100, 21), (200, 18), (300, 15), (333, 14), (500, 9)] as [(Int64, Int)] {
                clock.now = Self.seconds(milliseconds)
                #expect(frame(try player.update()) == picture, "at \(milliseconds) ms")
            }
            #expect(near(player.currentTime, 300))
            // Twice as fast, from there.
            try player.setRate(-2)
            clock.now = Self.seconds(600)
            #expect(frame(try player.update()) == 3)
            // Forward again, from there.
            try player.setRate(1)
            #expect(near(player.currentTime, 100))
            clock.now = Self.seconds(800)
            #expect(frame(try player.update()) == 9)
            #expect(player.state == .playing)
            // Backward to its start, where it has ended, and plays no
            // further that way.
            try player.setRate(-1)
            clock.now = Self.seconds(1200)
            #expect(frame(try player.update()) == 0)
            #expect(player.state == .ended)
            #expect(player.currentTime == .zero)
            #expect(!player.hasMoreToPlay)
            // Forward it plays from there.
            try player.setRate(1)
            #expect(player.hasMoreToPlay)
            player.play()
            clock.now = Self.seconds(1400)
            #expect(frame(try player.update()) == 6)
            // Played to its end, there's more to play backward.
            clock.now = Self.seconds(2600)
            try player.update()
            #expect(player.state == .ended)
            #expect(!player.hasMoreToPlay)
            try player.setRate(-1)
            #expect(player.hasMoreToPlay)
            player.play()
            clock.now = Self.seconds(2800)
            #expect(frame(try player.update()) == 24)
        }
    }

    /// MP4 times its pictures in their own units, so a time just short of
    /// a keyframe's is, to the file, the keyframe's.
    @Test func playsBackwardFromJustBeforeAKeyframe() throws {
        try withMovie(audio: false, named: "movie.mp4") { path in
            let clock = ManualClock()
            let player = try Player(url: path, clock: clock)
            player.seek(to: MediaTime(value: 25, timescale: 30) - MediaTime(value: 7, timescale: 1_000_000))
            try player.update()
            try player.setRate(-1)
            player.play()
            #expect(frame(try player.update()) == 24)
            #expect(player.state == .playing)
            clock.now = Self.seconds(100)
            #expect(frame(try player.update()) == 21)
        }
    }

    /// The movie's sound counts its frames, so that which are heard shows.
    @Test func backwardItsSoundIsReversed() throws {
        let movie = try TestMovie(count: 30, soundFrames: 8000)
        let clock = ManualClock()
        let output = TestAudioOutput()
        let player = try Player(source: movie.source, audioOutput: output, clock: clock)
        player.seek(to: Self.seconds(800))
        try player.update()
        try player.setRate(-1)
        output.enqueued = []
        player.play()
        #expect(try TestMovie.number(player.update()) == 24)
        var heard = output.enqueued.flatMap { TestMovie.numbers($0) }
        #expect(heard.count >= 4000)
        #expect(heard == Array((0..<heard.count).map { 6400 - $0 }))
        // Time follows it.
        clock.now = Self.seconds(5000)
        output.play(Self.seconds(300))
        #expect(near(player.currentTime, 500))
        #expect(try TestMovie.number(player.update()) == 15)
        output.play(Self.seconds(100))
        #expect(try TestMovie.number(player.update()) == 12)
        // To its start, all of it.
        output.play(Self.seconds(400))
        try player.update()
        clock.now = Self.seconds(5001)
        #expect(try TestMovie.number(player.update()) == 0)
        #expect(player.state == .ended && player.currentTime == .zero && !player.hasMoreToPlay)
        // Forward again, it's heard from there.
        try player.setRate(1)
        player.play()
        try player.update()
        heard = output.enqueued.flatMap { TestMovie.numbers($0) }
        #expect(heard.prefix(100) == Array(1...100)[...])
    }

    @Test func backwardItsSoundGoesAtItsRate() throws {
        try withMovie { path in
            let output = TestAudioOutput()
            let player = try Player(url: path, audioOutput: output, clock: ManualClock())
            player.seek(to: Self.seconds(900))
            try player.setRate(-2)
            player.play()
            try player.update()
            output.play(Self.seconds(200))
            #expect(abs(player.currentTime.seconds - 0.5) < 0.01)
            #expect(frame(try player.update()) == 15)
            // Slower from there, and with its pitch going down.
            try player.setPreservesPitch(false)
            try player.setRate(-0.5)
            #expect(!player.preservesPitch)
            #expect(abs(player.currentTime.seconds - 0.5) < 0.01)
            try player.update()
            output.play(Self.seconds(200))
            #expect(abs(player.currentTime.seconds - 0.4) < 0.01)
            // Paused, it stays.
            player.pause()
            output.play(Self.seconds(200))
            #expect(abs(player.currentTime.seconds - 0.4) < 0.01)
            // Sought, its sound is from there.
            player.seek(to: Self.seconds(300))
            #expect(player.currentTime == Self.seconds(300))
            player.play()
            try player.update()
            #expect(output.queued.seconds > 0.55)
            output.play(Self.seconds(100))
            #expect(abs(player.currentTime.seconds - 0.25) < 0.01)
        }
    }

    @Test func itsPitchGoesWithItsRateWhereAsked() throws {
        try withMovie { path in
            /// How often the sound queued rises through zero.
            func pitch(preservesPitch: Bool) throws -> Double {
                let output = TestAudioOutput()
                let player = try Player(url: path, audioOutput: output, options: .init(preservesPitch: preservesPitch))
                #expect(player.preservesPitch == preservesPitch)
                try player.setRate(2)
                try player.update()
                let samples = output.enqueued.flatMap { pcm in
                    pcm.data!.withUnsafeBytes { bytes in stride(from: 0, to: bytes.count, by: 8).map { bytes.loadUnaligned(fromByteOffset: $0, as: Float.self) } }
                }.dropFirst(4000)
                let rises = zip(samples, samples.dropFirst()).filter { $0 < 0 && $1 >= 0 }.count
                return Double(rises) * 48000 / Double(samples.count)
            }
            let tone = 0.05 * 48000 / (2 * Double.pi)
            let (kept, changed) = (try pitch(preservesPitch: true), try pitch(preservesPitch: false))
            #expect(abs(kept - tone) < tone * 0.05)
            #expect(abs(changed - tone * 2) < tone * 0.05)
        }
    }

    @Test func playsFasterAndSlowerByTheHostClock() throws {
        try withMovie(audio: false) { path in
            let clock = ManualClock()
            let player = try Player(url: path, clock: clock)
            #expect(player.rate == 1)
            try player.setRate(2)
            #expect(player.rate == 2)
            #expect(frame(try player.update()) == 0)
            player.play()
            // Twice as far in the media as the clock went.
            clock.now = Self.seconds(200)
            #expect(frame(try player.update()) == 12)
            #expect(near(player.currentTime, 400))
            // From there, half as far.
            try player.setRate(0.5)
            #expect(near(player.currentTime, 400))
            clock.now = Self.seconds(600)
            #expect(frame(try player.update()) == 18)
            #expect(near(player.currentTime, 600))
            // Paused, the rate is kept, and time stays.
            player.pause()
            try player.setRate(4)
            clock.now = Self.seconds(900)
            #expect(near(player.currentTime, 600))
            player.play()
            clock.now = Self.seconds(950)
            #expect(near(player.currentTime, 800))
            // Rates it can't play are brought to those it can.
            try player.setRate(100)
            #expect(player.rate == 32)
            try player.setRate(0.001)
            #expect(player.rate == 1.0 / 32)
        }
    }

    @Test func followsTheSoundAtARate() throws {
        try withMovie { path in
            let output = TestAudioOutput()
            let clock = ManualClock()
            let player = try Player(url: path, audioOutput: output, clock: clock)
            try player.setRate(2)
            try player.update()
            player.play()
            // A tenth of a second of the output's sound is two of the
            // media's.
            output.play(Self.seconds(100))
            #expect(frame(try player.update()) == 6)
            #expect(near(player.currentTime, 200))
            // Still queued ahead, as the output plays it: the rest of the
            // file's second, which lasts half as long.
            #expect(output.queued.seconds > 0.35)

            // To the end: about half a second of sound in all. The host's
            // clock goes on from where the sound runs out, a little before
            // or after the last picture's end.
            var played = 0.1
            var shown: [Int] = []
            for _ in 0..<200 where player.state == .playing {
                if let number = frame(try player.update()), shown.last != number { shown.append(number) }
                let before = output.queued
                output.play(Self.seconds(10))
                clock.now = clock.now + Self.seconds(10)
                played += (before - output.queued).seconds
            }
            #expect(player.state == .ended)
            #expect(shown.last == 29)
            #expect(shown == shown.sorted())
            #expect(abs(played - 0.5) < 0.06, "\(played) seconds of sound")
        }
    }

    @Test func changesItsRateWhileItPlays() throws {
        try withMovie { path in
            let output = TestAudioOutput()
            let player = try Player(url: path, audioOutput: output, clock: ManualClock())
            try player.update()
            player.play()
            output.play(Self.seconds(200))
            try player.update()
            #expect(near(player.currentTime, 200))

            // The sound queued is queued again, from where it is, to last
            // half as long.
            let queuedBefore = output.queued
            try player.setRate(2)
            #expect(output.flushes == 1)
            #expect(!output.isPaused)
            #expect(abs(player.currentTime.seconds - 0.2) < 0.005, "\(player.currentTime.seconds)")
            try player.update()
            #expect(output.queued.seconds > 0.3)
            #expect(output.queued.seconds < queuedBefore.seconds + 0.3)
            output.play(Self.seconds(100))
            #expect(abs(player.currentTime.seconds - 0.4) < 0.005, "\(player.currentTime.seconds)")
            #expect(frame(try player.update()) == 12)

            // And again at its own rate, as it was decoded.
            try player.setRate(1)
            #expect(output.flushes == 2)
            #expect(abs(player.currentTime.seconds - 0.4) < 0.005, "\(player.currentTime.seconds)")
            try player.update()
            output.play(Self.seconds(100))
            #expect(abs(player.currentTime.seconds - 0.5) < 0.005, "\(player.currentTime.seconds)")
            #expect(frame(try player.update()) == 15)

            // A seek keeps the rate.
            try player.setRate(0.5)
            player.seek(to: Self.seconds(600))
            #expect(frame(try player.update()) == 18)
            #expect(near(player.currentTime, 600))
            output.play(Self.seconds(100))
            #expect(abs(player.currentTime.seconds - 0.65) < 0.005, "\(player.currentTime.seconds)")
        }
    }

    @Test func tellsWhenItsSoundRunsToItsEnd() throws {
        try withMovie { path in
            let output = TestAudioOutput()
            let player = try Player(url: path, audioOutput: output)
            #expect(!player.soundRunsToItsEnd)
            player.play()
            // Not while there's more to read; then, with the last of the
            // sound queued and still to play, until it has ended.
            var told = 0
            for _ in 0..<200 where player.state == .playing {
                try player.update()
                if player.soundRunsToItsEnd {
                    told += 1
                    #expect(output.queued > .zero || told > 1)
                    #expect(player.currentTime.seconds > 0.4)
                }
                output.play(PlayerTests.seconds(10))
            }
            #expect(player.state == .ended)
            #expect(told > 10)
            #expect(!player.soundRunsToItsEnd)
        }
        // Without sound, there's none to follow.
        try withMovie(audio: false) { path in
            let clock = ManualClock()
            let player = try Player(url: path, clock: clock)
            player.play()
            clock.now = PlayerTests.seconds(990)
            try player.update()
            #expect(!player.soundRunsToItsEnd)
        }
    }

    @Test func tellsTheOutputHowLoud() throws {
        try withMovie { path in
            let output = TestAudioOutput()
            let player = try Player(url: path, audioOutput: output)
            // As the media has it, whatever the output was at.
            #expect(player.volume == 1)
            #expect(!player.isMuted)
            #expect(output.gain == 1)

            player.volume = 0.25
            #expect(output.gain == 0.25)
            player.isMuted = true
            #expect(output.gain == 0)
            // The volume is kept, muted, and set, for when it isn't.
            #expect(player.volume == 0.25)
            player.volume = 0.5
            #expect(output.gain == 0)
            player.isMuted = false
            #expect(output.gain == 0.5)

            // No louder than the media, and no less than silent.
            player.volume = 2
            #expect(player.volume == 1)
            #expect(output.gain == 1)
            player.volume = -1
            #expect(player.volume == 0)
            player.volume = .nan
            #expect(player.volume == 0)

            // What's queued is as it was decoded: the output's to make
            // quieter as it plays.
            try player.update()
            #expect(!output.enqueued.isEmpty)
        }
        // Without sound there's nothing to tell.
        try withMovie(audio: false) { path in
            let player = try Player(url: path, clock: ManualClock())
            player.volume = 0.5
            player.isMuted = true
            #expect(player.volume == 0.5)
            #expect(player.isMuted)
        }
    }

    @Test func playsNoSoundWithoutAnOutput() throws {
        try withMovie { path in
            let player = try Player(url: path, clock: ManualClock())
            #expect(player.videoTrack != nil)
            #expect(player.audioTrack == nil)
            #expect(frame(try player.update()) == 0)
        }
    }

    @Test func refusesWhatItCantOpen() {
        #expect(throws: (any Error).self) {
            try Player(url: "/nonexistent/movie.mkv")
        }
    }
}
