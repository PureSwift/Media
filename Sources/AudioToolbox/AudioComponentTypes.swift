// The types of Apple's AudioComponent.h, laid out as they are there.

import CoreAudioTypes
import Foundation

public struct AudioComponentFlags: OptionSet, Hashable, Sendable {

    public var rawValue: UInt32

    public init(rawValue: UInt32) {
        self.rawValue = rawValue
    }

    public static var unsearchable: AudioComponentFlags { AudioComponentFlags(rawValue: 1) }
    public static var sandboxSafe: AudioComponentFlags { AudioComponentFlags(rawValue: 2) }
    public static var isV3AudioUnit: AudioComponentFlags { AudioComponentFlags(rawValue: 4) }
    public static var requiresAsyncInstantiation: AudioComponentFlags { AudioComponentFlags(rawValue: 8) }
    public static var canLoadInProcess: AudioComponentFlags { AudioComponentFlags(rawValue: 16) }
}

public struct AudioComponentInstantiationOptions: OptionSet, Hashable, Sendable {

    public var rawValue: UInt32

    public init(rawValue: UInt32) {
        self.rawValue = rawValue
    }

    public static var loadOutOfProcess: AudioComponentInstantiationOptions { AudioComponentInstantiationOptions(rawValue: 1) }
    public static var loadInProcess: AudioComponentInstantiationOptions { AudioComponentInstantiationOptions(rawValue: 2) }
}

public typealias AudioComponentMethod = OpaquePointer

public struct AudioComponentPlugInInterface: @unchecked Sendable {

    public var Open: @Sendable (UnsafeMutableRawPointer, AudioComponentInstance) -> OSStatus

    public var Close: @Sendable (UnsafeMutableRawPointer) -> OSStatus

    public var Lookup: @Sendable (Int16) -> AudioComponentMethod?

    // A C factory returns a table of thin functions followed by private
    // storage. Its methods must receive that table, not the Swift adapter.
    @_spi(CAudioComponent) public var methodContext: UnsafeMutableRawPointer?

    public var reserved: UnsafeMutableRawPointer?

    public init(
        Open: @escaping @Sendable (UnsafeMutableRawPointer, AudioComponentInstance) -> OSStatus,
        Close: @escaping @Sendable (UnsafeMutableRawPointer) -> OSStatus,
        Lookup: @escaping @Sendable (Int16) -> AudioComponentMethod?,
        reserved: UnsafeMutableRawPointer?
    ) {
        self.Open = Open
        self.Close = Close
        self.Lookup = Lookup
        self.reserved = reserved
    }
}

public enum AudioComponentValidationResult: UInt32, Sendable {
    case unknown = 0
    case passed = 1
    case failed = 2
    case timedOut = 3
    case unauthorizedError_Open = 4
    case unauthorizedError_Init = 5
}
