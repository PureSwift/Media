import MediaCore
import PixelBuffers

public struct CVPixelBufferLockFlags: OptionSet, Sendable {

    public var rawValue: CVOptionFlags

    public init(rawValue: CVOptionFlags) {
        self.rawValue = rawValue
    }

    /// The pixels are only read.
    public static let readOnly = CVPixelBufferLockFlags(rawValue: 1)
}

public typealias CVPixelBufferReleaseBytesCallback = @convention(c) (UnsafeMutableRawPointer?, UnsafeRawPointer?) -> Void

public typealias CVPixelBufferReleasePlanarBytesCallback =
    @convention(c) (UnsafeMutableRawPointer?, UnsafeRawPointer?, Int, Int, UnsafeMutablePointer<UnsafeRawPointer?>?) -> Void

// MARK: - Making

/// A buffer of `width` by `height` pixels of a format, its bytes 0: each
/// row is as long as 16 pixels' multiple, and a multiple of 64 bytes and of
/// the attributes' `kCVPixelBufferBytesPerRowAlignmentKey`.
@discardableResult
public func CVPixelBufferCreate(
    _ allocator: CFAllocator?,
    _ width: Int,
    _ height: Int,
    _ pixelFormatType: OSType,
    _ pixelBufferAttributes: CFDictionary?,
    _ pixelBufferOut: UnsafeMutablePointer<CVPixelBuffer?>
) -> CVReturn {
    guard width > 0, height > 0 else { return kCVReturnInvalidArgument }
    guard let record = PixelFormatRecord.of(pixelFormatType) else { return kCVReturnInvalidPixelFormat }
    guard let layout = PixelLayout(width: width, height: height, record: record, attributes: pixelBufferAttributes),
        let memory = PixelMemory(byteCount: layout.byteCount)
    else { return kCVReturnAllocationFailed }
    pixelBufferOut.pointee = layout.buffer(in: memory, attributes: pixelBufferAttributes) { _ in }
    return kCVReturnSuccess
}

/// A buffer over pixels in memory someone else owns, in one plane, which
/// stay as they are until `releaseCallback` is called with
/// `releaseRefCon` and their address, when the buffer goes.
@discardableResult
public func CVPixelBufferCreateWithBytes(
    _ allocator: CFAllocator?,
    _ width: Int,
    _ height: Int,
    _ pixelFormatType: OSType,
    _ baseAddress: UnsafeMutableRawPointer,
    _ bytesPerRow: Int,
    _ releaseCallback: CVPixelBufferReleaseBytesCallback?,
    _ releaseRefCon: UnsafeMutableRawPointer?,
    _ pixelBufferAttributes: CFDictionary?,
    _ pixelBufferOut: UnsafeMutablePointer<CVPixelBuffer?>
) -> CVReturn {
    guard width > 0, height > 0 else { return kCVReturnInvalidArgument }
    guard let format = PixelFormatRecord.of(pixelFormatType)?.format, !format.isPlanar else { return kCVReturnInvalidPixelFormat }
    let release = Release(context: releaseRefCon, base: baseAddress) { context, base in
        releaseCallback?(context, base)
    }
    let pixels = PixelBuffer(
        width: width,
        height: height,
        format: format,
        color: ColorInfo(pixelFormatType: pixelFormatType),
        planesNoCopy: [(baseAddress, bytesPerRow)],
        release: release.call
    )
    pixelBufferOut.pointee = CVBuffer(pixelBuffer: pixels, pixelFormatType: pixelFormatType, dataSize: bytesPerRow * height, creationAttributes: pixelBufferAttributes)
    return kCVReturnSuccess
}

/// A buffer over planes in memory someone else owns, which stay as they
/// are until `releaseCallback` is called with `releaseRefCon`, `dataPtr`,
/// `dataSize`, the number of planes and their addresses, when the buffer
/// goes. The planes' widths and heights are the format's, for the
/// buffer's size.
@discardableResult
public func CVPixelBufferCreateWithPlanarBytes(
    _ allocator: CFAllocator?,
    _ width: Int,
    _ height: Int,
    _ pixelFormatType: OSType,
    _ dataPtr: UnsafeMutableRawPointer?,
    _ dataSize: Int,
    _ numberOfPlanes: Int,
    _ planeBaseAddress: UnsafeMutablePointer<UnsafeMutableRawPointer?>,
    _ planeWidth: UnsafeMutablePointer<Int>,
    _ planeHeight: UnsafeMutablePointer<Int>,
    _ planeBytesPerRow: UnsafeMutablePointer<Int>,
    _ releaseCallback: CVPixelBufferReleasePlanarBytesCallback?,
    _ releaseRefCon: UnsafeMutableRawPointer?,
    _ pixelBufferAttributes: CFDictionary?,
    _ pixelBufferOut: UnsafeMutablePointer<CVPixelBuffer?>
) -> CVReturn {
    guard width > 0, height > 0 else { return kCVReturnInvalidArgument }
    guard let format = PixelFormatRecord.of(pixelFormatType)?.format, format.isPlanar else { return kCVReturnInvalidPixelFormat }
    guard numberOfPlanes == format.planes.count else { return kCVReturnInvalidArgument }
    var planes: [(base: UnsafeMutableRawPointer, bytesPerRow: Int)] = []
    for index in 0..<numberOfPlanes {
        guard let base = planeBaseAddress[index] else { return kCVReturnInvalidArgument }
        planes.append((base, planeBytesPerRow[index]))
    }
    let addresses = planes.map { UInt(bitPattern: $0.base) }
    let release = Release(context: releaseRefCon, base: dataPtr) { context, data in
        var bases = addresses.map { UnsafeRawPointer(bitPattern: $0) }
        bases.withUnsafeMutableBufferPointer { releaseCallback?(context, data, dataSize, numberOfPlanes, $0.baseAddress) }
    }
    let pixels = PixelBuffer(
        width: width,
        height: height,
        format: format,
        color: ColorInfo(pixelFormatType: pixelFormatType),
        planesNoCopy: planes,
        release: release.call
    )
    pixelBufferOut.pointee = CVBuffer(pixelBuffer: pixels, pixelFormatType: pixelFormatType, dataSize: dataSize, creationAttributes: pixelBufferAttributes)
    return kCVReturnSuccess
}

/// What calls a release callback, once, with the pointers it was given,
/// which a sendable closure can hold.
private final class Release: @unchecked Sendable {

    private let context: UInt
    private let base: UInt
    private let body: (UnsafeMutableRawPointer?, UnsafeRawPointer?) -> Void

    init(context: UnsafeMutableRawPointer?, base: UnsafeRawPointer?, body: @escaping (UnsafeMutableRawPointer?, UnsafeRawPointer?) -> Void) {
        self.context = UInt(bitPattern: context)
        self.base = UInt(bitPattern: base)
        self.body = body
    }

    var call: @Sendable () -> Void {
        { [self] in body(UnsafeMutableRawPointer(bitPattern: context), UnsafeRawPointer(bitPattern: base)) }
    }
}

/// An attribute's whole number, from a number or the first of an array of
/// them.
func integer(_ attributes: CFDictionary, _ key: CFString) -> Int? {
    guard let value = attributes[key] else { return nil }
    if let number = value as? NSNumber { return number.intValue }
    if let number = value as? Int { return number }
    if let number = value as? UInt32 { return Int(number) }
    if let array = value as? [Any], let first = array.first {
        return integer(NSDictionary(dictionary: [key: first]), key)
    }
    return nil
}

// MARK: - Locking

/// Lets the pixels be read, and written unless `lockFlags` is
/// `.readOnly`, through the base addresses, until the buffer is unlocked.
/// Locks nest.
@discardableResult
public func CVPixelBufferLockBaseAddress(_ pixelBuffer: CVPixelBuffer, _ lockFlags: CVPixelBufferLockFlags) -> CVReturn {
    let status = pixelBuffer.lockBaseAddress()
    if status == kCVReturnSuccess { pixelBuffer.surface?.lock(options: lockFlags.contains(.readOnly) ? .readOnly : [], seed: nil) }
    return status
}

/// Lets go of a lock; `kCVReturnError` if none is held.
@discardableResult
public func CVPixelBufferUnlockBaseAddress(_ pixelBuffer: CVPixelBuffer, _ unlockFlags: CVPixelBufferLockFlags) -> CVReturn {
    let status = pixelBuffer.unlockBaseAddress()
    if status == kCVReturnSuccess { pixelBuffer.surface?.unlock(options: unlockFlags.contains(.readOnly) ? .readOnly : [], seed: nil) }
    return status
}

// MARK: - Reading

@discardableResult
public func CVPixelBufferGetWidth(_ pixelBuffer: CVPixelBuffer) -> Int {
    pixelBuffer.resource == nil ? pixelBuffer.pixelBuffer.width : 0
}

@discardableResult
public func CVPixelBufferGetHeight(_ pixelBuffer: CVPixelBuffer) -> Int {
    pixelBuffer.resource == nil ? pixelBuffer.pixelBuffer.height : 0
}

@discardableResult
public func CVPixelBufferGetPixelFormatType(_ pixelBuffer: CVPixelBuffer) -> OSType {
    pixelBuffer.pixelFormatType
}

/// Whether the format has more than one plane.
@discardableResult
public func CVPixelBufferIsPlanar(_ pixelBuffer: CVPixelBuffer) -> Bool {
    pixelBuffer.pixelBuffer.format.isPlanar
}

/// The planes of a planar buffer; 0 for one that isn't.
@discardableResult
public func CVPixelBufferGetPlaneCount(_ pixelBuffer: CVPixelBuffer) -> Int {
    CVPixelBufferIsPlanar(pixelBuffer) ? pixelBuffer.pixelBuffer.planes.count : 0
}

/// The bytes from one row's start to the next's: of the first plane, for
/// a planar buffer.
@discardableResult
public func CVPixelBufferGetBytesPerRow(_ pixelBuffer: CVPixelBuffer) -> Int {
    pixelBuffer.pixelBuffer.planes[0].bytesPerRow
}

/// The bytes the pixels take, all their planes' rows with padding, or those
/// given with them.
@discardableResult
public func CVPixelBufferGetDataSize(_ pixelBuffer: CVPixelBuffer) -> Int {
    pixelBuffer.givenDataSize ?? pixelBuffer.pixelBuffer.planes.reduce(0) { $0 + $1.byteCount }
}

/// Where the pixels start, while the buffer is locked; nil while it isn't.
/// For a planar buffer, where its first plane starts.
@discardableResult
public func CVPixelBufferGetBaseAddress(_ pixelBuffer: CVPixelBuffer) -> UnsafeMutableRawPointer? {
    guard pixelBuffer.isLocked else { return nil }
    return pixelBuffer.pixelBuffer.withMutablePlane(0) { $0.baseAddress }
}

@discardableResult
public func CVPixelBufferGetWidthOfPlane(_ pixelBuffer: CVPixelBuffer, _ planeIndex: Int) -> Int {
    guard let plane = plane(pixelBuffer, planeIndex) else { return 0 }
    // In pixels, where a plane's blocks are of several.
    guard let record = PixelFormatRecord.of(pixelBuffer.pixelFormatType), record.planes[planeIndex].blockWidth > 1 else { return plane.width }
    return (pixelBuffer.pixelBuffer.width + record.planes[planeIndex].horizontal - 1) / record.planes[planeIndex].horizontal
}

@discardableResult
public func CVPixelBufferGetHeightOfPlane(_ pixelBuffer: CVPixelBuffer, _ planeIndex: Int) -> Int {
    plane(pixelBuffer, planeIndex)?.height ?? 0
}

@discardableResult
public func CVPixelBufferGetBytesPerRowOfPlane(_ pixelBuffer: CVPixelBuffer, _ planeIndex: Int) -> Int {
    plane(pixelBuffer, planeIndex)?.bytesPerRow ?? 0
}

/// Where a plane of a planar buffer starts, while the buffer is locked;
/// nil while it isn't, or for a buffer that isn't planar.
@discardableResult
public func CVPixelBufferGetBaseAddressOfPlane(_ pixelBuffer: CVPixelBuffer, _ planeIndex: Int) -> UnsafeMutableRawPointer? {
    guard pixelBuffer.isLocked, plane(pixelBuffer, planeIndex) != nil else { return nil }
    return pixelBuffer.pixelBuffer.withMutablePlane(planeIndex) { $0.baseAddress }
}

private func plane(_ pixelBuffer: CVPixelBuffer, _ index: Int) -> PixelBuffer.Plane? {
    guard CVPixelBufferIsPlanar(pixelBuffer), pixelBuffer.pixelBuffer.planes.indices.contains(index) else { return nil }
    return pixelBuffer.pixelBuffer.planes[index]
}

/// The pixels past each edge a buffer keeps, for filters that read beyond
/// it: those its attributes asked for.
public func CVPixelBufferGetExtendedPixels(
    _ pixelBuffer: CVPixelBuffer,
    _ extraColumnsOnLeft: UnsafeMutablePointer<Int>?,
    _ extraColumnsOnRight: UnsafeMutablePointer<Int>?,
    _ extraRowsOnTop: UnsafeMutablePointer<Int>?,
    _ extraRowsOnBottom: UnsafeMutablePointer<Int>?
) {
    extraColumnsOnLeft?.pointee = pixelBuffer.extendedPixels.left
    extraColumnsOnRight?.pointee = pixelBuffer.extendedPixels.right
    extraRowsOnTop?.pointee = pixelBuffer.extendedPixels.top
    extraRowsOnBottom?.pointee = pixelBuffer.extendedPixels.bottom
}

// MARK: - Formats

public let kCVPixelFormatType_24RGB: OSType = 0x0000_0018
public let kCVPixelFormatType_32ARGB: OSType = 0x0000_0020
public let kCVPixelFormatType_32BGRA: OSType = 0x4247_5241  // 'BGRA'
public let kCVPixelFormatType_32ABGR: OSType = 0x4142_4752  // 'ABGR'
public let kCVPixelFormatType_32RGBA: OSType = 0x5247_4241  // 'RGBA'
public let kCVPixelFormatType_OneComponent8: OSType = 0x4C30_3038  // 'L008'
public let kCVPixelFormatType_422YpCbCr8: OSType = 0x3276_7579  // '2vuy'
public let kCVPixelFormatType_420YpCbCr8Planar: OSType = 0x7934_3230  // 'y420'
public let kCVPixelFormatType_420YpCbCr8PlanarFullRange: OSType = 0x6634_3230  // 'f420'
public let kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange: OSType = 0x3432_3076  // '420v'
public let kCVPixelFormatType_420YpCbCr8BiPlanarFullRange: OSType = 0x3432_3066  // '420f'
public let kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange: OSType = 0x7834_3230  // 'x420'
public let kCVPixelFormatType_420YpCbCr10BiPlanarFullRange: OSType = 0x7866_3230  // 'xf20'

extension PixelFormat {

    /// The layout of a CoreVideo format this package holds; nil for one it
    /// doesn't, as Apple's has no 32RGBA buffers either.
    package init?(pixelFormatType: OSType) {
        switch pixelFormatType {
        case kCVPixelFormatType_32BGRA: self = .bgra8
        case kCVPixelFormatType_OneComponent8: self = .gray8
        case kCVPixelFormatType_420YpCbCr8Planar, kCVPixelFormatType_420YpCbCr8PlanarFullRange: self = .i420
        case kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, kCVPixelFormatType_420YpCbCr8BiPlanarFullRange: self = .nv12
        case kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange, kCVPixelFormatType_420YpCbCr10BiPlanarFullRange: self = .p010
        default: return nil
        }
    }
}

extension ColorInfo {

    /// The range a CoreVideo format says: full for RGB and the full-range
    /// YUV formats, video for the rest.
    package init(pixelFormatType: OSType) {
        switch pixelFormatType {
        case kCVPixelFormatType_420YpCbCr8Planar, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
            kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange:
            self.init(range: .video)
        default:
            self.init(range: .full)
        }
    }
}

// MARK: - Attribute keys

public nonisolated(unsafe) let kCVPixelBufferPixelFormatTypeKey: CFString = "PixelFormatType"
public nonisolated(unsafe) let kCVPixelBufferWidthKey: CFString = "Width"
public nonisolated(unsafe) let kCVPixelBufferHeightKey: CFString = "Height"
public nonisolated(unsafe) let kCVPixelBufferBytesPerRowAlignmentKey: CFString = "BytesPerRowAlignment"
public nonisolated(unsafe) let kCVPixelBufferIOSurfacePropertiesKey: CFString = "IOSurfaceProperties"
public nonisolated(unsafe) let kCVPixelBufferCGImageCompatibilityKey: CFString = "CGImageCompatibility"
public nonisolated(unsafe) let kCVPixelBufferCGBitmapContextCompatibilityKey: CFString = "CGBitmapContextCompatibility"
public nonisolated(unsafe) let kCVPixelBufferMetalCompatibilityKey: CFString = "MetalCompatibility"
public nonisolated(unsafe) let kCVPixelBufferOpenGLCompatibilityKey: CFString = "OpenGLCompatibility"
