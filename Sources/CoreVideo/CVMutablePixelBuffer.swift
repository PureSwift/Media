/// What went wrong, as an error to throw: a `CVReturn` other than success.
public struct CVError: Error, RawRepresentable, Hashable, CustomStringConvertible {

    public var rawValue: CVReturn

    public init?(rawValue: CVReturn) {
        guard rawValue != kCVReturnSuccess else { return nil }
        self.rawValue = rawValue
    }

    private init(_ rawValue: CVReturn) {
        self.rawValue = rawValue
    }

    /// Throws a result that isn't success.
    public static func check(_ status: CVReturn) throws(CVError) {
        if let error = CVError(rawValue: status) { throw error }
    }

    public var description: String {
        let name =
            switch rawValue {
            case kCVReturnError: "kCVReturnError"
            case kCVReturnInvalidArgument: "kCVReturnInvalidArgument"
            case kCVReturnAllocationFailed: "kCVReturnAllocationFailed"
            case kCVReturnUnsupported: "kCVReturnUnsupported"
            case kCVReturnInvalidDisplay: "kCVReturnInvalidDisplay"
            case kCVReturnDisplayLinkAlreadyRunning: "kCVReturnDisplayLinkAlreadyRunning"
            case kCVReturnDisplayLinkNotRunning: "kCVReturnDisplayLinkNotRunning"
            case kCVReturnDisplayLinkCallbacksNotSet: "kCVReturnDisplayLinkCallbacksNotSet"
            case kCVReturnInvalidPixelFormat: "kCVReturnInvalidPixelFormat"
            case kCVReturnInvalidSize: "kCVReturnInvalidSize"
            case kCVReturnInvalidPixelBufferAttributes: "kCVReturnInvalidPixelBufferAttributes"
            case kCVReturnPixelBufferNotOpenGLCompatible: "kCVReturnPixelBufferNotOpenGLCompatible"
            case kCVReturnPixelBufferNotMetalCompatible: "kCVReturnPixelBufferNotMetalCompatible"
            case kCVReturnWouldExceedAllocationThreshold: "kCVReturnWouldExceedAllocationThreshold"
            case kCVReturnPoolAllocationFailed: "kCVReturnPoolAllocationFailed"
            case kCVReturnInvalidPoolAttributes: "kCVReturnInvalidPoolAttributes"
            case kCVReturnRetry: "kCVReturnRetry"
            default: "Unknown"
            }
        return "\(name) (\(rawValue))"
    }

    public var errorDescription: String? {
        "The operation couldn’t be completed. (OSStatus error \(rawValue).)"
    }

    public static let internalError = CVError(kCVReturnError)
    public static let invalidArgument = CVError(kCVReturnInvalidArgument)
    public static let allocationFailed = CVError(kCVReturnAllocationFailed)
    public static let unsupported = CVError(kCVReturnUnsupported)
    public static let invalidPixelFormat = CVError(kCVReturnInvalidPixelFormat)
    public static let invalidSize = CVError(kCVReturnInvalidSize)
    public static let invalidPixelBufferAttributes = CVError(kCVReturnInvalidPixelBufferAttributes)
    public static let pixelBufferNotMetalCompatible = CVError(kCVReturnPixelBufferNotMetalCompatible)
    public static let wouldExceedAllocationThreshold = CVError(kCVReturnWouldExceedAllocationThreshold)
    public static let poolAllocationFailed = CVError(kCVReturnPoolAllocationFailed)
    public static let invalidPoolAttributes = CVError(kCVReturnInvalidPoolAttributes)
    public static let retry = CVError(kCVReturnRetry)
}

// MARK: - What holds a buffer

/// Something that has a buffer.
public protocol CVBufferRepresentable<Buffer>: ~Copyable {

    associatedtype Buffer: CVBuffer

    /// Gives the buffer itself, which mustn't be kept, or written unless
    /// this can be.
    func withUnsafeBuffer<R: ~Copyable>(_ body: (Buffer) throws -> sending R) rethrows -> sending R
}

public protocol CVImageBufferRepresentable: CVBufferRepresentable, ~Copyable {}

public protocol CVPixelBufferRepresentable: CVImageBufferRepresentable, ~Copyable {}

/// Takes a buffer out of `withUnsafeBuffer`, which lets only what's
/// sendable out.
private struct Kept: @unchecked Sendable {
    var buffer: CVBuffer
}

extension CVBufferRepresentable where Self: ~Copyable {

    var unsafeBuffer: CVBuffer { withUnsafeBuffer { Kept(buffer: $0) }.buffer }
}

extension CVImageBufferRepresentable where Self: ~Copyable {

    public var encodedSize: CGSize { CVImageBufferGetEncodedSize(unsafeBuffer) }

    public var displaySize: CGSize { CVImageBufferGetDisplaySize(unsafeBuffer) }

    public var cleanRect: CGRect { CVImageBufferGetCleanRect(unsafeBuffer) }

    public var originPosition: CVImageBufferOriginPosition { CVImageBufferIsFlipped(unsafeBuffer) ? .topLeft : .bottomLeft }
}

/// A plane's size in pixels, and its rows' length.
public struct CVPixelBufferPlaneProperties: Hashable, Sendable {

    public var size: CVImageSize

    public var bytesPerRow: Int

    public init(size: CVImageSize, bytesPerRow: Int) {
        self.size = size
        self.bytesPerRow = bytesPerRow
    }
}

/// Pixels past each edge of a picture.
public struct CVPixelBufferPadding: Hashable, Sendable {

    public var left: Int
    public var right: Int
    public var top: Int
    public var bottom: Int

    public init(left: Int = 0, right: Int = 0, top: Int = 0, bottom: Int = 0) {
        self.left = left
        self.right = right
        self.top = top
        self.bottom = bottom
    }

    public static let zero = CVPixelBufferPadding()
}

extension CVBuffer {
    public typealias OriginPosition = CVImageBufferOriginPosition
    public typealias Size = CVImageSize
    public typealias PlaneProperties = CVPixelBufferPlaneProperties
    public typealias Padding = CVPixelBufferPadding
}

extension CVPixelBufferRepresentable where Self: ~Copyable {

    public typealias Attachments = CVAttachmentAccess<CVPixelBufferAttachmentKeyDefinitions>

    public var attachments: Attachments { Attachments(unsafeBuffer) }

    /// What makes a buffer alike.
    public var creationAttributes: CVPixelBufferCreationAttributes {
        let buffer = unsafeBuffer
        let given = CVPixelBufferAttributes(buffer.creationAttributes)
        var attributes = CVPixelBufferCreationAttributes(
            pixelFormatType: pixelFormatType, size: size, compatibility: given.compatibility, bytesPerRowAlignment: given.bytesPerRowAlignment,
            planeAlignment: given.planeAlignment, extendedPixels: given.extendedPixels)
        attributes.backing = buffer.surface != nil && given.backing == .memory ? .ioSurface : given.backing
        return attributes
    }

    public var pixelFormatType: CVPixelFormatType { CVPixelFormatType(rawValue: CVPixelBufferGetPixelFormatType(unsafeBuffer)) }

    public var size: CVImageSize {
        let buffer = unsafeBuffer
        return CVImageSize(width: CVPixelBufferGetWidth(buffer), height: CVPixelBufferGetHeight(buffer))
    }

    public var extendedPixels: CVPixelBufferPadding { unsafeBuffer.extendedPixels }

    /// The buffer's planes: 1 for one that isn't planar.
    public var planeCount: Int { max(CVPixelBufferGetPlaneCount(unsafeBuffer), 1) }

    public var isPlanar: Bool { CVPixelBufferIsPlanar(unsafeBuffer) }

    public var planeProperties: [CVPixelBufferPlaneProperties] {
        let buffer = unsafeBuffer
        guard CVPixelBufferIsPlanar(buffer) else { return [CVPixelBufferPlaneProperties(size: size, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer))] }
        return (0..<CVPixelBufferGetPlaneCount(buffer)).map {
            CVPixelBufferPlaneProperties(
                size: CVImageSize(width: CVPixelBufferGetWidthOfPlane(buffer, $0), height: CVPixelBufferGetHeightOfPlane(buffer, $0)),
                bytesPerRow: CVPixelBufferGetBytesPerRowOfPlane(buffer, $0))
        }
    }

    /// Lets each plane's bytes be read during the call.
    public func accessUnsafeRawPlaneBytes<R>(
        _ block: ([(properties: CVPixelBufferPlaneProperties, bytes: UnsafeRawBufferPointer)]) throws -> sending R
    ) rethrows -> sending R {
        try withPlanes(unsafeBuffer, planeProperties, .readOnly) { planes in try block(planes.map { ($0.properties, UnsafeRawBufferPointer($0.bytes)) }) }
    }

    public func isCompatibleWith(_ attributes: CVPixelBufferCreationAttributes) -> Bool {
        isCompatibleWith(CVPixelBufferAttributes(attributes))
    }

    public func isCompatibleWith(_ attributes: CVPixelBufferAttributes) -> Bool {
        CVPixelBufferIsCompatibleWithAttributes(unsafeBuffer, attributes.dictionary)
    }
}

private func withPlanes<R>(
    _ buffer: CVBuffer, _ properties: [CVPixelBufferPlaneProperties], _ flags: CVPixelBufferLockFlags,
    _ body: ([(properties: CVPixelBufferPlaneProperties, bytes: UnsafeMutableRawBufferPointer)]) throws -> sending R
) rethrows -> sending R {
    _ = CVPixelBufferLockBaseAddress(buffer, flags)
    defer { _ = CVPixelBufferUnlockBaseAddress(buffer, flags) }
    let planes = properties.enumerated().map { index, properties in
        let base = CVPixelBufferIsPlanar(buffer) ? CVPixelBufferGetBaseAddressOfPlane(buffer, index) : CVPixelBufferGetBaseAddress(buffer)
        return (properties, UnsafeMutableRawBufferPointer(start: base, count: base == nil ? 0 : properties.bytesPerRow * properties.size.height))
    }
    return try body(planes)
}

// MARK: - Pixel buffers

/// A pixel buffer that only its holder has, to write; `CVReadOnlyPixelBuffer`
/// shares it once it's written.
public struct CVMutablePixelBuffer: ~Copyable, Sendable, CVPixelBufferRepresentable {

    public typealias Buffer = CVPixelBuffer

    let buffer: CVPixelBuffer

    /// Takes a buffer that nothing else is to use.
    public init(unsafeBuffer: sending CVPixelBuffer) {
        buffer = unsafeBuffer
    }

    public init(_ attributes: CVPixelBufferCreationAttributes) throws {
        var buffer: CVPixelBuffer?
        try CVError.check(
            CVPixelBufferCreate(
                nil, attributes.size.width, attributes.size.height, attributes.pixelFormatType.rawValue, CVPixelBufferAttributes(attributes).dictionary,
                &buffer))
        guard let buffer else { throw CVError.allocationFailed }
        self.buffer = buffer
        if let attached = attributes.attachments { attachments.update(from: attached) }
    }

    public func withUnsafeBuffer<R: ~Copyable>(_ body: (CVPixelBuffer) throws -> sending R) rethrows -> sending R {
        try body(buffer)
    }

    public var attachments: Attachments {
        _read { yield CVAttachmentAccess(buffer) }
        _modify {
            var attachments = CVAttachmentAccess<CVPixelBufferAttachmentKeyDefinitions>(buffer)
            yield &attachments
        }
    }

    /// Lets each plane's bytes be written during the call.
    public mutating func accessUnsafeMutableRawPlaneBytes<R>(
        _ block: ([(properties: CVPixelBufferPlaneProperties, bytes: UnsafeMutableRawBufferPointer)]) throws -> sending R
    ) rethrows -> sending R {
        try withPlanes(buffer, planeProperties, [], block)
    }

    /// Fills the pixels kept past the edges with those at the edges.
    @discardableResult
    public mutating func fillExtendedPixels() -> Bool {
        CVPixelBufferFillExtendedPixels(buffer) == kCVReturnSuccess
    }

    /// Makes buffers alike, reusing the memory of those that went.
    public final class Pool: Sendable {

        public struct Configuration: Equatable, Sendable {

            /// The seconds an unused buffer's memory is kept for.
            public var ageOutDuration: TimeInterval

            public var minimumBufferCount: Int

            public init(ageOutDuration: TimeInterval = 1, minimumBufferCount: Int = 0) {
                self.ageOutDuration = ageOutDuration
                self.minimumBufferCount = minimumBufferCount
            }
        }

        public struct AllocationAttributes: Equatable, Sendable {

            /// The most buffers that can be in use for another to be made.
            public var allocationThreshold: Int?

            public init(allocationThreshold: Int? = nil) {
                self.allocationThreshold = allocationThreshold
            }
        }

        private let pool: CVPixelBufferPool

        public init(unsafePool: sending CVPixelBufferPool) {
            pool = unsafePool
        }

        public init(pixelBufferAttributes attributes: CVPixelBufferCreationAttributes, configuration: Configuration = .init()) throws {
            var pool: CVPixelBufferPool?
            let options = NSMutableDictionary()
            options[kCVPixelBufferPoolMaximumBufferAgeKey] = configuration.ageOutDuration as NSNumber
            options[kCVPixelBufferPoolMinimumBufferCountKey] = configuration.minimumBufferCount as NSNumber
            try CVError.check(CVPixelBufferPoolCreate(nil, options, CVPixelBufferAttributes(attributes).dictionary, &pool))
            guard let pool else { throw CVError.poolAllocationFailed }
            self.pool = pool
        }

        public var pixelBufferAttributes: CVPixelBufferCreationAttributes {
            CVPixelBufferCreationAttributes(CVPixelBufferAttributes(pool.pixelBufferAttributes))
                ?? CVPixelBufferCreationAttributes(
                    pixelFormatType: CVPixelFormatType(rawValue: pool.layout.record.type), size: CVImageSize(width: pool.layout.width, height: pool.layout.height))
        }

        public func makeMutablePixelBuffer(_ attributes: AllocationAttributes = .init()) throws -> CVMutablePixelBuffer {
            let (status, buffer) = pool.make(threshold: attributes.allocationThreshold)
            try CVError.check(status)
            guard let buffer else { throw CVError.poolAllocationFailed }
            return CVMutablePixelBuffer(kept: buffer)
        }

        public func flush(agedOutOnly: Bool = true) {
            pool.flush(all: !agedOutOnly)
        }
    }

    private init(kept buffer: CVPixelBuffer) {
        self.buffer = buffer
    }
}

/// A pixel buffer that's only read from now on, by any number.
public final class CVReadOnlyPixelBuffer: CVPixelBufferRepresentable, Sendable {

    public typealias Buffer = CVPixelBuffer

    private let buffer: CVPixelBuffer

    public init(_ mutableBuffer: consuming CVMutablePixelBuffer) {
        buffer = mutableBuffer.buffer
    }

    public init(unsafeBuffer: sending CVPixelBuffer) {
        buffer = unsafeBuffer
    }

    public func withUnsafeBuffer<R: ~Copyable>(_ body: (CVPixelBuffer) throws -> sending R) rethrows -> sending R {
        try body(buffer)
    }
}

// MARK: - Attributes

/// All it takes to make a pixel buffer.
public struct CVPixelBufferCreationAttributes: Sendable, Equatable {

    /// Where the pixels are: in memory, or in an IOSurface, which is memory
    /// too here.
    public enum Backing: Sendable, Equatable {

        case memory
        case ioSurface
        case ioSurfaceWithProperties([String: any Sendable])

        public static func == (lhs: Backing, rhs: Backing) -> Bool {
            switch (lhs, rhs) {
            case (.memory, .memory), (.ioSurface, .ioSurface): true
            case (.ioSurfaceWithProperties(let a), .ioSurfaceWithProperties(let b)):
                CVAttachmentRawValue.dictionary(a).isEqual(CVAttachmentRawValue.dictionary(b))
            default: false
            }
        }
    }

    public var pixelFormatType: CVPixelFormatType

    public var size: CVImageSize

    public var backing: Backing = .ioSurface

    public var compatibility: CVPixelFormatDescription.Compatibility

    public var planeAlignment: Int?

    public var bytesPerRowAlignment: Int?

    public var extendedPixels: CVPixelBufferPadding?

    /// What's attached to a buffer once it's made.
    public var attachments: CVAttachmentContainer<CVPixelBufferAttachmentKeyDefinitions>?

    public init(
        pixelFormatType: CVPixelFormatType, size: CVImageSize, compatibility: CVPixelFormatDescription.Compatibility = [],
        bytesPerRowAlignment: Int? = nil, planeAlignment: Int? = nil, extendedPixels: CVPixelBufferPadding? = nil,
        attachments: CVAttachmentContainer<CVPixelBufferAttachmentKeyDefinitions>? = nil
    ) {
        self.pixelFormatType = pixelFormatType
        self.size = size
        self.compatibility = compatibility
        self.bytesPerRowAlignment = bytesPerRowAlignment
        self.planeAlignment = planeAlignment
        self.extendedPixels = extendedPixels
        self.attachments = attachments
    }

    public init(
        pixelFormatType: CVPixelFormatType, size: CVImageSize, compatibility: CVPixelFormatDescription.Compatibility = [],
        bytesPerRowAlignment: Int? = nil, planeAlignment: Int? = nil, extendedPixels: CVPixelBufferPadding? = nil
    ) {
        self.init(
            pixelFormatType: pixelFormatType, size: size, compatibility: compatibility, bytesPerRowAlignment: bytesPerRowAlignment,
            planeAlignment: planeAlignment, extendedPixels: extendedPixels, attachments: nil)
    }

    /// Nil for attributes without a size or a format; the first format, of
    /// several.
    public init?(_ attributes: CVPixelBufferAttributes) {
        guard let type = attributes.pixelFormatTypes?.first, let size = attributes.size else { return nil }
        self.init(
            pixelFormatType: type, size: size, compatibility: attributes.compatibility, bytesPerRowAlignment: attributes.bytesPerRowAlignment,
            planeAlignment: attributes.planeAlignment, extendedPixels: attributes.extendedPixels, attachments: attributes.attachments)
        backing = attributes.backing
    }
}

/// Some of what it takes to make a pixel buffer, or what's asked of one.
@dynamicMemberLookup
public struct CVPixelBufferAttributes: @unchecked Sendable {

    private var items: [String: any Sendable]

    public var attachments: CVAttachmentContainer<CVPixelBufferAttachmentKeyDefinitions>?

    /// The attributes, by `kCVPixelBuffer…` keys.
    public var rawAttributes: [String: any Sendable] { items }

    /// For CoreVideo's functions.
    var dictionary: CFDictionary { CVAttachmentRawValue.dictionary(items) }

    public init(rawAttributes: [String: any Sendable]) {
        items = rawAttributes
    }

    init(_ dictionary: CFDictionary?) {
        items = [:]
        for key in dictionary?.allKeys ?? [] {
            guard let name = key as? String, let value = dictionary?.object(forKey: name as NSString) else { continue }
            items[name] = Self.sendable(value)
        }
    }

    /// A property list's value as Swift's types, which are sendable.
    private static func sendable(_ value: Any) -> (any Sendable)? {
        switch CVAttachmentRawValue.object(value) {
        case let string as NSString: string as String
        case let data as NSData: data as Data
        case let number as NSNumber: number.doubleValue == number.doubleValue.rounded() ? number.intValue : number.doubleValue
        case let array as NSArray: array.compactMap(sendable)
        case let items as NSDictionary:
            Dictionary(items.allKeys.compactMap { key in
                (key as? String).flatMap { name in items.object(forKey: name as NSString).flatMap(sendable).map { (name, $0) } }
            }) { first, _ in first }
        default: nil
        }
    }

    public init(_ attributes: CVPixelBufferCreationAttributes) {
        self.init(
            size: attributes.size, compatibility: attributes.compatibility, bytesPerRowAlignment: attributes.bytesPerRowAlignment,
            planeAlignment: attributes.planeAlignment, extendedPixels: attributes.extendedPixels)
        items[kCVPixelBufferPixelFormatTypeKey as String] = attributes.pixelFormatType.rawValue
        backing = attributes.backing
        attachments = attributes.attachments
    }

    public init(
        pixelFormatTypes: [CVPixelFormatType]? = nil, size: CVImageSize? = nil, compatibility: CVPixelFormatDescription.Compatibility = [],
        bytesPerRowAlignment: Int? = nil, planeAlignment: Int? = nil, extendedPixels: CVPixelBufferPadding? = nil
    ) {
        items = [:]
        self.pixelFormatTypes = pixelFormatTypes
        self.size = size
        self.compatibility = compatibility
        self.bytesPerRowAlignment = bytesPerRowAlignment
        self.planeAlignment = planeAlignment
        self.extendedPixels = extendedPixels
        backing = .ioSurface
    }

    /// Attributes that meet all of these; nil if none can.
    public init?(merging values: [CVPixelBufferAttributes]) {
        var resolved: CFDictionary?
        guard CVPixelBufferCreateResolvedAttributesDictionary(nil, NSArray(array: values.map(\.dictionary)), &resolved) == kCVReturnSuccess else { return nil }
        self.init(resolved)
        for value in values {
            guard let added = value.attachments else { continue }
            if attachments == nil { attachments = added } else { attachments?.update(from: added) }
        }
    }

    // MARK: Each of them

    private func integer(_ key: CFString) -> Int? { (items[key as String] as Any?).flatMap { $0 as? NSNumber }?.intValue }

    public var pixelFormatTypes: [CVPixelFormatType]? {
        get { CoreVideo.pixelFormatTypes(dictionary)?.map { CVPixelFormatType(rawValue: $0) } }
        set { items[kCVPixelBufferPixelFormatTypeKey as String] = newValue.map { $0.map(\.rawValue) } }
    }

    private var pixelFormatType: CVPixelFormatType? {
        get { pixelFormatTypes?.first }
        set { items[kCVPixelBufferPixelFormatTypeKey as String] = newValue?.rawValue }
    }

    private var size: CVImageSize? {
        get {
            guard let width = integer(kCVPixelBufferWidthKey), let height = integer(kCVPixelBufferHeightKey) else { return nil }
            return CVImageSize(width: width, height: height)
        }
        set {
            items[kCVPixelBufferWidthKey as String] = newValue?.width
            items[kCVPixelBufferHeightKey as String] = newValue?.height
        }
    }

    private var backing: CVPixelBufferCreationAttributes.Backing {
        get {
            guard let properties = dictionary[kCVPixelBufferIOSurfacePropertiesKey] as? NSDictionary else { return .memory }
            guard properties.count > 0, let items = Self.sendable(properties) as? [String: any Sendable] else { return .ioSurface }
            return .ioSurfaceWithProperties(items)
        }
        set {
            items[kCVPixelBufferIOSurfacePropertiesKey as String] =
                switch newValue {
                case .memory: nil
                case .ioSurface: [:] as [String: any Sendable]
                case .ioSurfaceWithProperties(let properties): properties
                }
        }
    }

    private nonisolated(unsafe) static let compatibilities: [(CFString, CVPixelFormatDescription.Compatibility)] = [
        (kCVPixelBufferMetalCompatibilityKey, .metalTexture), (kCVPixelBufferCGBitmapContextCompatibilityKey, .cgBitmapContext),
        (kCVPixelBufferCGImageCompatibilityKey, .cgImage), (kCVPixelBufferIOSurfaceCoreAnimationCompatibilityKey, .ioSurfaceCoreAnimation),
    ]

    private var compatibility: CVPixelFormatDescription.Compatibility {
        get { Self.compatibilities.reduce(into: []) { if (integer($1.0) ?? 0) != 0 { $0.insert($1.1) } } }
        set {
            for (key, one) in Self.compatibilities {
                // Core Animation's is said only when asked for.
                items[key as String] = one == .ioSurfaceCoreAnimation && !newValue.contains(one) ? nil : newValue.contains(one)
            }
        }
    }

    private var bytesPerRowAlignment: Int? {
        get { integer(kCVPixelBufferBytesPerRowAlignmentKey) }
        set { items[kCVPixelBufferBytesPerRowAlignmentKey as String] = newValue }
    }

    private var planeAlignment: Int? {
        get { integer(kCVPixelBufferPlaneAlignmentKey) }
        set { items[kCVPixelBufferPlaneAlignmentKey as String] = newValue }
    }

    private var extendedPixels: CVPixelBufferPadding? {
        get {
            let edges = [
                kCVPixelBufferExtendedPixelsLeftKey, kCVPixelBufferExtendedPixelsRightKey, kCVPixelBufferExtendedPixelsTopKey,
                kCVPixelBufferExtendedPixelsBottomKey,
            ].map(integer)
            guard edges.contains(where: { $0 != nil }) else { return nil }
            return CVPixelBufferPadding(left: edges[0] ?? 0, right: edges[1] ?? 0, top: edges[2] ?? 0, bottom: edges[3] ?? 0)
        }
        set {
            items[kCVPixelBufferExtendedPixelsLeftKey as String] = newValue?.left
            items[kCVPixelBufferExtendedPixelsRightKey as String] = newValue?.right
            items[kCVPixelBufferExtendedPixelsTopKey as String] = newValue?.top
            items[kCVPixelBufferExtendedPixelsBottomKey as String] = newValue?.bottom
        }
    }

    // MARK: By key path

    public subscript(dynamicMember keyPath: WritableKeyPath<CVPixelBufferCreationAttributes, CVPixelFormatType>) -> CVPixelFormatType? {
        get { pixelFormatType }
        set { pixelFormatType = newValue }
    }

    public subscript(dynamicMember keyPath: WritableKeyPath<CVPixelBufferCreationAttributes, CVImageSize>) -> CVImageSize? {
        get { size }
        set { size = newValue }
    }

    public subscript(
        dynamicMember keyPath: WritableKeyPath<CVPixelBufferCreationAttributes, CVPixelBufferCreationAttributes.Backing>
    ) -> CVPixelBufferCreationAttributes.Backing {
        get { backing }
        set { backing = newValue }
    }

    public subscript(
        dynamicMember keyPath: WritableKeyPath<CVPixelBufferCreationAttributes, CVPixelFormatDescription.Compatibility>
    ) -> CVPixelFormatDescription.Compatibility {
        get { compatibility }
        set { compatibility = newValue }
    }

    public subscript(dynamicMember keyPath: WritableKeyPath<CVPixelBufferCreationAttributes, CVPixelBufferPadding?>) -> CVPixelBufferPadding? {
        get { extendedPixels }
        set { extendedPixels = newValue }
    }

    public subscript(dynamicMember keyPath: WritableKeyPath<CVPixelBufferCreationAttributes, Int?>) -> Int? {
        get { keyPath == \.planeAlignment ? planeAlignment : bytesPerRowAlignment }
        set { if keyPath == \.planeAlignment { planeAlignment = newValue } else { bytesPerRowAlignment = newValue } }
    }

    /// Nil: a buffer isn't made with a description.
    public subscript(dynamicMember keyPath: WritableKeyPath<CVPixelBufferCreationAttributes, CVPixelFormatDescription?>) -> CVPixelFormatDescription? {
        get { nil }
        set {}
    }

    /// Nil: none of what a buffer's made with is yes or no.
    public subscript(dynamicMember keyPath: WritableKeyPath<CVPixelBufferCreationAttributes, Bool>) -> Bool? {
        get { nil }
        set {}
    }
}
