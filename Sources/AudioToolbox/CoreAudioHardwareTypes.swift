// What AudioToolbox's functions take of CoreAudio's hardware layer, as it's
// there.

import CoreAudioTypes
import Foundation

/// A device, stream or other object of the audio hardware.
public typealias AudioObjectID = UInt32

public typealias AudioObjectPropertyScope = UInt32

public typealias AudioObjectPropertyElement = UInt32

public typealias AudioDeviceID = AudioObjectID

public let kAudioObjectUnknown: AudioObjectID = 0

public let kAudioObjectSystemObject: AudioObjectID = 1

public let kAudioObjectPropertyScopeGlobal: AudioObjectPropertyScope = 0x676C_6F62

public let kAudioObjectPropertyElementMain: AudioObjectPropertyElement = 0

/// The errors of the hardware layer's functions.
/// 'nope'
public let kAudioHardwareIllegalOperationError: OSStatus = 0x6E6F_7065
/// '!siz'
public let kAudioHardwareBadPropertySizeError: OSStatus = 0x2173_697A
/// 'stop'
public let kAudioHardwareNotRunningError: OSStatus = 0x7374_6F70
public let kAudioHardwareUnknownPropertyError: OSStatus = 0x7768_6F3F

public let kAudioHardwareBadObjectError: OSStatus = 0x216F_626A

/// A property of a hardware object.
public struct AudioObjectPropertyAddress: Sendable {

    public var mSelector: AudioObjectPropertySelector

    public var mScope: AudioObjectPropertyScope

    public var mElement: AudioObjectPropertyElement

    public init() {
        self.init(mSelector: 0, mScope: 0, mElement: 0)
    }

    public init(mSelector: AudioObjectPropertySelector, mScope: AudioObjectPropertyScope, mElement: AudioObjectPropertyElement) {
        self.mSelector = mSelector
        self.mScope = mScope
        self.mElement = mElement
    }
}

public typealias AudioObjectPropertyListenerProc = @Sendable (
    _ inObjectID: AudioObjectID,
    _ inNumberAddresses: UInt32,
    _ inAddresses: UnsafePointer<AudioObjectPropertyAddress>,
    _ inClientData: UnsafeMutableRawPointer?
) -> OSStatus
