// The types of Apple's AudioCodec.h, laid out as they are there.

import CoreAudioTypes
import Foundation

public typealias AudioCodec = AudioComponentInstance

public struct AudioCodecMagicCookieInfo: @unchecked Sendable {

    public var mMagicCookieSize: UInt32

    public var mMagicCookie: UnsafeRawPointer?

    public init() {
        mMagicCookieSize = 0
        mMagicCookie = nil
    }

    public init(
        mMagicCookieSize: UInt32,
        mMagicCookie: UnsafeRawPointer?
    ) {
        self.mMagicCookieSize = mMagicCookieSize
        self.mMagicCookie = mMagicCookie
    }
}

public struct AudioCodecPrimeInfo: @unchecked Sendable {

    public var leadingFrames: UInt32

    public var trailingFrames: UInt32

    public init() {
        leadingFrames = 0
        trailingFrames = 0
    }

    public init(
        leadingFrames: UInt32,
        trailingFrames: UInt32
    ) {
        self.leadingFrames = leadingFrames
        self.trailingFrames = trailingFrames
    }
}

public struct AudioSettingsFlags: OptionSet, Hashable, Sendable {

    public var rawValue: UInt32

    public init(rawValue: UInt32) {
        self.rawValue = rawValue
    }

    public static var expertParameter: AudioSettingsFlags { AudioSettingsFlags(rawValue: 1) }
    public static var invisibleParameter: AudioSettingsFlags { AudioSettingsFlags(rawValue: 2) }
    public static var metaParameter: AudioSettingsFlags { AudioSettingsFlags(rawValue: 4) }
    public static var userInterfaceParameter: AudioSettingsFlags { AudioSettingsFlags(rawValue: 8) }
}

public typealias AudioCodecGetPropertyInfoProc = @Sendable (UnsafeMutableRawPointer, AudioCodecPropertyID, UnsafeMutablePointer<UInt32>?, UnsafeMutablePointer<DarwinBoolean>?) -> OSStatus

public typealias AudioCodecGetPropertyProc = @Sendable (UnsafeMutableRawPointer, AudioCodecPropertyID, UnsafeMutablePointer<UInt32>, UnsafeMutableRawPointer) -> OSStatus

public typealias AudioCodecSetPropertyProc = @Sendable (UnsafeMutableRawPointer, AudioCodecPropertyID, UInt32, UnsafeRawPointer) -> OSStatus

public typealias AudioCodecInitializeProc = @Sendable (UnsafeMutableRawPointer, UnsafePointer<AudioStreamBasicDescription>?, UnsafePointer<AudioStreamBasicDescription>?, UnsafeRawPointer?, UInt32) -> OSStatus

public typealias AudioCodecUninitializeProc = @Sendable (UnsafeMutableRawPointer) -> OSStatus

public typealias AudioCodecAppendInputDataProc = @Sendable (UnsafeMutableRawPointer, UnsafeRawPointer, UnsafeMutablePointer<UInt32>, UnsafeMutablePointer<UInt32>, UnsafePointer<AudioStreamPacketDescription>?) -> OSStatus

public typealias AudioCodecProduceOutputPacketsProc = @Sendable (UnsafeMutableRawPointer, UnsafeMutableRawPointer, UnsafeMutablePointer<UInt32>, UnsafeMutablePointer<UInt32>, UnsafeMutablePointer<AudioStreamPacketDescription>?, UnsafeMutablePointer<UInt32>) -> OSStatus

public typealias AudioCodecResetProc = @Sendable (UnsafeMutableRawPointer) -> OSStatus

public typealias AudioCodecAppendInputBufferListProc = @Sendable (UnsafeMutableRawPointer, UnsafePointer<AudioBufferList>, UnsafeMutablePointer<UInt32>, UnsafePointer<AudioStreamPacketDescription>?, UnsafeMutablePointer<UInt32>) -> OSStatus

public typealias AudioCodecProduceOutputBufferListProc = @Sendable (UnsafeMutableRawPointer, UnsafeMutablePointer<AudioBufferList>, UnsafeMutablePointer<UInt32>, UnsafeMutablePointer<AudioStreamPacketDescription>?, UnsafeMutablePointer<UInt32>) -> OSStatus

public typealias MagicCookieInfo = AudioCodecMagicCookieInfo
