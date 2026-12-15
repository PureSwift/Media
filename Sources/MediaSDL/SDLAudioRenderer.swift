import CSDL3
import Synchronization

/// Plays interleaved 32-bit float PCM that SDL asks a closure for as it
/// needs it, as Apple's audio units and queues are asked: on SDL's audio
/// thread, a few milliseconds ahead. SDL converts it for the device.
public final class SDLAudioRenderer: @unchecked Sendable {

    /// Fills `frames` frames of interleaved float PCM. Called on SDL's
    /// audio thread; the renderer can't be closed from it.
    public typealias Render = @Sendable (_ samples: UnsafeMutablePointer<Float>, _ frames: Int) -> Void

    public let sampleRate: Int

    public let channels: Int

    private let render: Render

    private var stream: OpaquePointer?

    /// Where the closure renders: only touched on SDL's audio thread.
    private var scratch: [Float] = []

    private let given = Atomic<Int>(0)

    private static let loudness = Atomic<UInt32>(Float(1).bitPattern)

    /// How loud every renderer of this program plays, 1 being as it is.
    public static var volume: Float {
        get { Float(bitPattern: loudness.load(ordering: .relaxed)) }
        set { loudness.store(newValue.bitPattern, ordering: .relaxed) }
    }

    /// A renderer on `device`, SDL's default playback device unless told,
    /// paused until `isPaused` is set false.
    public init(sampleRate: Int, channels: Int, device: SDL_AudioDeviceID = SDLAudioOutput.defaultDevice, render: @escaping Render) throws {
        guard sampleRate > 0, channels > 0 else { throw SDLAudioOutput.Error.unsupportedFormat("\(channels) channels at \(sampleRate) Hz") }
        try SDLAudioOutput.startAudio()
        self.sampleRate = sampleRate
        self.channels = channels
        self.render = render
        var spec = SDL_AudioSpec(format: SDL_AUDIO_F32LE, channels: Int32(channels), freq: Int32(sampleRate))
        // Its address, as SDL hands it back to the callback.
        let context = UInt(bitPattern: Unmanaged.passUnretained(self).toOpaque())
        let opened: OpaquePointer? = SDLAudioOutput.subsystem.withLock { _ in
            SDL_OpenAudioDeviceStream(device, &spec, { context, stream, additional, _ in
                guard let context, let stream, additional > 0 else { return }
                Unmanaged<SDLAudioRenderer>.fromOpaque(context).takeUnretainedValue().fill(stream, bytes: Int(additional))
            }, UnsafeMutableRawPointer(bitPattern: context))
        }
        guard let opened else { throw SDLAudioOutput.Error.current }
        self.stream = opened
    }

    deinit {
        close()
    }

    private func fill(_ stream: OpaquePointer, bytes: Int) {
        let bytesPerFrame = channels * MemoryLayout<Float>.size
        let frames = (bytes + bytesPerFrame - 1) / bytesPerFrame
        if scratch.count < frames * channels { scratch = [Float](repeating: 0, count: frames * channels) }
        scratch.withUnsafeMutableBufferPointer { samples in
            render(samples.baseAddress!, frames)
            let volume = Self.volume
            if volume != 1 {
                for index in 0..<(frames * channels) { samples[index] *= volume }
            }
            _ = SDL_PutAudioStreamData(stream, samples.baseAddress, Int32(frames * bytesPerFrame))
        }
        given.add(frames, ordering: .relaxed)
    }

    /// Whether the device holds instead of asking for PCM.
    public var isPaused: Bool {
        get {
            guard let stream else { return true }
            return SDL_AudioDevicePaused(SDL_GetAudioStreamDevice(stream))
        }
        set {
            guard let stream else { return }
            if newValue {
                SDL_PauseAudioStreamDevice(stream)
            } else {
                SDL_ResumeAudioStreamDevice(stream)
            }
        }
    }

    /// The frames rendered and sent on to the device: those rendered, less
    /// what SDL still holds.
    public var playedFrames: Int {
        let rendered = given.load(ordering: .relaxed)
        guard let stream else { return rendered }
        let held = max(Int(SDL_GetAudioStreamQueued(stream)), 0) / (channels * MemoryLayout<Float>.size)
        return max(rendered - held, 0)
    }

    /// Stops asking, and lets the device go. Not from the closure.
    public func close() {
        guard let stream else { return }
        self.stream = nil
        SDLAudioOutput.subsystem.withLock { _ in SDL_DestroyAudioStream(stream) }
    }

    /// The rate and channels of SDL's default playback device, which it
    /// converts to; nil without audio.
    public static func defaultDeviceFormat() -> (sampleRate: Int, channels: Int)? {
        guard (try? SDLAudioOutput.startAudio()) != nil else { return nil }
        var spec = SDL_AudioSpec()
        guard SDL_GetAudioDeviceFormat(SDLAudioOutput.defaultDevice, &spec, nil) else { return nil }
        return (Int(spec.freq), Int(spec.channels))
    }
}
