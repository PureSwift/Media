// AAC's magic cookie as Apple's converters give and take it: an MPEG-4
// elementary stream descriptor, the body of an `esds` box, around the
// AudioSpecificConfig that libavcodec takes.

/// The rates an AudioSpecificConfig names by index.
private let sampleRates: [Double] = [96000, 88200, 64000, 48000, 44100, 32000, 24000, 22050, 16000, 12000, 11025, 8000, 7350]

/// An AudioSpecificConfig for AAC of this object type, rate and channels.
func audioSpecificConfig(objectType: Int, sampleRate: Double, channels: Int) -> [UInt8] {
    var bits = BitWriter()
    bits.write(objectType, 5)
    if let index = sampleRates.firstIndex(of: sampleRate) {
        bits.write(index, 4)
    } else {
        bits.write(15, 4)
        bits.write(Int(sampleRate.rounded()), 24)
    }
    bits.write(channels == 8 ? 7 : (1...6).contains(channels) ? channels : 0, 4)
    bits.write(0, 3)
    return bits.bytes
}

/// The descriptor around an AudioSpecificConfig, as Apple's AAC encoder
/// gives its cookie.
func elementaryStreamDescriptor(audioSpecificConfig: [UInt8], averageBitRate: UInt32, maximumBitRate: UInt32, bufferSize: UInt32 = 6144) -> [UInt8] {
    func descriptor(_ tag: UInt8, _ body: [UInt8]) -> [UInt8] {
        let length = UInt32(body.count)
        return [tag, 0x80 | UInt8(length >> 21 & 0x7F), 0x80 | UInt8(length >> 14 & 0x7F), 0x80 | UInt8(length >> 7 & 0x7F), UInt8(length & 0x7F)] + body
    }
    func bigEndian(_ value: UInt32, _ count: Int) -> [UInt8] {
        (0..<count).map { UInt8(truncatingIfNeeded: value >> UInt32(8 * (count - 1 - $0))) }
    }
    let specific = descriptor(0x05, audioSpecificConfig)
    // MPEG-4 audio, an audio stream.
    let configuration = descriptor(0x04, [0x40, 0x14] + bigEndian(bufferSize, 3) + bigEndian(maximumBitRate, 4) + bigEndian(averageBitRate, 4) + specific)
    let synchronization = descriptor(0x06, [0x02])
    return descriptor(0x03, [0, 0, 0] + configuration + synchronization)
}

/// Bits, most significant first.
private struct BitWriter {

    private(set) var bytes: [UInt8] = []

    private var used = 8

    mutating func write(_ value: Int, _ count: Int) {
        for bit in stride(from: count - 1, through: 0, by: -1) {
            if used == 8 {
                bytes.append(0)
                used = 0
            }
            if value >> bit & 1 == 1 { bytes[bytes.count - 1] |= 0x80 >> UInt8(used) }
            used += 1
        }
    }
}
