import MIDI

public typealias MIDIReceiveBlock = @Sendable (UnsafePointer<MIDIEventList>, UnsafeMutableRawPointer?) -> Void

extension MIDIProtocolID {
    var version: MIDIProtocolVersion { self == ._1_0 ? .midi1 : .midi2 }
}

func decodeEvents(_ events: UnsafePointer<MIDIEventList>) throws -> (MIDIProtocolVersion, [MIDIUniversalPacket]) {
    let base = UnsafeRawPointer(events)
    guard let kind = MIDIProtocolID(rawValue: base.load(as: Int32.self)) else { throw MIDIError.invalidData }
    var packets: [MIDIUniversalPacket] = []
    var packet = base + 8
    for _ in 0..<events.pointee.numPackets {
        let time = packet.loadUnaligned(as: UInt64.self)
        guard let count = Int(exactly: packet.load(fromByteOffset: 8, as: UInt32.self)), count <= Int.max / 4 else {
            throw MIDIError.invalidLength
        }
        let words = (packet + 12).assumingMemoryBound(to: UInt32.self)
        var cursor = 0
        while cursor < count {
            let width = MIDIUniversalPacket.wordCount(firstWord: words[cursor])
            guard width <= count - cursor else { throw MIDIError.invalidLength }
            let message = Array(UnsafeBufferPointer(start: words + cursor, count: width))
            packets.append(try MIDIUniversalPacket(words: message, timeStamp: time))
            cursor += width
        }
        packet += 12 + count * 4
    }
    return (kind.version, packets)
}

func withEventList(_ version: MIDIProtocolVersion, _ packets: [MIDIUniversalPacket],
                   _ body: (UnsafePointer<MIDIEventList>) -> Void) {
    let size = packets.reduce(8) { $0 + 12 + $1.words.count * 4 }
    let bytes = UnsafeMutableRawPointer.allocate(byteCount: max(size, MemoryLayout<MIDIEventList>.stride), alignment: 8)
    defer { bytes.deallocate() }
    let list = bytes.bindMemory(to: MIDIEventList.self, capacity: 1)
    list.initialize(to: MIDIEventList())
    var current = MIDIEventListInit(list, version == .midi1 ? ._1_0 : ._2_0)
    for packet in packets {
        let next = packet.words.withUnsafeBufferPointer {
            MIDIEventListAdd(list, size, current, packet.timeStamp, $0.count, $0.baseAddress!)
        }
        guard let next else { return }
        current = next
    }
    body(UnsafePointer(list))
}
