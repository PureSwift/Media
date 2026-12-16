import CoreAudioTypes
import CoreVideo
import Dispatch
import Foundation

// Block buffers as Swift values: one that's shared and only read, and one
// that only its holder has, to write.

/// The attachments a block buffer has: none of its own.
public enum CMBlockBufferAttachmentKeyDefinitions: CMAttachmentKeyDefinitions {}

extension CMBlockBuffer {

    /// Another buffer of the same memory, with other pieces of it or the
    /// same.
    fileprivate func copy(_ pieces: [Piece]? = nil) -> CMBlockBuffer {
        let copy = CMBlockBuffer(pieces: pieces ?? self.pieces)
        copy.takeAttachments(of: self, all: true)
        return copy
    }

    /// Allocates what isn't yet.
    fileprivate func assured() -> CMBlockBuffer {
        precondition(CMBlockBufferAssureBlockMemory(self) == noErr, "the memory can't be allocated")
        return self
    }

    /// Whether a range's bytes are all in one block.
    fileprivate func isTogether(_ range: Range<Int>) -> Bool {
        pieces(in: range).count <= 1
    }
}

// MARK: - To read

/// Bytes in one or more blocks of memory, which no one changes: a copy of
/// it, or a part, shares them. A part's indices are those it had in the
/// whole, as a slice's are.
public struct CMReadOnlyDataBlockBuffer: Sendable {

    var buffer: CMBlockBuffer

    public private(set) var startIndex = 0

    /// Takes a buffer that nothing is to write to.
    public init(unsafeBlockBuffer: sending CMBlockBuffer) {
        buffer = unsafeBlockBuffer.assured()
    }

    init(sharing buffer: CMBlockBuffer) {
        self.buffer = buffer.assured()
    }

    /// No bytes yet. How many blocks are to come is of no use here.
    public init(subBlockCapacity: Int = 0) {
        buffer = CMBlockBuffer(pieces: [])
    }

    /// Takes a buffer's memory, once it's written.
    public init(_ source: consuming CMMutableDataBlockBuffer) {
        buffer = source.buffer.assured()
    }

    /// A copy of bytes.
    public init(_ data: Data) {
        self.init(subBlockCapacity: 1)
        guard !data.isEmpty else { return }
        let block = CMBlockBuffer.Block(zeroedCapacity: data.count)
        data.copyBytes(to: block.memory!.assumingMemoryBound(to: UInt8.self), count: data.count)
        buffer.append([CMBlockBuffer.Piece(block: block, offset: 0, length: data.count)])
    }

    /// A copy of bytes, a block for each region.
    public init(_ dispatchData: DispatchData) {
        self.init()
        for region in dispatchData.regions { buffer.append(Self(Data(region)).buffer.pieces) }
    }

    /// Calls `body` with the buffer, which it's not to change.
    public func withUnsafeBlockBuffer<R: ~Copyable>(_ body: (CMBlockBuffer) throws -> sending R) rethrows -> sending R {
        try body(buffer)
    }

    /// Whether its bytes are all in one block.
    public var isContiguous: Bool { buffer.pieces.count <= 1 }

    /// Calls `body` with the bytes if they're all in one block, and returns
    /// nil otherwise.
    public func withContiguousStorageIfAvailable<R>(_ body: (UnsafeRawBufferPointer) throws -> sending R) rethrows -> sending R? {
        guard isContiguous else { return nil }
        defer { withExtendedLifetime(buffer) {} }
        return try body(UnsafeRawBufferPointer(buffer.bytes(of: buffer.pieces.first)))
    }

    /// Adds another's memory after this one's, without copying it.
    public mutating func append(referenceOf other: CMReadOnlyDataBlockBuffer, optimizeDepth: Bool = true) {
        append(other.buffer.pieces)
    }

    public mutating func append(referenceOf other: consuming CMMutableDataBlockBuffer, optimizeDepth: Bool = true) {
        append(other.buffer.assured().pieces)
    }

    private mutating func append(_ pieces: [CMBlockBuffer.Piece]) {
        startIndex = 0
        if isKnownUniquelyReferenced(&buffer) { buffer.append(pieces) } else { buffer = buffer.copy(buffer.pieces + pieces) }
    }

    public static func + (a: CMReadOnlyDataBlockBuffer, b: CMReadOnlyDataBlockBuffer) -> CMReadOnlyDataBlockBuffer {
        CMReadOnlyDataBlockBuffer(sharing: CMBlockBuffer(pieces: a.buffer.pieces + b.buffer.pieces))
    }

    public static func + (a: CMReadOnlyDataBlockBuffer, b: consuming CMMutableDataBlockBuffer) -> CMReadOnlyDataBlockBuffer {
        a + CMReadOnlyDataBlockBuffer(b)
    }

    public static func += (lhs: inout CMReadOnlyDataBlockBuffer, rhs: CMReadOnlyDataBlockBuffer) {
        lhs.append(referenceOf: rhs)
    }

    public static func += (lhs: inout CMReadOnlyDataBlockBuffer, rhs: consuming CMMutableDataBlockBuffer) {
        lhs.append(referenceOf: rhs)
    }

    public typealias Attachments = CVAttachmentAccess<CMBlockBufferAttachmentKeyDefinitions>

    public var attachments: Attachments {
        _read { yield CVAttachmentAccess(buffer) }
        _modify {
            if !isKnownUniquelyReferenced(&buffer) { buffer = buffer.copy() }
            var attachments = Attachments(buffer)
            yield &attachments
        }
    }
}

extension CMBlockBuffer {

    /// A piece's bytes, which have to be allocated.
    fileprivate func bytes(of piece: Piece?) -> UnsafeMutableRawBufferPointer {
        guard let piece, let memory = piece.block.memory else { return UnsafeMutableRawBufferPointer(start: nil, count: 0) }
        return UnsafeMutableRawBufferPointer(start: memory + piece.offset, count: piece.length)
    }

    fileprivate func byte(at offset: Int) -> UnsafeMutablePointer<UInt8> {
        guard offset >= 0, let place = pointer(at: offset) ?? nil else { preconditionFailure("the index is out of range") }
        return place.pointer.assumingMemoryBound(to: UInt8.self)
    }
}

extension CMReadOnlyDataBlockBuffer: DataProtocol {

    public typealias Index = Int

    public typealias Indices = Range<Int>

    public typealias Regions = [BlockRegion]

    public typealias SubSequence = CMReadOnlyDataBlockBuffer

    public var isEmpty: Bool { count == 0 }

    public var count: Int { buffer.byteCount }

    public var endIndex: Int { startIndex + count }

    public var indices: Range<Int> { startIndex..<endIndex }

    /// The bytes in each block, by their indices here.
    public var regions: [BlockRegion] {
        var start = startIndex
        return buffer.pieces.map {
            defer { start += $0.length }
            return BlockRegion(piece: $0, startIndex: start)
        }
    }

    public subscript(position: Int) -> UInt8 { buffer.byte(at: position - startIndex).pointee }

    public subscript(range: Range<Int>) -> CMReadOnlyDataBlockBuffer {
        precondition(range.lowerBound >= startIndex && range.upperBound <= endIndex, "the range is out of bounds")
        var part = CMReadOnlyDataBlockBuffer(
            sharing: CMBlockBuffer(pieces: buffer.pieces(in: range.lowerBound - startIndex..<range.upperBound - startIndex)))
        part.startIndex = range.lowerBound
        return part
    }

    @_disfavoredOverload
    public func withContiguousStorageIfAvailable<R>(_ body: (UnsafeBufferPointer<UInt8>) throws -> R) rethrows -> R? {
        guard isContiguous else { return nil }
        return try withExtendedLifetime(buffer) {
            try body(UnsafeBufferPointer(buffer.bytes(of: buffer.pieces.first).assumingMemoryBound(to: UInt8.self)))
        }
    }

    /// The bytes in one block.
    public struct BlockRegion: DataProtocol, ContiguousBytes, Sendable {

        public typealias Index = Int

        public typealias Indices = Range<Int>

        public typealias Regions = CollectionOfOne<BlockRegion>

        private let block: CMBlockBuffer.Block

        private let offset: Int

        public let startIndex: Int

        public let count: Int

        init(piece: CMBlockBuffer.Piece, startIndex: Int) {
            block = piece.block
            offset = piece.offset
            count = piece.length
            self.startIndex = startIndex
        }

        public var endIndex: Int { startIndex + count }

        public var regions: CollectionOfOne<BlockRegion> { CollectionOfOne(self) }

        public subscript(position: Int) -> UInt8 {
            precondition((startIndex..<endIndex).contains(position), "the index is out of range")
            return withUnsafeBytes { $0[position - startIndex] }
        }

        public func withUnsafeBytes<ResultType>(_ body: (UnsafeRawBufferPointer) throws -> ResultType) rethrows -> ResultType {
            try withExtendedLifetime(block) { try body(UnsafeRawBufferPointer(start: block.memory.map { $0 + offset }, count: count)) }
        }

        public func withContiguousStorageIfAvailable<R>(_ body: (UnsafeBufferPointer<UInt8>) throws -> R) rethrows -> R? {
            try withUnsafeBytes { try body($0.assumingMemoryBound(to: UInt8.self)) }
        }
    }
}

// MARK: - To write

/// Bytes in one or more blocks of memory that only its holder has, to
/// write; `CMReadOnlyDataBlockBuffer` shares them once they're written.
/// They're 0 to begin with, and allocated when they're first used.
public struct CMMutableDataBlockBuffer: ~Copyable, Sendable {

    let buffer: CMBlockBuffer

    /// Where blocks made later come from.
    private let blockSource: BlockSource?

    /// Takes a buffer that nothing else is to use.
    public init(unsafeBlockBuffer: sending CMBlockBuffer) {
        buffer = unsafeBlockBuffer
        blockSource = nil
    }

    /// How blocks are allocated and freed.
    public struct BlockSource: Sendable {

        public var allocate: @Sendable (Int) -> UnsafeMutableRawBufferPointer

        public var deallocate: @Sendable (UnsafeMutableRawBufferPointer) -> Void

        public init(
            allocate: @escaping @Sendable (Int) -> UnsafeMutableRawBufferPointer,
            deallocate: @escaping @Sendable (UnsafeMutableRawBufferPointer) -> Void
        ) {
            self.allocate = allocate
            self.deallocate = deallocate
        }
    }

    public init(count: Int = 0, blockSource: BlockSource? = nil) {
        self.init(subBlockCapacity: 1, blockSource: blockSource)
        extend(by: count)
    }

    /// No bytes yet. How many blocks are to come is of no use here.
    public init(subBlockCapacity: Int, blockSource: BlockSource? = nil) {
        buffer = CMBlockBuffer(pieces: [])
        self.blockSource = blockSource
    }

    /// A copy of a list's buffers, each in a block of its own.
    public init(copying audioBuffers: UnsafePointer<AudioBufferList>, blockSource: BlockSource? = nil) {
        self.init(subBlockCapacity: 1, blockSource: blockSource)
        for audio in UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: audioBuffers)) {
            let start = count
            extend(by: Int(audio.mDataByteSize))
            replaceSubrange(start..<count, with: UnsafeRawBufferPointer(start: audio.mData, count: Int(audio.mDataByteSize)))
        }
    }

    /// Calls `body` with the buffer, which it's not to keep.
    public func withUnsafeBlockBuffer<R: ~Copyable>(_ body: (CMBlockBuffer) throws -> sending R) rethrows -> sending R {
        try body(buffer)
    }

    public var isEmpty: Bool { count == 0 }

    public var count: Int { buffer.byteCount }

    /// Whether its bytes are all in one block.
    public var isContiguous: Bool { buffer.pieces.count <= 1 }

    public func isRangeContiguous(_ range: Range<Int>) -> Bool { buffer.isTogether(range) }

    /// The bytes of a range, if the buffer is one block.
    private func contiguousBytes(_ range: Range<Int>?) -> UnsafeMutableRawBufferPointer? {
        guard isContiguous else { return nil }
        let range = checked(range ?? 0..<count)
        return UnsafeMutableRawBufferPointer(rebasing: buffer.assured().bytes(of: buffer.pieces.first)[range])
    }

    private func checked(_ range: Range<Int>) -> Range<Int> {
        precondition(range.lowerBound >= 0 && range.upperBound <= count, "the range is out of bounds")
        return range
    }

    /// Calls `body` with the bytes if the buffer is one block, and returns
    /// nil otherwise.
    public func withContiguousStorageIfAvailable<R>(
        in range: Range<Int>? = nil, _ body: (UnsafeRawBufferPointer) throws -> sending R
    ) rethrows -> sending R? {
        guard let bytes = contiguousBytes(range) else { return nil }
        return try body(UnsafeRawBufferPointer(bytes))
    }

    public mutating func withContiguousMutableStorageIfAvailable<R>(
        in range: Range<Int>? = nil, _ body: (UnsafeMutableRawBufferPointer) throws -> sending R
    ) rethrows -> sending R? {
        guard let bytes = contiguousBytes(range) else { return nil }
        return try body(bytes)
    }

    /// Calls `body` with the bytes in each block.
    public func withUnsafeBlockRegions<R>(
        _ body: ([CMReadOnlyDataBlockBuffer.BlockRegion]) throws -> sending R
    ) rethrows -> sending R {
        try body(CMReadOnlyDataBlockBuffer(sharing: buffer).regions)
    }

    public mutating func withUnsafeMutableBlockRegions<R>(_ body: ([BlockRegion]) throws -> sending R) rethrows -> sending R {
        var start = 0
        return try body(
            buffer.assured().pieces.map {
                defer { start += $0.length }
                return BlockRegion(piece: $0, startIndex: start)
            })
    }

    /// Copies a range's bytes to memory that's as big, or bigger.
    public func copyBytes<R>(to destination: UnsafeMutableRawBufferPointer, from range: R) where R: RangeExpression, R.Bound == Int {
        let range = checked(range.relative(to: 0..<count))
        precondition(destination.count >= range.count, "the destination is too small")
        guard !range.isEmpty else { return }
        buffer.assured().copy(range, to: destination.baseAddress!)
    }

    public func copyBytes(to destination: UnsafeMutableRawBufferPointer) {
        copyBytes(to: destination, from: 0..<count)
    }

    /// Adds another's memory, or some of it, after this one's, without
    /// copying it.
    public mutating func append(referenceOf other: consuming CMMutableDataBlockBuffer, range: Range<Int>? = nil, optimizeDepth: Bool = true) {
        buffer.append(other.buffer.pieces(in: other.checked(range ?? 0..<other.count)))
    }

    public static func += (lhs: inout CMMutableDataBlockBuffer, rhs: consuming CMMutableDataBlockBuffer) {
        lhs.append(referenceOf: rhs)
    }

    /// Adds a block of bytes at the end.
    public mutating func extend(by count: Int) {
        guard count > 0 else { return }
        let block: CMBlockBuffer.Block
        if let blockSource {
            block = CMBlockBuffer.Block(
                memory: nil, capacity: count,
                allocate: {
                    let memory = blockSource.allocate($0)
                    precondition(memory.count >= $0, "the block is too small")
                    return memory.baseAddress
                }, free: { blockSource.deallocate(UnsafeMutableRawBufferPointer(start: $0, count: $1)) })
        } else {
            block = CMBlockBuffer.Block(memory: nil, capacity: count, allocate: nil) { memory, _ in memory.deallocate() }
        }
        buffer.append([CMBlockBuffer.Piece(block: block, offset: 0, length: count)])
    }

    /// Writes as many bytes as the range has.
    public mutating func replaceSubrange(_ range: Range<Int>, with bytes: UnsafeRawBufferPointer) {
        precondition(bytes.count == checked(range).count, "there are more or fewer bytes than the range has")
        guard !range.isEmpty else { return }
        buffer.assured().write(range) { $0.copyMemory(from: bytes.baseAddress! + $1, byteCount: $2) }
    }

    public mutating func replaceAll(with bytes: UnsafeRawBufferPointer) {
        replaceSubrange(0..<count, with: bytes)
    }

    public mutating func replaceSubrange(_ range: Range<Int>, with bytes: some DataProtocol) {
        precondition(bytes.count == checked(range).count, "there are more or fewer bytes than the range has")
        var start = range.lowerBound
        for region in bytes.regions {
            region.withUnsafeBytes { replaceSubrange(start..<start + $0.count, with: $0) }
            start += region.count
        }
    }

    public mutating func replaceAll(with bytes: some DataProtocol) {
        replaceSubrange(0..<count, with: bytes)
    }

    public mutating func replaceSubrange(_ range: Range<Int>, repeating byte: UInt8) {
        guard !checked(range).isEmpty else { return }
        buffer.assured().write(range) { memory, _, count in _ = memory.initializeMemory(as: UInt8.self, repeating: byte, count: count) }
    }

    public mutating func replaceAll(repeating byte: UInt8) {
        replaceSubrange(0..<count, repeating: byte)
    }
}

extension CMMutableDataBlockBuffer {

    public typealias Index = Int

    public typealias Indices = Range<Int>

    public var startIndex: Int { 0 }

    public var endIndex: Int { count }

    public var indices: Indices { 0..<count }

    public subscript(position: Int) -> UInt8 {
        get { buffer.assured().byte(at: position).pointee }
        set { buffer.assured().byte(at: position).pointee = newValue }
    }

    /// The bytes in one block, to write.
    public struct BlockRegion: DataProtocol, ContiguousBytes, @unchecked Sendable {

        public typealias Index = Int

        public typealias Indices = Range<Int>

        public typealias Regions = CollectionOfOne<BlockRegion>

        private let block: CMBlockBuffer.Block

        private let offset: Int

        public let startIndex: Int

        public let count: Int

        init(piece: CMBlockBuffer.Piece, startIndex: Int) {
            block = piece.block
            offset = piece.offset
            count = piece.length
            self.startIndex = startIndex
        }

        public var endIndex: Int { startIndex + count }

        public var regions: CollectionOfOne<BlockRegion> { CollectionOfOne(self) }

        public subscript(position: Int) -> UInt8 {
            get {
                precondition((startIndex..<endIndex).contains(position), "the index is out of range")
                return withUnsafeBytes { $0[position - startIndex] }
            }
            nonmutating set {
                precondition((startIndex..<endIndex).contains(position), "the index is out of range")
                withUnsafeMutableBytes { $0[position - startIndex] = newValue }
            }
        }

        public func withUnsafeBytes<ResultType>(_ body: (UnsafeRawBufferPointer) throws -> ResultType) rethrows -> ResultType {
            try withUnsafeMutableBytes { try body(UnsafeRawBufferPointer($0)) }
        }

        public func withUnsafeMutableBytes<ResultType>(_ body: (UnsafeMutableRawBufferPointer) throws -> ResultType) rethrows -> ResultType {
            try withExtendedLifetime(block) { try body(UnsafeMutableRawBufferPointer(start: block.memory.map { $0 + offset }, count: count)) }
        }
    }

    public typealias Attachments = CVAttachmentAccess<CMBlockBufferAttachmentKeyDefinitions>

    public var attachments: Attachments {
        _read { yield CVAttachmentAccess(buffer) }
        _modify {
            var attachments = Attachments(buffer)
            yield &attachments
        }
    }

    /// Makes buffers whose memory is used again for others of the same size.
    public final class MemoryPool: Sendable {

        private let pool: CMMemoryPool

        public init(ageOutDuration: TimeInterval = 0.5) {
            pool = CMMemoryPoolCreate(options: [kCMMemoryPoolOption_AgeOutPeriod: NSNumber(value: ageOutDuration)] as NSDictionary)
        }

        /// A buffer whose bytes may be those of one that went.
        public func makeBlockBuffer(count: Int) -> CMMutableDataBlockBuffer {
            let allocator = CMMemoryPoolGetAllocator(pool)
            guard count > 0 else { return CMMutableDataBlockBuffer() }
            let block = CMBlockBuffer.Block(
                memory: nil, capacity: count, allocate: { CFAllocatorAllocate(allocator, $0, 0) },
                free: { memory, _ in CFAllocatorDeallocate(allocator, memory) })
            return CMMutableDataBlockBuffer(
                unsafeBlockBuffer: CMBlockBuffer(pieces: [CMBlockBuffer.Piece(block: block, offset: 0, length: count)]))
        }

        /// A copy of a list's buffers, one after another.
        public func makeBlockBuffer(copying audioBuffers: UnsafePointer<AudioBufferList>) -> CMMutableDataBlockBuffer {
            let list = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: audioBuffers))
            var buffer = makeBlockBuffer(count: list.reduce(0) { $0 + Int($1.mDataByteSize) })
            var start = 0
            for audio in list {
                let count = Int(audio.mDataByteSize)
                buffer.replaceSubrange(start..<start + count, with: UnsafeRawBufferPointer(start: audio.mData, count: count))
                start += count
            }
            return buffer
        }

        public func flush() {
            CMMemoryPoolFlush(pool)
        }
    }
}
