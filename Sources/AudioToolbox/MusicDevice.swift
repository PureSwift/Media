import CoreAudioTypes
import Foundation

// A music device is a component that's played: there are none here but
// those a process registers.

/// Sends a music device a MIDI message.
@discardableResult
public func MusicDeviceMIDIEvent(
    _ inUnit: MusicDeviceComponent,
    _ inStatus: UInt32,
    _ inData1: UInt32,
    _ inData2: UInt32,
    _ inOffsetSampleFrame: UInt32
) -> OSStatus {
    ComponentInstance.from(inUnit).midiEvent(inStatus, inData1, inData2, offset: inOffsetSampleFrame)
}

/// Sends a music device packets of MIDI.
@discardableResult
public func MusicDeviceMIDIEventList(
    _ inUnit: MusicDeviceComponent,
    _ inOffsetSampleFrame: UInt32,
    _ evtList: UnsafePointer<MIDIEventList>
) -> OSStatus {
    ComponentInstance.from(inUnit).midiEvents(evtList, offset: inOffsetSampleFrame)
}

/// Sends a music device a system-exclusive message, from F0 to F7.
@discardableResult
public func MusicDeviceSysEx(_ inUnit: MusicDeviceComponent, _ inData: UnsafePointer<UInt8>, _ inLength: UInt32) -> OSStatus {
    ComponentInstance.from(inUnit).sysEx(inData, inLength)
}

/// Starts a note with more than MIDI says of it, and gives what stops it.
@discardableResult
public func MusicDeviceStartNote(
    _ inUnit: MusicDeviceComponent,
    _ inInstrument: MusicDeviceInstrumentID,
    _ inGroupID: MusicDeviceGroupID,
    _ outNoteInstanceID: UnsafeMutablePointer<NoteInstanceID>,
    _ inOffsetSampleFrame: UInt32,
    _ inParams: UnsafePointer<MusicDeviceNoteParams>
) -> OSStatus {
    ComponentInstance.from(inUnit).startNote(inInstrument, inGroupID, outNoteInstanceID, offset: inOffsetSampleFrame, inParams)
}

@discardableResult
public func MusicDeviceStopNote(
    _ inUnit: MusicDeviceComponent,
    _ inGroupID: MusicDeviceGroupID,
    _ inNoteInstanceID: NoteInstanceID,
    _ inOffsetSampleFrame: UInt32
) -> OSStatus {
    ComponentInstance.from(inUnit).stopNote(inGroupID, inNoteInstanceID, offset: inOffsetSampleFrame)
}
