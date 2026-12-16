import AudioToolbox
import Foundation
import Testing

/// What an audio converter does, by Apple's AudioToolbox on its platforms,
/// and by this package's on Linux.
@Suite struct AudioConverterConformanceTests {

    // MARK: Formats

    private static func pcm(_ rate: Double, _ channels: UInt32, float: Bool = false, bits: UInt32 = 16, interleaved: Bool = true) -> AudioStreamBasicDescription {
        var flags: AudioFormatFlags = (float ? kAudioFormatFlagIsFloat : kAudioFormatFlagIsSignedInteger) | kAudioFormatFlagIsPacked
        if !interleaved { flags |= kAudioFormatFlagIsNonInterleaved }
        let bytes = interleaved ? bits / 8 * channels : bits / 8
        return AudioStreamBasicDescription(
            mSampleRate: rate, mFormatID: kAudioFormatLinearPCM, mFormatFlags: flags, mBytesPerPacket: bytes, mFramesPerPacket: 1,
            mBytesPerFrame: bytes, mChannelsPerFrame: channels, mBitsPerChannel: bits, mReserved: 0
        )
    }

    private static func aac(_ rate: Double = 44100, _ channels: UInt32 = 2) -> AudioStreamBasicDescription {
        var format = AudioStreamBasicDescription()
        format.mSampleRate = rate
        format.mFormatID = kAudioFormatMPEG4AAC
        format.mChannelsPerFrame = channels
        return format
    }

    private func new(_ input: AudioStreamBasicDescription, _ output: AudioStreamBasicDescription) -> (OSStatus, AudioConverterRef?) {
        var input = input, output = output
        var converter: AudioConverterRef?
        let status = AudioConverterNew(&input, &output, &converter)
        return (status, converter)
    }

    private func make(_ input: AudioStreamBasicDescription, _ output: AudioStreamBasicDescription) throws -> AudioConverterRef {
        let (status, converter) = new(input, output)
        #expect(status == noErr)
        return try #require(converter)
    }

    #if os(Linux)
    @Test func singleBufferUsesByteCounts() throws {
        let converter = try make(Self.pcm(44100, 1), Self.pcm(44100, 1, float: true, bits: 32))
        defer { AudioConverterDispose(converter) }
        var input: Int16 = 16384
        var output: Float = 0
        var size: UInt32 = 4
        let provide: AudioConverterInputDataProc = { _, bytes, data, context in
            guard bytes.pointee == 2, let context else { return kAudio_ParamError }
            data.pointee = context
            return noErr
        }
        #expect(AudioConverterFillBuffer(converter, provide, &input, &size, &output) == noErr)
        #expect(size == 4 && abs(output - 0.5) < 0.001)
        let partial: AudioConverterInputDataProc = { _, bytes, data, context in
            bytes.pointee = 1
            data.pointee = context!
            return noErr
        }
        #expect(AudioConverterFillBuffer(converter, partial, &input, &size, &output) == kAudio_ParamError)
        #expect(size == 0)
    }
    #endif

    // MARK: Input

    /// What a converter's input gives: a 1 kHz sine of 16-bit samples, up
    /// to `chunk` frames at a time, or coded packets one at a time; and
    /// what it was asked for.
    final class Source {
        let format: AudioStreamBasicDescription
        var total: Int
        let chunk: Int
        var given = 0
        var asks: [String] = []
        var failAfter: Int?
        var packets: [[UInt8]]?
        var storage: [UInt8] = []
        var descriptions: [AudioStreamPacketDescription] = []

        init(_ format: AudioStreamBasicDescription, total: Int = 0, chunk: Int = 0) {
            self.format = format
            self.total = total
            self.chunk = chunk
        }

        static func sine(_ frame: Int, rate: Double) -> Int16 {
            Int16(10000 * sin(2 * .pi * 1000 * Double(frame) / rate))
        }
    }

    private static let input: AudioConverterComplexInputDataProc = { _, ioPackets, ioData, outDescriptions, userData in
        let source = Unmanaged<Source>.fromOpaque(userData!).takeUnretainedValue()
        let asked = Int(ioPackets.pointee)
        let buffers = UnsafeMutableAudioBufferListPointer(ioData)
        if let fail = source.failAfter, source.given >= fail {
            source.asks.append("\(asked) -> fail")
            ioPackets.pointee = 0
            return -1234
        }
        if let packets = source.packets {
            guard source.given < packets.count else {
                source.asks.append("\(asked) -> 0")
                ioPackets.pointee = 0
                return noErr
            }
            source.storage = packets[source.given]
            source.given += 1
            source.descriptions = [AudioStreamPacketDescription(mStartOffset: 0, mVariableFramesInPacket: 0, mDataByteSize: UInt32(source.storage.count))]
            source.storage.withUnsafeMutableBytes {
                buffers[0].mData = $0.baseAddress
                buffers[0].mDataByteSize = UInt32($0.count)
            }
            source.descriptions.withUnsafeMutableBufferPointer { outDescriptions?.pointee = $0.baseAddress }
            source.asks.append("\(asked) -> 1")
            ioPackets.pointee = 1
            return noErr
        }
        let count = min(asked, source.chunk, source.total - source.given)
        source.asks.append("\(asked) -> \(count)")
        let channels = Int(source.format.mChannelsPerFrame)
        var samples: [Int16] = []
        for frame in 0..<count {
            samples += [Int16](repeating: Source.sine(source.given + frame, rate: source.format.mSampleRate), count: channels)
        }
        source.given += count
        source.storage = samples.withUnsafeBytes { Array($0) }
        source.storage.withUnsafeMutableBytes {
            buffers[0].mData = count == 0 ? nil : $0.baseAddress
            buffers[0].mDataByteSize = UInt32($0.count)
        }
        ioPackets.pointee = UInt32(count)
        return noErr
    }

    /// Fills a buffer of `bytes` bytes with up to `packets` packets: the
    /// result, the packets, their bytes and descriptions.
    private func fill(
        _ converter: AudioConverterRef, _ source: Source, channels: UInt32, packets: UInt32, bytes: Int, descriptions: Bool = false
    ) -> (status: OSStatus, count: Int, bytes: [UInt8], descriptions: [AudioStreamPacketDescription]) {
        var buffer = [UInt8](repeating: 0, count: bytes)
        var count = packets
        var described = [AudioStreamPacketDescription](repeating: AudioStreamPacketDescription(), count: Int(packets))
        let status = buffer.withUnsafeMutableBytes { raw in
            var list = AudioBufferList(mNumberBuffers: 1, mBuffers: AudioBuffer(mNumberChannels: channels, mDataByteSize: UInt32(bytes), mData: raw.baseAddress))
            return described.withUnsafeMutableBufferPointer {
                AudioConverterFillComplexBuffer(converter, Self.input, Unmanaged.passUnretained(source).toOpaque(), &count, &list,
                                                descriptions ? $0.baseAddress : nil)
            }
        }
        return (status, Int(count), buffer, Array(described.prefix(Int(count))))
    }

    private func property<Value>(_ converter: AudioConverterRef, _ id: AudioConverterPropertyID, _ initial: Value) -> (OSStatus, Value) {
        var value = initial
        var size = UInt32(MemoryLayout<Value>.size)
        let status = AudioConverterGetProperty(converter, id, &size, &value)
        return (status, value)
    }

    private func info(_ converter: AudioConverterRef, _ id: AudioConverterPropertyID) -> (OSStatus, UInt32, Bool) {
        var size: UInt32 = 0
        var writable: DarwinBoolean = false
        let status = AudioConverterGetPropertyInfo(converter, id, &size, &writable)
        return (status, size, writable.boolValue)
    }

    private func convert<In, Out>(_ converter: AudioConverterRef, _ input: [In], to count: Int, _ zero: Out) -> (OSStatus, [Out]) {
        var input = input
        var output = [Out](repeating: zero, count: count)
        var size = UInt32(count * MemoryLayout<Out>.size)
        let status = AudioConverterConvertBuffer(converter, UInt32(input.count * MemoryLayout<In>.size), &input, &size, &output)
        return (status, output)
    }

    // MARK: Making

    @Test func itMakesTheConvertersApplesDoes() {
        var badFrame = Self.pcm(44100, 2)
        badFrame.mBytesPerFrame = 3
        var noChannels = Self.pcm(44100, 2)
        noChannels.mChannelsPerFrame = 0
        var mp3 = Self.aac()
        mp3.mFormatID = kAudioFormatMPEGLayer3
        var bigEndian = Self.pcm(44100, 2)
        bigEndian.mFormatFlags |= kAudioFormatFlagIsBigEndian
        var unsigned = Self.pcm(44100, 1, bits: 8)
        unsigned.mFormatFlags = kAudioFormatFlagIsPacked
        let cases: [(AudioStreamBasicDescription, AudioStreamBasicDescription, OSStatus)] = [
            (Self.pcm(44100, 2), Self.pcm(44100, 2, float: true, bits: 32), noErr),
            (Self.pcm(44100, 2), Self.pcm(44100, 2, float: true, bits: 32, interleaved: false), noErr),
            (Self.pcm(44100, 2), Self.pcm(48000, 2), noErr),
            (Self.pcm(44100, 1), Self.pcm(44100, 2), noErr),
            (Self.pcm(44100, 6), Self.pcm(44100, 2), noErr),
            (badFrame, Self.pcm(44100, 2), kAudio_ParamError),
            (noChannels, Self.pcm(44100, 2), kAudio_ParamError),
            (Self.pcm(44100, 2), Self.aac(), noErr),
            (Self.aac(), Self.pcm(44100, 2), noErr),
            (Self.aac(), Self.pcm(48000, 2, float: true, bits: 32), noErr),
            (Self.aac(), Self.aac(), OSStatus(kAudioConverterErr_FormatNotSupported)),
            (Self.pcm(44100, 2), mp3, OSStatus(kAudioConverterErr_FormatNotSupported)),
            (mp3, Self.pcm(44100, 2), noErr),
            (bigEndian, Self.pcm(44100, 2), noErr),
            (Self.pcm(44100, 2, bits: 24), Self.pcm(44100, 2), noErr),
            (unsigned, Self.pcm(44100, 1), noErr),
        ]
        for (index, (input, output, expected)) in cases.enumerated() {
            let (status, converter) = new(input, output)
            #expect(status == expected, "case \(index)")
            #expect((converter != nil) == (expected == noErr), "case \(index)")
            if let converter { _ = AudioConverterDispose(converter) }
        }
    }

    // MARK: Samples

    @Test func itScalesRoundsAndClipsSamplesAsApplesDoes() throws {
        let toFloat = try make(Self.pcm(44100, 2), Self.pcm(44100, 2, float: true, bits: 32))
        defer { _ = AudioConverterDispose(toFloat) }
        let (status, floats) = convert(toFloat, [0, 16384, -16384, 32767, -32768, 1] as [Int16], to: 6, Float(9))
        #expect(status == noErr)
        #expect(floats == [0, 0.5, -0.5, 32767.0 / 32768, -1, 1.0 / 32768])

        let toInteger = try make(Self.pcm(44100, 1, float: true, bits: 32), Self.pcm(44100, 1))
        defer { _ = AudioConverterDispose(toInteger) }
        let rounded = convert(toInteger, [1.5, -1.5, 0.5, -0.5, 1.0, -1.0, 1.5 / 32768, 2.5 / 32768, -1.5 / 32768, 0.49 / 32768, 32766.6 / 32768] as [Float],
                              to: 11, Int16(0)).1
        #expect(rounded == [32767, -32768, 16384, -16384, 32767, -32768, 2, 3, -2, 0, 32767])

        let from24 = try make(Self.pcm(44100, 1, bits: 24), Self.pcm(44100, 1, float: true, bits: 32))
        defer { _ = AudioConverterDispose(from24) }
        #expect(convert(from24, [0, 0, 0x40, 0xFF, 0xFF, 0xFF, 0, 0, 0x80] as [UInt8], to: 3, Float(0)).1 == [0.5, -1.0 / 8_388_608, -1])

        var unsigned = Self.pcm(44100, 1, bits: 8)
        unsigned.mFormatFlags = kAudioFormatFlagIsPacked
        let from8 = try make(unsigned, Self.pcm(44100, 1, float: true, bits: 32))
        defer { _ = AudioConverterDispose(from8) }
        #expect(convert(from8, [0, 128, 255] as [UInt8], to: 3, Float(0)).1 == [-1, 0, 127.0 / 128])

        var bigEndian = Self.pcm(44100, 1)
        bigEndian.mFormatFlags |= kAudioFormatFlagIsBigEndian
        let swapped = try make(bigEndian, Self.pcm(44100, 1))
        defer { _ = AudioConverterDispose(swapped) }
        #expect(convert(swapped, [0x12, 0x34] as [UInt8], to: 2, UInt8(0)).1 == [0x34, 0x12])

        let from32 = try make(Self.pcm(44100, 1, bits: 32), Self.pcm(44100, 1, float: true, bits: 32))
        defer { _ = AudioConverterDispose(from32) }
        let wide: [Int32] = [Int32.max, Int32.min, 1 << 30]
        let fromWide = convert(from32, wide, to: 3, Float(0))
        #expect(fromWide.0 == noErr)
        #expect(fromWide.1 == [1, -1, 0.5])

        let from64 = try make(Self.pcm(44100, 1, float: true, bits: 64), Self.pcm(44100, 1))
        defer { _ = AudioConverterDispose(from64) }
        #expect(convert(from64, [0.5, -0.25] as [Double], to: 2, Int16(0)).1 == [16384, -8192])
    }

    @Test func itConvertsBuffersOfTheSameRateOnly() throws {
        let converter = try make(Self.pcm(44100, 2), Self.pcm(44100, 2, float: true, bits: 32))
        defer { _ = AudioConverterDispose(converter) }
        var input: [Int16] = [1, 2, 3, 4, 5, 6]
        var output = [Float](repeating: 0, count: 6)
        var size: UInt32 = 8
        #expect(AudioConverterConvertBuffer(converter, 12, &input, &size, &output) == OSStatus(kAudioConverterErr_InvalidInputSize))
        // Part of a frame is left.
        size = 24
        #expect(AudioConverterConvertBuffer(converter, 6, &input, &size, &output) == noErr)
        #expect(size == 8)

        let resampling = try make(Self.pcm(44100, 2), Self.pcm(48000, 2))
        defer { _ = AudioConverterDispose(resampling) }
        size = 24
        #expect(AudioConverterConvertBuffer(resampling, 12, &input, &size, &output) == kAudio_ParamError)
        let planar = try make(Self.pcm(44100, 2), Self.pcm(44100, 2, float: true, bits: 32, interleaved: false))
        defer { _ = AudioConverterDispose(planar) }
        size = 24
        #expect(AudioConverterConvertBuffer(planar, 4, &input, &size, &output) == kAudio_ParamError)
    }

    @Test func itConvertsListsOfBuffersToPlanes() throws {
        let converter = try make(Self.pcm(44100, 2), Self.pcm(44100, 2, float: true, bits: 32, interleaved: false))
        defer { _ = AudioConverterDispose(converter) }
        var input: [Int16] = [16384, -16384, 8192, -8192]
        var left = [Float](repeating: 0, count: 2), right = [Float](repeating: 0, count: 2)
        let inputs = AudioBufferList.allocate(maximumBuffers: 1)
        let outputs = AudioBufferList.allocate(maximumBuffers: 2)
        defer {
            free(inputs.unsafeMutablePointer)
            free(outputs.unsafeMutablePointer)
        }
        let status = input.withUnsafeMutableBytes { inputBytes in
            left.withUnsafeMutableBytes { leftBytes in
                right.withUnsafeMutableBytes { rightBytes in
                    inputs[0] = AudioBuffer(mNumberChannels: 2, mDataByteSize: 8, mData: inputBytes.baseAddress)
                    outputs[0] = AudioBuffer(mNumberChannels: 1, mDataByteSize: 8, mData: leftBytes.baseAddress)
                    outputs[1] = AudioBuffer(mNumberChannels: 1, mDataByteSize: 8, mData: rightBytes.baseAddress)
                    return AudioConverterConvertComplexBuffer(converter, 2, inputs.unsafePointer, outputs.unsafeMutablePointer)
                }
            }
        }
        #expect(status == noErr)
        #expect(left == [0.5, 0.25])
        #expect(right == [-0.5, -0.25])
        #expect(outputs[0].mDataByteSize == 8)
    }

    // MARK: Channels

    @Test func itMapsChannelsWithoutMixingThem() throws {
        func map(_ converter: AudioConverterRef, _ count: Int) -> [Int32] {
            var map = [Int32](repeating: 99, count: count)
            var size = UInt32(4 * count)
            #expect(AudioConverterGetProperty(converter, kAudioConverterChannelMap, &size, &map) == noErr)
            return Array(map.prefix(Int(size) / 4))
        }
        let upmix = try make(Self.pcm(44100, 1), Self.pcm(44100, 2))
        defer { _ = AudioConverterDispose(upmix) }
        #expect(convert(upmix, [1000, -2000] as [Int16], to: 4, Int16(0)).1 == [1000, 1000, -2000, -2000])
        #expect(map(upmix, 2) == [0, 0])
        let downmix = try make(Self.pcm(44100, 2), Self.pcm(44100, 1))
        defer { _ = AudioConverterDispose(downmix) }
        #expect(convert(downmix, [1000, 3000, -2000, 0] as [Int16], to: 2, Int16(0)).1 == [1000, -2000])
        let wide = try make(Self.pcm(44100, 2), Self.pcm(44100, 6))
        defer { _ = AudioConverterDispose(wide) }
        #expect(convert(wide, [1000, 3000] as [Int16], to: 6, Int16(7)).1 == [1000, 3000, 0, 0, 0, 0])
        #expect(map(wide, 6) == [0, 1, -1, -1, -1, -1])
        #expect(info(wide, kAudioConverterChannelMap) == (noErr, 24, true))

        let narrow = try make(Self.pcm(44100, 6), Self.pcm(44100, 2))
        defer { _ = AudioConverterDispose(narrow) }
        let six: [Int16] = [1, 2, 3, 4, 5, 6]
        #expect(convert(narrow, six, to: 2, Int16(0)).1 == [1, 2])
        #expect(map(narrow, 2) == [0, 1])
        var swapped: [Int32] = [1, 0]
        #expect(AudioConverterSetProperty(narrow, kAudioConverterChannelMap, 8, &swapped) == noErr)
        #expect(convert(narrow, six, to: 2, Int16(0)).1 == [2, 1])
        var silent: [Int32] = [-1, 2]
        #expect(AudioConverterSetProperty(narrow, kAudioConverterChannelMap, 8, &silent) == noErr)
        #expect(convert(narrow, six, to: 2, Int16(0)).1 == [0, 3])
        var missing: [Int32] = [9, 0]
        #expect(AudioConverterSetProperty(narrow, kAudioConverterChannelMap, 8, &missing) == kAudio_ParamError)
    }

    // MARK: Filling

    @Test func itAsksItsInputForWhatItNeeds() throws {
        let output = Self.pcm(44100, 2, float: true, bits: 32)
        let converter = try make(Self.pcm(44100, 2), output)
        defer { _ = AudioConverterDispose(converter) }
        let source = Source(Self.pcm(44100, 2), total: 1000, chunk: 300)
        let first = fill(converter, source, channels: 2, packets: 512, bytes: 512 * 8)
        #expect(first.status == noErr)
        #expect(first.count == 512)
        #expect(source.asks == ["512 -> 300", "212 -> 212"])
        source.asks = []
        let second = fill(converter, source, channels: 2, packets: 512, bytes: 512 * 8)
        #expect(second.count == 488)
        #expect(source.asks == ["512 -> 300", "212 -> 188", "24 -> 0"])
        source.asks = []
        // The input has ended, and is asked again.
        #expect(fill(converter, source, channels: 2, packets: 512, bytes: 512 * 8).count == 0)
        #expect(source.asks == ["512 -> 0"])
        // The samples, converted.
        let floats = first.bytes.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
        #expect(floats[200] == Float(Source.sine(100, rate: 44100)) / 32768)

        #expect(AudioConverterReset(converter) == noErr)
        source.total = 2000
        source.asks = []
        #expect(fill(converter, source, channels: 2, packets: 512, bytes: 512 * 8).count == 512)
        #expect(source.asks == ["512 -> 300", "212 -> 212"])
        // No more than the buffer holds.
        source.asks = []
        #expect(fill(converter, source, channels: 2, packets: 512, bytes: 100 * 8).count == 100)
        #expect(source.asks == ["100 -> 100"])
    }

    @Test func itGivesWhatItConvertedWhenItsInputFails() throws {
        let converter = try make(Self.pcm(44100, 2), Self.pcm(44100, 2, float: true, bits: 32))
        defer { _ = AudioConverterDispose(converter) }
        let source = Source(Self.pcm(44100, 2), total: 10000, chunk: 100)
        source.failAfter = 250
        let failed = fill(converter, source, channels: 2, packets: 512, bytes: 512 * 8)
        #expect(failed.status == -1234)
        #expect(failed.count == 300)
        #expect(source.asks == ["512 -> 100", "412 -> 100", "312 -> 100", "212 -> fail"])
        source.failAfter = nil
        #expect(fill(converter, source, channels: 2, packets: 512, bytes: 512 * 8).count == 512)
    }

    @Test func itChangesRateInLineWithItsInput() throws {
        let converter = try make(Self.pcm(44100, 1), Self.pcm(48000, 1))
        defer { _ = AudioConverterDispose(converter) }
        #expect(property(converter, kAudioConverterPrimeMethod, UInt32(9)) == (noErr, kConverterPrimeMethod_Normal))
        #expect(property(converter, kAudioConverterSampleRateConverterQuality, UInt32(9)) == (noErr, UInt32(kAudioConverterQuality_Medium)))
        #expect(property(converter, kAudioConverterSampleRateConverterComplexity, UInt32(9)) == (noErr, UInt32(kAudioConverterSampleRateConverterComplexity_Normal)))
        let source = Source(Self.pcm(44100, 1), total: 44100, chunk: 4096)
        var samples: [Int16] = []
        for _ in 0..<30 {
            let filled = fill(converter, source, channels: 1, packets: 4096, bytes: 8192)
            #expect(filled.status == noErr)
            samples += filled.bytes.withUnsafeBytes { Array($0.bindMemory(to: Int16.self).prefix(filled.count)) }
            if filled.count == 0 { break }
        }
        // A second at either rate.
        #expect(samples.count == 48000)
        for frame in [1000, 1001, 1002, 1003, 20000, 20001, 47000] {
            #expect(abs(Int(samples[frame]) - Int(Source.sine(frame, rate: 48000))) <= 30, "frame \(frame): \(samples[frame])")
        }
    }

    // MARK: AAC

    /// 4410 frames of a stereo sine, encoded, a packet at a time.
    private func encoded() throws -> (packets: [[UInt8]], cookie: [UInt8]) {
        let converter = try make(Self.pcm(44100, 2), Self.aac())
        defer { _ = AudioConverterDispose(converter) }
        var (status, size, _) = info(converter, kAudioConverterCompressionMagicCookie)
        #expect(status == noErr)
        var cookie = [UInt8](repeating: 0, count: Int(size))
        #expect(AudioConverterGetProperty(converter, kAudioConverterCompressionMagicCookie, &size, &cookie) == noErr)
        let source = Source(Self.pcm(44100, 2), total: 4410, chunk: 4096)
        var packets: [[UInt8]] = []
        for _ in 0..<12 {
            let filled = fill(converter, source, channels: 2, packets: 1, bytes: 1536, descriptions: true)
            #expect(filled.status == noErr)
            guard filled.count == 1 else { break }
            #expect(filled.descriptions[0].mStartOffset == 0)
            #expect(filled.descriptions[0].mVariableFramesInPacket == 0)
            packets.append(Array(filled.bytes.prefix(Int(filled.descriptions[0].mDataByteSize))))
        }
        // The input has ended, and isn't asked again.
        source.asks = []
        #expect(fill(converter, source, channels: 2, packets: 1, bytes: 1536, descriptions: true).count == 0)
        #expect(source.asks.isEmpty)
        return (packets, cookie)
    }

    @Test func itEncodesAACPrimedAsApplesIs() throws {
        let converter = try make(Self.pcm(44100, 2), Self.aac())
        defer { _ = AudioConverterDispose(converter) }
        let output = property(converter, kAudioConverterCurrentOutputStreamDescription, AudioStreamBasicDescription()).1
        #expect(output.mFramesPerPacket == 1024)
        #expect(output.mBytesPerPacket == 0)
        #expect(output.mFormatFlags == 0)
        #expect(property(converter, kAudioConverterPropertyMaximumOutputPacketSize, UInt32(0)) == (noErr, 1536))
        #expect(property(converter, kAudioConverterEncodeBitRate, UInt32(0)) == (noErr, 128000))
        let prime = property(converter, kAudioConverterPrimeInfo, AudioConverterPrimeInfo()).1
        #expect(prime.leadingFrames == 2112)
        #expect(prime.trailingFrames == 0)

        let (packets, cookie) = try encoded()
        // 2112 frames of priming and 4410 of sound, in packets of 1024.
        #expect(packets.count == 7)
        #expect(packets.allSatisfy { !$0.isEmpty && $0.count <= 1536 })
        // An elementary stream descriptor, around AAC LC at 44.1 kHz in
        // stereo, 128 kbit/s.
        #expect(cookie.count == 39)
        #expect(Array(cookie.prefix(8)) == [0x03, 0x80, 0x80, 0x80, 0x22, 0, 0, 0])
        #expect(Array(cookie[8..<15]) == [0x04, 0x80, 0x80, 0x80, 0x14, 0x40, 0x14])
        #expect(Array(cookie[18..<26]) == [0x00, 0x01, 0xF4, 0x00, 0x00, 0x01, 0xF4, 0x00])
        #expect(Array(cookie[26..<33]) == [0x05, 0x80, 0x80, 0x80, 0x02, 0x12, 0x10])
        #expect(Array(cookie[33...]) == [0x06, 0x80, 0x80, 0x80, 0x01, 0x02])

        // Several packets at once, one after another.
        let several = try make(Self.pcm(44100, 2), Self.aac())
        defer { _ = AudioConverterDispose(several) }
        let filled = fill(several, Source(Self.pcm(44100, 2), total: 4410, chunk: 4096), channels: 2, packets: 4, bytes: 4 * 1536, descriptions: true)
        #expect(filled.count == 4)
        var offset: Int64 = 0
        for description in filled.descriptions {
            #expect(description.mStartOffset == offset)
            offset += Int64(description.mDataByteSize)
        }
        // None fits in too small a buffer.
        #expect(fill(several, Source(Self.pcm(44100, 2), total: 4410, chunk: 4096), channels: 2, packets: 2, bytes: 10, descriptions: true).count == 0)
    }

    @Test func itsEncoderStartsAtApplesBitRates() throws {
        for (rate, channels, bitRate, packetSize) in [(44100.0, 1 as UInt32, 64000 as UInt32, 768 as UInt32), (48000, 2, 128000, 1536),
                                                       (22050, 2, 64000, 1536), (48000, 6, 320000, 4608), (8000, 1, 16000, 768)] {
            let converter = try make(Self.pcm(rate, channels), Self.aac(rate, channels))
            defer { _ = AudioConverterDispose(converter) }
            #expect(property(converter, kAudioConverterEncodeBitRate, UInt32(0)).1 == bitRate, "\(rate) \(channels)")
            #expect(property(converter, kAudioConverterPropertyMaximumOutputPacketSize, UInt32(0)).1 == packetSize, "\(rate) \(channels)")
        }
        let converter = try make(Self.pcm(44100, 2), Self.aac())
        defer { _ = AudioConverterDispose(converter) }
        var rate: UInt32 = 64000
        #expect(AudioConverterSetProperty(converter, kAudioConverterEncodeBitRate, 4, &rate) == noErr)
        #expect(property(converter, kAudioConverterEncodeBitRate, UInt32(0)).1 == 64000)
        rate = 1000
        #expect(AudioConverterSetProperty(converter, kAudioConverterEncodeBitRate, 4, &rate) == OSStatus(kAudioCodecUnsupportedFormatError))
        var wide: UInt64 = 64000
        #expect(AudioConverterSetProperty(converter, kAudioConverterEncodeBitRate, 8, &wide) == OSStatus(kAudioConverterErr_BadPropertySizeError))
        var small: UInt16 = 0
        var size: UInt32 = 2
        #expect(AudioConverterGetProperty(converter, kAudioConverterEncodeBitRate, &size, &small) == OSStatus(kAudioConverterErr_BadPropertySizeError))
    }

    @Test func itDecodesAACWithItsPriming() throws {
        let (packets, cookie) = try encoded()
        for cookie in [cookie, nil] {
            let converter = try make(Self.aac(), Self.pcm(44100, 2))
            defer { _ = AudioConverterDispose(converter) }
            if let cookie {
                #expect(AudioConverterSetProperty(converter, kAudioConverterDecompressionMagicCookie, UInt32(cookie.count), cookie) == noErr)
            }
            let source = Source(Self.aac())
            source.packets = packets
            var samples: [Int16] = []
            for _ in 0..<20 {
                let filled = fill(converter, source, channels: 2, packets: 1024, bytes: 4096)
                #expect(filled.status == noErr)
                samples += filled.bytes.withUnsafeBytes { Array($0.bindMemory(to: Int16.self).prefix(filled.count * 2)) }
                if filled.count == 0 { break }
            }
            #expect(source.asks.prefix(2) == ["1 -> 1", "1 -> 1"])
            // A packet's 1024 frames each, priming and all.
            #expect(samples.count == 7168 * 2)
            for frame in [3000, 3001, 4000] {
                let expected = Int(Source.sine(frame - 2112, rate: 44100))
                #expect(abs(Int(samples[frame * 2]) - expected) < 800, "frame \(frame): \(samples[frame * 2]), not \(expected)")
            }
        }
        let converter = try make(Self.aac(), Self.pcm(44100, 2))
        defer { _ = AudioConverterDispose(converter) }
        let configuration: [UInt8] = [0x12, 0x10]
        #expect(AudioConverterSetProperty(converter, kAudioConverterDecompressionMagicCookie, 2, configuration) == OSStatus(kAudioCodecUnsupportedFormatError))
        #expect(property(converter, kAudioConverterEncodeBitRate, UInt32(9)) == (noErr, 0))
        var rate: UInt32 = 64000
        #expect(AudioConverterSetProperty(converter, kAudioConverterEncodeBitRate, 4, &rate) == OSStatus(kAudioConverterErr_PropertyNotSupported))
        #expect(property(converter, kAudioConverterPropertyMaximumInputPacketSize, UInt32(0)) == (noErr, 2048))
        #expect(property(converter, kAudioConverterCurrentInputStreamDescription, AudioStreamBasicDescription()).1.mFramesPerPacket == 1024)
    }

    // MARK: Properties

    @Test func itsPropertiesAreApples() throws {
        let pcm = try make(Self.pcm(44100, 2), Self.pcm(44100, 2, float: true, bits: 32))
        defer { _ = AudioConverterDispose(pcm) }
        #expect(property(pcm, kAudioConverterPropertyMinimumInputBufferSize, UInt32(0)) == (noErr, 4))
        #expect(property(pcm, kAudioConverterPropertyMinimumOutputBufferSize, UInt32(0)) == (noErr, 8))
        #expect(property(pcm, kAudioConverterPropertyMaximumInputPacketSize, UInt32(0)) == (noErr, 4))
        #expect(property(pcm, kAudioConverterPropertyMaximumOutputPacketSize, UInt32(0)) == (noErr, 8))
        #expect(property(pcm, kAudioConverterEncodeBitRate, UInt32(0)).0 == OSStatus(kAudioConverterErr_PropertyNotSupported))
        #expect(property(pcm, kAudioConverterPrimeMethod, UInt32(0)).0 == OSStatus(kAudioConverterErr_PropertyNotSupported))
        #expect(info(pcm, kAudioConverterCompressionMagicCookie).0 == OSStatus(kAudioConverterErr_PropertyNotSupported))
        #expect(info(pcm, kAudioConverterDecompressionMagicCookie).0 == OSStatus(kAudioConverterErr_PropertyNotSupported))
        #expect(info(pcm, kAudioConverterPrimeInfo) == (noErr, 0, false))
        #expect(info(pcm, kAudioConverterCurrentInputStreamDescription) == (noErr, 40, false))
        #expect(property(pcm, 0x626F_6775, UInt32(0)).0 == OSStatus(kAudioConverterErr_PropertyNotSupported))

        let resampling = try make(Self.pcm(44100, 2), Self.pcm(48000, 2))
        defer { _ = AudioConverterDispose(resampling) }
        #expect(property(resampling, kAudioConverterPropertyMinimumOutputBufferSize, UInt32(0)) == (noErr, 4))
        #expect(info(resampling, kAudioConverterPrimeInfo) == (noErr, 8, false))

        let encoder = try make(Self.pcm(44100, 2), Self.aac())
        defer { _ = AudioConverterDispose(encoder) }
        #expect(property(encoder, kAudioConverterPropertyMinimumInputBufferSize, UInt32(9)) == (noErr, 0))
        #expect(property(encoder, kAudioConverterPropertyMinimumOutputBufferSize, UInt32(0)).0 == OSStatus(kAudioConverterErr_PropertyNotSupported))
        #expect(info(encoder, kAudioConverterCompressionMagicCookie) == (noErr, 39, true))
        #expect(info(encoder, kAudioConverterPrimeInfo) == (noErr, 8, false))

        let decoder = try make(Self.aac(), Self.pcm(44100, 2))
        defer { _ = AudioConverterDispose(decoder) }
        #expect(property(decoder, kAudioConverterPropertyMinimumInputBufferSize, UInt32(9)) == (noErr, 0))
        #expect(property(decoder, kAudioConverterPropertyMinimumOutputBufferSize, UInt32(0)).0 == OSStatus(kAudioConverterErr_PropertyNotSupported))
        #expect(info(decoder, kAudioConverterPrimeInfo) == (noErr, 8, true))
        #expect(info(decoder, kAudioConverterDecompressionMagicCookie).0 == OSStatus(kAudioConverterErr_PropertyNotSupported))
    }

    /// Without priming, it gives what's asked as its input comes, late by
    /// its filter's delay, which its end makes up for.
    @Test func itStartsAtOnceWithoutPriming() throws {
        let converter = try make(Self.pcm(22050, 1, float: true, bits: 32), Self.pcm(44100, 1, float: true, bits: 32))
        defer { AudioConverterDispose(converter) }
        var method = kConverterPrimeMethod_None
        #expect(AudioConverterSetProperty(converter, kAudioConverterPrimeMethod, 4, &method) == noErr)
        final class Click {
            var asks: [UInt32] = []
            var given = 0
            let samples = UnsafeMutablePointer<Float>.allocate(capacity: 1000)
            deinit { samples.deallocate() }
        }
        let click = Click()
        click.samples.initialize(repeating: 0, count: 1000)
        click.samples[200] = 1
        var output: [Float] = []
        var storage = [Float](repeating: 0, count: 4096)
        for frames: UInt32 in [64, 100, 256, 4096] {
            var count = frames
            let status = storage.withUnsafeMutableBytes { bytes in
                var list = AudioBufferList(mNumberBuffers: 1, mBuffers: AudioBuffer(mNumberChannels: 1, mDataByteSize: frames * 4, mData: bytes.baseAddress))
                return AudioConverterFillComplexBuffer(converter, { _, packets, data, _, userData in
                    let click = Unmanaged<Click>.fromOpaque(userData!).takeUnretainedValue()
                    click.asks.append(packets.pointee)
                    let count = min(Int(packets.pointee), 1000 - click.given)
                    data.pointee.mBuffers.mData = UnsafeMutableRawPointer(click.samples + click.given)
                    data.pointee.mBuffers.mDataByteSize = UInt32(count * 4)
                    packets.pointee = UInt32(count)
                    click.given += count
                    return noErr
                }, Unmanaged.passUnretained(click).toOpaque(), &count, &list, nil)
            }
            #expect(status == noErr)
            if frames < 4096 { #expect(count == frames) }
            output += storage.prefix(Int(count))
        }
        #expect(click.asks.prefix(3) == [32, 50, 128])
        // The input's 1000 frames, and the filter's 16 either side.
        #expect(output.count == 2064)
        let peak = output.indices.max { abs(output[$0]) < abs(output[$1]) }
        #expect(peak == (200 + 16) * 2)
    }
}
