// Apple's media frameworks take and give CoreFoundation's types, and on
// Apple's platforms `import CoreVideo` brings them in. Linux's Foundation
// has no CoreFoundation types that Swift's dictionaries and strings convert
// to, so here they are Foundation's own classes: a `CFDictionary` is an
// `NSDictionary`, and `[key: value] as CFDictionary` works as it does on
// Apple's platforms. Sources that import Linux's CoreFoundation module as
// well will find two of each.

@_exported import Foundation

public typealias CFDictionary = NSDictionary

public typealias CFMutableDictionary = NSMutableDictionary

public typealias CFArray = NSArray

public typealias CFString = NSString

public typealias CFNumber = NSNumber

public typealias CFData = NSData

/// A file's or resource's address: `url as CFURL` works as on Apple's
/// platforms.
public typealias CFURL = NSURL

public typealias CFBoolean = NSNumber

/// Any CoreFoundation object: any class's instance here.
public typealias CFTypeRef = AnyObject

/// A value a property list holds: a string, a number, data, a date, an
/// array or a dictionary of them.
public typealias CFPropertyList = AnyObject

public typealias CFIndex = Int

public typealias CFTypeID = UInt

public typealias CFOptionFlags = UInt

/// A length of time in seconds.
public typealias CFTimeInterval = Double

/// A date as seconds from the start of 2001.
public typealias CFAbsoluteTime = CFTimeInterval

/// How two values are ordered.
public enum CFComparisonResult: CFIndex, Sendable {
    case compareLessThan = -1
    case compareEqualTo = 0
    case compareGreaterThan = 1
}

/// A timer of a run loop's: Foundation's `Timer` here.
public typealias CFRunLoopTimer = Timer

/// A thread's loop of events, where callbacks can be sent: Foundation's
/// `RunLoop` here.
public typealias CFRunLoop = RunLoop

/// Which of a run loop's sources it runs.
public struct CFRunLoopMode: RawRepresentable, Hashable, @unchecked Sendable {

    public var rawValue: CFString

    public init(rawValue: CFString) {
        self.rawValue = rawValue
    }

    public init(_ rawValue: CFString) {
        self.init(rawValue: rawValue)
    }

    public static let defaultMode: CFRunLoopMode! = CFRunLoopMode(RunLoop.Mode.default.rawValue as NSString)

    /// The modes a loop marks as common: the default, and others an app adds.
    public static let commonModes: CFRunLoopMode! = CFRunLoopMode(RunLoop.Mode.common.rawValue as NSString)

    /// The mode as Foundation's run loops name it.
    public var runLoopMode: RunLoop.Mode {
        RunLoop.Mode(rawValue as String)
    }
}

/// The current thread's run loop.
@discardableResult
public func CFRunLoopGetCurrent() -> CFRunLoop! {
    RunLoop.current
}

/// The main thread's run loop.
@discardableResult
public func CFRunLoopGetMain() -> CFRunLoop! {
    RunLoop.main
}

/// A part of a sequence: where it starts and how long it is.
public struct CFRange: Hashable, Sendable {

    public var location: CFIndex

    public var length: CFIndex

    public init() {
        self.init(location: 0, length: 0)
    }

    public init(location: CFIndex, length: CFIndex) {
        self.location = location
        self.length = length
    }
}

@discardableResult
public func CFRangeMake(_ location: CFIndex, _ length: CFIndex) -> CFRange {
    CFRange(location: location, length: length)
}

/// Where memory comes from. `nil`, as Apple's `kCFAllocatorDefault` is, is
/// the system's. `kCFAllocatorNull` is for memory that is not to be freed,
/// and a `CMMemoryPool` has one that uses memory again.
public final class CFAllocator: Sendable {

    private let take: (@Sendable (Int) -> UnsafeMutableRawPointer?)?

    private let give: (@Sendable (UnsafeMutableRawPointer) -> Void)?

    fileprivate init() {
        (take, give) = (nil, nil)
    }

    /// An allocator of its own functions.
    package init(
        allocate: @escaping @Sendable (Int) -> UnsafeMutableRawPointer?, deallocate: @escaping @Sendable (UnsafeMutableRawPointer) -> Void
    ) {
        (take, give) = (allocate, deallocate)
    }

    package func allocate(_ size: Int) -> UnsafeMutableRawPointer? { take?(size) }

    package func deallocate(_ memory: UnsafeMutableRawPointer) { give?(memory) }
}

/// New memory, which the allocator is to free; nil for no bytes.
public func CFAllocatorAllocate(_ allocator: CFAllocator?, _ size: CFIndex, _ hint: CFOptionFlags) -> UnsafeMutableRawPointer? {
    guard size > 0 else { return nil }
    return if let allocator { allocator.allocate(size) } else { malloc(size) }
}

public func CFAllocatorDeallocate(_ allocator: CFAllocator?, _ ptr: UnsafeMutableRawPointer?) {
    guard let ptr else { return }
    if let allocator { allocator.deallocate(ptr) } else { free(ptr) }
}

/// The system's allocator.
public let kCFAllocatorDefault: CFAllocator? = nil

/// The system's allocator.
public let kCFAllocatorSystemDefault: CFAllocator? = nil

/// Memory that someone else frees: given to a buffer with it, the buffer
/// never frees it.
public let kCFAllocatorNull: CFAllocator = CFAllocator()

public let kCFBooleanTrue: CFBoolean = true as NSNumber

public let kCFBooleanFalse: CFBoolean = false as NSNumber

/// How a string's characters are encoded.
public typealias CFStringEncoding = UInt32

/// The encodings every system has.
public enum CFStringBuiltInEncodings: CFStringEncoding, Sendable {

    case macRoman = 0

    case windowsLatin1 = 0x0500

    case isoLatin1 = 0x0201

    case nextStepLatin = 0x0B01

    case ASCII = 0x0600

    case UTF8 = 0x0800_0100

    case nonLossyASCII = 0x0BFF

    case UTF16 = 0x0100

    case UTF16BE = 0x1000_0100

    case UTF16LE = 0x1400_0100

    case UTF32 = 0x0C00_0100

    case UTF32BE = 0x1800_0100

    case UTF32LE = 0x1C00_0100

    /// The same as UTF-16's.
    public static var unicode: CFStringBuiltInEncodings { .UTF16 }
}

// MARK: - MacTypes

/// A four-character code, its first character in its highest byte.
public typealias FourCharCode = UInt32

public typealias OSType = FourCharCode

/// A result: 0 for success, else a negative code for what went wrong.
public typealias OSStatus = Int32

public let noErr: OSStatus = 0

/// A C boolean of Apple's, a byte, as Swift sees it.
public struct DarwinBoolean: ExpressibleByBooleanLiteral, Hashable, Sendable, CustomStringConvertible {

    private var value: UInt8

    public init(_ value: Bool) {
        self.value = value ? 1 : 0
    }

    public init(booleanLiteral value: Bool) {
        self.init(value)
    }

    public var boolValue: Bool { value != 0 }

    public var description: String { boolValue.description }

    public static func == (lhs: DarwinBoolean, rhs: DarwinBoolean) -> Bool {
        lhs.boolValue == rhs.boolValue
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(boolValue)
    }
}
