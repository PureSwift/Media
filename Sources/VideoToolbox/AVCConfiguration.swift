// H.264 as Apple's media frameworks carry it: an `avcC` configuration
// record for the parameter sets, and samples of NAL units each after its
// length in four bytes, from libavcodec's Annex B, where each follows a
// start code.

/// The NAL units of an Annex B stream, without their start codes.
func nalUnits(annexB bytes: [UInt8]) -> [ArraySlice<UInt8>] {
    var units: [ArraySlice<UInt8>] = []
    var start: Int?
    var index = 0
    while index + 2 < bytes.count {
        if bytes[index] == 0, bytes[index + 1] == 0, bytes[index + 2] == 1 {
            if let start {
                // A four-byte start code's leading zero isn't the unit's.
                var end = index
                while end > start, bytes[end - 1] == 0 { end -= 1 }
                units.append(bytes[start..<end])
            }
            index += 3
            start = index
        } else {
            index += 1
        }
    }
    if let start, start < bytes.count { units.append(bytes[start...]) }
    return units
}

/// An Annex B sample as NAL units each after its length, less the parameter
/// sets and access unit delimiters, which a description carries.
func lengthPrefixed(annexB bytes: [UInt8]) -> [UInt8] {
    var sample: [UInt8] = []
    sample.reserveCapacity(bytes.count + 16)
    for unit in nalUnits(annexB: bytes) {
        guard let header = unit.first, ![7, 8, 9].contains(header & 0x1F) else { continue }
        let length = UInt32(unit.count)
        sample += [UInt8(length >> 24), UInt8(length >> 16 & 0xFF), UInt8(length >> 8 & 0xFF), UInt8(length & 0xFF)]
        sample += unit
    }
    return sample
}

/// Whether no picture is predicted from an Annex B sample's: its slices'
/// NAL headers say they're no reference.
func isDisposable(annexB bytes: [UInt8]) -> Bool {
    let slices = nalUnits(annexB: bytes).compactMap(\.first).filter { [1, 5].contains($0 & 0x1F) }
    return !slices.isEmpty && slices.allSatisfy { $0 >> 5 & 3 == 0 }
}

/// An `avcC` for the parameter sets in Annex B, or nil without a sequence
/// parameter set. High profiles' records end with their chroma format and
/// bit depths, read from the sequence parameter set.
func avcConfiguration(annexB bytes: [UInt8]) -> [UInt8]? {
    let units = nalUnits(annexB: bytes)
    let sequences = units.filter { ($0.first ?? 0) & 0x1F == 7 }
    let pictures = units.filter { ($0.first ?? 0) & 0x1F == 8 }
    guard let first = sequences.first, first.count >= 4 else { return nil }
    let sps = Array(first)
    var record: [UInt8] = [1, sps[1], sps[2], sps[3], 0xFF, 0xE0 | UInt8(sequences.count)]
    for unit in sequences {
        record += [UInt8(unit.count >> 8), UInt8(unit.count & 0xFF)] + unit
    }
    record.append(UInt8(pictures.count))
    for unit in pictures {
        record += [UInt8(unit.count >> 8), UInt8(unit.count & 0xFF)] + unit
    }
    if [100, 110, 122, 144].contains(sps[1]) {
        var reader = BitReader(rbsp(of: sps.dropFirst(4)))
        _ = reader.unsignedExpGolomb() // seq_parameter_set_id
        let chromaFormat = reader.unsignedExpGolomb() ?? 1
        if chromaFormat == 3 { _ = reader.bit() }
        let lumaDepth = reader.unsignedExpGolomb() ?? 0
        let chromaDepth = reader.unsignedExpGolomb() ?? 0
        record += [0xFC | UInt8(chromaFormat & 3), 0xF8 | UInt8(lumaDepth & 7), 0xF8 | UInt8(chromaDepth & 7), 0]
    }
    return record
}

/// A NAL unit's payload without its emulation prevention bytes.
private func rbsp(of bytes: ArraySlice<UInt8>) -> [UInt8] {
    var payload: [UInt8] = []
    var zeros = 0
    for byte in bytes {
        if zeros >= 2, byte == 3 {
            zeros = 0
            continue
        }
        zeros = byte == 0 ? zeros + 1 : 0
        payload.append(byte)
    }
    return payload
}

/// Reads bits, most significant first.
private struct BitReader {

    let bytes: [UInt8]

    var position = 0

    init(_ bytes: [UInt8]) {
        self.bytes = bytes
    }

    mutating func bit() -> Int? {
        guard position < bytes.count * 8 else { return nil }
        defer { position += 1 }
        return Int(bytes[position / 8] >> (7 - position % 8) & 1)
    }

    /// An Exp-Golomb coded number.
    mutating func unsignedExpGolomb() -> Int? {
        var zeros = 0
        while true {
            guard let bit = bit() else { return nil }
            if bit == 1 { break }
            zeros += 1
            guard zeros < 32 else { return nil }
        }
        var value = 0
        for _ in 0..<zeros {
            guard let bit = bit() else { return nil }
            value = value << 1 | bit
        }
        return (1 << zeros) - 1 + value
    }
}
