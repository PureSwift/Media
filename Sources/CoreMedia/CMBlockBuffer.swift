#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

/// Bytes, in one or more blocks of memory one after another: a sample's
/// coded picture, a run of PCM.
///
/// Unlike MediaCore's `BlockBuffer`, its bytes can be written, and its
/// memory need not be there yet: a block asked for without memory gets it
/// when `CMBlockBufferAssureBlockMemory` is called, and until then its
/// bytes can't be read. A buffer made by reference to another's bytes
/// shares their memory, so what is written through one shows in the other.
public final class CMBlockBuffer: @unchecked Sendable {

    /// A block of memory, which may not be allocated yet, and how it is
    /// freed.
    final class Block: @unchecked Sendable {

        private(set) var memory: UnsafeMutableRawPointer?

        let capacity: Int

        private let allocate: ((Int) -> UnsafeMutableRawPointer?)?

        private let free: ((UnsafeMutableRawPointer, Int) -> Void)?

        init(
            memory: UnsafeMutableRawPointer?,
            capacity: Int,
            allocate: ((Int) -> UnsafeMutableRawPointer?)?,
            free: ((UnsafeMutableRawPointer, Int) -> Void)?
        ) {
            self.memory = memory
            self.capacity = capacity
            self.allocate = allocate
            self.free = free
        }

        /// Its own memory, its bytes 0.
        convenience init(zeroedCapacity capacity: Int) {
            let memory = UnsafeMutableRawPointer.allocate(byteCount: max(capacity, 1), alignment: 16)
            memory.initializeMemory(as: UInt8.self, repeating: 0, count: capacity)
            self.init(memory: memory, capacity: capacity, allocate: nil) { memory, _ in memory.deallocate() }
        }

        /// Allocates the memory if it isn't yet; false if it can't be.
        func assure() -> Bool {
            if memory != nil { return true }
            if let allocate {
                memory = allocate(capacity)
            } else {
                let memory = UnsafeMutableRawPointer.allocate(byteCount: max(capacity, 1), alignment: 16)
                memory.initializeMemory(as: UInt8.self, repeating: 0, count: capacity)
                self.memory = memory
            }
            return memory != nil
        }

        deinit {
            if let memory { free?(memory, capacity) }
        }
    }

    /// Part of a block.
    struct Piece {
        let block: Block
        let offset: Int
        let length: Int
    }

    private(set) var pieces: [Piece]

    let attachmentTable = AttachmentTable()

    init(pieces: [Piece]) {
        self.pieces = pieces
    }

    /// How many bytes the buffer has.
    var byteCount: Int {
        pieces.reduce(0) { $0 + $1.length }
    }

    func append(_ pieces: [Piece]) {
        self.pieces.append(contentsOf: pieces)
    }

    /// The pieces of the bytes in a range, which must be in the buffer.
    func pieces(in range: Range<Int>) -> [Piece] {
        var result: [Piece] = []
        var start = 0
        for piece in pieces {
            let end = start + piece.length
            let lower = max(range.lowerBound, start), upper = min(range.upperBound, end)
            if lower < upper {
                result.append(Piece(block: piece.block, offset: piece.offset + lower - start, length: upper - lower))
            }
            start = end
            if start >= range.upperBound { break }
        }
        return result
    }

    /// Where the byte at `offset` is, and how many bytes follow it in its
    /// piece; nil past the end, or where the memory isn't there yet.
    func pointer(at offset: Int) -> (pointer: UnsafeMutableRawPointer, length: Int)?? {
        var start = 0
        for piece in pieces {
            if offset < start + piece.length {
                guard let memory = piece.block.memory else { return .some(nil) }
                return (memory + piece.offset + offset - start, start + piece.length - offset)
            }
            start += piece.length
        }
        return nil
    }

    /// Whether every block in a range has its memory.
    func isAllocated(_ range: Range<Int>) -> Bool {
        pieces(in: range).allSatisfy { $0.block.memory != nil }
    }

    /// Copies bytes in a range of the buffer, which must be there.
    func copy(_ range: Range<Int>, to destination: UnsafeMutableRawPointer) {
        var written = 0
        for piece in pieces(in: range) {
            (destination + written).copyMemory(from: piece.block.memory! + piece.offset, byteCount: piece.length)
            written += piece.length
        }
    }

    /// Writes bytes over a range of the buffer, which must be there.
    func write(_ range: Range<Int>, from source: (UnsafeMutableRawPointer, Int, Int) -> Void) {
        var read = 0
        for piece in pieces(in: range) {
            source(piece.block.memory! + piece.offset, read, piece.length)
            read += piece.length
        }
    }
}

public typealias CMBlockBufferFlags = UInt32

public let kCMBlockBufferAssureMemoryNowFlag: CMBlockBufferFlags = 1 << 0
public let kCMBlockBufferAlwaysCopyDataFlag: CMBlockBufferFlags = 1 << 1
public let kCMBlockBufferDontOptimizeDepthFlag: CMBlockBufferFlags = 1 << 2
public let kCMBlockBufferPermitEmptyReferenceFlag: CMBlockBufferFlags = 1 << 3

public let kCMBlockBufferNoErr: OSStatus = 0
public let kCMBlockBufferStructureAllocationFailedErr: OSStatus = -12700
public let kCMBlockBufferBlockAllocationFailedErr: OSStatus = -12701
public let kCMBlockBufferBadCustomBlockSourceErr: OSStatus = -12702
public let kCMBlockBufferBadOffsetParameterErr: OSStatus = -12703
public let kCMBlockBufferBadLengthParameterErr: OSStatus = -12704
public let kCMBlockBufferBadPointerParameterErr: OSStatus = -12705
public let kCMBlockBufferEmptyBBufErr: OSStatus = -12706
public let kCMBlockBufferUnallocatedBlockErr: OSStatus = -12707
public let kCMBlockBufferInsufficientSpaceErr: OSStatus = -12708

/// Where a block's memory comes from and goes, in place of the system's.
public struct CMBlockBufferCustomBlockSource: @unchecked Sendable {

    public var version: UInt32

    public var AllocateBlock: (@convention(c) (UnsafeMutableRawPointer?, Int) -> UnsafeMutableRawPointer?)?

    public var FreeBlock: (@convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer, Int) -> Void)?

    public var refCon: UnsafeMutableRawPointer?

    public init() {
        self.init(version: 0, AllocateBlock: nil, FreeBlock: nil, refCon: nil)
    }

    public init(
        version: UInt32,
        AllocateBlock: (@convention(c) (UnsafeMutableRawPointer?, Int) -> UnsafeMutableRawPointer?)?,
        FreeBlock: (@convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer, Int) -> Void)?,
        refCon: UnsafeMutableRawPointer?
    ) {
        self.version = version
        self.AllocateBlock = AllocateBlock
        self.FreeBlock = FreeBlock
        self.refCon = refCon
    }
}

public let kCMBlockBufferCustomBlockSourceVersion: UInt32 = 0

// MARK: - Making

/// A block: given memory, or memory to come, freed as the allocator or
/// source says.
private func block(
    memoryBlock: UnsafeMutableRawPointer?,
    blockLength: Int,
    blockAllocator: CFAllocator?,
    customBlockSource: UnsafePointer<CMBlockBufferCustomBlockSource>?
) -> CMBlockBuffer.Block {
    if let source = customBlockSource?.pointee {
        let context = UInt(bitPattern: source.refCon)
        return CMBlockBuffer.Block(
            memory: memoryBlock,
            capacity: blockLength,
            allocate: source.AllocateBlock.map { allocate in { allocate(UnsafeMutableRawPointer(bitPattern: context), $0) } },
            free: source.FreeBlock.map { free in { free(UnsafeMutableRawPointer(bitPattern: context), $0, $1) } }
        )
    }
    if let memoryBlock {
        // Given memory is the system allocator's, which frees it, unless
        // it's kCFAllocatorNull's, which doesn't.
        return CMBlockBuffer.Block(memory: memoryBlock, capacity: blockLength, allocate: nil) { memory, _ in
            CFAllocatorDeallocate(blockAllocator, memory)
        }
    }
    if let blockAllocator, blockAllocator !== kCFAllocatorNull {
        return CMBlockBuffer.Block(memory: nil, capacity: blockLength, allocate: blockAllocator.allocate) { memory, _ in
            blockAllocator.deallocate(memory)
        }
    }
    return CMBlockBuffer.Block(memory: nil, capacity: blockLength, allocate: nil) { memory, _ in memory.deallocate() }
}

/// A buffer of no bytes, to append to.
public func CMBlockBufferCreateEmpty(
    allocator structureAllocator: CFAllocator?,
    capacity subBlockCapacity: UInt32,
    flags: CMBlockBufferFlags,
    blockBufferOut: UnsafeMutablePointer<CMBlockBuffer?>
) -> OSStatus {
    blockBufferOut.pointee = CMBlockBuffer(pieces: [])
    return kCMBlockBufferNoErr
}

/// A buffer of `dataLength` bytes from `offsetToData` in a block of
/// `blockLength`: the memory given, or memory to come when it's assured,
/// or now with `kCMBlockBufferAssureMemoryNowFlag`.
public func CMBlockBufferCreateWithMemoryBlock(
    allocator structureAllocator: CFAllocator?,
    memoryBlock: UnsafeMutableRawPointer?,
    blockLength: Int,
    blockAllocator: CFAllocator?,
    customBlockSource: UnsafePointer<CMBlockBufferCustomBlockSource>?,
    offsetToData: Int,
    dataLength: Int,
    flags: CMBlockBufferFlags,
    blockBufferOut: UnsafeMutablePointer<CMBlockBuffer?>
) -> OSStatus {
    let buffer = CMBlockBuffer(pieces: [])
    let status = CMBlockBufferAppendMemoryBlock(
        buffer,
        memoryBlock: memoryBlock,
        length: blockLength,
        blockAllocator: blockAllocator,
        customBlockSource: customBlockSource,
        offsetToData: offsetToData,
        dataLength: dataLength,
        flags: flags
    )
    guard status == kCMBlockBufferNoErr else { return status }
    blockBufferOut.pointee = buffer
    return kCMBlockBufferNoErr
}

/// A buffer over another's bytes from `offsetToData`, `dataLength` of
/// them or, if that's 0, the rest.
public func CMBlockBufferCreateWithBufferReference(
    allocator structureAllocator: CFAllocator?,
    referenceBuffer bufferReference: CMBlockBuffer,
    offsetToData: Int,
    dataLength: Int,
    flags: CMBlockBufferFlags,
    blockBufferOut: UnsafeMutablePointer<CMBlockBuffer?>
) -> OSStatus {
    let buffer = CMBlockBuffer(pieces: [])
    let status = CMBlockBufferAppendBufferReference(
        buffer,
        targetBBuf: bufferReference,
        offsetToData: offsetToData,
        dataLength: dataLength,
        flags: flags
    )
    guard status == kCMBlockBufferNoErr else { return status }
    blockBufferOut.pointee = buffer
    return kCMBlockBufferNoErr
}

/// A buffer of another's bytes from `offsetToData`, `dataLength` of them
/// or, if that's 0, the rest, in one block: the same memory, if they're
/// in one already, else a copy.
public func CMBlockBufferCreateContiguous(
    allocator structureAllocator: CFAllocator?,
    sourceBuffer: CMBlockBuffer,
    blockAllocator: CFAllocator?,
    customBlockSource: UnsafePointer<CMBlockBufferCustomBlockSource>?,
    offsetToData: Int,
    dataLength: Int,
    flags: CMBlockBufferFlags,
    blockBufferOut: UnsafeMutablePointer<CMBlockBuffer?>
) -> OSStatus {
    let total = sourceBuffer.byteCount
    guard total > 0 else { return kCMBlockBufferEmptyBBufErr }
    guard offsetToData >= 0, offsetToData < total else { return kCMBlockBufferBadOffsetParameterErr }
    let length = dataLength == 0 ? total - offsetToData : dataLength
    guard length > 0, offsetToData + length <= total else { return kCMBlockBufferBadLengthParameterErr }
    let range = offsetToData..<offsetToData + length
    guard sourceBuffer.isAllocated(range) else { return kCMBlockBufferUnallocatedBlockErr }
    let pieces = sourceBuffer.pieces(in: range)
    if pieces.count == 1, flags & kCMBlockBufferAlwaysCopyDataFlag == 0 {
        blockBufferOut.pointee = CMBlockBuffer(pieces: pieces)
        return kCMBlockBufferNoErr
    }
    let copy = block(memoryBlock: nil, blockLength: length, blockAllocator: blockAllocator, customBlockSource: customBlockSource)
    guard copy.assure() else { return kCMBlockBufferBlockAllocationFailedErr }
    sourceBuffer.copy(range, to: copy.memory!)
    blockBufferOut.pointee = CMBlockBuffer(pieces: [CMBlockBuffer.Piece(block: copy, offset: 0, length: length)])
    return kCMBlockBufferNoErr
}

// MARK: - Appending

/// Adds `dataLength` bytes from `offsetToData` in a block of `length`: the
/// memory given, or memory to come.
public func CMBlockBufferAppendMemoryBlock(
    _ theBuffer: CMBlockBuffer,
    memoryBlock: UnsafeMutableRawPointer?,
    length blockLength: Int,
    blockAllocator: CFAllocator?,
    customBlockSource: UnsafePointer<CMBlockBufferCustomBlockSource>?,
    offsetToData: Int,
    dataLength: Int,
    flags: CMBlockBufferFlags
) -> OSStatus {
    guard blockLength > 0, offsetToData >= 0, dataLength > 0, offsetToData + dataLength <= blockLength else {
        return kCMBlockBufferBadLengthParameterErr
    }
    let block = block(memoryBlock: memoryBlock, blockLength: blockLength, blockAllocator: blockAllocator, customBlockSource: customBlockSource)
    if flags & kCMBlockBufferAssureMemoryNowFlag != 0, !block.assure() {
        return kCMBlockBufferBlockAllocationFailedErr
    }
    theBuffer.append([CMBlockBuffer.Piece(block: block, offset: offsetToData, length: dataLength)])
    return kCMBlockBufferNoErr
}

/// Adds another buffer's bytes from `offsetToData`, `dataLength` of them
/// or, if that's 0, the rest, sharing their memory.
public func CMBlockBufferAppendBufferReference(
    _ theBuffer: CMBlockBuffer,
    targetBBuf: CMBlockBuffer,
    offsetToData: Int,
    dataLength: Int,
    flags: CMBlockBufferFlags
) -> OSStatus {
    let total = targetBBuf.byteCount
    guard total > 0 else {
        return flags & kCMBlockBufferPermitEmptyReferenceFlag != 0 ? kCMBlockBufferBadLengthParameterErr : kCMBlockBufferEmptyBBufErr
    }
    guard offsetToData >= 0, offsetToData < total else { return kCMBlockBufferBadOffsetParameterErr }
    let length = dataLength == 0 ? total - offsetToData : dataLength
    guard length > 0, offsetToData + length <= total else { return kCMBlockBufferBadLengthParameterErr }
    theBuffer.append(targetBBuf.pieces(in: offsetToData..<offsetToData + length))
    return kCMBlockBufferNoErr
}

/// Allocates the memory of every block that hasn't it yet.
public func CMBlockBufferAssureBlockMemory(_ theBuffer: CMBlockBuffer) -> OSStatus {
    for piece in theBuffer.pieces where !piece.block.assure() {
        return kCMBlockBufferBlockAllocationFailedErr
    }
    return kCMBlockBufferNoErr
}

// MARK: - Bytes

/// Checks a range of bytes to read or write: in the buffer, and there.
private func check(_ buffer: CMBlockBuffer, offset: Int, length: Int) -> OSStatus {
    guard offset >= 0, length > 0, offset + length <= buffer.byteCount else { return kCMBlockBufferBadLengthParameterErr }
    guard buffer.isAllocated(offset..<offset + length) else { return kCMBlockBufferUnallocatedBlockErr }
    return kCMBlockBufferNoErr
}

/// Copies `dataLength` bytes from `offsetToData`.
public func CMBlockBufferCopyDataBytes(
    _ theSourceBuffer: CMBlockBuffer,
    atOffset offsetToData: Int,
    dataLength: Int,
    destination: UnsafeMutableRawPointer
) -> OSStatus {
    let status = check(theSourceBuffer, offset: offsetToData, length: dataLength)
    guard status == kCMBlockBufferNoErr else { return status }
    theSourceBuffer.copy(offsetToData..<offsetToData + dataLength, to: destination)
    return kCMBlockBufferNoErr
}

/// Writes `dataLength` bytes from `sourceBytes` over those from
/// `offsetIntoDestination`.
public func CMBlockBufferReplaceDataBytes(
    with sourceBytes: UnsafeRawPointer,
    blockBuffer destinationBuffer: CMBlockBuffer,
    offsetIntoDestination: Int,
    dataLength: Int
) -> OSStatus {
    guard offsetIntoDestination >= 0, offsetIntoDestination < destinationBuffer.byteCount else { return kCMBlockBufferBadOffsetParameterErr }
    let status = check(destinationBuffer, offset: offsetIntoDestination, length: dataLength)
    guard status == kCMBlockBufferNoErr else { return status }
    destinationBuffer.write(offsetIntoDestination..<offsetIntoDestination + dataLength) { target, read, count in
        target.copyMemory(from: sourceBytes + read, byteCount: count)
    }
    return kCMBlockBufferNoErr
}

/// Sets `dataLength` bytes from `offsetIntoDestination` to `fillByte`.
public func CMBlockBufferFillDataBytes(
    with fillByte: CChar,
    blockBuffer destinationBuffer: CMBlockBuffer,
    offsetIntoDestination: Int,
    dataLength: Int
) -> OSStatus {
    guard offsetIntoDestination >= 0, offsetIntoDestination < destinationBuffer.byteCount else { return kCMBlockBufferBadOffsetParameterErr }
    let status = check(destinationBuffer, offset: offsetIntoDestination, length: dataLength)
    guard status == kCMBlockBufferNoErr else { return status }
    destinationBuffer.write(offsetIntoDestination..<offsetIntoDestination + dataLength) { target, _, count in
        target.initializeMemory(as: CChar.self, repeating: fillByte, count: count)
    }
    return kCMBlockBufferNoErr
}

/// Where the byte at `offset` is, how many bytes follow it in the same
/// block, and how many the buffer has.
public func CMBlockBufferGetDataPointer(
    _ theBuffer: CMBlockBuffer,
    atOffset offset: Int,
    lengthAtOffsetOut: UnsafeMutablePointer<Int>?,
    totalLengthOut: UnsafeMutablePointer<Int>?,
    dataPointerOut: UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>?
) -> OSStatus {
    guard offset >= 0, let found = theBuffer.pointer(at: offset) else { return kCMBlockBufferBadOffsetParameterErr }
    guard let found else { return kCMBlockBufferUnallocatedBlockErr }
    lengthAtOffsetOut?.pointee = found.length
    totalLengthOut?.pointee = theBuffer.byteCount
    dataPointerOut?.pointee = found.pointer.assumingMemoryBound(to: CChar.self)
    return kCMBlockBufferNoErr
}

/// Where `length` bytes from `offset` are: in the buffer, if they're in
/// one block, else copied to `temporaryBlock`.
public func CMBlockBufferAccessDataBytes(
    _ theBuffer: CMBlockBuffer,
    atOffset offset: Int,
    length: Int,
    temporaryBlock: UnsafeMutableRawPointer,
    returnedPointerOut: UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>
) -> OSStatus {
    let status = check(theBuffer, offset: offset, length: length)
    guard status == kCMBlockBufferNoErr else { return status }
    if let found = theBuffer.pointer(at: offset) ?? nil, found.length >= length {
        returnedPointerOut.pointee = found.pointer.assumingMemoryBound(to: CChar.self)
    } else {
        theBuffer.copy(offset..<offset + length, to: temporaryBlock)
        returnedPointerOut.pointee = temporaryBlock.assumingMemoryBound(to: CChar.self)
    }
    return kCMBlockBufferNoErr
}

public func CMBlockBufferGetTypeID() -> CFTypeID {
    CFTypeID(bitPattern: ObjectIdentifier(CMBlockBuffer.self).hashValue)
}

public func CMBlockBufferGetDataLength(_ theBuffer: CMBlockBuffer) -> Int {
    theBuffer.byteCount
}

public func CMBlockBufferIsEmpty(_ theBuffer: CMBlockBuffer) -> Bool {
    theBuffer.pieces.isEmpty
}

/// Whether `length` bytes from `offset`, or if that's 0 the rest, are in
/// one block whose memory is there.
public func CMBlockBufferIsRangeContiguous(_ theBuffer: CMBlockBuffer, atOffset offset: Int, length: Int) -> Bool {
    let total = theBuffer.byteCount
    let length = length == 0 ? total - offset : length
    guard offset >= 0, length > 0, offset + length <= total else { return false }
    guard let found = theBuffer.pointer(at: offset) ?? nil else { return false }
    return found.length >= length
}

// MARK: - Swift

/// A buffer, or a range of one's bytes.
public protocol CMBlockBufferProtocol {

    /// The buffer whose bytes these are.
    var owner: CMBlockBuffer { get }

    /// Where in the owner these start.
    var startIndex: Int { get }

    var endIndex: Int { get }
}

extension CMBlockBufferProtocol {

    /// Which of the owner's bytes these are.
    var byteRange: Range<Int> { startIndex..<endIndex }
}

extension CMBlockBuffer: CMBlockBufferProtocol {

    public var owner: CMBlockBuffer { self }

    public var startIndex: Int { 0 }

    public var endIndex: Int { byteCount }

    public static var typeID: CFTypeID { CMBlockBufferGetTypeID() }

    /// Some of a buffer's bytes, sharing its memory.
    public struct Slice: CMBlockBufferProtocol, Sendable {

        public let owner: CMBlockBuffer

        public let startIndex: Int

        public let endIndex: Int

        init(owner: CMBlockBuffer, range: Range<Int>) {
            self.owner = owner
            startIndex = range.lowerBound
            endIndex = range.upperBound
        }
    }

    public typealias CustomBlockAllocator = (Int) -> UnsafeMutableRawPointer?

    public typealias CustomBlockDeallocator = (UnsafeMutableRawPointer, Int) -> Void

    public struct Flags: OptionSet, Sendable {

        public let rawValue: UInt32

        public init(rawValue: UInt32) {
            self.rawValue = rawValue
        }

        public static let assureMemoryNow = Flags(rawValue: kCMBlockBufferAssureMemoryNowFlag)
        public static let alwaysCopyData = Flags(rawValue: kCMBlockBufferAlwaysCopyDataFlag)
        public static let dontOptimizeDepth = Flags(rawValue: kCMBlockBufferDontOptimizeDepthFlag)
        public static let permitEmptyReference = Flags(rawValue: kCMBlockBufferPermitEmptyReferenceFlag)
    }

    /// The errors the buffer's methods throw: an `NSError` in
    /// `NSOSStatusErrorDomain` with the status as its code.
    public struct Error: Sendable {
        public static var structureAllocationFailed: NSError { status(kCMBlockBufferStructureAllocationFailedErr) }
        public static var blockAllocationFailed: NSError { status(kCMBlockBufferBlockAllocationFailedErr) }
        public static var badCustomBlockSource: NSError { status(kCMBlockBufferBadCustomBlockSourceErr) }
        public static var badOffsetParameter: NSError { status(kCMBlockBufferBadOffsetParameterErr) }
        public static var badLengthParameter: NSError { status(kCMBlockBufferBadLengthParameterErr) }
        public static var badPointerParameter: NSError { status(kCMBlockBufferBadPointerParameterErr) }
        public static var emptyBlockBuffer: NSError { status(kCMBlockBufferEmptyBBufErr) }
        public static var unallocatedBlock: NSError { status(kCMBlockBufferUnallocatedBlockErr) }
        public static var insufficientSpace: NSError { status(kCMBlockBufferInsufficientSpaceErr) }
    }

    // MARK: Making

    /// A buffer of no bytes, to append to.
    public convenience init(capacity: Int = 0, flags: Flags = []) throws {
        self.init(pieces: [])
    }

    /// A buffer of `length` bytes of new memory, or the part of it in
    /// `range`; the memory is there now only with `.assureMemoryNow`.
    public convenience init(length: Int, allocator: CFAllocator? = kCFAllocatorDefault, range: Range<Int>? = nil, flags: Flags = []) throws {
        self.init(pieces: [])
        try append(length: length, allocator: allocator, range: range, flags: flags)
    }

    /// A buffer over memory, which `deallocator` is given when the buffer
    /// goes.
    public convenience init(buffer: UnsafeMutableRawBufferPointer, deallocator: @escaping CustomBlockDeallocator, flags: Flags = []) throws {
        self.init(pieces: [])
        try append(buffer: buffer, deallocator: deallocator, flags: flags)
    }

    /// A buffer over memory the allocator frees: never, if it's
    /// `kCFAllocatorNull`.
    public convenience init(buffer: UnsafeMutableRawBufferPointer, allocator: CFAllocator? = kCFAllocatorDefault, flags: Flags = []) throws {
        self.init(pieces: [])
        try append(buffer: buffer, allocator: allocator, flags: flags)
    }

    public convenience init(
        buffer: Swift.Slice<UnsafeMutableRawBufferPointer>, allocator: CFAllocator? = kCFAllocatorDefault, flags: Flags = []
    ) throws {
        try self.init(buffer: UnsafeMutableRawBufferPointer(rebasing: buffer), allocator: allocator, flags: flags)
    }

    public convenience init(
        buffer: Swift.Slice<UnsafeMutableRawBufferPointer>, deallocator: @escaping CustomBlockDeallocator, flags: Flags = []
    ) throws {
        try self.init(buffer: UnsafeMutableRawBufferPointer(rebasing: buffer), deallocator: deallocator, flags: flags)
    }

    /// A buffer of `length` bytes, or the part of it in `range`, that
    /// closures allocate and free.
    public convenience init(
        length: Int, allocator: @escaping CustomBlockAllocator, deallocator: @escaping CustomBlockDeallocator, range: Range<Int>? = nil,
        flags: Flags = []
    ) throws {
        self.init(pieces: [])
        try append(length: length, allocator: allocator, deallocator: deallocator, range: range, flags: flags)
    }

    /// A buffer over another's bytes, sharing their memory.
    public convenience init<T: CMBlockBufferProtocol>(bufferReference: T, flags: Flags = []) throws {
        self.init(pieces: [])
        try append(bufferReference: bufferReference, flags: flags)
    }

    // MARK: Appending

    public func append(length: Int, allocator: CFAllocator? = kCFAllocatorDefault, range: Range<Int>? = nil, flags: Flags = []) throws {
        let range = range ?? 0..<length
        try check(
            CMBlockBufferAppendMemoryBlock(
                self, memoryBlock: nil, length: length, blockAllocator: allocator, customBlockSource: nil,
                offsetToData: range.lowerBound, dataLength: range.count, flags: flags.rawValue
            )
        )
    }

    public func append(buffer: UnsafeMutableRawBufferPointer, allocator: CFAllocator? = kCFAllocatorDefault, flags: Flags = []) throws {
        try check(
            CMBlockBufferAppendMemoryBlock(
                self, memoryBlock: buffer.baseAddress, length: buffer.count, blockAllocator: allocator, customBlockSource: nil,
                offsetToData: 0, dataLength: buffer.count, flags: flags.rawValue
            )
        )
    }

    public func append(buffer: UnsafeMutableRawBufferPointer, deallocator: @escaping CustomBlockDeallocator, flags: Flags = []) throws {
        guard let base = buffer.baseAddress, buffer.count > 0 else { throw Error.badLengthParameter }
        let block = Block(memory: base, capacity: buffer.count, allocate: nil, free: deallocator)
        append([Piece(block: block, offset: 0, length: buffer.count)])
    }

    public func append(
        buffer: Swift.Slice<UnsafeMutableRawBufferPointer>, allocator: CFAllocator? = kCFAllocatorDefault, flags: Flags = []
    ) throws {
        try append(buffer: UnsafeMutableRawBufferPointer(rebasing: buffer), allocator: allocator, flags: flags)
    }

    public func append(
        buffer: Swift.Slice<UnsafeMutableRawBufferPointer>, deallocator: @escaping CustomBlockDeallocator, flags: Flags = []
    ) throws {
        try append(buffer: UnsafeMutableRawBufferPointer(rebasing: buffer), deallocator: deallocator, flags: flags)
    }

    /// Adds `length` bytes, or the part of them in `range`, that closures
    /// allocate, when they're first needed, and free.
    public func append(
        length: Int, allocator: @escaping CustomBlockAllocator, deallocator: @escaping CustomBlockDeallocator, range: Range<Int>? = nil,
        flags: Flags = []
    ) throws {
        let range = range ?? 0..<length
        guard length > 0, range.lowerBound >= 0, range.upperBound <= length, !range.isEmpty else { throw Error.badLengthParameter }
        let block = Block(memory: nil, capacity: length, allocate: allocator, free: deallocator)
        if flags.contains(.assureMemoryNow), !block.assure() { throw Error.blockAllocationFailed }
        append([Piece(block: block, offset: range.lowerBound, length: range.count)])
    }

    public func append<T: CMBlockBufferProtocol>(bufferReference: T, flags: Flags = []) throws {
        let range = bufferReference.byteRange
        try check(
            CMBlockBufferAppendBufferReference(
                self, targetBBuf: bufferReference.owner, offsetToData: range.lowerBound, dataLength: range.count, flags: flags.rawValue
            )
        )
    }

    public func assureBlockMemory() throws {
        try check(CMBlockBufferAssureBlockMemory(self))
    }

    // MARK: Bytes

    public var isEmpty: Bool {
        CMBlockBufferIsEmpty(self)
    }

    /// The bytes from `offset` to the end of the block they're in.
    public func withUnsafeMutableBytes<R>(atOffset offset: Int = 0, _ body: (UnsafeMutableRawBufferPointer) throws -> R) throws -> R {
        var length = 0
        var pointer: UnsafeMutablePointer<CChar>?
        try check(CMBlockBufferGetDataPointer(self, atOffset: offset, lengthAtOffsetOut: &length, totalLengthOut: nil, dataPointerOut: &pointer))
        return try body(UnsafeMutableRawBufferPointer(start: pointer, count: length))
    }

    /// Throws a status that isn't success, as the overlay's methods do.
    func check(_ status: OSStatus) throws {
        guard status == kCMBlockBufferNoErr else { throw Error.status(status) }
    }
}

extension CMBlockBuffer.Error {

    static func status(_ status: OSStatus) -> NSError {
        NSError(domain: NSOSStatusErrorDomain, code: Int(status))
    }
}

extension CMBlockBufferProtocol {

    public var dataLength: Int { byteRange.count }

    /// Whether the bytes are in one block whose memory is there.
    public var isContiguous: Bool {
        CMBlockBufferIsRangeContiguous(owner, atOffset: byteRange.lowerBound, length: byteRange.count)
    }

    /// The bytes, in one piece: where they are, if they're in one block,
    /// else a copy.
    public func withContiguousStorage<R>(_ body: (UnsafeRawBufferPointer) throws -> R) throws -> R {
        let range = byteRange
        if isContiguous {
            return try owner.withUnsafeMutableBytes(atOffset: range.lowerBound) {
                try body(UnsafeRawBufferPointer(rebasing: $0[0..<range.count]))
            }
        }
        let copy = UnsafeMutableRawBufferPointer.allocate(byteCount: max(range.count, 1), alignment: 16)
        defer { copy.deallocate() }
        try copyDataBytes(to: copy)
        return try body(UnsafeRawBufferPointer(rebasing: copy[0..<range.count]))
    }

    public func dataBytes() throws -> Data {
        var data = Data(count: dataLength)
        try data.withUnsafeMutableBytes { try copyDataBytes(to: $0) }
        return data
    }

    public func copyDataBytes(to destination: UnsafeMutableRawBufferPointer) throws {
        guard let base = destination.baseAddress, destination.count >= dataLength else { throw CMBlockBuffer.Error.badLengthParameter }
        try owner.check(CMBlockBufferCopyDataBytes(owner, atOffset: byteRange.lowerBound, dataLength: dataLength, destination: base))
    }

    public func replaceDataBytes(with sourceBytes: UnsafeRawBufferPointer) throws {
        guard let base = sourceBytes.baseAddress else { throw CMBlockBuffer.Error.badPointerParameter }
        let length = min(sourceBytes.count, dataLength)
        try owner.check(
            CMBlockBufferReplaceDataBytes(with: base, blockBuffer: owner, offsetIntoDestination: byteRange.lowerBound, dataLength: length)
        )
    }

    public func fillDataBytes(with fillByte: UInt8) throws {
        try owner.check(
            CMBlockBufferFillDataBytes(
                with: CChar(bitPattern: fillByte), blockBuffer: owner, offsetIntoDestination: byteRange.lowerBound, dataLength: dataLength
            )
        )
    }

    /// The bytes in one block: the same memory, if they're in one already,
    /// else a copy.
    public func makeContiguous(allocator: CFAllocator? = kCFAllocatorDefault, flags: CMBlockBuffer.Flags = []) throws -> CMBlockBuffer {
        var result: CMBlockBuffer?
        try owner.check(
            CMBlockBufferCreateContiguous(
                allocator: nil, sourceBuffer: owner, blockAllocator: allocator, customBlockSource: nil,
                offsetToData: byteRange.lowerBound, dataLength: dataLength, flags: flags.rawValue, blockBufferOut: &result
            )
        )
        return result!
    }

    /// The bytes in one block: the same memory, if they're in one already,
    /// else a copy in a block that closures allocate and free.
    public func makeContiguous(
        allocator: @escaping CMBlockBuffer.CustomBlockAllocator, deallocator: @escaping CMBlockBuffer.CustomBlockDeallocator,
        flags: CMBlockBuffer.Flags = []
    ) throws -> CMBlockBuffer {
        if isContiguous, !flags.contains(.alwaysCopyData) { return try CMBlockBuffer(bufferReference: self) }
        let copy = try CMBlockBuffer(length: dataLength, allocator: allocator, deallocator: deallocator, flags: .assureMemoryNow)
        try copyDataBytes(to: UnsafeMutableRawBufferPointer(start: copy.pointer(at: 0)!!.pointer, count: dataLength))
        return copy
    }

    public subscript(bounds: Range<Int>) -> CMBlockBuffer.Slice {
        precondition(bounds.lowerBound >= 0 && bounds.upperBound <= dataLength, "range out of bounds")
        let start = byteRange.lowerBound
        return CMBlockBuffer.Slice(owner: owner, range: start + bounds.lowerBound..<start + bounds.upperBound)
    }

    public subscript(bounds: ClosedRange<Int>) -> CMBlockBuffer.Slice {
        self[bounds.lowerBound..<bounds.upperBound + 1]
    }

    public subscript(bounds: PartialRangeFrom<Int>) -> CMBlockBuffer.Slice {
        self[bounds.lowerBound..<dataLength]
    }

    public subscript(bounds: PartialRangeUpTo<Int>) -> CMBlockBuffer.Slice {
        self[0..<bounds.upperBound]
    }

    public subscript(bounds: PartialRangeThrough<Int>) -> CMBlockBuffer.Slice {
        self[0..<bounds.upperBound + 1]
    }

    public subscript(bounds: UnboundedRange) -> CMBlockBuffer.Slice {
        self[0..<dataLength]
    }
}
