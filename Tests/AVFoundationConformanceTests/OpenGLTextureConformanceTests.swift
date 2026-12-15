#if !canImport(Darwin) || os(macOS)
import CoreVideo
import Foundation
import Testing
#if canImport(Darwin)
import OpenGL.GL
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

/// Pictures as OpenGL's textures, in a context without a window.
@Suite(.serialized, .enabled(if: Context.make() != nil)) struct OpenGLTextureConformanceTests {

    private func buffer(_ type: OSType, _ bytes: [UInt8]) throws -> CVPixelBuffer {
        var made: CVPixelBuffer?
        CVPixelBufferCreate(nil, 6, 4, type, nil, &made)
        let buffer = try #require(made)
        guard !CVPixelBufferIsPlanar(buffer) else { return buffer }
        CVPixelBufferLockBaseAddress(buffer, [])
        let base = try #require(CVPixelBufferGetBaseAddress(buffer)), row = CVPixelBufferGetBytesPerRow(buffer)
        for y in 0..<4 { for x in 0..<row { base.storeBytes(of: bytes[x % bytes.count], toByteOffset: y * row + x, as: UInt8.self) } }
        CVPixelBufferUnlockBaseAddress(buffer, [])
        return buffer
    }

    private func cache(_ context: Context) throws -> CVOpenGLTextureCache {
        var cache: CVOpenGLTextureCache?
        #expect(CVOpenGLTextureCacheCreate(nil, nil, context.context, context.format, nil, &cache) == kCVReturnSuccess)
        return try #require(cache)
    }

    @Test func texturesAreOfAPicture() throws {
        let context = try #require(Context.make())
        defer { context.end() }
        let cache = try cache(context)
        // Red, green, blue and alpha, however they're ordered.
        for (type, bytes) in [
            (kCVPixelFormatType_32BGRA, [30, 20, 10, 255]), (kCVPixelFormatType_32ARGB, [255, 10, 20, 30]), (kCVPixelFormatType_24RGB, [10, 20, 30]),
        ] as [(OSType, [UInt8])] {
            var made: CVOpenGLTexture?
            #expect(CVOpenGLTextureCacheCreateTextureFromImage(nil, cache, try buffer(type, bytes), nil, &made) == kCVReturnSuccess)
            let texture = try #require(made)
            #expect(CVOpenGLTextureGetName(texture) != 0)
            #expect(CVOpenGLTextureGetTarget(texture) == 0x84F5)
            #expect(CVOpenGLTextureIsFlipped(texture))
            #expect(CVImageBufferGetEncodedSize(texture) == CGSize(width: 6, height: 4))
            var (a, b, c, d) = ([9, 9] as [Float], [9, 9] as [Float], [9, 9] as [Float], [9, 9] as [Float])
            CVOpenGLTextureGetCleanTexCoords(texture, &a, &b, &c, &d)
            #expect([a, b, c, d] == [[0, 4], [6, 4], [6, 0], [0, 0]])
            #expect(context.pixel(CVOpenGLTextureGetTarget(texture), CVOpenGLTextureGetName(texture)) == [10, 20, 30, 255])
        }
        CVOpenGLTextureCacheFlush(cache, 0)
    }

    @Test func someFormatsAreNotTextures() throws {
        let context = try #require(Context.make())
        defer { context.end() }
        let cache = try cache(context)
        var texture: CVOpenGLTexture?
        for (type, status) in [
            (kCVPixelFormatType_422YpCbCr8, kCVReturnSuccess), (kCVPixelFormatType_OneComponent8, kCVReturnSuccess),
            (kCVPixelFormatType_64RGBAHalf, kCVReturnSuccess),
            (kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, kCVReturnPixelBufferNotOpenGLCompatible),
            (kCVPixelFormatType_420YpCbCr8Planar, kCVReturnPixelBufferNotOpenGLCompatible),
            (kCVPixelFormatType_64ARGB, kCVReturnPixelBufferNotOpenGLCompatible),
        ] as [(OSType, CVReturn)] {
            #expect(CVOpenGLTextureCacheCreateTextureFromImage(nil, cache, try buffer(type, [0]), nil, &texture) == status)
        }
        let picture = try buffer(kCVPixelFormatType_32BGRA, [0])
        #expect(CVOpenGLTextureGetName(picture) == 0 && CVOpenGLTextureGetTarget(picture) == 0)
        #expect(!CVOpenGLTextureIsFlipped(picture))
    }

    #if !canImport(Darwin)
    /// OpenGL ES has no rectangles: its textures are as an iPhone's, whether
    /// or not its context is current.
    @Test(arguments: [2, 3]) func texturesAreOpenGLESsToo(version: Int32) throws {
        let context = try #require(Context.make(esVersion: version))
        defer { context.end() }
        let cache = try cache(context)
        context.end()
        for (type, bytes) in [
            (kCVPixelFormatType_32BGRA, [30, 20, 10, 255]), (kCVPixelFormatType_32ARGB, [255, 10, 20, 30]), (kCVPixelFormatType_24RGB, [10, 20, 30]),
        ] as [(OSType, [UInt8])] {
            var made: CVOpenGLTexture?
            #expect(CVOpenGLTextureCacheCreateTextureFromImage(nil, cache, try buffer(type, bytes), nil, &made) == kCVReturnSuccess)
            let texture = try #require(made)
            #expect(CVOpenGLTextureGetTarget(texture) == 0x0DE1)
            var (a, b, c, d) = ([9, 9] as [Float], [9, 9] as [Float], [9, 9] as [Float], [9, 9] as [Float])
            CVOpenGLTextureGetCleanTexCoords(texture, &a, &b, &c, &d)
            #expect([a, b, c, d] == [[0, 1], [1, 1], [1, 0], [0, 0]])
            context.begin()
            #expect(context.drawnPixel(CVOpenGLTextureGetName(texture)) == [10, 20, 30, 255])
            context.end()
        }
    }
    #endif

    /// macOS keeps the functions, and makes no buffers.
    @Test func buffersAreNoLongerMade() throws {
        var buffer: CVOpenGLBuffer?
        #expect(CVOpenGLBufferCreate(nil, 16, 8, nil, &buffer) == kCVReturnError)
        #expect(CVOpenGLBufferCreate(nil, 0, 8, nil, &buffer) == kCVReturnInvalidArgument)
        #expect(buffer == nil)
        var made: CVOpenGLBufferPool?
        let size = [kCVOpenGLBufferWidth: 16, kCVOpenGLBufferHeight: 8] as [CFString: Any] as CFDictionary
        #expect(CVOpenGLBufferPoolCreate(nil, nil, size, &made) == kCVReturnSuccess)
        let pool = try #require(made)
        #expect(CVOpenGLBufferPoolGetOpenGLBufferAttributes(pool)?.takeUnretainedValue() == size)
        #expect(CVOpenGLBufferPoolCreateOpenGLBuffer(nil, pool, &buffer) == kCVReturnError)
        #expect(CVOpenGLBufferGetAttributes(try self.buffer(kCVPixelFormatType_32BGRA, [0])) == nil)
    }
}

/// A context, current on this thread until it ends.
private struct Context {

    let context: CGLContextObj
    let format: CGLPixelFormatObj

    #if canImport(Darwin)
    static func make() -> Context? {
        var format: CGLPixelFormatObj?, count: GLint = 0, context: CGLContextObj?
        var attributes = [CGLPixelFormatAttribute(0)]
        guard CGLChoosePixelFormat(&attributes, &format, &count) == kCGLNoError, let format, CGLCreateContext(format, nil, &context) == kCGLNoError,
            let context, CGLSetCurrentContext(context) == kCGLNoError
        else { return nil }
        return Context(context: context, format: format)
    }

    func end() { CGLSetCurrentContext(nil) }

    func pixel(_ target: GLenum, _ name: GLuint) -> [UInt8] {
        var pixels = [UInt8](repeating: 0, count: 6 * 4 * 4)
        glBindTexture(target, name)
        glGetTexImage(target, 0, GLenum(GL_RGBA), GLenum(GL_UNSIGNED_BYTE), &pixels)
        return Array(pixels[..<4])
    }
    #else
    private static func find<T>(_ name: String, _ type: T.Type) -> T? {
        dlopen("libEGL.so.1", RTLD_NOW).flatMap { dlsym($0, name) }.map { unsafeBitCast($0, to: type) }
    }

    private nonisolated(unsafe) static let display: OpaquePointer? = {
        typealias PlatformDisplay = @convention(c) (UInt32, OpaquePointer?, UnsafePointer<Int>?) -> OpaquePointer?
        typealias Initialize = @convention(c) (OpaquePointer?, UnsafeMutablePointer<Int32>?, UnsafeMutablePointer<Int32>?) -> UInt32
        // Mesa's, without a screen.
        guard let display = find("eglGetPlatformDisplay", PlatformDisplay.self)?(0x31DD, nil, nil),
            find("eglInitialize", Initialize.self)?(display, nil, nil) == 1
        else { return nil }
        return display
    }()

    static func make(esVersion: Int32? = nil) -> Context? {
        typealias ChooseConfig = @convention(c) (
            OpaquePointer?, UnsafePointer<Int32>, UnsafeMutablePointer<OpaquePointer?>, Int32, UnsafeMutablePointer<Int32>
        ) -> UInt32
        typealias CreateContext = @convention(c) (OpaquePointer?, OpaquePointer?, OpaquePointer?, UnsafePointer<Int32>?) -> OpaquePointer?
        var config: OpaquePointer?, count: Int32 = 0
        guard let display, find("eglBindAPI", (@convention(c) (UInt32) -> UInt32).self)?(esVersion == nil ? 0x30A2 : 0x30A0) == 1,
            find("eglChooseConfig", ChooseConfig.self)?(display, [0x3033, 0, 0x3040, esVersion == nil ? 8 : 4, 0x3038], &config, 1, &count) == 1, let config,
            let context = find("eglCreateContext", CreateContext.self)?(display, config, nil, esVersion.map { [0x3098, $0, 0x3038] } ?? [0x3038]), makeCurrent(context)
        else { return nil }
        return Context(context: context, format: config)
    }

    @discardableResult
    private static func makeCurrent(_ context: OpaquePointer?) -> Bool {
        typealias MakeCurrent = @convention(c) (OpaquePointer?, OpaquePointer?, OpaquePointer?, OpaquePointer?) -> UInt32
        return find("eglMakeCurrent", MakeCurrent.self)?(display, nil, nil, context) == 1
    }

    func begin() { Self.makeCurrent(context) }

    func end() { Self.makeCurrent(nil) }

    /// A 2D texture's first pixel, as a framebuffer reads it.
    func drawnPixel(_ name: GLuint) -> [UInt8] {
        typealias GetProcAddress = @convention(c) (UnsafePointer<CChar>) -> UnsafeMutableRawPointer?
        let find = Self.find("eglGetProcAddress", GetProcAddress.self)!
        let generate = unsafeBitCast(find("glGenFramebuffers"), to: (@convention(c) (Int32, UnsafeMutablePointer<GLuint>) -> Void).self)
        let bind = unsafeBitCast(find("glBindFramebuffer"), to: (@convention(c) (GLenum, GLuint) -> Void).self)
        let attach = unsafeBitCast(find("glFramebufferTexture2D"), to: (@convention(c) (GLenum, GLenum, GLenum, GLuint, GLint) -> Void).self)
        let read = unsafeBitCast(
            find("glReadPixels"), to: (@convention(c) (GLint, GLint, Int32, Int32, GLenum, GLenum, UnsafeMutableRawPointer) -> Void).self)
        var framebuffer: GLuint = 0, pixel = [UInt8](repeating: 0, count: 4)
        generate(1, &framebuffer)
        bind(0x8D40, framebuffer)
        attach(0x8D40, 0x8CE0, 0x0DE1, name, 0)
        read(0, 0, 1, 1, 0x1908, 0x1401, &pixel)
        bind(0x8D40, 0)
        return pixel
    }

    func pixel(_ target: GLenum, _ name: GLuint) -> [UInt8] {
        typealias GetProcAddress = @convention(c) (UnsafePointer<CChar>) -> UnsafeMutableRawPointer?
        let find = Self.find("eglGetProcAddress", GetProcAddress.self)!
        let bind = unsafeBitCast(find("glBindTexture"), to: (@convention(c) (GLenum, GLuint) -> Void).self)
        let get = unsafeBitCast(find("glGetTexImage"), to: (@convention(c) (GLenum, GLint, GLenum, GLenum, UnsafeMutableRawPointer) -> Void).self)
        var pixels = [UInt8](repeating: 0, count: 6 * 4 * 4)
        bind(target, name)
        get(target, 0, 0x1908, 0x1401, &pixels)
        return Array(pixels[..<4])
    }
    #endif
}
#endif
