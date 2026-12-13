import CoreMedia
import Foundation
import Testing

/// What a block buffer does, by Apple's CoreMedia on its platforms and by
/// this package's on Linux.
///
/// A block asked for without memory has none until it's assured, and its
/// bytes can't be read till then. A buffer made by reference shares the
/// memory of the one it refers to.
@Suite struct BlockBufferConformanceTests {

    /// A buffer of `length` new bytes, there now unless `later`.
    private func block(_ length: Int, later: Bool = false) throws -> CMBlockBuffer {
        var buffer: CMBlockBuffer?
        let status = CMBlockBufferCreateWithMemoryBlock(
            allocator: nil, memoryBlock: nil, blockLength: length, blockAllocator: nil, customBlockSource: nil,
            offsetToData: 0, dataLength: length, flags: later ? 0 : kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &buffer
        )
        #expect(status == kCMBlockBufferNoErr)
        return try #require(buffer)
    }

    private func bytes(_ buffer: CMBlockBuffer, at offset: Int = 0, _ count: Int) -> [UInt8]? {
        var bytes = [UInt8](repeating: 0xFF, count: count)
        guard CMBlockBufferCopyDataBytes(buffer, atOffset: offset, dataLength: count, destination: &bytes) == kCMBlockBufferNoErr else {
            return nil
        }
        return bytes
    }

    private func write(_ bytes: [UInt8], to buffer: CMBlockBuffer, at offset: Int) -> OSStatus {
        CMBlockBufferReplaceDataBytes(with: bytes, blockBuffer: buffer, offsetIntoDestination: offset, dataLength: bytes.count)
    }

    @Test func itsMemoryComesWhenItsAssured() throws {
        let buffer = try block(100, later: true)
        #expect(CMBlockBufferGetDataLength(buffer) == 100)
        #expect(!CMBlockBufferIsEmpty(buffer))
        #expect(!CMBlockBufferIsRangeContiguous(buffer, atOffset: 0, length: 0))
        var byte: UInt8 = 0
        #expect(CMBlockBufferCopyDataBytes(buffer, atOffset: 0, dataLength: 1, destination: &byte) == kCMBlockBufferUnallocatedBlockErr)
        #expect(CMBlockBufferGetDataPointer(buffer, atOffset: 0, lengthAtOffsetOut: nil, totalLengthOut: nil, dataPointerOut: nil)
            == kCMBlockBufferUnallocatedBlockErr)
        #expect(CMBlockBufferAssureBlockMemory(buffer) == kCMBlockBufferNoErr)
        #expect(CMBlockBufferIsRangeContiguous(buffer, atOffset: 0, length: 0))
        #expect(bytes(buffer, 4) == [0, 0, 0, 0])
    }

    @Test func itsBytesAreWrittenAndRead() throws {
        let buffer = try block(100)
        #expect(write([1, 2, 3, 4], to: buffer, at: 10) == kCMBlockBufferNoErr)
        #expect(bytes(buffer, at: 10, 4) == [1, 2, 3, 4])
        #expect(CMBlockBufferFillDataBytes(with: 7, blockBuffer: buffer, offsetIntoDestination: 1, dataLength: 2) == kCMBlockBufferNoErr)
        #expect(bytes(buffer, 4) == [0, 7, 7, 0])

        var length = 0, total = 0
        var pointer: UnsafeMutablePointer<CChar>?
        #expect(CMBlockBufferGetDataPointer(buffer, atOffset: 10, lengthAtOffsetOut: &length, totalLengthOut: &total, dataPointerOut: &pointer)
            == kCMBlockBufferNoErr)
        #expect(length == 90)
        #expect(total == 100)
        #expect(pointer?.pointee == 1)
    }

    @Test func itRefusesBytesItHasnt() throws {
        let buffer = try block(10)
        var four = [UInt8](repeating: 0, count: 4)
        #expect(CMBlockBufferCopyDataBytes(buffer, atOffset: 8, dataLength: 4, destination: &four) == kCMBlockBufferBadLengthParameterErr)
        #expect(CMBlockBufferCopyDataBytes(buffer, atOffset: 10, dataLength: 0, destination: &four) == kCMBlockBufferBadLengthParameterErr)
        #expect(write([1], to: buffer, at: 10) == kCMBlockBufferBadOffsetParameterErr)
        #expect(CMBlockBufferGetDataPointer(buffer, atOffset: 10, lengthAtOffsetOut: nil, totalLengthOut: nil, dataPointerOut: nil)
            == kCMBlockBufferBadOffsetParameterErr)

        var made: CMBlockBuffer?
        #expect(CMBlockBufferCreateWithMemoryBlock(
            allocator: nil, memoryBlock: nil, blockLength: 8, blockAllocator: nil, customBlockSource: nil,
            offsetToData: 4, dataLength: 8, flags: 0, blockBufferOut: &made
        ) == kCMBlockBufferBadLengthParameterErr)
        #expect(CMBlockBufferCreateWithMemoryBlock(
            allocator: nil, memoryBlock: nil, blockLength: 0, blockAllocator: nil, customBlockSource: nil,
            offsetToData: 0, dataLength: 0, flags: 0, blockBufferOut: &made
        ) == kCMBlockBufferBadLengthParameterErr)
    }

    @Test func itJoinsBlocksAndReferences() throws {
        let target = try block(100)
        #expect(write([1, 2, 3, 4], to: target, at: 10) == kCMBlockBufferNoErr)
        let memory = UnsafeMutableRawPointer.allocate(byteCount: 6, alignment: 1)
        defer { memory.deallocate() }
        memory.copyMemory(from: [UInt8]([10, 11, 12, 13, 14, 15]), byteCount: 6)

        var made: CMBlockBuffer?
        #expect(CMBlockBufferCreateEmpty(allocator: nil, capacity: 0, flags: 0, blockBufferOut: &made) == kCMBlockBufferNoErr)
        let joined = try #require(made)
        #expect(CMBlockBufferIsEmpty(joined))
        #expect(CMBlockBufferGetDataLength(joined) == 0)
        #expect(CMBlockBufferAppendMemoryBlock(
            joined, memoryBlock: memory, length: 6, blockAllocator: kCFAllocatorNull, customBlockSource: nil,
            offsetToData: 1, dataLength: 4, flags: 0
        ) == kCMBlockBufferNoErr)
        #expect(CMBlockBufferAppendBufferReference(joined, targetBBuf: target, offsetToData: 10, dataLength: 4, flags: 0) == kCMBlockBufferNoErr)

        #expect(CMBlockBufferGetDataLength(joined) == 8)
        #expect(bytes(joined, 8) == [11, 12, 13, 14, 1, 2, 3, 4])
        #expect(!CMBlockBufferIsRangeContiguous(joined, atOffset: 0, length: 0))
        #expect(CMBlockBufferIsRangeContiguous(joined, atOffset: 0, length: 4))
        #expect(!CMBlockBufferIsRangeContiguous(joined, atOffset: 2, length: 4))
        var length = 0
        #expect(CMBlockBufferGetDataPointer(joined, atOffset: 5, lengthAtOffsetOut: &length, totalLengthOut: nil, dataPointerOut: nil)
            == kCMBlockBufferNoErr)
        #expect(length == 3)

        // What's written through a reference shows in what it refers to.
        #expect(write([99], to: joined, at: 4) == kCMBlockBufferNoErr)
        #expect(bytes(target, at: 10, 1) == [99])
    }

    @Test func aReferenceRunsToTheEndUnlessToldHowLong() throws {
        let target = try block(10)
        var made: CMBlockBuffer?
        #expect(CMBlockBufferCreateEmpty(allocator: nil, capacity: 0, flags: 0, blockBufferOut: &made) == kCMBlockBufferNoErr)
        let buffer = try #require(made)
        #expect(CMBlockBufferAppendBufferReference(buffer, targetBBuf: target, offsetToData: 4, dataLength: 0, flags: 0) == kCMBlockBufferNoErr)
        #expect(CMBlockBufferGetDataLength(buffer) == 6)
        #expect(CMBlockBufferAppendBufferReference(buffer, targetBBuf: target, offsetToData: 8, dataLength: 4, flags: 0)
            == kCMBlockBufferBadLengthParameterErr)
        #expect(CMBlockBufferAppendBufferReference(buffer, targetBBuf: target, offsetToData: 11, dataLength: 0, flags: 0)
            == kCMBlockBufferBadOffsetParameterErr)

        var reference: CMBlockBuffer?
        #expect(CMBlockBufferCreateWithBufferReference(
            allocator: nil, referenceBuffer: target, offsetToData: 2, dataLength: 0, flags: 0, blockBufferOut: &reference
        ) == kCMBlockBufferNoErr)
        #expect(reference.map(CMBlockBufferGetDataLength) == 8)

        var empty: CMBlockBuffer?
        #expect(CMBlockBufferCreateEmpty(allocator: nil, capacity: 0, flags: 0, blockBufferOut: &empty) == kCMBlockBufferNoErr)
        #expect(CMBlockBufferCreateWithBufferReference(
            allocator: nil, referenceBuffer: try #require(empty), offsetToData: 0, dataLength: 0, flags: 0, blockBufferOut: &reference
        ) == kCMBlockBufferEmptyBBufErr)
    }

    @Test func aContiguousBufferCopiesOnlyWhatIsntAlready() throws {
        let target = try block(10)
        var made: CMBlockBuffer?
        #expect(CMBlockBufferCreateEmpty(allocator: nil, capacity: 0, flags: 0, blockBufferOut: &made) == kCMBlockBufferNoErr)
        let split = try #require(made)
        #expect(CMBlockBufferAppendBufferReference(split, targetBBuf: target, offsetToData: 0, dataLength: 3, flags: 0) == kCMBlockBufferNoErr)
        #expect(CMBlockBufferAppendBufferReference(split, targetBBuf: target, offsetToData: 5, dataLength: 3, flags: 0) == kCMBlockBufferNoErr)

        var copied: CMBlockBuffer?
        #expect(CMBlockBufferCreateContiguous(
            allocator: nil, sourceBuffer: split, blockAllocator: nil, customBlockSource: nil, offsetToData: 0, dataLength: 0,
            flags: 0, blockBufferOut: &copied
        ) == kCMBlockBufferNoErr)
        var shared: CMBlockBuffer?
        #expect(CMBlockBufferCreateContiguous(
            allocator: nil, sourceBuffer: target, blockAllocator: nil, customBlockSource: nil, offsetToData: 0, dataLength: 0,
            flags: 0, blockBufferOut: &shared
        ) == kCMBlockBufferNoErr)
        let copy = try #require(copied), same = try #require(shared)
        #expect(CMBlockBufferGetDataLength(copy) == 6)
        #expect(CMBlockBufferIsRangeContiguous(copy, atOffset: 0, length: 0))

        #expect(write([42], to: target, at: 0) == kCMBlockBufferNoErr)
        #expect(bytes(same, 1) == [42])
        #expect(bytes(copy, 1) == [0])

        var temporary = [UInt8](repeating: 0, count: 8)
        var pointer: UnsafeMutablePointer<CChar>?
        let base = temporary.withUnsafeMutableBytes { UInt(bitPattern: $0.baseAddress) }
        #expect(CMBlockBufferAccessDataBytes(split, atOffset: 1, length: 4, temporaryBlock: &temporary, returnedPointerOut: &pointer)
            == kCMBlockBufferNoErr)
        #expect(UInt(bitPattern: pointer) == base)
        #expect(CMBlockBufferAccessDataBytes(split, atOffset: 0, length: 2, temporaryBlock: &temporary, returnedPointerOut: &pointer)
            == kCMBlockBufferNoErr)
        #expect(UInt(bitPattern: pointer) != base)
    }

    @Test func itsSwiftMethodsDoTheSame() throws {
        let unassured = try CMBlockBuffer(length: 4)
        #expect(throws: (any Error).self) { try unassured.dataBytes() }
        do { _ = try unassured.dataBytes() } catch { #expect((error as NSError).code == Int(kCMBlockBufferUnallocatedBlockErr)) }

        let buffer = try CMBlockBuffer(length: 8, flags: .assureMemoryNow)
        #expect(buffer.dataLength == 8)
        #expect(!buffer.isEmpty)
        try buffer.withUnsafeMutableBytes { $0[0] = 5 }
        try [UInt8]([1, 2]).withUnsafeBytes { try buffer[2..<4].replaceDataBytes(with: $0) }
        #expect(Array(try buffer.dataBytes()) == [5, 0, 1, 2, 0, 0, 0, 0])

        let joined = try CMBlockBuffer()
        #expect(joined.isEmpty)
        try joined.append(bufferReference: buffer[1..<4])
        try joined.append(bufferReference: buffer[6...])
        #expect(joined.dataLength == 5)
        #expect(!joined.isContiguous)
        try joined.withUnsafeMutableBytes(atOffset: 1) { #expect($0.count == 2) }
        try joined.withContiguousStorage { #expect(Array($0) == [0, 1, 2, 0, 0]) }
        let contiguous = try joined.makeContiguous()
        #expect(contiguous.isContiguous)
        #expect(Array(try contiguous.dataBytes()) == [0, 1, 2, 0, 0])
        #expect(CMBlockBuffer.Error.badOffsetParameter.code == Int(kCMBlockBufferBadOffsetParameterErr))
        #expect(CMBlockBuffer.Error.badOffsetParameter.domain == NSOSStatusErrorDomain)
    }
}
