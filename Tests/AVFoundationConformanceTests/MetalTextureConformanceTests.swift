import CoreVideo
import Foundation
import Testing
#if canImport(Darwin)
import IOSurface
import Metal
#endif

/// Pictures as a GPU's textures and buffers: the Mac's, or one made up on
/// Linux, which has no Metal.
@Suite(.enabled(if: metalDevice() != nil)) struct MetalTextureConformanceTests {

    private let device: any MTLDevice
    private let cache: CVMetalTextureCache

    init() throws {
        device = try #require(metalDevice())
        var cache: CVMetalTextureCache?
        #expect(CVMetalTextureCacheCreate(nil, nil, device, nil, &cache) == kCVReturnSuccess)
        self.cache = try #require(cache)
    }

    private func buffer(_ type: OSType = kCVPixelFormatType_32BGRA, isCompatible: Bool = true) throws -> CVPixelBuffer {
        var buffer: CVPixelBuffer?
        let attributes: [CFString: Any] = isCompatible ? [kCVPixelBufferMetalCompatibilityKey: true] : [:]
        CVPixelBufferCreate(nil, 6, 4, type, attributes as CFDictionary, &buffer)
        return try #require(buffer)
    }

    private func texture(
        _ buffer: CVPixelBuffer, _ format: MTLPixelFormat = .bgra8Unorm, _ width: Int = 6, _ height: Int = 4, plane: Int = 0,
        _ attributes: [CFString: Any]? = nil
    ) -> (status: CVReturn, texture: CVMetalTexture?) {
        var texture: CVMetalTexture?
        let status = CVMetalTextureCacheCreateTextureFromImage(nil, cache, buffer, attributes as CFDictionary?, format, width, height, plane, &texture)
        return (status, texture)
    }

    @Test func texturesAreOverAPicture() throws {
        let buffer = try buffer()
        let made = try #require(texture(buffer).texture)
        let texture = try #require(CVMetalTextureGetTexture(made))
        #expect(texture.width == 6 && texture.height == 4 && texture.pixelFormat == .bgra8Unorm)
        #expect(texture.usage == [.shaderRead, .shaderWrite, .renderTarget, .pixelFormatView])
        #expect(texture.iosurfacePlane == 0)
        #expect(texture.iosurface.map(IOSurfaceGetID) == CVPixelBufferGetIOSurface(buffer).map { IOSurfaceGetID($0.takeUnretainedValue()) })
        #expect(CVMetalTextureIsFlipped(made))
        #expect(CVImageBufferGetEncodedSize(made) == .zero)
        #expect(CVPixelBufferGetWidth(made) == 0)
        var (a, b, c, d) = ([9, 9] as [Float], [9, 9] as [Float], [9, 9] as [Float], [9, 9] as [Float])
        CVMetalTextureGetCleanTexCoords(made, &a, &b, &c, &d)
        #expect([a, b, c, d] == [[0, 1], [1, 1], [1, 0], [0, 0]])
        let used = try #require(self.texture(buffer, [kCVMetalTextureUsage: 7]).texture.flatMap(CVMetalTextureGetTexture))
        #expect(used.usage.rawValue == 7)
    }

    private func texture(_ buffer: CVPixelBuffer, _ attributes: [CFString: Any]) -> (status: CVReturn, texture: CVMetalTexture?) {
        texture(buffer, .bgra8Unorm, 6, 4, plane: 0, attributes)
    }

    @Test func planesAreTexturesOfTheirOwn() throws {
        let buffer = try buffer(kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange)
        #expect(texture(buffer, .r8Unorm).status == kCVReturnSuccess)
        let chroma = try #require(texture(buffer, .rg8Unorm, 3, 2, plane: 1).texture.flatMap(CVMetalTextureGetTexture))
        #expect(chroma.width == 3 && chroma.height == 2 && chroma.iosurfacePlane == 1)
        #expect(texture(buffer, .r8Unorm, plane: 3).status == kCVReturnInvalidArgument)
    }

    @Test func whatDoesNotFitIsRefused() throws {
        let buffer = try buffer()
        #expect(texture(buffer, .r32Float).status == kCVReturnSuccess)
        #expect(texture(buffer, .bgra8Unorm, 3, 2).status == kCVReturnSuccess)
        #expect(texture(buffer, .bgra8Unorm, 60, 40).status == kCVReturnPixelBufferNotMetalCompatible)
        #expect(texture(buffer, .bgra8Unorm, 0, 4).status == kCVReturnPixelBufferNotMetalCompatible)
        #expect(texture(buffer, .rgba32Float).status == kCVReturnPixelBufferNotMetalCompatible)
        #expect(texture(try self.buffer(isCompatible: false)).status == kCVReturnError)
        #expect(CVMetalTextureGetTexture(buffer) == nil)
        #expect(!CVMetalTextureIsFlipped(buffer))
    }

    @Test func buffersAreOverAllOfAPicture() throws {
        var made: CVMetalBufferCache?
        #expect(CVMetalBufferCacheCreate(nil, nil, device, &made) == kCVReturnSuccess)
        let cache = try #require(made)
        let picture = try buffer(kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange)
        var buffer: CVMetalBuffer?
        #expect(CVMetalBufferCacheCreateBufferFromImage(nil, cache, picture, &buffer) == kCVReturnSuccess)
        let whole = try #require(buffer.flatMap(CVMetalBufferGetBuffer))
        #expect(whole.length >= 64 * 6)
        CVPixelBufferLockBaseAddress(picture, [])
        CVPixelBufferGetBaseAddressOfPlane(picture, 0)?.storeBytes(of: 77, as: UInt8.self)
        CVPixelBufferUnlockBaseAddress(picture, [])
        #if !canImport(Darwin)
        // Apple's doesn't say where it is.
        #expect(whole.contents().load(as: UInt8.self) == 77)
        #endif
        #expect(CVMetalBufferGetBuffer(picture) == nil)
        #expect(CVMetalBufferCacheCreateBufferFromImage(nil, cache, try self.buffer(isCompatible: false), &buffer) == kCVReturnPixelBufferNotMetalCompatible)
    }
}

#if canImport(Darwin)
private func metalDevice() -> (any MTLDevice)? { MTLCreateSystemDefaultDevice() }
#else
private func metalDevice() -> (any MTLDevice)? { MadeUpDevice() }

private final class MadeUpDevice: MTLDevice {

    var name: String { "Made up" }

    func makeBuffer(
        bytesNoCopy pointer: UnsafeMutableRawPointer, length: Int, options: MTLResourceOptions,
        deallocator: (@Sendable (UnsafeMutableRawPointer, Int) -> Void)?
    ) -> (any MTLBuffer)? {
        MadeUpBuffer(device: self, base: pointer, length: length, deallocator: deallocator)
    }

    func makeTexture(descriptor: MTLTextureDescriptor, iosurface: IOSurfaceRef, plane: Int) -> (any MTLTexture)? {
        MadeUpTexture(device: self, descriptor: descriptor, surface: iosurface, plane: plane)
    }
}

private final class MadeUpBuffer: MTLBuffer {
    var label: String?
    let device: any MTLDevice
    var storageMode: MTLStorageMode { .shared }
    let length: Int
    private let base: UnsafeMutableRawPointer
    private let deallocator: (@Sendable (UnsafeMutableRawPointer, Int) -> Void)?

    init(device: any MTLDevice, base: UnsafeMutableRawPointer, length: Int, deallocator: (@Sendable (UnsafeMutableRawPointer, Int) -> Void)?) {
        self.device = device
        self.base = base
        self.length = length
        self.deallocator = deallocator
    }

    deinit { deallocator?(base, length) }

    func contents() -> UnsafeMutableRawPointer { base }
}

private final class MadeUpTexture: MTLTexture {
    var label: String?
    let device: any MTLDevice
    let storageMode: MTLStorageMode
    let iosurface: IOSurfaceRef?
    let iosurfacePlane: Int
    let pixelFormat: MTLPixelFormat
    let width: Int
    let height: Int
    let usage: MTLTextureUsage

    init(device: any MTLDevice, descriptor: MTLTextureDescriptor, surface: IOSurfaceRef, plane: Int) {
        self.device = device
        storageMode = descriptor.storageMode
        iosurface = surface
        iosurfacePlane = plane
        pixelFormat = descriptor.pixelFormat
        width = descriptor.width
        height = descriptor.height
        usage = descriptor.usage
    }
}
#endif
