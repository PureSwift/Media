import CSDL3
import MediaCore
import MediaPlayback
import Synchronization

/// Plays a player's sound through SDL3: an audio stream bound to a playback
/// device, which SDL converts and mixes for it.
///
/// It takes interleaved, little-endian PCM: 8-bit unsigned, 16- or 32-bit
/// signed, or 32-bit float. What's queued is the stream's; the device's own
/// buffer, a few milliseconds, isn't counted.
public final class SDLAudioOutput: AudioOutput {

    public enum Error: Swift.Error, Equatable, CustomStringConvertible {
        /// SDL failed, with its message.
        case sdl(String)
        /// PCM SDL's streams don't take.
        case unsupportedFormat(String)
        /// Sound was queued before the output was opened.
        case notOpen

        public var description: String {
            switch self {
            case .sdl(let message): "SDL: \(message)"
            case .unsupportedFormat(let format): "SDL can't play \(format)"
            case .notOpen: "the output isn't open"
            }
        }

        static var current: Error {
            .sdl(SDL_GetError().map { String(cString: $0) } ?? "unknown error")
        }
    }

    /// SDL's default playback device, which follows the system's choice.
    public static let defaultDevice = SDL_AudioDeviceID(0xFFFF_FFFF)

    /// The device it plays on.
    public let device: SDL_AudioDeviceID

    /// The PCM it was opened for.
    public private(set) var format: AudioFormat?

    private var stream: OpaquePointer?

    private var bytesPerFrame = 0

    private var paused = true

    private var loudness: Double = 1

    /// An output on `device`, SDL's default playback device unless told,
    /// once opened. SDL's audio is started by the first output, and left
    /// running when outputs go.
    public init(device: SDL_AudioDeviceID = SDLAudioOutput.defaultDevice) throws {
        try SDLAudioOutput.startAudio()
        self.device = device
    }

    /// Starts SDL's audio, once.
    static func startAudio() throws {
        try subsystem.withLock { isStarted in
            guard !isStarted else { return }
            guard SDL_InitSubSystem(SDL_InitFlags(SDL_INIT_AUDIO)) else { throw Error.current }
            isStarted = true
        }
    }

    deinit {
        let stream = stream
        SDLAudioOutput.subsystem.withLock { _ in
            if let stream { SDL_DestroyAudioStream(stream) }
        }
    }

    /// Whether SDL's audio was started here; held while it is, or a device
    /// is opened or closed. Players make their outputs on threads of their
    /// own, and SDL's subsystems aren't started or stopped safely from
    /// several threads at once: not audio by two outputs, and not audio by
    /// an output while the app's main thread starts or stops video, which
    /// stopping audio each time the last output went would risk again and
    /// again. So it's started once, and never stopped here.
    static let subsystem = Mutex<Bool>(false)

    public func open(_ format: AudioFormat) throws {
        guard format.codec == .linearPCM, let pcm = format.pcm, pcm.isInterleaved, !pcm.isBigEndian else {
            throw Error.unsupportedFormat(String(describing: format.pcm))
        }
        let sdlFormat: SDL_AudioFormat
        switch (pcm.sampleType, pcm.bitsPerSample) {
        case (.unsignedInteger, 8): sdlFormat = SDL_AUDIO_U8
        case (.signedInteger, 16): sdlFormat = SDL_AUDIO_S16LE
        case (.signedInteger, 32): sdlFormat = SDL_AUDIO_S32LE
        case (.float, 32): sdlFormat = SDL_AUDIO_F32LE
        default: throw Error.unsupportedFormat("\(pcm.bitsPerSample)-bit \(pcm.sampleType)")
        }
        let old = stream
        self.stream = nil
        var spec = SDL_AudioSpec(format: sdlFormat, channels: Int32(format.channelCount), freq: Int32(format.sampleRate.rounded()))
        let device = device
        // The device starts paused.
        let opened: OpaquePointer? = SDLAudioOutput.subsystem.withLock { _ in
            if let old { SDL_DestroyAudioStream(old) }
            return SDL_OpenAudioDeviceStream(device, &spec, nil, nil)
        }
        guard let stream = opened else { throw Error.current }
        self.stream = stream
        self.format = format
        self.bytesPerFrame = format.bytesPerFrame ?? 0
        self.paused = true
        SDL_SetAudioStreamGain(stream, Float(loudness))
    }

    public func enqueue(_ pcm: SampleBuffer) throws {
        guard let stream else { throw Error.notOpen }
        guard let data = pcm.data, !data.isEmpty else { return }
        let put = data.withUnsafeBytes { SDL_PutAudioStreamData(stream, $0.baseAddress, Int32(clamping: $0.count)) }
        guard put else { throw Error.current }
    }

    public var queuedDuration: MediaTime {
        guard let stream, let format, bytesPerFrame > 0 else { return .zero }
        // Changing the rate for a device at another, SDL holds back the last
        // few frames for what comes next: with nothing more to give the
        // device, all of it has played.
        guard SDL_GetAudioStreamAvailable(stream) > 0 else { return .zero }
        let bytes = max(Int(SDL_GetAudioStreamQueued(stream)), 0)
        return MediaTime(value: Int64(bytes / bytesPerFrame), timescale: Int32(format.sampleRate.rounded()))
    }

    public var isPaused: Bool {
        get { paused }
        set {
            paused = newValue
            guard let stream else { return }
            if newValue {
                SDL_PauseAudioStreamDevice(stream)
            } else {
                SDL_ResumeAudioStreamDevice(stream)
            }
        }
    }

    /// The stream's gain, which SDL applies as it plays.
    public var gain: Double {
        get { loudness }
        set {
            loudness = max(newValue, 0)
            guard let stream else { return }
            SDL_SetAudioStreamGain(stream, Float(loudness))
        }
    }

    public func flush() {
        guard let stream else { return }
        SDL_ClearAudioStream(stream)
    }
}
