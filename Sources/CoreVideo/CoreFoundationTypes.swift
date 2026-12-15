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

/// Where memory comes from. There is one, the system's: `nil`, as Apple's
/// `kCFAllocatorDefault` is. `kCFAllocatorNull` is the other this package
/// knows: memory that is not to be freed.
public final class CFAllocator: Sendable {

    fileprivate init() {}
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
