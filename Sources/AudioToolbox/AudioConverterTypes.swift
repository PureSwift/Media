// The types of Apple's AudioConverter.h, laid out as they are there.

import CoreAudioTypes
import Foundation

public struct AudioConverterOptions: OptionSet, Hashable, Sendable {

    public var rawValue: UInt32

    public init(rawValue: UInt32) {
        self.rawValue = rawValue
    }

    public static var unbuffered: AudioConverterOptions { AudioConverterOptions(rawValue: 65536) }
}

public typealias AudioConverterComplexInputDataProcRealtimeSafe = @Sendable (AudioConverterRef, UnsafeMutablePointer<UInt32>, UnsafeMutablePointer<AudioBufferList>, UnsafeMutablePointer<UnsafeMutablePointer<AudioStreamPacketDescription>?>?, UnsafeMutableRawPointer?) -> OSStatus

public typealias AudioConverterInputDataProc = @Sendable (AudioConverterRef, UnsafeMutablePointer<UInt32>, UnsafeMutablePointer<UnsafeMutableRawPointer>, UnsafeMutableRawPointer?) -> OSStatus
