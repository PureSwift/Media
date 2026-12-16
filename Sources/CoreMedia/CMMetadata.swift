// Metadata's identifiers, which name a key and the space it's of in one
// string, and the registry of the types its values have.

import Foundation
import Synchronization

// MARK: - Identifiers

/// A key space's name in identifiers, for those whose name there isn't
/// their own.
private let keySpacePrefixes = ["org.id3": "id3", "id3 ": "id3", "icy ": "icy", "comn": "common"]

private let keySpacesOfPrefixes = ["id3": "org.id3", "common": "comn"]

/// The key spaces whose keys are four characters, or a number of four
/// bytes.
private let codeKeySpaces: Set<String> = ["udta", "uiso", "itsk"]

/// The key spaces whose keys are strings. Others' are data.
private let stringKeySpaces: Set<String> = ["mdta", "org.id3", "icy", "comn"]

/// What identifiers don't escape.
private let unescaped = Set("0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz!$&'()*+,-.:;=?@_~".utf8)

private func escape(_ bytes: [UInt8]) -> String {
    bytes.map { byte in
        if unescaped.contains(byte) { return String(UnicodeScalar(byte)) }
        let hex = String(byte, radix: 16, uppercase: true)
        return hex.count == 1 ? "%0" + hex : "%" + hex
    }.joined()
}

/// The bytes an escaped string stands for; nil if an escape is wrong, or
/// it has a character Mac OS Roman, which identifiers are in, has not.
private func unescape(_ string: Substring) -> [UInt8]? {
    var bytes: [UInt8] = []
    var rest = string
    while let character = rest.popFirst() {
        if character == "%" {
            guard rest.count >= 2, let byte = UInt8(rest.prefix(2), radix: 16) else { return nil }
            bytes.append(byte)
            rest = rest.dropFirst(2)
        } else {
            guard let characters = macRoman(String(character)) else { return nil }
            bytes += characters
        }
    }
    return bytes
}

/// An identifier's key space and key, as it has them.
private func parts(_ identifier: CFString) -> (keySpace: Substring, key: Substring)? {
    let string = identifier as String
    guard let slash = string.firstIndex(of: "/") else { return nil }
    let (keySpace, key) = (string[..<slash], string[string.index(after: slash)...])
    return keySpace.isEmpty || key.isEmpty ? nil : (keySpace, key)
}

private func keySpace(_ prefix: Substring) -> String? {
    if let keySpace = keySpacesOfPrefixes[String(prefix)] { return keySpace }
    guard let bytes = unescape(prefix), (1...4).contains(bytes.count) else { return nil }
    return string(macRoman: bytes)
}

/// The identifier of a key, which is a string, data or, where keys are
/// codes of four bytes, a number.
public func CMMetadataCreateIdentifierForKeyAndKeySpace(
    allocator: CFAllocator?, key: CFTypeRef, keySpace: CFString, identifierOut: UnsafeMutablePointer<CFString?>
) -> OSStatus {
    let keySpace = keySpace as String
    let prefix: String
    if let known = keySpacePrefixes[keySpace] {
        prefix = known
    } else {
        guard let bytes = macRoman(keySpace), (1...4).contains(bytes.count) else { return kCMMetadataIdentifierError_BadKeySpace }
        prefix = escape(bytes)
    }
    let isCode = codeKeySpaces.contains(keySpace)
    let bytes: [UInt8]
    switch key {
    case let string as NSString:
        guard let characters = macRoman(string as String) else {
            return isCode ? kCMMetadataIdentifierError_BadKeyLength : kCMMetadataIdentifierError_AllocationFailed
        }
        guard !characters.isEmpty else { return kCMMetadataIdentifierError_BadKeyLength }
        bytes = characters
    case let data as NSData:
        bytes = Array(data as Data)
    case let number as NSNumber where isCode:
        bytes = bigEndianBytes(number.uint32Value)
    default:
        return kCMMetadataIdentifierError_BadKeyType
    }
    guard !isCode || bytes.count == 4 else { return kCMMetadataIdentifierError_BadKeyLength }
    identifierOut.pointee = (prefix + "/" + escape(bytes)) as NSString
    return noErr
}

/// The key an identifier names: a string, a number or data, as the keys of
/// its space are.
public func CMMetadataCreateKeyFromIdentifier(
    allocator: CFAllocator?, identifier: CFString, keyOut: UnsafeMutablePointer<CFTypeRef?>
) -> OSStatus {
    guard let (prefix, key) = parts(identifier) else { return kCMMetadataIdentifierError_BadIdentifier }
    let space = keySpace(prefix) ?? ""
    if stringKeySpaces.contains(space), let string = plainString(key) {
        keyOut.pointee = string as NSString
        return noErr
    }
    var data: CFData?
    let status = CMMetadataCreateKeyFromIdentifierAsCFData(allocator: allocator, identifier: identifier, keyOut: &data)
    guard status == noErr, let data else { return status }
    keyOut.pointee = codeKeySpaces.contains(space)
        ? NSNumber(value: Int32(bitPattern: UInt32(bigEndian: Array(data as Data)[...]))) : data
    return noErr
}

/// A key as a string, which may have characters Mac OS Roman has not.
private func plainString(_ key: Substring) -> String? {
    if let bytes = unescape(key) { return string(macRoman: bytes) }
    return key.contains("%") ? nil : String(key)
}

/// The bytes of the key an identifier names.
public func CMMetadataCreateKeyFromIdentifierAsCFData(
    allocator: CFAllocator?, identifier: CFString, keyOut: UnsafeMutablePointer<CFData?>
) -> OSStatus {
    guard let (prefix, key) = parts(identifier) else { return kCMMetadataIdentifierError_BadIdentifier }
    guard let bytes = unescape(key) else {
        // Apple's says this is no error where it's the character's fault.
        return key.contains("%") ? kCMMetadataIdentifierError_BadKey : noErr
    }
    if let space = keySpace(prefix), codeKeySpaces.contains(space), bytes.count != 4 { return kCMMetadataIdentifierError_BadKeyLength }
    keyOut.pointee = Data(bytes) as NSData
    return noErr
}

/// The key space of an identifier.
public func CMMetadataCreateKeySpaceFromIdentifier(
    allocator: CFAllocator?, identifier: CFString, keySpaceOut: UnsafeMutablePointer<CFString?>
) -> OSStatus {
    guard let (prefix, _) = parts(identifier), let space = keySpace(prefix) else { return kCMMetadataIdentifierError_BadIdentifier }
    keySpaceOut.pointee = space as NSString
    return noErr
}

// MARK: - Mac OS Roman

/// The characters of Mac OS Roman's upper half. Foundation's conversions
/// on Linux give others.
private let macRomanCharacters = Array(
    ("\u{C4}\u{C5}\u{C7}\u{C9}\u{D1}\u{D6}\u{DC}\u{E1}\u{E0}\u{E2}\u{E4}\u{E3}\u{E5}\u{E7}\u{E9}\u{E8}"
        + "\u{EA}\u{EB}\u{ED}\u{EC}\u{EE}\u{EF}\u{F1}\u{F3}\u{F2}\u{F4}\u{F6}\u{F5}\u{FA}\u{F9}\u{FB}\u{FC}"
        + "\u{2020}\u{B0}\u{A2}\u{A3}\u{A7}\u{2022}\u{B6}\u{DF}\u{AE}\u{A9}\u{2122}\u{B4}\u{A8}\u{2260}\u{C6}\u{D8}"
        + "\u{221E}\u{B1}\u{2264}\u{2265}\u{A5}\u{B5}\u{2202}\u{2211}\u{220F}\u{3C0}\u{222B}\u{AA}\u{BA}\u{3A9}\u{E6}\u{F8}"
        + "\u{BF}\u{A1}\u{AC}\u{221A}\u{192}\u{2248}\u{2206}\u{AB}\u{BB}\u{2026}\u{A0}\u{C0}\u{C3}\u{D5}\u{152}\u{153}"
        + "\u{2013}\u{2014}\u{201C}\u{201D}\u{2018}\u{2019}\u{F7}\u{25CA}\u{FF}\u{178}\u{2044}\u{20AC}\u{2039}\u{203A}\u{FB01}\u{FB02}"
        + "\u{2021}\u{B7}\u{201A}\u{201E}\u{2030}\u{C2}\u{CA}\u{C1}\u{CB}\u{C8}\u{CD}\u{CE}\u{CF}\u{CC}\u{D3}\u{D4}"
        + "\u{F8FF}\u{D2}\u{DA}\u{DB}\u{D9}\u{131}\u{2C6}\u{2DC}\u{AF}\u{2D8}\u{2D9}\u{2DA}\u{B8}\u{2DD}\u{2DB}\u{2C7}").unicodeScalars)

private let macRomanBytes = Dictionary(uniqueKeysWithValues: macRomanCharacters.enumerated().map { ($1, UInt8(0x80 + $0)) })

/// A string in Mac OS Roman; nil if it has a character that hasn't.
func macRoman(_ string: String) -> [UInt8]? {
    var bytes: [UInt8] = []
    for scalar in string.precomposedStringWithCanonicalMapping.unicodeScalars {
        guard let byte = scalar.isASCII ? UInt8(scalar.value) : macRomanBytes[scalar] else { return nil }
        bytes.append(byte)
    }
    return bytes
}

func string(macRoman bytes: some Sequence<UInt8>) -> String {
    var scalars = String.UnicodeScalarView()
    for byte in bytes { scalars.append(byte < 0x80 ? UnicodeScalar(byte) : macRomanCharacters[Int(byte) - 0x80]) }
    return String(scalars)
}

// MARK: - Numbers

func bigEndianBytes(_ number: UInt32) -> [UInt8] {
    (0..<4).map { UInt8(truncatingIfNeeded: number >> (24 - 8 * $0)) }
}

extension FixedWidthInteger where Self: UnsignedInteger {

    /// The number that big-endian bytes are, however many.
    init(bigEndian bytes: ArraySlice<UInt8>) {
        self = bytes.reduce(0) { $0 << 8 | Self($1) }
    }
}

// MARK: - The types of values

/// A type of value: its description, and the types it's also of, which a
/// base type has none of. A base type has a number in movie files, but for
/// two that are never in them.
struct MetadataDataType: Sendable {

    var description: String

    var conformingTypes: [String] = []

    var isBase = false

    var number: UInt32?

    static func base(_ description: String, _ number: UInt32?) -> MetadataDataType {
        MetadataDataType(description: description, isBase: true, number: number)
    }
}

/// The base types, in Apple's order.
private let baseDataTypes: [(name: String, type: MetadataDataType)] = [
    ("com.apple.metadata.datatype.raw-data", .base("Raw data", 0)),
    ("com.apple.metadata.datatype.UTF-8", .base("UTF-8 string", 1)),
    ("com.apple.metadata.datatype.UTF-16", .base("UTF-16 string", 2)),
    ("com.apple.metadata.datatype.MacRoman", .base("MacRoman string", nil)),
    ("com.apple.metadata.datatype.ISO-8859-1", .base("ISO-8859-1 string", nil)),
    ("com.apple.metadata.datatype.GIF", .base("GIF image", 12)),
    ("com.apple.metadata.datatype.JPEG", .base("JPEG image", 13)),
    ("com.apple.metadata.datatype.PNG", .base("PNG image", 14)),
    ("com.apple.metadata.datatype.BMP", .base("BMP image", 27)),
    ("com.apple.metadata.datatype.float32", .base("32-bit big endian float", 23)),
    ("com.apple.metadata.datatype.float64", .base("64-bit big endian float", 24)),
    ("com.apple.metadata.datatype.int8", .base("8 bit integer", 65)),
    ("com.apple.metadata.datatype.int16", .base("16-bit big endian integer", 66)),
    ("com.apple.metadata.datatype.int32", .base("32-bit big endian integer", 67)),
    ("com.apple.metadata.datatype.int64", .base("64-bit big endian integer", 74)),
    ("com.apple.metadata.datatype.uint8", .base("Unsigned 8 bit integer", 75)),
    ("com.apple.metadata.datatype.uint16", .base("Unsigned 16-bit big endian integer", 76)),
    ("com.apple.metadata.datatype.uint32", .base("Unsigned 32-bit big endian integer", 77)),
    ("com.apple.metadata.datatype.uint64", .base("Unsigned 64-bit big endian integer", 78)),
    ("com.apple.metadata.datatype.point-float32", .base("X-Y point using 32-bit big endian floats", 70)),
    ("com.apple.metadata.datatype.dimensions-float32", .base("Width-Height using 32-bit big endian floats", 71)),
    ("com.apple.metadata.datatype.rectangle-float32", .base("Rectangle using 32-bit big endian floats", 72)),
    ("com.apple.metadata.affine-transform-float64", .base("3x3 affine transform using 64-bit big endian floats", 79)),
    ("com.apple.metadata.datatype.polygon-float32", .base("Polygon using 32-bit big endian floats", 80)),
    ("com.apple.metadata.datatype.polyline-float32", .base("Polyline using 32-bit big endian floats", 81)),
    ("com.apple.metadata.datatype.JSON", .base("UTF-8 encoded JSON data", 82)),
    ("com.apple.metadata.perspective-transform-float64", .base("3x3 perspective transform using 64-bit big endian floats", 83)),
    ("com.apple.metadata.datatype.raster-rectangle-value", .base("Array of 6 unsigned 16-bit big endian integers", 84)),
    (
        "com.apple.metadata.datatype.extended-raster-rectangle-value",
        .base(
            "Array of 6 unsigned 16-bit big endian integers, followed by the numbers of left and right edge points, followed by the inset edge points",
            85)
    ),
    (
        "com.apple.metadata.datatype.video-atlas-layout-value",
        .base("Three unsigned 16-bit big endian integers, followed by array of 5 unsigned 32/16-bit big endian integers", 86)
    ),
]

private let dataTypes = Mutex<[String: MetadataDataType]>(
    Dictionary(uniqueKeysWithValues: baseDataTypes.map { ($0.name, $0.type) }).merging([
        "com.apple.quicktime.direction": MetadataDataType(description: "direction", conformingTypes: ["com.apple.metadata.datatype.UTF-8"]),
        "com.apple.quicktime.location.ISO6709": MetadataDataType(
            description: "location in ISO 6709 format", conformingTypes: ["com.apple.metadata.datatype.UTF-8"]),
        "com.apple.quicktime.milli-lux": MetadataDataType(
            description: "1/1000th of a Lux", conformingTypes: ["com.apple.metadata.datatype.uint32"]),
        "com.apple.quicktime.smpte2094-50": MetadataDataType(
            description: "SMPTE 2094-50 HDR metadata", conformingTypes: ["com.apple.metadata.datatype.raw-data"]),
        "com.apple.quicktime.uuid": MetadataDataType(description: "UUID", conformingTypes: ["com.apple.metadata.datatype.UTF-8"]),
    ]) { base, _ in base })

func metadataDataType(_ name: String) -> MetadataDataType? {
    dataTypes.withLock { $0[name] }
}

/// The base types that a type is of, by way of others or not.
private func baseTypes(_ name: String, _ types: [String: MetadataDataType]) -> Set<String> {
    guard let type = types[name] else { return [] }
    return type.isBase ? [name] : type.conformingTypes.reduce(into: []) { $0.formUnion(baseTypes($1, types)) }
}

private func strings(_ array: CFArray) -> [String] {
    array.compactMap { swift($0) as? String }
}

/// Adds a type, which must be of one base type, by way of others or not.
/// To add one again is no error if it's of the same types.
public func CMMetadataDataTypeRegistryRegisterDataType(_ dataType: CFString, description: CFString, conformingDataTypes: CFArray) -> OSStatus {
    let name = dataType as String
    let conforming = strings(conformingDataTypes)
    return dataTypes.withLock { types in
        if let type = types[name] {
            return !type.isBase && type.conformingTypes == conforming ? noErr : kCMMetadataDataTypeRegistryError_DataTypeAlreadyRegistered
        }
        let bases = conforming.map { baseTypes($0, types) }
        guard !bases.isEmpty, bases.allSatisfy({ !$0.isEmpty }) else { return kCMMetadataDataTypeRegistryError_RequiresConformingBaseType }
        guard Set(bases.joined()).count == 1 else { return kCMMetadataDataTypeRegistryError_MultipleConformingBaseTypes }
        types[name] = MetadataDataType(description: description as String, conformingTypes: conforming)
        return noErr
    }
}

public func CMMetadataDataTypeRegistryDataTypeIsRegistered(_ dataType: CFString) -> Bool {
    metadataDataType(dataType as String) != nil
}

/// What a type is, in words; empty for one that isn't registered.
public func CMMetadataDataTypeRegistryGetDataTypeDescription(_ dataType: CFString) -> CFString {
    (metadataDataType(dataType as String)?.description ?? "") as NSString
}

/// The types a type says it's of; none for a base type.
public func CMMetadataDataTypeRegistryGetConformingDataTypes(_ dataType: CFString) -> CFArray {
    NSArray(array: (metadataDataType(dataType as String)?.conformingTypes ?? []).map { $0 as NSString })
}

/// Whether a type is another, or of it by way of others or not.
public func CMMetadataDataTypeRegistryDataTypeConformsToDataType(_ dataType: CFString, conformsTo conformsToDataType: CFString) -> Bool {
    let target = conformsToDataType as String
    return dataTypes.withLock { types in
        func conforms(_ name: String) -> Bool {
            name == target || types[name]?.conformingTypes.contains(where: conforms) ?? false
        }
        return conforms(dataType as String)
    }
}

public func CMMetadataDataTypeRegistryGetBaseDataTypes() -> CFArray? {
    NSArray(array: baseDataTypes.map { $0.name as NSString })
}

public func CMMetadataDataTypeRegistryDataTypeIsBaseDataType(_ dataType: CFString) -> Bool {
    metadataDataType(dataType as String)?.isBase ?? false
}

/// The base type that a type is of; empty for one that isn't registered.
public func CMMetadataDataTypeRegistryGetBaseDataTypeForConformingDataType(_ dataType: CFString) -> CFString {
    (dataTypes.withLock { baseTypes(dataType as String, $0).first } ?? "") as NSString
}
