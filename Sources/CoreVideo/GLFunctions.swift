import Foundation
#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#elseif canImport(Android)
import Android
#endif

// OpenGL's types, and a context's. Apple's are from CGL; here a context is
// EGL's `EGLContext`, and a pixel format its `EGLConfig`.

public typealias GLenum = UInt32
public typealias GLuint = UInt32
public typealias GLint = Int32
public typealias GLfloat = Float

/// An `EGLContext`.
public typealias CGLContextObj = OpaquePointer

/// An `EGLConfig`.
public typealias CGLPixelFormatObj = OpaquePointer

let GL_TEXTURE_2D: GLenum = 0x0DE1
let GL_TEXTURE_RECTANGLE: GLenum = 0x84F5

/// EGL, found when it's first needed: a program that uses OpenGL has loaded
/// it, and one that doesn't needn't have it.
struct EGLFunctions: @unchecked Sendable {

    typealias Display = OpaquePointer
    typealias Surface = OpaquePointer

    let getCurrentContext: @convention(c) () -> CGLContextObj?
    let getCurrentDisplay: @convention(c) () -> Display?
    let getCurrentSurface: @convention(c) (Int32) -> Surface?
    let makeCurrent: @convention(c) (Display?, Surface?, Surface?, CGLContextObj?) -> UInt32
    let getProcAddress: @convention(c) (UnsafePointer<CChar>) -> UnsafeMutableRawPointer?

    static let shared = EGLFunctions()

    private init?() {
        guard let library = dlopen("libEGL.so.1", RTLD_NOW) ?? dlopen("libEGL.so", RTLD_NOW),
            let getCurrentContext = dlsym(library, "eglGetCurrentContext"), let getCurrentDisplay = dlsym(library, "eglGetCurrentDisplay"),
            let getCurrentSurface = dlsym(library, "eglGetCurrentSurface"), let makeCurrent = dlsym(library, "eglMakeCurrent"),
            let getProcAddress = dlsym(library, "eglGetProcAddress")
        else { return nil }
        self.getCurrentContext = unsafeBitCast(getCurrentContext, to: (@convention(c) () -> CGLContextObj?).self)
        self.getCurrentDisplay = unsafeBitCast(getCurrentDisplay, to: (@convention(c) () -> Display?).self)
        self.getCurrentSurface = unsafeBitCast(getCurrentSurface, to: (@convention(c) (Int32) -> Surface?).self)
        self.makeCurrent = unsafeBitCast(makeCurrent, to: (@convention(c) (Display?, Surface?, Surface?, CGLContextObj?) -> UInt32).self)
        self.getProcAddress = unsafeBitCast(getProcAddress, to: (@convention(c) (UnsafePointer<CChar>) -> UnsafeMutableRawPointer?).self)
    }
}

/// The functions of OpenGL's that textures are made with, for the context
/// that's current.
struct GLFunctions: @unchecked Sendable {

    let genTextures: @convention(c) (Int32, UnsafeMutablePointer<GLuint>) -> Void
    let deleteTextures: @convention(c) (Int32, UnsafePointer<GLuint>) -> Void
    let bindTexture: @convention(c) (GLenum, GLuint) -> Void
    let texParameteri: @convention(c) (GLenum, GLenum, GLint) -> Void
    let pixelStorei: @convention(c) (GLenum, GLint) -> Void
    let getIntegerv: @convention(c) (GLenum, UnsafeMutablePointer<GLint>) -> Void
    let getError: @convention(c) () -> GLenum
    let bindBuffer: @convention(c) (GLenum, GLuint) -> Void
    let texImage2D: @convention(c) (GLenum, GLint, GLint, Int32, Int32, GLint, GLenum, GLenum, UnsafeRawPointer?) -> Void

    /// Whether it's OpenGL ES, which has no rectangles, nor BGRA.
    let isES: Bool
    let majorVersion: Int

    init?(_ egl: EGLFunctions) {
        func find<T>(_ name: String, _ type: T.Type) -> T? { egl.getProcAddress(name).map { unsafeBitCast($0, to: type) } }
        guard let genTextures = find("glGenTextures", (@convention(c) (Int32, UnsafeMutablePointer<GLuint>) -> Void).self),
            let deleteTextures = find("glDeleteTextures", (@convention(c) (Int32, UnsafePointer<GLuint>) -> Void).self),
            let bindTexture = find("glBindTexture", (@convention(c) (GLenum, GLuint) -> Void).self),
            let texParameteri = find("glTexParameteri", (@convention(c) (GLenum, GLenum, GLint) -> Void).self),
            let pixelStorei = find("glPixelStorei", (@convention(c) (GLenum, GLint) -> Void).self),
            let getIntegerv = find("glGetIntegerv", (@convention(c) (GLenum, UnsafeMutablePointer<GLint>) -> Void).self),
            let getError = find("glGetError", (@convention(c) () -> GLenum).self),
            let bindBuffer = find("glBindBuffer", (@convention(c) (GLenum, GLuint) -> Void).self),
            let texImage2D = find(
                "glTexImage2D", (@convention(c) (GLenum, GLint, GLint, Int32, Int32, GLint, GLenum, GLenum, UnsafeRawPointer?) -> Void).self),
            let getString = find("glGetString", (@convention(c) (GLenum) -> UnsafePointer<CChar>?).self),
            let version = getString(0x1F02).map({ String(cString: $0) })
        else { return nil }
        self.genTextures = genTextures
        self.deleteTextures = deleteTextures
        self.bindTexture = bindTexture
        self.texParameteri = texParameteri
        self.pixelStorei = pixelStorei
        self.getIntegerv = getIntegerv
        self.getError = getError
        self.bindBuffer = bindBuffer
        self.texImage2D = texImage2D
        isES = version.hasPrefix("OpenGL ES")
        majorVersion = version.first(where: \.isNumber).flatMap { $0.wholeNumberValue } ?? 2
    }

    func integer(_ name: GLenum) -> GLint {
        var value: GLint = 0
        getIntegerv(name, &value)
        return value
    }
}

/// A context, and how to make it current.
final class GLContext: @unchecked Sendable {

    private let egl: EGLFunctions
    private let context: CGLContextObj
    private let display: EGLFunctions.Display
    let gl: GLFunctions

    /// Nil for a context that isn't current, when none of its display is:
    /// EGL doesn't say which display it's of.
    init?(_ context: CGLContextObj) {
        guard let egl = EGLFunctions.shared, let display = egl.getCurrentDisplay() else { return nil }
        self.egl = egl
        self.context = context
        self.display = display
        guard let gl = Self.current(egl, display, context, { GLFunctions(egl) }) ?? nil else { return nil }
        self.gl = gl
    }

    /// Runs `body` with the context current, and then puts back the one that
    /// was; nil if it can't be made so.
    func run<R>(_ body: (GLFunctions) -> R) -> R? { Self.current(egl, display, context) { body(gl) } }

    private static func current<R>(_ egl: EGLFunctions, _ display: EGLFunctions.Display, _ context: CGLContextObj, _ body: () -> R) -> R? {
        let before = egl.getCurrentContext()
        if before == context { return body() }
        let beforeDisplay = egl.getCurrentDisplay(), draw = egl.getCurrentSurface(0x3059), read = egl.getCurrentSurface(0x305A)
        guard egl.makeCurrent(display, nil, nil, context) != 0 else { return nil }
        defer { _ = egl.makeCurrent(beforeDisplay ?? display, draw, read, before) }
        return body()
    }
}
