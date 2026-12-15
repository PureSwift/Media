import CoreVideo
import Foundation
import Testing
#if canImport(Darwin)
import IOSurface
#endif

/// Pixels that buffers share.
@Suite struct IOSurfaceConformanceTests {

    private static var surfaced: [CFString: Any] { [kCVPixelBufferIOSurfacePropertiesKey: [:] as [String: Any] as CFDictionary] }

    private func buffer(_ attributes: [CFString: Any], _ type: OSType = kCVPixelFormatType_32BGRA, width: Int = 6, height: Int = 4) throws -> CVPixelBuffer {
        var buffer: CVPixelBuffer?
        #expect(CVPixelBufferCreate(nil, width, height, type, attributes as CFDictionary, &buffer) == kCVReturnSuccess)
        return try #require(buffer)
    }

    private func surface(_ type: OSType? = kCVPixelFormatType_32BGRA) throws -> IOSurfaceRef {
        var properties: [CFString: Any] = [kIOSurfaceWidth: 8, kIOSurfaceHeight: 4, kIOSurfaceBytesPerElement: 4]
        if let type { properties[kIOSurfacePixelFormat] = Int(type) }
        return try #require(IOSurfaceCreate(properties as CFDictionary))
    }

    @Test func buffersHaveOneWhenTheyAsk() throws {
        #expect(CVPixelBufferGetIOSurface(nil) == nil)
        for (attributes, has) in [
            ([:], false), (Self.surfaced, true), ([kCVPixelBufferMetalCompatibilityKey: true], true),
            ([kCVPixelBufferIOSurfaceCoreAnimationCompatibilityKey: true], true), ([kCVPixelBufferCGImageCompatibilityKey: true], false),
        ] as [([CFString: Any], Bool)] {
            let buffer = try buffer(attributes)
            #expect((CVPixelBufferGetIOSurface(buffer) != nil) == has)
            #expect(CVPixelBufferIsCompatibleWithAttributes(buffer, Self.surfaced as CFDictionary) == has)
            #expect(CVPixelBufferIsCompatibleWithAttributes(buffer, [kCVPixelBufferMetalCompatibilityKey: true] as CFDictionary) == has)
            #expect(CVPixelBufferIsCompatibleWithAttributes(buffer, [kCVPixelBufferOpenGLCompatibilityKey: true] as CFDictionary))
        }
    }

    @Test func theyAreTheBuffersPixels() throws {
        let buffer = try buffer(Self.surfaced)
        let surface = try #require(CVPixelBufferGetIOSurface(buffer)).takeUnretainedValue()
        #expect(IOSurfaceGetWidth(surface) == 6 && IOSurfaceGetHeight(surface) == 4)
        #expect(IOSurfaceGetBytesPerRow(surface) == CVPixelBufferGetBytesPerRow(buffer))
        #expect(IOSurfaceGetPixelFormat(surface) == kCVPixelFormatType_32BGRA)
        #expect(IOSurfaceGetBytesPerElement(surface) == 4)
        #expect(IOSurfaceGetPlaneCount(surface) == 0)
        #expect(IOSurfaceGetID(surface) != 0)
        CVPixelBufferLockBaseAddress(buffer, [])
        #expect(CVPixelBufferGetBaseAddress(buffer) == IOSurfaceGetBaseAddress(surface))
        CVPixelBufferUnlockBaseAddress(buffer, [])

        let planar = try self.buffer(Self.surfaced, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange)
        let planes = try #require(CVPixelBufferGetIOSurface(planar)).takeUnretainedValue()
        #expect(IOSurfaceGetPlaneCount(planes) == 2)
        #expect(IOSurfaceGetWidthOfPlane(planes, 1) == 3 && IOSurfaceGetHeightOfPlane(planes, 1) == 2)
        #expect(IOSurfaceGetBytesPerElementOfPlane(planes, 1) == 2)
        #expect(IOSurfaceGetBytesPerRowOfPlane(planes, 1) == CVPixelBufferGetBytesPerRowOfPlane(planar, 1))
    }

    /// Their seed counts the times they've been written.
    @Test func writingChangesTheirSeed() throws {
        let buffer = try buffer(Self.surfaced)
        let surface = try #require(CVPixelBufferGetIOSurface(buffer)).takeUnretainedValue()
        let seed = IOSurfaceGetSeed(surface)
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        CVPixelBufferUnlockBaseAddress(buffer, .readOnly)
        #expect(IOSurfaceGetSeed(surface) == seed)
        CVPixelBufferLockBaseAddress(buffer, [])
        CVPixelBufferUnlockBaseAddress(buffer, [])
        #expect(IOSurfaceGetSeed(surface) == seed + 1)
        var now: UInt32 = 0
        #expect(IOSurfaceLock(surface, [], &now) == 0)
        #expect(now == seed + 2)
        #expect(IOSurfaceUnlock(surface, [], &now) == 0)
        #expect(IOSurfaceUnlock(surface, [], nil) == -536_870_206)
    }

    @Test func buffersAreMadeOverThem() throws {
        let surface = try surface()
        var made: Unmanaged<CVPixelBuffer>?
        // Attributes that aren't the surface's change nothing.
        #expect(CVPixelBufferCreateWithIOSurface(nil, surface, [kCVPixelBufferWidthKey: 5] as CFDictionary, &made) == kCVReturnSuccess)
        let buffer = try #require(made).takeRetainedValue()
        #expect(CVPixelBufferGetWidth(buffer) == 8 && CVPixelBufferGetHeight(buffer) == 4)
        #expect(CVPixelBufferGetBytesPerRow(buffer) == IOSurfaceGetBytesPerRow(surface))
        #expect(CVPixelBufferGetPixelFormatType(buffer) == kCVPixelFormatType_32BGRA)
        #expect(CVPixelBufferGetDataSize(buffer) == IOSurfaceGetAllocSize(surface))
        #expect(CVPixelBufferGetIOSurface(buffer)?.takeUnretainedValue() === surface)
        CVPixelBufferLockBaseAddress(buffer, [])
        #expect(CVPixelBufferGetBaseAddress(buffer) == IOSurfaceGetBaseAddress(surface))
        CVPixelBufferUnlockBaseAddress(buffer, [])

        made = nil
        #expect(CVPixelBufferCreateWithIOSurface(nil, try self.surface(nil), nil, &made) == kCVReturnInvalidPixelFormat)
        #expect(made == nil)
    }

    @Test func theyAreMadeOfASize() throws {
        let surface = try surface()
        #expect(IOSurfaceGetBytesPerRow(surface) >= 32 && IOSurfaceGetAllocSize(surface) >= IOSurfaceGetBytesPerRow(surface) * 4)
        #expect(IOSurfaceGetElementWidth(surface) == 1 && IOSurfaceGetWidthOfPlane(surface, 0) == 8)
        #expect(IOSurfaceCreate([:] as CFDictionary) == nil)
        #expect(IOSurfaceCreate([kIOSurfaceWidth: 8] as CFDictionary) == nil)
        #expect(IOSurfaceCreate([kIOSurfaceWidth: 8, kIOSurfaceHeight: 4, kIOSurfaceBytesPerElement: 4, kIOSurfaceBytesPerRow: 8] as CFDictionary) == nil)
        let bytes = try #require(IOSurfaceCreate([kIOSurfaceAllocSize: 100] as CFDictionary))
        #expect(IOSurfaceGetAllocSize(bytes) == 100 && IOSurfaceGetWidth(bytes) == 0)
    }

    @Test func theyHaveValuesAndUses() throws {
        let surface = try surface()
        IOSurfaceSetValue(surface, "key" as CFString, 5 as NSNumber)
        #expect(IOSurfaceCopyValue(surface, "key" as CFString) as? NSNumber == 5)
        IOSurfaceRemoveValue(surface, "key" as CFString)
        #expect(IOSurfaceCopyValue(surface, "key" as CFString) == nil)
        #expect(!IOSurfaceIsInUse(surface))
        IOSurfaceIncrementUseCount(surface)
        #expect(IOSurfaceIsInUse(surface) && IOSurfaceGetUseCount(surface) == 1)
        IOSurfaceDecrementUseCount(surface)
        #expect(!IOSurfaceIsInUse(surface))
        #expect(IOSurfaceLookup(IOSurfaceGetID(surface)).map(IOSurfaceGetID) == IOSurfaceGetID(surface))
        #expect(IOSurfaceLookup(0) == nil)
    }

    @available(macOS 26, iOS 26, tvOS 26, watchOS 26, visionOS 26, *)
    @Test func mutableBuffersAreOverThem() throws {
        let surface = try #require(IOSurface(properties: [.width: 8, .height: 4, .bytesPerElement: 4, .pixelFormat: Int(kCVPixelFormatType_32BGRA)]))
        let format = CVPixelFormatType(rawValue: kCVPixelFormatType_32BGRA)
        let buffer = try CVMutablePixelBuffer(
            unsafeBacking: surface, matching: CVPixelBufferCreationAttributes(pixelFormatType: format, size: CVImageSize(width: 5, height: 3)))
        #expect(buffer.size == CVImageSize(width: 8, height: 4))
        #expect(buffer.creationAttributes.backing == .ioSurface)
        let isSame = buffer.withUnsafeBackingIOSurfaceIfPresent { $0.surfaceID == surface.surfaceID }
        #expect(isSame == true)

        var attributes = CVPixelBufferCreationAttributes(pixelFormatType: format, size: CVImageSize(width: 8, height: 4))
        let surfaced = try CVMutablePixelBuffer(attributes).withUnsafeBackingIOSurfaceIfPresent { $0.width }
        #expect(surfaced == 8)
        attributes.backing = .memory
        let none = try CVMutablePixelBuffer(attributes).withUnsafeBackingIOSurfaceIfPresent { $0.width }
        #expect(none == nil)
    }
}
