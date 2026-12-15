import Foundation

/// An audio file read and written as linear PCM of the caller's choosing,
/// as Apple's ExtAudioFile is: the file's audio decoded and converted to
/// the client's format, without the encoder's priming, and the client's
/// encoded, primed and described as Apple's encoder's.
///
/// Reading goes through two converters: the file's audio to floats at its
/// own rate and channels, its priming and remainder cut there, then those
/// to the client's format. Times are in the file's frames.
final class ExtAudioFile {

    let file: AudioFile

    private let ownsFile: Bool

    let isWriting: Bool

    private(set) var clientFormat: AudioStreamBasicDescription?

    /// How C code refers to this file.
    private(set) var reference: ExtAudioFileRef!

    // Reading.

    private var decoder: AudioConverterRef?

    private var clientConverter: AudioConverterRef?

    private var nextPacket: Int64 = 0

    /// The frame, of all the file's, priming too, the decoder gives next.
    private var decodedFrame: Int64 = 0

    /// The first frame given, of all the file's.
    private var firstFrame: Int64 = 0

    private var decoderEnded = false

    /// Decoded frames, cut, for the client's converter.
    private var pending: [Float] = []

    /// The packets given the decoder, and their description, which stay
    /// while it reads them.
    private var packetBytes = Scratch()

    private let packetDescription = UnsafeMutablePointer<AudioStreamPacketDescription>.allocate(capacity: 1)

    /// The frames given the client's converter.
    private var clientInput = Scratch()

    private var seekBase: Int64 = 0

    private var clientFramesRead: Int64 = 0

    // Writing.

    private var encoder: AudioConverterRef?

    /// The frames given to write, and how many of them the encoder has
    /// taken.
    private var writeInput: (list: UnsafePointer<AudioBufferList>, frames: UInt32, taken: UInt32)?

    private var inputEnded = false

    private var framesWritten: Int64 = 0

    private init(file: AudioFile, ownsFile: Bool, writing: Bool) {
        self.file = file
        self.ownsFile = ownsFile
        self.isWriting = writing
        reference = OpaquePointer(Unmanaged.passUnretained(self).toOpaque())
    }

    deinit {
        packetDescription.deallocate()
        packetBytes.free()
        clientInput.free()
        if let decoder { AudioConverterDispose(decoder) }
        if let clientConverter { AudioConverterDispose(clientConverter) }
        if let encoder { AudioConverterDispose(encoder) }
    }

    static func make(_ file: AudioFile, owned: Bool, writing: Bool) -> ExtAudioFile {
        ExtAudioFile(file: file, ownsFile: owned, writing: writing)
    }

    private var fileFormat: AudioStreamBasicDescription { file.layout.format }

    /// Floats at the file's rate and channels.
    private var decodedFormat: AudioStreamBasicDescription {
        .linearPCM(rate: fileFormat.mSampleRate, channels: decodedChannels, bits: 32, float: true)
    }

    /// The channels decoded: the file's, or mono, which a decoder mixes.
    private var decodedChannels: UInt32 = 0

    // MARK: Client format

    func setClientFormat(_ format: AudioStreamBasicDescription) -> OSStatus {
        let position = tell()
        guard format.isLinearPCM else { return kExtAudioFileError_NonPCMClientFormat }
        guard PCMFormat(format) != nil else { return kExtAudioFileError_InvalidDataFormat }
        if isWriting {
            guard framesWritten == 0 else { return kExtAudioFileError_InvalidOperationOrder }
            var client = format, output = fileFormat
            var converter: AudioConverterRef?
            let status = AudioConverterNew(&client, &output, &converter)
            guard status == noErr, let converter else { return status }
            if let encoder { AudioConverterDispose(encoder) }
            encoder = converter
            clientFormat = format
            // The file's, as the encoder describes it.
            var described = AudioStreamBasicDescription()
            var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
            if AudioConverterGetProperty(converter, kAudioConverterCurrentOutputStreamDescription, &size, &described) == noErr {
                file.layout.format = described
            }
            if !output.isLinearPCM { return takeCookie() }
            return noErr
        }
        decodedChannels = !fileFormat.isLinearPCM && fileFormat.mChannelsPerFrame == 2 && format.mChannelsPerFrame == 1
            ? 1 : fileFormat.mChannelsPerFrame
        var decoded = decodedFormat, file = fileFormat, client = format
        var decoder: AudioConverterRef?, converter: AudioConverterRef?
        var status = AudioConverterNew(&file, &decoded, &decoder)
        guard status == noErr, let decoder else { return status }
        if !file.isLinearPCM, !self.file.layout.cookie.isEmpty {
            let cookie = self.file.layout.cookie
            _ = AudioConverterSetProperty(decoder, kAudioConverterDecompressionMagicCookie, UInt32(cookie.count), cookie)
        }
        status = AudioConverterNew(&decoded, &client, &converter)
        guard status == noErr, let converter else {
            AudioConverterDispose(decoder)
            return status
        }
        if decoded.mChannelsPerFrame == 1, client.mChannelsPerFrame > 2 {
            // Mono to its first channel only, past stereo.
            var map = [Int32](repeating: -1, count: Int(client.mChannelsPerFrame))
            map[0] = 0
            _ = AudioConverterSetProperty(converter, kAudioConverterChannelMap, UInt32(map.count * 4), map)
        }
        if let old = self.decoder { AudioConverterDispose(old) }
        if let old = clientConverter { AudioConverterDispose(old) }
        self.decoder = decoder
        clientConverter = converter
        clientFormat = format
        // From where it's read up to.
        return seek(to: position)
    }

    /// The encoder's cookie, for the file, its peak rate unsaid, as
    /// Apple's.
    private func takeCookie() -> OSStatus {
        guard let encoder else { return noErr }
        var size: UInt32 = 0
        guard AudioConverterGetPropertyInfo(encoder, kAudioConverterCompressionMagicCookie, &size, nil) == noErr, size > 0 else { return noErr }
        var cookie = [UInt8](repeating: 0, count: Int(size))
        guard AudioConverterGetProperty(encoder, kAudioConverterCompressionMagicCookie, &size, &cookie) == noErr else { return noErr }
        var rate: UInt32 = 0, rateSize: UInt32 = 4
        _ = AudioConverterGetProperty(encoder, kAudioConverterEncodeBitRate, &rateSize, &rate)
        if let configuration = audioSpecificConfig(inCookie: cookie) {
            cookie = elementaryStreamDescriptor(audioSpecificConfig: configuration, averageBitRate: rate, maximumBitRate: 0)
        }
        return cookie.withUnsafeBytes { file.setProperty(kAudioFilePropertyMagicCookieData, $0) }
    }

    // MARK: Reading

    /// Where reading is, in the file's frames.
    func tell() -> Int64 {
        if isWriting { return fileFrames(fromClient: framesWritten) }
        guard clientFormat != nil else { return nextPacket }
        return seekBase + fileFrames(fromClient: clientFramesRead)
    }

    private func fileFrames(fromClient frames: Int64) -> Int64 {
        guard let clientFormat, clientFormat.mSampleRate > 0, clientFormat.mSampleRate != fileFormat.mSampleRate else { return frames }
        return Int64((Double(frames) * fileFormat.mSampleRate / clientFormat.mSampleRate).rounded())
    }

    func seek(to frame: Int64) -> OSStatus {
        guard !isWriting, clientFormat != nil, frame >= 0 else { return kExtAudioFileError_InvalidSeek }
        if let decoder { AudioConverterReset(decoder) }
        if let clientConverter { AudioConverterReset(clientConverter) }
        pending.removeAll()
        decoderEnded = false
        let layout = file.layout
        let target = Int64(layout.priming) + frame
        if layout.format.mFramesPerPacket > 0 {
            let length = Int64(layout.format.mFramesPerPacket)
            // A packet before, for a decoder to start from.
            let preroll: Int64 = layout.format.isLinearPCM ? 0 : 1
            nextPacket = max(0, target / length - preroll)
            decodedFrame = nextPacket * length
        } else {
            var start: Int64 = 0, index = 0
            while index < layout.packets.count, start + Int64(layout.packets[index].frames) <= target {
                start += Int64(layout.packets[index].frames)
                index += 1
            }
            if index > 0 {
                index -= 1
                start -= Int64(layout.packets[index].frames)
            }
            nextPacket = Int64(index)
            decodedFrame = start
        }
        firstFrame = target
        seekBase = frame
        clientFramesRead = 0
        return noErr
    }

    /// Asked by the decoder: the file's next packets.
    private static let filePackets: AudioConverterComplexInputDataProc = { _, ioPackets, ioData, outDescriptions, userData in
        let reader = Unmanaged<ExtAudioFile>.fromOpaque(userData!).takeUnretainedValue()
        return reader.givePackets(ioPackets, ioData, outDescriptions)
    }

    private func givePackets(_ ioPackets: UnsafeMutablePointer<UInt32>, _ ioData: UnsafeMutablePointer<AudioBufferList>,
                             _ outDescriptions: UnsafeMutablePointer<UnsafeMutablePointer<AudioStreamPacketDescription>?>?) -> OSStatus {
        let buffers = UnsafeMutableAudioBufferListPointer(ioData)
        let layout = file.layout
        let wanted = layout.isConstantBitRate ? min(Int(ioPackets.pointee), 4096) : 1
        var count = UInt32(wanted)
        var capacity = layout.isConstantBitRate ? UInt32(wanted) * layout.format.mBytesPerPacket : max(layout.maximumPacketSize, 1)
        let bytes = packetBytes.reserve(Int(capacity))
        let status = file.readPackets(from: nextPacket, count: &count, capacity: &capacity, descriptions: packetDescription, into: bytes)
        guard status == noErr else { return status }
        nextPacket += Int64(count)
        buffers[0].mData = count > 0 ? bytes : nil
        buffers[0].mDataByteSize = capacity
        if !layout.isConstantBitRate, count > 0 {
            outDescriptions?.pointee = packetDescription
        }
        ioPackets.pointee = count
        return noErr
    }

    /// Decodes more of the file into `pending`, cut to its sound: false at
    /// its end.
    private func decodeMore() -> Bool {
        guard let decoder, !decoderEnded else { return false }
        let channels = Int(decodedChannels)
        let capacity = 4096
        var samples = [Float](repeating: 0, count: capacity * channels)
        var frames = UInt32(capacity)
        let status = samples.withUnsafeMutableBytes { raw in
            var list = AudioBufferList(mNumberBuffers: 1, mBuffers: AudioBuffer(mNumberChannels: UInt32(channels), mDataByteSize: UInt32(raw.count),
                                                                               mData: raw.baseAddress))
            return AudioConverterFillComplexBuffer(decoder, Self.filePackets, Unmanaged.passUnretained(self).toOpaque(), &frames, &list, nil)
        }
        guard status == noErr, frames > 0 else {
            decoderEnded = true
            return false
        }
        let start = decodedFrame, end = decodedFrame + Int64(frames)
        decodedFrame = end
        let layout = file.layout
        let soundEnd = Int64(layout.priming) + layout.soundFrames
        let from = max(start, firstFrame), to = min(end, soundEnd)
        if from < to {
            pending += samples[(Int(from - start) * channels)..<(Int(to - start) * channels)]
        }
        if end >= soundEnd {
            decoderEnded = true
        }
        return true
    }

    /// Asked by the client's converter: decoded frames.
    private static let decodedFrames: AudioConverterComplexInputDataProc = { _, ioPackets, ioData, _, userData in
        let reader = Unmanaged<ExtAudioFile>.fromOpaque(userData!).takeUnretainedValue()
        return reader.giveDecoded(ioPackets, ioData)
    }

    private func giveDecoded(_ ioPackets: UnsafeMutablePointer<UInt32>, _ ioData: UnsafeMutablePointer<AudioBufferList>) -> OSStatus {
        let channels = Int(decodedChannels)
        let wanted = Int(ioPackets.pointee)
        while pending.count / channels < wanted, decodeMore() {}
        let frames = min(wanted, pending.count / channels)
        let size = frames * channels * MemoryLayout<Float>.size
        let input = clientInput.reserve(size)
        pending.withUnsafeBytes { input.copyMemory(from: $0.baseAddress!, byteCount: size) }
        pending.removeFirst(frames * channels)
        let buffers = UnsafeMutableAudioBufferListPointer(ioData)
        buffers[0].mData = frames > 0 ? input : nil
        buffers[0].mDataByteSize = UInt32(size)
        ioPackets.pointee = UInt32(frames)
        return noErr
    }

    func read(_ ioFrames: UnsafeMutablePointer<UInt32>, _ list: UnsafeMutablePointer<AudioBufferList>) -> OSStatus {
        guard !isWriting else { return kExtAudioFileError_InvalidOperationOrder }
        guard let clientConverter else {
            // The file's own frames.
            guard fileFormat.isLinearPCM else { return kExtAudioFileError_NonPCMClientFormat }
            let buffers = UnsafeMutableAudioBufferListPointer(list)
            var count = ioFrames.pointee
            var capacity = buffers.count > 0 ? buffers[0].mDataByteSize : 0
            let status = file.readPackets(from: nextPacket, count: &count, capacity: &capacity, descriptions: nil, into: buffers[0].mData)
            guard status == noErr else { return status }
            nextPacket += Int64(count)
            buffers[0].mDataByteSize = capacity
            ioFrames.pointee = count
            return noErr
        }
        let status = AudioConverterFillComplexBuffer(clientConverter, Self.decodedFrames, Unmanaged.passUnretained(self).toOpaque(), ioFrames, list, nil)
        clientFramesRead += Int64(ioFrames.pointee)
        return status
    }

    // MARK: Writing

    /// What the encoder's input says while it waits for more.
    private static let waiting: OSStatus = 0x7761_6974  // 'wait'

    private static let clientFrames: AudioConverterComplexInputDataProc = { _, ioPackets, ioData, _, userData in
        let writer = Unmanaged<ExtAudioFile>.fromOpaque(userData!).takeUnretainedValue()
        return writer.giveClientFrames(ioPackets, ioData)
    }

    private func giveClientFrames(_ ioPackets: UnsafeMutablePointer<UInt32>, _ ioData: UnsafeMutablePointer<AudioBufferList>) -> OSStatus {
        guard let input = writeInput, input.taken < input.frames, let client = clientFormat, let pcm = PCMFormat(client) else {
            ioPackets.pointee = 0
            return inputEnded ? noErr : Self.waiting
        }
        // As many as it asks for, from where it got to.
        let frames = min(ioPackets.pointee, input.frames - input.taken)
        let given = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input.list))
        let buffers = UnsafeMutableAudioBufferListPointer(ioData)
        let skipped = Int(input.taken) * pcm.bytesPerFramePerBuffer
        for index in 0..<min(given.count, buffers.count) {
            buffers[index] = AudioBuffer(mNumberChannels: given[index].mNumberChannels,
                                         mDataByteSize: frames * UInt32(pcm.bytesPerFramePerBuffer),
                                         mData: given[index].mData.map { $0 + skipped })
        }
        writeInput?.taken += frames
        ioPackets.pointee = frames
        return noErr
    }

    /// Converts what's given, or what's held at the end, and writes it.
    private func encode() -> OSStatus {
        guard let encoder else { return noErr }
        let output = fileFormat
        let packets: UInt32 = output.isLinearPCM ? 4096 : 16
        var maximum: UInt32 = 0, size: UInt32 = 4
        _ = AudioConverterGetProperty(encoder, kAudioConverterPropertyMaximumOutputPacketSize, &size, &maximum)
        let capacity = Int(packets) * Int(max(maximum, output.mBytesPerPacket, 1))
        var bytes = [UInt8](repeating: 0, count: capacity)
        var descriptions = [AudioStreamPacketDescription](repeating: AudioStreamPacketDescription(), count: Int(packets))
        while true {
            var count = packets
            let status = bytes.withUnsafeMutableBytes { raw in
                var list = AudioBufferList(mNumberBuffers: 1, mBuffers: AudioBuffer(mNumberChannels: output.mChannelsPerFrame,
                                                                                   mDataByteSize: UInt32(raw.count), mData: raw.baseAddress))
                return descriptions.withUnsafeMutableBufferPointer {
                    AudioConverterFillComplexBuffer(encoder, Self.clientFrames, Unmanaged.passUnretained(self).toOpaque(), &count, &list,
                                                    output.isLinearPCM ? nil : $0.baseAddress)
                }
            }
            if count > 0 {
                let written = bytes.withUnsafeBytes { raw in
                    descriptions.withUnsafeBufferPointer {
                        var written = count
                        let used = output.isLinearPCM ? count * output.mBytesPerPacket
                            : $0.prefix(Int(count)).map { UInt32($0.mStartOffset) + $0.mDataByteSize }.max() ?? 0
                        return file.writePackets(at: file.layout.packetCount, count: &written, bytes: used,
                                                 descriptions: output.isLinearPCM ? nil : $0.baseAddress, from: raw.baseAddress!)
                    }
                }
                if written != noErr { return written }
            }
            if status == Self.waiting { return noErr }
            if status != noErr { return status }
            if count == 0 { return noErr }
        }
    }

    func write(_ frames: UInt32, _ list: UnsafePointer<AudioBufferList>) -> OSStatus {
        guard isWriting else { return kExtAudioFileError_InvalidOperationOrder }
        guard encoder != nil else {
            guard fileFormat.isLinearPCM else { return kExtAudioFileError_NonPCMClientFormat }
            var count = frames
            let buffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: list))
            guard buffers.count > 0, let data = buffers[0].mData else { return kAudio_ParamError }
            let status = file.writePackets(at: file.layout.packetCount, count: &count, bytes: buffers[0].mDataByteSize, descriptions: nil, from: data)
            if status == noErr { framesWritten += Int64(frames) }
            return status
        }
        guard frames > 0 else { return noErr }
        writeInput = (list, frames, 0)
        let status = encode()
        writeInput = nil
        if status == noErr { framesWritten += Int64(frames) }
        return status
    }

    /// Finishes what's written: the encoder's last packets, and the frames
    /// of sound among them.
    func finish() -> OSStatus {
        var status = noErr
        if isWriting, let encoder {
            inputEnded = true
            status = encode()
            if !fileFormat.isLinearPCM {
                var prime = AudioConverterPrimeInfo(), size = UInt32(MemoryLayout<AudioConverterPrimeInfo>.size)
                _ = AudioConverterGetProperty(encoder, kAudioConverterPrimeInfo, &size, &prime)
                let valid = fileFrames(fromClient: framesWritten)
                let total = file.layout.totalFrames
                file.layout.priming = Int32(prime.leadingFrames)
                file.layout.validFrames = valid
                file.layout.remainder = Int32(clamping: max(0, total - Int64(prime.leadingFrames) - valid))
            }
        }
        if ownsFile {
            let closed = file.close()
            if status == noErr { status = closed }
        }
        return status
    }

    // MARK: Properties

    func property(_ id: ExtAudioFilePropertyID) -> (status: OSStatus, bytes: [UInt8], writable: Bool) {
        func value<T>(_ value: T, writable: Bool = false) -> (OSStatus, [UInt8], Bool) {
            (noErr, withUnsafeBytes(of: value) { Array($0) }, writable)
        }
        func description(_ format: AudioStreamBasicDescription, writable: Bool) -> (OSStatus, [UInt8], Bool) {
            var bytes = withUnsafeBytes(of: format) { Array($0) }
            bytes += [UInt8](repeating: 0, count: max(0, 40 - bytes.count))
            return (noErr, bytes, writable)
        }
        switch id {
        case kExtAudioFileProperty_FileDataFormat:
            return description(fileFormat, writable: false)
        case kExtAudioFileProperty_ClientDataFormat:
            return description(clientFormat ?? AudioStreamBasicDescription(), writable: true)
        case kExtAudioFileProperty_FileLengthFrames:
            let frames = isWriting ? fileFrames(fromClient: framesWritten) : file.layout.soundFrames
            return value(frames, writable: fileFormat.isLinearPCM)
        case kExtAudioFileProperty_AudioConverter:
            let converter: AudioConverterRef? = isWriting ? encoder : clientConverter
            return value(converter)
        case kExtAudioFileProperty_AudioFile:
            return value(Optional(file.reference!))
        case kExtAudioFileProperty_FileMaxPacketSize:
            return value(file.layout.maximumPacketSize)
        case kExtAudioFileProperty_ClientMaxPacketSize:
            return value(clientFormat?.mBytesPerPacket ?? fileFormat.mBytesPerPacket)
        default:
            return (kExtAudioFileError_InvalidProperty, [], false)
        }
    }

    func setProperty(_ id: ExtAudioFilePropertyID, _ bytes: UnsafeRawBufferPointer) -> OSStatus {
        switch id {
        case kExtAudioFileProperty_ClientDataFormat:
            guard bytes.count == MemoryLayout<AudioStreamBasicDescription>.size else { return kExtAudioFileError_InvalidPropertySize }
            return setClientFormat(bytes.loadUnaligned(as: AudioStreamBasicDescription.self))
        default:
            return property(id).status == noErr ? kAudioFileOperationNotSupportedError : kExtAudioFileError_InvalidProperty
        }
    }
}

// MARK: - Functions

private func extAudioFile(_ reference: ExtAudioFileRef) -> ExtAudioFile {
    Unmanaged<ExtAudioFile>.fromOpaque(UnsafeRawPointer(reference)).takeUnretainedValue()
}

private func retained(_ file: ExtAudioFile) -> ExtAudioFileRef {
    _ = Unmanaged.passRetained(file)
    return file.reference
}

/// Opens a file to read.
@discardableResult
public func ExtAudioFileOpenURL(_ inURL: CFURL, _ outExtAudioFile: UnsafeMutablePointer<ExtAudioFileRef?>) -> OSStatus {
    outExtAudioFile.pointee = nil
    let url = inURL as URL
    guard url.isFileURL else { return kAudioFileUnspecifiedError }
    let (status, file) = AudioFile.open(url, .readPermission)
    guard let file else { return status }
    outExtAudioFile.pointee = retained(.make(file, owned: true, writing: false))
    return noErr
}

/// Makes a file of `inFileType`, holding `inStreamDesc`, to write.
@discardableResult
public func ExtAudioFileCreateWithURL(
    _ inURL: CFURL,
    _ inFileType: AudioFileTypeID,
    _ inStreamDesc: UnsafePointer<AudioStreamBasicDescription>,
    _ inChannelLayout: UnsafePointer<AudioChannelLayout>?,
    _ inFlags: UInt32,
    _ outExtAudioFile: UnsafeMutablePointer<ExtAudioFileRef?>
) -> OSStatus {
    outExtAudioFile.pointee = nil
    let url = inURL as URL
    guard url.isFileURL else { return kAudioFileUnspecifiedError }
    let (status, file) = AudioFile.create(url, inFileType, inStreamDesc.pointee, AudioFileFlags(rawValue: inFlags))
    guard let file else { return status }
    outExtAudioFile.pointee = retained(.make(file, owned: true, writing: true))
    return noErr
}

/// Reads or writes an audio file that's open.
@discardableResult
public func ExtAudioFileWrapAudioFileID(
    _ inFileID: AudioFileID,
    _ inForWriting: Bool,
    _ outExtAudioFile: UnsafeMutablePointer<ExtAudioFileRef?>
) -> OSStatus {
    let file = AudioFile.from(inFileID)
    outExtAudioFile.pointee = retained(.make(file, owned: false, writing: inForWriting))
    return noErr
}

/// Finishes a file, and lets it go: a file written gets its last packets.
@discardableResult
public func ExtAudioFileDispose(_ inExtAudioFile: ExtAudioFileRef) -> OSStatus {
    let file = Unmanaged<ExtAudioFile>.fromOpaque(UnsafeRawPointer(inExtAudioFile))
    let status = file.takeUnretainedValue().finish()
    file.release()
    return status
}

/// Reads up to `ioNumberFrames` frames, in the client's format, and says
/// how many: none at the end.
@discardableResult
public func ExtAudioFileRead(
    _ inExtAudioFile: ExtAudioFileRef,
    _ ioNumberFrames: UnsafeMutablePointer<UInt32>,
    _ ioData: UnsafeMutablePointer<AudioBufferList>
) -> OSStatus {
    extAudioFile(inExtAudioFile).read(ioNumberFrames, ioData)
}

/// Writes frames of the client's format.
@discardableResult
public func ExtAudioFileWrite(
    _ inExtAudioFile: ExtAudioFileRef,
    _ inNumberFrames: UInt32,
    _ ioData: UnsafePointer<AudioBufferList>
) -> OSStatus {
    extAudioFile(inExtAudioFile).write(inNumberFrames, ioData)
}

/// Writes frames of the client's format; here, as they're given.
@discardableResult
public func ExtAudioFileWriteAsync(
    _ inExtAudioFile: ExtAudioFileRef,
    _ inNumberFrames: UInt32,
    _ ioData: UnsafePointer<AudioBufferList>?
) -> OSStatus {
    guard let ioData else { return noErr }
    return extAudioFile(inExtAudioFile).write(inNumberFrames, ioData)
}

/// Moves to a frame of the file, for reading in a client's format.
@discardableResult
public func ExtAudioFileSeek(_ inExtAudioFile: ExtAudioFileRef, _ inFrameOffset: Int64) -> OSStatus {
    extAudioFile(inExtAudioFile).seek(to: inFrameOffset)
}

/// Where reading or writing is, in the file's frames.
@discardableResult
public func ExtAudioFileTell(_ inExtAudioFile: ExtAudioFileRef, _ outFrameOffset: UnsafeMutablePointer<Int64>) -> OSStatus {
    outFrameOffset.pointee = extAudioFile(inExtAudioFile).tell()
    return noErr
}

@discardableResult
public func ExtAudioFileGetPropertyInfo(
    _ inExtAudioFile: ExtAudioFileRef,
    _ inPropertyID: ExtAudioFilePropertyID,
    _ outSize: UnsafeMutablePointer<UInt32>?,
    _ outWritable: UnsafeMutablePointer<DarwinBoolean>?
) -> OSStatus {
    let (status, bytes, writable) = extAudioFile(inExtAudioFile).property(inPropertyID)
    guard status == noErr else { return status }
    outSize?.pointee = UInt32(bytes.count)
    outWritable?.pointee = DarwinBoolean(writable)
    return noErr
}

@discardableResult
public func ExtAudioFileGetProperty(
    _ inExtAudioFile: ExtAudioFileRef,
    _ inPropertyID: ExtAudioFilePropertyID,
    _ ioPropertyDataSize: UnsafeMutablePointer<UInt32>,
    _ outPropertyData: UnsafeMutableRawPointer
) -> OSStatus {
    let (status, bytes, _) = extAudioFile(inExtAudioFile).property(inPropertyID)
    guard status == noErr else { return status }
    guard Int(ioPropertyDataSize.pointee) >= bytes.count else { return kExtAudioFileError_InvalidPropertySize }
    bytes.withUnsafeBytes { if let base = $0.baseAddress { outPropertyData.copyMemory(from: base, byteCount: bytes.count) } }
    ioPropertyDataSize.pointee = UInt32(bytes.count)
    return noErr
}

@discardableResult
public func ExtAudioFileSetProperty(
    _ inExtAudioFile: ExtAudioFileRef,
    _ inPropertyID: ExtAudioFilePropertyID,
    _ inPropertyDataSize: UInt32,
    _ inPropertyData: UnsafeRawPointer
) -> OSStatus {
    extAudioFile(inExtAudioFile).setProperty(inPropertyID, UnsafeRawBufferPointer(start: inPropertyData, count: Int(inPropertyDataSize)))
}

/// Memory a converter reads from, kept until the next time.
private struct Scratch {

    private var pointer: UnsafeMutableRawPointer?

    private var capacity = 0

    /// At least `size` bytes.
    mutating func reserve(_ size: Int) -> UnsafeMutableRawPointer {
        if let pointer, capacity >= size { return pointer }
        pointer?.deallocate()
        capacity = max(size, 1)
        let made = UnsafeMutableRawPointer.allocate(byteCount: capacity, alignment: 16)
        pointer = made
        return made
    }

    func free() {
        pointer?.deallocate()
    }
}
