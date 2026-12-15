import Foundation

// What of Metal's CoreVideo and VideoToolbox use. Linux has no Metal, and so
// no device: these are what a package that has one, over Vulkan say, conforms
// its own to, for CoreVideo's caches to make textures and buffers with.

/// Where a resource's memory is.
public enum MTLStorageMode: UInt, Sendable {
    case shared
    case managed
    case `private`
    case memoryless
}

public struct MTLResourceOptions: OptionSet, Hashable, Sendable {

    public var rawValue: UInt

    public init(rawValue: UInt) {
        self.rawValue = rawValue
    }

    public static let cpuCacheModeWriteCombined = MTLResourceOptions(rawValue: 1)
    public static let storageModeManaged = MTLResourceOptions(rawValue: 1 << 4)
    public static let storageModePrivate = MTLResourceOptions(rawValue: 2 << 4)
    public static let storageModeMemoryless = MTLResourceOptions(rawValue: 3 << 4)
    public static let hazardTrackingModeUntracked = MTLResourceOptions(rawValue: 1 << 8)
    public static let hazardTrackingModeTracked = MTLResourceOptions(rawValue: 2 << 8)
    public static let storageModeShared: MTLResourceOptions = []
}

/// What a texture's for.
public struct MTLTextureUsage: OptionSet, Hashable, Sendable {

    public var rawValue: UInt

    public init(rawValue: UInt) {
        self.rawValue = rawValue
    }

    public static let unknown: MTLTextureUsage = []
    public static let shaderRead = MTLTextureUsage(rawValue: 1)
    public static let shaderWrite = MTLTextureUsage(rawValue: 2)
    public static let renderTarget = MTLTextureUsage(rawValue: 4)
    public static let pixelFormatView = MTLTextureUsage(rawValue: 16)
    public static let shaderAtomic = MTLTextureUsage(rawValue: 32)
}

/// What a texture is to be.
public class MTLTextureDescriptor: NSObject {

    public var pixelFormat: MTLPixelFormat = .rgba8Unorm
    public var width = 1
    public var height = 1
    public var depth = 1
    public var mipmapLevelCount = 1
    public var sampleCount = 1
    public var arrayLength = 1
    public var storageMode: MTLStorageMode = .shared
    public var usage: MTLTextureUsage = .shaderRead

    public override init() {}

    public class func texture2DDescriptor(pixelFormat: MTLPixelFormat, width: Int, height: Int, mipmapped: Bool) -> MTLTextureDescriptor {
        let descriptor = MTLTextureDescriptor()
        descriptor.pixelFormat = pixelFormat
        descriptor.width = width
        descriptor.height = height
        if mipmapped { descriptor.mipmapLevelCount = Int.bitWidth - max(width, height, 1).leadingZeroBitCount }
        return descriptor
    }
}

/// A GPU's memory.
public protocol MTLResource: AnyObject {

    var label: String? { get set }

    var device: any MTLDevice { get }

    var storageMode: MTLStorageMode { get }
}

public protocol MTLBuffer: MTLResource {

    /// Its bytes.
    var length: Int { get }

    func contents() -> UnsafeMutableRawPointer
}

public protocol MTLTexture: MTLResource {

    /// The surface it's over, if it's over one.
    var iosurface: IOSurfaceRef? { get }

    var iosurfacePlane: Int { get }

    var pixelFormat: MTLPixelFormat { get }

    var width: Int { get }

    var height: Int { get }

    var usage: MTLTextureUsage { get }
}

/// A GPU.
public protocol MTLDevice: AnyObject {

    var name: String { get }

    /// A buffer over memory, which is kept until `deallocator` is called.
    func makeBuffer(
        bytesNoCopy pointer: UnsafeMutableRawPointer, length: Int, options: MTLResourceOptions,
        deallocator: (@Sendable (UnsafeMutableRawPointer, Int) -> Void)?
    ) -> (any MTLBuffer)?

    /// A texture over a plane of a surface, whose pixels it shows as they
    /// are when it's drawn.
    func makeTexture(descriptor: MTLTextureDescriptor, iosurface: IOSurfaceRef, plane: Int) -> (any MTLTexture)?
}

/// Work for a GPU.
public protocol MTLCommandBuffer: AnyObject {

    var device: any MTLDevice { get }

    var label: String? { get set }

    var error: (any Error)? { get }

    func commit()

    func waitUntilCompleted()
}
