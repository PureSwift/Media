import AudioCodec
import Foundation
import MediaCore
import MediaFiles
import PixelBuffers
import Testing
import VideoCodec

/// A second of video in an MP4 file of its own, which Apple's AVFoundation
/// opens as this package's does: 30 pictures a second, 64 by 32, MPEG-4,
/// a keyframe every five, and no sound unless asked for, so that it plays
/// the same with no device to play to. With sound, it has a second of a
/// quiet tone in stereo AAC, at 48 kHz, and with that only, no pictures.
/// Given languages, it has a track of sound in each, the first the one the
/// file has play.
final class ConformanceMovie: Sendable {

    let url: URL

    private let directory: URL

    /// Encodes it off the main actor, which the players' tests share: holding
    /// it up would have one miss what another's player does.
    nonisolated init(video: Bool = true, sound: Bool = false, languages: [String] = []) async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("AVFoundationConformanceTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        url = directory.appendingPathComponent("movie.mp4")

        let writer = try MediaWriter(url: url.path)
        var samples: [SampleBuffer] = []
        var track = 0
        if video {
            let encoder = try VideoEncoder(settings: VideoEncoder.Settings(
                codec: .mpeg4Video, width: 64, height: 32, timescale: 30, keyframeInterval: 5
            ))
            for index in 0..<30 {
                let picture = PixelBuffer(width: 64, height: 32, format: .i420)
                picture.withMutablePlane(0) { luma in
                    _ = luma.initializeMemory(as: UInt8.self, repeating: UInt8(index * 8))
                }
                samples += try encoder.encode(picture, presentationTime: MediaTime(value: Int64(index), timescale: 30), keyframe: index % 5 == 0)
            }
            samples += try encoder.finish()
            track = try writer.addTrack(.video(encoder.format), timescale: 30)
        }
        var packets: [SampleBuffer] = []
        var soundTracks: [Int] = []
        if sound || !languages.isEmpty {
            let encoder = try AudioEncoder(settings: AudioEncoder.Settings(codec: .aac, sampleRate: 48000, channelLayout: .stereo))
            let pcm = AudioFormat.linearPCM(sampleRate: 48000, channelLayout: .stereo, layout: .float32)
            for chunk in 0..<10 {
                var bytes: [UInt8] = []
                for frame in 0..<4800 {
                    let value = Float(0.05 * sin(Double(chunk * 4800 + frame) * 0.05))
                    withUnsafeBytes(of: value.bitPattern.littleEndian) {
                        bytes += $0
                        bytes += $0
                    }
                }
                packets += try encoder.encode(SampleBuffer(
                    content: .data(BlockBuffer(bytes: bytes)), format: .audio(pcm),
                    timing: SampleTiming(presentationTime: MediaTime(value: Int64(chunk * 4800), timescale: 48000)),
                    sampleCount: 4800, flags: .sync
                ))
            }
            // With AAC's priming packet, timed before zero, which MP4
            // keeps, in an edit list.
            packets += try encoder.finish()
            if languages.isEmpty {
                soundTracks = [try writer.addTrack(.audio(encoder.format), timescale: 48000)]
            } else {
                for (index, language) in languages.enumerated() {
                    soundTracks.append(try writer.addTrack(.audio(encoder.format), timescale: 48000, language: language, isDefault: index == 0))
                }
            }
        }
        for sample in samples { try writer.write(sample, to: track) }
        for soundTrack in soundTracks {
            for packet in packets { try writer.write(packet, to: soundTrack) }
        }
        try writer.finish()
    }

    deinit {
        try? FileManager.default.removeItem(at: directory)
    }

    /// A file that isn't there.
    static let missing = URL(fileURLWithPath: "/nonexistent/movie.mp4")
}

/// A value several threads share.
final class Shared<Value>: @unchecked Sendable {

    private let lock = NSLock()

    private var stored: Value

    init(_ value: Value) {
        stored = value
    }

    var value: Value {
        lock.lock()
        defer { lock.unlock() }
        return stored
    }

    func update(_ body: (inout Value) -> Void) {
        lock.lock()
        defer { lock.unlock() }
        body(&stored)
    }
}

/// Waits until `condition` holds, and returns whether it did in time.
@MainActor
func eventually(within seconds: Double = 10, _ condition: () -> Bool) async -> Bool {
    let end = Date(timeIntervalSinceNow: seconds)
    while !condition() {
        guard Date() < end else { return false }
        try? await Task.sleep(nanoseconds: 5_000_000)
    }
    return true
}

/// Lets `seconds` pass.
func wait(_ seconds: Double) async {
    try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
}

/// Checks what Apple's player does and this package's doesn't yet: on
/// Linux the difference is a known issue, which fails once it's gone, so
/// that this is taken out when the two agree.
@MainActor
func knownDifference(_ difference: Comment, _ body: @MainActor () async -> Void) async {
    #if os(Linux)
    await withKnownIssue(difference) { await body() }
    #else
    await body()
    #endif
}
