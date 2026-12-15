// The types of Apple's AudioUnitUtilities.h, laid out as they are there.

import CoreAudioTypes
import Foundation

public enum AudioUnitEventType: UInt32, Sendable {
    case parameterValueChange = 0
    case beginParameterChangeGesture = 1
    case endParameterChangeGesture = 2
    case propertyChange = 3
}

public typealias AUParameterListenerRef = OpaquePointer

public typealias AUEventListenerRef = AUParameterListenerRef

public typealias AUParameterListenerBlock = (UnsafeMutableRawPointer?, UnsafePointer<AudioUnitParameter>, AudioUnitParameterValue) -> Void

public typealias AUEventListenerBlock = (UnsafeMutableRawPointer?, UnsafePointer<AudioUnitEvent>, UInt64, AudioUnitParameterValue) -> Void

public typealias AUParameterListenerProc = @Sendable (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, UnsafePointer<AudioUnitParameter>, AudioUnitParameterValue) -> Void

public typealias AUEventListenerProc = @Sendable (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, UnsafePointer<AudioUnitEvent>, UInt64, AudioUnitParameterValue) -> Void
