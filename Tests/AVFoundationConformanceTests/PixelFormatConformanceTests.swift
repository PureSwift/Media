import CoreVideo
import Foundation
import Testing

/// What pixel formats are, and the buffers of them, by Apple's CoreVideo on
/// its platforms and by this package's on Linux.
@Suite struct PixelFormatConformanceTests {

    private func make(_ width: Int, _ height: Int, _ format: OSType, _ attributes: CFDictionary? = nil) throws -> CVPixelBuffer {
        var buffer: CVPixelBuffer?
        #expect(CVPixelBufferCreate(kCFAllocatorDefault, width, height, format, attributes, &buffer) == kCVReturnSuccess)
        return try #require(buffer)
    }

    private func description(_ format: OSType) throws -> NSDictionary {
        try #require(CVPixelFormatDescriptionCreateWithPixelFormatType(kCFAllocatorDefault, format) as NSDictionary?)
    }

    private func number(_ items: NSDictionary, _ key: CFString) -> Int? {
        (items[key] as? NSNumber)?.intValue
    }

    @Test func itDescribesAPackedFormat() throws {
        let items = try description(kCVPixelFormatType_32BGRA)
        #expect(number(items, kCVPixelFormatConstant) == 0x4247_5241)
        #expect(number(items, kCVPixelFormatBitsPerBlock) == 32)
        #expect(number(items, kCVPixelFormatBitsPerComponent) == 8)
        #expect(number(items, kCVPixelFormatContainsRGB) == 1)
        #expect(number(items, kCVPixelFormatContainsYCbCr) == 0)
        #expect(number(items, kCVPixelFormatContainsAlpha) == 1)
        #expect(number(items, kCVPixelFormatCGImageCompatibility) == 1)
        #expect(items[kCVPixelFormatPlanes] == nil)
    }

    @Test func itDescribesAPlanarFormat() throws {
        let items = try description(kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange)
        #expect(items[kCVPixelFormatComponentRange] as? String == kCVPixelFormatComponentRange_VideoRange as String)
        #expect(number(items, kCVPixelFormatContainsYCbCr) == 1)
        let planes = try #require(items[kCVPixelFormatPlanes] as? [NSDictionary])
        #expect(planes.map { number($0, kCVPixelFormatBitsPerBlock) } == [8, 16])
        #expect(number(planes[1], kCVPixelFormatHorizontalSubsampling) == 2)
        #expect(number(planes[1], kCVPixelFormatVerticalSubsampling) == 2)
        #expect(planes[0][kCVPixelFormatBlackBlock] as? Data == Data([0x10]))
        #expect(planes[1][kCVPixelFormatBlackBlock] as? Data == Data([0x80, 0x80]))
    }

    @Test func itKnowsOnlyFormatsThatAre() throws {
        #expect(CVPixelFormatDescriptionCreateWithPixelFormatType(kCFAllocatorDefault, 0x3F3F_3F21) == nil)
        let all = try #require(CVPixelFormatDescriptionArrayCreateWithAllPixelFormatTypes(kCFAllocatorDefault) as? [NSNumber])
        #expect(all.contains(NSNumber(value: kCVPixelFormatType_422YpCbCr10)))
        // Named by Apple's, but not made by it.
        #expect(!all.contains(NSNumber(value: kCVPixelFormatType_24BGR)))
        #expect(!CVIsCompressedPixelFormatAvailable(kCVPixelFormatType_32BGRA))
    }

    @Test(arguments: [
        (kCVPixelFormatType_24RGB, 384), (kCVPixelFormatType_48RGB, 768), (kCVPixelFormatType_64ARGB, 896), (kCVPixelFormatType_OneComponent8, 128),
        (kCVPixelFormatType_OneComponent16Half, 256), (kCVPixelFormatType_128RGBAFloat, 1792), (kCVPixelFormatType_422YpCbCr8, 256),
        (kCVPixelFormatType_422YpCbCr10, 384), (kCVPixelFormatType_4444AYpCbCr16, 896), (kCVPixelFormatType_16Gray, 256),
        (kCVPixelFormatType_DepthFloat32, 448), (kCVPixelFormatType_30RGB, 448),
    ])
    func itsRowsHoldWholeBlocks(format: OSType, bytesPerRow: Int) throws {
        let buffer = try make(98, 50, format)
        #expect(CVPixelBufferGetBytesPerRow(buffer) == bytesPerRow)
        #expect(CVPixelBufferGetWidth(buffer) == 98)
        #expect(!CVPixelBufferIsPlanar(buffer))
    }

    @Test func itsRowsAlignToACommonMultiple() throws {
        let attributes: (Int) -> CFDictionary = { [kCVPixelBufferBytesPerRowAlignmentKey: $0] as CFDictionary }
        #expect(CVPixelBufferGetBytesPerRow(try make(98, 50, kCVPixelFormatType_32BGRA, attributes(20))) == 640)
        #expect(CVPixelBufferGetBytesPerRow(try make(10, 50, kCVPixelFormatType_32BGRA, attributes(48))) == 192)
    }

    @Test func itsPlanesAreSubsampled() throws {
        let buffer = try make(98, 50, kCVPixelFormatType_420YpCbCr8VideoRange_8A_TriPlanar)
        #expect(CVPixelBufferGetPlaneCount(buffer) == 3)
        #expect((0..<3).map { CVPixelBufferGetWidthOfPlane(buffer, $0) } == [98, 49, 98])
        #expect((0..<3).map { CVPixelBufferGetHeightOfPlane(buffer, $0) } == [50, 25, 50])
        #expect((0..<3).map { CVPixelBufferGetBytesPerRowOfPlane(buffer, $0) } == [128, 128, 128])
        let wide = try make(98, 50, kCVPixelFormatType_422YpCbCr10BiPlanarVideoRange)
        #expect((0..<2).map { CVPixelBufferGetHeightOfPlane(wide, $0) } == [50, 50])
        #expect((0..<2).map { CVPixelBufferGetBytesPerRowOfPlane(wide, $0) } == [256, 256])
    }

    @Test func aProgramAddsAFormat() throws {
        let type: OSType = 0x7054_7374
        let described: NSDictionary = [
            kCVPixelFormatConstant: NSNumber(value: type), kCVPixelFormatBitsPerBlock: 16, kCVPixelFormatContainsGrayscale: true,
        ]
        CVPixelFormatDescriptionRegisterDescriptionWithPixelFormatType(described, type)
        #expect(number(try description(type), kCVPixelFormatBitsPerBlock) == 16)
        #expect(CVPixelBufferGetBytesPerRow(try make(98, 50, type)) == 256)
    }

    // MARK: Attributes

    @Test func itKeepsPixelsPastItsEdges() throws {
        let attributes: NSDictionary = [
            kCVPixelBufferExtendedPixelsLeftKey: 4, kCVPixelBufferExtendedPixelsRightKey: 2, kCVPixelBufferExtendedPixelsTopKey: 3,
            kCVPixelBufferExtendedPixelsBottomKey: 1,
        ]
        let buffer = try make(8, 8, kCVPixelFormatType_32BGRA, attributes)
        var (left, right, top, bottom) = (0, 0, 0, 0)
        CVPixelBufferGetExtendedPixels(buffer, &left, &right, &top, &bottom)
        #expect(left >= 4 && right >= 2 && top >= 3 && bottom >= 1)
        #expect(CVPixelBufferLockBaseAddress(buffer, []) == kCVReturnSuccess)
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        let stride = CVPixelBufferGetBytesPerRow(buffer)
        let base = try #require(CVPixelBufferGetBaseAddress(buffer))
        for y in 0..<8 { for x in 0..<8 { base.storeBytes(of: UInt32(y * 16 + x + 1), toByteOffset: y * stride + x * 4, as: UInt32.self) } }
        #expect(CVPixelBufferFillExtendedPixels(buffer) == kCVReturnSuccess)
        func pixel(_ x: Int, _ y: Int) -> UInt32 { base.load(fromByteOffset: y * stride + x * 4, as: UInt32.self) }
        #expect(pixel(-1, 0) == 1)
        #expect(pixel(-4, 5) == 81)
        #expect(pixel(9, 2) == 40)
        #expect(pixel(-2, -3) == 1)
        #expect(pixel(3, 8) == 116)
        #expect(pixel(9, 8) == 120)
    }

    @Test func itSaysWhatItWasMadeWith() throws {
        let buffer = try make(98, 50, kCVPixelFormatType_32BGRA, [kCVPixelBufferBytesPerRowAlignmentKey: 128] as CFDictionary)
        let attributes = CVPixelBufferCopyCreationAttributes(buffer) as NSDictionary
        #expect(number(attributes, kCVPixelBufferBytesPerRowAlignmentKey) == 128)
        #expect(attributes["PixelFormatDescription"] is NSDictionary)
        #expect(attributes[kCVPixelBufferWidthKey] == nil)
    }

    @Test func itIsCompatibleWithWhatItHas() throws {
        let buffer = try make(98, 50, kCVPixelFormatType_32BGRA)
        func isCompatible(_ attributes: NSDictionary) -> Bool { CVPixelBufferIsCompatibleWithAttributes(buffer, attributes) }
        #expect(isCompatible([:]))
        #expect(isCompatible([kCVPixelBufferWidthKey: 98]))
        #expect(!isCompatible([kCVPixelBufferWidthKey: 100]))
        #expect(isCompatible([kCVPixelBufferPixelFormatTypeKey: [kCVPixelFormatType_32ARGB, kCVPixelFormatType_32BGRA]]))
        #expect(!isCompatible([kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_32ARGB]))
        #expect(isCompatible([kCVPixelBufferBytesPerRowAlignmentKey: 64]))
        #expect(!isCompatible([kCVPixelBufferBytesPerRowAlignmentKey: 128]))
        #expect(!isCompatible([kCVPixelBufferExtendedPixelsLeftKey: 8]))
        #expect(isCompatible([kCVPixelBufferCGImageCompatibilityKey: true]))
        #expect(!isCompatible([kCVPixelBufferIOSurfacePropertiesKey: [:] as NSDictionary]))
    }

    private func resolve(_ attributes: [NSDictionary]) -> (CVReturn, NSDictionary?) {
        var resolved: CFDictionary?
        let status = CVPixelBufferCreateResolvedAttributesDictionary(kCFAllocatorDefault, attributes as CFArray, &resolved)
        return (status, resolved)
    }

    @Test func itResolvesAttributes() throws {
        let (status, resolved) = resolve([
            [
                kCVPixelBufferWidthKey: 100, kCVPixelBufferBytesPerRowAlignmentKey: 48, kCVPixelBufferExtendedPixelsLeftKey: 2,
                kCVPixelBufferPixelFormatTypeKey: [kCVPixelFormatType_24RGB, kCVPixelFormatType_32ARGB, kCVPixelFormatType_32BGRA],
            ],
            [
                kCVPixelBufferHeightKey: 50, kCVPixelBufferBytesPerRowAlignmentKey: 64, kCVPixelBufferExtendedPixelsLeftKey: 6,
                kCVPixelBufferPixelFormatTypeKey: [kCVPixelFormatType_32BGRA, kCVPixelFormatType_32ARGB],
            ],
        ])
        #expect(status == kCVReturnSuccess)
        let items = try #require(resolved)
        #expect(number(items, kCVPixelBufferWidthKey) == 100)
        #expect(number(items, kCVPixelBufferHeightKey) == 50)
        #expect(number(items, kCVPixelBufferBytesPerRowAlignmentKey) == 192)
        #expect(number(items, kCVPixelBufferExtendedPixelsLeftKey) == 6)
        #expect(items[kCVPixelBufferPixelFormatTypeKey] as? [NSNumber] == [NSNumber(value: kCVPixelFormatType_32ARGB), NSNumber(value: kCVPixelFormatType_32BGRA)])
    }

    @Test func whatCannotBeBothDoesntResolve() {
        #expect(resolve([[kCVPixelBufferWidthKey: 100], [kCVPixelBufferWidthKey: 50]]).0 == kCVReturnError)
        #expect(
            resolve([
                [kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_32ARGB], [kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_32BGRA],
            ]).0 == kCVReturnError)
    }

    // MARK: Pools

    @Test func aPoolMakesNoMoreThanItsThreshold() throws {
        var pool: CVPixelBufferPool?
        let attributes: NSDictionary = [
            kCVPixelBufferWidthKey: 64, kCVPixelBufferHeightKey: 64, kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_32BGRA,
        ]
        #expect(CVPixelBufferPoolCreate(kCFAllocatorDefault, nil, attributes, &pool) == kCVReturnSuccess)
        let made = try #require(pool)
        let threshold: NSDictionary = [kCVPixelBufferPoolAllocationThresholdKey: 1]
        func make() -> (CVReturn, CVPixelBuffer?) {
            var buffer: CVPixelBuffer?
            let status = CVPixelBufferPoolCreatePixelBufferWithAuxAttributes(kCFAllocatorDefault, made, threshold, &buffer)
            return (status, buffer)
        }
        var first = make()
        #expect(first.0 == kCVReturnSuccess && first.1 != nil)
        let second = make()
        #expect(second.0 == kCVReturnWouldExceedAllocationThreshold && second.1 == nil)
        first.1 = nil
        #expect(make().0 == kCVReturnSuccess)
    }
}
