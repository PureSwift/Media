// The types of Apple's AUAudioUnit.h, laid out as they are there.

import CoreAudioTypes
import Foundation

public typealias AUAudioObjectID = UInt32

public typealias MIDIChannelNumber = UInt8

public typealias AUAudioUnitStatus = OSStatus

public typealias AUAudioFrameCount = UInt32

public typealias AUAudioChannelCount = UInt32

public enum AUAudioUnitBusType: Int, Sendable {
    case input = 1
    case output = 2
}

public typealias AURenderPullInputBlock = (UnsafeMutablePointer<AudioUnitRenderActionFlags>, UnsafePointer<AudioTimeStamp>, AUAudioFrameCount, Int, UnsafeMutablePointer<AudioBufferList>) -> AUAudioUnitStatus

public typealias AURenderBlock = (UnsafeMutablePointer<AudioUnitRenderActionFlags>, UnsafePointer<AudioTimeStamp>, AUAudioFrameCount, Int, UnsafeMutablePointer<AudioBufferList>, AURenderPullInputBlock?) -> AUAudioUnitStatus

public typealias AURenderObserver = (AudioUnitRenderActionFlags, UnsafePointer<AudioTimeStamp>, AUAudioFrameCount, Int) -> Void

public typealias AUScheduleParameterBlock = (AUEventSampleTime, AUAudioFrameCount, AUParameterAddress, AUValue) -> Void

public typealias AUScheduleMIDIEventBlock = (AUEventSampleTime, UInt8, Int, UnsafePointer<UInt8>) -> Void

public typealias AUMIDIOutputEventBlock = (AUEventSampleTime, UInt8, Int, UnsafePointer<UInt8>) -> OSStatus

public typealias AUHostMusicalContextBlock = (UnsafeMutablePointer<Double>?, UnsafeMutablePointer<Double>?, UnsafeMutablePointer<Int>?, UnsafeMutablePointer<Double>?, UnsafeMutablePointer<Int>?, UnsafeMutablePointer<Double>?) -> Bool

public typealias AUMIDICIProfileChangedBlock = (UInt8, MIDIChannelNumber, MIDICIProfile, Bool) -> Void

public struct AUHostTransportStateFlags: OptionSet, Hashable, Sendable {

    public var rawValue: UInt

    public init(rawValue: UInt) {
        self.rawValue = rawValue
    }

    public static var changed: AUHostTransportStateFlags { AUHostTransportStateFlags(rawValue: 1) }
    public static var moving: AUHostTransportStateFlags { AUHostTransportStateFlags(rawValue: 2) }
    public static var recording: AUHostTransportStateFlags { AUHostTransportStateFlags(rawValue: 4) }
    public static var cycling: AUHostTransportStateFlags { AUHostTransportStateFlags(rawValue: 8) }
}

public typealias AUHostTransportStateBlock = (UnsafeMutablePointer<AUHostTransportStateFlags>?, UnsafeMutablePointer<Double>?, UnsafeMutablePointer<Double>?, UnsafeMutablePointer<Double>?) -> Bool

public typealias AUInputHandler = (UnsafeMutablePointer<AudioUnitRenderActionFlags>, UnsafePointer<AudioTimeStamp>, AUAudioFrameCount, Int) -> Void

public typealias CallHostBlock = ([AnyHashable : Any]) -> [AnyHashable : Any]
