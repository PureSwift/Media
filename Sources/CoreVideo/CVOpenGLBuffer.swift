import Foundation

/// A buffer for OpenGL to draw into. macOS no longer makes any, and nor does
/// this: `CVOpenGLBufferCreate` gives the error that macOS does.
public typealias CVOpenGLBuffer = CVImageBuffer

private final class OpenGLBuffer {}

@discardableResult
public func CVOpenGLBufferGetTypeID() -> CFTypeID { CFTypeID(bitPattern: ObjectIdentifier(OpenGLBuffer.self).hashValue) }

/// Makes nothing, as on macOS: `kCVReturnError`, or
/// `kCVReturnInvalidArgument` for no size.
@discardableResult
public func CVOpenGLBufferCreate(
    _ allocator: CFAllocator?, _ width: Int, _ height: Int, _ attributes: CFDictionary?, _ bufferOut: UnsafeMutablePointer<CVOpenGLBuffer?>
) -> CVReturn {
    width > 0 && height > 0 ? kCVReturnError : kCVReturnInvalidArgument
}

/// Nil: no buffer is one of these.
@discardableResult
public func CVOpenGLBufferGetAttributes(_ openGLBuffer: CVOpenGLBuffer) -> Unmanaged<CFDictionary>? { nil }

/// `kCVReturnInvalidArgument`: no buffer is one of these.
@discardableResult
public func CVOpenGLBufferAttach(
    _ openGLBuffer: CVOpenGLBuffer, _ cglContext: CGLContextObj, _ face: GLenum, _ level: GLint, _ screen: GLint
) -> CVReturn {
    kCVReturnInvalidArgument
}
