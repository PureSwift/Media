import Foundation

/// An ALSA sequencer client and its available ports.
public struct MIDIDevice: Sendable {
    /// Identifies this device in the current session.
    public let id: UInt8
    public let name: String
    /// The Linux hardware path, when ALSA associates the client with a sound
    /// card. A USB device can have a different path when moved to another port.
    public let persistentIdentifier: String?
    public let sources: [MIDISource]
    public let destinations: [MIDIDestination]
}

public extension MIDIClient {
    /// Monotonic host time in nanoseconds, for scheduling MIDI messages.
    static var hostTime: UInt64 { DispatchTime.now().uptimeNanoseconds }

    static var devices: [MIDIDevice] {
        #if os(Linux)
        return ALSAMIDIDirectory.shared.snapshot()
        #else
        return []
        #endif
    }

    /// Yields an initial snapshot and subsequent device and port changes.
    static func deviceChanges() -> AsyncStream<[MIDIDevice]> {
        #if os(Linux)
        return ALSAMIDIDirectory.shared.changes()
        #else
        return AsyncStream { $0.yield([]); $0.finish() }
        #endif
    }
}
