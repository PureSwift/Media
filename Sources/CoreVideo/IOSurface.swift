import Foundation
import Synchronization

// IOSurface's types, for the functions that take and give them. Apple's are
// shared between processes and with the GPU; these are memory of this
// process's, which what takes a surface reads and writes in place.

public typealias IOSurfaceRef = IOSurface

public typealias IOSurfaceID = UInt32

public struct IOSurfaceLockOptions: OptionSet, Hashable, Sendable {

    public var rawValue: UInt32

    public init(rawValue: UInt32) {
        self.rawValue = rawValue
    }

    /// The pixels are only read: the surface's seed stays as it is.
    public static let readOnly = IOSurfaceLockOptions(rawValue: 1)

    /// A surface isn't to be copied from a GPU for this. None ever is.
    public static let avoidSync = IOSurfaceLockOptions(rawValue: 2)
}

/// Pixels, with what they're like, that pixel buffers and textures can be
/// over without a copy.
public final class IOSurface: NSObject, @unchecked Sendable {

    struct Plane {
        var base: UnsafeMutableRawPointer
        var width: Int
        var height: Int
        var bytesPerElement: Int
        var bytesPerRow: Int
    }

    let base: UnsafeMutableRawPointer

    public let allocationSize: Int

    public let pixelFormat: OSType

    public let width: Int

    public let height: Int

    public let bytesPerRow: Int

    public let bytesPerElement: Int

    /// Empty for a surface that isn't planar.
    let planes: [Plane]

    /// What keeps the memory.
    private let owner: AnyObject

    public let surfaceID: IOSurfaceID

    private struct State {
        var seed: UInt32 = 0
        var locks: [Bool] = []
        var uses: Int32 = 0
    }

    private let state = Mutex(State())
    private let valuesLock = NSLock()
    private var values: [String: AnyObject] = [:]

    private struct Registered: Sendable {
        weak var surface: IOSurface?
    }

    private static let registry = Mutex<(last: IOSurfaceID, surfaces: [IOSurfaceID: Registered])>((0, [:]))

    init(
        base: UnsafeMutableRawPointer, allocationSize: Int, pixelFormat: OSType, width: Int, height: Int, bytesPerRow: Int, bytesPerElement: Int,
        planes: [Plane], owner: AnyObject
    ) {
        self.base = base
        self.allocationSize = allocationSize
        self.pixelFormat = pixelFormat
        self.width = width
        self.height = height
        self.bytesPerRow = bytesPerRow
        self.bytesPerElement = bytesPerElement
        self.planes = planes
        self.owner = owner
        surfaceID = Self.registry.withLock {
            $0.last &+= 1
            return $0.last
        }
        super.init()
        let registered = Registered(surface: self), id = surfaceID
        Self.registry.withLock { $0.surfaces[id] = registered }
    }

    /// A surface of its own memory, all 0, by the `kIOSurface…` properties;
    /// nil without a size, or for rows or planes that don't fit.
    static func make(_ properties: CFDictionary) -> IOSurface? {
        func number(_ key: CFString, in items: NSDictionary) -> Int? { integer(items, key) }
        let limit = 1 << 40
        func aligned(_ value: Int, _ multiple: Int) -> Int { (value + multiple - 1) / multiple * multiple }
        let width = number(kIOSurfaceWidth, in: properties) ?? 0, height = number(kIOSurfaceHeight, in: properties) ?? 0
        let bytesPerElement = number(kIOSurfaceBytesPerElement, in: properties) ?? 1
        let asked = number(kIOSurfaceAllocSize, in: properties)
        let pixelFormat = OSType(truncatingIfNeeded: number(kIOSurfacePixelFormat, in: properties) ?? 0)
        guard (0...1 << 24).contains(width), (0...1 << 24).contains(height), (1...1 << 10).contains(bytesPerElement), (0...limit).contains(asked ?? 0)
        else { return nil }

        var planes: [(offset: Int, plane: Plane)] = []
        var bytesPerRow = number(kIOSurfaceBytesPerRow, in: properties) ?? aligned(width * bytesPerElement, 128)
        var needed = 0
        if let described = properties[kIOSurfacePlaneInfo] as? NSArray, described.count > 0 {
            for case let items as NSDictionary in described.compactMap({ CVAttachmentRawValue.object($0) }) {
                let width = number(kIOSurfacePlaneWidth, in: items) ?? 0, height = number(kIOSurfacePlaneHeight, in: items) ?? 0
                let element = number(kIOSurfacePlaneBytesPerElement, in: items) ?? 1
                guard (1...1 << 24).contains(width), (1...1 << 24).contains(height), (1...1 << 10).contains(element) else { return nil }
                let row = number(kIOSurfacePlaneBytesPerRow, in: items) ?? aligned(width * element, 128)
                let offset = number(kIOSurfacePlaneOffset, in: items) ?? aligned(needed, 128)
                guard row >= width * element, row <= limit >> 24, (0...limit).contains(offset) else { return nil }
                // A base is put to it once there's memory.
                planes.append((offset, Plane(base: UnsafeMutableRawPointer(bitPattern: 1)!, width: width, height: height, bytesPerElement: element, bytesPerRow: row)))
                needed = max(needed, offset + row * height)
            }
            guard planes.count == described.count else { return nil }
            bytesPerRow = planes[0].plane.bytesPerRow
        } else if width > 0, height > 0 {
            guard bytesPerRow >= width * bytesPerElement, bytesPerRow <= limit >> 24 else { return nil }
            needed = bytesPerRow * height
        } else if asked == nil {
            return nil
        }
        if let asked, asked < needed || asked == 0 { return nil }
        let size = asked ?? aligned(needed, 4096)
        guard size > 0, size <= limit, let memory = PixelMemory(byteCount: size) else { return nil }
        return IOSurface(
            base: memory.base, allocationSize: size, pixelFormat: pixelFormat, width: width, height: height, bytesPerRow: bytesPerRow,
            bytesPerElement: bytesPerElement,
            planes: planes.map { offset, plane in
                var plane = plane
                plane.base = memory.base + offset
                return plane
            }, owner: memory)
    }

    public convenience init?(properties: [IOSurfacePropertyKey: any Sendable]) {
        let items = NSMutableDictionary()
        for (key, value) in properties { items[key.rawValue as NSString] = value }
        guard let made = IOSurface.make(items) else { return nil }
        self.init(
            base: made.base, allocationSize: made.allocationSize, pixelFormat: made.pixelFormat, width: made.width, height: made.height,
            bytesPerRow: made.bytesPerRow, bytesPerElement: made.bytesPerElement, planes: made.planes, owner: made.owner)
    }

    deinit {
        let id = surfaceID
        _ = Self.registry.withLock { $0.surfaces.removeValue(forKey: id) }
    }

    static func lookup(_ id: IOSurfaceID) -> IOSurface? {
        nonisolated(unsafe) var found: IOSurface?
        registry.withLock { found = $0.surfaces[id]?.surface }
        return found
    }

    // MARK: Pixels

    public var baseAddress: UnsafeMutableRawPointer { base }

    public var elementWidth: Int { 1 }

    public var elementHeight: Int { 1 }

    public var planeCount: Int { planes.count }

    /// How many times it's been written: locked, other than to read.
    public var seed: UInt32 { state.withLock { $0.seed } }

    @discardableResult
    public func lock(options: IOSurfaceLockOptions = [], seed: UnsafeMutablePointer<UInt32>?) -> Int32 {
        let now = state.withLock {
            $0.locks.append(options.contains(.readOnly))
            if !options.contains(.readOnly) { $0.seed &+= 1 }
            return $0.seed
        }
        seed?.pointee = now
        return 0
    }

    /// `kIOReturnBadArgument` for a surface that isn't locked.
    @discardableResult
    public func unlock(options: IOSurfaceLockOptions = [], seed: UnsafeMutablePointer<UInt32>?) -> Int32 {
        let now = state.withLock { state -> UInt32? in
            guard let last = state.locks.lastIndex(of: options.contains(.readOnly)) ?? state.locks.indices.last else { return nil }
            state.locks.remove(at: last)
            return state.seed
        }
        guard let now else { return Int32(bitPattern: 0xE000_02C2) }
        seed?.pointee = now
        return 0
    }

    /// A plane, or the whole surface as the first of one that isn't planar.
    private func plane(_ index: Int) -> Plane? {
        if planes.indices.contains(index) { return planes[index] }
        guard planes.isEmpty, index == 0 else { return nil }
        return Plane(base: base, width: width, height: height, bytesPerElement: bytesPerElement, bytesPerRow: bytesPerRow)
    }

    public func widthOfPlane(at planeIndex: Int) -> Int { plane(planeIndex)?.width ?? 0 }

    public func heightOfPlane(at planeIndex: Int) -> Int { plane(planeIndex)?.height ?? 0 }

    public func bytesPerRowOfPlane(at planeIndex: Int) -> Int { plane(planeIndex)?.bytesPerRow ?? 0 }

    public func bytesPerElementOfPlane(at planeIndex: Int) -> Int { plane(planeIndex)?.bytesPerElement ?? 0 }

    /// The surface's start, for a plane it hasn't.
    public func baseAddressOfPlane(at planeIndex: Int) -> UnsafeMutableRawPointer { plane(planeIndex)?.base ?? base }

    // MARK: Use

    /// Counts what uses the surface, so that a pool doesn't give it out
    /// again.
    public func incrementUseCount() { state.withLock { $0.uses += 1 } }

    public func decrementUseCount() { state.withLock { $0.uses = max(0, $0.uses - 1) } }

    public var localUseCount: Int32 { state.withLock { $0.uses } }

    public var isInUse: Bool { localUseCount > 0 }

    // MARK: Values

    public func setAttachment(_ anObject: Any, forKey key: String) {
        guard let object = CVAttachmentRawValue.object(anObject) else { return }
        valuesLock.withLock { values[key] = object }
    }

    public func attachment(forKey key: String) -> Any? { valuesLock.withLock { values[key] } }

    public func removeAttachment(forKey key: String) { _ = valuesLock.withLock { values.removeValue(forKey: key) } }

    public func setAllAttachments(_ dict: [String: Any]) {
        valuesLock.withLock { values = dict.compactMapValues { CVAttachmentRawValue.object($0) } }
    }

    public func allAttachments() -> [String: Any]? { valuesLock.withLock { values.isEmpty ? nil : values } }

    public func removeAllAttachments() { valuesLock.withLock { values.removeAll() } }
}

/// A property a surface is made with.
public struct IOSurfacePropertyKey: RawRepresentable, Hashable, Sendable {

    public var rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    public static let width = IOSurfacePropertyKey(rawValue: "IOSurfaceWidth")
    public static let height = IOSurfacePropertyKey(rawValue: "IOSurfaceHeight")
    public static let bytesPerElement = IOSurfacePropertyKey(rawValue: "IOSurfaceBytesPerElement")
    public static let bytesPerRow = IOSurfacePropertyKey(rawValue: "IOSurfaceBytesPerRow")
    public static let allocSize = IOSurfacePropertyKey(rawValue: "IOSurfaceAllocSize")
    public static let pixelFormat = IOSurfacePropertyKey(rawValue: "IOSurfacePixelFormat")
    public static let planeInfo = IOSurfacePropertyKey(rawValue: "IOSurfacePlaneInfo")
    public static let planeWidth = IOSurfacePropertyKey(rawValue: "IOSurfacePlaneWidth")
    public static let planeHeight = IOSurfacePropertyKey(rawValue: "IOSurfacePlaneHeight")
    public static let planeBytesPerElement = IOSurfacePropertyKey(rawValue: "IOSurfacePlaneBytesPerElement")
    public static let planeBytesPerRow = IOSurfacePropertyKey(rawValue: "IOSurfacePlaneBytesPerRow")
    public static let planeOffset = IOSurfacePropertyKey(rawValue: "IOSurfacePlaneOffset")
}

public nonisolated(unsafe) let kIOSurfaceWidth: CFString = "IOSurfaceWidth"
public nonisolated(unsafe) let kIOSurfaceHeight: CFString = "IOSurfaceHeight"
public nonisolated(unsafe) let kIOSurfaceBytesPerElement: CFString = "IOSurfaceBytesPerElement"
public nonisolated(unsafe) let kIOSurfaceBytesPerRow: CFString = "IOSurfaceBytesPerRow"
public nonisolated(unsafe) let kIOSurfaceAllocSize: CFString = "IOSurfaceAllocSize"
public nonisolated(unsafe) let kIOSurfacePixelFormat: CFString = "IOSurfacePixelFormat"
public nonisolated(unsafe) let kIOSurfacePlaneInfo: CFString = "IOSurfacePlaneInfo"
public nonisolated(unsafe) let kIOSurfacePlaneWidth: CFString = "IOSurfacePlaneWidth"
public nonisolated(unsafe) let kIOSurfacePlaneHeight: CFString = "IOSurfacePlaneHeight"
public nonisolated(unsafe) let kIOSurfacePlaneBytesPerElement: CFString = "IOSurfacePlaneBytesPerElement"
public nonisolated(unsafe) let kIOSurfacePlaneBytesPerRow: CFString = "IOSurfacePlaneBytesPerRow"
public nonisolated(unsafe) let kIOSurfacePlaneOffset: CFString = "IOSurfacePlaneOffset"

// MARK: - Functions

/// A surface of memory of its own, all 0: nil without a size.
@discardableResult
public func IOSurfaceCreate(_ properties: CFDictionary) -> IOSurfaceRef? { IOSurface.make(properties) }

/// The surface of this process's with an ID.
@discardableResult
public func IOSurfaceLookup(_ csid: IOSurfaceID) -> IOSurfaceRef? { IOSurface.lookup(csid) }

@discardableResult
public func IOSurfaceGetID(_ buffer: IOSurfaceRef) -> IOSurfaceID { buffer.surfaceID }

@discardableResult
public func IOSurfaceGetTypeID() -> CFTypeID { CFTypeID(bitPattern: ObjectIdentifier(IOSurface.self).hashValue) }

@discardableResult
public func IOSurfaceLock(_ buffer: IOSurfaceRef, _ options: IOSurfaceLockOptions, _ seed: UnsafeMutablePointer<UInt32>?) -> Int32 {
    buffer.lock(options: options, seed: seed)
}

@discardableResult
public func IOSurfaceUnlock(_ buffer: IOSurfaceRef, _ options: IOSurfaceLockOptions, _ seed: UnsafeMutablePointer<UInt32>?) -> Int32 {
    buffer.unlock(options: options, seed: seed)
}

@discardableResult
public func IOSurfaceGetAllocSize(_ buffer: IOSurfaceRef) -> Int { buffer.allocationSize }

@discardableResult
public func IOSurfaceGetWidth(_ buffer: IOSurfaceRef) -> Int { buffer.width }

@discardableResult
public func IOSurfaceGetHeight(_ buffer: IOSurfaceRef) -> Int { buffer.height }

@discardableResult
public func IOSurfaceGetBytesPerElement(_ buffer: IOSurfaceRef) -> Int { buffer.bytesPerElement }

@discardableResult
public func IOSurfaceGetBytesPerRow(_ buffer: IOSurfaceRef) -> Int { buffer.bytesPerRow }

@discardableResult
public func IOSurfaceGetBaseAddress(_ buffer: IOSurfaceRef) -> UnsafeMutableRawPointer { buffer.baseAddress }

@discardableResult
public func IOSurfaceGetElementWidth(_ buffer: IOSurfaceRef) -> Int { buffer.elementWidth }

@discardableResult
public func IOSurfaceGetElementHeight(_ buffer: IOSurfaceRef) -> Int { buffer.elementHeight }

@discardableResult
public func IOSurfaceGetPixelFormat(_ buffer: IOSurfaceRef) -> OSType { buffer.pixelFormat }

@discardableResult
public func IOSurfaceGetSeed(_ buffer: IOSurfaceRef) -> UInt32 { buffer.seed }

/// The planes of a planar surface; 0 for one that isn't.
@discardableResult
public func IOSurfaceGetPlaneCount(_ buffer: IOSurfaceRef) -> Int { buffer.planeCount }

@discardableResult
public func IOSurfaceGetWidthOfPlane(_ buffer: IOSurfaceRef, _ planeIndex: Int) -> Int { buffer.widthOfPlane(at: planeIndex) }

@discardableResult
public func IOSurfaceGetHeightOfPlane(_ buffer: IOSurfaceRef, _ planeIndex: Int) -> Int { buffer.heightOfPlane(at: planeIndex) }

@discardableResult
public func IOSurfaceGetBytesPerElementOfPlane(_ buffer: IOSurfaceRef, _ planeIndex: Int) -> Int { buffer.bytesPerElementOfPlane(at: planeIndex) }

@discardableResult
public func IOSurfaceGetBytesPerRowOfPlane(_ buffer: IOSurfaceRef, _ planeIndex: Int) -> Int { buffer.bytesPerRowOfPlane(at: planeIndex) }

@discardableResult
public func IOSurfaceGetBaseAddressOfPlane(_ buffer: IOSurfaceRef, _ planeIndex: Int) -> UnsafeMutableRawPointer {
    buffer.baseAddressOfPlane(at: planeIndex)
}

public func IOSurfaceSetValue(_ buffer: IOSurfaceRef, _ key: CFString, _ value: CFTypeRef) { buffer.setAttachment(value, forKey: key as String) }

@discardableResult
public func IOSurfaceCopyValue(_ buffer: IOSurfaceRef, _ key: CFString) -> CFTypeRef? { buffer.attachment(forKey: key as String) as AnyObject? }

public func IOSurfaceRemoveValue(_ buffer: IOSurfaceRef, _ key: CFString) { buffer.removeAttachment(forKey: key as String) }

public func IOSurfaceIncrementUseCount(_ buffer: IOSurfaceRef) { buffer.incrementUseCount() }

public func IOSurfaceDecrementUseCount(_ buffer: IOSurfaceRef) { buffer.decrementUseCount() }

@discardableResult
public func IOSurfaceGetUseCount(_ buffer: IOSurfaceRef) -> Int32 { buffer.localUseCount }

@discardableResult
public func IOSurfaceIsInUse(_ buffer: IOSurfaceRef) -> Bool { buffer.isInUse }
