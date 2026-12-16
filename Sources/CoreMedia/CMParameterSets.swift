// H.264's and HEVC's parameter sets: the records a description has them
// in, `avcC` and `hvcC`, and what its sequence parameter set says of the
// pictures.

import Foundation

/// A NAL unit's payload, after `headerLength` bytes, without its emulation
/// prevention bytes.
package func rawBytes(ofNALUnit unit: some Sequence<UInt8>, headerLength: Int) -> [UInt8] {
    var payload: [UInt8] = []
    var zeros = 0
    for byte in unit.dropFirst(headerLength) {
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
package struct ParameterSetReader {

    private let bytes: [UInt8]

    private var position = 0

    /// That there was nothing left to read, at some point.
    package private(set) var isPastEnd = false

    package init(_ bytes: [UInt8]) {
        self.bytes = bytes
    }

    /// The next bits as a number; zeros past the end.
    package mutating func bits(_ count: Int) -> Int {
        var value = 0
        for _ in 0..<count {
            guard position < bytes.count * 8 else {
                isPastEnd = true
                return 0
            }
            value = value << 1 | Int(bytes[position / 8] >> UInt8(7 - position % 8) & 1)
            position += 1
        }
        return value
    }

    package mutating func flag() -> Bool { bits(1) == 1 }

    /// An Exp-Golomb coded number.
    package mutating func unsigned() -> Int {
        var zeros = 0
        while !flag() {
            zeros += 1
            guard !isPastEnd, zeros < 32 else {
                isPastEnd = true
                return 0
            }
        }
        return (1 << zeros) - 1 + bits(zeros)
    }

    package mutating func signed() -> Int {
        let value = unsigned()
        return value % 2 == 0 ? -value / 2 : value / 2 + 1
    }
}

/// What a sequence parameter set says of its pictures.
private struct SequenceDescription {

    var width = 0

    var height = 0

    var chromaFormat = 1

    var lumaDepth = 8

    var chromaDepth = 8

    var isProgressive = true

    var aspectRatio: (horizontal: Int, vertical: Int)?

    /// Nil without video usability information.
    var isFullRange: Bool?

    var primaries: Int?

    var transferFunction: Int?

    var matrix: Int?

    var chromaLocation = (top: 0, bottom: 0)

    /// HEVC's sublayers, and whether they're nested.
    var sublayers = 1

    var isNested = false

    /// The twelve bytes of HEVC's profile, tier and level.
    var profile: [UInt8] = []

    private static let aspectRatios = [
        (1, 1), (12, 11), (10, 11), (16, 11), (40, 33), (24, 11), (20, 11), (32, 11), (80, 33), (18, 11), (15, 11), (64, 33), (160, 99), (4, 3),
        (3, 2), (2, 1),
    ]

    /// The part of the usability information the two codecs have alike.
    private mutating func readUsability(_ reader: inout ParameterSetReader) {
        isFullRange = false
        if reader.flag() {
            let code = reader.bits(8)
            if code == 255 {
                aspectRatio = (reader.bits(16), reader.bits(16))
            } else if Self.aspectRatios.indices.contains(code - 1) {
                aspectRatio = Self.aspectRatios[code - 1]
            }
            if let ratio = aspectRatio, ratio.horizontal == 0 || ratio.vertical == 0 { aspectRatio = nil }
        }
        if reader.flag() { _ = reader.flag() }  // Overscan.
        if reader.flag() {
            _ = reader.bits(3)
            isFullRange = reader.flag()
            if reader.flag() {
                primaries = reader.bits(8)
                transferFunction = reader.bits(8)
                matrix = reader.bits(8)
            }
        }
        if reader.flag() { chromaLocation = (reader.unsigned(), reader.unsigned()) }
    }

    /// The pixels a chroma sample is across and down.
    private var chromaSize: (Int, Int) {
        switch chromaFormat {
        case 1: (2, 2)
        case 2: (2, 1)
        default: (1, 1)
        }
    }

    /// H.264's; nil if it can't be read.
    init?(h264 unit: [UInt8]) {
        guard unit.count >= 4 else { return nil }
        var reader = ParameterSetReader(rawBytes(ofNALUnit: unit, headerLength: 1))
        let profile = reader.bits(8)
        _ = reader.bits(16)
        _ = reader.unsigned()
        if [100, 110, 122, 244, 44, 83, 86, 118, 128, 138, 139, 134, 135].contains(profile) {
            chromaFormat = reader.unsigned()
            if chromaFormat == 3 { _ = reader.flag() }
            lumaDepth = 8 + reader.unsigned()
            chromaDepth = 8 + reader.unsigned()
            _ = reader.flag()
            if reader.flag() {
                for list in 0..<(chromaFormat == 3 ? 12 : 8) where reader.flag() {
                    var (last, next) = (8, 8)
                    for _ in 0..<(list < 6 ? 16 : 64) {
                        if next != 0 { next = (last + reader.signed() + 256) % 256 }
                        if next != 0 { last = next }
                    }
                }
            }
        }
        _ = reader.unsigned()
        let order = reader.unsigned()
        if order == 0 {
            _ = reader.unsigned()
        } else if order == 1 {
            _ = reader.flag()
            _ = reader.signed()
            _ = reader.signed()
            for _ in 0..<min(reader.unsigned(), 255) { _ = reader.signed() }
        }
        _ = reader.unsigned()
        _ = reader.flag()
        width = (reader.unsigned() + 1) * 16
        let units = reader.unsigned() + 1
        isProgressive = reader.flag()
        height = units * 16 * (isProgressive ? 1 : 2)
        if !isProgressive { _ = reader.flag() }
        _ = reader.flag()
        if reader.flag() {
            let (across, down) = chromaSize
            let fields = isProgressive ? 1 : 2
            width -= (reader.unsigned() + reader.unsigned()) * across
            height -= (reader.unsigned() + reader.unsigned()) * down * fields
        }
        guard !reader.isPastEnd, width > 0, height > 0 else { return nil }
        if reader.flag() { readUsability(&reader) }
    }

    /// HEVC's; nil if it can't be read.
    init?(hevc unit: [UInt8]) {
        let bytes = rawBytes(ofNALUnit: unit, headerLength: 2)
        guard bytes.count >= 13 else { return nil }
        profile = Array(bytes[1..<13])
        var reader = ParameterSetReader(bytes)
        _ = reader.bits(4)
        sublayers = reader.bits(3) + 1
        isNested = reader.flag()
        for _ in 0..<12 { _ = reader.bits(8) }
        let present = (1..<sublayers).map { _ in (reader.flag(), reader.flag()) }
        if sublayers > 1 { for _ in sublayers..<9 { _ = reader.bits(2) } }
        for (hasProfile, hasLevel) in present {
            if hasProfile { for _ in 0..<11 { _ = reader.bits(8) } }
            if hasLevel { _ = reader.bits(8) }
        }
        _ = reader.unsigned()
        chromaFormat = reader.unsigned()
        if chromaFormat == 3 { _ = reader.flag() }
        width = reader.unsigned()
        height = reader.unsigned()
        if reader.flag() {
            let (across, down) = chromaSize
            width -= (reader.unsigned() + reader.unsigned()) * across
            height -= (reader.unsigned() + reader.unsigned()) * down
        }
        lumaDepth = 8 + reader.unsigned()
        chromaDepth = 8 + reader.unsigned()
        guard !reader.isPastEnd, width > 0, height > 0 else { return nil }
        let orderBits = reader.unsigned() + 4
        for _ in (reader.flag() ? 0 : sublayers - 1)..<sublayers { for _ in 0..<3 { _ = reader.unsigned() } }
        for _ in 0..<6 { _ = reader.unsigned() }
        if reader.flag(), reader.flag() { Self.skipScalingLists(&reader) }
        _ = reader.bits(2)
        if reader.flag() {
            _ = reader.bits(8)
            _ = reader.unsigned()
            _ = reader.unsigned()
            _ = reader.flag()
        }
        guard Self.skipReferenceSets(&reader) else { return }
        if reader.flag() {
            for _ in 0..<min(reader.unsigned(), 32) {
                _ = reader.bits(orderBits)
                _ = reader.flag()
            }
        }
        _ = reader.bits(2)
        if !reader.isPastEnd, reader.flag() {
            readUsability(&reader)
            _ = reader.flag()
            isProgressive = !reader.flag()
        }
    }

    private static func skipScalingLists(_ reader: inout ParameterSetReader) {
        for size in 0..<4 {
            for _ in stride(from: 0, to: 6, by: size == 3 ? 3 : 1) {
                guard reader.flag() else {
                    _ = reader.unsigned()
                    continue
                }
                if size > 1 { _ = reader.signed() }
                for _ in 0..<min(64, 1 << (4 + size * 2)) { _ = reader.signed() }
            }
        }
    }

    private static func skipReferenceSets(_ reader: inout ParameterSetReader) -> Bool {
        let count = reader.unsigned()
        guard count <= 64 else { return false }
        var pictures: [Int] = []
        for index in 0..<count {
            if index > 0, reader.flag() {
                _ = reader.flag()
                _ = reader.unsigned()
                var used = 0
                for _ in 0...pictures[index - 1] where reader.flag() || reader.flag() { used += 1 }
                pictures.append(used)
            } else {
                let total = reader.unsigned() + reader.unsigned()
                guard total <= 16, !reader.isPastEnd else { return false }
                for _ in 0..<total {
                    _ = reader.unsigned()
                    _ = reader.flag()
                }
                pictures.append(total)
            }
        }
        return true
    }

    /// The extensions a description says it with.
    var extensions: CMFormatDescription.Extensions {
        var extensions = CMFormatDescription.Extensions()
        if isProgressive { extensions[.fieldCount] = .number(1) }
        let locations: [CMFormatDescription.Extensions.Value.ChromaLocation] = [.left, .center, .topLeft, .top, .bottomLeft, .bottom]
        if locations.indices.contains(chromaLocation.top) { extensions[.chromaLocationTopField] = .chromaLocation(locations[chromaLocation.top]) }
        if locations.indices.contains(chromaLocation.bottom) {
            extensions[.chromaLocationBottomField] = .chromaLocation(locations[chromaLocation.bottom])
        }
        if let isFullRange { extensions[.fullRangeVideo] = .init(NSNumber(value: isFullRange)) }
        if let (horizontal, vertical) = aspectRatio {
            extensions[.pixelAspectRatio] = .pixelAspectRatio(horizontalSpacing: horizontal, verticalSpacing: vertical)
        }
        func string(_ code: Int?, _ name: (Int32) -> Unmanaged<CFString>?) -> CMFormatDescription.Extensions.Value? {
            code.flatMap { name(Int32($0)) }.map { .init($0.takeUnretainedValue()) }
        }
        extensions[.colorPrimaries] = primaries == 22 ? .colorPrimaries(.p22) : string(primaries, CVColorPrimariesGetStringForIntegerCodePoint)
        extensions[.transferFunction] = string(transferFunction, CVTransferFunctionGetStringForIntegerCodePoint)
        extensions[.yCbCrMatrix] = string(matrix, CVYCbCrMatrixGetStringForIntegerCodePoint)
        return extensions
    }
}

// MARK: - Records

/// The parameter sets in an `avcC` or `hvcC` record, where pointers to them
/// stay put.
final class ParameterSetRecord: @unchecked Sendable {

    let sets: [UnsafeMutableBufferPointer<UInt8>]

    /// The bytes before each NAL unit that say its length.
    let nalUnitHeaderLength: Int

    private init?(_ sets: [ArraySlice<UInt8>]?, lengthByte: UInt8) {
        guard let sets else { return nil }
        self.sets = sets.map {
            let copy = UnsafeMutableBufferPointer<UInt8>.allocate(capacity: $0.count)
            _ = copy.initialize(from: $0)
            return copy
        }
        nalUnitHeaderLength = Int(lengthByte & 3) + 1
    }

    deinit {
        for set in sets { set.deallocate() }
    }

    /// A copy of the first unit whose first byte is one of a kind.
    func unit(where isOfKind: (UInt8) -> Bool) -> [UInt8]? {
        sets.first { $0.first.map(isOfKind) ?? false }.map { Array($0) }
    }

    /// Reads units, each after its length in two bytes.
    private static func read(_ count: Int, _ bytes: inout ArraySlice<UInt8>) -> [ArraySlice<UInt8>]? {
        var units: [ArraySlice<UInt8>] = []
        for _ in 0..<count {
            guard bytes.count >= 2 else { return nil }
            let length = Int(UInt16(bigEndian: bytes.prefix(2)))
            bytes = bytes.dropFirst(2)
            guard bytes.count >= length else { return nil }
            units.append(bytes.prefix(length))
            bytes = bytes.dropFirst(length)
        }
        return units
    }

    convenience init?(avcC record: [UInt8]) {
        guard record.count >= 7 else { return nil }
        var rest = record.dropFirst(6)
        var sets = Self.read(Int(record[5] & 0x1F), &rest)
        if let count = rest.popFirst() { sets = Self.read(Int(count), &rest).flatMap { pictures in sets.map { $0 + pictures } } }
        self.init(sets, lengthByte: record[4])
    }

    convenience init?(hvcC record: [UInt8]) {
        guard record.count >= 23 else { return nil }
        var rest = record.dropFirst(23)
        var sets: [ArraySlice<UInt8>]? = []
        for _ in 0..<record[22] {
            guard rest.count >= 3 else { return nil }
            let count = Int(UInt16(bigEndian: rest.dropFirst().prefix(2)))
            rest = rest.dropFirst(3)
            sets = Self.read(count, &rest).flatMap { units in sets.map { $0 + units } }
        }
        self.init(sets, lengthByte: record[21])
    }
}

private func lengthPrefixed(_ unit: [UInt8]) -> [UInt8] {
    [UInt8(truncatingIfNeeded: unit.count >> 8), UInt8(truncatingIfNeeded: unit.count)] + unit
}

extension CMFormatDescription {

    /// The record a description of H.264 or HEVC has, read once.
    fileprivate func parameterSetRecord(_ atom: String) -> ParameterSetRecord? {
        guard mediaTypeCode == kCMMediaType_Video else { return nil }
        return parameterSetRecord.withLock { record in
            if record == nil, let atoms = extensions[.sampleDescriptionExtensionAtoms]?.propertyListRepresentation as? NSDictionary,
                let data = Extensions(atoms)[atom as NSString] as? NSData
            {
                let bytes = Array(data as Data)
                record = atom == "avcC" ? ParameterSetRecord(avcC: bytes) : ParameterSetRecord(hvcC: bytes)
            }
            return record
        }
    }

    /// What the sequence parameter set in a record says of its pictures;
    /// nothing for another atom.
    static func sequenceExtensions(atom: String, record: [UInt8]) -> Extensions {
        switch atom {
        case "avcC":
            let unit = ParameterSetRecord(avcC: record)?.unit { $0 & 0x1F == 7 }
            return unit.flatMap(SequenceDescription.init(h264:))?.extensions ?? Extensions()
        case "hvcC":
            let unit = ParameterSetRecord(hvcC: record)?.unit { $0 >> 1 & 0x3F == 33 }
            guard let sequence = unit.flatMap(SequenceDescription.init(hevc:)) else { return Extensions() }
            var extensions = sequence.extensions
            extensions[.bitsPerComponent] = .number(sequence.lumaDepth)
            return extensions
        default: return Extensions()
        }
    }

    /// The atom that descriptions of a codec have parameter sets in.
    fileprivate var parameterSetAtom: String? {
        switch mediaSubTypeCode {
        case kCMVideoCodecType_H264: "avcC"
        case kCMVideoCodecType_HEVC, kCMVideoCodecType_HEVCWithAlpha: "hvcC"
        default: nil
        }
    }

    private convenience init(
        codec: CMVideoCodecType, sequence: SequenceDescription, atom: String, record: [UInt8], bits: Bool, extensions: Extensions?
    ) {
        var all = sequence.extensions
        if bits { all[.bitsPerComponent] = .number(sequence.lumaDepth) }
        for (key, value) in extensions ?? Extensions() { all[key] = value }
        all[.sampleDescriptionExtensionAtoms] = .init(NSDictionary(dictionary: [atom as NSString: Data(record) as NSData]))
        self.init(
            mediaType: kCMMediaType_Video, mediaSubType: codec, extensions: all.dictionary,
            videoDimensions: CMVideoDimensions(width: Int32(sequence.width), height: Int32(sequence.height)))
    }

    /// H.264 of a sequence parameter set and the picture parameter sets of
    /// its pictures, whose NAL units have their lengths in 1, 2 or 4 bytes.
    public convenience init(h264ParameterSets: [Data], nalUnitHeaderLength: Int = 4) throws {
        guard [1, 2, 4].contains(nalUnitHeaderLength) else { throw Error.invalidParameter }
        let units = h264ParameterSets.map { Array($0) }
        func ofType(_ type: UInt8) -> [[UInt8]] { units.filter { ($0.first ?? 0) & 0x1F == type } }
        let (sequences, pictures) = (ofType(7), ofType(8))
        guard !sequences.isEmpty, !pictures.isEmpty, sequences.count + pictures.count == units.count else {
            throw osStatusError(kCMFormatDescriptionBridgeError_InvalidParameter)
        }
        guard sequences.count == 1 else { throw Error.invalidParameter }
        let unit = sequences[0]
        guard let sequence = SequenceDescription(h264: unit) else {
            throw osStatusError(kCMFormatDescriptionBridgeError_InvalidSerializedSampleDescription)
        }
        var record = [1, unit[1], unit[2], unit[3], 0xFC | UInt8(nalUnitHeaderLength - 1), 0xE1] + lengthPrefixed(unit)
        record.append(UInt8(truncatingIfNeeded: pictures.count))
        for picture in pictures { record += lengthPrefixed(picture) }
        if [100, 110, 122].contains(unit[1]) {
            record += [
                0xFC | UInt8(sequence.chromaFormat & 3), 0xF8 | UInt8(sequence.lumaDepth - 8 & 7), 0xF8 | UInt8(sequence.chromaDepth - 8 & 7), 0,
            ]
        }
        self.init(codec: kCMVideoCodecType_H264, sequence: sequence, atom: "avcC", record: record, bits: false, extensions: nil)
    }

    /// HEVC of a sequence parameter set, and any video and picture
    /// parameter sets and messages. Of two with the same number, the later
    /// is kept.
    public convenience init(hevcParameterSets: [Data], nalUnitHeaderLength: Int = 4, extensions: Extensions? = nil) throws {
        guard [1, 2, 4].contains(nalUnitHeaderLength) else { throw Error.invalidParameter }
        var sets: [UInt8: [(id: Int, unit: [UInt8])]] = [:]
        for unit in hevcParameterSets.map({ Array($0) }) {
            let type = (unit.first ?? 0) >> 1 & 0x3F
            guard [32, 33, 34, 39, 40].contains(type), unit.count > 2 else { throw osStatusError(kCMFormatDescriptionBridgeError_InvalidParameter) }
            var reader = ParameterSetReader(rawBytes(ofNALUnit: unit, headerLength: 2))
            let id: Int
            switch type {
            case 32: id = reader.bits(4)
            case 33: id = SequenceDescription.identifier(hevc: unit)
            case 34: id = reader.unsigned()
            default: id = sets[type]?.count ?? 0
            }
            if let index = sets[type]?.firstIndex(where: { $0.id == id }) {
                sets[type]?[index].unit = unit
            } else {
                sets[type, default: []].append((id, unit))
            }
        }
        guard let unit = sets[33]?.first?.unit else { throw Error.invalidParameter }
        guard let sequence = SequenceDescription(hevc: unit) else {
            throw osStatusError(kCMFormatDescriptionBridgeError_InvalidSerializedSampleDescription)
        }
        var record: [UInt8] = [1] + sequence.profile + [0xF0, 0, 0xFC, 0xFC | UInt8(sequence.chromaFormat & 3)]
        record += [0xF8 | UInt8(sequence.lumaDepth - 8 & 7), 0xF8 | UInt8(sequence.chromaDepth - 8 & 7), 0, 0]
        record += [UInt8(sequence.sublayers & 7) << 3 | (sequence.isNested ? 4 : 0) | UInt8(nalUnitHeaderLength - 1), UInt8(sets.count)]
        for (type, units) in sets.sorted(by: { $0.key < $1.key }) {
            record += [0x80 | type, UInt8(truncatingIfNeeded: units.count >> 8), UInt8(truncatingIfNeeded: units.count)]
            for (_, unit) in units { record += lengthPrefixed(unit) }
        }
        self.init(codec: kCMVideoCodecType_HEVC, sequence: sequence, atom: "hvcC", record: record, bits: true, extensions: extensions)
    }

    /// The bytes that say each NAL unit's length; nil for a codec without
    /// parameter sets, or a description without them.
    public var nalUnitHeaderLength: Int? {
        parameterSetAtom.flatMap { parameterSetRecord($0)?.nalUnitHeaderLength }
    }

    /// H.264's or HEVC's parameter sets, in the order their record has them.
    public var parameterSets: ParameterSetCollection {
        ParameterSetCollection(sets: parameterSetAtom.flatMap { parameterSetRecord($0)?.sets.map { Data($0) } } ?? [])
    }

    public struct ParameterSetCollection: RandomAccessCollection, Sendable {

        public typealias Element = Data

        public typealias Index = Int

        fileprivate var sets: [Data]

        public var startIndex: Int { 0 }

        public var endIndex: Int { sets.count }

        public subscript(position: Int) -> Data { sets[position] }
    }
}

extension SequenceDescription {

    /// The number HEVC's has.
    static func identifier(hevc unit: [UInt8]) -> Int {
        var reader = ParameterSetReader(rawBytes(ofNALUnit: unit, headerLength: 2))
        _ = reader.bits(4)
        let sublayers = reader.bits(3) + 1
        _ = reader.flag()
        for _ in 0..<12 { _ = reader.bits(8) }
        let present = (1..<sublayers).map { _ in (reader.flag(), reader.flag()) }
        if sublayers > 1 { for _ in sublayers..<9 { _ = reader.bits(2) } }
        for (hasProfile, hasLevel) in present {
            if hasProfile { for _ in 0..<11 { _ = reader.bits(8) } }
            if hasLevel { _ = reader.bits(8) }
        }
        return reader.unsigned()
    }
}

// MARK: - Functions

private func units(_ count: Int, _ pointers: UnsafePointer<UnsafePointer<UInt8>>, _ sizes: UnsafePointer<Int>) -> [Data] {
    (0..<max(count, 0)).map { Data(bytes: pointers[$0], count: sizes[$0]) }
}

/// H.264 of parameter sets.
public func CMVideoFormatDescriptionCreateFromH264ParameterSets(
    allocator: CFAllocator?, parameterSetCount: Int, parameterSetPointers: UnsafePointer<UnsafePointer<UInt8>>,
    parameterSetSizes: UnsafePointer<Int>, nalUnitHeaderLength NALUnitHeaderLength: Int32,
    formatDescriptionOut: UnsafeMutablePointer<CMFormatDescription?>
) -> OSStatus {
    status {
        formatDescriptionOut.pointee = try CMFormatDescription(
            h264ParameterSets: units(parameterSetCount, parameterSetPointers, parameterSetSizes), nalUnitHeaderLength: Int(NALUnitHeaderLength))
    }
}

/// HEVC of parameter sets.
public func CMVideoFormatDescriptionCreateFromHEVCParameterSets(
    allocator: CFAllocator?, parameterSetCount: Int, parameterSetPointers: UnsafePointer<UnsafePointer<UInt8>>,
    parameterSetSizes: UnsafePointer<Int>, nalUnitHeaderLength NALUnitHeaderLength: Int32, extensions: CFDictionary?,
    formatDescriptionOut: UnsafeMutablePointer<CMFormatDescription?>
) -> OSStatus {
    status {
        formatDescriptionOut.pointee = try CMFormatDescription(
            hevcParameterSets: units(parameterSetCount, parameterSetPointers, parameterSetSizes), nalUnitHeaderLength: Int(NALUnitHeaderLength),
            extensions: extensions.map { .init($0) })
    }
}

private func parameterSet(
    _ description: CMFormatDescription, _ atom: String, _ index: Int, _ pointerOut: UnsafeMutablePointer<UnsafePointer<UInt8>?>?,
    _ sizeOut: UnsafeMutablePointer<Int>?, _ countOut: UnsafeMutablePointer<Int>?, _ lengthOut: UnsafeMutablePointer<Int32>?
) -> OSStatus {
    guard description.parameterSetAtom == atom, let record = description.parameterSetRecord(atom) else {
        return kCMFormatDescriptionError_InvalidParameter
    }
    // These are said whatever the index.
    countOut?.pointee = record.sets.count
    lengthOut?.pointee = Int32(record.nalUnitHeaderLength)
    guard record.sets.indices.contains(index) else { return kCMFormatDescriptionBridgeError_InvalidParameter }
    pointerOut?.pointee = UnsafePointer(record.sets[index].baseAddress)
    sizeOut?.pointee = record.sets[index].count
    return noErr
}

/// One of H.264's parameter sets, which stays put while the description
/// does, how many there are, and the bytes that say each NAL unit's length.
public func CMVideoFormatDescriptionGetH264ParameterSetAtIndex(
    _ videoDesc: CMFormatDescription, parameterSetIndex: Int, parameterSetPointerOut: UnsafeMutablePointer<UnsafePointer<UInt8>?>?,
    parameterSetSizeOut: UnsafeMutablePointer<Int>?, parameterSetCountOut: UnsafeMutablePointer<Int>?,
    nalUnitHeaderLengthOut NALUnitHeaderLengthOut: UnsafeMutablePointer<Int32>?
) -> OSStatus {
    parameterSet(videoDesc, "avcC", parameterSetIndex, parameterSetPointerOut, parameterSetSizeOut, parameterSetCountOut, NALUnitHeaderLengthOut)
}

/// One of HEVC's parameter sets, as H.264's.
public func CMVideoFormatDescriptionGetHEVCParameterSetAtIndex(
    _ videoDesc: CMFormatDescription, parameterSetIndex: Int, parameterSetPointerOut: UnsafeMutablePointer<UnsafePointer<UInt8>?>?,
    parameterSetSizeOut: UnsafeMutablePointer<Int>?, parameterSetCountOut: UnsafeMutablePointer<Int>?,
    nalUnitHeaderLengthOut NALUnitHeaderLengthOut: UnsafeMutablePointer<Int32>?
) -> OSStatus {
    parameterSet(videoDesc, "hvcC", parameterSetIndex, parameterSetPointerOut, parameterSetSizeOut, parameterSetCountOut, NALUnitHeaderLengthOut)
}

// MARK: - Clean aperture

extension CMFormatDescription {

    /// A number of its clean aperture; its fractions only repeat them.
    private func apertureValue(_ key: CFString) -> Double? {
        let aperture = extensionValues[kCMFormatDescriptionExtension_CleanAperture as String] as? NSDictionary
        return (aperture?.object(forKey: key) as? NSNumber)?.doubleValue
    }

    /// The size of its clean aperture; nil if it has none or one that isn't
    /// within the pictures' size.
    var cleanApertureSize: (width: Double, height: Double)? {
        guard let width = apertureValue(kCVImageBufferCleanApertureWidthKey), let height = apertureValue(kCVImageBufferCleanApertureHeightKey),
            width > 0, height > 0, width <= Double(dimensions.width), height <= Double(dimensions.height)
        else { return nil }
        return (width, height)
    }

    /// The part of the pictures to show, whose offsets are from the middle
    /// of the whole; the whole without one, or if it reaches outside.
    public func cleanAperture(originIsAtTopLeft: Bool) -> CGRect {
        let across = Double(dimensions.width), down = Double(dimensions.height)
        if let (width, height) = cleanApertureSize {
            let offset = apertureValue(kCVImageBufferCleanApertureVerticalOffsetKey) ?? 0
            let x = (across - width) / 2 + (apertureValue(kCVImageBufferCleanApertureHorizontalOffsetKey) ?? 0)
            let y = (down - height) / 2 + (originIsAtTopLeft ? offset : -offset)
            if x >= 0, y >= 0, x + width <= across, y + height <= down { return CGRect(x: x, y: y, width: width, height: height) }
        }
        return CGRect(x: 0, y: 0, width: across, height: down)
    }

    /// The keys a description's extensions and an image buffer's
    /// attachments both have.
    public static var extensionKeysCommonWithImageBuffers: [Extensions.Key] {
        CoreMedia.extensionKeysCommonWithImageBuffers.map { Extensions.Key(rawValue: $0 as NSString) }
    }
}

public func CMVideoFormatDescriptionGetCleanAperture(_ videoDesc: CMVideoFormatDescription, originIsAtTopLeft: Bool) -> CGRect {
    videoDesc.cleanAperture(originIsAtTopLeft: originIsAtTopLeft)
}
