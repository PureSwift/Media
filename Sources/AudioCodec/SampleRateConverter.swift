import CFFmpeg
import CFFmpegResample

/// Converts interleaved 32-bit float PCM from one rate to another, its
/// channels as they are, on libswresample.
///
/// Its output lines up with its input: a sound at a time in one is at that
/// time in the other. It holds back a few frames as it filters, which
/// `finish` gives, after which the whole has the frames the input's length
/// makes at the output's rate, and it starts over. One that starts at once
/// holds nothing back: its output keeps pace with its input from the first
/// frames, late by the filter's delay. A converter is for one thread at a
/// time.
public final class SampleRateConverter {

    public let channelCount: Int

    public let inputRate: Double

    public let outputRate: Double

    /// Whether its output keeps pace with its input from the start, and is
    /// late by its filter's delay, rather than lined up with it.
    public let startsAtOnce: Bool

    private var resampler: Resampler

    /// Frames given since it started.
    private var inputFrames = 0

    /// Frames it's given back.
    private var outputFrames = 0

    public init(channelCount: Int, inputRate: Double, outputRate: Double, startsAtOnce: Bool = false) throws {
        guard channelCount > 0, inputRate > 0, outputRate > 0 else { throw AudioCodecError.mismatchedAudio }
        self.channelCount = channelCount
        self.inputRate = inputRate
        self.outputRate = outputRate
        self.startsAtOnce = startsAtOnce
        resampler = try Self.makeResampler(channelCount: channelCount, inputRate: inputRate, outputRate: outputRate)
        if startsAtOnce { try fill() }
    }

    /// Frames of input the filter spans, either side of a frame: it's 32
    /// long, and longer as the rate falls.
    private var delay: Int {
        Int((16 * max(1, inputRate / outputRate)).rounded(.up))
    }

    /// Fills the filter with silence, whose output is dropped, so each frame
    /// given makes its share of output at once.
    private func fill() throws {
        let silence = [Float](repeating: 0, count: delay * 4 * channelCount)
        _ = try silence.withUnsafeBytes { bytes in
            try resampler.convert([bytes.baseAddress!.assumingMemoryBound(to: UInt8.self)], frames: delay * 4)
        }
    }

    private static func makeResampler(channelCount: Int, inputRate: Double, outputRate: Double) throws -> Resampler {
        try Resampler(
            from: Resampler.Format(sampleFormat: AV_SAMPLE_FMT_FLT, sampleRate: Int32(inputRate.rounded()), channelCount: Int32(channelCount)),
            to: Resampler.Format(sampleFormat: AV_SAMPLE_FMT_FLT, sampleRate: Int32(outputRate.rounded()), channelCount: Int32(channelCount))
        )
    }

    /// Converts frames of samples, a sample of each channel in turn: the
    /// frames that became ready.
    public func convert(_ samples: [Float]) throws -> [Float] {
        let frames = samples.count / channelCount
        guard frames > 0 else { return [] }
        inputFrames += frames
        let converted = try samples.withUnsafeBytes { bytes in
            try resampler.convert([bytes.baseAddress!.assumingMemoryBound(to: UInt8.self)], frames: frames)
        }
        return take(converted)
    }

    /// The frames held back, once there's no more input: as many as make
    /// the input's length at the output's rate, and for one that starts at
    /// once, its delay at each end. It then starts over.
    public func finish() throws -> [Float] {
        var drained = take(try resampler.convert([], frames: 0))
        let frames = inputFrames + (startsAtOnce ? delay * 2 : 0)
        let total = Int((Double(frames) * outputRate / inputRate).rounded())
        let missing = total - outputFrames
        if missing > 0 {
            drained += [Float](repeating: 0, count: missing * channelCount)
        } else if missing < 0 {
            drained.removeLast(min(drained.count, -missing * channelCount))
        }
        try reset()
        return drained
    }

    /// Drops what it holds, and starts over.
    public func reset() throws {
        resampler = try Self.makeResampler(channelCount: channelCount, inputRate: inputRate, outputRate: outputRate)
        inputFrames = 0
        outputFrames = 0
        if startsAtOnce { try fill() }
    }

    private func take(_ converted: (bytes: [UInt8], frames: Int)) -> [Float] {
        outputFrames += converted.frames
        return converted.bytes.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
    }
}
