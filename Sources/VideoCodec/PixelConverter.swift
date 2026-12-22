import CFFmpeg
import CFFmpegScale
import MediaCore
import PixelBuffers

/// Converts pictures between pixel formats and sizes, on libswscale: a
/// decoder's YUV to the BGRA or RGBA a view shows, with the picture's own
/// matrix and range.
///
/// It takes pictures of any format and size this library describes, in
/// memory, and makes each again, from a pool, in the format and size it was
/// made for. A converter is for one thread at a time.
public final class PixelConverter {

    /// The format it converts to.
    public let format: PixelFormat

    /// The size it converts to; nil keeps each picture's.
    public let size: (width: Int, height: Int)?

    private let ffmpegFormat: AVPixelFormat

    /// libswscale's context, through the shim, which hides how its type
    /// differs between FFmpeg's versions.
    private var context: UnsafeMutableRawPointer?

    /// What the context was set up for.
    private var key: Key?

    private var pool: PixelBufferPool?

    private struct Key: Equatable {
        var width: Int
        var height: Int
        var format: PixelFormat
        var matrix: MatrixCoefficients
        var range: ColorRange
        var outputWidth: Int
        var outputHeight: Int
        var outputRange: ColorRange
    }

    /// A converter to `format`, at `width` by `height`, or each picture's
    /// own size.
    public init(to format: PixelFormat, width: Int? = nil, height: Int? = nil) throws {
        guard let ffmpegFormat = format.ffmpegFormat else { throw VideoCodecError.unsupportedPixelFormat(format.name) }
        self.format = format
        self.ffmpegFormat = ffmpegFormat
        if let width, let height {
            self.size = (width, height)
        } else {
            self.size = nil
        }
    }

    deinit {
        cffmpeg_sws_free(context)
    }

    /// The picture, converted into a buffer of its own.
    public func convert(_ picture: PixelBuffer) throws -> PixelBuffer {
        let (width, height) = size ?? (picture.width, picture.height)
        if pool?.width != width || pool?.height != height {
            pool = PixelBufferPool(width: width, height: height, format: format)
        }
        let output = pool!.makeBuffer(color: outputColor(for: picture, height: height))
        try convert(picture, into: output)
        return output
    }

    /// The picture, converted into `output`, which is in the converter's
    /// format, at any size.
    public func convert(_ picture: PixelBuffer, into output: PixelBuffer) throws {
        guard picture.isInMemory, output.isInMemory, output.format == format else { throw VideoCodecError.mismatchedPicture }
        if picture.format == format, picture.width == output.width, picture.height == output.height,
           !format.isYUV || picture.color.range == output.color.range {
            // Nothing to convert: the rows, as they are.
            copy(picture, into: output)
            return
        }
        guard let sourceFormat = picture.format.ffmpegFormat else { throw VideoCodecError.unsupportedPixelFormat(picture.format.name) }
        let context = try prepare(for: picture, sourceFormat: sourceFormat, output: output)
        try withPlanes(of: picture) { sources in
            try withPlanes(of: output) { destinations in
                var sourcePlanes: [UnsafePointer<UInt8>?] = sources.map { UnsafePointer($0.assumingMemoryBound(to: UInt8.self)) }
                var sourceStrides: [Int32] = picture.planes.map { Int32($0.bytesPerRow) }
                var destinationPlanes: [UnsafeMutablePointer<UInt8>?] = destinations.map { $0.assumingMemoryBound(to: UInt8.self) }
                var destinationStrides: [Int32] = output.planes.map { Int32($0.bytesPerRow) }
                // libswscale reads four of each.
                while sourcePlanes.count < 4 { sourcePlanes.append(nil); sourceStrides.append(0) }
                while destinationPlanes.count < 4 { destinationPlanes.append(nil); destinationStrides.append(0) }
                let rows = cffmpeg_sws_scale(context, sourcePlanes, sourceStrides, 0, Int32(picture.height), destinationPlanes, destinationStrides)
                guard rows > 0 else { throw VideoCodecError.ffmpeg(rows) }
            }
        }
    }

    /// The context for this picture and output, made again when either
    /// changes.
    private func prepare(for picture: PixelBuffer, sourceFormat: AVPixelFormat, output: PixelBuffer) throws -> UnsafeMutableRawPointer {
        // RGB has no matrix: made YUV, it's with the one the output says.
        let matrix = !picture.format.isYUV && format.isYUV
            ? yuvMatrix(output.color.matrix, height: output.height)
            : picture.color.matrix == .unspecified ? yuvMatrix(.unspecified, height: picture.height) : picture.color.matrix
        let key = Key(width: picture.width, height: picture.height, format: picture.format, matrix: matrix,
                      range: picture.color.range, outputWidth: output.width, outputHeight: output.height,
                      outputRange: format.isYUV ? output.color.range : .full)
        if let context, key == self.key { return context }
        let made = cffmpeg_sws_context(
            context, Int32(picture.width), Int32(picture.height), sourceFormat, picture.color.range == .full ? 1 : 0,
            Int32(output.width), Int32(output.height), ffmpegFormat, key.outputRange == .full ? 1 : 0
        )
        context = made
        self.key = nil
        guard let made else {
            throw VideoCodecError.unsupportedPixelFormat("\(picture.format.name) to \(format.name)")
        }
        let space: Int32 = switch matrix {
        case .bt709: SWS_CS_ITU709
        case .bt2020NonConstant: SWS_CS_BT2020
        case .smpte170M, .bt470BG: SWS_CS_ITU601
        default: SWS_CS_DEFAULT
        }
        // YUV in to RGB out: the picture's matrix and range, full-range RGB;
        // to YUV, the output's range.
        let coefficients = sws_getCoefficients(space)
        cffmpeg_sws_set_colorspace(made, coefficients, picture.color.range == .full ? 1 : 0,
                                   coefficients, key.outputRange == .full ? 1 : 0)
        self.key = key
        return made
    }

    /// The color of a picture converted to this format.
    private func outputColor(for picture: PixelBuffer, height: Int) -> ColorInfo {
        var color = picture.color
        guard !format.isYUV else {
            if !picture.format.isYUV { color.matrix = yuvMatrix(color.matrix, height: height) }
            return color
        }
        return ColorInfo(primaries: color.primaries, transferFunction: color.transferFunction, matrix: .identity, range: .full)
    }
}

/// The matrix of YUV pictures that say `matrix`: where that's none, the one
/// pictures of their height usually have.
private func yuvMatrix(_ matrix: MatrixCoefficients, height: Int) -> MatrixCoefficients {
    guard matrix == .unspecified || matrix == .identity else { return matrix }
    return height >= 720 ? .bt709 : .smpte170M
}

/// Copies a picture's rows into another of its format and size.
private func copy(_ picture: PixelBuffer, into output: PixelBuffer) {
    for index in picture.planes.indices {
        let length = picture.planes[index].width * picture.format.planes[index].bytesPerElement
        picture.withPlane(index) { source in
            output.withMutablePlane(index) { destination in
                for row in 0..<picture.planes[index].height {
                    let from = row * picture.planes[index].bytesPerRow, to = row * output.planes[index].bytesPerRow
                    destination.baseAddress!.advanced(by: to).copyMemory(from: source.baseAddress!.advanced(by: from), byteCount: length)
                }
            }
        }
    }
}

/// Every plane's memory at once.
private func withPlanes<Result>(of picture: PixelBuffer, _ body: ([UnsafeMutableRawPointer]) throws -> Result) throws -> Result {
    func nest(_ index: Int, _ bases: [UnsafeMutableRawPointer]) throws -> Result {
        guard index < picture.planes.count else { return try body(bases) }
        return try picture.withMutablePlane(index) { plane in
            guard let base = plane.baseAddress else { throw VideoCodecError.mismatchedPicture }
            return try nest(index + 1, bases + [base])
        }
    }
    return try nest(0, [])
}
