import Foundation

/// A picture as a Metal texture, from a `CVMetalTextureCache`.
public typealias CVMetalTexture = CVImageBuffer

/// A texture, and the picture it's of.
private final class MetalTexture: BufferResource, @unchecked Sendable {

    let texture: any MTLTexture

    /// As Apple's: the texture's size is the texture's to say.
    var encodedSize: CGSize { .zero }

    init(_ texture: any MTLTexture) {
        self.texture = texture
    }
}

@discardableResult
public func CVMetalTextureGetTypeID() -> CFTypeID { CFTypeID(bitPattern: ObjectIdentifier(MetalTexture.self).hashValue) }

/// The texture, which is over the picture's memory until the buffer goes;
/// nil for what isn't a texture.
@discardableResult
public func CVMetalTextureGetTexture(_ image: CVMetalTexture) -> (any MTLTexture)? { (image.resource as? MetalTexture)?.texture }

/// Whether the picture's first row is at the texture's top: it is for any
/// texture.
@discardableResult
public func CVMetalTextureIsFlipped(_ image: CVMetalTexture) -> Bool { image.resource is MetalTexture }

/// Where the picture's corners are in the texture, as two numbers from 0 to
/// 1 each.
public func CVMetalTextureGetCleanTexCoords(
    _ image: CVMetalTexture,
    _ lowerLeft: UnsafeMutablePointer<Float>,
    _ lowerRight: UnsafeMutablePointer<Float>,
    _ upperRight: UnsafeMutablePointer<Float>,
    _ upperLeft: UnsafeMutablePointer<Float>
) {
    guard image.resource is MetalTexture else { return }
    (lowerLeft[0], lowerLeft[1]) = (0, 1)
    (lowerRight[0], lowerRight[1]) = (1, 1)
    (upperRight[0], upperRight[1]) = (1, 0)
    (upperLeft[0], upperLeft[1]) = (0, 0)
}

// MARK: - Cache

/// Makes a device's textures over pictures' memory.
public final class CVMetalTextureCache: @unchecked Sendable {

    fileprivate let device: any MTLDevice
    fileprivate let attributes: CFDictionary?

    fileprivate init(device: any MTLDevice, attributes: CFDictionary?) {
        self.device = device
        self.attributes = attributes
    }
}

@discardableResult
public func CVMetalTextureCacheGetTypeID() -> CFTypeID { CFTypeID(bitPattern: ObjectIdentifier(CVMetalTextureCache.self).hashValue) }

@discardableResult
public func CVMetalTextureCacheCreate(
    _ allocator: CFAllocator?,
    _ cacheAttributes: CFDictionary?,
    _ metalDevice: any MTLDevice,
    _ textureAttributes: CFDictionary?,
    _ cacheOut: UnsafeMutablePointer<CVMetalTextureCache?>
) -> CVReturn {
    cacheOut.pointee = CVMetalTextureCache(device: metalDevice, attributes: textureAttributes)
    return kCVReturnSuccess
}

/// A texture over a plane of a picture, without a copy. The picture has to
/// be an IOSurface's, as its attributes ask with
/// `kCVPixelBufferMetalCompatibilityKey`, or it's `kCVReturnError`; and
/// `kCVReturnPixelBufferNotMetalCompatible` is for a size or a format its
/// memory hasn't room for, or that the device won't make.
@discardableResult
public func CVMetalTextureCacheCreateTextureFromImage(
    _ allocator: CFAllocator?,
    _ textureCache: CVMetalTextureCache,
    _ sourceImage: CVImageBuffer,
    _ textureAttributes: CFDictionary?,
    _ pixelFormat: MTLPixelFormat,
    _ width: Int,
    _ height: Int,
    _ planeIndex: Int,
    _ textureOut: UnsafeMutablePointer<CVMetalTexture?>
) -> CVReturn {
    guard let surface = sourceImage.surface else { return kCVReturnError }
    guard planeIndex >= 0, planeIndex < max(surface.planeCount, 1) else { return kCVReturnInvalidArgument }
    let bytesPerRow = surface.bytesPerRowOfPlane(at: planeIndex)
    let room = surface.allocationSize - (surface.baseAddressOfPlane(at: planeIndex) - surface.baseAddress)
    guard width > 0, height > 0, width <= bytesPerRow / (pixelFormat.bytesPerPixel ?? 1), height <= room / max(bytesPerRow, 1) else {
        return kCVReturnPixelBufferNotMetalCompatible
    }
    let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: pixelFormat, width: width, height: height, mipmapped: false)
    func asked(_ key: CFString) -> Int? {
        textureAttributes.flatMap { integer($0, key) } ?? textureCache.attributes.flatMap { integer($0, key) }
    }
    descriptor.usage = asked(kCVMetalTextureUsage).map { MTLTextureUsage(rawValue: UInt(truncatingIfNeeded: $0)) }
        ?? [.shaderRead, .shaderWrite, .renderTarget, .pixelFormatView]
    if let mode = asked(kCVMetalTextureStorageMode).flatMap({ MTLStorageMode(rawValue: UInt(truncatingIfNeeded: $0)) }) { descriptor.storageMode = mode }
    guard let texture = textureCache.device.makeTexture(descriptor: descriptor, iosurface: surface, plane: planeIndex) else {
        return kCVReturnPixelBufferNotMetalCompatible
    }
    textureOut.pointee = CVBuffer(
        pixelBuffer: sourceImage.pixelBuffer, pixelFormatType: sourceImage.pixelFormatType, surface: surface, resource: MetalTexture(texture))
    return kCVReturnSuccess
}

/// Lets go of textures that aren't used. None is kept: each goes with its
/// buffer.
public func CVMetalTextureCacheFlush(_ textureCache: CVMetalTextureCache, _ options: CVOptionFlags) {}
