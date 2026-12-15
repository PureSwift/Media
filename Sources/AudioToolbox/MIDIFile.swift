import CoreAudioTypes
import Foundation

/// Standard MIDI files, as sequences are read from and written to.
enum MIDIFile {

    // MARK: Reading

    /// The chunks of a file, read: each track's messages, by tick.
    final class Reader {

        enum Message {
            case channel([UInt8])
            case meta(UInt8, ArraySlice<UInt8>)
            case exclusive([UInt8])
        }

        struct Track {
            var messages: [(tick: Int, message: Message)] = []
            var end = 0
        }

        private(set) var format = 0
        /// Ticks to a beat, or as seconds are, where it's below 0.
        private(set) var resolution: Int16 = 480
        private(set) var tracks: [Track] = []

        static func read(_ data: Data) -> Reader? {
            let bytes = [UInt8](data)
            guard bytes.count >= 14, bytes.starts(with: "MThd".utf8) else { return nil }
            func integer(_ at: Int, _ count: Int) -> Int { bytes[at..<at + count].reduce(0) { $0 << 8 | Int($1) } }
            let reader = Reader()
            let header = integer(4, 4)
            guard header >= 6 else { return nil }
            reader.format = integer(8, 2)
            reader.resolution = Int16(truncatingIfNeeded: integer(12, 2))
            guard reader.resolution != 0 else { return nil }
            var at = 8 + header
            while at + 8 <= bytes.count {
                let size = integer(at + 4, 4)
                let end = min(at + 8 + size, bytes.count)
                if bytes[at..<at + 4].elementsEqual("MTrk".utf8) {
                    reader.tracks.append(track(bytes[(at + 8)..<end]))
                }
                at = end
            }
            return reader
        }

        private static func track(_ bytes: ArraySlice<UInt8>) -> Track {
            var track = Track()
            var rest = bytes
            var tick = 0
            var status: UInt8 = 0
            func number() -> Int? {
                var value = 0
                for _ in 0..<4 {
                    guard let byte = rest.popFirst() else { return nil }
                    value = value << 7 | Int(byte & 0x7F)
                    if byte & 0x80 == 0 { return value }
                }
                return nil
            }
            func take(_ count: Int) -> ArraySlice<UInt8>? {
                guard rest.count >= count else { return nil }
                defer { rest = rest.dropFirst(count) }
                return rest.prefix(count)
            }
            while let delta = number() {
                tick += delta
                track.end = tick
                guard let first = rest.first else { break }
                if first == 0xFF {
                    rest = rest.dropFirst()
                    guard let type = rest.popFirst(), let count = number(), let data = take(count), type != 0x2F else { break }
                    track.messages.append((tick, .meta(type, data)))
                } else if first == 0xF0 || first == 0xF7 {
                    rest = rest.dropFirst()
                    guard let count = number(), let data = take(count) else { break }
                    // What's after F7 is a message as it is.
                    track.messages.append((tick, .exclusive(first == 0xF0 ? [0xF0] + data : Array(data))))
                } else {
                    // A message like the last leaves its status out.
                    if first & 0x80 != 0 {
                        status = first
                        rest = rest.dropFirst()
                    }
                    guard status & 0x80 != 0, status < 0xF0 else { break }
                    guard let data = take(status & 0xF0 == 0xC0 || status & 0xF0 == 0xD0 ? 1 : 2) else { break }
                    track.messages.append((tick, .channel([status] + data)))
                }
            }
            return track
        }

        // MARK: Into a sequence

        func load(into sequence: MusicSequenceObject, splitsChannels: Bool) {
            sequence.lock.lock()
            defer { sequence.lock.unlock() }
            sequence.isLoaded = true
            let resolution = self.resolution
            // One in frames has no beats: at 120 a minute, two a second.
            let ticks = resolution > 0
                ? Double(resolution) : Double(-(resolution >> 8)) * Double(resolution & 0xFF) / 2
            func beats(_ tick: Int) -> Double { Double(tick) / max(ticks, 1) }
            let tempoTrack = sequence.tempoTrack!
            if resolution > 0 { tempoTrack.timeResolution = resolution }

            var channels: [UInt8: MusicTrackObject] = [:]
            let rest = MusicTrackObject(sequence)
            var made: [MusicTrackObject] = []
            for (index, read) in tracks.enumerated() {
                let track = splitsChannels ? rest : MusicTrackObject(sequence)
                var playing: [UInt16: [(event: MusicEvent, tick: Int)]] = [:]
                for (tick, message) in read.messages {
                    let time = beats(tick)
                    switch message {
                    case .meta(0x51, let data) where data.count == 3:
                        var tempo = 60_000_000 / Double(max(data.reduce(0) { $0 << 8 | Int($1) }, 1))
                        tempoTrack.insert(MusicEvent(time: time, type: kMusicEventType_ExtendedTempo, &tempo)!)
                    case .meta(0x58, let data):
                        tempoTrack.insert(MusicEvent(time: time, type: kMusicEventType_Meta, header: [0x58, 0, 0, 0], data))
                    case .meta(let type, let data):
                        track.insert(MusicEvent(time: time, type: kMusicEventType_Meta, header: [type, 0, 0, 0], data))
                    case .exclusive(let data):
                        track.insert(MusicEvent(time: time, type: kMusicEventType_MIDIRawData, header: [], data))
                    case .channel(let bytes):
                        let channel = bytes[0] & 0xF
                        var target = track
                        if splitsChannels {
                            target = channels[channel] ?? MusicTrackObject(sequence)
                            channels[channel] = target
                        }
                        let note = UInt16(channel) << 8 | UInt16(bytes[1])
                        switch bytes[0] & 0xF0 {
                        case 0x90 where bytes[2] > 0:
                            var message = MIDINoteMessage(channel: channel, note: bytes[1], velocity: bytes[2], releaseVelocity: 0, duration: 0)
                            let event = MusicEvent(time: time, type: kMusicEventType_MIDINoteMessage, &message)!
                            target.insert(event)
                            playing[note, default: []].append((event, tick))
                        case 0x80, 0x90:
                            // Ends the first of that note that's playing.
                            guard let started = playing[note]?.first else { continue }
                            playing[note]?.removeFirst()
                            var message = started.event.note!
                            message.releaseVelocity = bytes[0] & 0xF0 == 0x80 ? bytes[2] : 0
                            message.duration = Float32(beats(tick - started.tick))
                            _ = started.event.set(kMusicEventType_MIDINoteMessage, &message)
                        default:
                            var message = MIDIChannelMessage(
                                status: bytes[0], data1: bytes[1], data2: bytes.count > 2 ? bytes[2] : 0, reserved: 0)
                            target.insert(MusicEvent(time: time, type: kMusicEventType_MIDIChannelMessage, &message)!)
                        }
                    }
                }
                if index == 0 { tempoTrack.givenLength = beats(read.end) }
                guard !splitsChannels else { continue }
                track.givenLength = beats(read.end)
                // The first of several has the tempos, and may have no more.
                if index > 0 || tracks.count == 1 || !track.events.isEmpty { made.append(track) }
            }
            if splitsChannels {
                made = channels.sorted { $0.key < $1.key }.map(\.value)
                if !rest.events.isEmpty { made.append(rest) }
                let end = beats(tracks.map(\.end).max() ?? 0)
                for track in made { track.givenLength = end }
            }
            sequence.tracks += made
        }
    }

    // MARK: Writing

    static func data(_ sequence: MusicSequenceObject, resolution: Int16) -> Data {
        sequence.lock.lock()
        defer { sequence.lock.unlock() }
        let resolution = resolution == 0 ? sequence.tempoTrack.timeResolution : resolution
        let ticks = resolution > 0 ? Double(resolution) : Double(-(resolution >> 8)) * Double(resolution & 0xFF)
        let tracks = [sequence.tempoTrack!] + sequence.tracks
        var data = Data("MThd".utf8)
        append(UInt32(6), to: &data)
        append(UInt16(1), to: &data)
        append(UInt16(truncatingIfNeeded: tracks.count), to: &data)
        append(UInt16(bitPattern: resolution), to: &data)
        for track in tracks {
            let bytes = chunk(track, ticks)
            data += "MTrk".utf8
            append(UInt32(bytes.count), to: &data)
            data += bytes
        }
        return data
    }

    private static func append<T: FixedWidthInteger>(_ value: T, to data: inout Data) {
        withUnsafeBytes(of: value.bigEndian) { data += $0 }
    }

    private static func number(_ value: Int) -> [UInt8] {
        var rest = max(value, 0)
        var bytes = [UInt8(rest & 0x7F)]
        while rest > 0x7F {
            rest >>= 7
            bytes.insert(UInt8(rest & 0x7F) | 0x80, at: 0)
        }
        return bytes
    }

    private static func chunk(_ track: MusicTrackObject, _ ticks: Double) -> [UInt8] {
        // One with times before 0 starts at its first.
        let shift = max(-(track.events.first?.time ?? 0), 0)
        func tick(_ time: Double) -> Int { Int(((time + shift) * ticks).rounded()) }
        // At a time, notes end before others start.
        var messages: [(tick: Int, phase: Int, bytes: [UInt8], isMeta: Bool)] = []
        for event in track.events {
            let start = tick(event.time)
            if let note = event.note {
                let end = max(tick(event.time + event.duration), start)
                messages.append((start, 1, [0x90 | note.channel & 0xF, note.note & 0x7F, note.velocity & 0x7F], false))
                messages.append((end, end == start ? 2 : 0, [0x80 | note.channel & 0xF, note.note & 0x7F, note.releaseVelocity & 0x7F], false))
            } else if let message = event.channelMessage {
                let isShort = message.status & 0xF0 == 0xC0 || message.status & 0xF0 == 0xD0
                messages.append((start, 1, isShort ? [message.status, message.data1] : [message.status, message.data1, message.data2], false))
            } else if let tempo = event.tempo, tempo > 0 {
                let microseconds = Int(min(60_000_000 / tempo, 0xFF_FFFF))
                messages.append((start, 1, [0xFF, 0x51, 3, UInt8(microseconds >> 16), UInt8(microseconds >> 8 & 0xFF),
                                            UInt8(microseconds & 0xFF)], true))
            } else if let meta = event.meta {
                messages.append((start, 1, [0xFF, meta.type] + number(meta.bytes.count) + meta.bytes, true))
            } else if let bytes = event.rawBytes, let first = bytes.first {
                let data = first == 0xF0 ? bytes.dropFirst() : bytes[...]
                messages.append((start, 1, [first == 0xF0 ? 0xF0 : 0xF7] + number(data.count) + data, true))
            }
        }
        let ordered = messages.enumerated().sorted {
            ($0.element.tick, $0.element.phase, $0.offset) < ($1.element.tick, $1.element.phase, $1.offset)
        }
        var out: [UInt8] = []
        var last = 0
        var status: UInt8 = 0
        for (_, message) in ordered {
            out += number(message.tick - last)
            last = message.tick
            // A message like the last leaves its status out.
            if message.isMeta {
                out += message.bytes
                status = 0
            } else {
                out += message.bytes[0] == status ? Array(message.bytes.dropFirst()) : message.bytes
                status = message.bytes[0]
            }
        }
        return out + number(tick(track.length) - last) + [0xFF, 0x2F, 0]
    }
}
