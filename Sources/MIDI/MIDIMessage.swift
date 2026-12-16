/// A MIDI 1 byte stream with a host timestamp. Zero means immediate delivery.
/// Raw packets may contain multiple messages or a fragment of a SysEx message.
public struct MIDIMessage: Equatable, Sendable {
    public let bytes: [UInt8]
    public let timeStamp: UInt64

    public init(bytes: [UInt8], timeStamp: UInt64 = 0) throws {
        guard !bytes.isEmpty, bytes.count <= UInt16.max else { throw MIDIError.invalidLength }
        self.bytes = bytes
        self.timeStamp = timeStamp
    }

    private init(_ status: UInt8, _ channel: UInt8, _ data: [UInt8], _ time: UInt64) throws {
        guard channel < 16 else { throw MIDIError.invalidChannel }
        guard data.allSatisfy({ $0 < 128 }) else { throw MIDIError.invalidData }
        try self.init(bytes: [status | channel] + data, timeStamp: time)
    }

    public static func systemExclusive(_ data: [UInt8], timeStamp: UInt64 = 0) throws -> Self {
        guard data.allSatisfy({ $0 < 128 }) else { throw MIDIError.invalidData }
        return try Self(bytes: [0xf0] + data + [0xf7], timeStamp: timeStamp)
    }

    public static func timingClock(timeStamp: UInt64 = 0) -> Self {
        Self(bytes: [0xf8], validatedTimeStamp: timeStamp)
    }

    private init(bytes: [UInt8], validatedTimeStamp: UInt64) {
        self.bytes = bytes
        self.timeStamp = validatedTimeStamp
    }

    public static func noteOn(_ note: UInt8, velocity: UInt8, channel: UInt8 = 0, timeStamp: UInt64 = 0) throws -> Self {
        try Self(0x90, channel, [note, velocity], timeStamp)
    }

    public static func noteOff(_ note: UInt8, velocity: UInt8 = 0, channel: UInt8 = 0, timeStamp: UInt64 = 0) throws -> Self {
        try Self(0x80, channel, [note, velocity], timeStamp)
    }

    public static func controlChange(_ controller: UInt8, value: UInt8, channel: UInt8 = 0, timeStamp: UInt64 = 0) throws -> Self {
        try Self(0xb0, channel, [controller, value], timeStamp)
    }

    public static func programChange(_ program: UInt8, channel: UInt8 = 0, timeStamp: UInt64 = 0) throws -> Self {
        try Self(0xc0, channel, [program], timeStamp)
    }
}

public enum MIDIError: Error, Equatable, Sendable {
    case invalidChannel, invalidData, invalidLength, closed, notConnected
    case invalidEndpoint, transportUnavailable, protocolMismatch
}
