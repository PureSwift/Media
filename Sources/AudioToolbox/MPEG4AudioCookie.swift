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

/// The AudioSpecificConfig in a descriptor, or in an `esds` box's body or
/// the whole box; nil if there's none.
func audioSpecificConfig(inCookie cookie: [UInt8]) -> [UInt8]? {
    var reader = DescriptorReader(bytes: cookie[...])
    // A whole box: its size, type, version and flags first.
    if cookie.count > 12, Array(cookie[4..<8]) == Array("esds".utf8) {
        reader = DescriptorReader(bytes: cookie[12...])
    } else if cookie.first == 0, cookie.count > 4 {
        // A box's body, with its version and flags.
        reader = DescriptorReader(bytes: cookie[4...])
    }
    guard let stream = reader.descriptor(), stream.tag == 0x03, stream.body.count >= 3 else { return nil }
    var body = stream.body.dropFirst(3)
    let flags = stream.body[stream.body.startIndex + 2]
    if flags & 0x80 != 0 { body = body.dropFirst(2) }
    if flags & 0x40 != 0, let length = body.first { body = body.dropFirst(1 + Int(length)) }
    if flags & 0x20 != 0 { body = body.dropFirst(2) }
    var inner = DescriptorReader(bytes: body)
    while let configuration = inner.descriptor() {
        guard configuration.tag == 0x04, configuration.body.count >= 13 else { continue }
        var specific = DescriptorReader(bytes: configuration.body.dropFirst(13))
        while let info = specific.descriptor() {
            guard info.tag == 0x05 else { continue }
            return info.body.isEmpty ? nil : Array(info.body)
        }
    }
    return nil
}

/// MPEG-4 descriptors, one after another: a tag, a length of seven bits
/// a byte, and as many bytes.
private struct DescriptorReader {

    var bytes: ArraySlice<UInt8>

    mutating func descriptor() -> (tag: UInt8, body: ArraySlice<UInt8>)? {
        guard let tag = bytes.first else { return nil }
        bytes = bytes.dropFirst()
        var length = 0
        for _ in 0..<4 {
            guard let byte = bytes.first else { return nil }
            bytes = bytes.dropFirst()
            length = length << 7 | Int(byte & 0x7F)
            if byte & 0x80 == 0 { break }
        }
        guard bytes.count >= length else { return nil }
        let body = bytes.prefix(length)
        bytes = bytes.dropFirst(length)
        return (tag, body)
    }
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
