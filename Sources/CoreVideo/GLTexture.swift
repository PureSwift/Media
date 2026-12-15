import Foundation

/// How OpenGL takes a pixel format.
enum GLTextureFormat: Equatable {

    /// As it is: the texture's format, the pixels', and their type.
    case direct(internal: GLint, format: GLenum, type: GLenum, bytes: Int)

    /// Converted to RGBA here.
    case converted

    static func of(_ type: OSType) -> GLTextureFormat? {
        switch type {
        case kCVPixelFormatType_32BGRA: .direct(internal: 0x8058, format: 0x80E1, type: 0x8367, bytes: 4)
        case kCVPixelFormatType_32ARGB: .direct(internal: 0x8058, format: 0x80E1, type: 0x8035, bytes: 4)
        case kCVPixelFormatType_24RGB: .direct(internal: 0x8051, format: 0x1907, type: 0x1401, bytes: 3)
        case kCVPixelFormatType_OneComponent8: .direct(internal: 0x8229, format: 0x1903, type: 0x1401, bytes: 1)
        case kCVPixelFormatType_TwoComponent8: .direct(internal: 0x822B, format: 0x8227, type: 0x1401, bytes: 2)
        case kCVPixelFormatType_OneComponent16Half: .direct(internal: 0x822D, format: 0x1903, type: 0x140B, bytes: 2)
        case kCVPixelFormatType_TwoComponent16Half: .direct(internal: 0x822F, format: 0x8227, type: 0x140B, bytes: 4)
        case kCVPixelFormatType_OneComponent32Float: .direct(internal: 0x822E, format: 0x1903, type: 0x1406, bytes: 4)
        case kCVPixelFormatType_TwoComponent32Float: .direct(internal: 0x8230, format: 0x8227, type: 0x1406, bytes: 8)
        case kCVPixelFormatType_64RGBAHalf: .direct(internal: 0x881A, format: 0x1908, type: 0x140B, bytes: 8)
        case kCVPixelFormatType_128RGBAFloat: .direct(internal: 0x8814, format: 0x1908, type: 0x1406, bytes: 16)
        case kCVPixelFormatType_422YpCbCr8, kCVPixelFormatType_422YpCbCr8_yuvs: .converted
        default: nil
        }
    }
}

/// A texture of a picture's, deleted once it goes.
final class GLTexture: BufferResource, @unchecked Sendable {

    let name: GLuint
    let target: GLenum
    let width: Int
    let height: Int
    private let cache: CVOpenGLTextureCache

    var encodedSize: CGSize { CGSize(width: width, height: height) }

    init(name: GLuint, target: GLenum, width: Int, height: Int, cache: CVOpenGLTextureCache) {
        self.name = name
        self.target = target
        self.width = width
        self.height = height
        self.cache = cache
    }

    deinit {
        cache.delete(name)
    }
}

extension CVOpenGLTextureCache {

    /// A texture of a picture's pixels as they are now, with the picture's
    /// first row at the bottom of OpenGL's coordinates.
    func texture(of image: CVImageBuffer) -> Result<GLTexture, CVError> {
        guard image.resource == nil, let format = GLTextureFormat.of(image.pixelFormatType), image.pixelBuffer.isInMemory else {
            return .failure(CVError(rawValue: kCVReturnPixelBufferNotOpenGLCompatible)!)
        }
        let pixels = image.pixelBuffer
        let made = context.run { gl -> Result<GLTexture, CVError> in
            deletePending(gl)
            guard let (layout, bytes, bytesPerRow) = upload(image, format, gl) else {
                return .failure(CVError(rawValue: kCVReturnPixelBufferNotOpenGLCompatible)!)
            }
            let target = gl.isES ? GL_TEXTURE_2D : GL_TEXTURE_RECTANGLE
            // What the program had, to put back.
            let hasUnpack = !gl.isES || gl.majorVersion >= 3
            let bound = gl.integer(gl.isES ? 0x8069 : 0x84F6)
            let unpack: [GLenum] = hasUnpack ? [0x0CF5, 0x0CF2, 0x0CF3, 0x0CF4] : [0x0CF5]
            let stored = unpack.map(gl.integer), buffer = hasUnpack ? gl.integer(0x88EF) : 0
            defer {
                gl.bindTexture(target, GLuint(bitPattern: bound))
                for (name, value) in zip(unpack, stored) { gl.pixelStorei(name, value) }
                if buffer != 0 { gl.bindBuffer(0x88EC, GLuint(bitPattern: buffer)) }
            }
            if buffer != 0 { gl.bindBuffer(0x88EC, 0) }
            while gl.getError() != 0 {}

            var name: GLuint = 0
            gl.genTextures(1, &name)
            guard name != 0 else { return .failure(.internalError) }
            gl.bindTexture(target, name)
            for (parameter, value) in [(0x2801, 0x2601), (0x2800, 0x2601), (0x2802, 0x812F), (0x2803, 0x812F)] as [(GLenum, GLint)] {
                gl.texParameteri(target, parameter, value)
            }
            gl.pixelStorei(0x0CF5, 1)
            if hasUnpack {
                gl.pixelStorei(0x0CF2, GLint(bytesPerRow / layout.bytes))
                gl.pixelStorei(0x0CF3, 0)
                gl.pixelStorei(0x0CF4, 0)
            }
            bytes { gl.texImage2D(target, 0, layout.internal, Int32(pixels.width), Int32(pixels.height), 0, layout.format, layout.type, $0) }
            guard gl.getError() == 0 else {
                gl.deleteTextures(1, &name)
                return .failure(.internalError)
            }
            return .success(GLTexture(name: name, target: target, width: pixels.width, height: pixels.height, cache: self))
        }
        return made ?? .failure(.internalError)
    }

    private typealias Layout = (internal: GLint, format: GLenum, type: GLenum, bytes: Int)
    private typealias Bytes = ((UnsafeRawPointer) -> Void) -> Void

    /// A picture's pixels as the context takes them, or nil for none it does.
    private func upload(_ image: CVImageBuffer, _ format: GLTextureFormat, _ gl: GLFunctions) -> (layout: Layout, bytes: Bytes, bytesPerRow: Int)? {
        let pixels = image.pixelBuffer, stride = pixels.planes[0].bytesPerRow
        func given(_ packed: [UInt8], _ layout: Layout) -> (layout: Layout, bytes: Bytes, bytesPerRow: Int) {
            (layout, { body in packed.withUnsafeBytes { body($0.baseAddress!) } }, pixels.width * layout.bytes)
        }
        let isOld = gl.isES && gl.majorVersion < 3
        guard case .direct(let `internal`, let external, let type, let bytes) = format, external != 0x80E1 || !gl.isES else {
            // YUV; or BGRA for OpenGL ES, which hasn't it.
            return given(rgba(image), (isOld ? 0x1908 : 0x8058, 0x1908, 0x1401, 4))
        }
        if isOld {
            // Version 2 has only luminance and RGB of 8 bits.
            guard type == 0x1401, bytes != 2 else { return nil }
            let old: GLenum = bytes == 1 ? 0x1909 : 0x1907
            return given(rows(of: image, bytes: bytes), (GLint(old), old, type, bytes))
        }
        // A row that isn't whole pixels long can't be said.
        guard stride % bytes == 0 else { return given(rows(of: image, bytes: bytes), (`internal`, external, type, bytes)) }
        return ((`internal`, external, type, bytes), { body in pixels.withPlane(0) { body($0.baseAddress!) } }, stride)
    }

    /// A picture's rows without their padding.
    private func rows(of image: CVImageBuffer, bytes: Int) -> [UInt8] {
        let pixels = image.pixelBuffer, length = pixels.width * bytes, stride = pixels.planes[0].bytesPerRow
        return pixels.withPlane(0) { source in
            [UInt8](unsafeUninitializedCapacity: length * pixels.height) { packed, count in
                for y in 0..<pixels.height {
                    memcpy(packed.baseAddress! + y * length, source.baseAddress! + y * stride, length)
                }
                count = length * pixels.height
            }
        }
    }

    /// A picture's pixels as RGBA: its BGRA or ARGB, or its 4:2:2 YUV by its
    /// matrix, or BT.709's.
    private func rgba(_ image: CVImageBuffer) -> [UInt8] {
        let pixels = image.pixelBuffer, width = pixels.width, stride = pixels.planes[0].bytesPerRow, type = image.pixelFormatType
        let is601 = (CVBufferCopyAttachment(image, kCVImageBufferYCbCrMatrixKey, nil) as? NSString) == kCVImageBufferYCbCrMatrix_ITU_R_601_4
        let (red, blue) = is601 ? (0.299, 0.114) : (0.2126, 0.0722)
        let green = 1 - red - blue
        let toRed = 2 * (1 - red), toBlue = 2 * (1 - blue)
        func clamped(_ value: Double) -> UInt8 { UInt8(max(0, min(255, value.rounded()))) }
        return pixels.withPlane(0) { source in
            [UInt8](unsafeUninitializedCapacity: width * 4 * pixels.height) { packed, count in
                for y in 0..<pixels.height {
                    let row = source.baseAddress!.assumingMemoryBound(to: UInt8.self) + y * stride
                    for x in 0..<width {
                        let out = packed.baseAddress! + (y * width + x) * 4
                        switch type {
                        case kCVPixelFormatType_32BGRA, kCVPixelFormatType_32ARGB:
                            let order = type == kCVPixelFormatType_32BGRA ? (2, 1, 0, 3) : (1, 2, 3, 0), pixel = row + x * 4
                            (out[0], out[1], out[2], out[3]) = (pixel[order.0], pixel[order.1], pixel[order.2], pixel[order.3])
                        default:
                            // Cb Y Cr Y, or Y Cb Y Cr.
                            let isFirst = type == kCVPixelFormatType_422YpCbCr8, pair = row + x / 2 * 4
                            let luma = (Double(pair[x % 2 * 2 + (isFirst ? 1 : 0)]) - 16) * 255 / 219
                            let cb = (Double(pair[isFirst ? 0 : 1]) - 128) * 255 / 224, cr = (Double(pair[isFirst ? 2 : 3]) - 128) * 255 / 224
                            out[0] = clamped(luma + toRed * cr)
                            out[1] = clamped(luma - (red * toRed * cr + blue * toBlue * cb) / green)
                            out[2] = clamped(luma + toBlue * cb)
                            out[3] = 255
                        }
                    }
                }
                count = width * 4 * pixels.height
            }
        }
    }
}
