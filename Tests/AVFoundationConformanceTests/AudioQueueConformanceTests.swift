import AudioToolbox
import Foundation
import Testing

/// What an audio queue does, by Apple's AudioToolbox on its platforms, and
/// by this package's on Linux, where it plays through SDL's dummy driver.
@Suite(.serialized) struct AudioQueueConformanceTests {

    init() {
        #if os(Linux)
        setenv("SDL_AUDIO_DRIVER", "dummy", 1)
        #endif
    }

    private static func pcm(_ rate: Double = 44100, _ channels: UInt32 = 2, float: Bool = false, bits: UInt32 = 16) -> AudioStreamBasicDescription {
        let bytes = bits / 8 * channels
        return AudioStreamBasicDescription(
            mSampleRate: rate, mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: (float ? kAudioFormatFlagIsFloat : kAudioFormatFlagIsSignedInteger) | kAudioFormatFlagIsPacked,
            mBytesPerPacket: bytes, mFramesPerPacket: 1, mBytesPerFrame: bytes, mChannelsPerFrame: channels, mBitsPerChannel: bits,
            mReserved: 0
        )
    }

    /// What a queue's callbacks were told, in turn.
    final class Log: @unchecked Sendable {
        private let lock = NSLock()
        private var events: [String] = []

        func add(_ event: String) { lock.withLock { events.append(event) } }

        func take() -> [String] {
            lock.withLock {
                defer { events.removeAll() }
                return events
            }
        }

        var all: [String] { lock.withLock { events } }

        /// Waits up to two seconds for `count` events.
        func wait(for count: Int) -> [String] {
            let end = Date().addingTimeInterval(2)
            while all.count < count, Date() < end { Thread.sleep(forTimeInterval: 0.01) }
            return take()
        }
    }

    private static let callback: AudioQueueOutputCallback = { userData, _, buffer in
        let tag = buffer.pointee.mUserData.map { Int(bitPattern: $0) } ?? 0
        Unmanaged<Log>.fromOpaque(userData!).takeUnretainedValue().add("buffer \(tag)")
    }

    private static let listener: AudioQueuePropertyListenerProc = { userData, queue, id in
        var running: UInt32 = 0
        var size = UInt32(4)
        AudioQueueGetProperty(queue, id, &running, &size)
        Unmanaged<Log>.fromOpaque(userData!).takeUnretainedValue().add("running \(running)")
    }

    private func make(_ format: AudioStreamBasicDescription, _ log: Log) throws -> AudioQueueRef {
        var format = format
        var queue: AudioQueueRef?
        #expect(AudioQueueNewOutput(&format, Self.callback, Unmanaged.passUnretained(log).toOpaque(), nil, nil, 0, &queue) == noErr)
        let made = try #require(queue)
        #expect(AudioQueueAddPropertyListener(made, kAudioQueueProperty_IsRunning, Self.listener, Unmanaged.passUnretained(log).toOpaque()) == noErr)
        return made
    }

    #if os(Linux)
    @Test func deviceClockRange() throws {
        let log = Log()
        let queue = try make(Self.pcm(48000), log)
        defer {
            AudioQueueDispose(queue, true)
            withExtendedLifetime(log) {}
        }
        var request = AudioTimeStamp()
        request.mFlags = [.sampleTimeValid]
        var host = AudioTimeStamp()
        host.mFlags = [.hostTimeValid]
        #expect(AudioQueueDeviceGetCurrentTime(queue, &host) == kAudioHardwareNotRunningError)
        #expect(AudioQueueStart(queue, nil) == noErr)
        request.mSampleTime = 48000
        #expect(AudioQueueDeviceTranslateTime(queue, &request, &host) == noErr)
        #expect(host.mHostTime == 1_000_000_000)
        for value in [Double.infinity, .nan, .greatestFiniteMagnitude] {
            request.mSampleTime = value
            #expect(AudioQueueDeviceTranslateTime(queue, &request, &host) == kAudio_ParamError)
            #expect(AudioQueueDeviceGetNearestStartTime(queue, &request, 0) == kAudio_ParamError)
        }
    }
    #endif

    /// A buffer of `frames` frames, tagged, each 16-bit sample its frame's
    /// number plus `base`, negated on the second channel.
    private func buffer(_ queue: AudioQueueRef, tag: Int, frames: Int, channels: Int = 2, base: Int = 0) throws -> AudioQueueBufferRef {
        var buffer: AudioQueueBufferRef?
        #expect(AudioQueueAllocateBuffer(queue, UInt32(frames * channels * 2), &buffer) == noErr)
        let made = try #require(buffer)
        made.pointee.mUserData = UnsafeMutableRawPointer(bitPattern: tag)
        let samples = made.pointee.mAudioData.assumingMemoryBound(to: Int16.self)
        for frame in 0..<frames {
            for channel in 0..<channels { samples[frame * channels + channel] = Int16(truncatingIfNeeded: (base + frame) * (channel == 0 ? 1 : -1)) }
        }
        made.pointee.mAudioDataByteSize = UInt32(frames * channels * 2)
        return made
    }

    // MARK: Making

    @Test func itRefusesWhatItCantPlay() {
        func status(_ format: AudioStreamBasicDescription) -> OSStatus {
            var format = format
            var queue: AudioQueueRef?
            let status = AudioQueueNewOutput(&format, Self.callback, nil, nil, nil, 0, &queue)
            #expect((queue != nil) == (status == noErr))
            if let queue { AudioQueueDispose(queue, true) }
            return status
        }
        #expect(status(Self.pcm()) == noErr)
        #expect(status(Self.pcm(48000, 8, float: true, bits: 32)) == noErr)
        #expect(status(Self.pcm(44100, 1, bits: 8)) == noErr)
        #expect(status(Self.pcm(0)) == kAudio_ParamError)
        #expect(status(Self.pcm(44100, 0)) == kAudio_ParamError)
        var noFormat = Self.pcm()
        noFormat.mFormatID = 0
        #expect(status(noFormat) == kAudio_ParamError)
        var oddBytes = Self.pcm(float: true, bits: 32)
        oddBytes.mBytesPerFrame = 3
        oddBytes.mBytesPerPacket = 3
        #expect(status(oddBytes) == kAudioConverterErr_FormatNotSupported)
    }

    @Test func itGivesZeroedBuffers() throws {
        let log = Log()
        let queue = try make(Self.pcm(), log)
        defer { AudioQueueDispose(queue, true) }
        var buffer: AudioQueueBufferRef?
        #expect(AudioQueueAllocateBuffer(queue, 1000, &buffer) == noErr)
        let made = try #require(buffer).pointee
        #expect(made.mAudioDataBytesCapacity == 1000)
        #expect(made.mAudioDataByteSize == 0)
        #expect(made.mUserData == nil)
        #expect(made.mPacketDescriptionCapacity == 0)
        #expect(made.mPacketDescriptions == nil)
        #expect(made.mPacketDescriptionCount == 0)
        #expect(Int(bitPattern: made.mAudioData) % 16 == 0)
        #expect(UnsafeRawBufferPointer(start: made.mAudioData, count: 1000).allSatisfy { $0 == 0 })

        #expect(AudioQueueAllocateBufferWithPacketDescriptions(queue, 1000, 4, &buffer) == noErr)
        #expect(buffer?.pointee.mPacketDescriptionCapacity == 4)
        #expect(buffer?.pointee.mPacketDescriptions != nil)
        #expect(AudioQueueAllocateBuffer(queue, 0, &buffer) == noErr)
        #expect(buffer?.pointee.mAudioDataBytesCapacity == 0)
    }

    @Test func itRefusesBuffersItCantQueue() throws {
        let log = Log()
        let queue = try make(Self.pcm(), log)
        defer { AudioQueueDispose(queue, true) }
        var empty: AudioQueueBufferRef?
        AudioQueueAllocateBuffer(queue, 1000, &empty)
        let buffer = try #require(empty)
        #expect(AudioQueueEnqueueBuffer(queue, buffer, 0, nil) == kAudioQueueErr_BufferEmpty)
        buffer.pointee.mAudioDataByteSize = 1001
        #expect(AudioQueueEnqueueBuffer(queue, buffer, 0, nil) == kAudio_ParamError)
        buffer.pointee.mAudioDataByteSize = 400
        #expect(AudioQueueEnqueueBuffer(queue, buffer, 0, nil) == noErr)
        #expect(AudioQueueFreeBuffer(queue, buffer) == kAudioQueueErr_BufferInQueue)
    }

    @Test func itHasPropertiesAndParameters() throws {
        let log = Log()
        let queue = try make(Self.pcm(), log)
        defer { AudioQueueDispose(queue, true) }
        var running: UInt32 = 9
        var size = UInt32(4)
        #expect(AudioQueueGetProperty(queue, kAudioQueueProperty_IsRunning, &running, &size) == noErr)
        #expect(running == 0)
        var format = AudioStreamBasicDescription()
        size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        #expect(AudioQueueGetProperty(queue, kAudioQueueProperty_StreamDescription, &format, &size) == noErr)
        #expect(format.mSampleRate == 44100)
        #expect(format.mFormatFlags == Self.pcm().mFormatFlags)
        #expect(format.mBytesPerFrame == 4)
        #expect(AudioQueueGetPropertySize(queue, kAudioQueueProperty_StreamDescription, &size) == noErr)
        #expect(size == 40)
        #expect(AudioQueueGetPropertySize(queue, kAudioQueueProperty_IsRunning, &size) == noErr)
        #expect(size == 4)
        #expect(AudioQueueGetPropertySize(queue, kAudioQueueProperty_ChannelLayout, &size) == kAudioQueueErr_InvalidProperty)
        #expect(AudioQueueGetPropertySize(queue, 0x7A7A_7A7A, &size) == kAudioQueueErr_InvalidProperty)
        var small: UInt8 = 0
        size = 1
        #expect(AudioQueueGetProperty(queue, kAudioQueueProperty_IsRunning, &small, &size) == kAudioQueueErr_InvalidPropertySize)
        var frames: UInt32 = 0
        size = 4
        #expect(AudioQueueGetProperty(queue, kAudioQueueProperty_DecodeBufferSizeFrames, &frames, &size) == noErr)
        #expect(frames == 66150)
        var metering: UInt32 = 9
        #expect(AudioQueueGetProperty(queue, kAudioQueueProperty_EnableLevelMetering, &metering, &size) == noErr)
        #expect(metering == 0)

        var value: AudioQueueParameterValue = -1
        #expect(AudioQueueGetParameter(queue, kAudioQueueParam_Volume, &value) == noErr)
        #expect(value == 1)
        #expect(AudioQueueGetParameter(queue, kAudioQueueParam_PlayRate, &value) == noErr)
        #expect(value == 1)
        #expect(AudioQueueGetParameter(queue, kAudioQueueParam_Pan, &value) == noErr)
        #expect(value == 0)
        #expect(AudioQueueSetParameter(queue, kAudioQueueParam_Volume, 2) == noErr)
        #expect(AudioQueueGetParameter(queue, kAudioQueueParam_Volume, &value) == noErr)
        #expect(value == 2)
        #expect(AudioQueueGetParameter(queue, 99, &value) == kAudioQueueErr_InvalidParameter)

        var time = AudioTimeStamp()
        var discontinuity: DarwinBoolean = false
        #expect(AudioQueueGetCurrentTime(queue, nil, &time, &discontinuity) == kAudioQueueErr_InvalidRunState)
    }

    // MARK: Offline

    /// A queue rendering offline to `output`, and a buffer to render into.
    private func offline(_ input: AudioStreamBasicDescription, _ output: AudioStreamBasicDescription, _ log: Log) throws -> (AudioQueueRef, AudioQueueBufferRef) {
        let queue = try make(input, log)
        var output = output
        var layout = AudioChannelLayout()
        layout.mChannelLayoutTag = output.mChannelsPerFrame == 1 ? kAudioChannelLayoutTag_Mono : kAudioChannelLayoutTag_Stereo
        #expect(AudioQueueSetOfflineRenderFormat(queue, &output, &layout) == noErr)
        var buffer: AudioQueueBufferRef?
        #expect(AudioQueueAllocateBuffer(queue, 65536, &buffer) == noErr)
        return (queue, try #require(buffer))
    }

    /// Renders `frames` frames at `time`: the samples rendered.
    private func render(_ queue: AudioQueueRef, _ buffer: AudioQueueBufferRef, at time: Double, _ frames: UInt32) -> [Int16] {
        var stamp = AudioTimeStamp()
        stamp.mSampleTime = time
        stamp.mFlags = .sampleTimeValid
        #expect(AudioQueueOfflineRender(queue, &stamp, buffer, frames) == noErr)
        return Array(UnsafeBufferPointer(start: buffer.pointee.mAudioData.assumingMemoryBound(to: Int16.self),
                                         count: Int(buffer.pointee.mAudioDataByteSize) / 2))
    }

    private func ramp(_ range: Range<Int>, stereo: Bool = true) -> [Int16] {
        range.flatMap { stereo ? [Int16($0), -Int16($0)] : [Int16($0)] }
    }

    @Test func itRendersWhatsQueuedInTurn() throws {
        let log = Log()
        let (queue, out) = try offline(Self.pcm(), Self.pcm(), log)
        defer { AudioQueueDispose(queue, true) }
        let buffers = try (0..<3).map { try buffer(queue, tag: $0 + 1, frames: 100, base: $0 * 1000) }
        #expect(AudioQueueEnqueueBuffer(queue, buffers[0], 0, nil) == noErr)
        #expect(AudioQueueEnqueueBuffer(queue, buffers[1], 0, nil) == noErr)
        #expect(AudioQueueStart(queue, nil) == noErr)
        #expect(render(queue, out, at: 0, 0).isEmpty)
        #expect(render(queue, out, at: 0, 50) == ramp(0..<50))
        #expect(render(queue, out, at: 50, 80) == ramp(50..<100) + ramp(1000..<1030))
        #expect(AudioQueueEnqueueBuffer(queue, buffers[2], 0, nil) == noErr)
        #expect(render(queue, out, at: 130, 100) == ramp(1030..<1100) + ramp(2000..<2030))
        // Once what's queued runs out, it gives what there is.
        #expect(render(queue, out, at: 230, 4096) == ramp(2030..<2100))
        // Apple's may tell that it's running after the buffers, when slow.
        let events = log.wait(for: 4)
        #expect(events.filter { $0 != "running 1" } == ["buffer 1", "buffer 2", "buffer 3"])
        #expect(events.count == 4 && events.contains("running 1"))

        var time = AudioTimeStamp()
        var discontinuity: DarwinBoolean = true
        #expect(AudioQueueGetCurrentTime(queue, nil, &time, &discontinuity) == noErr)
        #expect(time.mSampleTime == 230)
        #expect(time.mFlags.contains(.sampleTimeValid))
        #expect(!discontinuity.boolValue)
        var running: UInt32 = 0
        var size = UInt32(4)
        #expect(AudioQueueGetProperty(queue, kAudioQueueProperty_IsRunning, &running, &size) == noErr)
        #expect(running == 1)
    }

    @Test func itRendersSilenceBeforeItStarts() throws {
        let log = Log()
        let (queue, out) = try offline(Self.pcm(), Self.pcm(), log)
        defer { AudioQueueDispose(queue, true) }
        AudioQueueEnqueueBuffer(queue, try buffer(queue, tag: 1, frames: 100, base: 1), 0, nil)
        #expect(render(queue, out, at: 0, 0).isEmpty)
        #expect(render(queue, out, at: 0, 50) == Array(repeating: 0, count: 100))
    }

    @Test func itPlaysMonoOnEachChannel() throws {
        let log = Log()
        let (queue, out) = try offline(Self.pcm(44100, 1), Self.pcm(), log)
        defer { AudioQueueDispose(queue, true) }
        AudioQueueEnqueueBuffer(queue, try buffer(queue, tag: 1, frames: 100, channels: 1), 0, nil)
        AudioQueueStart(queue, nil)
        _ = render(queue, out, at: 0, 0)
        #expect(render(queue, out, at: 0, 100) == (0..<100).flatMap { [Int16($0), Int16($0)] })
    }

    @Test func itPlaysAtItsVolume() throws {
        let log = Log()
        let (queue, out) = try offline(Self.pcm(), Self.pcm(), log)
        defer { AudioQueueDispose(queue, true) }
        #expect(AudioQueueSetParameter(queue, kAudioQueueParam_Volume, 0.5) == noErr)
        AudioQueueEnqueueBuffer(queue, try buffer(queue, tag: 1, frames: 100, base: 1000), 0, nil)
        AudioQueueStart(queue, nil)
        _ = render(queue, out, at: 0, 0)
        // Halved, and rounded half away from zero.
        let half = (1000..<1100).map { Int16((Double($0) / 2).rounded()) }
        #expect(render(queue, out, at: 0, 100) == half.flatMap { [$0, -$0] })
    }

    @Test func itTrimsBuffers() throws {
        let log = Log()
        let (queue, out) = try offline(Self.pcm(), Self.pcm(), log)
        defer { AudioQueueDispose(queue, true) }
        #expect(AudioQueueEnqueueBufferWithParameters(queue, try buffer(queue, tag: 1, frames: 100), 0, nil, 10, 20, 0, nil, nil, nil) == noErr)
        AudioQueueEnqueueBuffer(queue, try buffer(queue, tag: 2, frames: 100, base: 1000), 0, nil)
        AudioQueueStart(queue, nil)
        _ = render(queue, out, at: 0, 0)
        #expect(render(queue, out, at: 0, 300) == ramp(10..<80) + ramp(1000..<1100))
    }

    @Test func itConvertsItsRate() throws {
        let log = Log()
        let (queue, out) = try offline(Self.pcm(22050), Self.pcm(), log)
        defer { AudioQueueDispose(queue, true) }
        for index in 0..<3 { AudioQueueEnqueueBuffer(queue, try buffer(queue, tag: index + 1, frames: 100, base: index * 100), 0, nil) }
        AudioQueueStart(queue, nil)
        _ = render(queue, out, at: 0, 0)
        var time = 0.0
        var rendered = 0
        for frames: UInt32 in [64, 100, 512, 4096] {
            rendered += render(queue, out, at: time, frames).count / 2
            time += Double(frames)
        }
        #expect(rendered == 600)
        var stamp = AudioTimeStamp()
        #expect(AudioQueueGetCurrentTime(queue, nil, &stamp, nil) == noErr)
        // In the queue's frames, as of the last render that gave audio.
        #expect(stamp.mSampleTime == (64 + 100) / 2)
    }

    /// Packets of AAC of a tone, with the converter's cookie.
    private func aac(packets count: Int) throws -> (format: AudioStreamBasicDescription, cookie: [UInt8], packets: [[UInt8]]) {
        var input = Self.pcm(), output = AudioStreamBasicDescription()
        output.mSampleRate = 44100
        output.mFormatID = kAudioFormatMPEG4AAC
        output.mChannelsPerFrame = 2
        output.mFramesPerPacket = 1024
        var made: AudioConverterRef?
        #expect(AudioConverterNew(&input, &output, &made) == noErr)
        let converter = try #require(made)
        defer { AudioConverterDispose(converter) }
        final class Tone {
            var frame = 0
            let samples = UnsafeMutablePointer<Int16>.allocate(capacity: 8192)
            deinit { samples.deallocate() }
        }
        let tone = Tone()
        var packets: [[UInt8]] = []
        var storage = [UInt8](repeating: 0, count: 8192)
        while packets.count < count {
            var one: UInt32 = 1
            var described = AudioStreamPacketDescription()
            let status = storage.withUnsafeMutableBytes { bytes in
                var list = AudioBufferList(mNumberBuffers: 1, mBuffers: AudioBuffer(mNumberChannels: 2, mDataByteSize: 8192, mData: bytes.baseAddress))
                return AudioConverterFillComplexBuffer(converter, { _, packets, data, _, userData in
                    let tone = Unmanaged<Tone>.fromOpaque(userData!).takeUnretainedValue()
                    let count = min(Int(packets.pointee), 4096)
                    for index in 0..<count {
                        let sample = Int16(12000 * sin(Double(tone.frame + index) * 2 * .pi * 441 / 44100))
                        tone.samples[index * 2] = sample
                        tone.samples[index * 2 + 1] = sample
                    }
                    tone.frame += count
                    packets.pointee = UInt32(count)
                    data.pointee.mBuffers.mData = UnsafeMutableRawPointer(tone.samples)
                    data.pointee.mBuffers.mDataByteSize = UInt32(count * 4)
                    return noErr
                }, Unmanaged.passUnretained(tone).toOpaque(), &one, &list, &described)
            }
            #expect(status == noErr)
            try #require(one == 1)
            packets.append(Array(storage[Int(described.mStartOffset)..<Int(described.mStartOffset) + Int(described.mDataByteSize)]))
        }
        var size: UInt32 = 0
        #expect(AudioConverterGetPropertyInfo(converter, kAudioConverterCompressionMagicCookie, &size, nil) == noErr)
        var cookie = [UInt8](repeating: 0, count: Int(size))
        #expect(AudioConverterGetProperty(converter, kAudioConverterCompressionMagicCookie, &size, &cookie) == noErr)
        return (output, cookie, packets)
    }

    @Test func itPlaysCodedAudio() throws {
        let log = Log()
        let coded = try aac(packets: 12)
        let (queue, out) = try offline(coded.format, Self.pcm(), log)
        defer { AudioQueueDispose(queue, true) }
        #expect(AudioQueueSetProperty(queue, kAudioQueueProperty_MagicCookie, coded.cookie, UInt32(coded.cookie.count)) == noErr)
        for (index, half) in [coded.packets[0..<6], coded.packets[6..<12]].enumerated() {
            var made: AudioQueueBufferRef?
            #expect(AudioQueueAllocateBufferWithPacketDescriptions(queue, 16384, 6, &made) == noErr)
            let buffer = try #require(made)
            buffer.pointee.mUserData = UnsafeMutableRawPointer(bitPattern: index + 1)
            var descriptions: [AudioStreamPacketDescription] = []
            var offset = 0
            for packet in half {
                packet.withUnsafeBytes { (buffer.pointee.mAudioData + offset).copyMemory(from: $0.baseAddress!, byteCount: $0.count) }
                descriptions.append(AudioStreamPacketDescription(mStartOffset: Int64(offset), mVariableFramesInPacket: 0, mDataByteSize: UInt32(packet.count)))
                offset += packet.count
            }
            buffer.pointee.mAudioDataByteSize = UInt32(offset)
            #expect(AudioQueueEnqueueBuffer(queue, buffer, 6, descriptions) == noErr)
        }
        #expect(AudioQueueStart(queue, nil) == noErr)
        _ = render(queue, out, at: 0, 0)
        var samples: [Int16] = []
        for _ in 0..<8 { samples += render(queue, out, at: Double(samples.count / 2), 1024) }
        #expect(samples.count == 8 * 1024 * 2)
        // The tone, as loud, once past the encoder's priming.
        let loudest = samples[(4096 * 2)...].map { abs(Int($0)) }.max() ?? 0
        #expect(loudest > 11000 && loudest < 13000)
        var total = samples.count / 2
        while true {
            let more = render(queue, out, at: Double(total), 1024).count / 2
            total += more
            if more == 0 { break }
        }
        #expect(total == 12 * 1024)
        // Apple's holds on to coded buffers it renders offline.
        #expect(log.wait(for: 1).first == "running 1")
    }

    @Test func itNeedsAnOfflineFormatToRender() throws {
        let log = Log()
        let queue = try make(Self.pcm(), log)
        defer { AudioQueueDispose(queue, true) }
        var out: AudioQueueBufferRef?
        AudioQueueAllocateBuffer(queue, 4096, &out)
        var stamp = AudioTimeStamp()
        #expect(AudioQueueOfflineRender(queue, &stamp, try #require(out), 10) == kAudioQueueErr_InvalidOfflineMode)
    }

    // MARK: Playing

    @Test func itGivesBuffersBackAsItPlaysThem() throws {
        let log = Log()
        let queue = try make(Self.pcm(), log)
        defer { AudioQueueDispose(queue, true) }
        for index in 0..<3 { AudioQueueEnqueueBuffer(queue, try buffer(queue, tag: index + 1, frames: 2205), 0, nil) }
        #expect(AudioQueueStart(queue, nil) == noErr)
        #expect(log.wait(for: 4) == ["running 1", "buffer 1", "buffer 2", "buffer 3"])
        var time = AudioTimeStamp()
        #expect(AudioQueueGetCurrentTime(queue, nil, &time, nil) == noErr)
        #expect(time.mSampleTime > 0)
        #expect(time.mFlags.contains([.sampleTimeValid, .hostTimeValid]))
        #expect(AudioQueueStop(queue, false) == noErr)
        #expect(log.wait(for: 1) == ["running 0"])
        #expect(AudioQueueGetCurrentTime(queue, nil, &time, nil) == kAudioQueueErr_InvalidRunState)
    }

    @Test func itGivesBackWhatsQueuedWhenStoppedAtOnce() throws {
        let log = Log()
        let queue = try make(Self.pcm(), log)
        defer { AudioQueueDispose(queue, true) }
        for index in 0..<3 { AudioQueueEnqueueBuffer(queue, try buffer(queue, tag: index + 1, frames: 44100), 0, nil) }
        AudioQueueStart(queue, nil)
        #expect(log.wait(for: 1) == ["running 1"])
        #expect(AudioQueueStop(queue, true) == noErr)
        // Before it returns.
        #expect(log.take() == ["buffer 1", "buffer 2", "buffer 3", "running 0"])
    }

    @Test func itGivesBackWhatsQueuedWhenResetAndRunsOn() throws {
        let log = Log()
        let queue = try make(Self.pcm(), log)
        defer { AudioQueueDispose(queue, true) }
        for index in 0..<3 { AudioQueueEnqueueBuffer(queue, try buffer(queue, tag: index + 1, frames: 44100), 0, nil) }
        AudioQueueStart(queue, nil)
        #expect(log.wait(for: 1) == ["running 1"])
        #expect(AudioQueueReset(queue) == noErr)
        #expect(log.take() == ["buffer 1", "buffer 2", "buffer 3"])
        var running: UInt32 = 0
        var size = UInt32(4)
        AudioQueueGetProperty(queue, kAudioQueueProperty_IsRunning, &running, &size)
        #expect(running == 1)
        AudioQueueStop(queue, true)
        #expect(log.take() == ["running 0"])
    }

    @Test func itHoldsItsTimeWhilePaused() throws {
        let log = Log()
        let queue = try make(Self.pcm(), log)
        defer { AudioQueueDispose(queue, true) }
        AudioQueueEnqueueBuffer(queue, try buffer(queue, tag: 1, frames: 44100), 0, nil)
        AudioQueueStart(queue, nil)
        #expect(log.wait(for: 1) == ["running 1"])
        Thread.sleep(forTimeInterval: 0.1)
        #expect(AudioQueuePause(queue) == noErr)
        Thread.sleep(forTimeInterval: 0.05)
        var first = AudioTimeStamp(), second = AudioTimeStamp()
        #expect(AudioQueueGetCurrentTime(queue, nil, &first, nil) == noErr)
        Thread.sleep(forTimeInterval: 0.15)
        #expect(AudioQueueGetCurrentTime(queue, nil, &second, nil) == noErr)
        #expect(first.mSampleTime == second.mSampleTime)
        #expect(second.mFlags == .sampleTimeValid)
        var running: UInt32 = 0
        var size = UInt32(4)
        AudioQueueGetProperty(queue, kAudioQueueProperty_IsRunning, &running, &size)
        #expect(running == 1)
        #expect(AudioQueueStart(queue, nil) == noErr)
        Thread.sleep(forTimeInterval: 0.15)
        #expect(AudioQueueGetCurrentTime(queue, nil, &second, nil) == noErr)
        #expect(second.mSampleTime > first.mSampleTime)
    }

    @Test func itGivesBackWhatsQueuedWhenDisposed() throws {
        let log = Log()
        let queue = try make(Self.pcm(), log)
        for index in 0..<2 { AudioQueueEnqueueBuffer(queue, try buffer(queue, tag: index + 1, frames: 44100), 0, nil) }
        AudioQueueStart(queue, nil)
        #expect(log.wait(for: 1) == ["running 1"])
        #expect(AudioQueueDispose(queue, true) == noErr)
        #expect(log.take().prefix(2) == ["buffer 1", "buffer 2"])
    }

    @Test func itCallsBackOnARunLoop() throws {
        let log = Log()
        let logged = Unmanaged.passUnretained(log).toOpaque()
        var format = Self.pcm()
        var made: AudioQueueRef?
        #expect(AudioQueueNewOutput(&format, Self.callback, logged, CFRunLoopGetCurrent(), CFRunLoopMode.commonModes.rawValue, 0, &made) == noErr)
        let queue = try #require(made)
        defer { AudioQueueDispose(queue, true) }
        AudioQueueEnqueueBuffer(queue, try buffer(queue, tag: 1, frames: 2205), 0, nil)
        AudioQueueStart(queue, nil)
        // Nothing until the loop runs.
        Thread.sleep(forTimeInterval: 0.3)
        #expect(log.all.isEmpty)
        let end = Date().addingTimeInterval(2)
        while log.all.isEmpty, Date() < end { RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.05)) }
        #expect(log.take() == ["buffer 1"])
    }

    @Test func itCallsBlocksOnTheirQueue() throws {
        let log = Log()
        var format = Self.pcm()
        var queue: AudioQueueRef?
        let callbacks = DispatchQueue(label: "callbacks")
        let key = DispatchSpecificKey<Int>()
        callbacks.setSpecific(key: key, value: 7)
        #expect(AudioQueueNewOutputWithDispatchQueue(&queue, &format, 0, callbacks) { _, buffer in
            log.add("buffer \(Int(bitPattern: buffer.pointee.mUserData)) on \(DispatchQueue.getSpecific(key: key) ?? 0)")
        } == noErr)
        let made = try #require(queue)
        defer { AudioQueueDispose(made, true) }
        AudioQueueEnqueueBuffer(made, try buffer(made, tag: 1, frames: 2205), 0, nil)
        AudioQueueStart(made, nil)
        #expect(log.wait(for: 1) == ["buffer 1 on 7"])
    }
}
