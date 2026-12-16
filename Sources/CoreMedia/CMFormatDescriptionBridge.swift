// Between format descriptions and the sample descriptions that QuickTime
// and ISO files have: what the functions for each kind of media share,
// and the functions that swap a description's numbers to the host's order
// and back.

import Foundation

/// Which kind of file an image description is for.
public struct CMImageDescriptionFlavor: RawRepresentable, Hashable, @unchecked Sendable {

    public let rawValue: CFString

    public init(_ rawValue: CFString) {
        self.rawValue = rawValue
    }

    public init(rawValue: CFString) {
        self.rawValue = rawValue
    }

    public static let quickTimeMovie = CMImageDescriptionFlavor(rawValue: "QuickTimeMovie")

    public static let isoFamily = CMImageDescriptionFlavor(rawValue: "ISOFamily")

    public static let mobile3GPFamily = CMImageDescriptionFlavor(rawValue: "3GPFamily")

    public static let isoFamilyWithAppleExtensions = CMImageDescriptionFlavor(rawValue: "ISOFamilyWithAppleExtensions")
}

/// Which kind of file a sound description is for.
public struct CMSoundDescriptionFlavor: RawRepresentable, Hashable, @unchecked Sendable {

    public let rawValue: CFString

    public init(_ rawValue: CFString) {
        self.rawValue = rawValue
    }

    public init(rawValue: CFString) {
        self.rawValue = rawValue
    }

    public static let quickTimeMovie = CMSoundDescriptionFlavor(rawValue: "QuickTimeMovie")

    /// Always the second version, which has room for every format.
    public static let quickTimeMovieV2 = CMSoundDescriptionFlavor(rawValue: "QuickTimeMovieV2")

    public static let isoFamily = CMSoundDescriptionFlavor(rawValue: "ISOFamily")

    public static let mobile3GPFamily = CMSoundDescriptionFlavor(rawValue: "3GPFamily")
}

/// Which kind of file a text description is for. There's one way for all.
public struct CMTextDescriptionFlavor: RawRepresentable, Hashable, @unchecked Sendable {

    public let rawValue: CFString

    public init(_ rawValue: CFString) {
        self.rawValue = rawValue
    }

    public init(rawValue: CFString) {
        self.rawValue = rawValue
    }
}

/// Which kind of file a closed caption description is for. There's one way
/// for all.
public struct CMClosedCaptionDescriptionFlavor: RawRepresentable, Hashable, @unchecked Sendable {

    public let rawValue: CFString

    public init(_ rawValue: CFString) {
        self.rawValue = rawValue
    }

    public init(rawValue: CFString) {
        self.rawValue = rawValue
    }
}

/// Which kind of file a time code description is for. There's one way for
/// all.
public struct CMTimeCodeDescriptionFlavor: RawRepresentable, Hashable, @unchecked Sendable {

    public let rawValue: CFString

    public init(_ rawValue: CFString) {
        self.rawValue = rawValue
    }

    public init(rawValue: CFString) {
        self.rawValue = rawValue
    }
}

/// Which kind of file a metadata description is for. There's one way for
/// all.
public struct CMMetadataDescriptionFlavor: RawRepresentable, Hashable, @unchecked Sendable {

    public let rawValue: CFString

    public init(_ rawValue: CFString) {
        self.rawValue = rawValue
    }

    public init(rawValue: CFString) {
        self.rawValue = rawValue
    }
}

// MARK: - Reading and writing

/// An atom: its code and what's in it.
struct SampleDescriptionAtom {

    var code: FourCharCode

    var body: [UInt8]
}

/// A sample description's bytes, whose numbers are big-endian.
struct SampleDescriptionBytes {

    let bytes: [UInt8]

    /// The size it says it has.
    var size: Int { number(0, 4) }

    var code: FourCharCode { FourCharCode(number(4, 4)) }

    /// A number `width` bytes wide; bytes past the end are 0.
    func number(_ offset: Int, _ width: Int) -> Int {
        (offset..<offset + width).reduce(0) { $0 << 8 | (bytes.indices.contains($1) ? Int(bytes[$1]) : 0) }
    }

    func signed16(_ offset: Int) -> Int {
        Int(Int16(truncatingIfNeeded: number(offset, 2)))
    }

    /// The atoms from an offset, to one that says it's smaller than it can
    /// be or larger than what's left.
    func atoms(_ offset: Int) -> [SampleDescriptionAtom] {
        var atoms: [SampleDescriptionAtom] = []
        var offset = offset
        let end = min(bytes.count, size)
        while offset + 8 <= end {
            let length = number(offset, 4)
            guard length >= 8, offset + length <= end else { break }
            atoms.append(SampleDescriptionAtom(code: FourCharCode(number(offset + 4, 4)), body: Array(bytes[offset + 8..<offset + length])))
            offset += length
        }
        return atoms
    }

    /// The atoms in an atom.
    static func atoms(in body: [UInt8]) -> [SampleDescriptionAtom] {
        SampleDescriptionBytes(bytes: bigEndianBytes(UInt32(body.count + 4)) + body).atoms(4)
    }
}

/// Writes a sample description.
struct SampleDescriptionWriter {

    var bytes: [UInt8] = []

    /// A description's first 16 bytes. Its size is written at the end.
    init(code: FourCharCode) {
        number(0, 4)
        number(Int(code), 4)
        number(0, 6)
        // The file's writer says which of its data references it's for.
        number(0xFFFF, 2)
    }

    private init() {}

    /// A number `width` bytes wide.
    mutating func number(_ value: Int, _ width: Int) {
        for byte in (0..<width).reversed() { bytes.append(byte < 8 ? UInt8(truncatingIfNeeded: value >> (byte * 8)) : 0) }
    }

    mutating func atom(_ code: String, _ body: some Sequence<UInt8>) {
        atom(fourCharCode(code), body)
    }

    mutating func atom(_ code: FourCharCode, _ body: some Sequence<UInt8>) {
        let body = Array(body)
        number(body.count + 8, 4)
        number(Int(code), 4)
        bytes += body
    }

    mutating func atom(_ code: String, _ write: (inout SampleDescriptionWriter) -> Void) {
        atom(fourCharCode(code), write)
    }

    mutating func atom(_ code: FourCharCode, _ write: (inout SampleDescriptionWriter) -> Void) {
        var writer = SampleDescriptionWriter()
        write(&writer)
        atom(code, writer.bytes)
    }

    /// The atoms that extensions have as they are, in their codes' order.
    mutating func atoms(_ extensions: CMFormatDescription.Extensions) {
        guard let atoms = extensions[kCMFormatDescriptionExtension_SampleDescriptionExtensionAtoms] as? NSDictionary else { return }
        for (code, value) in CMFormatDescription.Extensions(atoms).sorted(by: { ($0.key as String) < ($1.key as String) }) {
            let bodies = (value as? NSData).map { [$0] } ?? (value as? NSArray)?.compactMap { CVAttachmentRawValue(any: $0)?.object as? NSData } ?? []
            for body in bodies { atom(code as String, body as Data) }
        }
    }

    /// The whole, with its size.
    var finished: [UInt8] {
        bigEndianBytes(UInt32(bytes.count)) + bytes.dropFirst(4)
    }
}

/// Atoms as extensions have them: a body, or an array of them where more
/// than one has the code.
func atomExtension(_ atoms: [SampleDescriptionAtom]) -> NSDictionary? {
    guard !atoms.isEmpty else { return nil }
    let dictionary = NSMutableDictionary()
    for (code, atoms) in Dictionary(grouping: atoms, by: \.code) {
        let bodies = atoms.map { Data($0.body) as NSData }
        dictionary.setObject(bodies.count == 1 ? bodies[0] : NSArray(array: bodies), forKey: string(fourCharCode: code) as NSString)
    }
    return dictionary.copy() as? NSDictionary
}

/// A code's characters.
func string(fourCharCode code: FourCharCode) -> String {
    string(macRoman: bigEndianBytes(code))
}

/// Writes a description to a new block buffer.
func write(_ blockBufferOut: UnsafeMutablePointer<CMBlockBuffer?>, _ description: () throws -> [UInt8]) -> OSStatus {
    status {
        blockBufferOut.pointee = nil
        blockBufferOut.pointee = try blockBuffer(of: description())
    }
}

private func blockBuffer(of bytes: [UInt8]) throws -> CMBlockBuffer {
    var buffer: CMBlockBuffer?
    try check(
        CMBlockBufferCreateWithMemoryBlock(
            allocator: nil, memoryBlock: nil, blockLength: bytes.count, blockAllocator: nil, customBlockSource: nil, offsetToData: 0,
            dataLength: bytes.count, flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &buffer))
    guard let buffer else { throw osStatusError(kCMFormatDescriptionBridgeError_AllocationFailed) }
    try bytes.withUnsafeBytes {
        try check(CMBlockBufferReplaceDataBytes(with: $0.baseAddress!, blockBuffer: buffer, offsetIntoDestination: 0, dataLength: bytes.count))
    }
    return buffer
}

/// A block buffer's bytes, which needn't be in one piece.
func bytes(of buffer: CMBlockBuffer) throws -> SampleDescriptionBytes {
    var bytes = [UInt8](repeating: 0, count: CMBlockBufferGetDataLength(buffer))
    if !bytes.isEmpty {
        try bytes.withUnsafeMutableBytes {
            try check(CMBlockBufferCopyDataBytes(buffer, atOffset: 0, dataLength: $0.count, destination: $0.baseAddress!))
        }
    }
    return SampleDescriptionBytes(bytes: bytes)
}

func bytes(_ data: UnsafePointer<UInt8>, _ size: Int) -> SampleDescriptionBytes {
    SampleDescriptionBytes(bytes: Array(UnsafeBufferPointer(start: data, count: max(size, 0))))
}

// MARK: - Swapping

/// The numbers of a description's first 16 bytes, each an offset and a
/// width.
private let headerNumbers = [(0, 4), (4, 4), (14, 2)]

/// Reverses the bytes of numbers; those past the end are left.
private func swap(_ data: UnsafeMutablePointer<UInt8>, _ size: Int, _ numbers: [(Int, Int)]) -> OSStatus {
    for (offset, width) in numbers where offset + width <= size {
        var bytes = UnsafeMutableBufferPointer(start: data + offset, count: width)
        bytes.reverse()
    }
    return noErr
}

/// A number in either order.
private func number(_ data: UnsafeMutablePointer<UInt8>, _ offset: Int, _ width: Int, isBig: Bool) -> Int {
    let bytes = (0..<width).map { data[offset + $0] }
    return (isBig ? bytes : bytes.reversed()).reduce(0) { $0 << 8 | Int($1) }
}

private func swapImage(_ data: UnsafeMutablePointer<UInt8>, _ size: Int) -> OSStatus {
    guard size >= 86 else { return kCMFormatDescriptionBridgeError_InvalidSerializedSampleDescription }
    return swap(
        data, size,
        headerNumbers + [
            (16, 2), (18, 2), (20, 4), (24, 4), (28, 4), (32, 2), (34, 2), (36, 4), (40, 4), (44, 4), (48, 2), (82, 2), (84, 2),
        ])
}

private func swapSound(_ data: UnsafeMutablePointer<UInt8>, _ size: Int, isBig: Bool) -> OSStatus {
    guard size >= 36 else { return kCMFormatDescriptionBridgeError_InvalidSerializedSampleDescription }
    var numbers = headerNumbers + [(16, 2), (18, 2), (20, 4), (24, 2), (26, 2), (28, 2), (30, 2), (32, 4)]
    switch number(data, 16, 2, isBig: isBig) {
    // ISO's first version has none of these, and no compression.
    case 1 where number(data, 28, 2, isBig: isBig) != 0: numbers += [(36, 4), (40, 4), (44, 4), (48, 4)]
    case 2: numbers += [(36, 4), (40, 8), (48, 4), (52, 4), (56, 4), (60, 4), (64, 4), (68, 4)]
    default: break
    }
    return swap(data, size, numbers)
}

private func swapText(_ data: UnsafeMutablePointer<UInt8>, _ size: Int, isBig: Bool) -> OSStatus {
    guard size >= 16 else { return noErr }
    let numbers: [(Int, Int)] =
        switch FourCharCode(number(data, 4, 4, isBig: isBig)) {
        case kCMTextFormatType_QTText:
            [(16, 4), (20, 4)] + stride(from: 24, to: 38, by: 2).map { ($0, 2) } + [(38, 4)] + [42, 44, 46, 50, 52, 54, 56].map { ($0, 2) }
        case kCMTextFormatType_3GText: [(16, 4), (26, 2), (28, 2), (30, 2), (32, 2), (34, 2), (36, 2), (38, 2)]
        default: []
        }
    return swap(data, size, headerNumbers + numbers)
}

private func swapTimeCode(_ data: UnsafeMutablePointer<UInt8>, _ size: Int) -> OSStatus {
    swap(data, size, size < 16 ? [] : headerNumbers + [(20, 4), (24, 4), (28, 4)])
}

private func swapClosedCaption(_ data: UnsafeMutablePointer<UInt8>, _ size: Int) -> OSStatus {
    size < 16 ? kCMFormatDescriptionBridgeError_InvalidParameter : swap(data, size, headerNumbers)
}

private func swapMetadata(_ data: UnsafeMutablePointer<UInt8>, _ size: Int) -> OSStatus {
    swap(data, size, size < 16 ? [] : headerNumbers)
}

/// Swaps an image description's numbers, but not its atoms', to the host's
/// order.
public func CMSwapBigEndianImageDescriptionToHost(_ imageDescriptionData: UnsafeMutablePointer<UInt8>, _ imageDescriptionSize: Int) -> OSStatus {
    swapImage(imageDescriptionData, imageDescriptionSize)
}

public func CMSwapHostEndianImageDescriptionToBig(_ imageDescriptionData: UnsafeMutablePointer<UInt8>, _ imageDescriptionSize: Int) -> OSStatus {
    swapImage(imageDescriptionData, imageDescriptionSize)
}

public func CMSwapBigEndianSoundDescriptionToHost(_ soundDescriptionData: UnsafeMutablePointer<UInt8>, _ soundDescriptionSize: Int) -> OSStatus {
    swapSound(soundDescriptionData, soundDescriptionSize, isBig: true)
}

public func CMSwapHostEndianSoundDescriptionToBig(_ soundDescriptionData: UnsafeMutablePointer<UInt8>, _ soundDescriptionSize: Int) -> OSStatus {
    swapSound(soundDescriptionData, soundDescriptionSize, isBig: false)
}

public func CMSwapBigEndianTextDescriptionToHost(_ textDescriptionData: UnsafeMutablePointer<UInt8>, _ textDescriptionSize: Int) -> OSStatus {
    swapText(textDescriptionData, textDescriptionSize, isBig: true)
}

public func CMSwapHostEndianTextDescriptionToBig(_ textDescriptionData: UnsafeMutablePointer<UInt8>, _ textDescriptionSize: Int) -> OSStatus {
    swapText(textDescriptionData, textDescriptionSize, isBig: false)
}

public func CMSwapBigEndianTimeCodeDescriptionToHost(
    _ timeCodeDescriptionData: UnsafeMutablePointer<UInt8>, _ timeCodeDescriptionSize: Int
) -> OSStatus {
    swapTimeCode(timeCodeDescriptionData, timeCodeDescriptionSize)
}

public func CMSwapHostEndianTimeCodeDescriptionToBig(
    _ timeCodeDescriptionData: UnsafeMutablePointer<UInt8>, _ timeCodeDescriptionSize: Int
) -> OSStatus {
    swapTimeCode(timeCodeDescriptionData, timeCodeDescriptionSize)
}

public func CMSwapBigEndianClosedCaptionDescriptionToHost(
    _ closedCaptionDescriptionData: UnsafeMutablePointer<UInt8>, _ closedCaptionDescriptionSize: Int
) -> OSStatus {
    swapClosedCaption(closedCaptionDescriptionData, closedCaptionDescriptionSize)
}

public func CMSwapHostEndianClosedCaptionDescriptionToBig(
    _ closedCaptionDescriptionData: UnsafeMutablePointer<UInt8>, _ closedCaptionDescriptionSize: Int
) -> OSStatus {
    swapClosedCaption(closedCaptionDescriptionData, closedCaptionDescriptionSize)
}

public func CMSwapBigEndianMetadataDescriptionToHost(
    _ metadataDescriptionData: UnsafeMutablePointer<UInt8>, _ metadataDescriptionSize: Int
) -> OSStatus {
    swapMetadata(metadataDescriptionData, metadataDescriptionSize)
}

public func CMSwapHostEndianMetadataDescriptionToBig(
    _ metadataDescriptionData: UnsafeMutablePointer<UInt8>, _ metadataDescriptionSize: Int
) -> OSStatus {
    swapMetadata(metadataDescriptionData, metadataDescriptionSize)
}
