import Foundation
import MediaCore
import MediaFiles
import MediaPlayback
import MediaSDL
import Testing

/// Plays through SDL's dummy driver, which takes sound as fast as a device
/// would, and plays it nowhere.
@Suite(.serialized) struct SDLAudioOutputTests {

    init() {
        setenv("SDL_AUDIO_DRIVER", "dummy", 1)
    }

    private let format = AudioFormat.linearPCM(sampleRate: 48000, channelLayout: .stereo, layout: .float32)

    /// `seconds` of silence in the format.
    private func silence(_ seconds: Double) -> SampleBuffer {
        let frames = Int(seconds * 48000)
        return SampleBuffer(
            content: .data(BlockBuffer(bytes: [UInt8](repeating: 0, count: frames * 8))),
            format: .audio(format),
            timing: SampleTiming(presentationTime: .zero, duration: MediaTime(value: Int64(frames), timescale: 48000)),
            sampleCount: frames, flags: .sync
        )
    }

    @Test func holdsWhatsQueuedWhilePaused() throws {
        let output = try SDLAudioOutput()
        try output.open(format)
        #expect(output.isPaused)
        try output.enqueue(silence(0.5))
        #expect(output.queuedDuration == MediaTime(value: 24000, timescale: 48000))
        Thread.sleep(forTimeInterval: 0.15)
        #expect(output.queuedDuration == MediaTime(value: 24000, timescale: 48000))
        output.flush()
        #expect(output.queuedDuration == .zero)
    }

    @Test func keepsItsGain() throws {
        let output = try SDLAudioOutput()
        #expect(output.gain == 1)
        // Set before there's a stream, and kept by the one opened.
        output.gain = 0.25
        try output.open(format)
        #expect(output.gain == 0.25)
        output.gain = 0
        #expect(output.gain == 0)
        // Still taken, and played, silent.
        try output.enqueue(silence(0.1))
        #expect(output.queuedDuration == MediaTime(value: 4800, timescale: 48000))
        output.gain = -1
        #expect(output.gain == 0)
        // A stream opened again is as loud.
        output.gain = 0.5
        try output.open(format)
        #expect(output.gain == 0.5)
    }

    @Test func playsWhenResumed() throws {
        let output = try SDLAudioOutput()
        try output.open(format)
        try output.enqueue(silence(1))
        output.isPaused = false
        // The device may start late on a busy machine.
        var waited = 0.0
        while output.queuedDuration.seconds > 0.9, waited < 3 {
            Thread.sleep(forTimeInterval: 0.05)
            waited += 0.05
        }
        let left = output.queuedDuration.seconds
        #expect(left <= 0.9)
        #expect(left > 0.2)
        output.isPaused = true
        Thread.sleep(forTimeInterval: 0.1)
        let held = output.queuedDuration.seconds
        Thread.sleep(forTimeInterval: 0.15)
        #expect(output.queuedDuration.seconds == held)
    }

    /// The device has one rate, so SDL changes that of one of the two.
    @Test func playsOutAtAnyRate() throws {
        let outputs = try [44100, 48000].map { rate in
            let output = try SDLAudioOutput()
            let format = AudioFormat.linearPCM(sampleRate: Double(rate), channelLayout: .stereo, layout: .float32)
            try output.open(format)
            try output.enqueue(SampleBuffer(
                content: .data(BlockBuffer(bytes: [UInt8](repeating: 0, count: rate / 10 * 8))), format: .audio(format),
                timing: SampleTiming(presentationTime: .zero, duration: MediaTime(value: Int64(rate / 10), timescale: Int32(rate))),
                sampleCount: rate / 10, flags: .sync
            ))
            #expect(output.queuedDuration == MediaTime(value: Int64(rate / 10), timescale: Int32(rate)))
            return output
        }
        for output in outputs { output.isPaused = false }
        let started = Date()
        while outputs.contains(where: { $0.queuedDuration > .zero }), Date().timeIntervalSince(started) < 3 {
            Thread.sleep(forTimeInterval: 0.02)
        }
        #expect(outputs.allSatisfy { $0.queuedDuration == .zero })
    }

    @Test func refusesWhatSDLCantPlay() throws {
        let output = try SDLAudioOutput()
        #expect(throws: SDLAudioOutput.Error.notOpen) { try output.enqueue(silence(0.1)) }
        let planar = AudioFormat.linearPCM(sampleRate: 48000, channelLayout: .stereo,
                                           layout: PCMLayout(sampleType: .float, bitsPerSample: 32, isInterleaved: false))
        #expect(throws: SDLAudioOutput.Error.self) { try output.open(planar) }
        let deep = AudioFormat.linearPCM(sampleRate: 48000, channelLayout: .stereo, layout: PCMLayout(sampleType: .float, bitsPerSample: 64))
        #expect(throws: SDLAudioOutput.Error.self) { try output.open(deep) }
    }

    @Test func playsAPlayersSound() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("SDLAudioOutputTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let path = directory.appendingPathComponent("tone.wav").path
        let pcm = AudioFormat.linearPCM(sampleRate: 48000, channelLayout: .stereo, layout: .int16)
        let writer = try MediaWriter(url: path)
        let track = try writer.addTrack(.audio(pcm), timescale: 48000)
        // Three seconds: long enough that a busy machine doesn't reach the end.
        for chunk in 0..<30 {
            try writer.write(SampleBuffer(
                content: .data(BlockBuffer(bytes: [UInt8](repeating: 0, count: 4800 * 4))), format: .audio(pcm),
                timing: SampleTiming(presentationTime: MediaTime(value: Int64(chunk * 4800), timescale: 48000),
                                     duration: MediaTime(value: 4800, timescale: 48000)),
                sampleCount: 4800, flags: .sync
            ), to: track)
        }
        try writer.finish()

        let output = try SDLAudioOutput()
        let player = try Player(url: path, audioOutput: output)
        #expect(player.audioTrack != nil)
        try player.update()
        #expect(player.currentTime.seconds < 0.01)
        player.play()
        let started = Date()
        // Until a fifth of a second has played, by the sound; the device
        // may start late, and the thread sleep long, on a busy machine.
        while player.currentTime.seconds <= 0.2, Date().timeIntervalSince(started) < 3 {
            Thread.sleep(forTimeInterval: 0.02)
            try player.update()
        }
        let played = player.currentTime.seconds
        #expect(played > 0.2)
        // No faster than the device takes it: the time that has passed, and
        // the device's own buffer.
        #expect(played <= Date().timeIntervalSince(started) + 0.1)
        #expect(output.queuedDuration >= MediaTime(value: 1, timescale: 4))
        // And held where it is, paused.
        player.pause()
        Thread.sleep(forTimeInterval: 0.1)
        let held = player.currentTime
        Thread.sleep(forTimeInterval: 0.15)
        #expect(player.currentTime == held)

        // At twice the rate, the device takes half as much sound for the
        // same of the file: no more than twice the time that has passed,
        // and the device's own buffer.
        try player.setRate(2)
        #expect(abs(player.currentTime.seconds - held.seconds) < 0.02)
        player.play()
        let resumed = Date()
        while player.currentTime.seconds <= held.seconds + 0.6, Date().timeIntervalSince(resumed) < 3 {
            Thread.sleep(forTimeInterval: 0.02)
            try player.update()
        }
        let advanced = player.currentTime.seconds - held.seconds
        #expect(advanced > 0.6)
        #expect(advanced <= 2 * Date().timeIntervalSince(resumed) + 0.2)
        player.pause()
    }
}
