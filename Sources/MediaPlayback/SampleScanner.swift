import MediaCore
import MediaFiles

/// Reads a track's samples' times, without decoding them: which comes after
/// a time or before it, and what a cut there would need.
///
/// A file has its samples in decode order, and says when each decodes. None
/// is shown before that, so once a sample decodes at a time, no later one is
/// shown before it: only the samples around a time are read.
final class SampleScanner {

    struct Sample {
        var time: ExactTime
        var decodeTime: ExactTime?
        var duration: ExactTime?
        var isSync: Bool
    }

    let source: MediaSource

    let track: Int

    private var reader: MediaReader

    /// The samples read since the last seek, in decode order, but for those
    /// only decoded, not shown.
    private(set) var samples: [Sample] = []

    /// Every sample shown from `start`, or from the first when that's nil,
    /// to before `end`, or to the last when that's nil, has been read.
    private var start: ExactTime?
    private var end: ExactTime?

    private var isEmpty = true

    /// The latest any sample read is shown.
    private var latest: ExactTime?

    init(source: MediaSource, track: Int) throws {
        self.source = source
        self.track = track
        reader = try MediaReader(source: source)
        try reader.select(tracks: [track])
    }

    /// When the first sample shown after `time` is; nil after the last.
    func time(after time: ExactTime) throws -> ExactTime? {
        try read(around: time)
        return samples.lazy.map(\.time).filter { $0 > time }.min()
    }

    /// When the last sample shown before `time` is; nil before the first.
    func time(before time: ExactTime) throws -> ExactTime? {
        try read(around: time)
        return samples.lazy.map(\.time).filter { $0 < time }.max()
    }

    /// Reads every sample from a keyframe before `time`, or the first
    /// sample, until none unread can be shown at or before the first after
    /// `time`.
    func read(around time: ExactTime) throws {
        let isCovered = !isEmpty && (start.map { $0 < time } ?? true)
        // A little further on is sooner read than sought.
        if isCovered, end.map({ time.seconds - $0.seconds < 2 }) ?? true {
            try read(past: time)
            return
        }
        var target = max(time, .zero), step = ExactTime(1, 50)
        while true {
            try seek(to: target)
            try read(past: time)
            guard target > .zero else {
                start = nil
                return
            }
            // From the keyframe on: those shown before it that follow it
            // are after others the file has earlier.
            if let first = samples.first(where: \.isSync)?.time, first < time {
                start = first
                samples.removeAll { $0.time < first }
                return
            }
            target = max(target - step, .zero)
            step = step + step
        }
    }

    private func seek(to time: ExactTime) throws {
        samples = []
        latest = nil
        isEmpty = false
        end = ExactTime(-(1 << 80), 1)
        do {
            try reader.seek(to: time.mediaTime(rounding: .down))
        } catch where time == .zero {
            // A stream whose times start later than zero may not go there.
            reader = try MediaReader(source: source)
            try reader.select(tracks: [track])
        }
    }

    /// Reads on until the first sample after `time` is known, and a little
    /// more, to the next keyframe if that's near, for what's asked next.
    private func read(past time: ExactTime) throws {
        var extra = 0
        while let known = end {
            if known > time, samples.contains(where: { $0.time > time && $0.time <= known }) {
                extra += 1
                if extra > 60 || samples.last?.isSync == true { return }
            }
            guard let (_, sample) = try reader.nextSample() else {
                end = nil
                return
            }
            let timing = sample.timing
            guard let shown = ExactTime(timing.presentationTime) ?? ExactTime(timing.decodeTime) else { continue }
            let decoded = ExactTime(timing.decodeTime)
            if let decoded {
                end = max(known, min(decoded, shown))
            } else if sample.isSync, let latest {
                // What follows a keyframe is after all before it.
                end = max(known, latest)
            }
            latest = latest.map { max($0, shown) } ?? shown
            guard !sample.flags.contains(.doNotDisplay) else { continue }
            samples.append(Sample(
                time: shown, decodeTime: decoded, duration: ExactTime(timing.duration).flatMap { $0 > .zero ? $0 : nil }, isSync: sample.isSync
            ))
            // Far on from where it started, the first aren't asked for.
            if samples.count > 4000 {
                let kept = samples.map(\.time).sorted()[1000]
                samples.removeAll { $0.time < kept }
                start = kept
            }
        }
    }
}
