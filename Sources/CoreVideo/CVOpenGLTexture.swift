import Foundation
import Synchronization

/// A picture as an OpenGL texture, from a `CVOpenGLTextureCache`.
public typealias CVOpenGLTexture = CVImageBuffer

@discardableResult
public func CVOpenGLTextureGetTypeID() -> CFTypeID { CFTypeID(bitPattern: ObjectIdentifier(GLTexture.self).hashValue) }

/// `GL_TEXTURE_RECTANGLE`, as Apple's on a Mac; or `GL_TEXTURE_2D` for
/// OpenGL ES, as Apple's on an iPhone. 0 for what isn't a texture.
@discardableResult
public func CVOpenGLTextureGetTarget(_ image: CVOpenGLTexture) -> GLenum { (image.resource as? GLTexture)?.target ?? 0 }

/// The texture's name, which is its until the buffer goes; 0 for what isn't
/// a texture.
@discardableResult
public func CVOpenGLTextureGetName(_ image: CVOpenGLTexture) -> GLuint { (image.resource as? GLTexture)?.name ?? 0 }

/// Whether the picture's first row is at the bottom of OpenGL's coordinates:
/// it is for any texture.
@discardableResult
public func CVOpenGLTextureIsFlipped(_ image: CVOpenGLTexture) -> Bool { image.resource is GLTexture }

/// Where the picture's corners are in the texture, as two numbers each: in
/// pixels for a rectangle, and from 0 to 1 for a 2D texture.
public func CVOpenGLTextureGetCleanTexCoords(
    _ image: CVOpenGLTexture,
    _ lowerLeft: UnsafeMutablePointer<GLfloat>,
    _ lowerRight: UnsafeMutablePointer<GLfloat>,
    _ upperRight: UnsafeMutablePointer<GLfloat>,
    _ upperLeft: UnsafeMutablePointer<GLfloat>
) {
    guard let texture = image.resource as? GLTexture else { return }
    let isRectangle = texture.target == GL_TEXTURE_RECTANGLE
    let width = isRectangle ? Float(texture.width) : 1, height = isRectangle ? Float(texture.height) : 1
    (lowerLeft[0], lowerLeft[1]) = (0, height)
    (lowerRight[0], lowerRight[1]) = (width, height)
    (upperRight[0], upperRight[1]) = (width, 0)
    (upperLeft[0], upperLeft[1]) = (0, 0)
}

// MARK: - Cache

/// Makes textures of pictures in a context.
///
/// Apple's textures are over the picture's own memory, where they can be:
/// these are a copy of it, made with the texture.
public final class CVOpenGLTextureCache: @unchecked Sendable {

    let context: GLContext

    /// Textures that went, to delete once the context's current.
    private let gone = Mutex<[GLuint]>([])

    fileprivate init(context: GLContext) {
        self.context = context
    }

    deinit {
        _ = context.run(deletePending)
    }

    func delete(_ name: GLuint) { gone.withLock { $0.append(name) } }

    func deletePending(_ gl: GLFunctions) {
        let names = gone.withLock { names in
            defer { names.removeAll() }
            return names
        }
        if !names.isEmpty { gl.deleteTextures(Int32(names.count), names) }
    }
}

/// A cache of textures for a context, which must be EGL's, and current, or
/// another of its display's be: `kCVReturnInvalidArgument` for any else.
@discardableResult
public func CVOpenGLTextureCacheCreate(
    _ allocator: CFAllocator?,
    _ cacheAttributes: CFDictionary?,
    _ cglContext: CGLContextObj,
    _ cglPixelFormat: CGLPixelFormatObj,
    _ textureAttributes: CFDictionary?,
    _ cacheOut: UnsafeMutablePointer<CVOpenGLTextureCache?>
) -> CVReturn {
    guard let context = GLContext(cglContext) else { return kCVReturnInvalidArgument }
    cacheOut.pointee = CVOpenGLTextureCache(context: context)
    return kCVReturnSuccess
}

/// A texture of a picture as it is now: RGB, gray, or 4:2:2 YUV, which is
/// made RGB. `kCVReturnPixelBufferNotOpenGLCompatible` for any other.
@discardableResult
public func CVOpenGLTextureCacheCreateTextureFromImage(
    _ allocator: CFAllocator?,
    _ textureCache: CVOpenGLTextureCache,
    _ sourceImage: CVImageBuffer,
    _ attributes: CFDictionary?,
    _ textureOut: UnsafeMutablePointer<CVOpenGLTexture?>
) -> CVReturn {
    switch textureCache.texture(of: sourceImage) {
    case .success(let texture):
        textureOut.pointee = CVBuffer(pixelBuffer: sourceImage.pixelBuffer, pixelFormatType: sourceImage.pixelFormatType, resource: texture)
        return kCVReturnSuccess
    case .failure(let error):
        return error.rawValue
    }
}

/// Deletes the textures that have gone.
public func CVOpenGLTextureCacheFlush(_ textureCache: CVOpenGLTextureCache, _ options: CVOptionFlags) {
    _ = textureCache.context.run(textureCache.deletePending)
}

@discardableResult
public func CVOpenGLTextureCacheGetTypeID() -> CFTypeID { CFTypeID(bitPattern: ObjectIdentifier(CVOpenGLTextureCache.self).hashValue) }
