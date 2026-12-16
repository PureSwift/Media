/// The channel-voice protocol carried in a Universal MIDI Packet stream.
public enum MIDIProtocolVersion: UInt32, Sendable {
    case midi1 = 1
    case midi2 = 2
}

/// One complete Universal MIDI Packet, represented as host-order words.
/// A zero timestamp requests immediate delivery.
public struct MIDIUniversalPacket: Equatable, Sendable {
    public let words: [UInt32]
    public let timeStamp: UInt64

    public init(words: [UInt32], timeStamp: UInt64 = 0) throws {
        guard let first = words.first, words.count == Self.wordCount(firstWord: first) else {
            throw MIDIError.invalidLength
        }
        self.words = words
        self.timeStamp = timeStamp
    }

    /// The number of words in a packet, including its first word.
    public static func wordCount(firstWord: UInt32) -> Int {
        switch firstWord >> 28 {
        case 0, 1, 2, 6, 7: return 1
        case 3, 4, 8, 9, 10: return 2
        case 11, 12: return 3
        default: return 4
        }
    }

    public static func noteOn(_ note: UInt8, velocity: UInt16, channel: UInt8 = 0,
                              group: UInt8 = 0, timeStamp: UInt64 = 0) throws -> Self {
        guard channel < 16 else { throw MIDIError.invalidChannel }
        guard note < 128, group < 16 else { throw MIDIError.invalidData }
        let header = 0x4090_0000 | UInt32(group) << 24 | UInt32(channel) << 16 | UInt32(note) << 8
        return try Self(words: [header, UInt32(velocity) << 16], timeStamp: timeStamp)
    }
}
