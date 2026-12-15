import CoreAudioTypes
import Foundation

/// The events scheduled for an audio unit, until the render they're in.
final class AURenderEventQueue: @unchecked Sendable {

    private let lock = NSLock()
    /// In order of time, and of scheduling for those of the same.
    private var events: [(time: AUEventSampleTime, isImmediate: Bool, event: UnsafeMutablePointer<AURenderEvent>)] = []

    deinit { removeAll() }

    /// How far into the next render a time that's immediate is.
    static func offset(of time: AUEventSampleTime) -> Int64? {
        time >= AUEventSampleTimeImmediate && time < AUEventSampleTimeImmediate + 1 << 32 ? time - AUEventSampleTimeImmediate : nil
    }

    private func add(_ event: UnsafeMutablePointer<AURenderEvent>, at time: AUEventSampleTime) {
        let offset = Self.offset(of: time)
        lock.withLock { events.append((offset ?? time, offset != nil, event)) }
    }

    func add(_ event: AURenderEvent, at time: AUEventSampleTime) {
        let pointer = Self.allocate(0)
        pointer.pointee = event
        add(pointer, at: time)
    }

    private static func allocate(_ size: Int) -> UnsafeMutablePointer<AURenderEvent> {
        let size = max(size, MemoryLayout<AURenderEvent>.stride)
        let raw = UnsafeMutableRawPointer.allocate(byteCount: size, alignment: 16)
        raw.initializeMemory(as: UInt8.self, repeating: 0, count: size)
        return raw.assumingMemoryBound(to: AURenderEvent.self)
    }

    /// An event to each message, whose bytes may be more than the struct
    /// has room for.
    func addMIDI(_ bytes: UnsafeBufferPointer<UInt8>, cable: UInt8, at time: AUEventSampleTime) {
        for message in Self.messages(bytes) {
            var event = AUMIDIEvent()
            event.eventType = message[0] == 0xF0 ? .midiSysEx : .MIDI
            event.length = UInt16(clamping: message.count)
            event.cable = cable
            let data = MemoryLayout<AUMIDIEvent>.offset(of: \.data)!
            let pointer = Self.allocate(data + message.count)
            pointer.pointee = AURenderEvent(MIDI: event)
            message.withUnsafeBytes { (UnsafeMutableRawPointer(pointer) + data).copyMemory(from: $0.baseAddress!, byteCount: $0.count) }
            add(pointer, at: time)
        }
    }

    func addList(_ list: UnsafePointer<MIDIEventList>, cable: UInt8, at time: AUEventSampleTime) {
        // The packets are as long as their words.
        let first = UnsafeRawPointer(list) + MemoryLayout<MIDIEventList>.offset(of: \.packet)!
        var packet = first.assumingMemoryBound(to: MIDIEventPacket.self)
        for _ in 0..<list.pointee.numPackets { packet = UnsafePointer(MIDIEventPacketNext(packet)) }
        let size = UnsafeRawPointer(packet) - UnsafeRawPointer(list)
        let offset = MemoryLayout<AUMIDIEventList>.offset(of: \.eventList)!
        // Room for the struct's own packet, which is read whole.
        let pointer = Self.allocate(max(offset + size, MemoryLayout<AUMIDIEventList>.size))
        let raw = UnsafeMutableRawPointer(pointer)
        raw.storeBytes(of: AURenderEventType.midiEventList.rawValue, toByteOffset: MemoryLayout<AUMIDIEventList>.offset(of: \.eventType)!, as: UInt8.self)
        raw.storeBytes(of: cable, toByteOffset: MemoryLayout<AUMIDIEventList>.offset(of: \.cable)!, as: UInt8.self)
        (raw + offset).copyMemory(from: list, byteCount: size)
        add(pointer, at: time)
    }

    func removeAll() {
        let all = lock.withLock {
            defer { events = [] }
            return events
        }
        for (_, _, event) in all { UnsafeMutableRawPointer(event).deallocate() }
    }

    /// Those of a render's frames, and those whose time has gone, linked in
    /// order. They're the caller's to free.
    func take(from start: AUEventSampleTime, frames: AUAudioFrameCount) -> UnsafeMutablePointer<AURenderEvent>? {
        let end = start + AUEventSampleTime(frames)
        var due: [(time: AUEventSampleTime, event: UnsafeMutablePointer<AURenderEvent>)] = []
        lock.withLock {
            events.removeAll { time, isImmediate, event in
                let time = isImmediate ? start + min(time, max(AUEventSampleTime(frames) - 1, 0)) : time
                guard time < end else { return false }
                due.append((time, event))
                return true
            }
        }
        let sorted = due.enumerated().sorted { ($0.element.time, $0.offset) < ($1.element.time, $1.offset) }.map(\.element)
        for (index, (time, event)) in sorted.enumerated() {
            // Only the header's: an event may be longer than the struct.
            let header = UnsafeMutableRawPointer(event)
            header.storeBytes(of: index + 1 < sorted.count ? UnsafeMutableRawPointer(sorted[index + 1].event) : nil, as: UnsafeMutableRawPointer?.self)
            header.storeBytes(of: time, toByteOffset: MemoryLayout<AURenderEventHeader>.offset(of: \.eventSampleTime)!, as: AUEventSampleTime.self)
        }
        return sorted.first?.event
    }

    static func free(_ first: UnsafeMutablePointer<AURenderEvent>?) {
        var event = first
        while let current = event {
            event = UnsafeRawPointer(current).load(as: UnsafeMutablePointer<AURenderEvent>?.self)
            UnsafeMutableRawPointer(current).deallocate()
        }
    }

    /// The messages in some bytes, a system exclusive one whole.
    static func messages(_ bytes: UnsafeBufferPointer<UInt8>) -> [[UInt8]] {
        var messages: [[UInt8]] = []
        var index = 0
        var status: UInt8 = 0
        while index < bytes.count {
            var message: [UInt8] = []
            if bytes[index] == 0xF0 {
                let end = bytes[index...].firstIndex(of: 0xF7) ?? bytes.count - 1
                messages.append(Array(bytes[index...end]))
                index = end + 1
                continue
            }
            if bytes[index] >= 0x80 {
                status = bytes[index]
                index += 1
            } else if status < 0x80 {
                // Data with nothing to say what it's of.
                index += 1
                continue
            }
            message.append(status)
            let length = switch status {
            case 0xC0..<0xE0, 0xF1, 0xF3: 1
            case 0xF4...0xFF: 0
            default: 2
            }
            while message.count <= length, index < bytes.count, bytes[index] < 0x80 {
                message.append(bytes[index])
                index += 1
            }
            if status >= 0xF0 { status = 0 }
            messages.append(message)
        }
        return messages
    }
}
