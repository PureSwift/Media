import Foundation

public typealias MIDIChannelNumber = UInt8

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

    // Darwin packets are packed to four-byte alignment, including the
    // first timestamp at byte four in a MIDIPacketList.
    private var time: (UInt32, UInt32) = (0, 0)
    public var timeStamp: MIDITimeStamp {
        get { UInt64(time.0) | UInt64(time.1) << 32 }
        set { time = (UInt32(truncatingIfNeeded: newValue), UInt32(newValue >> 32)) }
    }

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

/// Variable-length packets. Darwin rounds to a four-byte boundary on ARM
/// and places the next packet immediately after the bytes on Intel.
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
    let raw = UnsafeRawPointer(pkt)
    let length = raw.loadUnaligned(fromByteOffset: 8, as: UInt16.self)
    let end = UnsafeMutableRawPointer(mutating: raw + 10 + Int(length))
    #if arch(arm) || arch(arm64)
    return end.alignedUp(toMultipleOf: 4).assumingMemoryBound(to: MIDIPacket.self)
    #else
    return end.assumingMemoryBound(to: MIDIPacket.self)
    #endif
}

/// Universal MIDI Packets at a time: up to 64 words of them, or more in
/// memory past it.
public struct MIDIEventPacket: Sendable {

    // Darwin packets are packed to four-byte alignment, including the
    // first timestamp at byte four in a MIDIPacketList.
    private var time: (UInt32, UInt32) = (0, 0)
    public var timeStamp: MIDITimeStamp {
        get { UInt64(time.0) | UInt64(time.1) << 32 }
        set { time = (UInt32(truncatingIfNeeded: newValue), UInt32(newValue >> 32)) }
    }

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

    private var protocolID: Int32
    public var `protocol`: MIDIProtocolID {
        get { MIDIProtocolID(rawValue: protocolID) ?? ._1_0 }
        set { protocolID = newValue.rawValue }
    }

    public var numPackets: UInt32

    public var packet: MIDIEventPacket

    public init() {
        protocolID = MIDIProtocolID._1_0.rawValue
        numPackets = 0
        packet = MIDIEventPacket()
    }

    public init(protocol: MIDIProtocolID, numPackets: UInt32, packet: MIDIEventPacket) {
        protocolID = `protocol`.rawValue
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

@discardableResult
public func MIDIPacketListInit(_ list: UnsafeMutablePointer<MIDIPacketList>) -> UnsafeMutablePointer<MIDIPacket> {
    list.pointee.numPackets = 0
    return (UnsafeMutableRawPointer(list) + 4).assumingMemoryBound(to: MIDIPacket.self)
}

/// Append without changing the list on failure. Equal-time non-SysEx messages
/// can share a packet, provided the combined length fits its 16-bit field.
@discardableResult
public func MIDIPacketListAdd(
    _ list: UnsafeMutablePointer<MIDIPacketList>, _ listSize: Int, _ current: UnsafeMutablePointer<MIDIPacket>,
    _ time: MIDITimeStamp, _ count: Int, _ data: UnsafePointer<UInt8>
) -> UnsafeMutablePointer<MIDIPacket>? {
    guard listSize >= 14, count >= 0, count <= UInt16.max else { return nil }
    if count == 0 { return current }
    let base = UnsafeMutableRawPointer(list)
    var offset = base.distance(to: UnsafeMutableRawPointer(current))
    guard offset >= 4, offset <= listSize - 10 else { return nil }
    if list.pointee.numPackets == 0 {
        guard offset == 4 else { return nil }
    } else {
        let previous = base.loadUnaligned(fromByteOffset: offset, as: UInt64.self)
        guard time >= previous else { return nil }
        let length = Int(base.loadUnaligned(fromByteOffset: offset + 8, as: UInt16.self))
        guard length <= listSize - offset - 10 else { return nil }
        let end = offset + 10 + length
        if previous == time, length > 0, base.load(fromByteOffset: offset + 10, as: UInt8.self) != 0xf0,
           data.pointee != 0xf0, count + length <= UInt16.max {
            guard count <= listSize - end else { return nil }
            (base + end).copyMemory(from: data, byteCount: count)
            base.storeBytes(of: UInt16(length + count), toByteOffset: offset + 8, as: UInt16.self)
            return current
        }
        guard end <= Int.max - 3 else { return nil }
        #if arch(arm) || arch(arm64)
        offset = (end + 3) & ~3
        #else
        offset = end
        #endif
    }
    guard count <= listSize - offset - 10, list.pointee.numPackets < UInt32.max else { return nil }
    let packet = (base + offset).assumingMemoryBound(to: MIDIPacket.self)
    base.storeBytes(of: time, toByteOffset: offset, as: UInt64.self)
    base.storeBytes(of: UInt16(count), toByteOffset: offset + 8, as: UInt16.self)
    (base + offset + 10).copyMemory(from: data, byteCount: count)
    list.pointee.numPackets += 1
    return packet
}

@discardableResult
public func MIDIEventListInit(_ list: UnsafeMutablePointer<MIDIEventList>, _ protocolID: MIDIProtocolID) -> UnsafeMutablePointer<MIDIEventPacket> {
    list.pointee.protocol = protocolID
    list.pointee.numPackets = 0
    return (UnsafeMutableRawPointer(list) + 8).assumingMemoryBound(to: MIDIEventPacket.self)
}

@discardableResult
public func MIDIEventListAdd(
    _ list: UnsafeMutablePointer<MIDIEventList>, _ listSize: Int, _ current: UnsafeMutablePointer<MIDIEventPacket>,
    _ time: MIDITimeStamp, _ count: Int, _ words: UnsafePointer<UInt32>
) -> UnsafeMutablePointer<MIDIEventPacket>? {
    guard listSize >= 20, count > 0, count <= UInt32.max else { return nil }
    let base = UnsafeMutableRawPointer(list)
    var offset = base.distance(to: UnsafeMutableRawPointer(current))
    guard offset >= 8, offset % 4 == 0, offset <= listSize - 12 else { return nil }
    if list.pointee.numPackets == 0 {
        guard offset == 8 else { return nil }
    } else {
        let length = Int(current.pointee.wordCount)
        guard length <= (listSize - offset - 12) / 4 else { return nil }
        offset += 12 + length * 4
        if current.pointee.timeStamp == time {
            guard count <= (listSize - offset) / 4, count <= Int(UInt32.max) - length else { return nil }
            (base + offset).copyMemory(from: words, byteCount: count * 4)
            current.pointee.wordCount += UInt32(count)
            return current
        }
    }
    guard count <= (listSize - offset - 12) / 4, list.pointee.numPackets < UInt32.max else { return nil }
    let packet = (base + offset).assumingMemoryBound(to: MIDIEventPacket.self)
    packet.pointee.timeStamp = time
    packet.pointee.wordCount = UInt32(count)
    (base + offset + 12).copyMemory(from: words, byteCount: count * 4)
    list.pointee.numPackets += 1
    return packet
}
