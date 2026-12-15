import CoreVideo
import Foundation
import PixelBuffers
import VideoCodec

/// An image of a buffer's picture: its RGB as it is, or what's YUV, gray or
/// of more than 8 bits converted to RGB, by the matrix attached, or BT.709.
///
/// As Apple's gives it, an image is of BGRA or ARGB for 8 bits, and of
/// 16-bit floating-point RGBA for more. Its color space is that of what's
/// attached to the buffer, else sRGB. `kVTParameterErr` is for a format
/// there's no image of, and `kVTPixelTransferNotSupportedErr` for one that
/// only Apple's converts. No options are known.
@discardableResult
public func VTCreateCGImageFromCVPixelBuffer(
    _ pixelBuffer: CVPixelBuffer, options: CFDictionary?, imageOut: UnsafeMutablePointer<CGImage?>
) -> OSStatus {
    let type = CVPixelBufferGetPixelFormatType(pixelBuffer), pixels = pixelBuffer.pixelBuffer
    guard pixels.isInMemory else { return kVTPixelTransferNotSupportedErr }
    let made: (data: Data, bytesPerRow: Int, isHalf: Bool, info: UInt32)
    switch type {
    case kCVPixelFormatType_32BGRA, kCVPixelFormatType_32ARGB:
        // Premultiplied, its alpha first in a 32-bit number of either order.
        made = (rows(pixels), pixels.planes[0].bytesPerRow, false, 2 | (type == kCVPixelFormatType_32BGRA ? 0x2000 : 0x4000))
    case kCVPixelFormatType_64RGBAHalf:
        made = (rows(pixels), pixels.planes[0].bytesPerRow, true, 1 | 0x1100)
    case kCVPixelFormatType_128RGBAFloat:
        let (data, bytesPerRow) = halves(pixels, channels: 4) { Float16($0.loadUnaligned(fromByteOffset: $1 * 4, as: Float.self)) }
        made = (data, bytesPerRow, true, 1 | 0x1100)
    case kCVPixelFormatType_64ARGB:
        // Big-endian, its alpha first.
        let (data, bytesPerRow) = halves(pixels, channels: 4) {
            Float16(Float(UInt16(bigEndian: $0.loadUnaligned(fromByteOffset: ($1 / 4 * 4 + ($1 + 1) % 4) * 2, as: UInt16.self))) / 65535)
        }
        made = (data, bytesPerRow, true, 1 | 0x1100)
    default:
        guard let source = ConvertibleFormat.of(type) else {
            return [kCVPixelFormatType_24RGB, kCVPixelFormatType_48RGB, kCVPixelFormatType_TwoComponent8].contains(type)
                ? kVTParameterErr : kVTPixelTransferNotSupportedErr
        }
        guard let converted = source.convert(pixelBuffer) else { return kVTPixelTransferNotSupportedErr }
        made = converted
    }
    let attachments = CVBufferCopyAttachments(pixelBuffer, .shouldPropagate) ?? [:]
    let space = CVImageBufferGetColorSpace(pixelBuffer)?.takeUnretainedValue()
        ?? CVImageBufferCreateColorSpaceFromAttachments(attachments)?.takeRetainedValue() ?? CGColorSpace(name: CGColorSpace.sRGB)!
    guard let provider = CGDataProvider(data: made.data as CFData),
        let image = CGImage(
            width: pixels.width, height: pixels.height, bitsPerComponent: made.isHalf ? 16 : 8, bitsPerPixel: made.isHalf ? 64 : 32,
            bytesPerRow: made.bytesPerRow, space: space, bitmapInfo: CGBitmapInfo(rawValue: made.info), provider: provider, decode: nil,
            shouldInterpolate: true, intent: .defaultIntent)
    else { return kVTAllocationFailedErr }
    imageOut.pointee = image
    return noErr
}

/// A picture's rows, with their padding.
private func rows(_ pixels: PixelBuffer) -> Data {
    pixels.withPlane(0) { Data($0) }
}

/// A picture's components, each made a half.
private func halves(_ pixels: PixelBuffer, channels: Int, _ value: (UnsafeRawPointer, Int) -> Float16) -> (Data, Int) {
    let bytesPerRow = (pixels.width * 8 + 63) & ~63, stride = pixels.planes[0].bytesPerRow
    var data = Data(count: bytesPerRow * pixels.height)
    data.withUnsafeMutableBytes { out in
        pixels.withPlane(0) { source in
            for y in 0..<pixels.height {
                let row = source.baseAddress! + y * stride
                for index in 0..<pixels.width * channels {
                    out.storeBytes(of: value(row, index).bitPattern.littleEndian, toByteOffset: y * bytesPerRow + index * 2, as: UInt16.self)
                }
            }
        }
    }
    return (data, bytesPerRow)
}

/// A format that's converted for an image: FFmpeg's name for it.
private struct ConvertibleFormat {

    var name: String
    var isHalf: Bool

    static func of(_ type: OSType) -> ConvertibleFormat? {
        switch type {
        case kCVPixelFormatType_OneComponent8: .init(name: "gray", isHalf: false)
        case kCVPixelFormatType_420YpCbCr8Planar, kCVPixelFormatType_420YpCbCr8PlanarFullRange: .init(name: "yuv420p", isHalf: false)
        case kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, kCVPixelFormatType_420YpCbCr8BiPlanarFullRange: .init(name: "nv12", isHalf: false)
        case kCVPixelFormatType_422YpCbCr8BiPlanarVideoRange, kCVPixelFormatType_422YpCbCr8BiPlanarFullRange: .init(name: "nv16", isHalf: false)
        case kCVPixelFormatType_444YpCbCr8BiPlanarVideoRange, kCVPixelFormatType_444YpCbCr8BiPlanarFullRange: .init(name: "nv24", isHalf: false)
        case kCVPixelFormatType_422YpCbCr8: .init(name: "uyvy422", isHalf: false)
        case kCVPixelFormatType_422YpCbCr8_yuvs: .init(name: "yuyv422", isHalf: false)
        case kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange, kCVPixelFormatType_420YpCbCr10BiPlanarFullRange: .init(name: "p010le", isHalf: true)
        case kCVPixelFormatType_422YpCbCr10BiPlanarVideoRange, kCVPixelFormatType_422YpCbCr10BiPlanarFullRange: .init(name: "p210le", isHalf: true)
        case kCVPixelFormatType_444YpCbCr10BiPlanarVideoRange, kCVPixelFormatType_444YpCbCr10BiPlanarFullRange: .init(name: "p410le", isHalf: true)
        case kCVPixelFormatType_OneComponent16: .init(name: "gray16le", isHalf: true)
        case kCVPixelFormatType_OneComponent32Float: .init(name: "grayf32le", isHalf: true)
        case kCVPixelFormatType_64RGBALE: .init(name: "rgba64le", isHalf: true)
        default: nil
        }
    }

    /// The picture in BGRA, or in halves of RGBA.
    func convert(_ buffer: CVPixelBuffer) -> (data: Data, bytesPerRow: Int, isHalf: Bool, info: UInt32)? {
        let pixels = buffer.pixelBuffer
        guard let format = PixelFormat(ffmpegName: name), let output = isHalf ? PixelFormat(ffmpegName: "rgba64le") : .bgra8,
            format.planes.count == pixels.planes.count
        else { return nil }
        var color = pixels.color
        color.matrix = switch CVBufferCopyAttachment(buffer, kCVImageBufferYCbCrMatrixKey, nil) as? NSString {
        case kCVImageBufferYCbCrMatrix_ITU_R_601_4: .smpte170M
        case kCVImageBufferYCbCrMatrix_ITU_R_2020: .bt2020NonConstant
        default: .bt709
        }
        color.range = CVPixelFormatDescriptionCreateWithPixelFormatType(nil, CVPixelBufferGetPixelFormatType(buffer))
            .flatMap { $0[kCVPixelFormatComponentRange] as? NSString } == kCVPixelFormatComponentRange_VideoRange ? .video : pixels.color.range
        let source = PixelBuffer(
            width: pixels.width, height: pixels.height, format: format, color: color,
            planesNoCopy: pixels.planes.indices.map { index in
                (pixels.withMutablePlane(index) { $0.baseAddress! }, pixels.planes[index].bytesPerRow)
            }
        ) { withExtendedLifetime(pixels) {} }
        guard let converted = try? PixelConverter(to: output).convert(source) else { return nil }
        guard isHalf else { return (rows(converted), converted.planes[0].bytesPerRow, false, 6 | 0x2000) }
        let hasAlpha = name == "rgba64le"
        let (data, bytesPerRow) = halves(converted, channels: 4) {
            Float16(Float(UInt16(littleEndian: $0.loadUnaligned(fromByteOffset: $1 * 2, as: UInt16.self))) / 65535)
        }
        return (data, bytesPerRow, true, (hasAlpha ? 1 : 5) | 0x1100)
    }
}
