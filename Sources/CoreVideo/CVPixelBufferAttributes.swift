import MediaCore
import PixelBuffers

// MARK: - Edges

/// Fills the pixels kept past a buffer's edges with those at its edges.
@discardableResult
public func CVPixelBufferFillExtendedPixels(_ pixelBuffer: CVPixelBuffer) -> CVReturn {
    guard pixelBuffer.pixelBuffer.isInMemory, let record = PixelFormatRecord.of(pixelBuffer.pixelFormatType) else { return kCVReturnUnsupported }
    let extended = pixelBuffer.extendedPixels
    guard extended != .zero else { return kCVReturnSuccess }
    let buffer = pixelBuffer.pixelBuffer
    for (index, plane) in record.planes.enumerated() {
        let block = plane.bits / 8
        // A block smaller than a byte can't be copied alone.
        guard block > 0 else { return kCVReturnUnsupported }
        let across = plane.across, down = plane.down
        let columns = (buffer.width + across - 1) / across, rows = (buffer.height + down - 1) / down
        let left = extended.left / across, right = (buffer.width + extended.right + across - 1) / across - columns
        let top = extended.top / down, bottom = (buffer.height + extended.bottom + down - 1) / down - rows
        let stride = buffer.planes[index].bytesPerRow
        buffer.withMutablePlane(index) { bytes in
            guard let base = bytes.baseAddress else { return }
            for row in 0..<rows {
                let start = base + row * stride, last = start + (columns - 1) * block
                for column in 0..<max(left, 0) { memcpy(start - (column + 1) * block, start, block) }
                for column in 0..<max(right, 0) { memcpy(last + (column + 1) * block, last, block) }
            }
            let width = (max(left, 0) + columns + max(right, 0)) * block, first = base - max(left, 0) * block
            for row in 0..<max(top, 0) { memcpy(first - (row + 1) * stride, first, width) }
            let last = first + (rows - 1) * stride
            for row in 0..<max(bottom, 0) { memcpy(last + (row + 1) * stride, last, width) }
        }
    }
    return kCVReturnSuccess
}

// MARK: - Attributes

/// The attributes a buffer was made with, and its format's description.
@discardableResult
public func CVPixelBufferCopyCreationAttributes(_ pixelBuffer: CVPixelBuffer) -> CFDictionary {
    let attributes = NSMutableDictionary()
    if let given = pixelBuffer.creationAttributes { attributes.addEntries(from: given as? [AnyHashable: Any] ?? [:]) }
    if let description = PixelFormatRecord.of(pixelBuffer.pixelFormatType)?.description { attributes["PixelFormatDescription" as NSString] = description }
    return attributes
}

/// The number that says an object is a pixel buffer.
@discardableResult
public func CVPixelBufferGetTypeID() -> CFTypeID {
    CFTypeID(bitPattern: ObjectIdentifier(CVBuffer.self).hashValue)
}

/// Whether a buffer has all that attributes ask for. One that's
/// an IOSurface's is compatible with Metal, and one in a format that textures
/// are made of with OpenGL.
@discardableResult
public func CVPixelBufferIsCompatibleWithAttributes(_ pixelBuffer: CVPixelBuffer, _ attributes: CFDictionary?) -> Bool {
    guard let attributes else { return true }
    let buffer = pixelBuffer.pixelBuffer, extended = pixelBuffer.extendedPixels, record = PixelFormatRecord.of(pixelBuffer.pixelFormatType)
    func asks(_ key: CFString) -> Bool { (attributes[key] as? NSNumber)?.boolValue ?? false }
    if let width = integer(attributes, kCVPixelBufferWidthKey), width != buffer.width { return false }
    if let height = integer(attributes, kCVPixelBufferHeightKey), height != buffer.height { return false }
    if let types = pixelFormatTypes(attributes), !types.contains(pixelBuffer.pixelFormatType) { return false }
    if let alignment = integer(attributes, kCVPixelBufferBytesPerRowAlignmentKey), alignment > 0,
        buffer.planes.contains(where: { $0.bytesPerRow % alignment != 0 })
    { return false }
    if (integer(attributes, kCVPixelBufferExtendedPixelsLeftKey) ?? 0) > extended.left
        || (integer(attributes, kCVPixelBufferExtendedPixelsRightKey) ?? 0) > extended.right
        || (integer(attributes, kCVPixelBufferExtendedPixelsTopKey) ?? 0) > extended.top
        || (integer(attributes, kCVPixelBufferExtendedPixelsBottomKey) ?? 0) > extended.bottom
    { return false }
    if asks(kCVPixelBufferCGImageCompatibilityKey), record?.image != true { return false }
    if asks(kCVPixelBufferCGBitmapContextCompatibilityKey), record?.bitmapContext != true { return false }
    if asks(kCVPixelBufferOpenGLCompatibilityKey), GLTextureFormat.of(pixelBuffer.pixelFormatType) == nil { return false }
    return pixelBuffer.surface != nil || !asks(kCVPixelBufferMetalCompatibilityKey) && attributes[kCVPixelBufferIOSurfacePropertiesKey] == nil
}

/// The formats attributes allow: one, or any of an array; nil for any.
func pixelFormatTypes(_ attributes: CFDictionary) -> [OSType]? {
    switch attributes[kCVPixelBufferPixelFormatTypeKey] {
    case let number as NSNumber: [number.uint32Value]
    case let numbers as NSArray: numbers.compactMap { ($0 as? NSNumber)?.uint32Value }
    default: nil
    }
}

/// Attributes that meet all of an array's: the formats they all allow, the
/// least common multiple of their alignments, the most pixels past each
/// edge. `kCVReturnError` if their sizes or formats have none in common.
@discardableResult
public func CVPixelBufferCreateResolvedAttributesDictionary(
    _ allocator: CFAllocator?,
    _ attributes: CFArray?,
    _ resolvedDictionaryOut: UnsafeMutablePointer<CFDictionary?>
) -> CVReturn {
    resolvedDictionaryOut.pointee = nil
    let all = (attributes ?? []).compactMap { $0 as? NSDictionary }
    let resolved = NSMutableDictionary()
    for key in [kCVPixelBufferWidthKey, kCVPixelBufferHeightKey] {
        let values = Set(all.compactMap { integer($0, key) })
        guard values.count <= 1 else { return kCVReturnError }
        if let value = values.first { resolved[key] = value as NSNumber }
    }
    for key in [kCVPixelBufferBytesPerRowAlignmentKey, kCVPixelBufferPlaneAlignmentKey] {
        let values = all.compactMap { integer($0, key) }.filter { $0 > 0 }
        if !values.isEmpty { resolved[key] = values.reduce(1, leastCommonMultiple) as NSNumber }
    }
    for key in [
        kCVPixelBufferExtendedPixelsLeftKey, kCVPixelBufferExtendedPixelsRightKey, kCVPixelBufferExtendedPixelsTopKey,
        kCVPixelBufferExtendedPixelsBottomKey,
    ] {
        if let value = all.compactMap({ integer($0, key) }).max() { resolved[key] = value as NSNumber }
    }
    for key in [
        kCVPixelBufferCGImageCompatibilityKey, kCVPixelBufferCGBitmapContextCompatibilityKey, kCVPixelBufferMetalCompatibilityKey,
        kCVPixelBufferOpenGLCompatibilityKey, kCVPixelBufferOpenGLTextureCacheCompatibilityKey,
    ] {
        let values = all.compactMap { $0[key] as? NSNumber }
        if !values.isEmpty { resolved[key] = values.contains { $0.boolValue } as NSNumber }
    }
    let surfaces = all.compactMap { $0[kCVPixelBufferIOSurfacePropertiesKey] as? NSDictionary }
    if !surfaces.isEmpty {
        let properties = NSMutableDictionary()
        for surface in surfaces { properties.addEntries(from: surface as? [AnyHashable: Any] ?? [:]) }
        resolved[kCVPixelBufferIOSurfacePropertiesKey] = properties
    }
    var types = PixelFormatRecord.types
    for allowed in all.compactMap(pixelFormatTypes) { types = (types.count == PixelFormatRecord.types.count ? allowed : types).filter(allowed.contains) }
    guard !types.isEmpty else { return kCVReturnError }
    // In the order of the first that says.
    resolved[kCVPixelBufferPixelFormatTypeKey] = types.map { NSNumber(value: $0) } as NSArray
    resolvedDictionaryOut.pointee = resolved
    return kCVReturnSuccess
}

// MARK: - Planar memory

/// Where a component's plane is, from the start of the structure that says,
/// and its rows' length: big-endian, as QuickTime's were.
public struct CVPlanarComponentInfo: Sendable {

    public var offset: Int32

    public var rowBytes: UInt32

    public init() {
        self.init(offset: 0, rowBytes: 0)
    }

    public init(offset: Int32, rowBytes: UInt32) {
        self.offset = offset
        self.rowBytes = rowBytes
    }
}

public struct CVPlanarPixelBufferInfo: Sendable {

    public var componentInfo: CVPlanarComponentInfo

    public init() {
        self.init(componentInfo: CVPlanarComponentInfo())
    }

    public init(componentInfo: CVPlanarComponentInfo) {
        self.componentInfo = componentInfo
    }
}

public struct CVPlanarPixelBufferInfo_YCbCrPlanar: Sendable {

    public var componentInfoY: CVPlanarComponentInfo
    public var componentInfoCb: CVPlanarComponentInfo
    public var componentInfoCr: CVPlanarComponentInfo

    public init() {
        self.init(componentInfoY: CVPlanarComponentInfo(), componentInfoCb: CVPlanarComponentInfo(), componentInfoCr: CVPlanarComponentInfo())
    }

    public init(componentInfoY: CVPlanarComponentInfo, componentInfoCb: CVPlanarComponentInfo, componentInfoCr: CVPlanarComponentInfo) {
        self.componentInfoY = componentInfoY
        self.componentInfoCb = componentInfoCb
        self.componentInfoCr = componentInfoCr
    }
}

public struct CVPlanarPixelBufferInfo_YCbCrBiPlanar: Sendable {

    public var componentInfoY: CVPlanarComponentInfo
    public var componentInfoCbCr: CVPlanarComponentInfo

    public init() {
        self.init(componentInfoY: CVPlanarComponentInfo(), componentInfoCbCr: CVPlanarComponentInfo())
    }

    public init(componentInfoY: CVPlanarComponentInfo, componentInfoCbCr: CVPlanarComponentInfo) {
        self.componentInfoY = componentInfoY
        self.componentInfoCbCr = componentInfoCbCr
    }
}
