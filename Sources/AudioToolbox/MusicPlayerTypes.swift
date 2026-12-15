// The types of Apple's MusicPlayer.h, laid out as they are there.

import CoreAudioTypes
import Foundation

public typealias MusicEventType = UInt32

public struct MusicSequenceLoadFlags: OptionSet, Hashable, Sendable {

    public var rawValue: UInt32

    public init(rawValue: UInt32) {
        self.rawValue = rawValue
    }

    public static var smf_PreserveTracks: MusicSequenceLoadFlags { MusicSequenceLoadFlags(rawValue: 0) }
    public static var smf_ChannelsToTracks: MusicSequenceLoadFlags { MusicSequenceLoadFlags(rawValue: 1) }
}

public enum MusicSequenceType: UInt32, Sendable {
    case beats = 1650811252
    case seconds = 1936024435
    case samples = 1935764848
}

public enum MusicSequenceFileTypeID: UInt32, Sendable {
    case anyType = 0
    case midiType = 1835623529
    case iMelodyType = 1768777068
}

public struct MusicSequenceFileFlags: OptionSet, Hashable, Sendable {

    public var rawValue: UInt32

    public init(rawValue: UInt32) {
        self.rawValue = rawValue
    }

    public static var eraseFile: MusicSequenceFileFlags { MusicSequenceFileFlags(rawValue: 1) }
}

public typealias MusicTimeStamp = Float64

public struct MIDINoteMessage: @unchecked Sendable {

    public var channel: UInt8

    public var note: UInt8

    public var velocity: UInt8

    public var releaseVelocity: UInt8

    public var duration: Float32

    public init() {
        channel = 0
        note = 0
        velocity = 0
        releaseVelocity = 0
        duration = 0
    }

    public init(
        channel: UInt8,
        note: UInt8,
        velocity: UInt8,
        releaseVelocity: UInt8,
        duration: Float32
    ) {
        self.channel = channel
        self.note = note
        self.velocity = velocity
        self.releaseVelocity = releaseVelocity
        self.duration = duration
    }
}

public struct MIDIChannelMessage: @unchecked Sendable {

    public var status: UInt8

    public var data1: UInt8

    public var data2: UInt8

    public var reserved: UInt8

    public init() {
        status = 0
        data1 = 0
        data2 = 0
        reserved = 0
    }

    public init(
        status: UInt8,
        data1: UInt8,
        data2: UInt8,
        reserved: UInt8
    ) {
        self.status = status
        self.data1 = data1
        self.data2 = data2
        self.reserved = reserved
    }
}

public struct MIDIRawData: @unchecked Sendable {

    public var length: UInt32

    public var data: UInt8

    public init() {
        length = 0
        data = 0
    }

    public init(
        length: UInt32,
        data: UInt8
    ) {
        self.length = length
        self.data = data
    }
}

public struct MIDIMetaEvent: @unchecked Sendable {

    public var metaEventType: UInt8

    public var unused1: UInt8

    public var unused2: UInt8

    public var unused3: UInt8

    public var dataLength: UInt32

    public var data: UInt8

    public init() {
        metaEventType = 0
        unused1 = 0
        unused2 = 0
        unused3 = 0
        dataLength = 0
        data = 0
    }

    public init(
        metaEventType: UInt8,
        unused1: UInt8,
        unused2: UInt8,
        unused3: UInt8,
        dataLength: UInt32,
        data: UInt8
    ) {
        self.metaEventType = metaEventType
        self.unused1 = unused1
        self.unused2 = unused2
        self.unused3 = unused3
        self.dataLength = dataLength
        self.data = data
    }
}

public struct MusicEventUserData: @unchecked Sendable {

    public var length: UInt32

    public var data: UInt8

    public init() {
        length = 0
        data = 0
    }

    public init(
        length: UInt32,
        data: UInt8
    ) {
        self.length = length
        self.data = data
    }
}

public struct ExtendedNoteOnEvent: @unchecked Sendable {

    public var instrumentID: MusicDeviceInstrumentID

    public var groupID: MusicDeviceGroupID

    public var duration: Float32

    public var extendedParams: MusicDeviceNoteParams

    public init() {
        instrumentID = MusicDeviceInstrumentID()
        groupID = 0
        duration = 0
        extendedParams = MusicDeviceNoteParams()
    }

    public init(
        instrumentID: MusicDeviceInstrumentID,
        groupID: MusicDeviceGroupID,
        duration: Float32,
        extendedParams: MusicDeviceNoteParams
    ) {
        self.instrumentID = instrumentID
        self.groupID = groupID
        self.duration = duration
        self.extendedParams = extendedParams
    }
}

public struct ParameterEvent: @unchecked Sendable {

    public var parameterID: AudioUnitParameterID

    public var scope: AudioUnitScope

    public var element: AudioUnitElement

    public var value: AudioUnitParameterValue

    public init() {
        parameterID = 0
        scope = 0
        element = 0
        value = 0
    }

    public init(
        parameterID: AudioUnitParameterID,
        scope: AudioUnitScope,
        element: AudioUnitElement,
        value: AudioUnitParameterValue
    ) {
        self.parameterID = parameterID
        self.scope = scope
        self.element = element
        self.value = value
    }
}

public struct ExtendedTempoEvent: @unchecked Sendable {

    public var bpm: Float64

    public init() {
        bpm = 0
    }

    public init(
        bpm: Float64
    ) {
        self.bpm = bpm
    }
}

public struct AUPresetEvent: @unchecked Sendable {

    public var scope: AudioUnitScope

    public var element: AudioUnitElement

    public var preset: Unmanaged<CFPropertyList>

    public init(
        scope: AudioUnitScope,
        element: AudioUnitElement,
        preset: Unmanaged<CFPropertyList>
    ) {
        self.scope = scope
        self.element = element
        self.preset = preset
    }
}

public struct CABarBeatTime: @unchecked Sendable {

    public var bar: Int32

    public var beat: UInt16

    public var subbeat: UInt16

    public var subbeatDivisor: UInt16

    public var reserved: UInt16

    public init() {
        bar = 0
        beat = 0
        subbeat = 0
        subbeatDivisor = 0
        reserved = 0
    }

    public init(
        bar: Int32,
        beat: UInt16,
        subbeat: UInt16,
        subbeatDivisor: UInt16,
        reserved: UInt16
    ) {
        self.bar = bar
        self.beat = beat
        self.subbeat = subbeat
        self.subbeatDivisor = subbeatDivisor
        self.reserved = reserved
    }
}

public typealias MusicPlayer = OpaquePointer

public typealias MusicSequence = OpaquePointer

public typealias MusicTrack = OpaquePointer

public typealias MusicEventIterator = OpaquePointer

public typealias MusicSequenceUserCallback = @Sendable (UnsafeMutableRawPointer?, MusicSequence, MusicTrack, MusicTimeStamp, UnsafePointer<MusicEventUserData>, MusicTimeStamp, MusicTimeStamp) -> Void

public struct MusicTrackLoopInfo: @unchecked Sendable {

    public var loopDuration: MusicTimeStamp

    public var numberOfLoops: Int32

    public init() {
        loopDuration = 0
        numberOfLoops = 0
    }

    public init(
        loopDuration: MusicTimeStamp,
        numberOfLoops: Int32
    ) {
        self.loopDuration = loopDuration
        self.numberOfLoops = numberOfLoops
    }
}

public struct ExtendedControlEvent: @unchecked Sendable {

    public var groupID: MusicDeviceGroupID

    public var controlID: AudioUnitParameterID

    public var value: AudioUnitParameterValue

    public init() {
        groupID = 0
        controlID = 0
        value = 0
    }

    public init(
        groupID: MusicDeviceGroupID,
        controlID: AudioUnitParameterID,
        value: AudioUnitParameterValue
    ) {
        self.groupID = groupID
        self.controlID = controlID
        self.value = value
    }
}
