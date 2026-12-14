import CoreVideo
import Foundation
import Testing

/// What a pixel buffer does, by Apple's CoreVideo on its platforms and by
/// this package's on Linux.
///
/// Apple's rows are a multiple of 64 bytes, or of a larger alignment asked
/// for; its pixels can be reached only while the buffer is locked; and a
/// new buffer's bytes are 0.
@Suite struct PixelBufferConformanceTests {

    private func make(_ width: Int, _ height: Int, _ format: OSType, _ attributes: CFDictionary? = nil) throws -> CVPixelBuffer {
        var buffer: CVPixelBuffer?
        #expect(CVPixelBufferCreate(kCFAllocatorDefault, width, height, format, attributes, &buffer) == kCVReturnSuccess)
        return try #require(buffer)
    }

    @Test func itsRowsAreAMultipleOf64Bytes() throws {
        let buffer = try make(100, 50, kCVPixelFormatType_32BGRA)
        #expect(CVPixelBufferGetWidth(buffer) == 100)
        #expect(CVPixelBufferGetHeight(buffer) == 50)
        #expect(CVPixelBufferGetPixelFormatType(buffer) == kCVPixelFormatType_32BGRA)
        #expect(!CVPixelBufferIsPlanar(buffer))
        #expect(CVPixelBufferGetPlaneCount(buffer) == 0)
        #expect(CVPixelBufferGetBytesPerRow(buffer) == 448)
        #expect(CVPixelBufferGetDataSize(buffer) == 448 * 50)
        #expect(CVPixelBufferGetBytesPerRow(try make(1, 1, kCVPixelFormatType_32BGRA)) == 64)
        #expect(CVImageBufferGetEncodedSize(buffer) == CGSize(width: 100, height: 50))
        #expect(CVImageBufferGetCleanRect(buffer) == CGRect(x: 0, y: 0, width: 100, height: 50))
    }

    @Test func itsRowsAlignAsAsked() throws {
        let attributes: (Int) -> CFDictionary = { [kCVPixelBufferBytesPerRowAlignmentKey: $0] as CFDictionary }
        #expect(CVPixelBufferGetBytesPerRow(try make(100, 50, kCVPixelFormatType_32BGRA, attributes(16))) == 448)
        #expect(CVPixelBufferGetBytesPerRow(try make(100, 50, kCVPixelFormatType_32BGRA, attributes(256))) == 512)
    }

    @Test func itsPixelsAreThereOnlyWhileItsLocked() throws {
        let buffer = try make(100, 50, kCVPixelFormatType_32BGRA)
        #expect(CVPixelBufferGetBaseAddress(buffer) == nil)
        #expect(CVPixelBufferLockBaseAddress(buffer, []) == kCVReturnSuccess)
        let base = try #require(CVPixelBufferGetBaseAddress(buffer))
        // Apple's new buffers aren't cleared: memory freed before may come
        // back as it was. Only that the pixels are there to write and read.
        base.storeBytes(of: 0x5A, toByteOffset: 448 * 50 - 1, as: UInt8.self)
        #expect(base.load(fromByteOffset: 448 * 50 - 1, as: UInt8.self) == 0x5A)
        #expect(CVPixelBufferUnlockBaseAddress(buffer, []) == kCVReturnSuccess)
        #expect(CVPixelBufferGetBaseAddress(buffer) == nil)
    }

    @Test func itsLocksNest() throws {
        let buffer = try make(8, 8, kCVPixelFormatType_32BGRA)
        #expect(CVPixelBufferLockBaseAddress(buffer, .readOnly) == kCVReturnSuccess)
        #expect(CVPixelBufferLockBaseAddress(buffer, .readOnly) == kCVReturnSuccess)
        #expect(CVPixelBufferUnlockBaseAddress(buffer, .readOnly) == kCVReturnSuccess)
        #expect(CVPixelBufferGetBaseAddress(buffer) != nil)
        #expect(CVPixelBufferUnlockBaseAddress(buffer, .readOnly) == kCVReturnSuccess)
        #expect(CVPixelBufferUnlockBaseAddress(buffer, .readOnly) == kCVReturnError)
    }

    @Test func itHoldsBiPlanarYUV() throws {
        let buffer = try make(101, 51, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange)
        #expect(CVPixelBufferIsPlanar(buffer))
        #expect(CVPixelBufferGetPlaneCount(buffer) == 2)
        #expect(CVPixelBufferGetWidthOfPlane(buffer, 0) == 101)
        #expect(CVPixelBufferGetHeightOfPlane(buffer, 0) == 51)
        #expect(CVPixelBufferGetWidthOfPlane(buffer, 1) == 51)
        #expect(CVPixelBufferGetHeightOfPlane(buffer, 1) == 26)
        #expect(CVPixelBufferGetBytesPerRowOfPlane(buffer, 0) == 128)
        #expect(CVPixelBufferGetBytesPerRowOfPlane(buffer, 1) == 128)
        #expect(CVPixelBufferGetBaseAddressOfPlane(buffer, 0) == nil)

        #expect(CVPixelBufferLockBaseAddress(buffer, []) == kCVReturnSuccess)
        defer { _ = CVPixelBufferUnlockBaseAddress(buffer, []) }
        let luma = try #require(CVPixelBufferGetBaseAddressOfPlane(buffer, 0))
        let chroma = try #require(CVPixelBufferGetBaseAddressOfPlane(buffer, 1))
        #expect(chroma - luma >= 128 * 51)
        // Not cleared on Apple's, as with single planes: only that each
        // plane's pixels are there to write and read.
        luma.storeBytes(of: 0x5A, toByteOffset: 128 * 51 - 1, as: UInt8.self)
        chroma.storeBytes(of: 0xA5, toByteOffset: 128 * 26 - 1, as: UInt8.self)
        #expect(luma.load(fromByteOffset: 128 * 51 - 1, as: UInt8.self) == 0x5A)
        #expect(chroma.load(fromByteOffset: 128 * 26 - 1, as: UInt8.self) == 0xA5)
    }

    @Test func itHoldsPlanarAndTenBitYUV() throws {
        let planar = try make(101, 51, kCVPixelFormatType_420YpCbCr8Planar)
        #expect(CVPixelBufferGetPlaneCount(planar) == 3)
        #expect(CVPixelBufferGetBytesPerRowOfPlane(planar, 0) == 128)
        #expect(CVPixelBufferGetBytesPerRowOfPlane(planar, 1) == 64)
        #expect(CVPixelBufferGetBytesPerRowOfPlane(planar, 2) == 64)

        let tenBit = try make(100, 50, kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange)
        #expect(CVPixelBufferGetPlaneCount(tenBit) == 2)
        #expect(CVPixelBufferGetBytesPerRowOfPlane(tenBit, 0) == 256)
        #expect(CVPixelBufferGetHeightOfPlane(tenBit, 1) == 25)

        let gray = try make(10, 10, kCVPixelFormatType_OneComponent8)
        #expect(!CVPixelBufferIsPlanar(gray))
        #expect(CVPixelBufferGetBytesPerRow(gray) == 64)
    }

    @Test func itRefusesWhatItCantMake() {
        var buffer: CVPixelBuffer?
        #expect(CVPixelBufferCreate(nil, 0, 10, kCVPixelFormatType_32BGRA, nil, &buffer) == kCVReturnInvalidArgument)
        #expect(CVPixelBufferCreate(nil, 10, 10, 0x6162_6364, nil, &buffer) == kCVReturnInvalidPixelFormat)
        #expect(buffer == nil)
    }

    @Test func itHoldsPixelsItIsGivenUntilItGoes() throws {
        final class Count { var releases = 0 }
        let count = Count()
        let memory = UnsafeMutableRawPointer.allocate(byteCount: 400 * 50, alignment: 16)
        defer { memory.deallocate() }
        do {
            var made: CVPixelBuffer?
            let status = CVPixelBufferCreateWithBytes(
                nil, 100, 50, kCVPixelFormatType_32BGRA, memory, 400,
                { context, _ in Unmanaged<Count>.fromOpaque(context!).takeUnretainedValue().releases += 1 },
                Unmanaged.passUnretained(count).toOpaque(), nil, &made
            )
            #expect(status == kCVReturnSuccess)
            let buffer = try #require(made)
            #expect(CVPixelBufferGetBytesPerRow(buffer) == 400)
            #expect(CVPixelBufferGetDataSize(buffer) == 400 * 50)
            #expect(CVPixelBufferGetBaseAddress(buffer) == nil)
            #expect(CVPixelBufferLockBaseAddress(buffer, []) == kCVReturnSuccess)
            #expect(CVPixelBufferGetBaseAddress(buffer) == memory)
            #expect(CVPixelBufferUnlockBaseAddress(buffer, []) == kCVReturnSuccess)
            #expect(count.releases == 0)
        }
        #expect(count.releases == 1)
    }

    @Test func itHoldsPlanesItIsGiven() throws {
        let luma = UnsafeMutableRawPointer.allocate(byteCount: 128 * 50, alignment: 16)
        let chroma = UnsafeMutableRawPointer.allocate(byteCount: 128 * 25, alignment: 16)
        defer {
            luma.deallocate()
            chroma.deallocate()
        }
        var bases: [UnsafeMutableRawPointer?] = [luma, chroma]
        var widths = [100, 50], heights = [50, 25], rows = [128, 128]
        var made: CVPixelBuffer?
        let status = CVPixelBufferCreateWithPlanarBytes(
            nil, 100, 50, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, nil, 0, 2, &bases, &widths, &heights, &rows,
            nil, nil, nil, &made
        )
        #expect(status == kCVReturnSuccess)
        let buffer = try #require(made)
        #expect(CVPixelBufferGetPlaneCount(buffer) == 2)
        #expect(CVPixelBufferGetBytesPerRowOfPlane(buffer, 1) == 128)
        #expect(CVPixelBufferGetDataSize(buffer) == 0)
        #expect(CVPixelBufferLockBaseAddress(buffer, []) == kCVReturnSuccess)
        #expect(CVPixelBufferGetBaseAddressOfPlane(buffer, 0) == luma)
        #expect(CVPixelBufferGetBaseAddressOfPlane(buffer, 1) == chroma)
        #expect(CVPixelBufferUnlockBaseAddress(buffer, []) == kCVReturnSuccess)
    }

    @Test func aPoolMakesBuffersItsAttributesSay() throws {
        var pool: CVPixelBufferPool?
        let attributes = [
            kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey: 64, kCVPixelBufferHeightKey: 32,
        ] as CFDictionary
        #expect(CVPixelBufferPoolCreate(nil, nil, attributes, &pool) == kCVReturnSuccess)
        let made = try #require(pool)
        for _ in 0..<2 {
            var buffer: CVPixelBuffer?
            #expect(CVPixelBufferPoolCreatePixelBuffer(nil, made, &buffer) == kCVReturnSuccess)
            let pixels = try #require(buffer)
            #expect(CVPixelBufferGetWidth(pixels) == 64)
            #expect(CVPixelBufferGetHeight(pixels) == 32)
            #expect(CVPixelBufferGetBytesPerRow(pixels) == 256)
            #expect(CVPixelBufferGetPixelFormatType(pixels) == kCVPixelFormatType_32BGRA)
        }
        let given = CVPixelBufferPoolGetPixelBufferAttributes(made) as? [String: Any]
        #expect(given?["Width"] as? Int == 64)
        #expect(CVPixelBufferPoolGetAttributes(made) == nil)
    }

    @Test func aPoolMustBeToldWhatToMake() {
        var pool: CVPixelBufferPool?
        let noSize = [kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_32BGRA] as CFDictionary
        #expect(CVPixelBufferPoolCreate(nil, nil, noSize, &pool) == kCVReturnInvalidPixelBufferAttributes)
        #expect(CVPixelBufferPoolCreate(nil, nil, nil, &pool) == kCVReturnInvalidPixelBufferAttributes)
    }

    @Test func itsAttachmentsKeepTheirMode() throws {
        let buffer = try make(16, 16, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange)
        #expect((CVBufferCopyAttachments(buffer, .shouldPropagate) as? [String: Any])?.isEmpty == true)
        CVBufferSetAttachment(buffer, kCVImageBufferYCbCrMatrixKey, kCVImageBufferYCbCrMatrix_ITU_R_709_2, .shouldPropagate)
        CVBufferSetAttachment(buffer, kCVImageBufferColorPrimariesKey, kCVImageBufferColorPrimaries_ITU_R_709_2, .shouldNotPropagate)

        var mode = CVAttachmentMode.shouldPropagate
        #expect(CVBufferCopyAttachment(buffer, kCVImageBufferColorPrimariesKey, &mode) as? String == "ITU_R_709_2")
        #expect(mode == .shouldNotPropagate)
        #expect(CVBufferCopyAttachment(buffer, kCVImageBufferYCbCrMatrixKey, &mode) as? String == "ITU_R_709_2")
        #expect(mode == .shouldPropagate)
        #expect(CVBufferHasAttachment(buffer, kCVImageBufferYCbCrMatrixKey))
        let propagated = CVBufferCopyAttachments(buffer, .shouldPropagate) as? [String: Any]
        #expect(propagated?.keys.sorted() == ["CVImageBufferYCbCrMatrix"])

        let other = try make(16, 16, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange)
        CVBufferPropagateAttachments(buffer, other)
        #expect(CVBufferHasAttachment(other, kCVImageBufferYCbCrMatrixKey))
        #expect(!CVBufferHasAttachment(other, kCVImageBufferColorPrimariesKey))

        CVBufferRemoveAttachment(buffer, kCVImageBufferYCbCrMatrixKey)
        #expect(CVBufferCopyAttachment(buffer, kCVImageBufferYCbCrMatrixKey, nil) == nil)
        CVBufferRemoveAllAttachments(buffer)
        #expect(!CVBufferHasAttachment(buffer, kCVImageBufferColorPrimariesKey))
    }

    @Test func itsKeysAreApples() {
        #expect(kCVPixelBufferPixelFormatTypeKey as String == "PixelFormatType")
        #expect(kCVPixelBufferWidthKey as String == "Width")
        #expect(kCVImageBufferYCbCrMatrixKey as String == "CVImageBufferYCbCrMatrix")
        #expect(kCVImageBufferTransferFunction_sRGB as String == "IEC_sRGB")
        #expect(kCVPixelFormatType_420YpCbCr8BiPlanarFullRange == 0x3432_3066)
    }
}
