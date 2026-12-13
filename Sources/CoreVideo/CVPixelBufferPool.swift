import MediaCore
import PixelBuffers

/// Makes pixel buffers of one size and format, reusing the memory of those
/// that went: PixelBuffers' `PixelBufferPool`.
public final class CVPixelBufferPool: @unchecked Sendable {

    let pool: PixelBufferPool

    let pixelFormatType: OSType

    /// The attributes the pool was made with.
    let attributes: CFDictionary?

    let pixelBufferAttributes: CFDictionary

    init(pool: PixelBufferPool, pixelFormatType: OSType, attributes: CFDictionary?, pixelBufferAttributes: CFDictionary) {
        self.pool = pool
        self.pixelFormatType = pixelFormatType
        self.attributes = attributes
        self.pixelBufferAttributes = pixelBufferAttributes
    }
}

public struct CVPixelBufferPoolFlushFlags: OptionSet, Sendable {

    public var rawValue: CVOptionFlags

    public init(rawValue: CVOptionFlags) {
        self.rawValue = rawValue
    }

    /// Frees all the memory not in use, not only what is past the pool's
    /// limits.
    public static let excessBuffers = CVPixelBufferPoolFlushFlags(rawValue: 1)
}

/// A pool of buffers whose width, height and format the pixel buffer
/// attributes say; `kCVReturnInvalidPixelBufferAttributes` if they don't.
public func CVPixelBufferPoolCreate(
    _ allocator: CFAllocator?,
    _ poolAttributes: CFDictionary?,
    _ pixelBufferAttributes: CFDictionary?,
    _ poolOut: UnsafeMutablePointer<CVPixelBufferPool?>
) -> CVReturn {
    guard let pixelBufferAttributes,
        let width = integer(pixelBufferAttributes, kCVPixelBufferWidthKey),
        let height = integer(pixelBufferAttributes, kCVPixelBufferHeightKey),
        let type = integer(pixelBufferAttributes, kCVPixelBufferPixelFormatTypeKey),
        width > 0, height > 0
    else { return kCVReturnInvalidPixelBufferAttributes }
    let pixelFormatType = OSType(truncatingIfNeeded: type)
    guard let format = PixelFormat(pixelFormatType: pixelFormatType) else { return kCVReturnInvalidPixelFormat }
    let minimum = poolAttributes.flatMap { integer($0, kCVPixelBufferPoolMinimumBufferCountKey) } ?? 0
    let pool = PixelBufferPool(
        width: width,
        height: height,
        format: format,
        rowAlignment: rowAlignment(pixelBufferAttributes),
        maximumIdleCount: max(minimum, 4)
    )
    poolOut.pointee = CVPixelBufferPool(
        pool: pool,
        pixelFormatType: pixelFormatType,
        attributes: poolAttributes,
        pixelBufferAttributes: pixelBufferAttributes
    )
    return kCVReturnSuccess
}

/// A buffer of the pool's: the memory of one that went, if there is one,
/// with whatever pixels it last held; else new memory, its bytes 0.
public func CVPixelBufferPoolCreatePixelBuffer(
    _ allocator: CFAllocator?,
    _ pixelBufferPool: CVPixelBufferPool,
    _ pixelBufferOut: UnsafeMutablePointer<CVPixelBuffer?>
) -> CVReturn {
    let reused = pixelBufferPool.pool.idleCount > 0
    let pixels = pixelBufferPool.pool.makeBuffer(color: ColorInfo(pixelFormatType: pixelBufferPool.pixelFormatType))
    if !reused {
        for plane in pixels.planes.indices {
            pixels.withMutablePlane(plane) { _ = $0.initializeMemory(as: UInt8.self, repeating: 0) }
        }
    }
    pixelBufferOut.pointee = CVBuffer(pixelBuffer: pixels, pixelFormatType: pixelBufferPool.pixelFormatType, pool: pixelBufferPool)
    return kCVReturnSuccess
}

/// The attributes the pool was made with, if any.
public func CVPixelBufferPoolGetAttributes(_ pool: CVPixelBufferPool) -> CFDictionary? {
    pool.attributes
}

/// The attributes the pool's buffers were asked for with.
public func CVPixelBufferPoolGetPixelBufferAttributes(_ pool: CVPixelBufferPool) -> CFDictionary? {
    pool.pixelBufferAttributes
}

/// Frees the memory of buffers not in use.
public func CVPixelBufferPoolFlush(_ pool: CVPixelBufferPool, _ options: CVPixelBufferPoolFlushFlags) {
    pool.pool.flush()
}

// MARK: - Attribute keys

public nonisolated(unsafe) let kCVPixelBufferPoolMinimumBufferCountKey: CFString = "MinimumBufferCount"
public nonisolated(unsafe) let kCVPixelBufferPoolMaximumBufferAgeKey: CFString = "MaximumBufferAge"
