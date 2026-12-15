import Foundation
import Glibc
import MediaSDL

/// Plays buffers of audio in turn, as Apple's audio queues do: linear PCM or
/// coded audio, decoded and converted on an `AudioConverter`, to the system's
/// output through SDL, or rendered offline to a format of the caller's.
///
/// As with Apple's, a buffer is given back to the callback once played,
/// callbacks come on a thread of the queue's own unless a run loop or a
/// dispatch queue is given, and stopping at once, resetting or disposing
/// gives back what's still queued before it returns. Offline, a render gives
/// what's queued, fewer frames than asked once it runs out.
final class AudioQueue: @unchecked Sendable {

    /// What's told of a played buffer.
    enum Callback {
        case function(AudioQueueOutputCallback, UnsafeMutableRawPointer?)
        case block(AudioQueueOutputCallbackBlock)
        case input(AudioQueueInputCallback, UnsafeMutableRawPointer?)
        case inputBlock(AudioQueueInputCallbackBlock)
    }

    /// Where callbacks are made.
    enum Delivery {
        /// A thread of the queue's own.
        case own(DispatchQueue)
        case runLoop(RunLoop, RunLoop.Mode)
        case dispatch(DispatchQueue)
    }

    /// A buffer enqueued: where it's played to, in frames for PCM and
    /// packets for coded audio.
    struct Entry {
        let buffer: AudioQueueBufferRef
        let descriptions: [AudioStreamPacketDescription]
        /// The first and the end of what's played.
        var next: Int
        let end: Int
    }

    struct Listener {
        let id: AudioQueuePropertyID
        let proc: AudioQueuePropertyListenerProc
        let userData: UnsafeMutableRawPointer?
    }

    let format: AudioStreamBasicDescription
    private let pcm: PCMFormat?
    private let callback: Callback
    private let delivery: Delivery
    /// Taken again by what a tap's callback calls.
    private let lock = NSRecursiveLock()

    private var allocated: Set<AudioQueueBufferRef> = []
    private var queued: [Entry] = []

    private var converter: AudioConverterRef?
    private var renderRate: Double
    private var renderChannels: Int
    /// A description of float PCM at `renderRate` and `renderChannels`.
    private var renderFormat: AudioStreamBasicDescription
    /// A packet's description, given to the converter.
    private let packetDescription = UnsafeMutablePointer<AudioStreamPacketDescription>.allocate(capacity: 1)

    private var offlineFormat: AudioStreamBasicDescription?
    private var offlineConverter: AudioConverterRef?
    private var lastRenderTime: Double = 0

    private var renderer: SDLAudioRenderer?

    /// Started, and not stopped since.
    // Recording.
    private var recorder: SDLAudioRecorder?
    /// What's come from the device, not yet converted.
    private var captured: [Float] = []
    private var capturedRead = 0
    private var capturedFrames: Int64 = 0
    private var recordedPackets: Int64 = 0
    /// The packets in the buffer being filled, and when it started.
    private var filling: [AudioStreamPacketDescription] = []
    private var fillingStart = AudioTimeStamp()
    private var recorded: [Recorded] = []

    private(set) var tap: AudioQueueTap?
    private var tappedFrames: Int64 = 0

    private var isStarted = false
    private var isPaused = false
    /// What `kAudioQueueProperty_IsRunning` says.
    private var isRunning = false
    /// Whether what's queued ends the stream, to be played out.
    private var isDraining = false
    private var stopsWhenDrained = false
    private var disposesWhenDrained = false

    private var parameters: [AudioQueueParameterID: AudioQueueParameterValue] = [
        kAudioQueueParam_Volume: 1, kAudioQueueParam_PlayRate: 1, kAudioQueueParam_Pitch: 0,
        kAudioQueueParam_VolumeRampTime: 0, kAudioQueueParam_Pan: 0,
    ]
    private var cookie: [UInt8]?
    private var channelLayout: [UInt8]?
    private var decodeBufferFrames: UInt32
    private var meters: [AudioQueueLevelMeterState]
    private var isMetering = false
    private var timePitch: [AudioQueuePropertyID: UInt32] = [
        kAudioQueueProperty_EnableTimePitch: 0, kAudioQueueProperty_TimePitchAlgorithm: kAudioQueueTimePitchAlgorithm_Spectral,
        kAudioQueueProperty_TimePitchBypass: 0,
    ]
    private var listeners: [Listener] = []

    var reference: AudioQueueRef { AudioQueueRef(Unmanaged.passUnretained(self).toOpaque()) }

    private init(format: AudioStreamBasicDescription, callback: Callback, delivery: Delivery) {
        self.format = format
        self.pcm = PCMFormat(format)
        self.callback = callback
        self.delivery = delivery
        self.renderRate = format.mSampleRate
        self.renderChannels = Int(format.mChannelsPerFrame)
        self.renderFormat = AudioQueue.float(rate: format.mSampleRate, channels: Int(format.mChannelsPerFrame))
        self.decodeBufferFrames = UInt32((format.mSampleRate * 1.5).rounded())
        self.meters = Array(repeating: AudioQueueLevelMeterState(), count: Int(format.mChannelsPerFrame))
    }

    deinit {
        packetDescription.deallocate()
        if let converter { AudioConverterDispose(converter) }
        if let offlineConverter { AudioConverterDispose(offlineConverter) }
    }

    /// A queue for audio of `format`: `kAudio_ParamError` for a description
    /// without a rate, channels or format, and
    /// `kAudioConverterErr_FormatNotSupported` for audio it can't play.
    /// Whether it records, rather than plays.
    var isInput: Bool {
        switch callback {
        case .function, .block: false
        case .input, .inputBlock: true
        }
    }

    static func make(_ format: AudioStreamBasicDescription, callback: Callback, delivery: Delivery) -> (OSStatus, AudioQueue?) {
        guard format.mSampleRate > 0, format.mChannelsPerFrame > 0, format.mFormatID != 0 else { return (kAudio_ParamError, nil) }
        if format.mFormatID == kAudioFormatLinearPCM {
            guard PCMFormat(format) != nil else { return (kAudioConverterErr_FormatNotSupported, nil) }
        } else {
            let output = AudioQueue.float(rate: format.mSampleRate, channels: Int(format.mChannelsPerFrame))
            guard AudioConverter.make(from: format, to: output).1 != nil else { return (kAudioConverterErr_FormatNotSupported, nil) }
        }
        let queue = AudioQueue(format: format, callback: callback, delivery: delivery)
        return (noErr, queue)
    }

    /// A queue that records: retained, as its reference is.
    static func makeInput(_ format: AudioStreamBasicDescription, callback: Callback, delivery: Delivery) -> AudioQueue {
        let queue = AudioQueue(format: format, callback: callback, delivery: delivery)
        _ = Unmanaged.passRetained(queue)
        return queue
    }

    // MARK: Buffers

    func allocate(capacity: UInt32, packetDescriptions: UInt32) -> (OSStatus, AudioQueueBufferRef?) {
        let data = UnsafeMutableRawPointer.allocate(byteCount: max(Int(capacity), 1), alignment: 16)
        data.initializeMemory(as: UInt8.self, repeating: 0, count: max(Int(capacity), 1))
        var descriptions: UnsafeMutablePointer<AudioStreamPacketDescription>?
        if packetDescriptions > 0 {
            descriptions = .allocate(capacity: Int(packetDescriptions))
            descriptions!.initialize(repeating: AudioStreamPacketDescription(), count: Int(packetDescriptions))
        }
        let buffer = AudioQueueBufferRef.allocate(capacity: 1)
        buffer.initialize(to: AudioQueueBuffer(capacity: capacity, data: data, packetDescriptionCapacity: packetDescriptions,
                                               packetDescriptions: descriptions))
        lock.withLock { _ = allocated.insert(buffer) }
        return (noErr, buffer)
    }

    func free(_ buffer: AudioQueueBufferRef) -> OSStatus {
        lock.lock()
        guard allocated.contains(buffer) else {
            lock.unlock()
            return kAudioQueueErr_InvalidBuffer
        }
        guard !queued.contains(where: { $0.buffer == buffer }) else {
            lock.unlock()
            return kAudioQueueErr_BufferInQueue
        }
        allocated.remove(buffer)
        lock.unlock()
        Self.release(buffer)
        return noErr
    }

    private static func release(_ buffer: AudioQueueBufferRef) {
        buffer.pointee.mAudioData.deallocate()
        buffer.pointee.mPacketDescriptions?.deallocate()
        buffer.deinitialize(count: 1)
        buffer.deallocate()
    }

    func enqueue(_ buffer: AudioQueueBufferRef, descriptions: UnsafePointer<AudioStreamPacketDescription>?, count: UInt32,
                 trimStart: UInt32 = 0, trimEnd: UInt32 = 0, events: [AudioQueueParameterEvent] = []) -> OSStatus {
        lock.lock()
        defer { lock.unlock() }
        guard allocated.contains(buffer) else { return kAudioQueueErr_InvalidBuffer }
        if isInput {
            queued.append(Entry(buffer: buffer, descriptions: [], next: 0, end: 0))
            return noErr
        }
        let size = Int(buffer.pointee.mAudioDataByteSize)
        guard size > 0 else { return kAudioQueueErr_BufferEmpty }
        guard size <= Int(buffer.pointee.mAudioDataBytesCapacity) else { return kAudio_ParamError }
        let entry: Entry
        if let pcm {
            let frames = size / (pcm.bytesPerSample * pcm.channels)
            let start = min(Int(trimStart), frames)
            entry = Entry(buffer: buffer, descriptions: [], next: start, end: max(frames - Int(trimEnd), start))
        } else {
            var list: [AudioStreamPacketDescription]
            if let descriptions, count > 0 {
                list = Array(UnsafeBufferPointer(start: descriptions, count: Int(count)))
            } else if let own = buffer.pointee.mPacketDescriptions, buffer.pointee.mPacketDescriptionCount > 0 {
                list = Array(UnsafeBufferPointer(start: own, count: Int(buffer.pointee.mPacketDescriptionCount)))
            } else if format.mBytesPerPacket > 0 {
                let packetSize = Int(format.mBytesPerPacket)
                list = (0..<(size / packetSize)).map {
                    AudioStreamPacketDescription(mStartOffset: Int64($0 * packetSize), mVariableFramesInPacket: 0, mDataByteSize: UInt32(packetSize))
                }
            } else {
                return kAudio_ParamError
            }
            guard list.allSatisfy({ $0.mStartOffset >= 0 && Int($0.mStartOffset) + Int($0.mDataByteSize) <= size }) else { return kAudio_ParamError }
            entry = Entry(buffer: buffer, descriptions: list, next: 0, end: list.count)
        }
        for event in events { parameters[event.mID] = event.mValue }
        queued.append(entry)
        return noErr
    }

    // MARK: Rendering

    /// The converter's input: the next of the queued audio, which the
    /// converter copies as it takes it. Called with the lock held.
    private static let input: AudioConverterComplexInputDataProc = { _, ioPackets, ioData, descriptionsOut, userData in
        Unmanaged<AudioQueue>.fromOpaque(userData!).takeUnretainedValue().supply(ioPackets, UnsafeMutableAudioBufferListPointer(ioData), descriptionsOut)
    }

    /// What the input says while it waits for more.
    private static let waiting: OSStatus = 0x7761_6974  // 'wait'

    /// Buffers played since callbacks were last made.
    private var played: [AudioQueueBufferRef] = []

    private func supply(_ ioPackets: UnsafeMutablePointer<UInt32>, _ buffers: UnsafeMutableAudioBufferListPointer,
                        _ descriptionsOut: UnsafeMutablePointer<UnsafeMutablePointer<AudioStreamPacketDescription>?>?) -> OSStatus {
        while let head = queued.first, head.next >= head.end {
            played.append(head.buffer)
            queued.removeFirst()
        }
        guard var head = queued.first else {
            ioPackets.pointee = 0
            return isDraining ? noErr : Self.waiting
        }
        let data = head.buffer.pointee.mAudioData
        if let pcm {
            let frames = min(Int(ioPackets.pointee), head.end - head.next)
            let size = Int(head.buffer.pointee.mAudioDataByteSize)
            if pcm.isInterleaved {
                buffers[0].mData = data + head.next * pcm.bytesPerSample * pcm.channels
                buffers[0].mDataByteSize = UInt32(frames * pcm.bytesPerSample * pcm.channels)
            } else {
                // A buffer of planar PCM holds its channels one after another.
                let plane = size / pcm.channels
                for channel in 0..<min(pcm.channels, buffers.count) {
                    buffers[channel].mData = data + channel * plane + head.next * pcm.bytesPerSample
                    buffers[channel].mDataByteSize = UInt32(frames * pcm.bytesPerSample)
                }
            }
            ioPackets.pointee = UInt32(frames)
            head.next += frames
        } else {
            let description = head.descriptions[head.next]
            buffers[0].mData = data + Int(description.mStartOffset)
            buffers[0].mDataByteSize = description.mDataByteSize
            packetDescription.pointee = AudioStreamPacketDescription(
                mStartOffset: 0, mVariableFramesInPacket: description.mVariableFramesInPacket, mDataByteSize: description.mDataByteSize)
            descriptionsOut?.pointee = packetDescription
            ioPackets.pointee = 1
            head.next += 1
        }
        queued[0] = head
        if head.next >= head.end {
            played.append(head.buffer)
            queued.removeFirst()
        }
        return noErr
    }

    /// Makes the converter to `renderFormat` if there's none.
    private func prepare() -> OSStatus {
        guard converter == nil else { return noErr }
        var made: AudioConverterRef?
        var input = format
        var output = renderFormat
        let status = AudioConverterNew(&input, &output, &made)
        guard status == noErr, let made else { return kAudioQueueErr_CodecNotFound }
        // A change of rate starts at once, as Apple's queues do: its
        // filter's delay as silence, not frames held back.
        var none = kConverterPrimeMethod_None
        _ = AudioConverterSetProperty(made, kAudioConverterPrimeMethod, 4, &none)
        if let cookie {
            cookie.withUnsafeBytes { bytes in
                _ = AudioConverterSetProperty(made, kAudioConverterDecompressionMagicCookie, UInt32(bytes.count), bytes.baseAddress!)
            }
        }
        converter = made
        return noErr
    }

    /// Renders up to `frames` frames of float PCM at the render format:
    /// how many, fewer once what's queued runs out, and whether the stream
    /// ended. Called with the lock held.
    private func produce(_ out: UnsafeMutablePointer<Float>, _ frames: Int) -> (frames: Int, ended: Bool) {
        guard prepare() == noErr, let converter else { return (0, false) }
        let channels = renderChannels
        var produced = 0
        var ended = false
        let list = AudioBufferList.allocate(maximumBuffers: 1)
        defer { Glibc.free(list.unsafeMutablePointer) }
        let context = Unmanaged.passUnretained(self).toOpaque()
        while produced < frames {
            list[0] = AudioBuffer(mNumberChannels: UInt32(channels), mDataByteSize: UInt32((frames - produced) * channels * 4),
                                  mData: UnsafeMutableRawPointer(out + produced * channels))
            var packets = UInt32(frames - produced)
            let status = AudioConverterFillComplexBuffer(converter, Self.input, context, &packets, list.unsafeMutablePointer, nil)
            produced += Int(packets)
            if status == noErr, packets == 0 {
                ended = true
                break
            }
            if status != noErr || packets == 0 { break }
        }
        if ended {
            AudioConverterReset(converter)
            isDraining = false
        }
        // The rest of what was played, now the converter has it.
        while let head = queued.first, head.next >= head.end {
            played.append(head.buffer)
            queued.removeFirst()
        }
        // Before the volume wherever the tap is, as Apple's: that's not one
        // of the effects.
        if tap != nil { produced = tapped(out, produced, ended: ended) }
        let volume = min(max(parameters[kAudioQueueParam_Volume] ?? 1, 0), 1)
        if volume != 1 {
            for index in 0..<(produced * channels) { out[index] *= volume }
        }
        if isMetering { measure(out, produced) }
        return (produced, ended)
    }

    private func measure(_ samples: UnsafeMutablePointer<Float>, _ frames: Int) {
        guard frames > 0 else { return }
        let channels = renderChannels
        meters = (0..<channels).map { channel in
            var peak: Float = 0
            var sum: Float = 0
            for frame in 0..<frames {
                let value = abs(samples[frame * channels + channel])
                peak = max(peak, value)
                sum += value * value
            }
            return AudioQueueLevelMeterState(mAveragePower: (sum / Float(frames)).squareRoot(), mPeakPower: peak)
        }
    }

    /// The played buffers, to be called back.
    private func takePlayed() -> [AudioQueueBufferRef] {
        defer { played.removeAll() }
        return played
    }

    /// What SDL asks for: on SDL's audio thread.
    private func renderLive(_ out: UnsafeMutablePointer<Float>, _ frames: Int) {
        lock.lock()
        let result = isStarted && !isPaused ? produce(out, frames) : (frames: 0, ended: false)
        let buffers = takePlayed()
        let stops = result.ended && stopsWhenDrained
        if stops { stopsWhenDrained = false }
        lock.unlock()
        for index in (result.frames * renderChannels)..<(frames * renderChannels) { out[index] = 0 }
        deliver(buffers)
        if stops { later { self.finishStopping() } }
    }

    // MARK: Running

    func start() -> OSStatus {
        lock.lock()
        if isStarted, !isPaused {
            lock.unlock()
            return noErr
        }
        if isPaused {
            isPaused = false
            renderer?.isPaused = false
            recorder?.isPaused = false
            lock.unlock()
            return noErr
        }
        if offlineFormat == nil {
            renderRate = format.mSampleRate
            renderChannels = Int(format.mChannelsPerFrame)
            renderFormat = Self.float(rate: renderRate, channels: renderChannels)
        }
        if isInput {
            let status = startRecording()
            lock.unlock()
            if status == noErr { notify(kAudioQueueProperty_IsRunning) }
            return status
        }
        let prepared = prepare()
        guard prepared == noErr else {
            lock.unlock()
            return prepared
        }
        isStarted = true
        isDraining = false
        stopsWhenDrained = false
        var startsRunning = false
        if offlineFormat == nil {
            let context = Unmanaged.passUnretained(self)
            do {
                renderer = try SDLAudioRenderer(sampleRate: Int(renderRate.rounded()), channels: renderChannels) { samples, frames in
                    context.takeUnretainedValue().renderLive(samples, frames)
                }
            } catch {
                isStarted = false
                lock.unlock()
                return kAudioQueueErr_CannotStart
            }
            renderer?.isPaused = false
            startsRunning = !isRunning
            isRunning = true
        }
        lock.unlock()
        if startsRunning { notify(kAudioQueueProperty_IsRunning) }
        return noErr
    }

    func pause() -> OSStatus {
        lock.withLock {
            guard isStarted else { return }
            isPaused = true
            renderer?.isPaused = true
            recorder?.isPaused = true
        }
        return noErr
    }

    func stop(immediately: Bool) -> OSStatus {
        lock.lock()
        guard isStarted else {
            lock.unlock()
            return noErr
        }
        if !immediately, !isPaused, !isInput {
            isDraining = true
            stopsWhenDrained = true
            lock.unlock()
            return noErr
        }
        lock.unlock()
        stopNow()
        return noErr
    }

    /// Stops at once: what's still queued is given back before it returns.
    private func stopNow() {
        lock.lock()
        let renderer = renderer
        self.renderer = nil
        let recorder = recorder
        self.recorder = nil
        lock.unlock()
        renderer?.close()
        recorder?.close()
        lock.lock()
        let recordings = isInput ? finishRecording() : []
        let buffers = takePlayed() + queued.map(\.buffer)
        queued.removeAll()
        if let converter { AudioConverterReset(converter) }
        isStarted = false
        isPaused = false
        isDraining = false
        stopsWhenDrained = false
        let wasRunning = isRunning
        isRunning = false
        lock.unlock()
        if !recordings.isEmpty { now { self.call(recordings) } }
        deliverNow(buffers, notifying: wasRunning)
    }

    /// Stops once what was queued has played, on the callbacks' thread.
    private func finishStopping() {
        lock.lock()
        let disposes = disposesWhenDrained
        lock.unlock()
        stopNow()
        if disposes { dispose() }
    }

    func reset() -> OSStatus {
        lock.lock()
        let buffers = takePlayed() + queued.map(\.buffer)
        queued.removeAll()
        if let converter { AudioConverterReset(converter) }
        isDraining = false
        lock.unlock()
        deliverNow(buffers, notifying: false)
        return noErr
    }

    func flush() -> OSStatus {
        lock.withLock {
            if isStarted { isDraining = true }
        }
        return noErr
    }

    func prime(_ frames: UInt32) -> (OSStatus, UInt32) {
        lock.lock()
        defer { lock.unlock() }
        let status = prepare()
        guard status == noErr else { return (status, 0) }
        // Packets for coded audio, frames for PCM.
        let units = queued.reduce(0) { $0 + ($1.end - $1.next) }
        let queuedFrames = pcm == nil ? units * Int(max(format.mFramesPerPacket, 1)) : units
        return (noErr, UInt32(frames == 0 ? queuedFrames : min(Int(frames), queuedFrames)))
    }

    /// Ends the queue; at once, or once what's queued has played.
    func dispose(immediately: Bool = true) {
        if !immediately {
            lock.lock()
            if isStarted, !isPaused, !isInput {
                disposesWhenDrained = true
                isDraining = true
                stopsWhenDrained = true
                lock.unlock()
                return
            }
            lock.unlock()
        }
        stopNow()
        lock.lock()
        let buffers = allocated
        allocated.removeAll()
        listeners.removeAll()
        lock.unlock()
        for buffer in buffers { Self.release(buffer) }
        Unmanaged.passUnretained(self).release()
    }

    // MARK: Time

    func currentTime(_ time: UnsafeMutablePointer<AudioTimeStamp>?) -> OSStatus {
        lock.lock()
        defer { lock.unlock() }
        guard isStarted, isRunning else { return kAudioQueueErr_InvalidRunState }
        var stamp = AudioTimeStamp()
        if isInput {
            stamp.mSampleTime = Double(capturedFrames)
        } else if let renderer {
            stamp.mSampleTime = Double(renderer.playedFrames)
        } else {
            stamp.mSampleTime = lastRenderTime * format.mSampleRate / renderRate
        }
        if isPaused {
            stamp.mFlags = .sampleTimeValid
        } else {
            stamp.mHostTime = Self.hostTime()
            stamp.mRateScalar = 1
            stamp.mFlags = [.sampleTimeValid, .hostTimeValid, .rateScalarValid]
        }
        time?.pointee = stamp
        return noErr
    }

    /// The host's clock in nanoseconds.
    static func hostTime() -> UInt64 {
        var now = timespec()
        clock_gettime(CLOCK_MONOTONIC, &now)
        return UInt64(now.tv_sec) * 1_000_000_000 + UInt64(now.tv_nsec)
    }

    // MARK: Offline rendering

    func setOfflineFormat(_ format: AudioStreamBasicDescription?) -> OSStatus {
        lock.lock()
        defer { lock.unlock() }
        guard !isStarted else { return kAudioQueueErr_InvalidRunState }
        guard let format else {
            offlineFormat = nil
            return noErr
        }
        guard format.mFormatID == kAudioFormatLinearPCM, let output = PCMFormat(format), format.mSampleRate > 0 else {
            return kAudioConverterErr_FormatNotSupported
        }
        if let offlineConverter { AudioConverterDispose(offlineConverter) }
        offlineConverter = nil
        offlineFormat = format
        renderRate = format.mSampleRate
        renderChannels = output.channels
        renderFormat = Self.float(rate: renderRate, channels: renderChannels)
        if let converter { AudioConverterDispose(converter) }
        converter = nil
        if !(output.isFloat && output.bits == 32 && output.isInterleaved && !output.isBigEndian) {
            var input = renderFormat
            var output = format
            var made: AudioConverterRef?
            guard AudioConverterNew(&input, &output, &made) == noErr else { return kAudioConverterErr_FormatNotSupported }
            offlineConverter = made
        }
        meters = Array(repeating: AudioQueueLevelMeterState(), count: renderChannels)
        return noErr
    }

    func renderOffline(_ time: UnsafePointer<AudioTimeStamp>, _ buffer: AudioQueueBufferRef, _ frames: UInt32) -> OSStatus {
        lock.lock()
        guard let offlineFormat, let output = PCMFormat(offlineFormat) else {
            lock.unlock()
            return kAudioQueueErr_InvalidOfflineMode
        }
        let bytesPerFrame = output.bytesPerSample * output.channels
        let count = Int(frames)
        guard count * bytesPerFrame <= Int(buffer.pointee.mAudioDataBytesCapacity) else {
            lock.unlock()
            return kAudio_ParamError
        }
        var samples = [Float](repeating: 0, count: max(count * renderChannels, 1))
        var rendered = count
        var startsRunning = false
        var stops = false
        if count > 0, isStarted, !isPaused {
            if !isRunning {
                isRunning = true
                startsRunning = true
            }
            let draining = isDraining
            let result = samples.withUnsafeMutableBufferPointer { produce($0.baseAddress!, count) }
            // Once it's told the stream ends, it gives silence after it.
            rendered = draining ? count : result.frames
            stops = result.ended && stopsWhenDrained
            if stops { stopsWhenDrained = false }
            // Its time is that of the last render that gave audio.
            if result.frames > 0 { lastRenderTime = time.pointee.mSampleTime }
        } else if count == 0 {
            rendered = 0
        }
        if let offlineConverter, rendered > 0 {
            var size = UInt32(rendered * bytesPerFrame)
            samples.withUnsafeBytes { bytes in
                _ = AudioConverterConvertBuffer(offlineConverter, UInt32(rendered * renderChannels * 4), bytes.baseAddress!, &size, buffer.pointee.mAudioData)
            }
        } else if rendered > 0 {
            samples.withUnsafeBytes { buffer.pointee.mAudioData.copyMemory(from: $0.baseAddress!, byteCount: rendered * bytesPerFrame) }
        }
        buffer.pointee.mAudioDataByteSize = UInt32(rendered * bytesPerFrame)
        let buffers = takePlayed()
        lock.unlock()
        if startsRunning { notify(kAudioQueueProperty_IsRunning) }
        deliver(buffers)
        if stops { later { self.finishStopping() } }
        return noErr
    }

    // MARK: Callbacks

    /// Runs `work` where callbacks are made, later.
    private func later(_ work: @escaping @Sendable () -> Void) {
        switch delivery {
        case .own(let queue), .dispatch(let queue):
            queue.async { Self.delivering(self) { work() } }
        case .runLoop(let loop, let mode):
            loop.perform(inModes: [mode]) { Self.delivering(self) { work() } }
        }
    }

    /// Runs `work` where callbacks are made, and waits for it: at once
    /// when called from there.
    private func now(_ work: @escaping @Sendable () -> Void) {
        if Self.isDelivering(self) {
            work()
            return
        }
        switch delivery {
        case .own(let queue), .dispatch(let queue):
            queue.sync { Self.delivering(self) { work() } }
        case .runLoop(let loop, let mode):
            if loop === RunLoop.current {
                Self.delivering(self) { work() }
                return
            }
            let done = DispatchSemaphore(value: 0)
            loop.perform(inModes: [mode]) {
                Self.delivering(self) { work() }
                done.signal()
            }
            done.wait()
        }
    }

    private static let deliveringKey = "MediaAudioQueueDelivering"

    private static func delivering(_ queue: AudioQueue, _ work: () -> Void) {
        let dictionary = Thread.current.threadDictionary
        let previous = dictionary[deliveringKey]
        dictionary[deliveringKey] = ObjectIdentifier(queue).hashValue
        work()
        dictionary[deliveringKey] = previous
    }

    private static func isDelivering(_ queue: AudioQueue) -> Bool {
        Thread.current.threadDictionary[deliveringKey] as? Int == ObjectIdentifier(queue).hashValue
    }

    private func call(_ buffers: [AudioQueueBufferRef]) {
        let reference = reference
        for buffer in buffers {
            switch callback {
            case .function(let function, let userData): function(userData, reference, buffer)
            case .block(let block): block(reference, buffer)
            case .input, .inputBlock: break
            }
        }
    }

    private func deliver(_ buffers: [AudioQueueBufferRef]) {
        guard !buffers.isEmpty else { return }
        let sendable = UncheckedBuffers(buffers)
        later { self.call(sendable.buffers) }
    }

    private func deliverNow(_ buffers: [AudioQueueBufferRef], notifying: Bool) {
        guard !buffers.isEmpty || notifying else { return }
        let sendable = UncheckedBuffers(buffers)
        now {
            self.call(sendable.buffers)
            if notifying { self.tell(kAudioQueueProperty_IsRunning) }
        }
    }

    private func notify(_ id: AudioQueuePropertyID) {
        later { self.tell(id) }
    }

    private func tell(_ id: AudioQueuePropertyID) {
        let reference = reference
        for listener in lock.withLock({ listeners.filter { $0.id == id } }) {
            listener.proc(listener.userData, reference, id)
        }
    }

    // MARK: Properties and parameters

    func addListener(_ id: AudioQueuePropertyID, _ proc: @escaping AudioQueuePropertyListenerProc, _ userData: UnsafeMutableRawPointer?) -> OSStatus {
        lock.withLock { listeners.append(Listener(id: id, proc: proc, userData: userData)) }
        return noErr
    }

    /// Apple's matches the function as well; a Swift function can't be
    /// compared, so here it's the property and the user data.
    func removeListener(_ id: AudioQueuePropertyID, _ userData: UnsafeMutableRawPointer?) -> OSStatus {
        lock.withLock { listeners.removeAll { $0.id == id && $0.userData == userData } }
        return noErr
    }

    func parameter(_ id: AudioQueueParameterID) -> AudioQueueParameterValue? {
        lock.withLock { parameters[id] }
    }

    func setParameter(_ id: AudioQueueParameterID, _ value: AudioQueueParameterValue) -> OSStatus {
        lock.withLock {
            guard parameters[id] != nil else { return kAudioQueueErr_InvalidParameter }
            parameters[id] = value
            return noErr
        }
    }

    /// A property's bytes, or why there are none.
    func property(_ id: AudioQueuePropertyID) -> (OSStatus, [UInt8]) {
        lock.lock()
        defer { lock.unlock() }
        switch id {
        case kAudioQueueProperty_IsRunning: return (noErr, Self.bytes(UInt32(isRunning ? 1 : 0)))
        case kAudioQueueProperty_StreamDescription: return (noErr, Self.bytes(format))
        case kAudioQueueProperty_DecodeBufferSizeFrames: return (noErr, Self.bytes(decodeBufferFrames))
        case kAudioQueueProperty_EnableLevelMetering: return (noErr, Self.bytes(UInt32(isMetering ? 1 : 0)))
        case kAudioQueueProperty_CurrentLevelMeter: return (noErr, meters.flatMap { Self.bytes($0) })
        case kAudioQueueProperty_CurrentLevelMeterDB:
            let decibels = meters.map {
                AudioQueueLevelMeterState(mAveragePower: Self.decibels($0.mAveragePower), mPeakPower: Self.decibels($0.mPeakPower))
            }
            return (noErr, decibels.flatMap { Self.bytes($0) })
        case kAudioQueueDeviceProperty_SampleRate:
            return (noErr, Self.bytes(Float64(SDLAudioRenderer.defaultDeviceFormat()?.sampleRate ?? 48000)))
        case kAudioQueueDeviceProperty_NumberChannels:
            return (noErr, Self.bytes(UInt32(SDLAudioRenderer.defaultDeviceFormat()?.channels ?? 2)))
        case kAudioQueueProperty_CurrentDevice: return (noErr, Self.bytes(UInt(0)))
        case kAudioQueueProperty_MagicCookie where isInput:
            guard prepareRecording() == noErr, let converter, let cookie = AudioConverter.from(converter).compressionCookie() else {
                return (kAudioQueueErr_InvalidProperty, [])
            }
            return (noErr, cookie)
        case kAudioQueueProperty_MaximumOutputPacketSize where isInput:
            return (noErr, Self.bytes(maximumPacketSize))
        case kAudioQueueProperty_MagicCookie:
            guard let cookie else { return (kAudioQueueErr_InvalidProperty, []) }
            return (noErr, cookie)
        case kAudioQueueProperty_ChannelLayout:
            guard let channelLayout else { return (kAudioQueueErr_InvalidProperty, []) }
            return (noErr, channelLayout)
        case kAudioQueueProperty_ConverterError: return (noErr, Self.bytes(UInt32(0)))
        case kAudioQueueProperty_EnableTimePitch, kAudioQueueProperty_TimePitchAlgorithm, kAudioQueueProperty_TimePitchBypass:
            return (noErr, Self.bytes(timePitch[id] ?? 0))
        default: return (kAudioQueueErr_InvalidProperty, [])
        }
    }

    func setProperty(_ id: AudioQueuePropertyID, _ bytes: [UInt8]) -> OSStatus {
        lock.lock()
        defer { lock.unlock() }
        func value<T>(_ type: T.Type) -> T? {
            guard bytes.count >= MemoryLayout<T>.size else { return nil }
            return bytes.withUnsafeBytes { $0.loadUnaligned(as: T.self) }
        }
        switch id {
        case kAudioQueueProperty_MagicCookie:
            cookie = bytes
            if let converter {
                bytes.withUnsafeBytes { _ = AudioConverterSetProperty(converter, kAudioConverterDecompressionMagicCookie, UInt32($0.count), $0.baseAddress!) }
            }
        case kAudioQueueProperty_ChannelLayout:
            channelLayout = bytes
        case kAudioQueueProperty_DecodeBufferSizeFrames:
            guard let frames = value(UInt32.self) else { return kAudioQueueErr_InvalidPropertySize }
            decodeBufferFrames = frames
        case kAudioQueueProperty_EnableLevelMetering:
            guard let enabled = value(UInt32.self) else { return kAudioQueueErr_InvalidPropertySize }
            isMetering = enabled != 0
        case kAudioQueueProperty_EnableTimePitch, kAudioQueueProperty_TimePitchAlgorithm, kAudioQueueProperty_TimePitchBypass:
            guard !isStarted else { return kAudioQueueErr_InvalidRunState }
            guard let setting = value(UInt32.self) else { return kAudioQueueErr_InvalidPropertySize }
            timePitch[id] = setting
        case kAudioQueueProperty_CurrentDevice:
            break
        case kAudioQueueProperty_IsRunning, kAudioQueueProperty_StreamDescription, kAudioQueueProperty_CurrentLevelMeter,
             kAudioQueueProperty_CurrentLevelMeterDB, kAudioQueueDeviceProperty_SampleRate, kAudioQueueDeviceProperty_NumberChannels,
             kAudioQueueProperty_ConverterError:
            return kAudioQueueErr_InvalidPropertyValue
        default:
            return kAudioQueueErr_InvalidProperty
        }
        return noErr
    }

    /// Interleaved 32-bit float PCM, as the queue renders.
    static func float(rate: Double, channels: Int) -> AudioStreamBasicDescription {
        .linearPCM(rate: rate, channels: UInt32(channels), bits: 32, float: true)
    }

    static func bytes<T>(_ value: T) -> [UInt8] {
        withUnsafeBytes(of: value) { Array($0) }
    }

    private static func decibels(_ power: Float) -> Float {
        power > 0 ? 20 * log10(power) : -120
    }
}

// MARK: - Recording

/// A buffer recorded into, for its callback.
struct Recorded: @unchecked Sendable {
    let buffer: AudioQueueBufferRef
    let start: AudioTimeStamp
    let descriptions: [AudioStreamPacketDescription]
}

extension AudioQueue {

    private static let recording: AudioConverterComplexInputDataProc = { _, ioPackets, ioData, _, userData in
        Unmanaged<AudioQueue>.fromOpaque(userData!).takeUnretainedValue().giveCaptured(ioPackets, ioData)
    }

    /// Gives the converter what's been captured.
    private func giveCaptured(_ ioPackets: UnsafeMutablePointer<UInt32>, _ ioData: UnsafeMutablePointer<AudioBufferList>) -> OSStatus {
        let channels = renderChannels
        let frames = min(Int(ioPackets.pointee), (captured.count - capturedRead) / channels)
        ioPackets.pointee = UInt32(frames)
        guard frames > 0 else { return isDraining ? noErr : Self.waiting }
        captured.withUnsafeMutableBytes {
            ioData.pointee.mBuffers.mData = $0.baseAddress! + capturedRead * 4
            ioData.pointee.mBuffers.mDataByteSize = UInt32(frames * channels * 4)
        }
        capturedRead += frames * channels
        return noErr
    }

    /// The converter from the device's floats to what's recorded.
    private func prepareRecording() -> OSStatus {
        guard converter == nil else { return noErr }
        if pcm?.isInterleaved == false, renderChannels > 1 { return kAudioConverterErr_FormatNotSupported }
        var input = renderFormat, output = format
        return AudioConverterNew(&input, &output, &converter) == noErr ? noErr : kAudioQueueErr_CodecNotFound
    }

    /// The most a packet recorded takes.
    private var maximumPacketSize: UInt32 {
        guard format.mBytesPerPacket == 0 else { return format.mBytesPerPacket }
        guard prepareRecording() == noErr, let converter else { return 0 }
        var size: UInt32 = 0, count: UInt32 = 4
        AudioConverterGetProperty(converter, kAudioConverterPropertyMaximumOutputPacketSize, &count, &size)
        return size
    }

    private func startRecording() -> OSStatus {
        let prepared = prepareRecording()
        guard prepared == noErr else { return prepared }
        (capturedFrames, recordedPackets, tappedFrames, isDraining) = (0, 0, 0, false)
        let context = Unmanaged.passUnretained(self)
        do {
            recorder = try SDLAudioRecorder(sampleRate: Int(renderRate.rounded()), channels: renderChannels) { samples, frames in
                context.takeUnretainedValue().record(samples, frames)
            }
        } catch {
            return kAudioQueueErr_CannotStart
        }
        isStarted = true
        isRunning = true
        recorder?.isPaused = false
        return noErr
    }

    /// Takes what the device recorded, on its thread.
    private func record(_ samples: UnsafeMutablePointer<Float>, _ frames: Int) {
        lock.lock()
        var recordings: [Recorded] = []
        if isStarted, !isPaused {
            let frames = tapped(samples, frames, ended: false)
            if isMetering { measure(samples, frames) }
            captured.removeFirst(capturedRead)
            capturedRead = 0
            captured += UnsafeBufferPointer(start: samples, count: frames * renderChannels)
            capturedFrames += Int64(frames)
            fill()
            // What there's no buffer for is lost, but for a second of it.
            let most = Int(renderRate) * renderChannels
            if captured.count - capturedRead > most { capturedRead = captured.count - most }
            swap(&recordings, &recorded)
        }
        lock.unlock()
        if !recordings.isEmpty { later { [recordings] in self.call(recordings) } }
    }

    /// Converts what's captured into the buffers queued, until it or they
    /// run out.
    private func fill() {
        guard let converter else { return }
        let packetSize = max(Int(maximumPacketSize), 1)
        while let head = queued.first {
            let buffer = head.buffer
            if filling.isEmpty {
                buffer.pointee.mAudioDataByteSize = 0
                var start = AudioTimeStamp()
                start.mSampleTime = Double(recordedPackets * Int64(max(format.mFramesPerPacket, 1)))
                start.mHostTime = Self.hostTime()
                start.mRateScalar = 1
                start.mFlags = [.sampleTimeValid, .hostTimeValid, .rateScalarValid]
                fillingStart = start
            }
            let used = Int(buffer.pointee.mAudioDataByteSize)
            let room = (Int(buffer.pointee.mAudioDataBytesCapacity) - used) / packetSize
            guard room > 0 else {
                finishBuffer()
                continue
            }
            var packets = UInt32(format.mBytesPerPacket > 0 ? room : 1)
            var description = AudioStreamPacketDescription()
            var list = AudioBufferList(mNumberBuffers: 1, mBuffers: AudioBuffer(
                mNumberChannels: UInt32(renderChannels), mDataByteSize: UInt32(Int(buffer.pointee.mAudioDataBytesCapacity) - used),
                mData: buffer.pointee.mAudioData + used))
            let context = Unmanaged.passUnretained(self).toOpaque()
            AudioConverterFillComplexBuffer(converter, Self.recording, context, &packets, &list, &description)
            guard packets > 0 else { return }
            if format.mBytesPerPacket > 0 {
                // Only whether there's anything: they're all alike.
                filling = [AudioStreamPacketDescription()]
            } else {
                description.mStartOffset = Int64(used)
                filling.append(description)
            }
            buffer.pointee.mAudioDataByteSize += list.mBuffers.mDataByteSize
            recordedPackets += Int64(packets)
        }
    }

    private func finishBuffer() {
        let head = queued.removeFirst()
        recorded.append(Recorded(buffer: head.buffer, start: fillingStart, descriptions: format.mBytesPerPacket > 0 ? [] : filling))
        filling = []
    }

    /// Fills a buffer with what's left, and gives the others back empty.
    private func finishRecording() -> [Recorded] {
        isDraining = true
        fill()
        while let head = queued.first {
            if filling.isEmpty { head.buffer.pointee.mAudioDataByteSize = 0 }
            finishBuffer()
        }
        captured = []
        capturedRead = 0
        defer { recorded = [] }
        return recorded
    }

    private func call(_ recordings: [Recorded]) {
        let reference = reference
        for recording in recordings {
            var start = recording.start
            recording.descriptions.withUnsafeBufferPointer { descriptions in
                let list = descriptions.isEmpty ? nil : descriptions.baseAddress
                switch callback {
                case .input(let function, let userData):
                    function(userData, reference, recording.buffer, &start, UInt32(descriptions.count), list)
                case .inputBlock(let block):
                    block(reference, recording.buffer, &start, UInt32(descriptions.count), list)
                case .function, .block: break
                }
            }
        }
    }

    // MARK: Taps

    /// Has `tap` hear what's played or recorded: one at a time.
    func setTap(_ tap: AudioQueueTap) -> OSStatus {
        lock.withLock {
            guard self.tap == nil else { return kAudioQueueErr_TooManyTaps }
            self.tap = tap
            return noErr
        }
    }

    func removeTap(_ tap: AudioQueueTap) {
        lock.withLock { if self.tap === tap { self.tap = nil } }
    }

    /// What a tap hears: each channel's floats apart.
    var tapFormat: AudioStreamBasicDescription {
        lock.withLock {
            AudioStreamBasicDescription(
                mSampleRate: renderRate, mFormatID: kAudioFormatLinearPCM,
                mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked | kAudioFormatFlagIsNonInterleaved, mBytesPerPacket: 4,
                mFramesPerPacket: 1, mBytesPerFrame: 4, mChannelsPerFrame: UInt32(renderChannels), mBitsPerChannel: 32, mReserved: 0
            )
        }
    }

    /// Has the tap hear `samples`, or change them: how many it left.
    private func tapped(_ samples: UnsafeMutablePointer<Float>, _ frames: Int, ended: Bool) -> Int {
        guard let tap, frames > 0 else { return frames }
        defer { tappedFrames += Int64(frames) }
        return tap.process(samples, frames, renderChannels, at: tappedFrames, ended: ended)
    }

    // MARK: The device's time

    /// Whether a device is keeping time: `kAudioHardwareNotRunningError`
    /// when stopped, and `unimpErr` offline, without one.
    var deviceStatus: OSStatus {
        lock.withLock { !isStarted ? kAudioHardwareNotRunningError : offlineFormat != nil ? -4 : noErr }
    }

    var deviceRate: Double { renderRate }
}

/// Buffers handed to the callbacks' thread.
private struct UncheckedBuffers: @unchecked Sendable {
    let buffers: [AudioQueueBufferRef]

    init(_ buffers: [AudioQueueBufferRef]) {
        self.buffers = buffers
    }
}

// MARK: - Functions

private func queue(_ reference: AudioQueueRef) -> AudioQueue {
    Unmanaged<AudioQueue>.fromOpaque(UnsafeRawPointer(reference)).takeUnretainedValue()
}

private func made(_ result: (OSStatus, AudioQueue?), _ outAQ: UnsafeMutablePointer<AudioQueueRef?>) -> OSStatus {
    outAQ.pointee = nil
    guard let queue = result.1 else { return result.0 }
    _ = Unmanaged.passRetained(queue)
    outAQ.pointee = queue.reference
    return noErr
}

/// A queue that plays audio of `inFormat`, calling `inCallbackProc` back
/// with each buffer it has played: on `inCallbackRunLoop` in
/// `inCallbackRunLoopMode`, or a thread of its own when that's nil.
@discardableResult
public func AudioQueueNewOutput(
    _ inFormat: UnsafePointer<AudioStreamBasicDescription>,
    _ inCallbackProc: @escaping AudioQueueOutputCallback,
    _ inUserData: UnsafeMutableRawPointer?,
    _ inCallbackRunLoop: CFRunLoop?,
    _ inCallbackRunLoopMode: CFString?,
    _ inFlags: UInt32,
    _ outAQ: UnsafeMutablePointer<AudioQueueRef?>
) -> OSStatus {
    let delivery: AudioQueue.Delivery
    if let inCallbackRunLoop {
        let mode = inCallbackRunLoopMode.map { CFRunLoopMode($0).runLoopMode } ?? .default
        delivery = .runLoop(inCallbackRunLoop, mode)
    } else {
        delivery = .own(DispatchQueue(label: "AudioQueue"))
    }
    return made(AudioQueue.make(inFormat.pointee, callback: .function(inCallbackProc, inUserData), delivery: delivery), outAQ)
}

/// A queue that plays audio of `inFormat`, calling `inCallbackBlock` back
/// on `inCallbackDispatchQueue` with each buffer it has played.
@discardableResult
public func AudioQueueNewOutputWithDispatchQueue(
    _ outAQ: UnsafeMutablePointer<AudioQueueRef?>,
    _ inFormat: UnsafePointer<AudioStreamBasicDescription>,
    _ inFlags: UInt32,
    _ inCallbackDispatchQueue: DispatchQueue,
    _ inCallbackBlock: @escaping AudioQueueOutputCallbackBlock
) -> OSStatus {
    made(AudioQueue.make(inFormat.pointee, callback: .block(inCallbackBlock), delivery: .dispatch(inCallbackDispatchQueue)), outAQ)
}

/// Ends a queue, and frees its buffers: at once, giving back what's queued
/// first, or once what's queued has played.
@discardableResult
public func AudioQueueDispose(_ inAQ: AudioQueueRef, _ inImmediate: Bool) -> OSStatus {
    queue(inAQ).dispose(immediately: inImmediate)
    return noErr
}

/// A buffer of `inBufferByteSize` bytes, zeroed, for the queue.
@discardableResult
public func AudioQueueAllocateBuffer(
    _ inAQ: AudioQueueRef,
    _ inBufferByteSize: UInt32,
    _ outBuffer: UnsafeMutablePointer<AudioQueueBufferRef?>
) -> OSStatus {
    let (status, buffer) = queue(inAQ).allocate(capacity: inBufferByteSize, packetDescriptions: 0)
    outBuffer.pointee = buffer
    return status
}

/// A buffer of `inBufferByteSize` bytes and room for
/// `inNumberPacketDescriptions` packets' descriptions.
@discardableResult
public func AudioQueueAllocateBufferWithPacketDescriptions(
    _ inAQ: AudioQueueRef,
    _ inBufferByteSize: UInt32,
    _ inNumberPacketDescriptions: UInt32,
    _ outBuffer: UnsafeMutablePointer<AudioQueueBufferRef?>
) -> OSStatus {
    let (status, buffer) = queue(inAQ).allocate(capacity: inBufferByteSize, packetDescriptions: inNumberPacketDescriptions)
    outBuffer.pointee = buffer
    return status
}

/// Frees a buffer that isn't queued: `kAudioQueueErr_BufferInQueue` if it is.
@discardableResult
public func AudioQueueFreeBuffer(_ inAQ: AudioQueueRef, _ inBuffer: AudioQueueBufferRef) -> OSStatus {
    queue(inAQ).free(inBuffer)
}

/// Queues a buffer to play after those queued: for coded audio of packets
/// of varying size, with their descriptions, here or in the buffer.
/// `kAudioQueueErr_BufferEmpty` for a buffer without audio.
@discardableResult
public func AudioQueueEnqueueBuffer(
    _ inAQ: AudioQueueRef,
    _ inBuffer: AudioQueueBufferRef,
    _ inNumPacketDescs: UInt32,
    _ inPacketDescs: UnsafePointer<AudioStreamPacketDescription>?
) -> OSStatus {
    queue(inAQ).enqueue(inBuffer, descriptions: inPacketDescs, count: inNumPacketDescs)
}

/// Queues a buffer as `AudioQueueEnqueueBuffer` does, without the frames
/// trimmed from its start and end, and with parameters to take effect. For
/// coded audio, packets are played whole. When it starts isn't told.
@discardableResult
public func AudioQueueEnqueueBufferWithParameters(
    _ inAQ: AudioQueueRef,
    _ inBuffer: AudioQueueBufferRef,
    _ inNumPacketDescs: UInt32,
    _ inPacketDescs: UnsafePointer<AudioStreamPacketDescription>?,
    _ inTrimFramesAtStart: UInt32,
    _ inTrimFramesAtEnd: UInt32,
    _ inNumParamValues: UInt32,
    _ inParamValues: UnsafePointer<AudioQueueParameterEvent>?,
    _ inStartTime: UnsafePointer<AudioTimeStamp>?,
    _ outActualStartTime: UnsafeMutablePointer<AudioTimeStamp>?
) -> OSStatus {
    let events = inParamValues.map { Array(UnsafeBufferPointer(start: $0, count: Int(inNumParamValues))) } ?? []
    return queue(inAQ).enqueue(inBuffer, descriptions: inPacketDescs, count: inNumPacketDescs, trimStart: inTrimFramesAtStart,
                               trimEnd: inTrimFramesAtEnd, events: events)
}

/// Starts playing, or carries on after a pause. When it starts isn't
/// chosen: at once.
@discardableResult
public func AudioQueueStart(_ inAQ: AudioQueueRef, _ inStartTime: UnsafePointer<AudioTimeStamp>?) -> OSStatus {
    queue(inAQ).start()
}

/// Gets ready to play: how many of the frames asked for are queued.
@discardableResult
public func AudioQueuePrime(_ inAQ: AudioQueueRef, _ inNumberOfFramesToPrepare: UInt32, _ outNumberOfFramesPrepared: UnsafeMutablePointer<UInt32>?) -> OSStatus {
    let (status, frames) = queue(inAQ).prime(inNumberOfFramesToPrepare)
    outNumberOfFramesPrepared?.pointee = frames
    return status
}

/// Stops: at once, giving back what's queued before it returns, or once
/// what's queued has played.
@discardableResult
public func AudioQueueStop(_ inAQ: AudioQueueRef, _ inImmediate: Bool) -> OSStatus {
    queue(inAQ).stop(immediately: inImmediate)
}

/// Holds where it is, still running, until started again.
@discardableResult
public func AudioQueuePause(_ inAQ: AudioQueueRef) -> OSStatus {
    queue(inAQ).pause()
}

/// Plays what's queued as the end of the stream: what a decoder or a
/// change of rate holds back comes out, and it carries on after.
@discardableResult
public func AudioQueueFlush(_ inAQ: AudioQueueRef) -> OSStatus {
    queue(inAQ).flush()
}

/// Drops what's queued, giving the buffers back before it returns, and
/// carries on running.
@discardableResult
public func AudioQueueReset(_ inAQ: AudioQueueRef) -> OSStatus {
    queue(inAQ).reset()
}

/// A parameter: `kAudioQueueErr_InvalidParameter` for one there isn't.
@discardableResult
public func AudioQueueGetParameter(
    _ inAQ: AudioQueueRef,
    _ inParamID: AudioQueueParameterID,
    _ outValue: UnsafeMutablePointer<AudioQueueParameterValue>
) -> OSStatus {
    guard let value = queue(inAQ).parameter(inParamID) else { return kAudioQueueErr_InvalidParameter }
    outValue.pointee = value
    return noErr
}

@discardableResult
public func AudioQueueSetParameter(_ inAQ: AudioQueueRef, _ inParamID: AudioQueueParameterID, _ inValue: AudioQueueParameterValue) -> OSStatus {
    queue(inAQ).setParameter(inParamID, inValue)
}

/// A property's value: `kAudioQueueErr_InvalidPropertySize` if it doesn't
/// fit, and the size it took.
@discardableResult
public func AudioQueueGetProperty(
    _ inAQ: AudioQueueRef,
    _ inID: AudioQueuePropertyID,
    _ outData: UnsafeMutableRawPointer,
    _ ioDataSize: UnsafeMutablePointer<UInt32>
) -> OSStatus {
    let (status, bytes) = queue(inAQ).property(inID)
    guard status == noErr else { return status }
    guard Int(ioDataSize.pointee) >= bytes.count else { return kAudioQueueErr_InvalidPropertySize }
    bytes.withUnsafeBytes { outData.copyMemory(from: $0.baseAddress!, byteCount: $0.count) }
    ioDataSize.pointee = UInt32(bytes.count)
    return noErr
}

@discardableResult
public func AudioQueueSetProperty(
    _ inAQ: AudioQueueRef,
    _ inID: AudioQueuePropertyID,
    _ inData: UnsafeRawPointer,
    _ inDataSize: UInt32
) -> OSStatus {
    queue(inAQ).setProperty(inID, Array(UnsafeRawBufferPointer(start: inData, count: Int(inDataSize))))
}

/// The bytes a property's value takes.
@discardableResult
public func AudioQueueGetPropertySize(
    _ inAQ: AudioQueueRef,
    _ inID: AudioQueuePropertyID,
    _ outDataSize: UnsafeMutablePointer<UInt32>
) -> OSStatus {
    let (status, bytes) = queue(inAQ).property(inID)
    guard status == noErr else { return status }
    outDataSize.pointee = UInt32(bytes.count)
    return noErr
}

/// Calls `inProc` when the property changes: here, when the queue starts
/// or stops running.
@discardableResult
public func AudioQueueAddPropertyListener(
    _ inAQ: AudioQueueRef,
    _ inID: AudioQueuePropertyID,
    _ inProc: @escaping AudioQueuePropertyListenerProc,
    _ inUserData: UnsafeMutableRawPointer?
) -> OSStatus {
    queue(inAQ).addListener(inID, inProc, inUserData)
}

/// Stops calling a listener of the property with this user data.
@discardableResult
public func AudioQueueRemovePropertyListener(
    _ inAQ: AudioQueueRef,
    _ inID: AudioQueuePropertyID,
    _ inProc: @escaping AudioQueuePropertyListenerProc,
    _ inUserData: UnsafeMutableRawPointer?
) -> OSStatus {
    queue(inAQ).removeListener(inID, inUserData)
}

/// A timeline: here its time never jumps.
@discardableResult
public func AudioQueueCreateTimeline(_ inAQ: AudioQueueRef, _ outTimeline: UnsafeMutablePointer<AudioQueueTimelineRef?>) -> OSStatus {
    outTimeline.pointee = AudioQueueTimelineRef(UnsafeMutableRawPointer.allocate(byteCount: 1, alignment: 1))
    return noErr
}

@discardableResult
public func AudioQueueDisposeTimeline(_ inAQ: AudioQueueRef, _ inTimeline: AudioQueueTimelineRef) -> OSStatus {
    UnsafeMutableRawPointer(inTimeline).deallocate()
    return noErr
}

/// Where it's playing, in frames of its audio from when it started:
/// `kAudioQueueErr_InvalidRunState` when it isn't running.
@discardableResult
public func AudioQueueGetCurrentTime(
    _ inAQ: AudioQueueRef,
    _ inTimeline: AudioQueueTimelineRef?,
    _ outTimeStamp: UnsafeMutablePointer<AudioTimeStamp>?,
    _ outTimelineDiscontinuity: UnsafeMutablePointer<DarwinBoolean>?
) -> OSStatus {
    outTimelineDiscontinuity?.pointee = false
    return queue(inAQ).currentTime(outTimeStamp)
}

/// Renders to `inFormat` instead of playing, to be asked with
/// `AudioQueueOfflineRender`; nil plays again. Before it starts.
@discardableResult
public func AudioQueueSetOfflineRenderFormat(
    _ inAQ: AudioQueueRef,
    _ inFormat: UnsafePointer<AudioStreamBasicDescription>?,
    _ inLayout: UnsafePointer<AudioChannelLayout>?
) -> OSStatus {
    queue(inAQ).setOfflineFormat(inFormat?.pointee)
}

/// Renders up to `inNumberFrames` frames of what's queued into
/// `ioBuffer`, in the offline format, as of `inTimestamp`: fewer once it
/// runs out, and silence before it's started.
@discardableResult
public func AudioQueueOfflineRender(
    _ inAQ: AudioQueueRef,
    _ inTimestamp: UnsafePointer<AudioTimeStamp>,
    _ ioBuffer: AudioQueueBufferRef,
    _ inNumberFrames: UInt32
) -> OSStatus {
    queue(inAQ).renderOffline(inTimestamp, ioBuffer, inNumberFrames)
}
