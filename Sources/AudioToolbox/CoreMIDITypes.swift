// What AudioToolbox's functions take of CoreMIDI, which Linux has none of:
// its packets, laid out as Apple's, and its objects' references.

import CoreAudioTypes
import Foundation

/// An object of CoreMIDI's. There are none here to refer to.
public typealias MIDIObjectRef = UInt32

/// A place MIDI comes from or goes to.
public typealias MIDIEndpointRef = MIDIObjectRef

/// A time, in the host's units.
public typealias MIDITimeStamp = UInt64

/// MIDI 1's messages or MIDI 2's, in Universal MIDI Packets.
public enum MIDIProtocolID: Int32, Sendable {
    case _1_0 = 1
    case _2_0 = 2
}

/// Messages at a time: up to 256 bytes of them, or more in memory past it.
public struct MIDIPacket: Sendable {

    public var timeStamp: MIDITimeStamp

    public var length: UInt16

    public var data: (
        UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
        UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
        UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
        UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
        UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
        UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
        UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
        UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
        UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
        UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
        UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
        UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
        UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
        UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
        UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
        UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8
    )

    public init() {
        timeStamp = 0
        length = 0
        data = (
            0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
            0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
            0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
            0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
            0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
            0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
            0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
            0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
            0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
            0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
            0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
            0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
            0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
            0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
            0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
            0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
        )
    }
}

/// Packets one after another, each where the last one's bytes end, at the
/// next four.
public struct MIDIPacketList: Sendable {

    public var numPackets: UInt32

    public var packet: MIDIPacket

    public init() {
        numPackets = 0
        packet = MIDIPacket()
    }

    public init(numPackets: UInt32, packet: MIDIPacket) {
        self.numPackets = numPackets
        self.packet = packet
    }
}

/// The packet after this one in its list.
public func MIDIPacketNext(_ pkt: UnsafePointer<MIDIPacket>) -> UnsafeMutablePointer<MIDIPacket> {
    let end = UnsafeRawPointer(pkt) + MemoryLayout<MIDIPacket>.offset(of: \.data)! + Int(pkt.pointee.length)
    let alignment = MemoryLayout<MIDIPacket>.alignment
    return UnsafeMutableRawPointer(mutating: end.alignedUp(toMultipleOf: alignment)).assumingMemoryBound(to: MIDIPacket.self)
}

/// Universal MIDI Packets at a time: up to 64 words of them, or more in
/// memory past it.
public struct MIDIEventPacket: Sendable {

    public var timeStamp: MIDITimeStamp

    public var wordCount: UInt32

    public var words: (
        UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32,
        UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32,
        UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32,
        UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32,
        UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32,
        UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32,
        UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32,
        UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32
    )

    public init() {
        timeStamp = 0
        wordCount = 0
        words = (
            0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
            0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
            0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
            0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
        )
    }
}

/// Packets of words one after another, each where the last one's end.
public struct MIDIEventList: Sendable {

    public var `protocol`: MIDIProtocolID

    public var numPackets: UInt32

    public var packet: MIDIEventPacket

    public init() {
        self.protocol = ._1_0
        numPackets = 0
        packet = MIDIEventPacket()
    }

    public init(protocol: MIDIProtocolID, numPackets: UInt32, packet: MIDIEventPacket) {
        self.protocol = `protocol`
        self.numPackets = numPackets
        self.packet = packet
    }
}

/// The packet after this one in its list.
public func MIDIEventPacketNext(_ pkt: UnsafePointer<MIDIEventPacket>) -> UnsafeMutablePointer<MIDIEventPacket> {
    let end = UnsafeRawPointer(pkt) + MemoryLayout<MIDIEventPacket>.offset(of: \.words)! + Int(pkt.pointee.wordCount) * 4
    return UnsafeMutableRawPointer(mutating: end.alignedUp(toMultipleOf: MemoryLayout<MIDIEventPacket>.alignment))
        .assumingMemoryBound(to: MIDIEventPacket.self)
}

/// A profile of MIDI-CI's: its five bytes, and its name.
public final class MIDICIProfile: NSObject, @unchecked Sendable {

    public let profileID: Data

    public let name: String

    public init(data: Data) {
        profileID = data
        name = ""
    }

    public init(data: Data, name inName: String) {
        profileID = data
        name = inName
    }
}

/// Which profiles a channel has on, and which off.
public final class MIDICIProfileState: NSObject, @unchecked Sendable {

    public let midiChannel: MIDIChannelNumber

    public let enabledProfiles: [MIDICIProfile]

    public let disabledProfiles: [MIDICIProfile]

    public init(channel midiChannelNum: MIDIChannelNumber, enabledProfiles enabled: [MIDICIProfile], disabledProfiles disabled: [MIDICIProfile]) {
        midiChannel = midiChannelNum
        enabledProfiles = enabled
        disabledProfiles = disabled
    }

    public convenience init(enabledProfiles enabled: [MIDICIProfile], disabledProfiles disabled: [MIDICIProfile]) {
        self.init(channel: 0, enabledProfiles: enabled, disabledProfiles: disabled)
    }
}
