import Foundation
import MediaCore
import PixelBuffers

extension IOSurface {

    /// The surface over a buffer's pixels, which it keeps.
    convenience init(_ pixels: PixelBuffer, layout: PixelLayout, memory: PixelMemory) {
        let bases = pixels.planes.indices.map { index in pixels.withMutablePlane(index) { $0.baseAddress! } }
        let planes = pixels.planes.enumerated().map { index, plane in
            Plane(
                base: bases[index], width: plane.width, height: plane.height, bytesPerElement: pixels.format.planes[index].bytesPerElement,
                bytesPerRow: plane.bytesPerRow)
        }
        self.init(
            base: bases[0], allocationSize: layout.byteCount - layout.planes[0].offset, pixelFormat: layout.record.type, width: pixels.width,
            height: pixels.height, bytesPerRow: pixels.planes[0].bytesPerRow, bytesPerElement: planes[0].bytesPerElement,
            planes: pixels.format.isPlanar ? planes : [], owner: pixels)
    }

    /// Whether a buffer with these attributes is a surface's: asked for, or
    /// needed by Metal or Core Animation.
    static func isAsked(by attributes: CFDictionary?) -> Bool {
        guard let attributes else { return false }
        return attributes[kCVPixelBufferIOSurfacePropertiesKey] != nil
            || [kCVPixelBufferMetalCompatibilityKey, kCVPixelBufferIOSurfaceCoreAnimationCompatibilityKey].contains { (integer(attributes, $0) ?? 0) != 0 }
    }
}

/// A buffer over a surface's pixels, at its size and in its format, whatever
/// the attributes say: `kCVReturnInvalidPixelFormat` for a surface without
/// one.
@discardableResult
public func CVPixelBufferCreateWithIOSurface(
    _ allocator: CFAllocator?,
    _ surface: IOSurfaceRef,
    _ pixelBufferAttributes: CFDictionary?,
    _ pixelBufferOut: UnsafeMutablePointer<Unmanaged<CVPixelBuffer>?>
) -> CVReturn {
    guard let format = PixelFormatRecord.of(surface.pixelFormat)?.format else { return kCVReturnInvalidPixelFormat }
    guard surface.width > 0, surface.height > 0 else { return kCVReturnInvalidSize }
    let planes = format.isPlanar
        ? surface.planes.map { (base: $0.base, bytesPerRow: $0.bytesPerRow) } : [(base: surface.base, bytesPerRow: surface.bytesPerRow)]
    guard planes.count == format.planes.count else { return kCVReturnInvalidArgument }
    // Its rows hold the format's, and its memory all of them.
    for (plane, given) in zip(format.planes, planes) {
        let size = plane.size(width: surface.width, height: surface.height)
        guard given.bytesPerRow >= size.width * plane.bytesPerElement,
            given.base - surface.base + given.bytesPerRow * size.height <= surface.allocationSize
        else { return kCVReturnInvalidArgument }
    }
    let pixels = PixelBuffer(
        width: surface.width, height: surface.height, format: format, color: ColorInfo(pixelFormatType: surface.pixelFormat), planesNoCopy: planes
    ) {
        withExtendedLifetime(surface) {}
    }
    let buffer = CVBuffer(
        pixelBuffer: pixels, pixelFormatType: surface.pixelFormat, dataSize: surface.allocationSize, creationAttributes: pixelBufferAttributes,
        surface: surface)
    pixelBufferOut.pointee = Unmanaged.passRetained(buffer)
    return kCVReturnSuccess
}

/// The surface a buffer's pixels are in, which the buffer keeps; nil for one
/// whose attributes asked for none.
@discardableResult
public func CVPixelBufferGetIOSurface(_ pixelBuffer: CVPixelBuffer?) -> Unmanaged<IOSurfaceRef>? {
    pixelBuffer?.surface.map { Unmanaged.passUnretained($0) }
}

extension CVMutablePixelBuffer {

    /// A buffer over a surface that nothing else is to use, at the surface's
    /// size and in its format.
    public init(unsafeBacking ioSurface: IOSurface, matching attributes: CVPixelBufferCreationAttributes) throws {
        var buffer: Unmanaged<CVPixelBuffer>?
        try CVError.check(CVPixelBufferCreateWithIOSurface(nil, ioSurface, CVPixelBufferAttributes(attributes).dictionary, &buffer))
        guard let buffer else { throw CVError.allocationFailed }
        self.init(unsafeBuffer: buffer.takeRetainedValue())
        if let attached = attributes.attachments { attachments.update(from: attached) }
    }
}

extension CVPixelBufferRepresentable where Self: ~Copyable {

    /// Gives the surface the pixels are in, if they're in one, which mustn't
    /// be kept, or written unless this can be.
    public func withUnsafeBackingIOSurfaceIfPresent<R>(_ block: (IOSurface) throws -> sending R) rethrows -> sending R? {
        guard let surface = unsafeBuffer.surface else { return nil }
        return try block(surface)
    }
}
