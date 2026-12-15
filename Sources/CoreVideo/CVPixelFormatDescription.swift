import Foundation
import Synchronization
import MediaCore
import PixelBuffers

/// A pixel format's layout, and what Apple's CoreVideo says of it.
struct PixelFormatRecord: Sendable {

    /// One plane, or the whole of a format that has none.
    struct Plane: Sendable {
        /// The bits a block of pixels takes.
        var bits: Int
        /// The pixels across and down a block.
        var blockWidth = 1
        var blockHeight = 1
        /// The blocks a row's length is a multiple of.
        var blockAlignment = 1
        /// The picture's pixels across and down one of the plane's.
        var horizontal = 1
        var vertical = 1
        /// A block of black, or of no transparency.
        var black: [UInt8]?

        /// The picture's pixels across and down a block. One of several
        /// pixels is subsampled within itself.
        var across: Int { blockWidth > 1 ? blockWidth : horizontal }
        var down: Int { blockHeight > 1 ? blockHeight : vertical }
    }

    var type: OSType
    var bitsPerComponent: Int?
    var contains: CVPixelFormatDescription.Components
    /// What it says it doesn't contain: it says nothing of the rest.
    var lacks: CVPixelFormatDescription.Components
    var range: CVPixelFormatDescription.ComponentRange?
    var bitmapInfo: Int?
    var image: Bool?
    var bitmapContext: Bool?
    var isPlanar: Bool
    /// A planar format's own horizontal subsampling, which few have.
    var subsampling: Int?
    var planes: [Plane]
    /// What it was registered with, if it was.
    nonisolated(unsafe) var dictionary: CFDictionary?

    init(
        _ type: OSType, bitsPerComponent: Int? = nil, contains: CVPixelFormatDescription.Components = [],
        lacks: CVPixelFormatDescription.Components = [], range: CVPixelFormatDescription.ComponentRange? = nil, bitmapInfo: Int? = nil,
        image: Bool? = nil, bitmapContext: Bool? = nil, isPlanar: Bool = false, subsampling: Int? = nil, planes: [Plane]
    ) {
        self.type = type
        self.bitsPerComponent = bitsPerComponent
        self.contains = contains
        self.lacks = lacks
        self.range = range
        self.bitmapInfo = bitmapInfo
        self.image = image
        self.bitmapContext = bitmapContext
        self.isPlanar = isPlanar
        self.subsampling = subsampling
        self.planes = planes
    }

    // MARK: Finding

    private static let registered = Mutex<[OSType: PixelFormatRecord]>([:])

    private static let known = Dictionary(uniqueKeysWithValues: all.map { ($0.type, $0) })

    static func of(_ type: OSType) -> PixelFormatRecord? {
        registered.withLock { $0[type] } ?? known[type]
    }

    static func register(_ record: PixelFormatRecord) {
        registered.withLock { $0[record.type] = record }
    }

    static var types: [OSType] {
        let added = registered.withLock { Array($0.keys) }
        return all.map(\.type) + added.filter { known[$0] == nil }.sorted()
    }

    /// The layout of buffers of the format.
    var format: PixelFormat {
        if let format = PixelFormat(pixelFormatType: type) { return format }
        return PixelFormat(
            name: CVPixelFormatTypeCopyFourCharCodeString(type) as String,
            planes: planes.map {
                // A block of fewer than 8 bits: as many as fill bytes.
                let blocks = $0.bits % 8 == 0 ? 1 : 8
                return PixelFormat.Plane(
                    bytesPerElement: $0.bits * blocks / 8, horizontalSubsampling: $0.across * blocks, verticalSubsampling: $0.down)
            },
            isYUV: contains.contains(.yCbCr),
            bitsPerComponent: bitsPerComponent ?? 8
        )
    }

    // MARK: As dictionaries

    var description: CFDictionary {
        if let dictionary { return dictionary }
        var items: [String: Any] = [kCVPixelFormatConstant as String: NSNumber(value: type)]
        func set(_ key: CFString, _ value: Any?) { if let value { items[key as String] = value } }
        set(kCVPixelFormatBitsPerComponent, bitsPerComponent.map { $0 as NSNumber })
        set(kCVPixelFormatComponentRange, range?.name)
        set(kCVPixelFormatCGBitmapInfo, bitmapInfo.map { $0 as NSNumber })
        set(kCVPixelFormatCGImageCompatibility, image.map { $0 as NSNumber })
        set(kCVPixelFormatCGBitmapContextCompatibility, bitmapContext.map { $0 as NSNumber })
        for (key, component) in Self.componentKeys {
            if contains.contains(component) { set(key, true as NSNumber) } else if lacks.contains(component) { set(key, false as NSNumber) }
        }
        func layout(_ plane: Plane) -> [String: Any] {
            var items: [String: Any] = [kCVPixelFormatBitsPerBlock as String: plane.bits as NSNumber]
            if plane.blockWidth != 1 { items[kCVPixelFormatBlockWidth as String] = plane.blockWidth as NSNumber }
            if plane.blockHeight != 1 { items[kCVPixelFormatBlockHeight as String] = plane.blockHeight as NSNumber }
            if plane.blockAlignment != 1 { items[kCVPixelFormatBlockHorizontalAlignment as String] = plane.blockAlignment as NSNumber }
            if plane.horizontal != 1 || plane.vertical != 1 {
                items[kCVPixelFormatHorizontalSubsampling as String] = plane.horizontal as NSNumber
                items[kCVPixelFormatVerticalSubsampling as String] = plane.vertical as NSNumber
            }
            if let black = plane.black { items[kCVPixelFormatBlackBlock as String] = Data(black) as NSData }
            return items
        }
        if isPlanar {
            set(kCVPixelFormatHorizontalSubsampling, subsampling.map { $0 as NSNumber })
            set(kCVPixelFormatPlanes, planes.map { NSDictionary(dictionary: layout($0)) } as NSArray)
        } else {
            items.merge(layout(planes[0])) { $1 }
        }
        return NSDictionary(dictionary: items)
    }

    private nonisolated(unsafe) static let componentKeys: [(CFString, CVPixelFormatDescription.Components)] = [
        (kCVPixelFormatContainsRGB, .rgb), (kCVPixelFormatContainsYCbCr, .yCbCr), (kCVPixelFormatContainsGrayscale, .grayscale),
        (kCVPixelFormatContainsAlpha, .alpha), (kCVPixelFormatContainsSenselArray, .senselArray),
    ]

    /// A format a program describes; nil if its layout isn't said.
    init?(_ type: OSType, _ dictionary: CFDictionary) {
        func number(_ items: CFDictionary, _ key: CFString) -> Int? { (items[key] as? NSNumber)?.intValue }
        func plane(_ items: CFDictionary) -> Plane? {
            guard let bits = number(items, kCVPixelFormatBitsPerBlock), bits > 0, bits <= 1 << 16 else { return nil }
            func positive(_ key: CFString) -> Int { min(max(number(items, key) ?? 1, 1), 1 << 16) }
            return Plane(
                bits: bits, blockWidth: positive(kCVPixelFormatBlockWidth), blockHeight: positive(kCVPixelFormatBlockHeight),
                blockAlignment: positive(kCVPixelFormatBlockHorizontalAlignment), horizontal: positive(kCVPixelFormatHorizontalSubsampling),
                vertical: positive(kCVPixelFormatVerticalSubsampling), black: (items[kCVPixelFormatBlackBlock] as? NSData).map { [UInt8]($0 as Data) })
        }
        let planes = (dictionary[kCVPixelFormatPlanes] as? NSArray)?.compactMap { ($0 as? NSDictionary).flatMap(plane) }
        guard let all = planes ?? plane(dictionary).map({ [$0] }), !all.isEmpty else { return nil }
        self.init(type, isPlanar: planes != nil, planes: all)
        bitsPerComponent = number(dictionary, kCVPixelFormatBitsPerComponent)
        for (key, component) in Self.componentKeys {
            if let value = number(dictionary, key) { if value != 0 { contains.insert(component) } else { lacks.insert(component) } }
        }
        range = (dictionary[kCVPixelFormatComponentRange] as? NSString).flatMap { CVPixelFormatDescription.ComponentRange(name: $0) }
        self.dictionary = dictionary
    }
}

// MARK: - Descriptions

/// What a pixel format is: the bits of its blocks, its planes, what it
/// contains. Nil for one that isn't known.
@discardableResult
public func CVPixelFormatDescriptionCreateWithPixelFormatType(_ allocator: CFAllocator?, _ pixelFormat: OSType) -> CFDictionary? {
    PixelFormatRecord.of(pixelFormat)?.description
}

/// The codes of all the formats that are known, as numbers.
@discardableResult
public func CVPixelFormatDescriptionArrayCreateWithAllPixelFormatTypes(_ allocator: CFAllocator?) -> CFArray? {
    PixelFormatRecord.types.map { NSNumber(value: $0) } as NSArray
}

/// Adds a format, for buffers to be made of it.
public func CVPixelFormatDescriptionRegisterDescriptionWithPixelFormatType(_ description: CFDictionary, _ pixelFormat: OSType) {
    guard let record = PixelFormatRecord(pixelFormat, description) else { return }
    PixelFormatRecord.register(record)
}

/// Whether buffers can be made of a format a GPU compresses: never.
@discardableResult
public func CVIsCompressedPixelFormatAvailable(_ pixelFormatType: OSType) -> Bool {
    false
}

/// A format's code as its four characters, or as a number if it's small.
@discardableResult
public func CVPixelFormatTypeCopyFourCharCodeString(_ pixelFormat: OSType) -> CFString {
    let bytes = [24, 16, 8, 0].map { UInt8(truncatingIfNeeded: pixelFormat >> $0) }
    guard bytes.allSatisfy({ (32..<127).contains($0) }) else { return "\(pixelFormat)" as NSString }
    return String(decoding: bytes, as: UTF8.self) as NSString
}

/// Fills the pixels past a buffer's edges, for a format of a program's own.
public typealias CVFillExtendedPixelsCallBack = (CVPixelBuffer, UnsafeMutableRawPointer?) -> DarwinBoolean

public struct CVFillExtendedPixelsCallBackData {

    public var version: CFIndex

    public var fillCallBack: CVFillExtendedPixelsCallBack?

    public var refCon: UnsafeMutableRawPointer?

    public init() {
        self.init(version: 0, fillCallBack: nil, refCon: nil)
    }

    public init(version: CFIndex, fillCallBack: CVFillExtendedPixelsCallBack?, refCon: UnsafeMutableRawPointer?) {
        self.version = version
        self.fillCallBack = fillCallBack
        self.refCon = refCon
    }
}

/// A pixel format's code.
public struct CVPixelFormatType: RawRepresentable, Hashable, Sendable {

    public var rawValue: OSType

    public init(rawValue: OSType) {
        self.rawValue = rawValue
    }

    public var isCompressionAvailable: Bool { CVIsCompressedPixelFormatAvailable(rawValue) }
}

/// What a pixel format is.
public struct CVPixelFormatDescription: Sendable, Equatable {

    /// The formats a program adds.
    public final class Registry: Sendable {

        public static let shared = Registry()

        private let added = Mutex<[CVPixelFormatDescription]>([])

        public func register(_ formatDescription: CVPixelFormatDescription) {
            added.withLock { added in
                added.removeAll { $0.pixelFormatType == formatDescription.pixelFormatType }
                added.append(formatDescription)
            }
            CVPixelFormatDescriptionRegisterDescriptionWithPixelFormatType(formatDescription.dictionary, formatDescription.pixelFormatType.rawValue)
        }

        /// The formats added, as Apple's: not those CoreVideo knows itself.
        public var formatDescriptions: [CVPixelFormatDescription] { added.withLock { $0 } }

        public subscript(pixelFormatType: CVPixelFormatType) -> CVPixelFormatDescription? {
            added.withLock { $0.first { $0.pixelFormatType == pixelFormatType } }
        }
    }

    public struct Dimensions: Hashable, Sendable {

        public var horizontal: Int

        public var vertical: Int

        public init(horizontal: Int, vertical: Int) {
            self.horizontal = horizontal
            self.vertical = vertical
        }
    }

    public struct Components: OptionSet, Hashable, Sendable {

        public var rawValue: Int

        public init(rawValue: Int) {
            self.rawValue = rawValue
        }

        public static let rgb = Components(rawValue: 1)
        public static let yCbCr = Components(rawValue: 2)
        public static let grayscale = Components(rawValue: 4)
        public static let alpha = Components(rawValue: 8)
        public static let senselArray = Components(rawValue: 16)
    }

    /// What a buffer is to be used with. None of these is on Linux, where
    /// they're only kept.
    public struct Compatibility: OptionSet, Hashable, Sendable {

        public var rawValue: Int

        public init(rawValue: Int) {
            self.rawValue = rawValue
        }

        public static let metalTexture = Compatibility(rawValue: 1)
        public static let cgBitmapContext = Compatibility(rawValue: 2)
        public static let cgImage = Compatibility(rawValue: 4)
        public static let ioSurfaceCoreAnimation = Compatibility(rawValue: 8)
    }

    public enum ComponentRange: Hashable, Sendable {

        case video
        case full
        case wide

        var name: CFString {
            switch self {
            case .video: kCVPixelFormatComponentRange_VideoRange
            case .full: kCVPixelFormatComponentRange_FullRange
            case .wide: kCVPixelFormatComponentRange_WideRange
            }
        }

        init?(name: CFString) {
            guard let range = [Self.video, .full, .wide].first(where: { $0.name == name }) else { return nil }
            self = range
        }
    }

    /// How a plane's pixels are laid out, in blocks.
    public struct PixelLayout: Sendable, Equatable {

        public var blockSize: CVImageSize

        public var bitsPerBlock: Int

        public var bitsPerComponent: Int?

        public var blockAlignment: Dimensions

        public var subsampling: Dimensions

        public var blackBlock: Data?

        public var fillExtendedPixels: (@Sendable (inout CVMutablePixelBuffer) -> Void)?

        /// How CoreGraphics lays out the pixels, if it can.
        public var cgBitmapInfo: CGBitmapInfo?

        public init(
            blockSize: CVImageSize = .init(width: 1, height: 1), bitsPerBlock: Int, bitsPerComponent: Int? = nil,
            blockAlignment: Dimensions = .init(horizontal: 1, vertical: 1), subsampling: Dimensions = .init(horizontal: 1, vertical: 1),
            blackBlock: Data? = nil, fillExtendedPixels: (@Sendable (inout CVMutablePixelBuffer) -> Void)? = nil,
            cgBitmapInfo: CGBitmapInfo? = nil
        ) {
            self.blockSize = blockSize
            self.bitsPerBlock = bitsPerBlock
            self.bitsPerComponent = bitsPerComponent
            self.blockAlignment = blockAlignment
            self.subsampling = subsampling
            self.blackBlock = blackBlock
            self.fillExtendedPixels = fillExtendedPixels
            self.cgBitmapInfo = cgBitmapInfo
        }

        /// Whether they lay pixels out alike, however edges are filled.
        public static func == (lhs: PixelLayout, rhs: PixelLayout) -> Bool {
            lhs.blockSize == rhs.blockSize && lhs.bitsPerBlock == rhs.bitsPerBlock && lhs.bitsPerComponent == rhs.bitsPerComponent
                && lhs.blockAlignment == rhs.blockAlignment && lhs.subsampling == rhs.subsampling && lhs.blackBlock == rhs.blackBlock
                && lhs.cgBitmapInfo == rhs.cgBitmapInfo
        }

        fileprivate var items: [String: Any] {
            var items: [String: Any] = [
                kCVPixelFormatBitsPerBlock as String: bitsPerBlock as NSNumber,
                kCVPixelFormatBlockWidth as String: blockSize.width as NSNumber,
                kCVPixelFormatBlockHeight as String: blockSize.height as NSNumber,
                kCVPixelFormatBlockHorizontalAlignment as String: blockAlignment.horizontal as NSNumber,
                kCVPixelFormatBlockVerticalAlignment as String: blockAlignment.vertical as NSNumber,
                kCVPixelFormatHorizontalSubsampling as String: subsampling.horizontal as NSNumber,
                kCVPixelFormatVerticalSubsampling as String: subsampling.vertical as NSNumber,
            ]
            if let bitsPerComponent { items[kCVPixelFormatBitsPerComponent as String] = bitsPerComponent as NSNumber }
            if let blackBlock { items[kCVPixelFormatBlackBlock as String] = blackBlock as NSData }
            if let cgBitmapInfo { items[kCVPixelFormatCGBitmapInfo as String] = NSNumber(value: cgBitmapInfo.rawValue) }
            return items
        }
    }

    public enum PlaneConfiguration: Sendable, Equatable {
        case nonPlanar(PixelLayout)
        case planar([PixelLayout])
    }

    public var pixelFormatType: CVPixelFormatType

    public var name: String

    public var components: Components

    public var componentRange: ComponentRange?

    public var planeConfiguration: PlaneConfiguration

    public init(
        pixelFormatType: CVPixelFormatType, name: String, components: Components, componentRange: ComponentRange? = nil,
        planeConfiguration: PlaneConfiguration
    ) {
        self.pixelFormatType = pixelFormatType
        self.name = name
        self.components = components
        self.componentRange = componentRange
        self.planeConfiguration = planeConfiguration
    }

    private var dictionary: CFDictionary {
        var items: [String: Any] = [
            kCVPixelFormatConstant as String: NSNumber(value: pixelFormatType.rawValue), kCVPixelFormatName as String: name as NSString,
            kCVPixelFormatContainsRGB as String: components.contains(.rgb) as NSNumber,
            kCVPixelFormatContainsYCbCr as String: components.contains(.yCbCr) as NSNumber,
            kCVPixelFormatContainsGrayscale as String: components.contains(.grayscale) as NSNumber,
            kCVPixelFormatContainsAlpha as String: components.contains(.alpha) as NSNumber,
            kCVPixelFormatContainsSenselArray as String: components.contains(.senselArray) as NSNumber,
        ]
        if let componentRange { items[kCVPixelFormatComponentRange as String] = componentRange.name }
        switch planeConfiguration {
        case .nonPlanar(let layout): items.merge(layout.items) { $1 }
        case .planar(let planes):
            items[kCVPixelFormatPlanes as String] = planes.map { NSDictionary(dictionary: $0.items) } as NSArray
            if let bits = planes.first?.bitsPerComponent { items[kCVPixelFormatBitsPerComponent as String] = bits as NSNumber }
        }
        return NSDictionary(dictionary: items)
    }
}
