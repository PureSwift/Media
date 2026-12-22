import AudioCodec
import MediaCore
import MediaFiles

/// Decodes a track's sound from any time on, as 32-bit float PCM in a rate
/// and channels asked for, silent where the track has none.
///
/// It counts in frames at that rate, from the track's zero, so that what's
/// read in parts is what would be read at once.
final class SoundReader {

    let rate: Double

    let channels: Int

    private let source: MediaSource

    private let track: Int

    private var reader: MediaReader

    private let decoder: AudioDecoder

    /// Samples decoded and not yet read, from the frame `start`.
    private var samples: [Float] = []

    private var start: Int64 = 0

    /// The frame up to which everything was read or passed over: between it
    /// and `start`, there's no sound.
    private var floor: Int64 = 0

    /// Whether anything was decoded since the last seek.
    private var isPlaced = false

    private var hasEnded = false

    init(source: MediaSource, track id: Int, rate: Double, channelLayout: ChannelLayout) throws {
        reader = try MediaReader(source: source)
        guard let track = reader.track(id) else { throw MediaFilesError.noSuchTrack(id) }
        guard case .audio(let format) = track.format else { throw MediaFilesError.unsupportedFormat("no sound in track \(id)") }
        try reader.select(tracks: [id])
        decoder = try AudioDecoder(format: format, options: AudioDecoder.Options(layout: .float32, sampleRate: rate, channelLayout: channelLayout))
        self.source = source
        self.track = id
        self.rate = rate
        channels = channelLayout.channels.count
    }

    private var end: Int64 { start + Int64(samples.count / channels) }

    /// `count` frames from `frame` on, a channel's sample after another's.
    func read(from frame: Int64, count: Int) throws -> [Float] {
        let second = Int64(rate)
        if !isPlaced || frame < floor || frame > max(end, floor) + second {
            try seek(to: frame)
        }
        while !hasEnded, !isPlaced || end < frame + Int64(count) {
            try decode()
            // What's before isn't asked for again.
            drop(before: frame)
        }
        drop(before: frame)
        var read = [Float](repeating: 0, count: count * channels)
        let offset = Int(max(start - frame, 0)) * channels
        if offset < read.count, start >= frame {
            let copied = min(read.count - offset, samples.count)
            read.replaceSubrange(offset..<offset + copied, with: samples[..<copied])
        }
        drop(before: frame + Int64(count))
        floor = frame + Int64(count)
        return read
    }

    private func drop(before frame: Int64) {
        let excess = min(Int(clamping: frame - start), samples.count / channels)
        guard excess > 0 else { return }
        samples.removeFirst(excess * channels)
        start += Int64(excess)
    }

    private func seek(to frame: Int64) throws {
        samples = []
        floor = frame
        isPlaced = false
        hasEnded = false
        decoder.reset()
        // A little before: a codec's first packets are decoded from those
        // before them, and aren't whole without.
        let time = MediaTime(seconds: max(Double(frame) / rate - 0.1, 0), timescale: 1_000_000)
        do {
            try reader.seek(to: time)
        } catch where time == .zero {
            // A stream whose times start later than zero may not go there.
            reader = try MediaReader(source: source)
            try reader.select(tracks: [track])
        }
    }

    private func decode() throws {
        let decoded: [SampleBuffer]
        if let (_, sample) = try reader.nextSample() {
            guard let data = sample.data, !data.isEmpty else { return }
            decoded = try decoder.decode(sample)
        } else {
            decoded = try decoder.finish()
            hasEnded = true
        }
        for pcm in decoded {
            guard let data = pcm.data else { continue }
            let from = Int64((pcm.presentationTime.seconds * rate).rounded())
            if !isPlaced {
                isPlaced = true
                start = from
            } else if from > end + Int64(rate / 20) {
                // A gap, not a time rounded by the file.
                let gap = Int(from - end)
                samples.append(contentsOf: repeatElement(0, count: gap * channels))
            }
            data.withUnsafeBytes { bytes in
                samples.append(contentsOf: bytes.bindMemory(to: Float.self))
            }
        }
    }
}
