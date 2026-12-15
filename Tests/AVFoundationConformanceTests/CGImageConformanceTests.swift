import CoreVideo
import Foundation
import Testing
import VideoToolbox
#if canImport(Darwin)
import CoreGraphics
#endif

/// Color spaces of what's attached to pictures, and images of them.
@Suite struct CGImageConformanceTests {

    private func attached(_ items: [CFString: Any]) -> CGColorSpace? {
        CVImageBufferCreateColorSpaceFromAttachments(items as CFDictionary)?.takeRetainedValue()
    }

    private func buffer(_ type: OSType, _ planes: [[UInt8]], width: Int = 16, height: Int = 8) throws -> CVPixelBuffer {
        var made: CVPixelBuffer?
        #expect(CVPixelBufferCreate(nil, width, height, type, nil, &made) == kCVReturnSuccess)
        let buffer = try #require(made)
        CVPixelBufferLockBaseAddress(buffer, [])
        for (index, element) in planes.enumerated() {
            let isPlanar = CVPixelBufferIsPlanar(buffer)
            let base = try #require(isPlanar ? CVPixelBufferGetBaseAddressOfPlane(buffer, index) : CVPixelBufferGetBaseAddress(buffer))
            let row = isPlanar ? CVPixelBufferGetBytesPerRowOfPlane(buffer, index) : CVPixelBufferGetBytesPerRow(buffer)
            let rows = isPlanar ? CVPixelBufferGetHeightOfPlane(buffer, index) : height
            for offset in 0..<row * rows { base.storeBytes(of: element[offset % row % element.count], toByteOffset: offset, as: UInt8.self) }
        }
        CVPixelBufferUnlockBaseAddress(buffer, [])
        return buffer
    }

    private func image(_ buffer: CVPixelBuffer) -> (status: OSStatus, image: CGImage?) {
        var image: CGImage?
        let status = VTCreateCGImageFromCVPixelBuffer(buffer, options: nil, imageOut: &image)
        return (status, image)
    }

    @Test func colorSpacesAreOfPrimariesAndTransferFunctions() throws {
        let primaries = kCVImageBufferColorPrimariesKey, transfer = kCVImageBufferTransferFunctionKey
        #expect(attached([:]) == nil)
        #expect(attached([primaries: kCVImageBufferColorPrimaries_ITU_R_709_2]) == nil)
        #expect(attached([transfer: kCVImageBufferTransferFunction_sRGB]) == nil)
        #expect(attached([kCVImageBufferYCbCrMatrixKey: kCVImageBufferYCbCrMatrix_ITU_R_601_4]) == nil)
        let names: [(CFString, CFString, String?)] = [
            (kCVImageBufferColorPrimaries_ITU_R_709_2, kCVImageBufferTransferFunction_ITU_R_709_2, "kCGColorSpaceCoreMedia709"),
            (kCVImageBufferColorPrimaries_ITU_R_709_2, kCVImageBufferTransferFunction_sRGB, nil),
            (kCVImageBufferColorPrimaries_P3_D65, kCVImageBufferTransferFunction_SMPTE_ST_2084_PQ, CGColorSpace.displayP3_PQ as String),
            (kCVImageBufferColorPrimaries_P3_D65, kCVImageBufferTransferFunction_ITU_R_2100_HLG, CGColorSpace.displayP3_HLG as String),
            (kCVImageBufferColorPrimaries_P3_D65, kCVImageBufferTransferFunction_Linear, CGColorSpace.extendedLinearDisplayP3 as String),
            (kCVImageBufferColorPrimaries_ITU_R_2020, kCVImageBufferTransferFunction_ITU_R_2020, nil),
            (kCVImageBufferColorPrimaries_ITU_R_2020, kCVImageBufferTransferFunction_SMPTE_ST_2084_PQ, CGColorSpace.itur_2100_PQ as String),
            (kCVImageBufferColorPrimaries_ITU_R_2020, kCVImageBufferTransferFunction_ITU_R_2100_HLG, CGColorSpace.itur_2100_HLG as String),
            (kCVImageBufferColorPrimaries_ITU_R_2020, kCVImageBufferTransferFunction_Linear, CGColorSpace.extendedLinearITUR_2020 as String),
            (kCVImageBufferColorPrimaries_SMPTE_C, kCVImageBufferTransferFunction_ITU_R_709_2, nil),
        ]
        for (given, function, name) in names {
            let space = try #require(attached([primaries: given, transfer: function]))
            #expect(space.name as String? == name)
            #expect(space.model == .rgb && space.numberOfComponents == 3)
        }
        #expect(attached([kCVImageBufferICCProfileKey: Data([1, 2]) as NSData]) == nil)
    }

    @Test func colorSpacesHaveNames() throws {
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        #expect(space.name as String? == "kCGColorSpaceSRGB")
        #expect(space == CGColorSpace(name: CGColorSpace.sRGB))
        #expect(space != CGColorSpace(name: CGColorSpace.displayP3))
        #expect(!space.isWideGamutRGB)
        #expect(try #require(CGColorSpace(name: CGColorSpace.displayP3)).isWideGamutRGB)
        let gray = try #require(CGColorSpace(name: CGColorSpace.genericGrayGamma2_2))
        #expect(gray.model == .monochrome && gray.numberOfComponents == 1)
        #expect(CGColorSpace(name: "none" as CFString) == nil)
    }

    /// Only a color space attached as one is a picture's.
    @Test func picturesHaveTheirColorSpace() throws {
        let buffer = try buffer(kCVPixelFormatType_32BGRA, [[0]])
        CVBufferSetAttachment(buffer, kCVImageBufferColorPrimariesKey, kCVImageBufferColorPrimaries_ITU_R_709_2, .shouldPropagate)
        CVBufferSetAttachment(buffer, kCVImageBufferTransferFunctionKey, kCVImageBufferTransferFunction_ITU_R_709_2, .shouldPropagate)
        #expect(CVImageBufferGetColorSpace(buffer) == nil)
        let space = try #require(CGColorSpace(name: CGColorSpace.displayP3))
        CVBufferSetAttachment(buffer, kCVImageBufferCGColorSpaceKey, space, .shouldPropagate)
        #expect(CVImageBufferGetColorSpace(buffer)?.takeUnretainedValue() == space)
        #expect(image(buffer).image?.colorSpace == space)
    }

    @Test func rgbIsAsItIs() throws {
        for (type, info) in [(kCVPixelFormatType_32BGRA, 8194), (kCVPixelFormatType_32ARGB, 16386)] as [(OSType, UInt32)] {
            let buffer = try buffer(type, [[10, 20, 30, 40, 50, 60, 70, 80]])
            let image = try #require(image(buffer).image)
            #expect(image.width == 16 && image.height == 8)
            #expect(image.bitsPerComponent == 8 && image.bitsPerPixel == 32)
            #expect(image.bytesPerRow == CVPixelBufferGetBytesPerRow(buffer))
            #expect(image.bitmapInfo.rawValue == info)
            #expect(image.alphaInfo == .premultipliedFirst)
            #expect(image.shouldInterpolate && !image.isMask)
            #expect(image.colorSpace?.name as String? == "kCGColorSpaceSRGB")
            let data = try #require(image.dataProvider?.data) as Data
            #expect([UInt8](data.prefix(8)) == [10, 20, 30, 40, 50, 60, 70, 80])
        }
    }

    /// A picture of one color, by the matrix attached.
    @Test func yuvIsMadeRGB() throws {
        func pixel(_ type: OSType, _ planes: [[UInt8]], _ matrix: CFString? = nil) throws -> [Int] {
            let buffer = try buffer(type, planes)
            if let matrix { CVBufferSetAttachment(buffer, kCVImageBufferYCbCrMatrixKey, matrix, .shouldPropagate) }
            let image = try #require(image(buffer).image)
            #expect(image.bitmapInfo.rawValue == 8198)
            let data = try #require(image.dataProvider?.data) as Data
            return data.prefix(4).map { Int($0) }
        }
        // FFmpeg's quick conversion is as far as 3 from Apple's.
        func isNear(_ a: [Int], _ b: [Int]) -> Bool { zip(a, b).allSatisfy { abs($0 - $1) <= 3 } }
        // BT.709's: Y 100, Cb 110, Cr 160.
        let hd = [60, 85, 155, 255], sd = [61, 79, 149, 255]
        #expect(isNear(try pixel(kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, [[100], [110, 160]]), hd))
        #expect(isNear(try pixel(kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, [[100], [110, 160]], kCVImageBufferYCbCrMatrix_ITU_R_709_2), hd))
        #expect(isNear(try pixel(kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, [[100], [110, 160]], kCVImageBufferYCbCrMatrix_ITU_R_601_4), sd))
        #expect(isNear(try pixel(kCVPixelFormatType_420YpCbCr8Planar, [[100], [110], [160]]), hd))
        #expect(isNear(try pixel(kCVPixelFormatType_422YpCbCr8, [[110, 100, 160, 100]]), hd))
        #expect(isNear(try pixel(kCVPixelFormatType_422YpCbCr8_yuvs, [[100, 110, 100, 160]]), hd))
        #expect(isNear(try pixel(kCVPixelFormatType_OneComponent8, [[100]]), [100, 100, 100, 255]))
    }

    /// More than 8 bits are made halves.
    @Test func deepPicturesAreMadeFloatingPoint() throws {
        func halves(_ type: OSType, _ planes: [[UInt8]], info: UInt32) throws -> [Float16] {
            let image = try #require(image(try buffer(type, planes)).image)
            #expect(image.bitsPerComponent == 16 && image.bitsPerPixel == 64)
            #expect(image.bitmapInfo.rawValue == info)
            let data = try #require(image.dataProvider?.data) as Data
            return (0..<4).map { Float16(bitPattern: UInt16(data[$0 * 2]) | UInt16(data[$0 * 2 + 1]) << 8) }
        }
        func isNear(_ a: [Float16], _ b: [Float16]) -> Bool { zip(a, b).allSatisfy { abs($0 - $1) < 0.01 } }
        // 10 bits' 400, 440 and 640, at the top of 16.
        #expect(isNear(try halves(kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange, [[0x00, 0x64], [0x00, 0x6E, 0x00, 0xA0]], info: 4357),
                       [0.609, 0.334, 0.235, 1]))
        #expect(isNear(try halves(kCVPixelFormatType_64ARGB, [[0xFF, 0xFF, 0x80, 0, 0x40, 0, 0x20, 0]], info: 4353), [0.5, 0.25, 0.125, 1]))
        #expect(isNear(try halves(kCVPixelFormatType_64RGBAHalf, [[0, 0x38, 0, 0x34, 0, 0x30, 0, 0x3C]], info: 4353), [0.5, 0.25, 0.125, 1]))
    }

    @Test func someFormatsHaveNoImage() throws {
        for type in [kCVPixelFormatType_24RGB, kCVPixelFormatType_48RGB, kCVPixelFormatType_TwoComponent8] {
            let (status, made) = image(try buffer(type, [[0]]))
            #expect(status == kVTParameterErr)
            #expect(made == nil)
        }
    }

    @available(macOS 26, iOS 26, tvOS 26, watchOS 26, visionOS 26, *)
    @Test func formatsSayHowCoreGraphicsHasThem() {
        let layout = CVPixelFormatDescription.PixelLayout(bitsPerBlock: 32, cgBitmapInfo: .byteOrder32Little)
        #expect(layout.cgBitmapInfo == .byteOrder32Little)
        #expect(CVPixelFormatDescription.PixelLayout(bitsPerBlock: 32).cgBitmapInfo == nil)
    }
}
