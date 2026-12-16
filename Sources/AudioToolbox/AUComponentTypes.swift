// The types of Apple's AUComponent.h, laid out as they are there.

import CoreAudioTypes
import Foundation

public enum AUParameterEventType: UInt32, Sendable {
    case parameterEvent_Immediate = 1
    case parameterEvent_Ramped = 2
}

public struct AudioUnitParameterEvent: @unchecked Sendable {

    public var scope: AudioUnitScope

    public var element: AudioUnitElement

    public var parameter: AudioUnitParameterID

    // A Swift enum may use one byte. The C selector reads a full UInt32.
    private var typeCode: UInt32 = 1
    public var eventType: AUParameterEventType {
        get { AUParameterEventType(rawValue: typeCode)! }
        set { typeCode = newValue.rawValue }
    }

    public var eventValues: AudioUnitParameterEvent.__Unnamed_union_eventValues

    public init() {
        scope = 0
        element = 0
        parameter = 0
        typeCode = AUParameterEventType.parameterEvent_Immediate.rawValue
        eventValues = AudioUnitParameterEvent.__Unnamed_union_eventValues()
    }

    public init(
        scope: AudioUnitScope,
        element: AudioUnitElement,
        parameter: AudioUnitParameterID,
        eventType: AUParameterEventType,
        eventValues: AudioUnitParameterEvent.__Unnamed_union_eventValues
    ) {
        self.scope = scope
        self.element = element
        self.parameter = parameter
        self.typeCode = eventType.rawValue
        self.eventValues = eventValues
    }
}

public struct AudioUnitParameter: @unchecked Sendable {

    public var mAudioUnit: AudioUnit

    public var mParameterID: AudioUnitParameterID

    public var mScope: AudioUnitScope

    public var mElement: AudioUnitElement

    public init(
        mAudioUnit: AudioUnit,
        mParameterID: AudioUnitParameterID,
        mScope: AudioUnitScope,
        mElement: AudioUnitElement
    ) {
        self.mAudioUnit = mAudioUnit
        self.mParameterID = mParameterID
        self.mScope = mScope
        self.mElement = mElement
    }
}

public struct AudioUnitProperty: @unchecked Sendable {

    public var mAudioUnit: AudioUnit

    public var mPropertyID: AudioUnitPropertyID

    public var mScope: AudioUnitScope

    public var mElement: AudioUnitElement

    public init(
        mAudioUnit: AudioUnit,
        mPropertyID: AudioUnitPropertyID,
        mScope: AudioUnitScope,
        mElement: AudioUnitElement
    ) {
        self.mAudioUnit = mAudioUnit
        self.mPropertyID = mPropertyID
        self.mScope = mScope
        self.mElement = mElement
    }
}

public typealias AUInputSamplesInOutputCallback = @Sendable (UnsafeMutableRawPointer, UnsafePointer<AudioTimeStamp>, Float64, Float64) -> Void

public typealias AudioUnitInitializeProc = @Sendable (UnsafeMutableRawPointer) -> OSStatus

public typealias AudioUnitUninitializeProc = @Sendable (UnsafeMutableRawPointer) -> OSStatus

public typealias AudioUnitGetPropertyInfoProc = @Sendable (UnsafeMutableRawPointer, AudioUnitPropertyID, AudioUnitScope, AudioUnitElement, UnsafeMutablePointer<UInt32>?, UnsafeMutablePointer<DarwinBoolean>?) -> OSStatus

public typealias AudioUnitGetPropertyProc = @Sendable (UnsafeMutableRawPointer, AudioUnitPropertyID, AudioUnitScope, AudioUnitElement, UnsafeMutableRawPointer, UnsafeMutablePointer<UInt32>) -> OSStatus

public typealias AudioUnitSetPropertyProc = @Sendable (UnsafeMutableRawPointer, AudioUnitPropertyID, AudioUnitScope, AudioUnitElement, UnsafeRawPointer, UInt32) -> OSStatus

public typealias AudioUnitAddPropertyListenerProc = @Sendable (UnsafeMutableRawPointer, AudioUnitPropertyID, AudioUnitPropertyListenerProc, UnsafeMutableRawPointer) -> OSStatus

public typealias AudioUnitRemovePropertyListenerProc = @Sendable (UnsafeMutableRawPointer, AudioUnitPropertyID, AudioUnitPropertyListenerProc) -> OSStatus

public typealias AudioUnitRemovePropertyListenerWithUserDataProc = @Sendable (UnsafeMutableRawPointer, AudioUnitPropertyID, AudioUnitPropertyListenerProc, UnsafeMutableRawPointer?) -> OSStatus

public typealias AudioUnitAddRenderNotifyProc = @Sendable (UnsafeMutableRawPointer, AURenderCallback, UnsafeMutableRawPointer?) -> OSStatus

public typealias AudioUnitRemoveRenderNotifyProc = @Sendable (UnsafeMutableRawPointer, AURenderCallback, UnsafeMutableRawPointer?) -> OSStatus

public typealias AudioUnitScheduleParametersProc = @Sendable (UnsafeMutableRawPointer, UnsafePointer<AudioUnitParameterEvent>, UInt32) -> OSStatus

public typealias AudioUnitResetProc = @Sendable (UnsafeMutableRawPointer, AudioUnitScope, AudioUnitElement) -> OSStatus

public typealias AudioUnitComplexRenderProc = @Sendable (UnsafeMutableRawPointer, UnsafeMutablePointer<AudioUnitRenderActionFlags>?, UnsafePointer<AudioTimeStamp>, UInt32, UInt32, UnsafeMutablePointer<UInt32>, UnsafeMutablePointer<AudioStreamPacketDescription>, UnsafeMutablePointer<AudioBufferList>, UnsafeMutableRawPointer, UnsafeMutablePointer<UInt32>) -> OSStatus

public typealias AudioUnitProcessProc = @Sendable (UnsafeMutableRawPointer, UnsafeMutablePointer<AudioUnitRenderActionFlags>?, UnsafePointer<AudioTimeStamp>, UInt32, UnsafeMutablePointer<AudioBufferList>) -> OSStatus

public typealias AudioUnitProcessMultipleProc = @Sendable (UnsafeMutableRawPointer, UnsafeMutablePointer<AudioUnitRenderActionFlags>?, UnsafePointer<AudioTimeStamp>, UInt32, UInt32, UnsafeMutablePointer<UnsafePointer<AudioBufferList>>, UInt32, UnsafeMutablePointer<UnsafeMutablePointer<AudioBufferList>>) -> OSStatus

public typealias AudioUnitGetParameterProc = @Sendable (UnsafeMutableRawPointer, AudioUnitParameterID, AudioUnitScope, AudioUnitElement, UnsafeMutablePointer<AudioUnitParameterValue>) -> OSStatus

public typealias AudioUnitSetParameterProc = @Sendable (UnsafeMutableRawPointer, AudioUnitParameterID, AudioUnitScope, AudioUnitElement, AudioUnitParameterValue, UInt32) -> OSStatus

public typealias AudioUnitRenderProc = @Sendable (UnsafeMutableRawPointer, UnsafeMutablePointer<AudioUnitRenderActionFlags>?, UnsafePointer<AudioTimeStamp>, UInt32, UInt32, UnsafeMutablePointer<AudioBufferList>) -> OSStatus
