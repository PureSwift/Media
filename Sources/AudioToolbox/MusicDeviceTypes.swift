// The types of Apple's MusicDevice.h, laid out as they are there.

import CoreAudioTypes
import Foundation

public typealias MusicDeviceInstrumentID = UInt32

public struct MusicDeviceStdNoteParams: @unchecked Sendable {

    public var argCount: UInt32

    public var mPitch: Float32

    public var mVelocity: Float32

    public init() {
        argCount = 0
        mPitch = 0
        mVelocity = 0
    }

    public init(
        argCount: UInt32,
        mPitch: Float32,
        mVelocity: Float32
    ) {
        self.argCount = argCount
        self.mPitch = mPitch
        self.mVelocity = mVelocity
    }
}

public struct NoteParamsControlValue: @unchecked Sendable {

    public var mID: AudioUnitParameterID

    public var mValue: AudioUnitParameterValue

    public init() {
        mID = 0
        mValue = 0
    }

    public init(
        mID: AudioUnitParameterID,
        mValue: AudioUnitParameterValue
    ) {
        self.mID = mID
        self.mValue = mValue
    }
}

public struct MusicDeviceNoteParams: @unchecked Sendable {

    public var argCount: UInt32

    public var mPitch: Float32

    public var mVelocity: Float32

    public var mControls: NoteParamsControlValue

    public init() {
        argCount = 0
        mPitch = 0
        mVelocity = 0
        mControls = NoteParamsControlValue()
    }

    public init(
        argCount: UInt32,
        mPitch: Float32,
        mVelocity: Float32,
        mControls: NoteParamsControlValue
    ) {
        self.argCount = argCount
        self.mPitch = mPitch
        self.mVelocity = mVelocity
        self.mControls = mControls
    }
}

public typealias MusicDeviceGroupID = UInt32

public typealias NoteInstanceID = UInt32

public typealias MusicDeviceComponent = AudioComponentInstance

public typealias MusicDeviceMIDIEventProc = @Sendable (UnsafeMutableRawPointer, UInt32, UInt32, UInt32, UInt32) -> OSStatus

public typealias MusicDeviceSysExProc = @Sendable (UnsafeMutableRawPointer, UnsafePointer<UInt8>, UInt32) -> OSStatus

public typealias MusicDeviceStartNoteProc = @Sendable (UnsafeMutableRawPointer, MusicDeviceInstrumentID, MusicDeviceGroupID, UnsafeMutablePointer<NoteInstanceID>, UInt32, UnsafePointer<MusicDeviceNoteParams>) -> OSStatus

public typealias MusicDeviceStopNoteProc = @Sendable (UnsafeMutableRawPointer, MusicDeviceGroupID, NoteInstanceID, UInt32) -> OSStatus
