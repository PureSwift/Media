// The C unions in AudioToolbox's types, which keep one of several values in
// the same memory, and the types that are ones.

import CoreAudioTypes
import Foundation

/// 24 bytes that hold one of several values, none of which hold references.
struct CUnion3 {

    private var words: (
        UInt64, UInt64, UInt64
    ) = (
        0, 0, 0
    )

    func load<T>() -> T {
        withUnsafeBytes(of: words) { $0.baseAddress!.assumingMemoryBound(to: T.self).pointee }
    }

    mutating func store<T>(_ value: T) {
        precondition(MemoryLayout<T>.size <= MemoryLayout<Self>.size)
        withUnsafeMutableBytes(of: &words) { $0.baseAddress!.assumingMemoryBound(to: T.self).pointee = value }
    }
}

/// 320 bytes that hold one of several values, none of which hold references.
struct CUnion40 {

    private var words: (
        UInt64, UInt64, UInt64, UInt64, UInt64, UInt64, UInt64, UInt64,
        UInt64, UInt64, UInt64, UInt64, UInt64, UInt64, UInt64, UInt64,
        UInt64, UInt64, UInt64, UInt64, UInt64, UInt64, UInt64, UInt64,
        UInt64, UInt64, UInt64, UInt64, UInt64, UInt64, UInt64, UInt64,
        UInt64, UInt64, UInt64, UInt64, UInt64, UInt64, UInt64, UInt64
    ) = (
        0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
        0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    )

    func load<T>() -> T {
        withUnsafeBytes(of: words) { $0.baseAddress!.assumingMemoryBound(to: T.self).pointee }
    }

    mutating func store<T>(_ value: T) {
        precondition(MemoryLayout<T>.size <= MemoryLayout<Self>.size)
        withUnsafeMutableBytes(of: &words) { $0.baseAddress!.assumingMemoryBound(to: T.self).pointee = value }
    }
}

/// A time of a clock, in one of its formats.
public struct CAClockTime: @unchecked Sendable {

    /// The time, in the format there is.
    public struct __Unnamed_union_time: @unchecked Sendable {

        private var storage = CUnion3()

        public init() {}

        public init(hostTime: UInt64) {
            self.hostTime = hostTime
        }

        public init(samples: CAClockSamples) {
            self.samples = samples
        }

        public init(beats: CAClockBeats) {
            self.beats = beats
        }

        public init(seconds: CAClockSeconds) {
            self.seconds = seconds
        }

        public init(smpte: SMPTETime) {
            self.smpte = smpte
        }

        public var hostTime: UInt64 {
            get { storage.load() }
            set { storage.store(newValue) }
        }

        public var samples: CAClockSamples {
            get { storage.load() }
            set { storage.store(newValue) }
        }

        public var beats: CAClockBeats {
            get { storage.load() }
            set { storage.store(newValue) }
        }

        public var seconds: CAClockSeconds {
            get { storage.load() }
            set { storage.store(newValue) }
        }

        public var smpte: SMPTETime {
            get { storage.load() }
            set { storage.store(newValue) }
        }
    }

    public var format: CAClockTimeFormat

    public var reserved: UInt32

    public var time: __Unnamed_union_time

    public init() {
        self.init(format: .hostTime, reserved: 0, time: __Unnamed_union_time())
    }

    public init(format: CAClockTimeFormat, reserved: UInt32, time: __Unnamed_union_time) {
        self.format = format
        self.reserved = reserved
        self.time = time
    }
}

/// Something that happened to a unit's parameter or property.
public struct AudioUnitEvent: @unchecked Sendable {

    /// The parameter, or the property.
    public struct __Unnamed_union_mArgument: @unchecked Sendable {

        private var storage = CUnion3()

        public init() {}

        public init(mParameter: AudioUnitParameter) {
            self.mParameter = mParameter
        }

        public init(mProperty: AudioUnitProperty) {
            self.mProperty = mProperty
        }

        public var mParameter: AudioUnitParameter {
            get { storage.load() }
            set { storage.store(newValue) }
        }

        public var mProperty: AudioUnitProperty {
            get { storage.load() }
            set { storage.store(newValue) }
        }
    }

    public var mEventType: AudioUnitEventType

    public var mArgument: __Unnamed_union_mArgument

    public init() {
        self.init(mEventType: .parameterValueChange, mArgument: __Unnamed_union_mArgument())
    }

    public init(mEventType: AudioUnitEventType, mArgument: __Unnamed_union_mArgument) {
        self.mEventType = mEventType
        self.mArgument = mArgument
    }
}

extension AudioUnitParameterEvent {

    /// A value at once.
    public struct __Unnamed_struct_immediate: Sendable {

        public var bufferOffset: UInt32

        public var value: AudioUnitParameterValue

        public init() {
            self.init(bufferOffset: 0, value: 0)
        }

        public init(bufferOffset: UInt32, value: AudioUnitParameterValue) {
            self.bufferOffset = bufferOffset
            self.value = value
        }
    }

    /// A value that goes from one to another.
    public struct __Unnamed_struct_ramp: Sendable {

        public var startBufferOffset: Int32

        public var durationInFrames: UInt32

        public var startValue: AudioUnitParameterValue

        public var endValue: AudioUnitParameterValue

        public init() {
            self.init(startBufferOffset: 0, durationInFrames: 0, startValue: 0, endValue: 0)
        }

        public init(
            startBufferOffset: Int32, durationInFrames: UInt32, startValue: AudioUnitParameterValue, endValue: AudioUnitParameterValue
        ) {
            self.startBufferOffset = startBufferOffset
            self.durationInFrames = durationInFrames
            self.startValue = startValue
            self.endValue = endValue
        }
    }

    /// The change, of one kind or the other.
    public struct __Unnamed_union_eventValues: @unchecked Sendable {

        // Both alternatives have four-byte alignment. The longest occupies 16 bytes.
        private var storage = __Unnamed_struct_ramp()

        public init() {}

        public init(ramp: __Unnamed_struct_ramp) {
            self.ramp = ramp
        }

        public init(immediate: __Unnamed_struct_immediate) {
            self.immediate = immediate
        }

        public var ramp: __Unnamed_struct_ramp {
            get { storage }
            set { storage = newValue }
        }

        public var immediate: __Unnamed_struct_immediate {
            get { .init(bufferOffset: UInt32(bitPattern: storage.startBufferOffset), value: Float(bitPattern: storage.durationInFrames)) }
            set {
                storage.startBufferOffset = Int32(bitPattern: newValue.bufferOffset)
                storage.durationInFrames = newValue.value.bitPattern
            }
        }
    }
}

extension AUNodeInteraction {

    /// What a node is given: another's output, or a callback's. Both are
    /// kept, as a callback is a Swift function here, which can't share
    /// memory.
    public struct __Unnamed_union_nodeInteraction: @unchecked Sendable {

        public var connection = AUNodeConnection()

        public var inputCallback = AUNodeRenderCallback()

        public init() {}

        public init(connection: AUNodeConnection) {
            self.connection = connection
        }

        public init(inputCallback: AUNodeRenderCallback) {
            self.inputCallback = inputCallback
        }
    }
}

/// What a unit is to do at a time while it renders, and what comes after.
public struct AURenderEvent: @unchecked Sendable {

    private var storage = CUnion40()

    public init() {}

    public init(head: AURenderEventHeader) {
        self.head = head
    }

    public init(parameter: AUParameterEvent) {
        self.parameter = parameter
    }

    public init(MIDI: AUMIDIEvent) {
        self.MIDI = MIDI
    }

    public init(MIDIEventsList: AUMIDIEventList) {
        self.MIDIEventsList = MIDIEventsList
    }

    /// What every event starts with.
    public var head: AURenderEventHeader {
        get { storage.load() }
        set { storage.store(newValue) }
    }

    /// A change of a parameter.
    public var parameter: AUParameterEvent {
        get { storage.load() }
        set { storage.store(newValue) }
    }

    /// Up to three bytes of MIDI.
    public var MIDI: AUMIDIEvent {
        get { storage.load() }
        set { storage.store(newValue) }
    }

    /// Packets of MIDI.
    public var MIDIEventsList: AUMIDIEventList {
        get { storage.load() }
        set { storage.store(newValue) }
    }
}
