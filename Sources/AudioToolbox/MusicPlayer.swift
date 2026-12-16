@_spi(MIDIHost) import CoreMIDI
import CoreAudioTypes
import Foundation
import Glibc

/// Plays a sequence in the host's time: a thread goes through it a slice at
/// a time, as Apple's does, and sends each track's events where it plays.
final class MusicPlayerObject: @unchecked Sendable {

    /// What Apple's slices are: 1024 frames at 44.1 kHz.
    private static let slice = 1024.0 / 44100

    private let lock = NSLock()
    private(set) var sequence: MusicSequenceObject?
    private var isPlaying = false
    private var rate = 1.0
    /// Where it was at a time of the host's: where it is, when stopped.
    private var beats: MusicTimeStamp = 0
    private var hostTime: UInt64 = 0
    /// Where the events have been sent up to.
    private var sent: MusicTimeStamp = 0
    /// Changed for a thread that's been stopped to end.
    private var generation = 0
    /// The notes that are on, and when they go off.
    private var notes: [(beat: MusicTimeStamp, unit: AudioUnit, channel: UInt8, note: UInt8, velocity: UInt8)] = []
    private var routedNotes: [(beat: MusicTimeStamp, off: () -> Void)] = []
    private var extendedNotes: [(beat: MusicTimeStamp, unit: AudioUnit, group: UInt32, note: NoteInstanceID)] = []

    static func from(_ reference: MusicPlayer) -> MusicPlayerObject {
        Unmanaged<MusicPlayerObject>.fromOpaque(UnsafeRawPointer(reference)).takeUnretainedValue()
    }

    // MARK: Time

    /// Called with the lock held.
    private func beats(at time: UInt64) -> MusicTimeStamp {
        guard let sequence else { return beats }
        let elapsed = (Double(time) - Double(hostTime)) / 1e9 * rate
        return sequence.beats(at: sequence.seconds(at: beats) + elapsed)
    }

    private func anchor() {
        let now = AudioQueue.hostTime()
        if isPlaying { beats = beats(at: now) }
        hostTime = now
    }

    var time: MusicTimeStamp {
        lock.withLock { isPlaying ? beats(at: AudioQueue.hostTime()) : beats }
    }

    func setTime(_ time: MusicTimeStamp) -> OSStatus {
        let off: [() -> Void] = lock.withLock {
            hostTime = AudioQueue.hostTime()
            beats = time
            sent = time
            return notesOff { _ in true }
        }
        for note in off { note() }
        return noErr
    }

    func hostTime(at beats: MusicTimeStamp) -> UInt64? {
        lock.withLock {
            guard isPlaying, let sequence else { return nil }
            let elapsed = (sequence.seconds(at: beats) - sequence.seconds(at: self.beats)) / rate
            return UInt64(max(Double(hostTime) + elapsed * 1e9, 0))
        }
    }

    func beats(atHostTime time: UInt64) -> MusicTimeStamp? {
        lock.withLock { isPlaying ? beats(at: time) : nil }
    }

    var playRate: Float64 { lock.withLock { rate } }

    func setPlayRate(_ new: Float64) -> OSStatus {
        guard new > 0 else { return kAudio_ParamError }
        lock.withLock {
            anchor()
            rate = new
        }
        return noErr
    }

    // MARK: State

    var playing: Bool { lock.withLock { isPlaying } }

    func setSequence(_ new: MusicSequenceObject?) -> OSStatus {
        lock.withLock {
            guard !isPlaying else { return kAudioToolboxErr_InvalidPlayerState }
            sequence?.players -= 1
            new?.players += 1
            sequence = new
            return noErr
        }
    }

    /// Gets the sequence's graph ready to play.
    func preroll() -> OSStatus {
        guard let sequence = lock.withLock({ sequence }) else { return kAudioToolboxErr_NoSequence }
        if sequence.lock.withLock({ sequence.hostOutput != nil }) { return noErr }
        // Only where something's played by it.
        guard sequence.tracks.contains(where: { track in
            track.endpoint == nil && track.events.contains { $0.type != kMusicEventType_User && $0.type != kMusicEventType_Meta }
        }), let graph = sequence.playingGraph() else { return noErr }
        guard AudioUnitGraph.from(graph).nodes.contains(where: { $0.description.componentType == kAudioUnitType_MusicDevice }) else {
            return noErr
        }
        var status = AUGraphOpen(graph)
        if status == noErr { status = AUGraphInitialize(graph) }
        return status
    }

    func start() -> OSStatus {
        guard let sequence = lock.withLock({ sequence }) else { return kAudioToolboxErr_NoSequence }
        guard !playing else { return noErr }
        let status = preroll()
        guard status == noErr else { return status }
        if sequence.lock.withLock({ sequence.hostOutput == nil && sequence.tracks.contains { $0.endpoint == nil } }),
           let graph = sequence.playingGraph(), AudioUnitGraph.from(graph).isInitialized {
            let status = AUGraphStart(graph)
            guard status == noErr else { return status }
        }
        let generation = lock.withLock {
            isPlaying = true
            hostTime = AudioQueue.hostTime()
            sent = beats
            self.generation += 1
            return self.generation
        }
        let thread = Thread { [self] in run(sequence, generation) }
        thread.name = "MusicPlayer"
        thread.qualityOfService = .userInteractive
        thread.start()
        return noErr
    }

    func stop() -> OSStatus {
        let (stopped, off): (MusicSequenceObject?, [() -> Void]) = lock.withLock {
            guard sequence != nil else { return (nil, []) }
            anchor()
            isPlaying = false
            generation += 1
            return (sequence, notesOff { _ in true })
        }
        guard let stopped else { return kAudioToolboxErr_NoSequence }
        for note in off { note() }
        if stopped.tracks.contains(where: { stopped.unit(of: $0) != nil }), let graph = stopped.playingGraph() { AUGraphStop(graph) }
        return noErr
    }

    // MARK: Playing

    private func run(_ sequence: MusicSequenceObject, _ generation: Int) {
        while true {
            let window: (Double, Double)? = lock.withLock {
                guard self.generation == generation else { return nil }
                // A slice ahead, for what's in it to be sent before it's due.
                let end = beats(at: AudioQueue.hostTime() + UInt64(Self.slice * 1e9))
                defer { sent = max(sent, end) }
                return (sent, max(end, sent))
            }
            guard let (start, end) = window else { return }
            if end > start { send(sequence, start, end, generation) }
            usleep(useconds_t(Self.slice / 2 * 1e6))
        }
    }

    /// Those of a track's events whose times are in a slice, at them, the
    /// loop it ends with played as often as it's to be.
    private static func events(_ track: MusicTrackObject, _ start: Double, _ end: Double) -> [(Double, MusicEvent)] {
        let from = start - track.offset
        let to = end - track.offset
        func between(_ low: Double, _ high: Double, _ shift: Double) -> [(Double, MusicEvent)] {
            track.events[track.indices(low, high)].map { ($0.time + shift + track.offset, $0) }
        }
        let duration = track.loop.loopDuration
        let length = track.length
        guard duration > 0, length > 0, track.loop.numberOfLoops != 1 else { return between(from, to, 0) }
        var found = from < length ? between(from, min(to, length), 0) : []
        guard to > length else { return found }
        let first = max(Int((from - length) / duration), 0)
        for loop in first...Int((to - length) / duration) {
            if track.loop.numberOfLoops > 0, loop + 1 >= Int(track.loop.numberOfLoops) { break }
            let shift = Double(loop + 1) * duration
            found += between(max(from - shift, length - duration), min(to - shift, length), shift)
        }
        return found
    }

    private func send(_ sequence: MusicSequenceObject, _ start: Double, _ end: Double, _ generation: Int) {
        let (events, callback, userData) = sequence.lock.withLock {
            let solo = sequence.tracks.contains { $0.isSolo }
            var events: [(beat: Double, track: MusicTrackObject, event: MusicEvent)] = []
            for track in sequence.tracks where !track.isMuted && (track.isSolo || !solo) {
                events += Self.events(track, start, end).map { ($0.0, track, $0.1) }
            }
            // The sort keeps the order of those at one time.
            let ordered = events.enumerated().sorted { ($0.element.beat, $0.offset) < ($1.element.beat, $1.offset) }.map(\.element)
            return (ordered, sequence.userCallback, sequence.userData)
        }
        for (beat, track, event) in events {
            let off: [() -> Void]? = lock.withLock { self.generation == generation ? notesOff { $0 <= beat } : nil }
            guard let off else { return }
            for note in off { note() }
            if event.type == kMusicEventType_User {
                callback?(userData, sequence.reference, track.reference, beat,
                          UnsafePointer(event.data.assumingMemoryBound(to: MusicEventUserData.self)), start, end)
            } else {
                let (host, endpoint, node) = sequence.lock.withLock { (sequence.hostOutput, track.endpoint, track.node) }
                if let host {
                    route(event, beat, generation) { host(endpoint, node, $0) }
                } else if let endpoint {
                    route(event, beat, generation) { Self.sendMIDI($0, to: endpoint) }
                } else if let unit = sequence.unit(of: track) {
                    play(event, beat, unit)
                }
            }
        }
        for note in lock.withLock({ self.generation == generation ? notesOff { $0 <= end } : [] }) { note() }
    }

    private static func sendMIDI(_ bytes: [UInt8], to endpoint: MIDIEndpointRef) {
        guard !bytes.isEmpty else { return }
        let capacity = max(MemoryLayout<MIDIPacketList>.stride, 14 + min(bytes.count, 65535))
        let storage = UnsafeMutableRawPointer.allocate(byteCount: capacity, alignment: 8)
        defer { storage.deallocate() }
        let list = storage.bindMemory(to: MIDIPacketList.self, capacity: 1)
        list.initialize(to: MIDIPacketList())
        bytes.withUnsafeBufferPointer { buffer in
            for start in stride(from: 0, to: bytes.count, by: 65535) {
                let packet = MIDIPacketListInit(list)
                if MIDIPacketListAdd(list, capacity, packet, 0, min(bytes.count - start, 65535), buffer.baseAddress! + start) != nil {
                    MIDISendToEndpoint(endpoint, list)
                }
            }
        }
    }

    private func route(_ event: MusicEvent, _ beat: MusicTimeStamp, _ generation: Int, _ send: @escaping ([UInt8]) -> Void) {
        if let note = event.note {
            let channel = note.channel & 15
            send([0x90 | channel, note.note, note.velocity])
            let off = { send([0x80 | channel, note.note, note.releaseVelocity]) }
            // A destination can stop the player from inside the note-on callback.
            let stopped = lock.withLock {
                guard self.generation == generation else { return true }
                routedNotes.append((beat + Double(note.duration), off))
                return false
            }
            if stopped { off() }
        } else if let message = event.channelMessage {
            let kind = message.status & 0xf0
            send(kind == 0xc0 || kind == 0xd0 ? [message.status, message.data1] : [message.status, message.data1, message.data2])
        } else if let bytes = event.rawBytes, !bytes.isEmpty {
            send(Array(bytes))
        }
    }

    private func play(_ event: MusicEvent, _ beat: MusicTimeStamp, _ unit: AudioUnit) {
        if let note = event.note {
            MusicDeviceMIDIEvent(unit, UInt32(0x90 | note.channel & 0xF), UInt32(note.note), UInt32(note.velocity), 0)
            lock.withLock { notes.append((beat + Double(note.duration), unit, note.channel & 0xF, note.note, note.releaseVelocity)) }
        } else if let message = event.channelMessage {
            MusicDeviceMIDIEvent(unit, UInt32(message.status), UInt32(message.data1), UInt32(message.data2), 0)
        } else if let bytes = event.rawBytes, let first = bytes.baseAddress {
            MusicDeviceSysEx(unit, first.assumingMemoryBound(to: UInt8.self), UInt32(bytes.count))
        } else if event.type == kMusicEventType_ExtendedNote {
            let note = event.data.assumingMemoryBound(to: ExtendedNoteOnEvent.self)
            var made: NoteInstanceID = 0
            let status = (event.data + 12).withMemoryRebound(to: MusicDeviceNoteParams.self, capacity: 1) {
                MusicDeviceStartNote(unit, note.pointee.instrumentID, note.pointee.groupID, &made, 0, $0)
            }
            guard status == noErr else { return }
            lock.withLock { extendedNotes.append((beat + event.duration, unit, note.pointee.groupID, made)) }
        } else if event.type == kMusicEventType_Parameter {
            let parameter = event.data.load(as: ParameterEvent.self)
            AudioUnitSetParameter(unit, parameter.parameterID, parameter.scope, parameter.element, parameter.value, 0)
        } else if event.type == kMusicEventType_AUPreset {
            let preset = event.data.assumingMemoryBound(to: AUPresetEvent.self).pointee
            var object = UnsafeRawPointer(preset.preset.toOpaque())
            AudioUnitSetProperty(unit, kAudioUnitProperty_ClassInfo, preset.scope, preset.element, &object,
                                 UInt32(MemoryLayout<UnsafeRawPointer>.size))
        }
    }

    /// What turns off the notes due, taken out of those that are on. Called
    /// with the lock held, and to be done without it.
    private func notesOff(_ isDue: (MusicTimeStamp) -> Bool) -> [() -> Void] {
        var off = routedNotes.filter { isDue($0.beat) }.sorted { $0.beat < $1.beat }.map(\.off)
        routedNotes.removeAll { isDue($0.beat) }
        for note in notes.filter({ isDue($0.beat) }).sorted(by: { $0.beat < $1.beat }) {
            off.append { MusicDeviceMIDIEvent(note.unit, UInt32(0x80 | note.channel), UInt32(note.note), UInt32(note.velocity), 0) }
        }
        for note in extendedNotes where isDue(note.beat) {
            off.append { MusicDeviceStopNote(note.unit, note.group, note.note, 0) }
        }
        notes.removeAll { isDue($0.beat) }
        extendedNotes.removeAll { isDue($0.beat) }
        return off
    }
}

// MARK: - Functions

private func player(_ reference: MusicPlayer) -> MusicPlayerObject { .from(reference) }

@discardableResult
public func NewMusicPlayer(_ outPlayer: UnsafeMutablePointer<MusicPlayer?>) -> OSStatus {
    outPlayer.pointee = MusicPlayer(Unmanaged.passRetained(MusicPlayerObject()).toOpaque())
    return noErr
}

/// Ends a player, stopping it first.
@discardableResult
public func DisposeMusicPlayer(_ inPlayer: MusicPlayer) -> OSStatus {
    _ = player(inPlayer).stop()
    _ = player(inPlayer).setSequence(nil)
    Unmanaged.passUnretained(player(inPlayer)).release()
    return noErr
}

/// What a player plays: `kAudioToolboxErr_InvalidPlayerState` while it
/// plays another.
@discardableResult
public func MusicPlayerSetSequence(_ inPlayer: MusicPlayer, _ inSequence: MusicSequence?) -> OSStatus {
    player(inPlayer).setSequence(inSequence.map { .from($0) })
}

@discardableResult
public func MusicPlayerGetSequence(_ inPlayer: MusicPlayer, _ outSequence: UnsafeMutablePointer<MusicSequence?>) -> OSStatus {
    guard let sequence = player(inPlayer).sequence else { return kAudioToolboxErr_NoSequence }
    outSequence.pointee = sequence.reference
    return noErr
}

/// Goes to a beat, playing or not.
@discardableResult
public func MusicPlayerSetTime(_ inPlayer: MusicPlayer, _ inTime: MusicTimeStamp) -> OSStatus {
    player(inPlayer).setTime(inTime)
}

@discardableResult
public func MusicPlayerGetTime(_ inPlayer: MusicPlayer, _ outTime: UnsafeMutablePointer<MusicTimeStamp>) -> OSStatus {
    outTime.pointee = player(inPlayer).time
    return noErr
}

/// When a beat is in the host's time, while it plays.
@discardableResult
public func MusicPlayerGetHostTimeForBeats(
    _ inPlayer: MusicPlayer, _ inBeats: MusicTimeStamp, _ outHostTime: UnsafeMutablePointer<UInt64>
) -> OSStatus {
    guard let time = player(inPlayer).hostTime(at: inBeats) else { return kAudioToolboxErr_InvalidPlayerState }
    outHostTime.pointee = time
    return noErr
}

/// The beat at a host's time, while it plays.
@discardableResult
public func MusicPlayerGetBeatsForHostTime(
    _ inPlayer: MusicPlayer, _ inHostTime: UInt64, _ outBeats: UnsafeMutablePointer<MusicTimeStamp>
) -> OSStatus {
    guard let beats = player(inPlayer).beats(atHostTime: inHostTime) else { return kAudioToolboxErr_InvalidPlayerState }
    outBeats.pointee = beats
    return noErr
}

/// Gets a player ready, for it to start sooner.
@discardableResult
public func MusicPlayerPreroll(_ inPlayer: MusicPlayer) -> OSStatus {
    player(inPlayer).preroll()
}

/// Plays from where it is, and on past the sequence's end until stopped.
@discardableResult
public func MusicPlayerStart(_ inPlayer: MusicPlayer) -> OSStatus {
    player(inPlayer).start()
}

@discardableResult
public func MusicPlayerStop(_ inPlayer: MusicPlayer) -> OSStatus {
    player(inPlayer).stop()
}

@discardableResult
public func MusicPlayerIsPlaying(_ inPlayer: MusicPlayer, _ outIsPlaying: UnsafeMutablePointer<DarwinBoolean>) -> OSStatus {
    outIsPlaying.pointee = DarwinBoolean(player(inPlayer).playing)
    return noErr
}

/// How many times its own tempo a sequence is played at, above 0.
@discardableResult
public func MusicPlayerSetPlayRateScalar(_ inPlayer: MusicPlayer, _ inScaleRate: Float64) -> OSStatus {
    player(inPlayer).setPlayRate(inScaleRate)
}

@discardableResult
public func MusicPlayerGetPlayRateScalar(_ inPlayer: MusicPlayer, _ outScaleRate: UnsafeMutablePointer<Float64>) -> OSStatus {
    outScaleRate.pointee = player(inPlayer).playRate
    return noErr
}
