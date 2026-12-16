import CoreAudioTypes
import CoreVideo
import Foundation

/// Something at a time in a track, in memory of its own as C has it.
final class MusicEvent {

    var time: MusicTimeStamp
    private(set) var type: MusicEventType
    private(set) var data: UnsafeMutableRawPointer
    private(set) var size: Int
    private var preset: Unmanaged<CFPropertyList>?

    init?(time: MusicTimeStamp, type: MusicEventType, _ source: UnsafeRawPointer) {
        guard let size = Self.size(type, source) else { return nil }
        self.time = time
        self.type = type
        self.size = size
        data = .allocate(byteCount: size, alignment: 8)
        data.copyMemory(from: source, byteCount: size)
        preset = retainPreset()
    }

    /// A MIDI message or bytes that came with their length.
    convenience init(time: MusicTimeStamp, type: MusicEventType, header: [UInt8], _ bytes: some Collection<UInt8>) {
        var made = header
        withUnsafeBytes(of: UInt32(bytes.count)) { made += $0 }
        self.init(time: time, type: type, bytes: made + bytes)
    }

    private init(time: MusicTimeStamp, type: MusicEventType, bytes: [UInt8]) {
        self.time = time
        self.type = type
        size = bytes.count
        data = .allocate(byteCount: max(size, 1), alignment: 8)
        bytes.withUnsafeBytes { data.copyMemory(from: $0.baseAddress!, byteCount: $0.count) }
    }

    deinit {
        preset?.release()
        data.deallocate()
    }

    func copy(at time: MusicTimeStamp) -> MusicEvent { MusicEvent(time: time, type: type, data)! }

    func set(_ type: MusicEventType, _ source: UnsafeRawPointer) -> OSStatus {
        guard let size = Self.size(type, source) else { return kAudioToolboxErr_InvalidEventType }
        let new = UnsafeMutableRawPointer.allocate(byteCount: size, alignment: 8)
        new.copyMemory(from: source, byteCount: size)
        let old = preset
        data.deallocate()
        (self.type, self.size, data) = (type, size, new)
        preset = retainPreset()
        old?.release()
        return noErr
    }

    /// A preset's property list is the event's as long as it's there.
    private func retainPreset() -> Unmanaged<CFPropertyList>? {
        type == kMusicEventType_AUPreset ? data.assumingMemoryBound(to: AUPresetEvent.self).pointee.preset.retain() : nil
    }

    /// The bytes an event's data takes: some say how many themselves.
    private static func size(_ type: MusicEventType, _ data: UnsafeRawPointer) -> Int? {
        switch type {
        case kMusicEventType_ExtendedNote:
            // Pitch and velocity are two of its arguments, and there's room
            // for another.
            let count = data.load(fromByteOffset: 12, as: UInt32.self)
            return 24 + 8 * max(Int(min(count, 1024)) - 2, 1)
        case kMusicEventType_ExtendedTempo: return 8
        case kMusicEventType_User, kMusicEventType_MIDIRawData: return 4 + Int(data.load(as: UInt32.self))
        case kMusicEventType_Meta: return 8 + Int(data.load(fromByteOffset: 4, as: UInt32.self))
        case kMusicEventType_MIDINoteMessage: return MemoryLayout<MIDINoteMessage>.size
        case kMusicEventType_MIDIChannelMessage: return 4
        case kMusicEventType_Parameter: return MemoryLayout<ParameterEvent>.size
        case kMusicEventType_AUPreset: return MemoryLayout<AUPresetEvent>.size
        default: return nil
        }
    }

    var note: MIDINoteMessage? {
        type == kMusicEventType_MIDINoteMessage ? data.load(as: MIDINoteMessage.self) : nil
    }

    var channelMessage: MIDIChannelMessage? {
        type == kMusicEventType_MIDIChannelMessage ? data.load(as: MIDIChannelMessage.self) : nil
    }

    var tempo: Float64? { type == kMusicEventType_ExtendedTempo ? data.load(as: Float64.self) : nil }

    /// A meta event's type and bytes.
    var meta: (type: UInt8, bytes: UnsafeRawBufferPointer)? {
        guard type == kMusicEventType_Meta else { return nil }
        return (data.load(as: UInt8.self), UnsafeRawBufferPointer(start: data + 8, count: size - 8))
    }

    /// Raw MIDI's bytes.
    var rawBytes: UnsafeRawBufferPointer? {
        type == kMusicEventType_MIDIRawData ? UnsafeRawBufferPointer(start: data + 4, count: size - 4) : nil
    }

    /// The beats it lasts: a note's.
    var duration: MusicTimeStamp {
        switch type {
        case kMusicEventType_MIDINoteMessage: Double(data.load(as: MIDINoteMessage.self).duration)
        case kMusicEventType_ExtendedNote: Double(data.load(fromByteOffset: 8, as: Float32.self))
        default: 0
        }
    }
}

/// Events in order of time, those at one time in the order they came.
final class MusicTrackObject: @unchecked Sendable {

    unowned let sequence: MusicSequenceObject
    let isTempo: Bool

    var events: [MusicEvent] = []
    var loop = MusicTrackLoopInfo(loopDuration: 0, numberOfLoops: 1)
    var offset: MusicTimeStamp = 0
    var isMuted = false
    var isSolo = false
    var automatesParameters: UInt32 = 0
    var timeResolution: Int16 = 480
    /// The length it was given, which is otherwise where its events end.
    var givenLength: MusicTimeStamp?
    var node: AUNode?
    var endpoint: MIDIEndpointRef?

    init(_ sequence: MusicSequenceObject, isTempo: Bool = false) {
        self.sequence = sequence
        self.isTempo = isTempo
        if !isTempo { endpoint = sequence.endpoint }
    }

    var reference: MusicTrack { MusicTrack(Unmanaged.passUnretained(self).toOpaque()) }

    static func from(_ reference: MusicTrack) -> MusicTrackObject {
        Unmanaged<MusicTrackObject>.fromOpaque(UnsafeRawPointer(reference)).takeUnretainedValue()
    }

    var length: MusicTimeStamp {
        givenLength ?? max(events.reduce(0) { max($0, $1.time + $1.duration) }, 0)
    }

    /// Where an event at a time goes: after those there.
    private func index(after time: MusicTimeStamp) -> Int {
        var (low, high) = (0, events.count)
        while low < high {
            let middle = (low + high) / 2
            if events[middle].time <= time { low = middle + 1 } else { high = middle }
        }
        return low
    }

    /// The first event at a time or after it.
    func index(from time: MusicTimeStamp) -> Int {
        var (low, high) = (0, events.count)
        while low < high {
            let middle = (low + high) / 2
            if events[middle].time < time { low = middle + 1 } else { high = middle }
        }
        return low
    }

    func insert(_ event: MusicEvent) {
        sequence.lock.withLock { events.insert(event, at: index(after: event.time)) }
    }

    func add(_ time: MusicTimeStamp, _ type: MusicEventType, _ data: UnsafeRawPointer) -> OSStatus {
        // Tempos go in their own track.
        guard type != kMusicEventType_ExtendedTempo || isTempo else { return kAudioToolboxErr_IllegalTrackDestination }
        guard let event = MusicEvent(time: time, type: type, data) else { return kAudioToolboxErr_InvalidEventType }
        insert(event)
        return noErr
    }

    func indices(_ start: MusicTimeStamp, _ end: MusicTimeStamp) -> Range<Int> {
        let first = index(from: start)
        return first..<max(index(from: end), first)
    }

    func clear(_ start: MusicTimeStamp, _ end: MusicTimeStamp) {
        sequence.lock.withLock { events.removeSubrange(indices(start, end)) }
    }

    /// Moves those from a time on, as they are.
    func shift(from start: MusicTimeStamp, by amount: MusicTimeStamp) {
        sequence.lock.withLock {
            for event in events[index(from: start)...] { event.time += amount }
        }
    }

    func sort() {
        sequence.lock.withLock {
            events = events.enumerated().sorted { ($0.element.time, $0.offset) < ($1.element.time, $1.offset) }.map(\.element)
        }
    }
}

/// Tracks played together, and the one with their tempos.
final class MusicSequenceObject: @unchecked Sendable {

    /// Held to change the tracks, and to play them.
    let lock = NSRecursiveLock()

    private(set) var tempoTrack: MusicTrackObject!
    var tracks: [MusicTrackObject] = []
    var type = MusicSequenceType.beats
    var userCallback: MusicSequenceUserCallback?
    var userData: UnsafeMutableRawPointer?
    var endpoint: MIDIEndpointRef?
    var hostOutput: (@Sendable (MIDIEndpointRef?, AUNode?, [UInt8]) -> Void)?
    /// How many players have it.
    var players = 0
    /// Whether a file was read into it, which says more of it.
    var isLoaded = false

    private var graph: AUGraph?
    private var ownsGraph = false

    init() {
        tempoTrack = MusicTrackObject(self, isTempo: true)
    }

    deinit {
        if ownsGraph, let graph { DisposeAUGraph(graph) }
    }

    var reference: MusicSequence { MusicSequence(Unmanaged.passUnretained(self).toOpaque()) }

    static func from(_ reference: MusicSequence) -> MusicSequenceObject {
        Unmanaged<MusicSequenceObject>.fromOpaque(UnsafeRawPointer(reference)).takeUnretainedValue()
    }

    // MARK: The graph

    /// The graph that plays it: unless it was given one, the default
    /// output, with a music device before it where one's registered, as
    /// there's no synthesizer here like Apple's.
    func playingGraph() -> AUGraph? {
        if let graph { return graph }
        var made: AUGraph?
        guard NewAUGraph(&made) == noErr, let made else { return nil }
        var description = AudioComponentDescription(
            componentType: kAudioUnitType_Output, componentSubType: kAudioUnitSubType_DefaultOutput,
            componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0)
        var output: AUNode = 0
        AUGraphAddNode(made, &description, &output)
        var wanted = AudioComponentDescription()
        wanted.componentType = kAudioUnitType_MusicDevice
        if let component = AudioComponentFindNext(nil, &wanted) {
            var device: AUNode = 0
            AudioComponentGetDescription(component, &wanted)
            AUGraphAddNode(made, &wanted, &device)
            AUGraphConnectNodeInput(made, device, 0, output, 0)
        }
        graph = made
        ownsGraph = true
        return made
    }

    func setGraph(_ new: AUGraph?) {
        if ownsGraph, let graph { DisposeAUGraph(graph) }
        graph = new
        ownsGraph = false
    }

    /// The unit a track plays: its node's, or the graph's music device.
    func unit(of track: MusicTrackObject) -> AudioUnit? {
        guard let graph else { return nil }
        let graphObject = AudioUnitGraph.from(graph)
        if let node = track.node { return graphObject.node(node)?.unit }
        return graphObject.nodes.first { $0.description.componentType == kAudioUnitType_MusicDevice }?.unit
    }

    // MARK: Tempo

    /// The tempos, each from its beat and the second it comes at. A
    /// sequence that isn't in beats has one a second.
    private func tempos() -> [(beat: Double, second: Double, rate: Double)] {
        guard type == .beats else { return [(0, 0, 1)] }
        var map: [(beat: Double, second: Double, rate: Double)] = [(0, 0, 2)]
        for event in tempoTrack.events {
            guard let tempo = event.tempo, tempo > 0 else { continue }
            let last = map[map.count - 1]
            let beat = max(event.time, 0)
            let new = (beat: beat, second: last.second + (beat - last.beat) / last.rate, rate: tempo / 60)
            if beat == last.beat { map[map.count - 1] = (last.beat, last.second, new.rate) } else { map.append(new) }
        }
        return map
    }

    func seconds(at beats: MusicTimeStamp) -> Float64 {
        lock.withLock {
            let beats = max(beats, 0)
            let tempo = tempos().last { $0.beat <= beats }!
            return tempo.second + (beats - tempo.beat) / tempo.rate
        }
    }

    func beats(at seconds: Float64) -> MusicTimeStamp {
        lock.withLock {
            let seconds = max(seconds, 0)
            let tempo = tempos().last { $0.second <= seconds }!
            return tempo.beat + (seconds - tempo.second) * tempo.rate
        }
    }

    // MARK: Bars

    /// The time signatures, each from its beat and the bar it starts: beats
    /// to the bar, of the sequence's beats each.
    private func meters() -> [(beat: Double, bar: Int, beats: Int, unit: Double)] {
        var map: [(beat: Double, bar: Int, beats: Int, unit: Double)] = [(0, 1, 4, 1)]
        for event in tempoTrack.events {
            guard let meta = event.meta, meta.type == 0x58, meta.bytes.count >= 2, meta.bytes[0] > 0 else { continue }
            let last = map[map.count - 1]
            let beat = max(event.time, 0)
            let unit = 4 / Double(1 << min(Int(meta.bytes[1]), 16))
            let bars = Int(((beat - last.beat) / (Double(last.beats) * last.unit)).rounded(.up))
            let new = (beat: beat, bar: last.bar + bars, beats: Int(meta.bytes[0]), unit: unit)
            if beat == last.beat { map[map.count - 1] = new } else { map.append(new) }
        }
        return map
    }

    func barBeatTime(at beats: MusicTimeStamp, divisor: UInt32) -> CABarBeatTime {
        let meter = lock.withLock { meters() }.last { $0.beat <= beats } ?? meters()[0]
        // Those before the first bar count back from it.
        let inMeter = (beats - meter.beat) / meter.unit
        let bars = (inMeter / Double(meter.beats)).rounded(.down)
        let inBar = inMeter - bars * Double(meter.beats)
        let beat = inBar.rounded(.down)
        var time = CABarBeatTime()
        time.bar = Int32(Double(meter.bar) + bars)
        time.beat = UInt16(beat) + 1
        time.subbeat = UInt16(((inBar - beat) * meter.unit * Double(divisor)).rounded())
        time.subbeatDivisor = UInt16(truncatingIfNeeded: divisor)
        return time
    }

    func beats(at time: CABarBeatTime) -> MusicTimeStamp {
        let map = lock.withLock { meters() }
        let meter = map.last { $0.bar <= Int(time.bar) } ?? map[0]
        let whole = Double(Int(time.bar) - meter.bar) * Double(meter.beats) + Double(time.beat) - 1
        let part = time.subbeatDivisor == 0 ? 0 : Double(time.subbeat) / Double(time.subbeatDivisor)
        return meter.beat + whole * meter.unit + part
    }

    // MARK: Information

    /// What it's called and how it goes, as its meta events say.
    var information: [String: Any] {
        lock.withLock {
            var info: [String: Any] = [kAFInfoDictionary_Tempo: tempoTrack.events.lazy.compactMap(\.tempo).first ?? 120]
            guard isLoaded else { return info }
            func text(_ type: UInt8) -> String? {
                for track in tracks {
                    for event in track.events {
                        if let meta = event.meta, meta.type == type { return String(decoding: meta.bytes, as: UTF8.self) }
                    }
                }
                return nil
            }
            info[kAFInfoDictionary_Title] = text(3)
            info[kAFInfoDictionary_Copyright] = text(2)
            info[kAFInfoDictionary_TimeSignature] = "4/4"
            for event in tempoTrack.events {
                guard let meta = event.meta, meta.type == 0x58, meta.bytes.count >= 2 else { continue }
                info[kAFInfoDictionary_TimeSignature] = "\(meta.bytes[0])/\(1 << min(Int(meta.bytes[1]), 16))"
                break
            }
            for event in ([tempoTrack] + tracks).lazy.flatMap({ $0.events }) {
                guard let meta = event.meta, meta.type == 0x59, meta.bytes.count >= 2 else { continue }
                let majors = ["Cb", "Gb", "Db", "Ab", "Eb", "Bb", "F", "C", "G", "D", "A", "E", "B", "F#", "C#"]
                let minors = ["Abm", "Ebm", "Bbm", "Fm", "Cm", "Gm", "Dm", "Am", "Em", "Bm", "F#m", "C#m", "G#m", "D#m", "A#m"]
                let sharps = Int(Int8(bitPattern: meta.bytes[0])) + 7
                if majors.indices.contains(sharps) {
                    info[kAFInfoDictionary_KeySignature] = meta.bytes[1] == 0 ? majors[sharps] : minors[sharps]
                }
                break
            }
            return info
        }
    }
}

// MARK: - Functions

private func sequence(_ reference: MusicSequence) -> MusicSequenceObject { .from(reference) }

/// An empty sequence, in beats.
@discardableResult
public func NewMusicSequence(_ outSequence: UnsafeMutablePointer<MusicSequence?>) -> OSStatus {
    outSequence.pointee = MusicSequence(Unmanaged.passRetained(MusicSequenceObject()).toOpaque())
    return noErr
}

/// Ends a sequence and its tracks: not while a player has it.
@discardableResult
public func DisposeMusicSequence(_ inSequence: MusicSequence) -> OSStatus {
    guard sequence(inSequence).players == 0 else { return kAudioToolboxErr_CannotDoInCurrentContext }
    Unmanaged.passUnretained(sequence(inSequence)).release()
    return noErr
}

@discardableResult
public func MusicSequenceNewTrack(_ inSequence: MusicSequence, _ outTrack: UnsafeMutablePointer<MusicTrack?>) -> OSStatus {
    let sequence = sequence(inSequence)
    let track = MusicTrackObject(sequence)
    sequence.lock.withLock { sequence.tracks.append(track) }
    outTrack.pointee = track.reference
    return noErr
}

@discardableResult
public func MusicSequenceDisposeTrack(_ inSequence: MusicSequence, _ inTrack: MusicTrack) -> OSStatus {
    let sequence = sequence(inSequence)
    return sequence.lock.withLock {
        guard let index = sequence.tracks.firstIndex(where: { $0.reference == inTrack }) else { return kAudioToolboxErr_TrackNotFound }
        sequence.tracks.remove(at: index)
        return noErr
    }
}

@discardableResult
public func MusicSequenceGetTrackCount(_ inSequence: MusicSequence, _ outNumberOfTracks: UnsafeMutablePointer<UInt32>) -> OSStatus {
    outNumberOfTracks.pointee = UInt32(sequence(inSequence).tracks.count)
    return noErr
}

@discardableResult
public func MusicSequenceGetIndTrack(
    _ inSequence: MusicSequence,
    _ inTrackIndex: UInt32,
    _ outTrack: UnsafeMutablePointer<MusicTrack?>
) -> OSStatus {
    let tracks = sequence(inSequence).tracks
    guard Int(inTrackIndex) < tracks.count else { return kAudioToolboxErr_TrackIndexError }
    outTrack.pointee = tracks[Int(inTrackIndex)].reference
    return noErr
}

/// Where a track is: `kAudioToolboxErr_TrackNotFound` for the tempo track.
@discardableResult
public func MusicSequenceGetTrackIndex(
    _ inSequence: MusicSequence,
    _ inTrack: MusicTrack,
    _ outTrackIndex: UnsafeMutablePointer<UInt32>
) -> OSStatus {
    guard let index = sequence(inSequence).tracks.firstIndex(where: { $0.reference == inTrack }) else {
        return kAudioToolboxErr_TrackNotFound
    }
    outTrackIndex.pointee = UInt32(index)
    return noErr
}

/// The track with the sequence's tempos and time signatures.
@discardableResult
public func MusicSequenceGetTempoTrack(_ inSequence: MusicSequence, _ outTrack: UnsafeMutablePointer<MusicTrack?>) -> OSStatus {
    outTrack.pointee = sequence(inSequence).tempoTrack.reference
    return noErr
}

@discardableResult
public func MusicSequenceSetAUGraph(_ inSequence: MusicSequence, _ inGraph: AUGraph?) -> OSStatus {
    sequence(inSequence).setGraph(inGraph)
    return noErr
}

/// The graph that plays it, made if it wasn't given one.
@discardableResult
public func MusicSequenceGetAUGraph(_ inSequence: MusicSequence, _ outGraph: UnsafeMutablePointer<AUGraph?>) -> OSStatus {
    outGraph.pointee = sequence(inSequence).playingGraph()
    return noErr
}

/// Install a host transport when the client owns the endpoint and graph
/// namespaces. Delivery occurs on the player thread, outside sequence locks.
@_spi(MIDIHost)
public func MusicSequenceSetHostOutput(
    _ handle: MusicSequence, _ send: (@Sendable (MIDIEndpointRef?, AUNode?, [UInt8]) -> Void)?
) {
    let object = sequence(handle)
    object.lock.withLock { object.hostOutput = send }
}

/// Route existing and newly created tracks to the endpoint.
@discardableResult
public func MusicSequenceSetMIDIEndpoint(_ inSequence: MusicSequence, _ inEndpoint: MIDIEndpointRef) -> OSStatus {
    let sequence = sequence(inSequence)
    sequence.lock.withLock {
        sequence.endpoint = inEndpoint
        for track in sequence.tracks {
            track.endpoint = inEndpoint
            track.node = nil
        }
    }
    return noErr
}

/// What its times are in, which can't change once it has tempos.
@discardableResult
public func MusicSequenceSetSequenceType(_ inSequence: MusicSequence, _ inType: MusicSequenceType) -> OSStatus {
    let sequence = sequence(inSequence)
    guard inType == .beats || !sequence.tempoTrack.events.contains(where: { $0.tempo != nil }) else {
        return kAudioToolboxErr_InvalidSequenceType
    }
    sequence.type = inType
    return noErr
}

@discardableResult
public func MusicSequenceGetSequenceType(_ inSequence: MusicSequence, _ outType: UnsafeMutablePointer<MusicSequenceType>) -> OSStatus {
    outType.pointee = sequence(inSequence).type
    return noErr
}

/// Reads a MIDI file's tracks into a sequence.
@discardableResult
public func MusicSequenceFileLoad(
    _ inSequence: MusicSequence,
    _ inFileRef: CFURL,
    _ inFileTypeHint: MusicSequenceFileTypeID,
    _ inFlags: MusicSequenceLoadFlags
) -> OSStatus {
    // Apple's, for a file it can't read.
    guard let data = try? Data(contentsOf: inFileRef as URL) else { return 100002 }
    return MusicSequenceFileLoadData(inSequence, data as CFData, inFileTypeHint, inFlags)
}

/// Reads a MIDI file's bytes: `kAudioUnitErr_InvalidFile` for what isn't
/// one.
@discardableResult
public func MusicSequenceFileLoadData(
    _ inSequence: MusicSequence,
    _ inData: CFData,
    _ inFileTypeHint: MusicSequenceFileTypeID,
    _ inFlags: MusicSequenceLoadFlags
) -> OSStatus {
    guard inFileTypeHint != .iMelodyType,
          let file = MIDIFile.Reader.read(inData as Data) else { return kAudioUnitErr_InvalidFile }
    file.load(into: sequence(inSequence), splitsChannels: inFlags.contains(.smf_ChannelsToTracks))
    return noErr
}

/// Has the sequence's user events call `inCallback` as they're played.
@discardableResult
public func MusicSequenceSetUserCallback(
    _ inSequence: MusicSequence,
    _ inCallback: MusicSequenceUserCallback?,
    _ inClientData: UnsafeMutableRawPointer?
) -> OSStatus {
    let sequence = sequence(inSequence)
    sequence.lock.withLock {
        sequence.userCallback = inCallback
        sequence.userData = inClientData
    }
    return noErr
}

/// Writes a sequence as a MIDI file: `-54` if there's one there and it
/// isn't to be erased.
@discardableResult
public func MusicSequenceFileCreate(
    _ inSequence: MusicSequence,
    _ inFileRef: CFURL,
    _ inFileType: MusicSequenceFileTypeID,
    _ inFlags: MusicSequenceFileFlags,
    _ inResolution: Int16
) -> OSStatus {
    var data: Unmanaged<CFData>?
    let status = MusicSequenceFileCreateData(inSequence, inFileType, inFlags, inResolution, &data)
    guard status == noErr, let data = data?.takeRetainedValue() else { return status }
    do {
        try (data as Data).write(to: inFileRef as URL, options: inFlags.contains(.eraseFile) ? [] : .withoutOverwriting)
        return noErr
    } catch {
        return -54
    }
}

/// A sequence as a MIDI file's bytes. `unimpErr` for iMelody.
@discardableResult
public func MusicSequenceFileCreateData(
    _ inSequence: MusicSequence,
    _ inFileType: MusicSequenceFileTypeID,
    _ inFlags: MusicSequenceFileFlags,
    _ inResolution: Int16,
    _ outData: UnsafeMutablePointer<Unmanaged<CFData>?>
) -> OSStatus {
    guard inFileType != .iMelodyType else { return unimpErr }
    outData.pointee = Unmanaged.passRetained(MIDIFile.data(sequence(inSequence), resolution: inResolution) as CFData)
    return noErr
}

/// Turns each track's events around, in the time they take up.
@discardableResult
public func MusicSequenceReverse(_ inSequence: MusicSequence) -> OSStatus {
    let sequence = sequence(inSequence)
    sequence.lock.withLock {
        for track in [sequence.tempoTrack!] + sequence.tracks {
            guard let first = track.events.first?.time, let last = track.events.last?.time else { continue }
            track.events.reverse()
            for event in track.events { event.time = first + last - event.time }
        }
    }
    return noErr
}

@discardableResult
public func MusicSequenceGetSecondsForBeats(
    _ inSequence: MusicSequence,
    _ inBeats: MusicTimeStamp,
    _ outSeconds: UnsafeMutablePointer<Float64>
) -> OSStatus {
    outSeconds.pointee = sequence(inSequence).seconds(at: inBeats)
    return noErr
}

@discardableResult
public func MusicSequenceGetBeatsForSeconds(
    _ inSequence: MusicSequence,
    _ inSeconds: Float64,
    _ outBeats: UnsafeMutablePointer<MusicTimeStamp>
) -> OSStatus {
    outBeats.pointee = sequence(inSequence).beats(at: inSeconds)
    return noErr
}

/// Frames a second and ticks a frame, as a MIDI file's resolution.
@discardableResult
public func MusicSequenceSetSMPTEResolution(_ fps: Int8, _ ticks: UInt8) -> Int16 {
    let frames = fps > 0 ? -fps : fps
    return Int16(bitPattern: UInt16(UInt8(bitPattern: frames)) << 8 | UInt16(ticks))
}

public func MusicSequenceGetSMPTEResolution(_ inRes: Int16, _ fps: UnsafeMutablePointer<Int8>, _ ticks: UnsafeMutablePointer<UInt8>) {
    fps.pointee = Int8(truncatingIfNeeded: inRes >> 8)
    ticks.pointee = UInt8(truncatingIfNeeded: inRes)
}

/// What the sequence's file says of it, by `kAFInfoDictionary_`'s keys.
@discardableResult
public func MusicSequenceGetInfoDictionary(_ inSequence: MusicSequence) -> CFDictionary {
    sequence(inSequence).information as NSDictionary
}

@discardableResult
public func MusicSequenceBeatsToBarBeatTime(
    _ inSequence: MusicSequence,
    _ inBeats: MusicTimeStamp,
    _ inSubbeatDivisor: UInt32,
    _ outBarBeatTime: UnsafeMutablePointer<CABarBeatTime>
) -> OSStatus {
    outBarBeatTime.pointee = sequence(inSequence).barBeatTime(at: inBeats, divisor: inSubbeatDivisor)
    return noErr
}

@discardableResult
public func MusicSequenceBarBeatTimeToBeats(
    _ inSequence: MusicSequence,
    _ inBarBeatTime: UnsafePointer<CABarBeatTime>,
    _ outBeats: UnsafeMutablePointer<MusicTimeStamp>
) -> OSStatus {
    outBeats.pointee = sequence(inSequence).beats(at: inBarBeatTime.pointee)
    return noErr
}
