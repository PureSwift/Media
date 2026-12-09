import CFFmpegFilter
import MediaCore

/// Makes PCM play faster or slower without changing its pitch, with
/// libavfilter's atempo: sound at twice the rate lasts half as long, and
/// voices in it sound as they did.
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

    private var graph: UnsafeMutablePointer<CFFmpegTempo>?

    /// Throws for a rate outside `rates`, PCM with no channels or rate, and
    /// a libavfilter without atempo.
    public init(sampleRate: Int, channelCount: Int, rate: Double) throws {
        guard AudioTempo.rates.contains(rate), sampleRate > 0, channelCount > 0 else { throw AudioCodecError.mismatchedAudio }
        var error: Int32 = 0
        guard let graph = cffmpeg_tempo_create(Int32(clamping: sampleRate), Int32(clamping: channelCount), rate, &error) else {
            throw AudioCodecError.ffmpeg(error)
        }
        self.sampleRate = sampleRate
        self.channelCount = channelCount
        self.rate = rate
        self.graph = graph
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
