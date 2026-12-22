import Foundation
import MediaCore
import PixelBuffers
import VideoCodec

/// Copies pictures from one pixel buffer to another, converting their
/// format, range and matrix and scaling them, on this package's
/// `PixelConverter`.
///
/// As with Apple's: YUV without a matrix attached is taken to be BT.709;
/// RGB is made YUV with the session's `DestinationYCbCrMatrix`, or BT.709,
/// which the destination is then tagged with; YUV of one matrix is made
/// YUV of another. The source's attachments that propagate go to the
/// destination, which keeps its own, and RGB made from YUV or gray is
/// tagged as opaque. `ScalingMode` stretches the source to the
/// destination, crops it to its clean aperture first, or fits it, in
/// proportion, between black bars.
public final class VTPixelTransferSession: @unchecked Sendable {

    private let lock = NSRecursiveLock()

    private var isInvalid = false

    private var properties: [String: CFTypeRef] = [:]

    /// A converter to each format transferred to.
    private var converters: [PixelFormat: PixelConverter] = [:]

    fileprivate init() {}

    /// A part of a picture, in pixels.
    private struct Region: Equatable {
        var x = 0, y = 0, width: Int, height: Int
    }

    fileprivate func transfer(from source: CVPixelBuffer, to destination: CVPixelBuffer) -> OSStatus {
        lock.lock()
        defer { lock.unlock() }
        guard !isInvalid else { return kVTInvalidSessionErr }
        let input = source.pixelBuffer, output = destination.pixelBuffer
        guard input.isInMemory, output.isInMemory else { return kVTPixelTransferNotSupportedErr }

        // Where from, and where to.
        let mode = properties[kVTPixelTransferPropertyKey_ScalingMode as String] as? String ?? (kVTScalingMode_Normal as String)
        let full = Region(width: input.width, height: input.height)
        var region = full
        if mode != kVTScalingMode_Normal as String {
            region = aligned(cleanAperture(of: source) ?? full, to: input.format, within: full)
        }
        let whole = Region(width: output.width, height: output.height)
        var target = whole
        if mode == kVTScalingMode_Letterbox as String {
            target = aligned(letterbox(region, aspect: pixelAspectRatio(of: source), into: whole), to: output.format, within: whole)
        }

        // The matrices: the source's, and the destination's.
        let matrixProperty = (properties[kVTPixelTransferPropertyKey_DestinationYCbCrMatrix as String] as? String).flatMap(matrix(named:))
        let sourceMatrix = (CVBufferCopyAttachment(source, kCVImageBufferYCbCrMatrixKey, nil) as? String).flatMap(matrix(named:)) ?? .bt709
        let destinationMatrix = matrixProperty ?? (input.format.isYUV ? sourceMatrix : .bt709)

        do {
            let converter = try converter(to: output.format)
            // RGB is made YUV with the matrix its destination says.
            let outputColor = color(output.color, destinationMatrix)
            let into = view(of: output, target, color: outputColor)
            if target != whole {
                // Black bars: black, scaled to the whole picture, under it.
                let black = PixelBuffer(width: 2, height: 2, format: .bgra8, color: ColorInfo(matrix: destinationMatrix, range: .full))
                black.withMutablePlane(0) { bytes in
                    for index in stride(from: 0, to: bytes.count, by: 4) { bytes[index + 3] = 255 }
                }
                try converter.convert(black, into: view(of: output, whole, color: outputColor))
            }
            if input.format.isYUV, output.format.isYUV, sourceMatrix != destinationMatrix {
                // From one matrix to another, through RGB.
                let rgb = PixelBuffer(width: target.width, height: target.height, format: .bgra8,
                                      color: ColorInfo(matrix: destinationMatrix, range: .full))
                try self.converter(to: .bgra8).convert(view(of: input, region, color: color(input.color, sourceMatrix)), into: rgb)
                try converter.convert(rgb, into: into)
            } else {
                let matrix = input.format.isYUV ? sourceMatrix : destinationMatrix
                try converter.convert(view(of: input, region, color: color(input.color, matrix)), into: into)
            }
        } catch {
            return kVTPixelTransferNotSupportedErr
        }

        // What it says of the picture.
        CVBufferPropagateAttachments(source, destination)
        if output.format.isYUV {
            if let matrixProperty {
                CVBufferSetAttachment(destination, kCVImageBufferYCbCrMatrixKey, matrixProperty.attachment! as CFString, .shouldPropagate)
            } else if !input.format.isYUV, input.format != .gray8 {
                CVBufferSetAttachment(destination, kCVImageBufferYCbCrMatrixKey, kCVImageBufferYCbCrMatrix_ITU_R_709_2, .shouldPropagate)
            }
        } else if output.format != .gray8, input.format.isYUV || input.format == .gray8 {
            CVBufferSetAttachment(destination, kCVImageBufferAlphaChannelIsOpaque, kCFBooleanTrue, .shouldPropagate)
        }
        return noErr
    }

    private func converter(to format: PixelFormat) throws -> PixelConverter {
        if let converter = converters[format] { return converter }
        let made = try PixelConverter(to: format)
        converters[format] = made
        return made
    }

    /// A color with another matrix.
    private func color(_ color: ColorInfo, _ matrix: MatrixCoefficients) -> ColorInfo {
        var color = color
        color.matrix = matrix
        return color
    }

    /// A picture of part of another's pixels, with a color of its own.
    private func view(of picture: PixelBuffer, _ region: Region, color: ColorInfo) -> PixelBuffer {
        if region == Region(width: picture.width, height: picture.height), color == picture.color { return picture }
        let planes = picture.planes.indices.map { index in
            let plane = picture.format.planes[index]
            let base = picture.withMutablePlane(index) { $0.baseAddress! }
            let offset = picture.byteOffset(plane: index, x: region.x / plane.horizontalSubsampling, y: region.y / plane.verticalSubsampling)
            return (base: base + offset, bytesPerRow: picture.planes[index].bytesPerRow)
        }
        return PixelBuffer(width: region.width, height: region.height, format: picture.format, color: color, planesNoCopy: planes) {
            withExtendedLifetime(picture) {}
        }
    }

    /// The part of a buffer its clean aperture says to show.
    private func cleanAperture(of buffer: CVPixelBuffer) -> Region? {
        guard let aperture = CVBufferCopyAttachment(buffer, kCVImageBufferCleanApertureKey, nil) as? NSDictionary,
              let width = double(aperture[kCVImageBufferCleanApertureWidthKey]),
              let height = double(aperture[kCVImageBufferCleanApertureHeightKey]),
              width > 0, height > 0
        else { return nil }
        let horizontal = double(aperture[kCVImageBufferCleanApertureHorizontalOffsetKey]) ?? 0
        let vertical = double(aperture[kCVImageBufferCleanApertureVerticalOffsetKey]) ?? 0
        let pixels = buffer.pixelBuffer
        let x = (Double(pixels.width) - width) / 2 + horizontal, y = (Double(pixels.height) - height) / 2 + vertical
        return Region(x: Int(x.rounded()), y: Int(y.rounded()), width: Int(width.rounded()), height: Int(height.rounded()))
    }

    /// How much wider than tall the buffer's pixels are.
    private func pixelAspectRatio(of buffer: CVPixelBuffer) -> Double {
        guard let ratio = CVBufferCopyAttachment(buffer, kCVImageBufferPixelAspectRatioKey, nil) as? NSDictionary,
              let horizontal = double(ratio[kCVImageBufferPixelAspectRatioHorizontalSpacingKey]),
              let vertical = double(ratio[kCVImageBufferPixelAspectRatioVerticalSpacingKey]),
              horizontal > 0, vertical > 0
        else { return 1 }
        return horizontal / vertical
    }

    /// Where a region goes in another, as large as it fits in proportion,
    /// in the middle.
    private func letterbox(_ region: Region, aspect: Double, into whole: Region) -> Region {
        let ratio = Double(region.width) * aspect / Double(region.height)
        var target = whole
        if Double(whole.width) / Double(whole.height) > ratio {
            target.width = max(1, Int((Double(whole.height) * ratio).rounded()))
        } else {
            target.height = max(1, Int((Double(whole.width) / ratio).rounded()))
        }
        target.x = (whole.width - target.width) / 2
        target.y = (whole.height - target.height) / 2
        return target
    }

    /// A region inside a picture, on its chroma's samples.
    private func aligned(_ region: Region, to format: PixelFormat, within whole: Region) -> Region {
        guard region != whole else { return whole }
        let horizontal = format.planes.map(\.horizontalSubsampling).max() ?? 1
        let vertical = format.planes.map(\.verticalSubsampling).max() ?? 1
        var aligned = region
        aligned.x = min(max(0, region.x), whole.width - 1) / horizontal * horizontal
        aligned.y = min(max(0, region.y), whole.height - 1) / vertical * vertical
        aligned.width = max(horizontal, min(region.width, whole.width - aligned.x) / horizontal * horizontal)
        aligned.height = max(vertical, min(region.height, whole.height - aligned.y) / vertical * vertical)
        return aligned
    }

    fileprivate func invalidate() {
        lock.lock()
        defer { lock.unlock() }
        isInvalid = true
        converters.removeAll()
    }
}

extension VTPixelTransferSession: VTPropertySession {

    private static let keys: Set<String> = [
        kVTPixelTransferPropertyKey_ScalingMode, kVTPixelTransferPropertyKey_DestinationCleanAperture,
        kVTPixelTransferPropertyKey_DestinationPixelAspectRatio, kVTPixelTransferPropertyKey_DownsamplingMode,
        kVTPixelTransferPropertyKey_DestinationColorPrimaries, kVTPixelTransferPropertyKey_DestinationTransferFunction,
        kVTPixelTransferPropertyKey_DestinationICCProfile, kVTPixelTransferPropertyKey_DestinationYCbCrMatrix,
        kVTPixelTransferPropertyKey_RealTime,
    ].reduce(into: []) { $0.insert($1 as String) }

    func copySupportedProperties() -> (status: OSStatus, properties: [String: Any]?) {
        lock.lock()
        defer { lock.unlock() }
        guard !isInvalid else { return (kVTInvalidSessionErr, nil) }
        var properties: [String: Any] = [:]
        for key in Self.keys { properties[key] = describeProperty() }
        properties[kVTPixelTransferPropertyKey_RealTime as String] = describeProperty(type: kVTPropertyType_Boolean)
        properties[kVTPixelTransferPropertyKey_ScalingMode as String] = describeProperty(type: kVTPropertyType_Enumeration, values: [
            kVTScalingMode_Normal as String, kVTScalingMode_CropSourceToCleanAperture as String,
            kVTScalingMode_Letterbox as String, kVTScalingMode_Trim as String,
        ])
        properties[kVTPixelTransferPropertyKey_DestinationYCbCrMatrix as String] = describeProperty(type: kVTPropertyType_Enumeration, values: [
            kVTPixelTransferYCbCrMatrix709, kVTPixelTransferYCbCrMatrix601, kVTPixelTransferYCbCrMatrix2020,
        ])
        return (noErr, properties)
    }

    func copyProperty(_ key: String) -> (status: OSStatus, value: CFTypeRef?) {
        lock.lock()
        defer { lock.unlock() }
        guard !isInvalid else { return (kVTInvalidSessionErr, nil) }
        guard Self.keys.contains(key) else { return (kVTPropertyNotSupportedErr, nil) }
        return (noErr, properties[key])
    }

    func setProperty(_ key: String, _ value: CFTypeRef?) -> OSStatus {
        lock.lock()
        defer { lock.unlock() }
        guard !isInvalid else { return kVTInvalidSessionErr }
        guard Self.keys.contains(key) else { return kVTPropertyNotSupportedErr }
        properties[key] = value
        return noErr
    }
}

// MARK: Functions

/// A session that copies pictures between pixel buffers.
@discardableResult
public func VTPixelTransferSessionCreate(
    allocator: CFAllocator?,
    pixelTransferSessionOut: UnsafeMutablePointer<VTPixelTransferSession?>
) -> OSStatus {
    pixelTransferSessionOut.pointee = VTPixelTransferSession()
    return noErr
}

/// Copies `sourceBuffer`'s picture into `destinationBuffer`, in its format
/// and at its size: `kVTPixelTransferNotSupportedErr` for formats it can't
/// convert between.
@discardableResult
public func VTPixelTransferSessionTransferImage(
    _ session: VTPixelTransferSession,
    from sourceBuffer: CVPixelBuffer,
    to destinationBuffer: CVPixelBuffer
) -> OSStatus {
    session.transfer(from: sourceBuffer, to: destinationBuffer)
}

/// Ends a session: it copies no more.
public func VTPixelTransferSessionInvalidate(_ session: VTPixelTransferSession) {
    session.invalidate()
}

@discardableResult
public func VTPixelTransferSessionGetTypeID() -> CFTypeID {
    77
}

// MARK: Helpers

/// A matrix by Apple's name for it.
private func matrix(named name: String) -> MatrixCoefficients? {
    switch name {
    case kVTPixelTransferYCbCrMatrix709: .bt709
    case kVTPixelTransferYCbCrMatrix601: .smpte170M
    case kVTPixelTransferYCbCrMatrix2020: .bt2020NonConstant
    default: nil
    }
}

private let kVTPixelTransferYCbCrMatrix709 = kCVImageBufferYCbCrMatrix_ITU_R_709_2 as String
private let kVTPixelTransferYCbCrMatrix601 = kCVImageBufferYCbCrMatrix_ITU_R_601_4 as String
private let kVTPixelTransferYCbCrMatrix2020 = kCVImageBufferYCbCrMatrix_ITU_R_2020 as String

/// A number from a dictionary's value.
private func double(_ value: Any?) -> Double? {
    (value as? NSNumber)?.doubleValue
}
