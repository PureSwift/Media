import struct Foundation.Data
import MediaCore

// The big-endian fields atoms are made of. Every read checks its bounds, and
// one past an atom's end says which atom was cut short.

struct FieldReader {

    /// The atom the fields are of.
    let type: FourCharacterCode

    private let bytes: Data

    /// Where the next read starts, from the first byte.
    private(set) var offset = 0

    init(_ atom: Atom) {
        self.init(atom.data, of: atom.type)
    }

    init(_ bytes: Data, of type: FourCharacterCode) {
        self.type = type
        self.bytes = bytes
    }

    var count: Int { bytes.count }

    var remaining: Int { bytes.count - offset }

    mutating func read<T: FixedWidthInteger>(_ kind: T.Type = T.self) throws(MovieFileError) -> T {
        let size = MemoryLayout<T>.size
        guard size <= remaining else { throw .truncated(type) }
        var value: T = 0
        let start = bytes.startIndex + offset
        for index in start ..< start + size { value = value << 8 | T(truncatingIfNeeded: bytes[index]) }
        offset += size
        return value
    }

    mutating func code() throws(MovieFileError) -> FourCharacterCode {
        FourCharacterCode(rawValue: try read(UInt32.self))
    }

    /// The next `count` bytes, copied, so that they start at 0 and don't
    /// hold on to the rest.
    mutating func bytes(_ count: Int) throws(MovieFileError) -> Data {
        guard count >= 0, count <= remaining else { throw .truncated(type) }
        let start = bytes.startIndex + offset
        offset += count
        return Data(bytes[start ..< start + count])
    }

    mutating func skip(_ count: Int) throws(MovieFileError) {
        guard count >= 0, count <= remaining else { throw .truncated(type) }
        offset += count
    }

    mutating func rest() -> Data {
        defer { offset = bytes.count }
        return Data(bytes.suffix(remaining))
    }

    /// The version and flags that start most of a movie's atoms.
    mutating func versionAndFlags() throws(MovieFileError) -> (version: UInt8, flags: UInt32) {
        let word = try read(UInt32.self)
        return (UInt8(word >> 24), word & 0xFF_FFFF)
    }

    /// A time or duration: 64 bits in version 1 of an atom, else 32.
    mutating func time(_ version: UInt8) throws(MovieFileError) -> UInt64 {
        version == 1 ? try read(UInt64.self) : UInt64(try read(UInt32.self))
    }

    /// A table's count, checked against the bytes there are for entries of
    /// `size` bytes, so that a count that lies can't ask for memory.
    mutating func count(entrySize size: Int) throws(MovieFileError) -> Int {
        let count = try read(UInt32.self)
        guard UInt64(count) * UInt64(size) <= UInt64(remaining) else { throw .truncated(type) }
        return Int(count)
    }

    /// The size an entry says it has, less the `header` bytes it starts with.
    mutating func entrySize(header: Int) throws(MovieFileError) -> Int {
        let size = try read(UInt32.self)
        guard size >= UInt32(header), let count = Int(exactly: size) else { throw .truncated(type) }
        return count - header
    }

    /// A 16.16 number.
    mutating func fixed() throws(MovieFileError) -> Double {
        Double(try read(Int32.self)) / 65536
    }

    /// An 8.8 number.
    mutating func shortFixed() throws(MovieFileError) -> Double {
        Double(try read(Int16.self)) / 256
    }

    mutating func matrix() throws(MovieFileError) -> MovieMatrix {
        var values: [Int32] = []
        for _ in 0 ..< 9 { values.append(try read(Int32.self)) }
        return MovieMatrix(values: values)
    }
}

struct FieldWriter {

    private(set) var bytes: [UInt8] = []

    mutating func reserveCapacity(_ count: Int) {
        bytes.reserveCapacity(count)
    }

    var count: Int { bytes.count }

    mutating func write<T: FixedWidthInteger>(_ value: T) {
        for shift in stride(from: T.bitWidth - 8, through: 0, by: -8) {
            bytes.append(UInt8(truncatingIfNeeded: value >> shift))
        }
    }

    mutating func write(_ code: FourCharacterCode) {
        write(code.rawValue)
    }

    mutating func write(bytes: some Sequence<UInt8>) {
        self.bytes.append(contentsOf: bytes)
    }

    mutating func writeZeros(_ count: Int) {
        bytes.append(contentsOf: repeatElement(0, count: count))
    }

    /// Writes over the integer at `offset`, known only later.
    mutating func set(_ value: UInt32, at offset: Int) {
        for index in 0 ..< 4 { bytes[offset + index] = UInt8(truncatingIfNeeded: value >> (24 - 8 * index)) }
    }

    mutating func insert(_ value: UInt64, at offset: Int) {
        bytes.insert(contentsOf: (0 ..< 8).map { UInt8(truncatingIfNeeded: value >> (56 - 8 * $0)) }, at: offset)
    }

    mutating func write(versionAndFlags version: UInt8, _ flags: UInt32 = 0) {
        write(UInt32(version) << 24 | flags & 0xFF_FFFF)
    }

    mutating func write(time: UInt64, version: UInt8) {
        if version == 1 { write(time) } else { write(UInt32(truncatingIfNeeded: time)) }
    }

    /// The nearest 16.16 number.
    mutating func write(fixed value: Double) {
        write(Int32(fixed: value))
    }

    /// The nearest 8.8 number.
    mutating func write(shortFixed value: Double) {
        write(Int16(clamping: Int64(clamping: value * 256)))
    }

    mutating func write(_ matrix: MovieMatrix) {
        for value in matrix.values { write(value) }
    }
}

extension Int32 {

    /// The nearest 16.16 number, or the last there is for one out of range.
    init(fixed value: Double) {
        self.init(clamping: Int64(clamping: value * 65536))
    }
}

extension Int64 {

    /// The nearest integer, or the last there is for one out of range; 0
    /// for what isn't a number.
    init(clamping value: Double) {
        let rounded = value.rounded()
        self = rounded.isNaN ? 0 : Int64(exactly: rounded) ?? (rounded < 0 ? .min : .max)
    }
}

extension UInt64 {

    /// The sum, or the largest number there is.
    func addingClamped(_ other: UInt64) -> UInt64 {
        let (sum, overflow) = addingReportingOverflow(other)
        return overflow ? .max : sum
    }
}
