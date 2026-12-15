// The types of Apple's AudioQueue.h, laid out as they are there.

import CoreAudioTypes
import Foundation

public struct AudioQueueProcessingTapFlags: OptionSet, Hashable, Sendable {

    public var rawValue: UInt32

    public init(rawValue: UInt32) {
        self.rawValue = rawValue
    }

    public static var preEffects: AudioQueueProcessingTapFlags { AudioQueueProcessingTapFlags(rawValue: 1) }
    public static var postEffects: AudioQueueProcessingTapFlags { AudioQueueProcessingTapFlags(rawValue: 2) }
    public static var siphon: AudioQueueProcessingTapFlags { AudioQueueProcessingTapFlags(rawValue: 4) }
    public static var startOfStream: AudioQueueProcessingTapFlags { AudioQueueProcessingTapFlags(rawValue: 256) }
    public static var endOfStream: AudioQueueProcessingTapFlags { AudioQueueProcessingTapFlags(rawValue: 512) }
}

public typealias AudioQueueProcessingTapRef = OpaquePointer

public struct AudioQueueChannelAssignment: @unchecked Sendable {

    public var mDeviceUID: Unmanaged<CFString>

    public var mChannelNumber: UInt32

    public init(
        mDeviceUID: Unmanaged<CFString>,
        mChannelNumber: UInt32
    ) {
        self.mDeviceUID = mDeviceUID
        self.mChannelNumber = mChannelNumber
    }
}

public typealias AudioQueueProcessingTapCallback = @Sendable (UnsafeMutableRawPointer, AudioQueueProcessingTapRef, UInt32, UnsafeMutablePointer<AudioTimeStamp>, UnsafeMutablePointer<AudioQueueProcessingTapFlags>, UnsafeMutablePointer<UInt32>, UnsafeMutablePointer<AudioBufferList>) -> Void
