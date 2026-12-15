import Foundation

/// A picture's memory as a Metal buffer, from a `CVMetalBufferCache`.
public typealias CVMetalBuffer = CVBuffer

private final class MetalBuffer: BufferResource, @unchecked Sendable {

    let buffer: any MTLBuffer

    var encodedSize: CGSize { .zero }

    init(_ buffer: any MTLBuffer) {
        self.buffer = buffer
    }
}

@discardableResult
public func CVMetalBufferGetTypeID() -> CFTypeID { CFTypeID(bitPattern: ObjectIdentifier(MetalBuffer.self).hashValue) }

/// The buffer, over all the picture's planes until this goes; nil for what
/// isn't one.
@discardableResult
public func CVMetalBufferGetBuffer(_ buffer: CVMetalBuffer) -> (any MTLBuffer)? { (buffer.resource as? MetalBuffer)?.buffer }

// MARK: - Cache

/// Makes a device's buffers over pictures' memory.
public final class CVMetalBufferCache: @unchecked Sendable {

    fileprivate let device: any MTLDevice

    fileprivate init(device: any MTLDevice) {
        self.device = device
    }
}

@discardableResult
public func CVMetalBufferCacheGetTypeID() -> CFTypeID { CFTypeID(bitPattern: ObjectIdentifier(CVMetalBufferCache.self).hashValue) }

@discardableResult
public func CVMetalBufferCacheCreate(
    _ allocator: CFAllocator?, _ cacheAttributes: CFDictionary?, _ metalDevice: any MTLDevice, _ cacheOut: UnsafeMutablePointer<CVMetalBufferCache?>
) -> CVReturn {
    cacheOut.pointee = CVMetalBufferCache(device: metalDevice)
    return kCVReturnSuccess
}

/// A buffer over a picture's memory, without a copy:
/// `kCVReturnPixelBufferNotMetalCompatible` for one that isn't an
/// IOSurface's.
@discardableResult
public func CVMetalBufferCacheCreateBufferFromImage(
    _ allocator: CFAllocator?, _ bufferCache: CVMetalBufferCache, _ imageBuffer: CVImageBuffer, _ bufferOut: UnsafeMutablePointer<CVMetalBuffer?>
) -> CVReturn {
    guard let surface = imageBuffer.surface,
        let buffer = bufferCache.device.makeBuffer(
            bytesNoCopy: surface.baseAddress, length: surface.allocationSize, options: .storageModeShared, deallocator: { _, _ in withExtendedLifetime(surface) {} })
    else { return kCVReturnPixelBufferNotMetalCompatible }
    bufferOut.pointee = CVBuffer(
        pixelBuffer: imageBuffer.pixelBuffer, pixelFormatType: imageBuffer.pixelFormatType, surface: surface, resource: MetalBuffer(buffer))
    return kCVReturnSuccess
}

/// Lets go of buffers that aren't used. None is kept: each goes with its
/// own.
public func CVMetalBufferCacheFlush(_ bufferCache: CVMetalBufferCache, _ options: CVOptionFlags) {}
