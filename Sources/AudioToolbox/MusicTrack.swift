import CoreAudioTypes
import CoreVideo
import Foundation

private func track(_ reference: MusicTrack) -> MusicTrackObject { .from(reference) }

// MARK: - Tracks

@discardableResult
public func MusicTrackGetSequence(_ inTrack: MusicTrack, _ outSequence: UnsafeMutablePointer<MusicSequence?>) -> OSStatus {
    outSequence.pointee = track(inTrack).sequence.reference
    return noErr
}

/// Has a track play a node of the sequence's graph.
@discardableResult
public func MusicTrackSetDestNode(_ inTrack: MusicTrack, _ inNode: AUNode) -> OSStatus {
    let object = track(inTrack)
    object.sequence.lock.withLock {
        object.node = inNode
        object.endpoint = nil
    }
    return noErr
}

/// Route this track to a CoreMIDI endpoint instead of a graph node.
@discardableResult
public func MusicTrackSetDestMIDIEndpoint(_ inTrack: MusicTrack, _ inEndpoint: MIDIEndpointRef) -> OSStatus {
    let object = track(inTrack)
    object.sequence.lock.withLock {
        object.endpoint = inEndpoint
        object.node = nil
    }
    return noErr
}

/// The node a track plays: -1 for the graph's own, and
/// `kAudioToolboxErr_IllegalTrackDestination` if it's an endpoint.
@discardableResult
public func MusicTrackGetDestNode(_ inTrack: MusicTrack, _ outNode: UnsafeMutablePointer<AUNode>) -> OSStatus {
    guard track(inTrack).endpoint == nil else { return kAudioToolboxErr_IllegalTrackDestination }
    outNode.pointee = track(inTrack).node ?? -1
    return noErr
}

@discardableResult
public func MusicTrackGetDestMIDIEndpoint(_ inTrack: MusicTrack, _ outEndpoint: UnsafeMutablePointer<MIDIEndpointRef>) -> OSStatus {
    guard let endpoint = track(inTrack).endpoint else { return kAudioToolboxErr_IllegalTrackDestination }
    outEndpoint.pointee = endpoint
    return noErr
}

/// The size a property's value is in C.
private func propertySize(_ track: MusicTrackObject, _ id: UInt32) -> Int? {
    switch id {
    case kSequenceTrackProperty_LoopInfo: 16
    case kSequenceTrackProperty_OffsetTime, kSequenceTrackProperty_TrackLength: 8
    case kSequenceTrackProperty_MuteStatus, kSequenceTrackProperty_SoloStatus: 1
    case kSequenceTrackProperty_AutomatedParameters: 4
    case kSequenceTrackProperty_TimeResolution where track.isTempo: 2
    default: nil
    }
}

@discardableResult
public func MusicTrackSetProperty(_ inTrack: MusicTrack, _ inPropertyID: UInt32, _ inData: UnsafeMutableRawPointer, _ inLength: UInt32) -> OSStatus {
    let track = track(inTrack)
    // The resolution is the file's a sequence was read from.
    guard let size = propertySize(track, inPropertyID), inPropertyID != kSequenceTrackProperty_TimeResolution,
          Int(inLength) >= min(size, MemoryLayout<MusicTrackLoopInfo>.size) else { return kAudio_ParamError }
    track.sequence.lock.withLock {
        switch inPropertyID {
        case kSequenceTrackProperty_LoopInfo: track.loop = inData.loadUnaligned(as: MusicTrackLoopInfo.self)
        case kSequenceTrackProperty_OffsetTime: track.offset = inData.loadUnaligned(as: MusicTimeStamp.self)
        case kSequenceTrackProperty_MuteStatus: track.isMuted = inData.load(as: UInt8.self) != 0
        case kSequenceTrackProperty_SoloStatus: track.isSolo = inData.load(as: UInt8.self) != 0
        case kSequenceTrackProperty_AutomatedParameters: track.automatesParameters = inData.loadUnaligned(as: UInt32.self)
        default: track.givenLength = inData.loadUnaligned(as: MusicTimeStamp.self)
        }
    }
    return noErr
}

/// A track's property, and the size it took.
@discardableResult
public func MusicTrackGetProperty(
    _ inTrack: MusicTrack,
    _ inPropertyID: UInt32,
    _ outData: UnsafeMutableRawPointer,
    _ ioLength: UnsafeMutablePointer<UInt32>
) -> OSStatus {
    let track = track(inTrack)
    guard let size = propertySize(track, inPropertyID), Int(ioLength.pointee) >= size else { return kAudio_ParamError }
    track.sequence.lock.withLock {
        switch inPropertyID {
        case kSequenceTrackProperty_LoopInfo: outData.storeBytes(of: track.loop, as: MusicTrackLoopInfo.self)
        case kSequenceTrackProperty_OffsetTime: outData.storeBytes(of: track.offset, as: MusicTimeStamp.self)
        case kSequenceTrackProperty_MuteStatus: outData.storeBytes(of: track.isMuted ? 1 : 0, as: UInt8.self)
        case kSequenceTrackProperty_SoloStatus: outData.storeBytes(of: track.isSolo ? 1 : 0, as: UInt8.self)
        case kSequenceTrackProperty_AutomatedParameters: outData.storeBytes(of: track.automatesParameters, as: UInt32.self)
        case kSequenceTrackProperty_TimeResolution: outData.storeBytes(of: track.timeResolution, as: Int16.self)
        default: outData.storeBytes(of: track.length, as: MusicTimeStamp.self)
        }
    }
    ioLength.pointee = UInt32(size)
    return noErr
}

// MARK: - Editing

/// Moves the events from a time to another, by `inMoveTime` beats.
@discardableResult
public func MusicTrackMoveEvents(
    _ inTrack: MusicTrack,
    _ inStartTime: MusicTimeStamp,
    _ inEndTime: MusicTimeStamp,
    _ inMoveTime: MusicTimeStamp
) -> OSStatus {
    guard inStartTime < inEndTime else { return kAudio_ParamError }
    let track = track(inTrack)
    track.sequence.lock.withLock {
        for index in track.indices(inStartTime, inEndTime) { track.events[index].time += inMoveTime }
        track.sort()
    }
    return noErr
}

/// Takes out the events from a time to another.
@discardableResult
public func MusicTrackClear(_ inTrack: MusicTrack, _ inStartTime: MusicTimeStamp, _ inEndTime: MusicTimeStamp) -> OSStatus {
    guard inStartTime < inEndTime else { return kAudio_ParamError }
    track(inTrack).clear(inStartTime, inEndTime)
    return noErr
}

/// Takes out the time between two, and the events in it.
@discardableResult
public func MusicTrackCut(_ inTrack: MusicTrack, _ inStartTime: MusicTimeStamp, _ inEndTime: MusicTimeStamp) -> OSStatus {
    guard inStartTime < inEndTime else { return kAudio_ParamError }
    track(inTrack).clear(inStartTime, inEndTime)
    track(inTrack).shift(from: inEndTime, by: inStartTime - inEndTime)
    return noErr
}

/// Copies of a track's events from a time to another, as from a third.
private func copies(_ source: MusicTrackObject, _ start: MusicTimeStamp, _ end: MusicTimeStamp, _ time: MusicTimeStamp) -> [MusicEvent] {
    source.sequence.lock.withLock { source.events[source.indices(start, end)].map { $0.copy(at: $0.time - start + time) } }
}

/// Puts a part of a track into another, moving what's there after it.
@discardableResult
public func MusicTrackCopyInsert(
    _ inSourceTrack: MusicTrack,
    _ inSourceStartTime: MusicTimeStamp,
    _ inSourceEndTime: MusicTimeStamp,
    _ inDestTrack: MusicTrack,
    _ inDestInsertTime: MusicTimeStamp
) -> OSStatus {
    guard inSourceStartTime < inSourceEndTime else { return kAudio_ParamError }
    let events = copies(track(inSourceTrack), inSourceStartTime, inSourceEndTime, inDestInsertTime)
    let destination = track(inDestTrack)
    destination.shift(from: inDestInsertTime, by: inSourceEndTime - inSourceStartTime)
    for event in events { destination.insert(event) }
    return noErr
}

/// Puts a part of a track into another, among what's there.
@discardableResult
public func MusicTrackMerge(
    _ inSourceTrack: MusicTrack,
    _ inSourceStartTime: MusicTimeStamp,
    _ inSourceEndTime: MusicTimeStamp,
    _ inDestTrack: MusicTrack,
    _ inDestInsertTime: MusicTimeStamp
) -> OSStatus {
    guard inSourceStartTime < inSourceEndTime else { return kAudio_ParamError }
    let destination = track(inDestTrack)
    for event in copies(track(inSourceTrack), inSourceStartTime, inSourceEndTime, inDestInsertTime) { destination.insert(event) }
    return noErr
}

// MARK: - Adding events

@discardableResult
public func MusicTrackNewMIDINoteEvent(
    _ inTrack: MusicTrack, _ inTimeStamp: MusicTimeStamp, _ inMessage: UnsafePointer<MIDINoteMessage>
) -> OSStatus {
    track(inTrack).add(inTimeStamp, kMusicEventType_MIDINoteMessage, inMessage)
}

@discardableResult
public func MusicTrackNewMIDIChannelEvent(
    _ inTrack: MusicTrack, _ inTimeStamp: MusicTimeStamp, _ inMessage: UnsafePointer<MIDIChannelMessage>
) -> OSStatus {
    track(inTrack).add(inTimeStamp, kMusicEventType_MIDIChannelMessage, inMessage)
}

/// Adds bytes of MIDI, as a system-exclusive message's.
@discardableResult
public func MusicTrackNewMIDIRawDataEvent(
    _ inTrack: MusicTrack, _ inTimeStamp: MusicTimeStamp, _ inRawData: UnsafePointer<MIDIRawData>
) -> OSStatus {
    track(inTrack).add(inTimeStamp, kMusicEventType_MIDIRawData, inRawData)
}

@discardableResult
public func MusicTrackNewExtendedNoteEvent(
    _ inTrack: MusicTrack, _ inTimeStamp: MusicTimeStamp, _ inInfo: UnsafePointer<ExtendedNoteOnEvent>
) -> OSStatus {
    track(inTrack).add(inTimeStamp, kMusicEventType_ExtendedNote, inInfo)
}

@discardableResult
public func MusicTrackNewParameterEvent(
    _ inTrack: MusicTrack, _ inTimeStamp: MusicTimeStamp, _ inInfo: UnsafePointer<ParameterEvent>
) -> OSStatus {
    track(inTrack).add(inTimeStamp, kMusicEventType_Parameter, inInfo)
}

/// Adds a change of tempo, in the tempo track only.
@discardableResult
public func MusicTrackNewExtendedTempoEvent(_ inTrack: MusicTrack, _ inTimeStamp: MusicTimeStamp, _ inBPM: Float64) -> OSStatus {
    var tempo = inBPM
    return track(inTrack).add(inTimeStamp, kMusicEventType_ExtendedTempo, &tempo)
}

/// Adds an event of MIDI files' own: a name, a time signature.
@discardableResult
public func MusicTrackNewMetaEvent(
    _ inTrack: MusicTrack, _ inTimeStamp: MusicTimeStamp, _ inMetaEvent: UnsafePointer<MIDIMetaEvent>
) -> OSStatus {
    track(inTrack).add(inTimeStamp, kMusicEventType_Meta, inMetaEvent)
}

/// Adds data for the sequence's callback.
@discardableResult
public func MusicTrackNewUserEvent(
    _ inTrack: MusicTrack, _ inTimeStamp: MusicTimeStamp, _ inUserData: UnsafePointer<MusicEventUserData>
) -> OSStatus {
    track(inTrack).add(inTimeStamp, kMusicEventType_User, inUserData)
}

@discardableResult
public func MusicTrackNewAUPresetEvent(
    _ inTrack: MusicTrack, _ inTimeStamp: MusicTimeStamp, _ inPresetEvent: UnsafePointer<AUPresetEvent>
) -> OSStatus {
    track(inTrack).add(inTimeStamp, kMusicEventType_AUPreset, inPresetEvent)
}

// MARK: - Iterators

/// A place in a track: at an event, or past the last.
private final class MusicIterator {

    let track: MusicTrackObject
    private var event: MusicEvent?
    private var place: Int

    init(_ track: MusicTrackObject) {
        self.track = track
        event = track.events.first
        place = 0
    }

    static func from(_ reference: MusicEventIterator) -> MusicIterator {
        Unmanaged<MusicIterator>.fromOpaque(UnsafeRawPointer(reference)).takeUnretainedValue()
    }

    func withLock<T>(_ body: (MusicIterator) -> T) -> T { track.sequence.lock.withLock { body(self) } }

    /// Where its event is now, which others may have moved.
    var index: Int {
        guard let event else { return track.events.count }
        if place < track.events.count, track.events[place] === event { return place }
        place = track.events.firstIndex { $0 === event } ?? track.events.count
        return place
    }

    var current: MusicEvent? { index < track.events.count ? track.events[index] : nil }

    func go(to index: Int) {
        place = index
        event = index < track.events.count ? track.events[index] : nil
    }
}

/// An iterator at a track's first event.
@discardableResult
public func NewMusicEventIterator(_ inTrack: MusicTrack, _ outIterator: UnsafeMutablePointer<MusicEventIterator?>) -> OSStatus {
    outIterator.pointee = MusicEventIterator(Unmanaged.passRetained(MusicIterator(track(inTrack))).toOpaque())
    return noErr
}

@discardableResult
public func DisposeMusicEventIterator(_ inIterator: MusicEventIterator) -> OSStatus {
    Unmanaged.passUnretained(MusicIterator.from(inIterator)).release()
    return noErr
}

/// Goes to the first event at a time or after it, or past the last.
@discardableResult
public func MusicEventIteratorSeek(_ inIterator: MusicEventIterator, _ inTimeStamp: MusicTimeStamp) -> OSStatus {
    MusicIterator.from(inIterator).withLock { $0.go(to: $0.track.index(from: inTimeStamp)) }
    return noErr
}

/// Goes on an event, which past the last is past it:
/// `kAudioToolboxErr_EndOfTrack` from there.
@discardableResult
public func MusicEventIteratorNextEvent(_ inIterator: MusicEventIterator) -> OSStatus {
    MusicIterator.from(inIterator).withLock {
        guard $0.current != nil else { return kAudioToolboxErr_EndOfTrack }
        $0.go(to: $0.index + 1)
        return noErr
    }
}

@discardableResult
public func MusicEventIteratorPreviousEvent(_ inIterator: MusicEventIterator) -> OSStatus {
    MusicIterator.from(inIterator).withLock {
        guard $0.index > 0 else { return kAudioToolboxErr_StartOfTrack }
        $0.go(to: $0.index - 1)
        return noErr
    }
}

/// The event an iterator's at. Its data is the track's, until it's changed.
@discardableResult
public func MusicEventIteratorGetEventInfo(
    _ inIterator: MusicEventIterator,
    _ outTimeStamp: UnsafeMutablePointer<MusicTimeStamp>,
    _ outEventType: UnsafeMutablePointer<MusicEventType>,
    _ outEventData: UnsafeMutablePointer<UnsafeRawPointer?>,
    _ outEventDataSize: UnsafeMutablePointer<UInt32>
) -> OSStatus {
    MusicIterator.from(inIterator).withLock {
        guard let event = $0.current else { return kAudioToolboxErr_EndOfTrack }
        outTimeStamp.pointee = event.time
        outEventType.pointee = event.type
        outEventData.pointee = UnsafeRawPointer(event.data)
        outEventDataSize.pointee = UInt32(event.size)
        return noErr
    }
}

/// Makes the event at an iterator another, at the same time.
@discardableResult
public func MusicEventIteratorSetEventInfo(
    _ inIterator: MusicEventIterator,
    _ inEventType: MusicEventType,
    _ inEventData: UnsafeRawPointer
) -> OSStatus {
    MusicIterator.from(inIterator).withLock {
        guard let event = $0.current else { return kAudioToolboxErr_EndOfTrack }
        guard inEventType != kMusicEventType_ExtendedTempo || $0.track.isTempo else { return kAudioToolboxErr_IllegalTrackDestination }
        return event.set(inEventType, inEventData)
    }
}

/// Moves the event at an iterator, which then goes to the one after where
/// it was. Past the last, this is nothing.
@discardableResult
public func MusicEventIteratorSetEventTime(_ inIterator: MusicEventIterator, _ inTimeStamp: MusicTimeStamp) -> OSStatus {
    MusicIterator.from(inIterator).withLock {
        guard let event = $0.current else { return }
        let index = $0.index
        $0.track.events.remove(at: index)
        $0.go(to: index)
        event.time = inTimeStamp
        $0.track.insert(event)
    }
    return noErr
}

/// Takes out the event at an iterator, which goes to the next.
@discardableResult
public func MusicEventIteratorDeleteEvent(_ inIterator: MusicEventIterator) -> OSStatus {
    MusicIterator.from(inIterator).withLock {
        guard $0.current != nil else { return }
        let index = $0.index
        $0.track.events.remove(at: index)
        $0.go(to: index)
    }
    return noErr
}

@discardableResult
public func MusicEventIteratorHasPreviousEvent(
    _ inIterator: MusicEventIterator, _ outHasPrevEvent: UnsafeMutablePointer<DarwinBoolean>
) -> OSStatus {
    outHasPrevEvent.pointee = DarwinBoolean(MusicIterator.from(inIterator).withLock { $0.index > 0 })
    return noErr
}

@discardableResult
public func MusicEventIteratorHasNextEvent(
    _ inIterator: MusicEventIterator, _ outHasNextEvent: UnsafeMutablePointer<DarwinBoolean>
) -> OSStatus {
    outHasNextEvent.pointee = DarwinBoolean(MusicIterator.from(inIterator).withLock { $0.index + 1 < $0.track.events.count })
    return noErr
}

@discardableResult
public func MusicEventIteratorHasCurrentEvent(
    _ inIterator: MusicEventIterator, _ outHasCurEvent: UnsafeMutablePointer<DarwinBoolean>
) -> OSStatus {
    outHasCurEvent.pointee = DarwinBoolean(MusicIterator.from(inIterator).withLock { $0.current != nil })
    return noErr
}
