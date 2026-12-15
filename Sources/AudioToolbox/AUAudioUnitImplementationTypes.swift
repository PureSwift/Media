// The types of Apple's AUAudioUnitImplementation.h, laid out as they are there.

import CoreAudioTypes
import Foundation

public enum AURenderEventType: UInt8, Sendable {
    case parameter = 1
    case parameterRamp = 2
    case MIDI = 8
    case midiSysEx = 9
    case midiEventList = 10
}

public struct AURenderEventHeader: @unchecked Sendable {

    public var next: UnsafeMutablePointer<AURenderEvent>?

    public var eventSampleTime: AUEventSampleTime

    public var eventType: AURenderEventType

    public var reserved: UInt8

    public init() {
        next = nil
        eventSampleTime = 0
        eventType = AURenderEventType.parameter
        reserved = 0
    }

    public init(
        next: UnsafeMutablePointer<AURenderEvent>?,
        eventSampleTime: AUEventSampleTime,
        eventType: AURenderEventType,
        reserved: UInt8
    ) {
        self.next = next
        self.eventSampleTime = eventSampleTime
        self.eventType = eventType
        self.reserved = reserved
    }
}

public struct AUParameterEvent: @unchecked Sendable {

    public var next: UnsafeMutablePointer<AURenderEvent>?

    public var eventSampleTime: AUEventSampleTime

    public var eventType: AURenderEventType

    public var reserved: (UInt8, UInt8, UInt8)

    public var rampDurationSampleFrames: AUAudioFrameCount

    public var parameterAddress: AUParameterAddress

    public var value: AUValue

    public init() {
        next = nil
        eventSampleTime = 0
        eventType = AURenderEventType.parameter
        reserved = (0, 0, 0)
        rampDurationSampleFrames = 0
        parameterAddress = 0
        value = 0
    }

    public init(
        next: UnsafeMutablePointer<AURenderEvent>?,
        eventSampleTime: AUEventSampleTime,
        eventType: AURenderEventType,
        reserved: (UInt8, UInt8, UInt8),
        rampDurationSampleFrames: AUAudioFrameCount,
        parameterAddress: AUParameterAddress,
        value: AUValue
    ) {
        self.next = next
        self.eventSampleTime = eventSampleTime
        self.eventType = eventType
        self.reserved = reserved
        self.rampDurationSampleFrames = rampDurationSampleFrames
        self.parameterAddress = parameterAddress
        self.value = value
    }
}

public struct AUMIDIEvent: @unchecked Sendable {

    public var next: UnsafeMutablePointer<AURenderEvent>?

    public var eventSampleTime: AUEventSampleTime

    public var eventType: AURenderEventType

    public var reserved: UInt8

    public var length: UInt16

    public var cable: UInt8

    public var data: (UInt8, UInt8, UInt8)

    public init() {
        next = nil
        eventSampleTime = 0
        eventType = AURenderEventType.parameter
        reserved = 0
        length = 0
        cable = 0
        data = (0, 0, 0)
    }

    public init(
        next: UnsafeMutablePointer<AURenderEvent>?,
        eventSampleTime: AUEventSampleTime,
        eventType: AURenderEventType,
        reserved: UInt8,
        length: UInt16,
        cable: UInt8,
        data: (UInt8, UInt8, UInt8)
    ) {
        self.next = next
        self.eventSampleTime = eventSampleTime
        self.eventType = eventType
        self.reserved = reserved
        self.length = length
        self.cable = cable
        self.data = data
    }
}

public struct AUMIDIEventList: @unchecked Sendable {

    public var next: UnsafeMutablePointer<AURenderEvent>?

    public var eventSampleTime: AUEventSampleTime

    public var eventType: AURenderEventType

    public var reserved: UInt8

    public var cable: UInt8

    public var eventList: MIDIEventList

    public init() {
        next = nil
        eventSampleTime = 0
        eventType = AURenderEventType.parameter
        reserved = 0
        cable = 0
        eventList = MIDIEventList()
    }

    public init(
        next: UnsafeMutablePointer<AURenderEvent>?,
        eventSampleTime: AUEventSampleTime,
        eventType: AURenderEventType,
        reserved: UInt8,
        cable: UInt8,
        eventList: MIDIEventList
    ) {
        self.next = next
        self.eventSampleTime = eventSampleTime
        self.eventType = eventType
        self.reserved = reserved
        self.cable = cable
        self.eventList = eventList
    }
}

public typealias AUInternalRenderBlock = (UnsafeMutablePointer<AudioUnitRenderActionFlags>, UnsafePointer<AudioTimeStamp>, AUAudioFrameCount, Int, UnsafeMutablePointer<AudioBufferList>, UnsafePointer<AURenderEvent>?, AURenderPullInputBlock?) -> AUAudioUnitStatus

public typealias AUImplementorValueObserver = (AUParameter, AUValue) -> Void

public typealias AUImplementorValueProvider = (AUParameter) -> AUValue

public typealias AUImplementorStringFromValueCallback = (AUParameter, UnsafePointer<AUValue>?) -> String

public typealias AUImplementorValueFromStringCallback = (AUParameter, String) -> AUValue

public typealias AUImplementorDisplayNameWithLengthCallback = (AUParameterNode, Int) -> String
