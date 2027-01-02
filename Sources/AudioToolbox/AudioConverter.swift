import Foundation
import MediaCore
import AudioCodec

/// A converter, as C code holds it.
public typealias AudioConverterRef = OpaquePointer

/// Where a converter's input comes from: asked for packets, it points the
/// list's buffers at as many as it has, and for coded audio at their
/// descriptions, and says how many it gave; none ends the stream. Apple's
/// is a C function; here, where the structures it takes are Swift's, it's
/// a Swift one, which the same functions and non-capturing closures
/// convert to, sendable as a C function is.
public typealias AudioConverterComplexInputDataProc = @Sendable (
    _ inAudioConverter: AudioConverterRef,
    _ ioNumberDataPackets: UnsafeMutablePointer<UInt32>,
    _ ioData: UnsafeMutablePointer<AudioBufferList>,
    _ outDataPacketDescription: UnsafeMutablePointer<UnsafeMutablePointer<AudioStreamPacketDescription>?>?,
    _ inUserData: UnsafeMutableRawPointer?
) -> OSStatus

/// Converts audio from one stream description to another, as Apple's
/// AudioToolbox does: linear PCM between layouts, rates and channels, coded
/// audio to PCM on `AudioDecoder`, and PCM to AAC on `AudioEncoder`.
///
/// As with Apple's, samples are scaled by their bits, floats rounded half
/// away from zero and clipped; channels are mapped, not mixed, each output
/// channel its input's of the same number, or silent, or mono's to all;
/// a change of rate lines up with its input and gives as many frames as
/// its length makes; and AAC is primed with 2112 frames, as Apple's
/// encoder's, which a decoder gives back.
final class AudioConverter {

    /// The descriptions converted from and to, with the fields Apple's
    /// fills for coded audio.
    let input: AudioStreamBasicDescription
    let output: AudioStreamBasicDescription

    let inputPCM: PCMFormat?
    let outputPCM: PCMFormat?

    /// The codec decoded from, or encoded to.
    private let inputCodec: CodecType?
    private let outputCodec: CodecType?

    /// For each output channel, the input channel it is, or -1 for silence.
    var channelMap: [Int32]

    var bitRate: UInt32

    var decompressionCookie: [UInt8]?

    var quality = kAudioConverterQuality_Medium

    var complexity = kAudioConverterSampleRateConverterComplexity_Normal

    var primeMethod = kConverterPrimeMethod_Normal

    var primeInfo = AudioConverterPrimeInfo()

    /// Whether it keeps nothing: it converts only what it's given at once.
    var isUnbuffered = false

    /// How C code refers to this converter.
    private(set) var reference: AudioConverterRef!

    private var decoder: AudioDecoder?

    private var encoder: AudioEncoder?

    /// Whether the encoder has been given any audio.
    private var isEncoding = false

    private var encoderFinished = false

    private var rateConverter: SampleRateConverter?

    /// PCM converted, a sample of each output channel in turn, from
    /// `pcmRead` on.
    private var pcm: [Float] = []

    private var pcmRead = 0

    /// Coded packets ready.
    private var packets: [[UInt8]] = []

    // MARK: Making

    /// The rates of the input and output, either taken to be the other's
    /// where it says none.
    private var inputRate: Double { input.mSampleRate > 0 ? input.mSampleRate : output.mSampleRate }
    private var outputRate: Double { output.mSampleRate > 0 ? output.mSampleRate : input.mSampleRate }

    var changesRate: Bool { inputRate > 0 && outputRate > 0 && inputRate != outputRate }

    var isEncoder: Bool { outputCodec != nil }

    var isDecoder: Bool { inputCodec != nil }

    static func make(from source: AudioStreamBasicDescription, to destination: AudioStreamBasicDescription) -> (OSStatus, AudioConverter?) {
        let inputPCM = PCMFormat(source), outputPCM = PCMFormat(destination)
        if source.mFormatID == kAudioFormatLinearPCM, inputPCM == nil { return (kAudio_ParamError, nil) }
        if destination.mFormatID == kAudioFormatLinearPCM, outputPCM == nil { return (kAudio_ParamError, nil) }
        guard source.mChannelsPerFrame > 0, destination.mChannelsPerFrame > 0 else { return (kAudio_ParamError, nil) }
        var input = source, output = destination
        var inputCodec: CodecType?, outputCodec: CodecType?
        switch (inputPCM, outputPCM) {
        case (.some, .some):
            break
        case (nil, .some):
            guard let codec = decodedCodec(source.mFormatID) else { return (kAudioConverterErr_FormatNotSupported, nil) }
            inputCodec = codec
            input.mFramesPerPacket = input.mFramesPerPacket > 0 ? input.mFramesPerPacket : framesPerPacket(codec)
        case (.some, nil):
            // AAC only, here.
            guard destination.mFormatID == kAudioFormatMPEG4AAC else { return (kAudioConverterErr_FormatNotSupported, nil) }
            outputCodec = .aac
            if output.mSampleRate <= 0 { output.mSampleRate = source.mSampleRate }
            output.mFormatFlags = 0
            output.mBytesPerPacket = 0
            output.mFramesPerPacket = 1024
            output.mBytesPerFrame = 0
            output.mBitsPerChannel = 0
            guard output.mSampleRate > 0 else { return (kAudio_ParamError, nil) }
        case (nil, nil):
            return (kAudioConverterErr_FormatNotSupported, nil)
        }
        let converter = AudioConverter(input: input, output: output, inputPCM: inputPCM, outputPCM: outputPCM,
                                       inputCodec: inputCodec, outputCodec: outputCodec)
        if converter.isEncoder {
            // That libavcodec can encode it.
            guard (try? converter.makeEncoder()) != nil else { return (kAudioConverterErr_FormatNotSupported, nil) }
            converter.encoder = nil
        }
        return (noErr, converter)
    }

    private init(input: AudioStreamBasicDescription, output: AudioStreamBasicDescription, inputPCM: PCMFormat?, outputPCM: PCMFormat?,
                 inputCodec: CodecType?, outputCodec: CodecType?) {
        self.input = input
        self.output = output
        self.inputPCM = inputPCM
        self.outputPCM = outputPCM
        self.inputCodec = inputCodec
        self.outputCodec = outputCodec
        channelMap = Self.defaultMap(from: Int(input.mChannelsPerFrame), to: Int(output.mChannelsPerFrame))
        bitRate = outputCodec == nil ? 0 : Self.defaultBitRate(sampleRate: output.mSampleRate, channels: Int(output.mChannelsPerFrame))
        if outputCodec != nil {
            primeInfo = AudioConverterPrimeInfo(leadingFrames: 2112, trailingFrames: 0)
        }
        reference = OpaquePointer(Unmanaged.passUnretained(self).toOpaque())
    }

    /// Each output channel its input's of the same number, or silent; mono
    /// to every channel.
    static func defaultMap(from inputs: Int, to outputs: Int) -> [Int32] {
        (0..<outputs).map { inputs == 1 ? 0 : $0 < inputs ? Int32($0) : -1 }
    }

    /// The bit rate Apple's AAC encoder starts at: 64 kbit/s a channel at
    /// 32 kHz and more, less below, the low-frequency channel of 5.1 free.
    static func defaultBitRate(sampleRate: Double, channels: Int) -> UInt32 {
        let perChannel: UInt32 = sampleRate >= 32000 ? 64000 : sampleRate >= 16000 ? 32000 : 16000
        let counted = channels == 6 || channels == 8 ? channels - 1 : channels
        return perChannel * UInt32(counted)
    }

    private static func decodedCodec(_ format: AudioFormatID) -> CodecType? {
        switch format {
        case kAudioFormatMPEG4AAC, kAudioFormatMPEG4AAC_HE: .aac
        case kAudioFormatMPEGLayer3: .mp3
        case 0x2E6D_7032: .mp2  // '.mp2'
        case kAudioFormatFLAC: .flac
        case kAudioFormatOpus: .opus
        case kAudioFormatAppleLossless: .alac
        case kAudioFormatAC3: .ac3
        case kAudioFormatEnhancedAC3: .eac3
        case kAudioFormatALaw: .aLaw
        case kAudioFormatULaw: .uLaw
        case kAudioFormatAppleIMA4: .ima4
        default: nil
        }
    }

    /// The size of the input's packets, for a codec that has them all of
    /// one, and so without descriptions.
    private var inputPacketSize: Int? {
        switch inputCodec {
        case .aLaw, .uLaw: Int(input.mChannelsPerFrame)
        case .ima4: 34 * Int(input.mChannelsPerFrame)
        default: nil
        }
    }

    private static func framesPerPacket(_ codec: CodecType) -> UInt32 {
        switch codec {
        case .aac: 1024
        case .mp3: 1152
        case .mp2: 1152
        case .ac3, .eac3: 1536
        case .alac: 4096
        case .opus: 960
        case .aLaw, .uLaw: 1
        case .ima4: 64
        default: 0
        }
    }

    // MARK: Codecs

    private func makeEncoder() throws -> AudioEncoder {
        if let encoder { return encoder }
        let made = try AudioEncoder(settings: AudioEncoder.Settings(
            codec: .aac, sampleRate: output.mSampleRate, channelLayout: .standard(channelCount: Int(output.mChannelsPerFrame)),
            bitRate: Int(bitRate)
        ))
        encoder = made
        return made
    }

    private func makeDecoder() throws -> AudioDecoder {
        if let decoder { return decoder }
        guard let codec = inputCodec else { throw AudioCodecError.mismatchedAudio }
        var cookie = decompressionCookie ?? []
        if codec == .aac {
            cookie = cookie.isEmpty
                ? audioSpecificConfig(objectType: input.mFormatID == kAudioFormatMPEG4AAC_HE ? 5 : 2,
                                      sampleRate: input.mSampleRate, channels: Int(input.mChannelsPerFrame))
                : audioSpecificConfig(inCookie: cookie) ?? []
        }
        let format = AudioFormat(
            codec: codec, sampleRate: input.mSampleRate, channelLayout: .standard(channelCount: Int(input.mChannelsPerFrame)),
            framesPerPacket: Int(input.mFramesPerPacket), magicCookie: cookie
        )
        let made = try AudioDecoder(format: format, options: AudioDecoder.Options(layout: .float32))
        decoder = made
        return made
    }

    /// The encoder's cookie, as Apple's gives it: AAC LC's configuration,
    /// without the extension libavcodec adds to say there's no SBR.
    func compressionCookie() -> [UInt8]? {
        guard isEncoder else { return nil }
        let configuration = audioSpecificConfig(objectType: 2, sampleRate: output.mSampleRate, channels: Int(output.mChannelsPerFrame))
        return elementaryStreamDescriptor(audioSpecificConfig: configuration, averageBitRate: bitRate, maximumBitRate: bitRate)
    }

    /// Takes a decoder's cookie: false if it isn't one.
    func setDecompressionCookie(_ cookie: [UInt8]) -> Bool {
        if inputCodec == .aac, audioSpecificConfig(inCookie: cookie) == nil { return false }
        decompressionCookie = cookie
        decoder = nil
        return true
    }

    /// Sets the encoder's bit rate, before it starts.
    func setBitRate(_ rate: UInt32) -> OSStatus {
        let channels = UInt32(output.mChannelsPerFrame)
        guard rate >= 8000, rate <= 160_000 * channels else { return kAudioCodecUnsupportedFormatError }
        bitRate = rate
        if !isEncoding { encoder = nil }
        return noErr
    }

    // MARK: Converting

    /// Converts `samples` of `channels` at `rate`, input decoded, to the
    /// output's channels and rate, for the output.
    private func take(_ samples: [Float], channels: Int, rate: Double) throws {
        let outputs = Int(output.mChannelsPerFrame)
        var map = channelMap
        if channels != Int(input.mChannelsPerFrame) { map = Self.defaultMap(from: channels, to: outputs) }
        var mapped = samples
        if map != (0..<outputs).map(Int32.init) || channels != outputs {
            let frames = samples.count / channels
            mapped = [Float](repeating: 0, count: frames * outputs)
            for frame in 0..<frames {
                for (channel, source) in map.enumerated() where source >= 0 && Int(source) < channels {
                    mapped[frame * outputs + channel] = samples[frame * channels + Int(source)]
                }
            }
        }
        if rate > 0, outputRate > 0, rate != outputRate {
            if rateConverter?.inputRate != rate {
                rateConverter = try SampleRateConverter(
                    channelCount: outputs, inputRate: rate, outputRate: outputRate, startsAtOnce: primeMethod == kConverterPrimeMethod_None
                )
            }
            mapped = try rateConverter!.convert(mapped)
        }
        try give(mapped)
    }

    /// PCM at the output's rate and channels, to the output, or to the
    /// encoder.
    private func give(_ samples: [Float]) throws {
        guard !samples.isEmpty else { return }
        guard isEncoder else {
            pcm += samples
            return
        }
        let encoder = try makeEncoder()
        var samples = samples
        if !isEncoding {
            // Primed as Apple's: 2112 frames before the first.
            isEncoding = true
            let silence = max(0, 2112 - encoder.primingFrames) * Int(output.mChannelsPerFrame)
            samples = [Float](repeating: 0, count: silence) + samples
        }
        packets += try encoder.encode(pcmSample(samples)).compactMap { $0.data.map { Array($0.bytes) } }
    }

    private func pcmSample(_ samples: [Float]) -> SampleBuffer {
        let format = AudioFormat.linearPCM(
            sampleRate: outputRate, channelLayout: .standard(channelCount: Int(output.mChannelsPerFrame)), layout: .float32
        )
        let bytes = samples.withUnsafeBytes { BlockBuffer(bytes: $0) }
        return SampleBuffer(data: bytes, format: .audio(format), timing: SampleTiming(presentationTime: .invalid))
    }

    /// Gives the output what's held back, once the input has ended.
    private func flush() throws {
        if let decoder {
            for sample in try decoder.finish() { try takeDecoded(sample) }
        }
        if let rateConverter { try give(rateConverter.finish()) }
        if isEncoder, !encoderFinished {
            if let encoder {
                packets += try encoder.finish().compactMap { $0.data.map { Array($0.bytes) } }
            }
            encoderFinished = true
        }
    }

    private func takeDecoded(_ sample: SampleBuffer) throws {
        guard let data = sample.data, case .audio(let format)? = sample.format else { return }
        let samples = data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
        if format.channelCount == 2, output.mChannelsPerFrame == 1, channelMap == [0] {
            // Stereo decoded to mono is mixed, as Apple's decoders do, at
            // -3 dB a side.
            let mixed = stride(from: 0, to: samples.count - 1, by: 2).map { (samples[$0] + samples[$0 + 1]) * Float(0.5.squareRoot()) }
            try take(mixed, channels: 1, rate: format.sampleRate)
            return
        }
        try take(samples, channels: format.channelCount, rate: format.sampleRate)
    }

    /// Asks the input for up to `count` packets, and converts them: how
    /// many it gave, or what went wrong.
    private func pull(_ count: Int, _ proc: AudioConverterComplexInputDataProc, _ userData: UnsafeMutableRawPointer?) -> (OSStatus, Int) {
        let bufferCount = inputPCM?.bufferCount ?? 1
        let buffers = AudioBufferList.allocate(maximumBuffers: bufferCount)
        defer { free(buffers.unsafeMutablePointer) }
        for index in 0..<bufferCount {
            buffers[index] = AudioBuffer(mNumberChannels: inputPCM.map { $0.isInterleaved ? UInt32($0.channels) : 1 } ?? input.mChannelsPerFrame,
                                         mDataByteSize: 0, mData: nil)
        }
        var asked = UInt32(count)
        var descriptions: UnsafeMutablePointer<AudioStreamPacketDescription>?
        let status = withUnsafeMutablePointer(to: &descriptions) { descriptionsOut in
            proc(reference, &asked, buffers.unsafeMutablePointer, isDecoder ? descriptionsOut : nil, userData)
        }
        guard status == noErr else { return (status, 0) }
        let given = min(Int(asked), count)
        guard given > 0 else { return (noErr, 0) }
        do {
            if let inputPCM {
                let frames = min(given, inputPCM.frames(in: buffers))
                try take(inputPCM.read(buffers, frames: frames), channels: inputPCM.channels, rate: inputRate)
            } else {
                guard let data = buffers[0].mData else { return (kAudio_ParamError, 0) }
                let size = Int(buffers[0].mDataByteSize)
                var ranges: [Range<Int>] = []
                if let descriptions {
                    for index in 0..<given {
                        let start = Int(descriptions[index].mStartOffset), length = Int(descriptions[index].mDataByteSize)
                        guard start >= 0, start + length <= size else { return (kAudio_ParamError, 0) }
                        ranges.append(start..<(start + length))
                    }
                } else if let length = inputPacketSize {
                    let whole = min(given, size / length) * length
                    // A-law and μ-law are decoded however many at a time.
                    ranges = inputCodec == .ima4 ? stride(from: 0, to: whole, by: length).map { $0..<($0 + length) } : [0..<whole]
                } else if given == 1 {
                    ranges = [0..<size]
                } else {
                    return (kAudioConverterErr_RequiresPacketDescriptionsError, 0)
                }
                let decoder = try makeDecoder()
                for range in ranges where !range.isEmpty {
                    let packet = BlockBuffer(bytes: UnsafeRawBufferPointer(start: data + range.lowerBound, count: range.count))
                    for sample in try decoder.decode(SampleBuffer(data: packet, format: nil, timing: SampleTiming(presentationTime: .invalid))) {
                        try takeDecoded(sample)
                    }
                }
            }
        } catch {
            return (kAudioConverterErr_UnspecifiedError, 0)
        }
        return (noErr, given)
    }

    /// Fills the output's buffers with up to `ioPackets` packets.
    func fill(_ proc: AudioConverterComplexInputDataProc, _ userData: UnsafeMutableRawPointer?,
              _ ioPackets: UnsafeMutablePointer<UInt32>, _ buffers: UnsafeMutableAudioBufferListPointer,
              _ descriptions: UnsafeMutablePointer<AudioStreamPacketDescription>?) -> OSStatus {
        let wanted = Int(ioPackets.pointee)
        var status = noErr
        if let outputPCM {
            let room = min(wanted, outputPCM.frames(in: buffers))
            let channels = outputPCM.channels
            while (pcm.count - pcmRead) / channels < room {
                let needed = room - (pcm.count - pcmRead) / channels
                let frames = changesRate ? Int((Double(needed) * inputRate / outputRate).rounded(.up)) : needed
                let ask = !isDecoder ? frames : inputPacketSize == nil ? 1 : frames / max(1, Int(input.mFramesPerPacket))
                let (pulled, given) = pull(max(1, ask), proc, userData)
                if pulled != noErr {
                    status = pulled
                    break
                }
                if given == 0 {
                    do { try flush() } catch { status = kAudioConverterErr_UnspecifiedError }
                    break
                }
            }
            let frames = min(room, (pcm.count - pcmRead) / channels)
            outputPCM.write(pcm[pcmRead..<(pcmRead + frames * channels)], to: buffers)
            for index in 0..<outputPCM.bufferCount { buffers[index].mDataByteSize = UInt32(frames * outputPCM.bytesPerFramePerBuffer) }
            pcmRead += frames * channels
            if pcmRead == pcm.count || pcmRead > 1 << 16 {
                pcm.removeFirst(pcmRead)
                pcmRead = 0
            }
            ioPackets.pointee = UInt32(frames)
            return status
        }
        // Coded packets, as many as fit.
        while packets.count < wanted, !encoderFinished {
            let ask = Int((1024 * inputRate / outputRate).rounded(.up))
            let (pulled, given) = pull(ask, proc, userData)
            if pulled != noErr {
                status = pulled
                break
            }
            if given == 0 {
                do { try flush() } catch { status = kAudioConverterErr_UnspecifiedError }
            }
        }
        guard buffers.count > 0, let data = buffers[0].mData else {
            ioPackets.pointee = 0
            return status == noErr ? kAudio_ParamError : status
        }
        let room = Int(buffers[0].mDataByteSize)
        var offset = 0, count = 0
        while count < wanted, let packet = packets.first, offset + packet.count <= room {
            packet.withUnsafeBytes { (data + offset).copyMemory(from: $0.baseAddress!, byteCount: packet.count) }
            descriptions?[count] = AudioStreamPacketDescription(mStartOffset: Int64(offset), mVariableFramesInPacket: 0,
                                                                mDataByteSize: UInt32(packet.count))
            offset += packet.count
            count += 1
            packets.removeFirst()
        }
        buffers[0].mDataByteSize = UInt32(offset)
        ioPackets.pointee = UInt32(count)
        return status
    }

    /// Converts PCM in one go, without a change of rate.
    func convert(_ samples: [Float]) -> [Float] {
        let inputs = Int(input.mChannelsPerFrame), outputs = Int(output.mChannelsPerFrame)
        let frames = samples.count / inputs
        var mapped = [Float](repeating: 0, count: frames * outputs)
        for frame in 0..<frames {
            for (channel, source) in channelMap.enumerated() where source >= 0 && Int(source) < inputs {
                mapped[frame * outputs + channel] = samples[frame * inputs + Int(source)]
            }
        }
        return mapped
    }

    /// Drops what's held, for a stream that starts over.
    func reset() {
        decoder?.reset()
        encoder = nil
        isEncoding = false
        encoderFinished = false
        // Made again as the input comes, by the prime method as it is then.
        rateConverter = nil
        pcm.removeAll()
        pcmRead = 0
        packets.removeAll()
    }
}

extension AudioConverter {

    static func from(_ reference: AudioConverterRef) -> AudioConverter {
        Unmanaged<AudioConverter>.fromOpaque(UnsafeRawPointer(reference)).takeUnretainedValue()
    }
}

// MARK: - Functions

private func converter(_ reference: AudioConverterRef) -> AudioConverter {
    Unmanaged<AudioConverter>.fromOpaque(UnsafeRawPointer(reference)).takeUnretainedValue()
}

/// A converter from one description to another: `kAudio_ParamError` for
/// one that isn't whole, `kAudioConverterErr_FormatNotSupported` for a
/// conversion it doesn't make.
@discardableResult
public func AudioConverterNew(
    _ inSourceFormat: UnsafePointer<AudioStreamBasicDescription>,
    _ inDestinationFormat: UnsafePointer<AudioStreamBasicDescription>,
    _ outAudioConverter: UnsafeMutablePointer<AudioConverterRef?>
) -> OSStatus {
    outAudioConverter.pointee = nil
    let (status, made) = AudioConverter.make(from: inSourceFormat.pointee, to: inDestinationFormat.pointee)
    guard let made else { return status }
    _ = Unmanaged.passRetained(made)
    outAudioConverter.pointee = made.reference
    return noErr
}

/// Ends a converter.
@discardableResult
public func AudioConverterDispose(_ inAudioConverter: AudioConverterRef) -> OSStatus {
    Unmanaged<AudioConverter>.fromOpaque(UnsafeRawPointer(inAudioConverter)).release()
    return noErr
}

/// Drops the audio a converter holds, as before a seek.
@discardableResult
public func AudioConverterReset(_ inAudioConverter: AudioConverterRef) -> OSStatus {
    converter(inAudioConverter).reset()
    return noErr
}

/// Converts interleaved linear PCM in one go, of the same rate:
/// `kAudioConverterErr_InvalidInputSize` if the output won't hold it.
@discardableResult
public func AudioConverterConvertBuffer(
    _ inAudioConverter: AudioConverterRef,
    _ inInputDataSize: UInt32,
    _ inInputData: UnsafeRawPointer,
    _ ioOutputDataSize: UnsafeMutablePointer<UInt32>,
    _ outOutputData: UnsafeMutableRawPointer
) -> OSStatus {
    let converter = converter(inAudioConverter)
    guard let input = converter.inputPCM, let output = converter.outputPCM, input.isInterleaved, output.isInterleaved,
          !converter.changesRate else { return kAudio_ParamError }
    let frames = Int(inInputDataSize) / input.bytesPerFramePerBuffer
    let size = frames * output.bytesPerFramePerBuffer
    guard Int(ioOutputDataSize.pointee) >= size else { return kAudioConverterErr_InvalidInputSize }
    output.write(converter.convert(input.read(inInputData, frames: frames)), to: outOutputData)
    ioOutputDataSize.pointee = UInt32(size)
    return noErr
}

/// Converts linear PCM in lists of buffers in one go, of the same rate.
@discardableResult
public func AudioConverterConvertComplexBuffer(
    _ inAudioConverter: AudioConverterRef,
    _ inNumberPCMFrames: UInt32,
    _ inInputData: UnsafePointer<AudioBufferList>,
    _ outOutputData: UnsafeMutablePointer<AudioBufferList>
) -> OSStatus {
    let converter = converter(inAudioConverter)
    guard let input = converter.inputPCM, let output = converter.outputPCM, !converter.changesRate else { return kAudio_ParamError }
    let inputs = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: inInputData))
    let outputs = UnsafeMutableAudioBufferListPointer(outOutputData)
    let frames = Int(inNumberPCMFrames)
    guard input.frames(in: inputs) >= frames, output.frames(in: outputs) >= frames else { return kAudioConverterErr_InvalidInputSize }
    output.write(converter.convert(input.read(inputs, frames: frames))[...], to: outputs)
    for index in 0..<output.bufferCount { outputs[index].mDataByteSize = UInt32(frames * output.bytesPerFramePerBuffer) }
    return noErr
}

/// Fills `outOutputData` with up to `ioOutputDataPacketSize` packets,
/// converted from what `inInputDataProc` gives, and says how many it gave:
/// fewer once the input ends, and for coded audio, as many as fit.
@discardableResult
public func AudioConverterFillComplexBuffer(
    _ inAudioConverter: AudioConverterRef,
    _ inInputDataProc: AudioConverterComplexInputDataProc,
    _ inInputDataProcUserData: UnsafeMutableRawPointer?,
    _ ioOutputDataPacketSize: UnsafeMutablePointer<UInt32>,
    _ outOutputData: UnsafeMutablePointer<AudioBufferList>,
    _ outPacketDescription: UnsafeMutablePointer<AudioStreamPacketDescription>?
) -> OSStatus {
    guard !converter(inAudioConverter).isUnbuffered else { return kAudioConverterErr_OperationNotSupported }
    return converter(inAudioConverter).fill(
        inInputDataProc, inInputDataProcUserData, ioOutputDataPacketSize, UnsafeMutableAudioBufferListPointer(outOutputData),
        outPacketDescription
    )
}

// MARK: Properties

extension AudioConverter {

    /// A property's bytes, or why there are none.
    func property(_ id: AudioConverterPropertyID) -> (status: OSStatus, bytes: [UInt8], writable: Bool) {
        func value<T>(_ value: T, writable: Bool = false) -> (OSStatus, [UInt8], Bool) {
            (noErr, withUnsafeBytes(of: value) { Array($0) }, writable)
        }
        func description(_ description: AudioStreamBasicDescription) -> (OSStatus, [UInt8], Bool) {
            var bytes = withUnsafeBytes(of: description) { Array($0) }
            bytes += [UInt8](repeating: 0, count: max(0, 40 - bytes.count))
            return (noErr, bytes, false)
        }
        let unsupported = (kAudioConverterErr_PropertyNotSupported, [UInt8](), false)
        let pcm = inputPCM != nil && outputPCM != nil
        switch id {
        case kAudioConverterPropertyMinimumInputBufferSize:
            return value(UInt32(pcm ? inputPCM!.bytesPerFramePerBuffer : 0))
        case kAudioConverterPropertyMinimumOutputBufferSize:
            return pcm ? value(UInt32(outputPCM!.bytesPerFramePerBuffer)) : unsupported
        case kAudioConverterPropertyMaximumInputPacketSize:
            return value(UInt32(inputPCM?.bytesPerFramePerBuffer ?? 1024 * Int(input.mChannelsPerFrame)))
        case kAudioConverterPropertyMaximumOutputPacketSize:
            return value(UInt32(outputPCM?.bytesPerFramePerBuffer ?? 768 * Int(output.mChannelsPerFrame)))
        case kAudioConverterEncodeBitRate:
            if isEncoder { return value(bitRate, writable: true) }
            return isDecoder ? value(UInt32(0)) : unsupported
        case kAudioConverterPrimeMethod:
            return changesRate ? value(primeMethod, writable: true) : unsupported
        case kAudioConverterSampleRateConverterQuality:
            return changesRate ? value(quality, writable: true) : unsupported
        case kAudioConverterSampleRateConverterComplexity:
            return changesRate ? value(complexity, writable: true) : unsupported
        case kAudioConverterPrimeInfo:
            if pcm, !changesRate { return (noErr, [], false) }
            return value(primeInfo, writable: isDecoder)
        case kAudioConverterChannelMap:
            return (noErr, channelMap.flatMap { value in withUnsafeBytes(of: value) { Array($0) } }, true)
        case kAudioConverterCompressionMagicCookie:
            guard let cookie = compressionCookie() else { return unsupported }
            return (noErr, cookie, true)
        case kAudioConverterDecompressionMagicCookie:
            guard let decompressionCookie else { return unsupported }
            return (noErr, decompressionCookie, true)
        case kAudioConverterCurrentInputStreamDescription:
            return description(input)
        case kAudioConverterCurrentOutputStreamDescription:
            return description(output)
        default:
            return unsupported
        }
    }

    func setProperty(_ id: AudioConverterPropertyID, _ bytes: UnsafeRawBufferPointer) -> OSStatus {
        func number() -> UInt32? { bytes.count == 4 ? bytes.loadUnaligned(as: UInt32.self) : nil }
        switch id {
        case kAudioConverterEncodeBitRate:
            guard isEncoder else { return kAudioConverterErr_PropertyNotSupported }
            guard let rate = number() else { return kAudioConverterErr_BadPropertySizeError }
            return setBitRate(rate)
        case kAudioConverterPrimeMethod, kAudioConverterSampleRateConverterQuality, kAudioConverterSampleRateConverterComplexity:
            guard changesRate else { return kAudioConverterErr_PropertyNotSupported }
            guard let value = number() else { return kAudioConverterErr_BadPropertySizeError }
            switch id {
            case kAudioConverterPrimeMethod: primeMethod = value
            case kAudioConverterSampleRateConverterQuality: quality = value
            default: complexity = value
            }
            return noErr
        case kAudioConverterPrimeInfo:
            guard isDecoder else { return kAudioConverterErr_PropertyNotSupported }
            guard bytes.count == MemoryLayout<AudioConverterPrimeInfo>.size else { return kAudioConverterErr_BadPropertySizeError }
            primeInfo = bytes.loadUnaligned(as: AudioConverterPrimeInfo.self)
            return noErr
        case kAudioConverterChannelMap:
            guard bytes.count % 4 == 0, bytes.count <= channelMap.count * 4 else { return kAudioConverterErr_BadPropertySizeError }
            let values = (0..<(bytes.count / 4)).map { bytes.loadUnaligned(fromByteOffset: $0 * 4, as: Int32.self) }
            guard values.allSatisfy({ $0 >= -1 && $0 < Int32(input.mChannelsPerFrame) }) else { return kAudio_ParamError }
            channelMap.replaceSubrange(0..<values.count, with: values)
            return noErr
        case kAudioConverterCompressionMagicCookie:
            return isEncoder ? noErr : kAudioConverterErr_PropertyNotSupported
        case kAudioConverterDecompressionMagicCookie:
            guard isDecoder else { return kAudioConverterErr_PropertyNotSupported }
            return setDecompressionCookie(Array(bytes)) ? noErr : kAudioCodecUnsupportedFormatError
        default:
            return property(id).status == noErr ? kAudioConverterErr_OperationNotSupported : kAudioConverterErr_PropertyNotSupported
        }
    }
}

/// A property's size, and whether it can be set.
@discardableResult
public func AudioConverterGetPropertyInfo(
    _ inAudioConverter: AudioConverterRef,
    _ inPropertyID: AudioConverterPropertyID,
    _ outSize: UnsafeMutablePointer<UInt32>?,
    _ outWritable: UnsafeMutablePointer<DarwinBoolean>?
) -> OSStatus {
    let (status, bytes, writable) = converter(inAudioConverter).property(inPropertyID)
    guard status == noErr else { return status }
    outSize?.pointee = UInt32(bytes.count)
    outWritable?.pointee = DarwinBoolean(writable)
    return noErr
}

/// Copies a property into `outPropertyData`, which holds
/// `ioPropertyDataSize` bytes, and says how many it took.
@discardableResult
public func AudioConverterGetProperty(
    _ inAudioConverter: AudioConverterRef,
    _ inPropertyID: AudioConverterPropertyID,
    _ ioPropertyDataSize: UnsafeMutablePointer<UInt32>,
    _ outPropertyData: UnsafeMutableRawPointer
) -> OSStatus {
    let (status, bytes, _) = converter(inAudioConverter).property(inPropertyID)
    guard status == noErr else { return status }
    guard Int(ioPropertyDataSize.pointee) >= bytes.count else { return kAudioConverterErr_BadPropertySizeError }
    bytes.withUnsafeBytes { if let base = $0.baseAddress { outPropertyData.copyMemory(from: base, byteCount: bytes.count) } }
    ioPropertyDataSize.pointee = UInt32(bytes.count)
    return noErr
}

@discardableResult
public func AudioConverterSetProperty(
    _ inAudioConverter: AudioConverterRef,
    _ inPropertyID: AudioConverterPropertyID,
    _ inPropertyDataSize: UInt32,
    _ inPropertyData: UnsafeRawPointer
) -> OSStatus {
    converter(inAudioConverter).setProperty(inPropertyID, UnsafeRawBufferPointer(start: inPropertyData, count: Int(inPropertyDataSize)))
}
