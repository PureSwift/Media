// The types of Apple's CoreAudioClock.h, laid out as they are there.

import CoreAudioTypes
import Foundation

public enum CAClockPropertyID: UInt32, Sendable {
    case internalTimebase = 1768846434
    case timebaseSource = 1769235059
    case syncMode = 1937337965
    case syncSource = 1937337971
    case smpteFormat = 1936552038
    case smpteOffset = 1936552047
    case midiClockDestinations = 1835164516
    case mtcDestinations = 1836344164
    case mtcFreewheelTime = 1836344951
    case tempoMap = 1953329263
    case meterTrack = 1835365490
    case name = 1851878757
    case sendMIDISPP = 1836281968
}

public enum CAClockTimebase: UInt32, Sendable {
    case hostTime = 1752134516
    case audioDevice = 1635083369
    case audioOutputUnit = 1635086197
}

public enum CAClockSyncMode: UInt32, Sendable {
    case `internal` = 1768846450
    case midiClockTransport = 1835232363
    case mtcTransport = 1835889763
}

public typealias CAClockSMPTEFormat = SMPTETimeType

public enum CAClockMessage: UInt32, Sendable {
    case startTimeSet = 1937009005
    case started = 1937011316
    case stopped = 1937010544
    case armed = 1634889060
    case disarmed = 1684107885
    case propertyChanged = 1885562983
    case wrongSMPTEFormat = 1064529264
}

public enum CAClockTimeFormat: UInt32, Sendable {
    case hostTime = 1752134516
    case samples = 1935764848
    case beats = 1650811252
    case seconds = 1936024435
    case smpteSeconds = 1936552051
    case smpteTime = 1936552052
    case absoluteSeconds = 1634952547
}

public typealias CAClockRef = OpaquePointer

public typealias CAClockBeats = Float64

public typealias CAClockTempo = Float64

public typealias CAClockSamples = Float64

public typealias CAClockSeconds = Float64

public typealias CAClockListenerProc = @Sendable (UnsafeMutableRawPointer, CAClockMessage, UnsafeRawPointer) -> Void

public struct CATempoMapEntry: @unchecked Sendable {

    public var beats: CAClockBeats

    public var tempoBPM: CAClockTempo

    public init() {
        beats = 0
        tempoBPM = 0
    }

    public init(
        beats: CAClockBeats,
        tempoBPM: CAClockTempo
    ) {
        self.beats = beats
        self.tempoBPM = tempoBPM
    }
}

public struct CAMeterTrackEntry: @unchecked Sendable {

    public var beats: CAClockBeats

    public var meterNumer: UInt16

    public var meterDenom: UInt16

    public init() {
        beats = 0
        meterNumer = 0
        meterDenom = 0
    }

    public init(
        beats: CAClockBeats,
        meterNumer: UInt16,
        meterDenom: UInt16
    ) {
        self.beats = beats
        self.meterNumer = meterNumer
        self.meterDenom = meterDenom
    }
}
