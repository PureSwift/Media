import Foundation

/// What would make OpenGL's buffers alike. As on macOS, it's made, and keeps
/// its attributes, but makes no buffers.
public final class CVOpenGLBufferPool: @unchecked Sendable {

    fileprivate let attributes: CFDictionary?
    fileprivate let bufferAttributes: CFDictionary

    fileprivate init(attributes: CFDictionary?, bufferAttributes: CFDictionary) {
        self.attributes = attributes
        self.bufferAttributes = bufferAttributes
    }
}

@discardableResult
public func CVOpenGLBufferPoolGetTypeID() -> CFTypeID { CFTypeID(bitPattern: ObjectIdentifier(CVOpenGLBufferPool.self).hashValue) }

/// `kCVReturnInvalidArgument` without the buffers' attributes, which crash
/// Apple's when they're nil.
@discardableResult
public func CVOpenGLBufferPoolCreate(
    _ allocator: CFAllocator?, _ poolAttributes: CFDictionary?, _ openGLBufferAttributes: CFDictionary?,
    _ poolOut: UnsafeMutablePointer<CVOpenGLBufferPool?>
) -> CVReturn {
    guard let openGLBufferAttributes else { return kCVReturnInvalidArgument }
    poolOut.pointee = CVOpenGLBufferPool(attributes: poolAttributes, bufferAttributes: openGLBufferAttributes)
    return kCVReturnSuccess
}

/// The pool's attributes, which it keeps.
@discardableResult
public func CVOpenGLBufferPoolGetAttributes(_ pool: CVOpenGLBufferPool) -> Unmanaged<CFDictionary>? {
    pool.attributes.map { Unmanaged.passUnretained($0) }
}

/// The buffers' attributes, which the pool keeps.
@discardableResult
public func CVOpenGLBufferPoolGetOpenGLBufferAttributes(_ pool: CVOpenGLBufferPool) -> Unmanaged<CFDictionary>? {
    Unmanaged.passUnretained(pool.bufferAttributes)
}

/// `kCVReturnError`, as on macOS.
@discardableResult
public func CVOpenGLBufferPoolCreateOpenGLBuffer(
    _ allocator: CFAllocator?, _ openGLBufferPool: CVOpenGLBufferPool, _ openGLBufferOut: UnsafeMutablePointer<CVOpenGLBuffer?>
) -> CVReturn {
    kCVReturnError
}
