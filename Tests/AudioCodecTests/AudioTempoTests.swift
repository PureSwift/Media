import AudioCodec
import Foundation
import MediaCore
import Testing

/// Sound made faster and slower, with its pitch kept, or not.
@Suite struct AudioTempoTests {

    private let sampleRate = 48_000

    /// `seconds` of a 440 Hz sine in two channels, as interleaved floats.
    private func sine(seconds: Double) -> [Float] {
        (0..<Int(seconds * Double(sampleRate))).flatMap { frame -> [Float] in
            let value = Float(0.5 * sin(2 * Double.pi * 440 * Double(frame) / Double(sampleRate)))
            return [value, value]
        }
    }

    /// The sound through a tempo, given a little at a time: the first
    /// channel of what comes out.
    private func stretched(_ samples: [Float], rate: Double, preservesPitch: Bool = true) throws -> [Float] {
        let tempo = try AudioTempo(sampleRate: sampleRate, channelCount: 2, rate: rate, preservesPitch: preservesPitch)
        var output: [UInt8] = []
        for start in stride(from: 0, to: samples.count, by: 2048) {
            let chunk = samples[start..<min(start + 2048, samples.count)]
            output += try tempo.process(BlockBuffer(bytes: chunk.withUnsafeBytes { Array($0) })).bytes
        }
        output += try tempo.finish().bytes
        #expect(output.count % 8 == 0)
        return output.withUnsafeBytes { bytes in
            stride(from: 0, to: bytes.count - 7, by: 8).map { bytes.loadUnaligned(fromByteOffset: $0, as: Float.self) }
        }
    }

    /// The pitch of a sound, from how often its middle rises through zero.
    private func frequency(of samples: [Float]) -> Double {
        let middle = samples[(samples.count / 4)..<(samples.count * 3 / 4)]
        var crossings = 0
        for (before, after) in zip(middle, middle.dropFirst()) where before < 0 && after >= 0 {
            crossings += 1
        }
        return Double(crossings) * Double(sampleRate) / Double(middle.count)
    }

    @Test(arguments: [0.0625, 0.25, 0.5, 0.75, 1, 1.5, 2, 4, 16]) func soundLastsAsItsRateSaysAtTheSamePitch(_ rate: Double) throws {
        let output = try stretched(sine(seconds: 2), rate: rate)
        let seconds = Double(output.count) / Double(sampleRate)
        #expect(abs(seconds - 2 / rate) < 0.05 * 2 / rate, "\(seconds) seconds at \(rate)")
        let pitch = frequency(of: output)
        #expect(abs(pitch - 440) < 12, "\(pitch) Hz at \(rate)")
        // As loud as it was, about.
        let peak = output[(output.count / 4)..<(output.count * 3 / 4)].map(abs).max() ?? 0
        #expect(peak > 0.3 && peak < 0.7, "a peak of \(peak) at \(rate)")
    }

    @Test(arguments: [0.0625, 0.25, 0.5, 0.75, 1, 1.5, 2, 4, 16]) func thePitchGoesWithTheRateWhereAsked(_ rate: Double) throws {
        let output = try stretched(sine(seconds: 2), rate: rate, preservesPitch: false)
        let seconds = Double(output.count) / Double(sampleRate)
        #expect(abs(seconds - 2 / rate) < 0.01 * 2 / rate, "\(seconds) seconds at \(rate)")
        let pitch = frequency(of: output)
        #expect(abs(pitch - 440 * rate) < 440 * rate * 0.03, "\(pitch) Hz at \(rate)")
        let peak = output[(output.count / 4)..<(output.count * 3 / 4)].map(abs).max() ?? 0
        #expect(peak > 0.4 && peak < 0.6, "a peak of \(peak) at \(rate)")
    }

    @Test func ratesItCannotPlayAreRefused() {
        #expect(throws: AudioCodecError.self) { try AudioTempo(sampleRate: 48_000, channelCount: 2, rate: 0) }
        #expect(throws: AudioCodecError.self) { try AudioTempo(sampleRate: 48_000, channelCount: 2, rate: 64) }
        #expect(throws: AudioCodecError.self) { try AudioTempo(sampleRate: 48_000, channelCount: 2, rate: 0.01) }
        #expect(throws: AudioCodecError.self) { try AudioTempo(sampleRate: 48_000, channelCount: 0, rate: 1) }
    }

    @Test func partOfAFrameIsRefused() throws {
        let tempo = try AudioTempo(sampleRate: 48_000, channelCount: 2, rate: 2)
        #expect(throws: AudioCodecError.self) { try tempo.process(BlockBuffer(bytes: [UInt8](repeating: 0, count: 7))) }
    }
}
