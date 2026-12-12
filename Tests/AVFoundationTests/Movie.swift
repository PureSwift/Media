import AudioCodec
import Foundation
import MediaCore
import MediaFiles
import MediaPlayback
import PixelBuffers
import VideoCodec

/// A second of video in a Matroska file of its own: 30 pictures a second,
/// 64 by 32 unless told, each a flat gray whose luma is eight times its
/// number, or only the block at its middle, where told, which leaves the
/// pictures between keyframes coded from the one before. MPEG-4 unless told;
/// it throws for a codec with no encoder here.
///
/// Given colors, every picture is the same instead: an upright stripe of
/// each, side by side, in the matrix and range the movie says it's in.
///
/// With sound, where told: a second of a tone as AAC, in stereo, or in
/// mono; and where told, a second track of it twice as loud, which the
/// file doesn't have play.
final class Movie {

    /// A color as video has it: luma, and the two differences from it.
    struct YUV: Hashable, Sendable {
        var y: UInt8
        var u: UInt8
        var v: UInt8
    }

    /// Colors far from gray, which each matrix makes another RGB of, with a
    /// gray and the two ends of video's range.
    static let stripes = [
        YUV(y: 81, u: 90, v: 240), YUV(y: 145, u: 54, v: 34), YUV(y: 41, u: 240, v: 110),
        YUV(y: 126, u: 128, v: 128), YUV(y: 16, u: 128, v: 128), YUV(y: 235, u: 128, v: 128),
    ]

    /// A picture of stripes, as the movie's are before they're encoded.
    static func picture(of stripes: [YUV], width: Int, height: Int, color: ColorInfo) -> PixelBuffer {
        let picture = PixelBuffer(width: width, height: height, format: .i420, color: color)
        for (index, plane) in picture.planes.enumerated() {
            picture.withMutablePlane(index) { bytes in
                for row in 0..<plane.height {
                    for column in 0..<plane.width {
                        let stripe = stripes[min(column * stripes.count / plane.width, stripes.count - 1)]
                        bytes[row * plane.bytesPerRow + column] = [stripe.y, stripe.u, stripe.v][index]
                    }
                }
            }
        }
        return picture
    }

    /// Where a stripe's middle is, across a picture so wide.
    static func middle(ofStripe index: Int, of count: Int, width: Int) -> Int {
        (index * 2 + 1) * width / (count * 2)
    }

    let url: URL

    private let directory: URL

    init(
        codec: CodecType = .mpeg4Video, width: Int = 64, height: Int = 32,
        color: ColorInfo = .bt709, stripes: [YUV]? = nil, onlyTheMiddleChanges: Bool = false,
        sound: Bool = false, mono: Bool = false, louderSecondSound: Bool = false
    ) throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("AVFoundationTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        url = directory.appendingPathComponent("movie.mkv")

        let encoder = try VideoEncoder(settings: VideoEncoder.Settings(
            codec: codec, width: width, height: height, timescale: 30, color: color, keyframeInterval: 5
        ))
        var samples: [SampleBuffer] = []
        for index in 0..<30 {
            let picture: PixelBuffer
            if let stripes {
                picture = Movie.picture(of: stripes, width: width, height: height, color: color)
            } else {
                picture = PixelBuffer(width: width, height: height, format: .i420)
                picture.withMutablePlane(0) { luma in
                    guard onlyTheMiddleChanges else {
                        _ = luma.initializeMemory(as: UInt8.self, repeating: UInt8(index * 8))
                        return
                    }
                    // The block right and below of the middle, which holds
                    // the middle pixel: the rest stays, so pictures between
                    // keyframes are coded from the one before.
                    _ = luma.initializeMemory(as: UInt8.self, repeating: 128)
                    let stride = picture.planes[0].bytesPerRow
                    for row in (height / 2)..<min(height / 2 + 16, height) {
                        for column in (width / 2)..<min(width / 2 + 16, width) {
                            luma[row * stride + column] = UInt8(index * 8)
                        }
                    }
                }
            }
            samples += try encoder.encode(picture, presentationTime: MediaTime(value: Int64(index), timescale: 30), keyframe: index % 5 == 0)
        }
        samples += try encoder.finish()

        let writer = try MediaWriter(url: url.path)
        let track = try writer.addTrack(.video(encoder.format), timescale: 30)
        var sounds: [(track: Int, packets: [SampleBuffer])] = []
        for louder in sound ? (louderSecondSound ? [false, true] : [false]) : [] {
            var packets: [SampleBuffer] = []
            let layout: ChannelLayout = mono ? .mono : .stereo
            let encoder = try AudioEncoder(settings: AudioEncoder.Settings(codec: .aac, sampleRate: 48000, channelLayout: layout))
            let pcm = AudioFormat.linearPCM(sampleRate: 48000, channelLayout: layout, layout: .float32)
            for chunk in 0..<10 {
                var bytes: [UInt8] = []
                for frame in 0..<4800 {
                    let value = Float((louder ? 2 : 1) * Movie.loudness * sin(Double(chunk * 4800 + frame) * 0.05))
                    withUnsafeBytes(of: value.bitPattern.littleEndian) {
                        bytes += $0
                        if !mono { bytes += $0 }
                    }
                }
                packets += try encoder.encode(SampleBuffer(
                    content: .data(BlockBuffer(bytes: bytes)), format: .audio(pcm),
                    timing: SampleTiming(presentationTime: MediaTime(value: Int64(chunk * 4800), timescale: 48000)),
                    sampleCount: 4800, flags: .sync
                ))
            }
            packets += try encoder.finish()
            // AAC's priming packet is timed before zero, which Matroska
            // can't keep: libavformat would move everything later to fit.
            packets.removeAll { $0.presentationTime < .zero }
            sounds.append((try writer.addTrack(.audio(encoder.format), timescale: 48000, isDefault: !louder), packets))
        }
        for sample in samples { try writer.write(sample, to: track) }
        for (soundTrack, packets) in sounds {
            for packet in packets { try writer.write(packet, to: soundTrack) }
        }
        try writer.finish()
    }

    deinit {
        try? FileManager.default.removeItem(at: directory)
    }

    /// How loud the tone is at its loudest, of 1.
    static let loudness = 0.3

    /// The gray a picture is shown as: its luma, from video range.
    static func gray(ofFrame index: Int) -> Int {
        min(max((index * 8 - 16) * 255 / 219, 0), 255)
    }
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
func eventually(
    isolation: isolated (any Actor)? = #isolation,
    within seconds: Double = 10,
    _ condition: () -> Bool
) async -> Bool {
    let end = Date(timeIntervalSinceNow: seconds)
    while !condition() {
        guard Date() < end else { return false }
        try? await Task.sleep(nanoseconds: 2_000_000)
    }
    return true
}

/// Takes a player's sound in place of a device: plays it nowhere, as fast
/// as a device would, and keeps how much it was given, and how loud.
final class HeardOutput: AudioOutput, @unchecked Sendable {

    private let lock = NSLock()

    private var format: AudioFormat?
    private var queued: Double = 0
    private var drained = Date()
    private var paused = true
    private var loudness: Double = 1
    private var given: Double = 0
    private var loudest: Float = 0
    private var opened = 0
    private var dry = false
    private var silences = 0

    /// How many seconds of sound it has played, or has still to.
    var seconds: Double {
        lock.withLock { given }
    }

    /// The loudest sample it was given, before its gain.
    var peak: Float {
        lock.withLock { loudest }
    }

    /// How many times it was opened.
    var opens: Int {
        lock.withLock { opened }
    }

    /// How many times it had nothing to play, playing, and was then given
    /// more: the gaps in what was heard.
    var gaps: Int {
        lock.withLock { silences }
    }

    func open(_ format: AudioFormat) throws {
        lock.withLock {
            self.format = format
            opened += 1
        }
    }

    func enqueue(_ pcm: SampleBuffer) throws {
        lock.withLock {
            drain()
            if dry { silences += 1 }
            dry = false
            queued += pcm.duration.seconds
            given += pcm.duration.seconds
            pcm.data?.withUnsafeBytes { bytes in
                for offset in stride(from: 0, to: bytes.count - 3, by: 4) {
                    let sample = Float(bitPattern: UInt32(littleEndian: bytes.loadUnaligned(fromByteOffset: offset, as: UInt32.self)))
                    loudest = max(loudest, abs(sample))
                }
            }
        }
    }

    var queuedDuration: MediaTime {
        lock.withLock {
            drain()
            return MediaTime(seconds: queued, timescale: 48000)
        }
    }

    var isPaused: Bool {
        get { lock.withLock { paused } }
        set {
            lock.withLock {
                drain()
                paused = newValue
            }
        }
    }

    var gain: Double {
        get { lock.withLock { loudness } }
        set { lock.withLock { loudness = newValue } }
    }

    /// What's dropped wasn't played: not counted.
    func flush() {
        lock.withLock {
            drain()
            given -= queued
            queued = 0
            dry = false
        }
    }

    /// Plays what's queued for as long as it's been since it last did.
    private func drain() {
        let now = Date()
        if !paused, queued > 0 {
            queued -= now.timeIntervalSince(drained)
            if queued <= 0 {
                queued = 0
                dry = true
            }
        }
        drained = now
    }
}
