import AudioCodec
import MediaCore
import MediaFiles
import VideoCodec

/// Plays a media file or stream, or a timeline made of several: reads it,
/// decodes its video and audio, and keeps them in step, following the sound
/// when there's an output for it, and the host's clock when not.
///
/// It plays at any rate from a thirty-second to thirty-two times its own
/// (`setRate`), and backward at those rates, below zero, with the sound made
/// faster or slower at the same pitch, or with its pitch going with the rate
/// (`preservesPitch`).
///
/// Backward, the sound is heard from its end to its start, read from the
/// source by itself, and the pictures from a keyframe on are decoded, in software,
/// and shown last to first, then those from the keyframe before. No more
/// than a few dozen are kept, so between keyframes far apart they're
/// decoded more than once, and large pictures may be late. Where the
/// source can't be opened again for its sound, there's none.
///
/// A timeline plays as a file does. Its pictures are the first enabled
/// track's that has one at the time, and none where all are empty; its sound
/// is all its enabled tracks', mixed. Its next picture is decoded when it's
/// due, so where a segment starts long after a keyframe, that one may be
/// late; the sound goes on.
///
/// A player does its work when it's asked: call `update` for each frame
/// drawn, and it reads and decodes as far as it must, queues sound ahead,
/// and returns the picture to show then. A player is for one thread at a
/// time.
public final class Player {

    public enum State: Sendable, Equatable {
        case paused
        case playing
        /// Played to the end, or backward to the start; `play` or `seek`
        /// starts again.
        case ended
    }

    public struct Options: Sendable {

        /// How far ahead sound is queued.
        public var audioAhead: MediaTime

        /// How the pictures are decoded: on hardware, where asked for and
        /// there is some, and as dma-bufs or in memory.
        public var videoDecoder: VideoDecoder.Options

        /// Which track of sound it plays.
        public var sound: Sound

        /// Whether sound keeps its pitch at another rate than its own, or
        /// it goes up and down with the rate, as a tape's does.
        public var preservesPitch: Bool

        public init(
            audioAhead: MediaTime = MediaTime(value: 1, timescale: 2), videoDecoder: VideoDecoder.Options = VideoDecoder.Options(),
            sound: Sound = .automatic, preservesPitch: Bool = true
        ) {
            self.audioAhead = audioAhead
            self.videoDecoder = videoDecoder
            self.sound = sound
            self.preservesPitch = preservesPitch
        }
    }

    /// Which track of sound is played.
    public enum Sound: Hashable, Sendable {
        /// The first the file marks as the one to play by default that can
        /// be decoded, or failing that, the first that can. Of a timeline,
        /// all those enabled.
        case automatic
        /// The track with this ID, or none, where it can't be decoded. Of a
        /// timeline, one of its own, enabled or not.
        case track(Int)
        /// None: it plays silent, by the host's clock.
        case none
    }

    /// The file's path or URL, or the name its bytes were given; empty for a
    /// timeline.
    public var url: String { source?.name ?? "" }

    /// Where the file's bytes come from; nil for a timeline.
    public let source: MediaSource?

    /// What it plays, when it isn't a file.
    public var timeline: MediaTimeline? { timelineReader?.timeline }

    public let options: Options

    /// How long it lasts; invalid when the file doesn't say.
    public let duration: MediaTime

    /// All the file's tracks, played or not; none for a timeline, which has
    /// its own.
    public var tracks: [MediaReader.Track] { reader?.tracks ?? [] }

    /// The track whose pictures it shows: the first video track it can
    /// decode; nil for a timeline.
    public let videoTrack: MediaReader.Track?

    /// The track of sound it plays, as chosen, when there's an output; nil
    /// for a timeline.
    public private(set) var audioTrack: MediaReader.Track?

    /// The PCM it sends to the output.
    public private(set) var audioFormat: AudioFormat?

    /// Which track of sound is chosen: as the options say, until another
    /// is.
    public private(set) var sound: Sound

    public private(set) var state: State = .paused

    /// The picture showing, from the last `update`; nil where a timeline has
    /// none.
    public private(set) var picture: SampleBuffer?

    /// Whether the last picture decoded came from the hardware asked for in
    /// the options, not from libavcodec in software.
    public var isHardwareAccelerated: Bool {
        videoDecoder?.isHardwareAccelerated ?? false
    }

    /// One of these: a file's, or a timeline's.
    private let reader: MediaReader?
    private let timelineReader: TimelineReader?

    /// The next frame of a timeline's sound to queue.
    private var timelineFrame: Int64 = 0

    private let videoDecoder: VideoDecoder?

    private var audioDecoder: AudioDecoder?

    /// Where its sound goes, while it plays any.
    private var output: AudioOutput?

    /// What it was given to play its sound to.
    private let givenOutput: AudioOutput?

    private let clock: HostClock

    /// Pictures decoded and not yet shown, in presentation order.
    private var pictures: [SampleBuffer] = []

    /// Where the sound queued ends: from the first PCM after a seek, its
    /// durations added up, as packets' own times are rounded by some files.
    private var audioEnd: MediaTime

    private var audioStarted = false

    /// Whether time follows the sound; not once it has run out.
    private var followsAudio: Bool

    /// Where the sound's track ends, when the file says: what's decoded
    /// past it is an encoder's padding, and isn't played.
    private var soundEnd: MediaTime?

    /// Where the host's clock counts from, and when it started; nil while
    /// paused.
    private var position: MediaTime = .zero
    private var hostStart: MediaTime?

    /// Where playback started, at the last seek: nothing earlier plays.
    private var startTime: MediaTime = .zero

    private var endOfFile = false

    /// After a seek that may land early: how much earlier than asked, until
    /// the first picture's sample is read and says where the keyframe is.
    private var landing: MediaTime?

    /// Sound read while a seek's landing isn't known yet, still coded.
    private var heldSound: [SampleBuffer] = []

    /// The rates it plays at: a thirty-second of the media's own, to
    /// thirty-two times.
    public static let rates: ClosedRange<Double> = AudioTempo.rates

    /// How fast it plays: 1 is the media's own rate.
    public private(set) var rate: Double = 1

    /// Whether the sound keeps its pitch, whatever the rate: as the options
    /// say, until it's set.
    public private(set) var preservesPitch: Bool

    /// How loud the sound plays: as the media has it at 1, the loudest,
    /// down to silent at 0. A volume outside those is brought inside.
    public var volume: Double {
        get { storedVolume }
        set {
            storedVolume = newValue.isNaN ? storedVolume : min(max(newValue, 0), 1)
            output?.gain = isMuted ? 0 : storedVolume
        }
    }

    private var storedVolume: Double = 1

    /// Whether the sound isn't heard, whatever the volume, which is kept.
    public var isMuted = false {
        didSet { output?.gain = isMuted ? 0 : storedVolume }
    }

    /// What makes the sound faster or slower; nil at the media's own rate.
    private var tempo: AudioTempo?

    /// Decodes the pictures shown backward, in software, so that as many
    /// as are kept can be: made when first played backward.
    private var reverseDecoder: VideoDecoder?

    /// Backward: the pictures decoded and not yet passed, earliest first,
    /// none after where playback is.
    private var reversePictures: [SampleBuffer] = []

    /// How many pictures are kept to show backward.
    private static let reversePictureCount = 48

    /// Reads a file's sound to be heard backward: made when it's first
    /// played so.
    private var reverseSound: SoundReader?

    /// Backward: the frame of sound the next to be queued ends at.
    private var reverseFrame: Int64 = 0

    /// Whether all of the sound, down to its start, is queued.
    private var endOfSoundBackward = false

    /// Whether it ended at its start, played backward, not at its end.
    private var endedBackward = false

    /// Whether there's more to play the way its rate goes: not forward at
    /// its end, or backward at its start, where `play` starts it again
    /// from the other end.
    public var hasMoreToPlay: Bool {
        state != .ended || (rate < 0) != endedBackward
    }

    /// Whether the tempo was given the end of the sound.
    private var tempoFinished = false

    /// With a tempo: the time in the media the sound sent to the output
    /// starts at, and how long what was sent lasts as the output plays it.
    /// Backward, without a tempo too.
    private var audioOrigin: MediaTime = .zero
    private var outputGiven: MediaTime = .zero

    /// The PCM sent to the output and not yet played through, as decoded:
    /// sent again when the rate changes.
    private var recent: [SampleBuffer] = []

    /// Opens a file or stream to play, paused at its start, with its sound
    /// sent to `audioOutput`, or none.
    public convenience init(
        url: String, audioOutput: AudioOutput? = nil, clock: HostClock = SystemClock(), options: Options = Options()
    ) throws {
        try self.init(source: .url(url), audioOutput: audioOutput, clock: clock, options: options)
    }

    /// Opens a file to play, from wherever its bytes are, paused at its
    /// start, with its sound sent to `audioOutput`, or none.
    public init(source: MediaSource, audioOutput: AudioOutput? = nil, clock: HostClock = SystemClock(), options: Options = Options()) throws {
        let reader = try MediaReader(source: source)
        var videoTrack: MediaReader.Track?
        var videoDecoder: VideoDecoder?
        for track in reader.tracks {
            guard case .video(let format) = track.format, videoDecoder == nil else { continue }
            // A track it can't decode is passed over.
            guard let decoder = try? VideoDecoder(format: format, options: options.videoDecoder) else { continue }
            (videoTrack, videoDecoder) = (track, decoder)
        }
        let (audioTrack, audioDecoder, audioFormat) = audioOutput == nil ? (nil, nil, nil) : Player.decoder(for: options.sound, of: reader.tracks)
        try reader.select(tracks: Set([videoTrack?.id, audioTrack?.id].compactMap { $0 }))
        if let audioFormat, let audioOutput {
            try audioOutput.open(audioFormat)
            audioOutput.isPaused = true
            audioOutput.gain = 1
        }
        self.source = source
        self.options = options
        self.reader = reader
        self.timelineReader = nil
        self.duration = reader.duration
        self.videoTrack = videoTrack
        self.videoDecoder = videoDecoder
        self.audioTrack = audioTrack
        self.audioDecoder = audioDecoder
        self.audioFormat = audioFormat
        self.output = audioDecoder != nil ? audioOutput : nil
        self.givenOutput = audioOutput
        self.sound = options.sound
        self.preservesPitch = options.preservesPitch
        self.clock = clock
        self.audioEnd = .zero
        self.followsAudio = audioDecoder != nil
        self.soundEnd = audioDecoder != nil ? audioTrack.flatMap { $0.duration.isNumeric ? $0.duration : nil } : nil
    }

    /// Plays a timeline, paused at its start. Its sources are opened when
    /// they're needed, so one that can't be makes `update` throw.
    public init(
        timeline: MediaTimeline, audioOutput: AudioOutput? = nil, clock: HostClock = SystemClock(), options: Options = Options()
    ) throws {
        let reader = try TimelineReader(timeline, options: TimelineReader.Options(videoDecoder: options.videoDecoder))
        let format = audioOutput == nil ? nil : reader.audioFormat
        if let format, let audioOutput {
            try audioOutput.open(format)
            audioOutput.isPaused = true
            audioOutput.gain = 1
        }
        source = nil
        self.options = options
        self.reader = nil
        timelineReader = reader
        duration = timeline.duration
        videoTrack = nil
        videoDecoder = nil
        audioFormat = options.sound == .none ? nil : format
        output = audioFormat != nil ? audioOutput : nil
        givenOutput = audioOutput
        sound = options.sound
        preservesPitch = options.preservesPitch
        self.clock = clock
        audioEnd = .zero
        followsAudio = output != nil
    }

    /// The track of sound chosen, and how it's decoded: the first of those
    /// tried that can be.
    private static func decoder(for sound: Sound, of tracks: [MediaReader.Track]) -> (MediaReader.Track?, AudioDecoder?, AudioFormat?) {
        let tried: [MediaReader.Track]
        switch sound {
        case .automatic: tried = tracks.filter(\.isDefault) + tracks.filter { !$0.isDefault }
        case .track(let id): tried = tracks.filter { $0.id == id }
        case .none: tried = []
        }
        for track in tried {
            guard case .audio(let format) = track.format else { continue }
            let pcm = AudioFormat.linearPCM(sampleRate: format.sampleRate, channelLayout: .standard(channelCount: format.channelCount),
                                            layout: .float32)
            let options = AudioDecoder.Options(layout: .float32, sampleRate: pcm.sampleRate, channelLayout: pcm.channelLayout)
            guard let decoder = try? AudioDecoder(format: format, options: options) else { continue }
            return (track, decoder, pcm)
        }
        return (nil, nil, nil)
    }

    /// Plays another track of sound, or none, from where it is, without
    /// opening the file again: what was queued of the one before is
    /// dropped, and the pictures go on from where they are.
    public func selectSound(_ sound: Sound) throws {
        guard sound != self.sound else { return }
        let now = currentTime
        let (track, decoder, format): (MediaReader.Track?, AudioDecoder?, AudioFormat?)
        if givenOutput == nil {
            (track, decoder, format) = (nil, nil, nil)
        } else if let timelineReader {
            (track, decoder, format) = (nil, nil, sound == .none ? nil : timelineReader.audioFormat)
        } else {
            (track, decoder, format) = Player.decoder(for: sound, of: tracks)
        }
        output?.flush()
        output?.isPaused = true
        if let format, let givenOutput {
            try givenOutput.open(format)
            givenOutput.gain = isMuted ? 0 : storedVolume
            givenOutput.isPaused = state != .playing
        }
        try reader?.select(tracks: Set([videoTrack?.id, track?.id].compactMap { $0 }))
        self.sound = sound
        (audioTrack, audioDecoder, audioFormat) = (track, decoder, format)
        output = format != nil ? givenOutput : nil
        reverseSound = nil
        soundEnd = decoder != nil ? track.flatMap { $0.duration.isNumeric ? $0.duration : nil } : nil
        // Read again from where it is: the sound, and the pictures with it.
        let ended = state == .ended
        let backward = rate < 0
        seek(to: now)
        if ended {
            state = .ended
            endedBackward = backward
        }
    }

    /// Where playback is: the sound's played, or the host clock's time
    /// since `play`.
    public var currentTime: MediaTime {
        if followsAudio, let output {
            if rate < 0 {
                // From where it started, down to where what's queued ends.
                let played = (outputGiven - output.queuedDuration).seconds * -rate
                return max(.zero, audioEnd, audioOrigin - MediaTime(seconds: played, timescale: 1_000_000))
            }
            guard tempo != nil else { return max(startTime, audioEnd - output.queuedDuration) }
            // What the output has played lasts `rate` times as long in the
            // media.
            let played = (outputGiven - output.queuedDuration).seconds * rate
            return max(startTime, min(audioEnd, audioOrigin + MediaTime(seconds: played, timescale: 1_000_000)))
        }
        guard let hostStart else { return position }
        let elapsed = clock.now - hostStart
        guard rate != 1 else { return position + elapsed }
        let time = position + MediaTime(seconds: elapsed.seconds * rate, timescale: 1_000_000_000)
        // Backward, no further than the start.
        return rate < 0 ? max(time, .zero) : time
    }

    /// Whether it's playing the last of its sound, all of it with the
    /// output, and has no picture to show after the sound ends, or none
    /// more than a twentieth of a second after. What plays next can be
    /// queued behind its sound then, to follow it without a gap.
    public var soundRunsToItsEnd: Bool {
        guard state == .playing, followsAudio, output != nil, endOfFile else { return false }
        guard tempo == nil || tempoFinished else { return false }
        if timelineReader != nil { return audioEnd + MediaTime(value: 1, timescale: 20) >= duration }
        guard let last = pictures.last ?? picture else { return true }
        let pictureEnd = last.presentationTime + (last.duration.isNumeric ? last.duration : .zero)
        return audioEnd + MediaTime(value: 1, timescale: 20) >= pictureEnd
    }

    /// Plays at `rate` times the media's own rate, from where it is: what
    /// it plays next, or is playing. Below zero it plays backward, its sound
    /// too. A rate whose size is outside `Player.rates` is brought inside.
    /// The sound keeps its pitch, or not, as `preservesPitch` says; what was
    /// queued at the old rate is queued again at the new one.
    ///
    /// Throws, and keeps its rate, where libavfilter can't change the
    /// sound's.
    public func setRate(_ rate: Double) throws {
        let size = min(max(abs(rate), Player.rates.lowerBound), Player.rates.upperBound)
        try change(rate: rate < 0 ? -size : size, preservesPitch: preservesPitch)
    }

    /// Makes the sound keep its pitch at whatever rate it plays, or go up
    /// and down with it, from where it is. Throws, and changes nothing,
    /// where the sound can't be made to.
    public func setPreservesPitch(_ preservesPitch: Bool) throws {
        try change(rate: rate, preservesPitch: preservesPitch)
    }

    private func change(rate: Double, preservesPitch: Bool) throws {
        guard rate != self.rate || preservesPitch != self.preservesPitch else { return }
        let now = currentTime
        let wasBackward = self.rate < 0
        let tempo = try makeTempo(rate: rate, preservesPitch: preservesPitch)
        self.preservesPitch = preservesPitch
        if rate < 0 {
            self.rate = rate
            position = now
            if hostStart != nil { hostStart = clock.now }
            if state != .ended || !endedBackward { startSoundBackward(at: now, tempo: tempo) }
            guard !wasBackward else { return }
            // The pictures come another way.
            recent = []
            pictures = []
            reversePictures = []
            return
        }
        if wasBackward {
            // Forward again, from here.
            let ended = state == .ended
            self.rate = rate
            seek(to: now)
            self.tempo = tempo
            if ended {
                state = .ended
                endedBackward = true
            }
            return
        }
        self.rate = rate
        position = now
        if hostStart != nil { hostStart = clock.now }
        guard let output else { return }
        // The sound not yet played, again, at the new rate.
        output.flush()
        self.tempo = tempo
        tempoFinished = false
        outputGiven = .zero
        let unplayed = recent.compactMap { trimmed($0, toStartAt: now) }
        recent = unplayed
        audioOrigin = unplayed.reduce(audioEnd) { $0 - $1.duration }
        for pcm in unplayed { try send(pcm) }
        if endOfFile { try finishSound() }
    }

    /// What makes the sound play at `rate`: nothing at the media's own, or
    /// without sound.
    private func makeTempo(rate: Double, preservesPitch: Bool) throws -> AudioTempo? {
        guard abs(rate) != 1, output != nil, let audioFormat else { return nil }
        return try AudioTempo(sampleRate: Int(audioFormat.sampleRate.rounded()), channelCount: audioFormat.channelCount, rate: abs(rate),
                              preservesPitch: preservesPitch)
    }

    /// Drops the sound queued, and starts it backward from `time`, to be
    /// followed, where there is some that can be read so.
    private func startSoundBackward(at time: MediaTime, tempo: AudioTempo?) {
        output?.flush()
        self.tempo = tempo
        tempoFinished = false
        followsAudio = false
        guard output != nil, let audioFormat else { return }
        if timelineReader == nil, reverseSound == nil, let source, let audioTrack {
            reverseSound = try? SoundReader(source: source, track: audioTrack.id, rate: audioFormat.sampleRate, channelLayout: audioFormat.channelLayout)
        }
        guard timelineReader != nil || reverseSound != nil else { return }
        let start = duration.isNumeric ? min(time, duration) : time
        reverseFrame = Int64((start.seconds * audioFormat.sampleRate).rounded())
        audioOrigin = start
        audioEnd = start
        outputGiven = .zero
        endOfSoundBackward = false
        followsAudio = true
    }

    public func play() {
        guard state != .playing else { return }
        if state == .ended {
            if !hasMoreToPlay {
                // Again, from the other end.
                seek(to: rate < 0 && duration.isNumeric ? duration : .zero)
            } else if rate > 0 {
                // Forward, from where it came to playing backward.
                seek(to: currentTime)
            } else {
                // Backward, from its end.
                if duration.isNumeric { position = min(position, duration) }
                state = .paused
                endedBackward = false
            }
        }
        position = currentTime
        hostStart = clock.now
        output?.isPaused = false
        state = .playing
    }

    public func pause() {
        guard state == .playing else { return }
        position = currentTime
        hostStart = nil
        output?.isPaused = true
        state = .paused
    }

    /// Moves to `time`: the next `update` shows the picture then, and sound
    /// plays from there.
    public func seek(to time: MediaTime) {
        seek(to: time, toleranceBefore: .zero)
    }

    /// Moves to `time`, or as much as `toleranceBefore` earlier where that
    /// is sooner done: to the keyframe at or before `time`, when it's within
    /// the tolerance, which decodes one picture where an exact seek decodes
    /// every picture from the keyframe on. `currentTime` is `time` until the
    /// next `update`, which finds the keyframe, and then where it landed.
    ///
    /// With no pictures, or a tolerance of zero, and in a timeline, it moves
    /// to `time` exactly.
    public func seek(to time: MediaTime, toleranceBefore: MediaTime) {
        let target = max(time, .zero)
        let mayLandEarly = videoDecoder != nil && (toleranceBefore == .positiveInfinity || (toleranceBefore.isNumeric && toleranceBefore > .zero))
        landing = mayLandEarly ? toleranceBefore : nil
        heldSound = []
        try? reader?.seek(to: target)
        if timelineReader != nil, let audioFormat { timelineFrame = Int64((target.seconds * audioFormat.sampleRate).rounded()) }
        videoDecoder?.reset()
        audioDecoder?.reset()
        output?.flush()
        pictures = []
        picture = nil
        endOfFile = false
        startTime = target
        audioEnd = target
        audioStarted = false
        // A tempo holds sound from before the seek: another, with none.
        tempo = try? makeTempo(rate: rate, preservesPitch: preservesPitch)
        tempoFinished = false
        audioOrigin = target
        outputGiven = .zero
        recent = []
        followsAudio = output != nil && rate > 0
        reversePictures = []
        endedBackward = false
        position = target
        if rate < 0 { startSoundBackward(at: target, tempo: tempo) }
        if state == .playing {
            hostStart = clock.now
        } else {
            hostStart = nil
            if state == .ended { state = .paused }
        }
    }

    /// Reads and decodes as far as playback needs, queues sound ahead, and
    /// returns the picture to show now: the latest at or before it, or the
    /// first, before any.
    @discardableResult
    public func update() throws -> SampleBuffer? {
        if let timelineReader { return try update(timelineReader) }
        guard rate > 0 else { return try updateBackward() }
        while !endOfFile, needsMore() {
            try readSample()
        }
        let now = currentTime
        while let next = pictures.first, picture == nil || next.presentationTime <= now {
            picture = pictures.removeFirst()
        }
        passSound(at: now)
        if state == .playing, videoDecoder == nil, audioDecoder == nil {
            // None of it is decoded, as sound alone with nothing to play
            // it to: it lasts as long as the file says, by the host clock.
            if !duration.isNumeric || now >= duration {
                pause()
                state = .ended
            }
        } else if state == .playing, endOfFile, pictures.isEmpty, !followsAudio {
            let pictureEnd = picture.map { $0.presentationTime + ($0.duration.isNumeric ? $0.duration : .zero) } ?? .zero
            if now >= pictureEnd {
                pause()
                state = .ended
            }
        }
        return picture
    }

    /// Lets go of the sound played by `now`, and of following it once it has
    /// run out: the host clock goes on from there.
    private func passSound(at now: MediaTime) {
        while let first = recent.first, first.presentationTime + first.duration <= now {
            recent.removeFirst()
        }
        if followsAudio, let output, endOfFile, output.queuedDuration <= .zero {
            position = now
            hostStart = state == .playing ? clock.now : nil
            followsAudio = false
        }
    }

    /// A timeline's picture now, either way, with its sound queued ahead.
    private func update(_ reader: TimelineReader) throws -> SampleBuffer? {
        if rate > 0, output != nil, let audioFormat {
            var chosen: Int?
            if case .track(let id) = sound { chosen = id }
            // In tenths of a second, for what a change of rate sends again.
            let frames = max(Int(audioFormat.sampleRate / 10), 1), scale = Int32(audioFormat.sampleRate.rounded())
            while !endOfFile, needsSound(at: currentTime) {
                if let pcm = try reader.sound(from: MediaTime(value: timelineFrame, timescale: scale), frameCount: frames, track: chosen) {
                    timelineFrame += Int64(pcm.sampleCount)
                    try enqueue([pcm])
                } else {
                    endOfFile = true
                    try finishSound()
                }
            }
        }
        if rate < 0 { try queueSoundBackward() }
        let now = currentTime
        if rate > 0 { passSound(at: now) }
        if now < duration {
            if picture.map({ !$0.presentationTimeRange.contains(now) }) ?? true { picture = try reader.picture(at: now) }
        } else if picture == nil {
            // At the end, the last there was.
            picture = try reader.pictureTime(before: duration).flatMap { try reader.picture(at: $0) }
        }
        guard state == .playing, rate > 0 ? !followsAudio && now >= duration : now <= .zero else { return picture }
        if rate < 0 {
            endBackward()
        } else {
            pause()
            state = .ended
        }
        return picture
    }

    /// At its start, played backward.
    private func endBackward() {
        pause()
        output?.flush()
        followsAudio = false
        position = .zero
        state = .ended
        endedBackward = true
    }

    /// Queues sound ahead, backward, and lets go of following it once it's
    /// all played: the host clock goes on from there.
    private func queueSoundBackward() throws {
        guard followsAudio, let output, let audioFormat, let bytesPerFrame = audioFormat.bytesPerFrame else { return }
        let speed = max(-rate, 1), scale = Int32(audioFormat.sampleRate.rounded())
        while !endOfSoundBackward, (currentTime - audioEnd).seconds < options.audioAhead.seconds * speed {
            // Half a second at a time, as it plays: each is sought to.
            let end = reverseFrame, start = max(end - Int64(audioFormat.sampleRate / 2 * speed), 0)
            if end > start {
                let samples = try soundBackward(start..<end, format: audioFormat)
                let length = MediaTime(value: end - start, timescale: scale)
                let pcm = SampleBuffer(
                    content: .data(BlockBuffer(count: Int(end - start) * bytesPerFrame) { bytes in
                        samples.withUnsafeBytes { bytes.copyMemory(from: $0) }
                    }),
                    format: .audio(audioFormat), timing: SampleTiming(presentationTime: MediaTime(value: end, timescale: scale), duration: length),
                    sampleCount: Int(end - start), flags: .sync
                )
                try send(pcm)
                if tempo == nil { outputGiven = outputGiven + length }
                reverseFrame = start
                audioEnd = MediaTime(value: start, timescale: scale)
            }
            if start == 0 {
                endOfSoundBackward = true
                try finishSound()
            }
        }
        let now = currentTime
        if endOfSoundBackward, output.queuedDuration <= .zero {
            position = now
            hostStart = state == .playing ? clock.now : nil
            followsAudio = false
        }
    }

    /// The sound of these frames, the last of them first.
    private func soundBackward(_ frames: Range<Int64>, format: AudioFormat) throws -> [Float] {
        let channels = format.channelCount
        var samples = [Float](repeating: 0, count: frames.count * channels)
        if let timelineReader {
            var chosen: Int?
            if case .track(let id) = sound { chosen = id }
            let time = MediaTime(value: frames.lowerBound, timescale: Int32(format.sampleRate.rounded()))
            // Silent after the timeline's sound ends.
            try timelineReader.sound(from: time, frameCount: frames.count, track: chosen)?.data?.withUnsafeBytes { bytes in
                for (index, value) in bytes.bindMemory(to: Float.self).enumerated() { samples[index] = value }
            }
        } else if let reverseSound {
            samples = try reverseSound.read(from: frames.lowerBound, count: frames.count)
            if let audible = soundEnd.map({ Int64(($0.seconds * format.sampleRate).rounded()) }), audible < frames.upperBound {
                // An encoder's padding.
                for index in Int(max(audible - frames.lowerBound, 0)) * channels..<samples.count { samples[index] = 0 }
            }
        }
        for frame in 0..<frames.count / 2 {
            let other = frames.count - 1 - frame
            for channel in 0..<channels { samples.swapAt(frame * channels + channel, other * channels + channel) }
        }
        return samples
    }

    /// Backward: the picture at or before now, decoding those from the
    /// keyframe before it when the ones kept have all been passed; at the
    /// start, it has ended.
    private func updateBackward() throws -> SampleBuffer? {
        try queueSoundBackward()
        let now = currentTime
        while let last = reversePictures.last, last.presentationTime > now {
            reversePictures.removeLast()
        }
        if reversePictures.isEmpty {
            try decodeBackward(upTo: now)
        }
        if let last = reversePictures.last {
            picture = last
        }
        if state == .playing, now <= .zero || (videoTrack != nil && reversePictures.isEmpty) {
            endBackward()
        }
        return picture
    }

    /// Decodes from the keyframe at or before `time`, and keeps the last
    /// pictures up to `time`.
    private func decodeBackward(upTo time: MediaTime) throws {
        guard let reader, let videoTrack, case .video(let format) = videoTrack.format else { return }
        if reverseDecoder == nil {
            reverseDecoder = try VideoDecoder(format: format)
        }
        guard let decoder = reverseDecoder else { return }
        // A file says a time to the nearest it can, which may be a
        // keyframe just after: then from further back, until there's a
        // picture.
        var start = time
        var step = MediaTime(value: 20, timescale: 1000)
        while true {
            reversePictures = try decodeBackward(from: start, upTo: time, of: reader, track: videoTrack.id, with: decoder)
            guard reversePictures.isEmpty, start > .zero else { return }
            start = max(start - step, .zero)
            step = step + step
        }
    }

    /// The last pictures up to `time`, decoded from the keyframe at or
    /// before `start`.
    private func decodeBackward(
        from start: MediaTime, upTo time: MediaTime, of reader: MediaReader, track: Int, with decoder: VideoDecoder
    ) throws -> [SampleBuffer] {
        try reader.seek(to: start)
        decoder.reset()
        endOfFile = false
        var kept: [SampleBuffer] = []
        var isPast = false
        func keep(_ decoded: [SampleBuffer]) {
            for picture in decoded {
                guard picture.presentationTime <= time else {
                    isPast = true
                    continue
                }
                kept.append(picture)
                if kept.count > Player.reversePictureCount { kept.removeFirst() }
            }
        }
        while !isPast, let (id, sample) = try reader.nextSample() {
            guard id == track else { continue }
            keep(try decoder.decode(sample))
        }
        // Those the decoder still held, at the file's end.
        if !isPast { keep(try decoder.finish()) }
        return kept
    }

    /// Whether there's no picture after now yet, or too little sound queued.
    private func needsMore() -> Bool {
        let now = currentTime
        if videoDecoder != nil, (pictures.last.map { $0.presentationTime <= now } ?? true) { return true }
        return audioDecoder != nil && needsSound(at: now)
    }

    /// Whether too little sound is queued, as far ahead as the output plays
    /// it, which is less of the media's time when it plays faster.
    private func needsSound(at now: MediaTime) -> Bool {
        guard rate > 1 else { return audioEnd - now < options.audioAhead }
        return (audioEnd - now).seconds < options.audioAhead.seconds * rate
    }

    private func readSample() throws {
        guard let (track, sample) = try reader?.nextSample() else {
            endOfFile = true
            if landing != nil, let audioDecoder {
                // No picture came after the seek: the sound, from where it
                // was asked for.
                landing = nil
                for held in heldSound { try enqueue(audioDecoder.decode(held)) }
                heldSound = []
            }
            if let videoDecoder { add(try videoDecoder.finish()) }
            if let audioDecoder {
                try enqueue(audioDecoder.finish())
                try finishSound()
            }
            return
        }
        if track == videoTrack?.id, let videoDecoder {
            if let tolerance = landing {
                // The keyframe the file was sought to: playback starts
                // there, where that's near enough.
                landing = nil
                land(at: sample.presentationTime, within: tolerance)
                if let audioDecoder {
                    for held in heldSound { try enqueue(audioDecoder.decode(held)) }
                }
                heldSound = []
            }
            add(try videoDecoder.decode(sample))
        } else if track == audioTrack?.id, let audioDecoder {
            guard landing == nil else {
                // Where the sound starts isn't known yet.
                heldSound.append(sample)
                return
            }
            try enqueue(audioDecoder.decode(sample))
        }
    }

    /// Starts playback at a seek's keyframe, not where the seek asked for,
    /// when the keyframe is before that by no more than the tolerance.
    private func land(at keyframe: MediaTime, within tolerance: MediaTime) {
        guard keyframe.isNumeric, keyframe < startTime else { return }
        let keyframe = max(keyframe, .zero)
        guard tolerance == .positiveInfinity || startTime - keyframe <= tolerance else { return }
        startTime = keyframe
        audioEnd = keyframe
        audioOrigin = keyframe
        position = keyframe
    }

    /// Pictures decoded, less those already passed.
    private func add(_ decoded: [SampleBuffer]) {
        pictures += decoded
        let now = currentTime
        while pictures.count > 1, pictures[1].presentationTime <= now {
            pictures.removeFirst()
        }
    }

    /// PCM to the output, cut to start no earlier than playback.
    private func enqueue(_ decoded: [SampleBuffer]) throws {
        guard output != nil, let audioFormat, let bytesPerFrame = audioFormat.bytesPerFrame else { return }
        for decoded in decoded {
            guard let pcm = trimmed(decoded, toStartAt: startTime).flatMap(withinItsTrack) else { continue }
            if !audioStarted {
                audioStarted = true
                let gap = Int(((pcm.presentationTime - startTime).seconds * audioFormat.sampleRate).rounded())
                if gap > 0 {
                    // The sound starts after playback does: silence until then,
                    // to keep in step.
                    let rate = Int32(audioFormat.sampleRate.rounded())
                    let silence = SampleBuffer(
                        content: .data(BlockBuffer(bytes: [UInt8](repeating: 0, count: gap * bytesPerFrame))),
                        format: .audio(audioFormat),
                        timing: SampleTiming(presentationTime: startTime, duration: MediaTime(value: Int64(gap), timescale: rate)),
                        sampleCount: gap, flags: .sync
                    )
                    audioOrigin = startTime
                    recent.append(silence)
                    try send(silence)
                    audioEnd = startTime + MediaTime(value: Int64(gap), timescale: rate)
                } else {
                    audioEnd = pcm.presentationTime
                    audioOrigin = audioEnd
                }
            }
            recent.append(pcm)
            try send(pcm)
            audioEnd = audioEnd + pcm.duration
        }
    }

    /// PCM from `time` on: nil when it ends by then, and cut where it
    /// starts before.
    private func trimmed(_ pcm: SampleBuffer, toStartAt time: MediaTime) -> SampleBuffer? {
        guard let audioFormat, let bytesPerFrame = audioFormat.bytesPerFrame else { return pcm }
        guard pcm.presentationTime + pcm.duration > time else { return nil }
        guard pcm.presentationTime < time, let data = pcm.data else { return pcm }
        let cut = min(Int(((time - pcm.presentationTime).seconds * audioFormat.sampleRate).rounded()), pcm.sampleCount)
        guard cut < pcm.sampleCount else { return nil }
        var pcm = pcm
        let rate = Int32(audioFormat.sampleRate.rounded())
        pcm.content = .data(data[cut * bytesPerFrame..<data.count])
        pcm.sampleCount -= cut
        pcm.timing.presentationTime = pcm.presentationTime + MediaTime(value: Int64(cut), timescale: rate)
        pcm.timing.duration = MediaTime(value: Int64(pcm.sampleCount), timescale: rate)
        return pcm
    }

    /// PCM up to where its track ends: an encoder pads its last packet,
    /// and the file says where the sound stops. Nil when it's all padding.
    private func withinItsTrack(_ pcm: SampleBuffer) -> SampleBuffer? {
        guard let end = soundEnd, let audioFormat, let bytesPerFrame = audioFormat.bytesPerFrame else { return pcm }
        let start = pcm.presentationTime
        guard start + pcm.duration > end else { return pcm }
        if start >= end {
            // Padding is a packet or so. More than that, and the track is
            // longer than the file says: all of it is played.
            guard (start - end).seconds >= 0.1 else { return nil }
            soundEnd = nil
            return pcm
        }
        guard let data = pcm.data else { return pcm }
        let kept = Int(((end - start).seconds * audioFormat.sampleRate).rounded())
        guard kept > 0 else { return nil }
        guard kept < pcm.sampleCount else { return pcm }
        var pcm = pcm
        pcm.content = .data(data[0..<kept * bytesPerFrame])
        pcm.sampleCount = kept
        pcm.timing.duration = MediaTime(value: Int64(kept), timescale: Int32(audioFormat.sampleRate.rounded()))
        return pcm
    }

    /// PCM to the output: as it is, or through the tempo, at another rate.
    private func send(_ pcm: SampleBuffer) throws {
        guard let output else { return }
        guard let tempo else {
            try output.enqueue(pcm)
            return
        }
        guard let data = pcm.data else { return }
        try sendStretched(tempo.process(data))
    }

    /// The last of the sound the tempo held back, at the file's end.
    private func finishSound() throws {
        guard let tempo, !tempoFinished else { return }
        tempoFinished = true
        try sendStretched(tempo.finish())
    }

    /// PCM from the tempo to the output, timed as the output plays it.
    private func sendStretched(_ data: BlockBuffer) throws {
        guard let output, let audioFormat, let bytesPerFrame = audioFormat.bytesPerFrame else { return }
        let frames = data.count / bytesPerFrame
        guard frames > 0 else { return }
        let duration = MediaTime(value: Int64(frames), timescale: Int32(audioFormat.sampleRate.rounded()))
        try output.enqueue(SampleBuffer(
            content: .data(data),
            format: .audio(audioFormat),
            timing: SampleTiming(presentationTime: outputGiven, duration: duration),
            sampleCount: frames, flags: .sync
        ))
        outputGiven = outputGiven + duration
    }
}
