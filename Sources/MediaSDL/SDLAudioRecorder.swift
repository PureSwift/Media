import CSDL3

/// Records interleaved 32-bit float PCM, given to a closure as it comes, as
/// Apple's recording queues are: on SDL's audio thread. SDL converts it
/// from the device.
public final class SDLAudioRecorder: @unchecked Sendable {

    /// Given `frames` frames of interleaved float PCM. Called on SDL's
    /// audio thread; the recorder can't be closed from it.
    public typealias Record = @Sendable (_ samples: UnsafeMutablePointer<Float>, _ frames: Int) -> Void

    /// SDL's default recording device, which follows the system's choice.
    public static let defaultDevice = SDL_AudioDeviceID(0xFFFF_FFFE)

    public let sampleRate: Int

    public let channels: Int

    private let record: Record

    private var stream: OpaquePointer?

    /// What's read from the stream: only touched on SDL's audio thread.
    private var scratch: [Float] = []

    /// A recorder on `device`, SDL's default recording device unless told,
    /// paused until `isPaused` is set false.
    public init(sampleRate: Int, channels: Int, device: SDL_AudioDeviceID = SDLAudioRecorder.defaultDevice, record: @escaping Record) throws {
        guard sampleRate > 0, channels > 0 else { throw SDLAudioOutput.Error.unsupportedFormat("\(channels) channels at \(sampleRate) Hz") }
        try SDLAudioOutput.startAudio()
        self.sampleRate = sampleRate
        self.channels = channels
        self.record = record
        var spec = SDL_AudioSpec(format: SDL_AUDIO_F32LE, channels: Int32(channels), freq: Int32(sampleRate))
        // Its address, as SDL hands it back to the callback.
        let context = UInt(bitPattern: Unmanaged.passUnretained(self).toOpaque())
        let opened: OpaquePointer? = SDLAudioOutput.subsystem.withLock { _ in
            SDL_OpenAudioDeviceStream(device, &spec, { context, stream, _, _ in
                guard let context, let stream else { return }
                Unmanaged<SDLAudioRecorder>.fromOpaque(context).takeUnretainedValue().take(stream)
            }, UnsafeMutableRawPointer(bitPattern: context))
        }
        guard let opened else { throw SDLAudioOutput.Error.current }
        self.stream = opened
    }

    deinit {
        close()
    }

    private func take(_ stream: OpaquePointer) {
        let bytesPerFrame = channels * MemoryLayout<Float>.size
        let frames = max(Int(SDL_GetAudioStreamAvailable(stream)), 0) / bytesPerFrame
        guard frames > 0 else { return }
        if scratch.count < frames * channels { scratch = [Float](repeating: 0, count: frames * channels) }
        scratch.withUnsafeMutableBufferPointer { samples in
            let read = Int(SDL_GetAudioStreamData(stream, samples.baseAddress, Int32(frames * bytesPerFrame)))
            if read > 0 { record(samples.baseAddress!, read / bytesPerFrame) }
        }
    }

    /// Whether the device holds instead of recording.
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

    /// Stops recording, and lets the device go. Not from the closure.
    public func close() {
        guard let stream else { return }
        self.stream = nil
        SDLAudioOutput.subsystem.withLock { _ in SDL_DestroyAudioStream(stream) }
    }
}
