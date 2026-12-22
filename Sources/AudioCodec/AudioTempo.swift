import CFFmpeg
import CFFmpegFilter
import MediaCore

/// Makes PCM play faster or slower without changing its pitch, with
/// libavfilter's atempo: sound at twice the rate lasts half as long, and
/// voices in it sound as they did. Or, where asked, its pitch goes with its
/// rate, as a tape's: at twice the rate, an octave up.
///
/// It takes interleaved 32-bit float PCM, as a player sends its output, and
/// holds a little back as it works: `finish` gives the last of it.
public final class AudioTempo {

    /// The rates it takes: a thirty-second as fast, to thirty-two times.
    public static let rates: ClosedRange<Double> = (1.0 / 32)...32

    public let sampleRate: Int

    public let channelCount: Int

    /// How much faster the sound it makes plays.
    public let rate: Double

    /// Whether the sound keeps its pitch.
    public let preservesPitch: Bool

    /// What keeps the pitch; nil when it isn't kept.
    private var graph: UnsafeMutablePointer<CFFmpegTempo>?

    /// What doesn't: PCM at the rate's times the sample rate, taken to the
    /// sample rate.
    private var resampler: Resampler?

    /// Throws for a rate outside `rates`, PCM with no channels or rate, and
    /// a libavfilter without atempo.
    public init(sampleRate: Int, channelCount: Int, rate: Double, preservesPitch: Bool = true) throws {
        guard AudioTempo.rates.contains(rate), sampleRate > 0, channelCount > 0 else { throw AudioCodecError.mismatchedAudio }
        if preservesPitch {
            var error: Int32 = 0
            graph = cffmpeg_tempo_create(Int32(clamping: sampleRate), Int32(clamping: channelCount), rate, &error)
            guard graph != nil else { throw AudioCodecError.ffmpeg(error) }
        } else {
            // Only their ratio counts: larger where the rate would round
            // to a whole number of samples too coarsely.
            let scale = rate < 1 ? 32.0 : 1
            let format = { (rate: Double) in
                Resampler.Format(sampleFormat: AV_SAMPLE_FMT_FLT, sampleRate: Int32(clamping: Int(rate.rounded())), channelCount: Int32(clamping: channelCount))
            }
            resampler = try Resampler(from: format(Double(sampleRate) * rate * scale), to: format(Double(sampleRate) * scale))
        }
        self.preservesPitch = preservesPitch
        self.sampleRate = sampleRate
        self.channelCount = channelCount
        self.rate = rate
    }

    deinit {
        cffmpeg_tempo_free(graph)
    }

    private var bytesPerFrame: Int { channelCount * MemoryLayout<Float>.size }

    /// Takes interleaved float PCM, whole frames of it, and returns what
    /// it has made so far: about `1 / rate` as much, in time.
    public func process(_ pcm: BlockBuffer) throws -> BlockBuffer {
        guard pcm.count % bytesPerFrame == 0 else { throw AudioCodecError.mismatchedAudio }
        let frames = pcm.count / bytesPerFrame
        guard frames > 0 else { return BlockBuffer() }
        if let resampler {
            return try pcm.withUnsafeBytes { bytes in
                BlockBuffer(bytes: try resampler.convert([bytes.baseAddress?.assumingMemoryBound(to: UInt8.self)], frames: frames).bytes)
            }
        }
        try pcm.withUnsafeBytes { bytes in
            // A copy where the bytes aren't aligned as floats are.
            if Int(bitPattern: bytes.baseAddress) % MemoryLayout<Float>.alignment == 0 {
                _ = try check(cffmpeg_tempo_give(graph, bytes.baseAddress?.assumingMemoryBound(to: Float.self), Int32(clamping: frames)))
            } else {
                let aligned = [Float](unsafeUninitializedCapacity: frames * channelCount) { floats, count in
                    UnsafeMutableRawBufferPointer(floats).copyMemory(from: bytes)
                    count = frames * channelCount
                }
                _ = try check(cffmpeg_tempo_give(graph, aligned, Int32(clamping: frames)))
            }
        }
        return try taken()
    }

    /// The last of the sound, which it held back. Nothing more is taken
    /// after it.
    public func finish() throws -> BlockBuffer {
        if let resampler { return BlockBuffer(bytes: try resampler.convert([], frames: 0).bytes) }
        _ = try check(cffmpeg_tempo_give(graph, nil, 0))
        return try taken()
    }

    /// All the PCM the graph has made.
    private func taken() throws -> BlockBuffer {
        var bytes: [UInt8] = []
        while true {
            let frames = Int(try check(cffmpeg_tempo_take(graph)))
            guard frames > 0, let samples = cffmpeg_tempo_samples(graph) else { break }
            bytes += UnsafeRawBufferPointer(start: samples, count: frames * bytesPerFrame)
        }
        return BlockBuffer(bytes: bytes)
    }
}
