// The types of Apple's AUParameters.h, laid out as they are there.

import CoreAudioTypes
import Foundation

public typealias AUValue = Float

public typealias AUParameterAddress = UInt64

public enum AUParameterAutomationEventType: UInt32, Sendable {
    case value = 0
    case touch = 1
    case release = 2
}

public struct AURecordedParameterEvent: @unchecked Sendable {

    public var hostTime: UInt64

    public var address: AUParameterAddress

    public var value: AUValue

    public init() {
        hostTime = 0
        address = 0
        value = 0
    }

    public init(
        hostTime: UInt64,
        address: AUParameterAddress,
        value: AUValue
    ) {
        self.hostTime = hostTime
        self.address = address
        self.value = value
    }
}

public struct AUParameterAutomationEvent: @unchecked Sendable {

    public var hostTime: UInt64

    public var address: AUParameterAddress

    public var value: AUValue

    public var eventType: AUParameterAutomationEventType

    public var reserved: UInt64

    public init() {
        hostTime = 0
        address = 0
        value = 0
        eventType = AUParameterAutomationEventType.value
        reserved = 0
    }

    public init(
        hostTime: UInt64,
        address: AUParameterAddress,
        value: AUValue,
        eventType: AUParameterAutomationEventType,
        reserved: UInt64
    ) {
        self.hostTime = hostTime
        self.address = address
        self.value = value
        self.eventType = eventType
        self.reserved = reserved
    }
}

public typealias AUParameterObserver = (AUParameterAddress, AUValue) -> Void

public typealias AUParameterRecordingObserver = (Int, UnsafePointer<AURecordedParameterEvent>) -> Void

public typealias AUParameterAutomationObserver = (Int, UnsafePointer<AUParameterAutomationEvent>) -> Void

public typealias AUParameterObserverToken = UnsafeMutableRawPointer
