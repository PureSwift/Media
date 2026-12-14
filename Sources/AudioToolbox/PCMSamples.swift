// Linear PCM to and from 32-bit floats, as Apple's converter scales them:
// an n-bit integer by 2^(n-1), unsigned integers about their middle, and
// floats to integers rounded half away from zero and clipped.

/// How a stream description's linear PCM is laid out.
struct PCMFormat: Equatable {

    var channels: Int

    /// Bytes each sample takes.
    var bytesPerSample: Int

    /// Bits of it that are the sample's.
    var bits: Int

    var isFloat: Bool

    var isSigned: Bool

    var isBigEndian: Bool

    /// Whether the sample's bits are at the top of its bytes, when there
    /// are fewer bits than bytes hold.
    var isAlignedHigh: Bool

    var isInterleaved: Bool

    /// The layout a description gives, if it's linear PCM Apple's takes.
    init?(_ description: AudioStreamBasicDescription) {
        guard description.mFormatID == kAudioFormatLinearPCM else { return nil }
        let flags = description.mFormatFlags
        let channels = Int(description.mChannelsPerFrame)
        let interleaved = flags & kAudioFormatFlagIsNonInterleaved == 0 || channels == 1
        let bytesPerFrame = Int(description.mBytesPerFrame)
        guard channels > 0, bytesPerFrame > 0, description.mBitsPerChannel > 0,
              description.mFramesPerPacket == 1, Int(description.mBytesPerPacket) == bytesPerFrame,
              !interleaved || bytesPerFrame % channels == 0
        else { return nil }
        let bytesPerSample = interleaved ? bytesPerFrame / channels : bytesPerFrame
        let bits = Int(description.mBitsPerChannel)
        let isFloat = flags & kAudioFormatFlagIsFloat != 0
        guard bits <= bytesPerSample * 8, [1, 2, 3, 4, 8].contains(bytesPerSample) else { return nil }
        guard !isFloat || (bits == 32 && bytesPerSample == 4) || (bits == 64 && bytesPerSample == 8) else { return nil }
        self.channels = channels
        self.bytesPerSample = bytesPerSample
        self.bits = bits
        self.isFloat = isFloat
        self.isSigned = flags & kAudioFormatFlagIsSignedInteger != 0
        self.isBigEndian = flags & kAudioFormatFlagIsBigEndian != 0
        self.isAlignedHigh = flags & kAudioFormatFlagIsAlignedHigh != 0
        self.isInterleaved = interleaved
    }

    /// The buffers a list of this layout has.
    var bufferCount: Int { isInterleaved ? 1 : channels }

    /// The bytes a frame takes in each buffer.
    var bytesPerFramePerBuffer: Int { isInterleaved ? bytesPerSample * channels : bytesPerSample }

    /// The frames each of a list's buffers hold, the fewest.
    func frames(in buffers: UnsafeMutableAudioBufferListPointer) -> Int {
        guard buffers.count >= bufferCount else { return 0 }
        return (0..<bufferCount).map { Int(buffers[$0].mDataByteSize) / bytesPerFramePerBuffer }.min() ?? 0
    }

    // MARK: Reading

    /// `frames` frames from a list's buffers, a sample of each channel in
    /// turn.
    func read(_ buffers: UnsafeMutableAudioBufferListPointer, frames: Int) -> [Float] {
        var samples = [Float](repeating: 0, count: frames * channels)
        guard frames > 0 else { return samples }
        for buffer in 0..<bufferCount {
            guard let data = buffers[buffer].mData else { continue }
            let perBuffer = isInterleaved ? channels : 1
            for frame in 0..<frames {
                for channel in 0..<perBuffer {
                    let offset = (frame * perBuffer + channel) * bytesPerSample
                    samples[frame * channels + buffer * (isInterleaved ? 0 : 1) + channel] = sample(at: data + offset)
                }
            }
        }
        return samples
    }

    /// The bytes of interleaved PCM, as from one buffer.
    func read(_ bytes: UnsafeRawPointer, frames: Int) -> [Float] {
        (0..<(frames * channels)).map { sample(at: bytes + $0 * bytesPerSample) }
    }

    private func sample(at pointer: UnsafeRawPointer) -> Float {
        if isFloat {
            if bytesPerSample == 4 {
                let raw = pointer.loadUnaligned(as: UInt32.self)
                return Float(bitPattern: isBigEndian ? raw.byteSwapped : raw)
            }
            let raw = pointer.loadUnaligned(as: UInt64.self)
            return Float(Double(bitPattern: isBigEndian ? raw.byteSwapped : raw))
        }
        // The sample's bytes, most significant first.
        var value: UInt64 = 0
        for index in 0..<bytesPerSample {
            let byte = pointer.load(fromByteOffset: isBigEndian ? index : bytesPerSample - 1 - index, as: UInt8.self)
            value = value << 8 | UInt64(byte)
        }
        let width = bytesPerSample * 8
        if isAlignedHigh { value >>= UInt64(width - bits) }
        value &= bits == 64 ? .max : (1 << UInt64(bits)) - 1
        let half = Double(UInt64(1) << UInt64(bits - 1))
        if isSigned {
            // Sign-extended from its bits.
            let shift = 64 - bits
            let signed = Int64(bitPattern: value << UInt64(shift)) >> Int64(shift)
            return Float(Double(signed) / half)
        }
        return Float((Double(value) - half) / half)
    }

    // MARK: Writing

    /// Writes frames of samples, a sample of each channel in turn, into a
    /// list's buffers from frame `start`.
    func write(_ samples: ArraySlice<Float>, to buffers: UnsafeMutableAudioBufferListPointer, at start: Int = 0) {
        let frames = samples.count / channels
        let base = samples.startIndex
        for buffer in 0..<bufferCount {
            guard let data = buffers[buffer].mData else { continue }
            let perBuffer = isInterleaved ? channels : 1
            for frame in 0..<frames {
                for channel in 0..<perBuffer {
                    let offset = ((start + frame) * perBuffer + channel) * bytesPerSample
                    store(samples[base + frame * channels + buffer * (isInterleaved ? 0 : 1) + channel], at: data + offset)
                }
            }
        }
    }

    /// Writes interleaved samples to bytes, as to one buffer.
    func write(_ samples: [Float], to bytes: UnsafeMutableRawPointer) {
        for (index, sample) in samples.enumerated() { store(sample, at: bytes + index * bytesPerSample) }
    }

    private func store(_ sample: Float, at pointer: UnsafeMutableRawPointer) {
        if isFloat {
            if bytesPerSample == 4 {
                let raw = sample.bitPattern
                pointer.storeBytes(of: isBigEndian ? raw.byteSwapped : raw, as: UInt32.self)
            } else {
                let raw = Double(sample).bitPattern
                pointer.storeBytes(of: isBigEndian ? raw.byteSwapped : raw, as: UInt64.self)
            }
            return
        }
        let half = Double(UInt64(1) << UInt64(bits - 1))
        let scaled = (Double(sample) * half).rounded(.toNearestOrAwayFromZero)
        let clipped = Swift.min(Swift.max(scaled, -half), half - 1)
        var value = UInt64(bitPattern: Int64(isSigned ? clipped : clipped + half))
        value &= bits == 64 ? .max : (1 << UInt64(bits)) - 1
        if isAlignedHigh { value <<= UInt64(bytesPerSample * 8 - bits) }
        for index in 0..<bytesPerSample {
            let byte = UInt8(truncatingIfNeeded: value >> UInt64(8 * (bytesPerSample - 1 - index)))
            pointer.storeBytes(of: byte, toByteOffset: isBigEndian ? index : bytesPerSample - 1 - index, as: UInt8.self)
        }
    }
}
