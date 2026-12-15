import CoreVideo
import Foundation
import Testing

/// Pixel buffers as Swift's types, by Apple's CoreVideo on its platforms and
/// by this package's on Linux.
@Suite struct MutablePixelBufferConformanceTests {

    @available(macOS 26, iOS 26, tvOS 26, watchOS 26, visionOS 26, *)
    private var attributes: CVPixelBufferCreationAttributes {
        CVPixelBufferCreationAttributes(
            pixelFormatType: .init(rawValue: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange), size: .init(width: 98, height: 50))
    }

    @available(macOS 26, iOS 26, tvOS 26, watchOS 26, visionOS 26, *)
    @Test func itIsWrittenAndThenShared() throws {
        var pixels = try CVMutablePixelBuffer(attributes)
        #expect(pixels.size == CVImageSize(width: 98, height: 50))
        #expect(pixels.encodedSize == CGSize(width: 98, height: 50))
        #expect(pixels.isPlanar && pixels.planeCount == 2)
        #expect(pixels.planeProperties.map(\.size) == [CVImageSize(width: 98, height: 50), CVImageSize(width: 49, height: 25)])
        #expect(pixels.originPosition == .topLeft)
        pixels.accessUnsafeMutableRawPlaneBytes { planes in
            #expect(planes.count == 2)
            planes[0].bytes.storeBytes(of: 77, toByteOffset: 3, as: UInt8.self)
        }
        let shared = CVReadOnlyPixelBuffer(pixels)
        let value = shared.accessUnsafeRawPlaneBytes { $0[0].bytes.load(fromByteOffset: 3, as: UInt8.self) }
        #expect(value == 77)
        #expect(shared.creationAttributes.pixelFormatType.rawValue == kCVPixelFormatType_420YpCbCr8BiPlanarFullRange)
    }

    @available(macOS 26, iOS 26, tvOS 26, watchOS 26, visionOS 26, *)
    @Test func aPoolMakesThemAlike() throws {
        let pool = try CVMutablePixelBuffer.Pool(pixelBufferAttributes: attributes)
        #expect(pool.pixelBufferAttributes.size == CVImageSize(width: 98, height: 50))
        let first = try pool.makeMutablePixelBuffer(.init(allocationThreshold: 1))
        #expect(first.size.width == 98)
        #expect(throws: CVError.wouldExceedAllocationThreshold) { _ = try pool.makeMutablePixelBuffer(.init(allocationThreshold: 1)) }
        pool.flush(agedOutOnly: false)
    }

    @available(macOS 26, iOS 26, tvOS 26, watchOS 26, visionOS 26, *)
    @Test func whatCannotBeMadeThrows() {
        #expect(throws: CVError.invalidPixelFormat) {
            _ = try CVMutablePixelBuffer(.init(pixelFormatType: .init(rawValue: 0x3F3F_3F21), size: .init(width: 8, height: 8)))
        }
        #expect(CVError(rawValue: 0) == nil)
        #expect(CVError.invalidPixelFormat.rawValue == kCVReturnInvalidPixelFormat)
        #expect(CVError.invalidPixelFormat.description == "kCVReturnInvalidPixelFormat (-6680)")
        #expect(CVError(rawValue: 5)?.description == "Unknown (5)")
        #expect(throws: CVError.retry) { try CVError.check(kCVReturnRetry) }
    }

    @available(macOS 26, iOS 26, tvOS 26, watchOS 26, visionOS 26, *)
    @Test func attributesMerge() throws {
        let merged = try #require(
            CVPixelBufferAttributes(merging: [
                CVPixelBufferAttributes(pixelFormatTypes: [.init(rawValue: kCVPixelFormatType_32BGRA)], bytesPerRowAlignment: 48),
                CVPixelBufferAttributes(size: .init(width: 10, height: 20), bytesPerRowAlignment: 64),
            ]))
        #expect(merged.size == CVImageSize(width: 10, height: 20))
        #expect(merged.bytesPerRowAlignment == 192)
        #expect(merged.pixelFormatTypes?.map(\.rawValue) == [kCVPixelFormatType_32BGRA])
        let creation = try #require(CVPixelBufferCreationAttributes(merged))
        #expect(creation.pixelFormatType.rawValue == kCVPixelFormatType_32BGRA)
        #expect(CVPixelBufferCreationAttributes(CVPixelBufferAttributes()) == nil)
        #expect(
            CVPixelBufferAttributes(merging: [
                CVPixelBufferAttributes(size: .init(width: 10, height: 20)), CVPixelBufferAttributes(size: .init(width: 30, height: 20)),
            ]) == nil)
    }
}
