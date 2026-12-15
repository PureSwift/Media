import CoreAudioTypes
import CoreVideo
import Foundation

/// A clock on the host's time, with a timeline of seconds, beats and bars
/// that's started and stopped, or follows MIDI it's given.
///
/// Linux has no CoreAudio devices or CoreMIDI endpoints: the timebase is the
/// host's time only, and MIDI comes by `CAClockParseMIDI` only.
final class CoreAudioClock: @unchecked Sendable {

    private struct Listener {
        let proc: CAClockListenerProc
        let userData: UnsafeMutableRawPointer
    }

    private static let hostFrequency = 1e9

    private let lock = NSRecursiveLock()
    private var listeners: [Listener] = []

    private var isRunning = false
    private var isArmed = false
    private var rate = 1.0
    /// Where the timeline was at a host time: where it is, when stopped.
    private var seconds = 0.0
    private var hostTime: UInt64 = 0
    /// Where it last started, or will.
    private var startSeconds = 0.0
    /// The host time it first started at.
    private var firstStart: UInt64?
    /// A tempo set while it runs, from where it was, until it stops.
    private var tempo: (seconds: Double, beats: Double, perSecond: Double)?

    private var tempoMap = [CATempoMapEntry(beats: 0, tempoBPM: 120)]
    private var meterTrack = [CAMeterTrackEntry(beats: 0, meterNumer: 4, meterDenom: 4)]
    private var smpteFormat = CAClockSMPTEFormat.type30
    private var smpteOffset = 0.0
    private var syncMode = CAClockSyncMode.internal
    private var syncSource: MIDIEndpointRef = 0
    private var midiDestinations: [MIDIEndpointRef] = []
    private var mtcDestinations: [MIDIEndpointRef] = []
    private var freewheelTime = 1.0
    private var sendsSongPosition: UInt32 = 1
    private var name: CFString = "" as NSString

    /// The MIDI clocks since the one it started at, and that one's beat.
    private var clocks = 0
    private var clockBeats = 0.0
    private var lastClock: UInt64 = 0
    /// The eight parts of a MIDI time code, as they come.
    private var quarterFrames = [UInt8](repeating: 0, count: 8)
    private var quartersSeen = 0
    private var freewheel = 0

    static func from(_ reference: CAClockRef) -> CoreAudioClock {
        Unmanaged<CoreAudioClock>.fromOpaque(UnsafeRawPointer(reference)).takeUnretainedValue()
    }

    // MARK: Listeners

    func add(_ proc: @escaping CAClockListenerProc, _ userData: UnsafeMutableRawPointer) {
        lock.withLock { listeners.append(Listener(proc: proc, userData: userData)) }
    }

    /// Apple's matches the function as well, which can't be compared here.
    func removeListener(_ userData: UnsafeMutableRawPointer) {
        lock.withLock { listeners.removeAll { $0.userData == userData } }
    }

    private func tell(_ message: CAClockMessage) {
        // Nothing comes with a message.
        for listener in lock.withLock({ listeners }) {
            listener.proc(listener.userData, message, UnsafeRawPointer(Unmanaged.passUnretained(self).toOpaque()))
        }
    }

    // MARK: The timeline

    private func seconds(at host: UInt64) -> Double {
        isRunning ? seconds + (Double(host) - Double(hostTime)) / Self.hostFrequency * rate : seconds
    }

    private func host(at seconds: Double) -> UInt64 {
        guard isRunning else { return AudioQueue.hostTime() }
        return UInt64(max(Double(hostTime) + (seconds - self.seconds) / rate * Self.hostFrequency, 0))
    }

    /// Where the tempos start, in seconds.
    private var tempos: [(seconds: Double, beats: Double, perSecond: Double)] {
        if let tempo, isRunning { return [tempo] }
        var map: [(seconds: Double, beats: Double, perSecond: Double)] = []
        for entry in tempoMap {
            let seconds = map.last.map { $0.seconds + (entry.beats - $0.beats) / $0.perSecond } ?? entry.beats * 60 / entry.tempoBPM
            map.append((seconds, entry.beats, entry.tempoBPM / 60))
        }
        return map
    }

    private func beats(at seconds: Double) -> Double {
        let tempos = tempos
        let tempo = tempos.last { $0.seconds <= seconds } ?? tempos[0]
        return tempo.beats + (seconds - tempo.seconds) * tempo.perSecond
    }

    private func seconds(atBeats beats: Double) -> Double {
        let tempos = tempos
        let tempo = tempos.last { $0.beats <= beats } ?? tempos[0]
        return tempo.seconds + (beats - tempo.beats) / tempo.perSecond
    }

    private func seconds(of time: CAClockTime) -> Double? {
        switch time.format {
        case .hostTime: seconds(at: time.time.hostTime)
        case .samples: time.time.samples / Self.hostFrequency
        case .beats: seconds(atBeats: time.time.beats)
        case .seconds: time.time.seconds
        case .smpteSeconds: time.time.seconds - smpteOffset
        case .absoluteSeconds:
            seconds(at: UInt64(max(Double(firstStart ?? hostTime) + time.time.seconds * Self.hostFrequency, 0)))
        // Apple's clocks have no way with this, either way.
        case .smpteTime: nil
        }
    }

    private func time(_ seconds: Double, _ format: CAClockTimeFormat) -> CAClockTime? {
        var time = CAClockTime()
        time.format = format
        switch format {
        case .hostTime: time.time.hostTime = host(at: seconds)
        case .samples: time.time.samples = seconds * Self.hostFrequency
        case .beats: time.time.beats = beats(at: seconds)
        case .seconds: time.time.seconds = seconds
        case .smpteSeconds: time.time.seconds = seconds + smpteOffset
        case .absoluteSeconds:
            time.time.seconds = firstStart.map { (Double(host(at: seconds)) - Double($0)) / Self.hostFrequency } ?? .nan
        case .smpteTime: return nil
        }
        return time
    }

    func currentTime(_ format: CAClockTimeFormat) -> CAClockTime? {
        lock.withLock { time(seconds(at: AudioQueue.hostTime()), format) }
    }

    func startTime(_ format: CAClockTimeFormat) -> CAClockTime? {
        lock.withLock { format == .absoluteSeconds ? nil : time(startSeconds, format) }
    }

    func translate(_ given: CAClockTime, _ format: CAClockTimeFormat) -> CAClockTime? {
        lock.withLock { seconds(of: given).flatMap { time($0, format) } }
    }

    func setCurrentTime(_ given: CAClockTime) -> OSStatus {
        let status: OSStatus = lock.withLock {
            guard !isRunning else { return kCAClock_CannotSetTimeError }
            guard let seconds = seconds(of: given) else { return kCAClock_InvalidTimeFormatError }
            self.seconds = seconds
            startSeconds = seconds
            return noErr
        }
        if status == noErr { tell(.startTimeSet) }
        return status
    }

    // MARK: Running

    /// Starts, or starts again from where it last did.
    func start() {
        lock.withLock { begin(at: AudioQueue.hostTime()) }
        tell(.started)
    }

    private func begin(at host: UInt64) {
        seconds = startSeconds
        hostTime = host
        tempo = nil
        isRunning = true
        firstStart = firstStart ?? host
    }

    func stop() {
        let stopped: Bool = lock.withLock {
            guard isRunning else { return false }
            let now = AudioQueue.hostTime()
            seconds = seconds(at: now)
            hostTime = now
            startSeconds = seconds
            tempo = nil
            isRunning = false
            freewheel += 1
            return true
        }
        if stopped { tell(.stopped) }
    }

    func arm() {
        lock.withLock { isArmed = true }
        tell(.armed)
    }

    func disarm() {
        lock.withLock { isArmed = false }
        tell(.disarmed)
    }

    var playRate: Double { lock.withLock { rate } }

    func setPlayRate(_ new: Double) -> OSStatus {
        guard new > 0 else { return kCAClock_InvalidPlayRateError }
        lock.withLock {
            let now = AudioQueue.hostTime()
            seconds = seconds(at: now)
            hostTime = now
            rate = new
        }
        return noErr
    }

    /// The tempo now, and the beat that is.
    var currentTempo: (tempo: Double, time: CAClockTime) {
        lock.withLock {
            let now = seconds(at: AudioQueue.hostTime())
            let tempos = tempos
            return ((tempos.last { $0.seconds <= now } ?? tempos[0]).perSecond * 60, time(now, .beats)!)
        }
    }

    func setCurrentTempo(_ new: Double, at given: CAClockTime?) -> OSStatus {
        lock.withLock {
            guard isRunning, new > 0 else { return kCAClock_CannotSetTimeError }
            var from = seconds(at: AudioQueue.hostTime())
            if let given {
                guard let seconds = seconds(of: given) else { return kCAClock_InvalidTimeFormatError }
                from = seconds
            }
            tempo = (from, beats(at: from), new / 60)
            return noErr
        }
    }

    // MARK: Bars

    private var meters: [(beat: Double, bar: Int, beats: Int, unit: Double)] {
        var map: [(beat: Double, bar: Int, beats: Int, unit: Double)] = []
        for entry in meterTrack {
            let unit = 4 / Double(max(entry.meterDenom, 1))
            let bar = map.last.map { $0.bar + Int(((entry.beats - $0.beat) / (Double($0.beats) * $0.unit)).rounded(.up)) } ?? 1
            map.append((entry.beats, bar, max(Int(entry.meterNumer), 1), unit))
        }
        return map
    }

    func barBeatTime(at beats: Double, divisor: UInt16) -> CABarBeatTime {
        let meters = lock.withLock { self.meters }
        let meter = meters.last { $0.beat <= beats } ?? meters[0]
        let inMeter = (beats - meter.beat) / meter.unit
        let bars = (inMeter / Double(meter.beats)).rounded(.down)
        let inBar = inMeter - bars * Double(meter.beats)
        let beat = inBar.rounded(.down)
        var time = CABarBeatTime()
        time.bar = Int32(Double(meter.bar) + bars)
        time.beat = UInt16(beat) + 1
        time.subbeat = UInt16(((inBar - beat) * meter.unit * Double(divisor)).rounded())
        time.subbeatDivisor = divisor
        return time
    }

    func beats(at time: CABarBeatTime) -> Double {
        let meters = lock.withLock { self.meters }
        let meter = meters.last { $0.bar <= Int(time.bar) } ?? meters[0]
        let whole = Double(Int(time.bar) - meter.bar) * Double(meter.beats) + Double(time.beat) - 1
        return meter.beat + whole * meter.unit + (time.subbeatDivisor == 0 ? 0 : Double(time.subbeat) / Double(time.subbeatDivisor))
    }

    // MARK: SMPTE

    /// A format's frames a second, counted whole, and how many numbers are
    /// left out of a minute's.
    private static func frames(_ format: CAClockSMPTEFormat) -> (rate: Int, dropped: Int) {
        switch format {
        case .type24, .type2398: (24, 0)
        case .type25: (25, 0)
        case .type30, .type2997: (30, 0)
        case .type30Drop, .type2997Drop: (30, 2)
        case .type50: (50, 0)
        case .type60, .type5994: (60, 0)
        case .type60Drop, .type5994Drop: (60, 4)
        @unknown default: (30, 0)
        }
    }

    func smpteTime(at seconds: Double, divisor: UInt16) -> SMPTETime {
        let format = lock.withLock { smpteFormat }
        let (rate, dropped) = Self.frames(format)
        let divisor = max(Int(divisor), 1)
        let day = 86400.0
        let inDay = seconds - (seconds / day).rounded(.down) * day
        let subframes = Int((inDay * Double(rate * divisor)).rounded())
        var frame = subframes / divisor
        if dropped > 0 {
            // Every minute but each tenth leaves its first numbers out.
            let minute = rate * 60 - dropped
            let tens = minute * 10 + dropped
            let (ten, rest) = (frame / tens, frame % tens)
            frame += dropped * 9 * ten + (rest > dropped ? dropped * max((rest - dropped) / minute, 0) : 0)
        }
        var time = SMPTETime()
        time.mType = format
        time.mSubframes = Int16(subframes % divisor)
        time.mSubframeDivisor = Int16(truncatingIfNeeded: divisor)
        time.mFrames = Int16(frame % rate)
        time.mSeconds = Int16(frame / rate % 60)
        time.mMinutes = Int16(frame / (rate * 60) % 60)
        time.mHours = Int16(frame / (rate * 3600) % 24)
        return time
    }

    func seconds(at time: SMPTETime) -> Double {
        let (rate, dropped) = Self.frames(time.mType)
        let minutes = Int(time.mHours) * 60 + Int(time.mMinutes)
        let frame = (minutes * 60 + Int(time.mSeconds)) * rate + Int(time.mFrames) - dropped * (minutes - minutes / 10)
        let part = time.mSubframeDivisor == 0 ? 0 : Double(time.mSubframes) / Double(time.mSubframeDivisor)
        return (Double(frame) + part) / Double(rate)
    }

    // MARK: MIDI

    /// Follows MIDI's clocks, or its time code, as the sync mode has it.
    func parse(_ list: UnsafePointer<MIDIPacketList>) {
        var packet = UnsafeRawPointer(list).advanced(by: MemoryLayout<MIDIPacketList>.offset(of: \.packet)!)
            .assumingMemoryBound(to: MIDIPacket.self)
        for _ in 0..<list.pointee.numPackets {
            let length = Int(packet.pointee.length)
            let start = UnsafeRawPointer(packet) + MemoryLayout<MIDIPacket>.offset(of: \.data)!
            let time = packet.pointee.timeStamp == 0 ? AudioQueue.hostTime() : packet.pointee.timeStamp
            parse(UnsafeRawBufferPointer(start: start, count: length), time)
            packet = UnsafePointer(MIDIPacketNext(packet))
        }
    }

    private func parse(_ bytes: UnsafeRawBufferPointer, _ time: UInt64) {
        let mode = lock.withLock { syncMode }
        var index = 0
        while index < bytes.count {
            let status = bytes[index]
            switch (mode, status) {
            case (.midiClockTransport, 0xFA):
                follow(from: 0, time)
            case (.midiClockTransport, 0xFB):
                follow(from: lock.withLock { beats(at: startSeconds) }, time)
            case (.midiClockTransport, 0xFC):
                stop()
            case (.midiClockTransport, 0xF8):
                clock(time)
            case (.midiClockTransport, 0xF2) where index + 2 < bytes.count:
                // A position is in sixteenths.
                let sixteenths = Int(bytes[index + 1]) | Int(bytes[index + 2]) << 7
                var position = CAClockTime()
                position.format = .beats
                position.time.beats = Double(sixteenths) / 4
                _ = setCurrentTime(position)
            case (.mtcTransport, 0xF1) where index + 1 < bytes.count:
                quarterFrame(bytes[index + 1], time)
            default:
                break
            }
            index += 1
            while index < bytes.count, bytes[index] & 0x80 == 0 { index += 1 }
        }
    }

    /// Starts at a beat, if it's armed to.
    private func follow(from beats: Double, _ time: UInt64) {
        let started: Bool = lock.withLock {
            guard isArmed else { return false }
            seconds = seconds(atBeats: beats)
            startSeconds = seconds
            begin(at: time)
            (clocks, clockBeats, lastClock) = (0, beats, time)
            return true
        }
        guard started else { return }
        tell(.startTimeSet)
        tell(.started)
    }

    /// 24 to a beat: the timeline's moved to each, and goes on at the speed
    /// they've come at.
    private func clock(_ time: UInt64) {
        lock.withLock {
            guard isRunning else { return }
            clocks += 1
            let beat = clockBeats + Double(clocks) / 24
            let new = seconds(atBeats: beat)
            let elapsed = (Double(time) - Double(lastClock)) / Self.hostFrequency
            if elapsed > 0 {
                let measured = (new - seconds(atBeats: beat - 1 / 24)) / elapsed
                rate = clocks < 3 ? measured : rate * 0.8 + measured * 0.2
            }
            (seconds, hostTime, lastClock) = (new, time, time)
        }
    }

    /// A time code comes in eight parts, two frames long.
    private func quarterFrame(_ byte: UInt8, _ time: UInt64) {
        let part = Int(byte >> 4 & 7)
        var message: [CAClockMessage] = []
        lock.withLock {
            quartersSeen = part == 0 ? 1 : part == quartersSeen ? quartersSeen + 1 : 0
            quarterFrames[part] = byte & 0xF
            guard part == 7, quartersSeen == 8 else { return }
            let parts = quarterFrames.map { Int($0) }
            let formats: [CAClockSMPTEFormat] = [.type24, .type25, .type30Drop, .type30]
            let format = formats[parts[7] >> 1 & 3]
            guard Self.frames(format) == Self.frames(smpteFormat) else {
                message = [.wrongSMPTEFormat]
                return
            }
            var code = SMPTETime()
            code.mType = format
            code.mFrames = Int16(parts[0] | parts[1] << 4)
            code.mSeconds = Int16(parts[2] | parts[3] << 4)
            code.mMinutes = Int16(parts[4] | parts[5] << 4)
            code.mHours = Int16(parts[6] | (parts[7] & 1) << 4)
            // It's of when its first part came.
            let new = seconds(at: code) + 1.75 / Double(Self.frames(format).rate) - smpteOffset
            if isRunning {
                (seconds, hostTime) = (new, time)
            } else if isArmed {
                startSeconds = new
                begin(at: time)
                message = [.startTimeSet, .started]
            }
            freewheel += 1
            let current = freewheel
            DispatchQueue.global().asyncAfter(deadline: .now() + freewheelTime) { [weak self] in
                guard let self, lock.withLock({ self.freewheel == current && self.isRunning }) else { return }
                stop()
            }
        }
        for message in message { tell(message) }
    }

    // MARK: Properties

    /// A choice as the byte Swift's enums are, for those who ask for that
    /// many.
    func byte(_ id: CAClockPropertyID) -> [UInt8]? {
        lock.withLock {
            switch id {
            case .internalTimebase: AudioQueue.bytes(CAClockTimebase.hostTime)
            case .syncMode: AudioQueue.bytes(syncMode)
            case .smpteFormat: AudioQueue.bytes(smpteFormat)
            default: nil
            }
        }
    }

    /// A property's bytes and whether it can be set, or why there are none.
    func property(_ id: CAClockPropertyID) -> (OSStatus, [UInt8], Bool) {
        lock.withLock {
            switch id {
            case .internalTimebase: (noErr, AudioQueue.bytes(CAClockTimebase.hostTime.rawValue), true)
            case .timebaseSource: (kCAClock_InvalidTimebaseSourceError, [], false)
            case .syncMode: (noErr, AudioQueue.bytes(syncMode.rawValue), true)
            case .syncSource: syncMode == .internal ? (kCAClock_InvalidSyncModeError, [], false) : (noErr, AudioQueue.bytes(syncSource), true)
            case .smpteFormat: (noErr, AudioQueue.bytes(smpteFormat.rawValue), true)
            case .smpteOffset: (noErr, AudioQueue.bytes(smpteOffset), true)
            case .midiClockDestinations: (noErr, midiDestinations.flatMap { AudioQueue.bytes($0) }, true)
            case .mtcDestinations: (noErr, mtcDestinations.flatMap { AudioQueue.bytes($0) }, true)
            case .mtcFreewheelTime: (noErr, AudioQueue.bytes(freewheelTime), true)
            case .tempoMap: (noErr, tempoMap.withUnsafeBytes { Array($0) }, true)
            case .meterTrack: (noErr, meterTrack.withUnsafeBytes { Array($0) }, true)
            // Borrowed: the clock's.
            case .name: (noErr, AudioQueue.bytes(UInt(bitPattern: Unmanaged.passUnretained(name).toOpaque())), true)
            case .sendMIDISPP: (noErr, AudioQueue.bytes(sendsSongPosition), true)
            }
        }
    }

    func setProperty(_ id: CAClockPropertyID, _ data: UnsafeRawPointer, _ size: Int) -> OSStatus {
        func value<T>(_ type: T.Type) -> T? { size == MemoryLayout<T>.size ? data.loadUnaligned(as: T.self) : nil }
        func values<T>(_ type: T.Type) -> [T]? {
            guard size % MemoryLayout<T>.stride == 0 else { return nil }
            return (0..<size / MemoryLayout<T>.stride).map { data.loadUnaligned(fromByteOffset: $0 * MemoryLayout<T>.stride, as: T.self) }
        }
        // Swift's enums are a byte here, and C's four: a value of either's
        // taken, and a byte with C's size, as `4` says for both.
        func choice<T: RawRepresentable>(_ choices: [T]) -> T? where T.RawValue == UInt32 {
            if size == 4, let found = T(rawValue: data.loadUnaligned(as: UInt32.self)) { return found }
            let byte = data.load(as: UInt8.self)
            return choices.first { AudioQueue.bytes($0) == [byte] }
        }
        return lock.withLock {
            switch id {
            case .internalTimebase:
                guard size == 4 || size == MemoryLayout<CAClockTimebase>.size else { return kCAClock_InvalidPropertySizeError }
                // There are no audio devices' clocks here to go by.
                return choice([CAClockTimebase.hostTime, .audioDevice, .audioOutputUnit]) == .hostTime ? noErr : kCAClock_InvalidTimebaseError
            case .timebaseSource:
                return kCAClock_InvalidTimebaseSourceError
            case .syncMode:
                guard size == 4 || size == MemoryLayout<CAClockSyncMode>.size else { return kCAClock_InvalidPropertySizeError }
                guard let mode = choice([CAClockSyncMode.internal, .midiClockTransport, .mtcTransport]) else { return kCAClock_InvalidSyncModeError }
                syncMode = mode
            case .syncSource:
                guard syncMode != .internal else { return kCAClock_InvalidSyncModeError }
                guard let new = value(MIDIEndpointRef.self) else { return kCAClock_InvalidPropertySizeError }
                syncSource = new
            case .smpteFormat:
                guard size == 4 || size == MemoryLayout<CAClockSMPTEFormat>.size else { return kCAClock_InvalidPropertySizeError }
                guard let format = choice((0..<12).compactMap { CAClockSMPTEFormat(rawValue: $0) }) else { return kCAClock_InvalidSMPTEFormatError }
                smpteFormat = format
            case .smpteOffset:
                guard let new = value(Float64.self) else { return kCAClock_InvalidPropertySizeError }
                smpteOffset = new
            case .midiClockDestinations:
                guard let new = values(MIDIEndpointRef.self) else { return kCAClock_InvalidPropertySizeError }
                midiDestinations = new
            case .mtcDestinations:
                guard let new = values(MIDIEndpointRef.self) else { return kCAClock_InvalidPropertySizeError }
                mtcDestinations = new
            case .mtcFreewheelTime:
                guard let new = value(Float64.self) else { return kCAClock_InvalidPropertySizeError }
                freewheelTime = new
            case .tempoMap:
                guard let new = values(CATempoMapEntry.self), !new.isEmpty, new.allSatisfy({ $0.tempoBPM > 0 }) else {
                    return kCAClock_InvalidPropertySizeError
                }
                tempoMap = new.sorted { $0.beats < $1.beats }
            case .meterTrack:
                guard let new = values(CAMeterTrackEntry.self), !new.isEmpty else { return kCAClock_InvalidPropertySizeError }
                meterTrack = new.sorted { $0.beats < $1.beats }
            case .name:
                guard size == MemoryLayout<UnsafeRawPointer>.size, let object = data.loadUnaligned(as: UnsafeRawPointer?.self) else {
                    return kCAClock_InvalidPropertySizeError
                }
                name = Unmanaged<CFString>.fromOpaque(object).takeUnretainedValue()
            case .sendMIDISPP:
                guard let new = value(UInt32.self) else { return kCAClock_InvalidPropertySizeError }
                sendsSongPosition = new
            }
            return noErr
        }
    }
}

// MARK: - Functions

private func clock(_ reference: CAClockRef) -> CoreAudioClock { .from(reference) }

/// A stopped clock, at 0.
@discardableResult
public func CAClockNew(_ inReservedFlags: UInt32, _ outCAClock: UnsafeMutablePointer<CAClockRef?>) -> OSStatus {
    outCAClock.pointee = CAClockRef(Unmanaged.passRetained(CoreAudioClock()).toOpaque())
    return noErr
}

@discardableResult
public func CAClockDispose(_ inCAClock: CAClockRef) -> OSStatus {
    Unmanaged.passUnretained(clock(inCAClock)).release()
    return noErr
}

@discardableResult
public func CAClockGetPropertyInfo(
    _ inCAClock: CAClockRef,
    _ inPropertyID: CAClockPropertyID,
    _ outSize: UnsafeMutablePointer<UInt32>?,
    _ outWritable: UnsafeMutablePointer<DarwinBoolean>?
) -> OSStatus {
    let (status, bytes, writable) = clock(inCAClock).property(inPropertyID)
    guard status == noErr else { return status }
    outSize?.pointee = UInt32(bytes.count)
    outWritable?.pointee = DarwinBoolean(writable)
    return noErr
}

/// A property's value: `kCAClock_InvalidPropertySizeError` if it doesn't
/// fit.
///
/// A choice, as of the SMPTE format, is four bytes as with Apple's, or
/// Swift's enum with the size that has: `MemoryLayout<T>.size`, not 4, has
/// to be asked for to get one into a variable.
@discardableResult
public func CAClockGetProperty(
    _ inCAClock: CAClockRef,
    _ inPropertyID: CAClockPropertyID,
    _ ioPropertyDataSize: UnsafeMutablePointer<UInt32>,
    _ outPropertyData: UnsafeMutableRawPointer
) -> OSStatus {
    var (status, bytes, _) = clock(inCAClock).property(inPropertyID)
    guard status == noErr else { return status }
    if ioPropertyDataSize.pointee == 1, let byte = clock(inCAClock).byte(inPropertyID) { bytes = byte }
    guard Int(ioPropertyDataSize.pointee) >= bytes.count else { return kCAClock_InvalidPropertySizeError }
    if !bytes.isEmpty { bytes.withUnsafeBytes { outPropertyData.copyMemory(from: $0.baseAddress!, byteCount: $0.count) } }
    // Only those of any length say how long they were, as Apple's.
    if inPropertyID == .tempoMap || inPropertyID == .meterTrack { ioPropertyDataSize.pointee = UInt32(bytes.count) }
    return noErr
}

@discardableResult
public func CAClockSetProperty(
    _ inCAClock: CAClockRef,
    _ inPropertyID: CAClockPropertyID,
    _ inPropertyDataSize: UInt32,
    _ inPropertyData: UnsafeRawPointer
) -> OSStatus {
    clock(inCAClock).setProperty(inPropertyID, inPropertyData, Int(inPropertyDataSize))
}

/// Tells `inListenerProc` when the clock starts, stops and is set.
@discardableResult
public func CAClockAddListener(
    _ inCAClock: CAClockRef, _ inListenerProc: @escaping CAClockListenerProc, _ inUserData: UnsafeMutableRawPointer
) -> OSStatus {
    clock(inCAClock).add(inListenerProc, inUserData)
    return noErr
}

@discardableResult
public func CAClockRemoveListener(
    _ inCAClock: CAClockRef, _ inListenerProc: @escaping CAClockListenerProc, _ inUserData: UnsafeMutableRawPointer
) -> OSStatus {
    clock(inCAClock).removeListener(inUserData)
    return noErr
}

/// Starts the clock, or has it start again from where it last did.
@discardableResult
public func CAClockStart(_ inCAClock: CAClockRef) -> OSStatus {
    clock(inCAClock).start()
    return noErr
}

@discardableResult
public func CAClockStop(_ inCAClock: CAClockRef) -> OSStatus {
    clock(inCAClock).stop()
    return noErr
}

/// Has the clock start when the MIDI it follows does.
@discardableResult
public func CAClockArm(_ inCAClock: CAClockRef) -> OSStatus {
    clock(inCAClock).arm()
    return noErr
}

@discardableResult
public func CAClockDisarm(_ inCAClock: CAClockRef) -> OSStatus {
    clock(inCAClock).disarm()
    return noErr
}

/// Sets where the clock is and will start from:
/// `kCAClock_CannotSetTimeError` while it runs.
@discardableResult
public func CAClockSetCurrentTime(_ inCAClock: CAClockRef, _ inTime: UnsafePointer<CAClockTime>) -> OSStatus {
    clock(inCAClock).setCurrentTime(inTime.pointee)
}

@discardableResult
public func CAClockGetCurrentTime(
    _ inCAClock: CAClockRef, _ inTimeFormat: CAClockTimeFormat, _ outTime: UnsafeMutablePointer<CAClockTime>
) -> OSStatus {
    guard let time = clock(inCAClock).currentTime(inTimeFormat) else { return kCAClock_InvalidTimeFormatError }
    outTime.pointee = time
    return noErr
}

/// Where the clock last started, or will.
@discardableResult
public func CAClockGetStartTime(
    _ inCAClock: CAClockRef, _ inTimeFormat: CAClockTimeFormat, _ outTime: UnsafeMutablePointer<CAClockTime>
) -> OSStatus {
    guard let time = clock(inCAClock).startTime(inTimeFormat) else { return kCAClock_InvalidTimeFormatError }
    outTime.pointee = time
    return noErr
}

/// A time in another format.
@discardableResult
public func CAClockTranslateTime(
    _ inCAClock: CAClockRef,
    _ inTime: UnsafePointer<CAClockTime>,
    _ inOutputTimeFormat: CAClockTimeFormat,
    _ outTime: UnsafeMutablePointer<CAClockTime>
) -> OSStatus {
    guard let time = clock(inCAClock).translate(inTime.pointee, inOutputTimeFormat) else { return kCAClock_InvalidTimeFormatError }
    outTime.pointee = time
    return noErr
}

/// The tempo now, and where the clock is, in beats.
@discardableResult
public func CAClockGetCurrentTempo(
    _ inCAClock: CAClockRef, _ outTempo: UnsafeMutablePointer<CAClockTempo>, _ outTimestamp: UnsafeMutablePointer<CAClockTime>?
) -> OSStatus {
    let (tempo, time) = clock(inCAClock).currentTempo
    outTempo.pointee = tempo
    outTimestamp?.pointee = time
    return noErr
}

/// Sets a running clock's tempo, until it stops.
@discardableResult
public func CAClockSetCurrentTempo(
    _ inCAClock: CAClockRef, _ inTempo: CAClockTempo, _ inTimestamp: UnsafePointer<CAClockTime>?
) -> OSStatus {
    clock(inCAClock).setCurrentTempo(inTempo, at: inTimestamp?.pointee)
}

@discardableResult
public func CAClockGetPlayRate(_ inCAClock: CAClockRef, _ outPlayRate: UnsafeMutablePointer<Float64>) -> OSStatus {
    outPlayRate.pointee = clock(inCAClock).playRate
    return noErr
}

/// How many of its seconds go by in one, above 0.
@discardableResult
public func CAClockSetPlayRate(_ inCAClock: CAClockRef, _ inPlayRate: Float64) -> OSStatus {
    clock(inCAClock).setPlayRate(inPlayRate)
}

@discardableResult
public func CAClockBeatsToBarBeatTime(
    _ inCAClock: CAClockRef,
    _ inBeats: CAClockBeats,
    _ inSubbeatDivisor: UInt16,
    _ outBarBeatTime: UnsafeMutablePointer<CABarBeatTime>
) -> OSStatus {
    outBarBeatTime.pointee = clock(inCAClock).barBeatTime(at: inBeats, divisor: inSubbeatDivisor)
    return noErr
}

@discardableResult
public func CAClockBarBeatTimeToBeats(
    _ inCAClock: CAClockRef, _ inBarBeatTime: UnsafePointer<CABarBeatTime>, _ outBeats: UnsafeMutablePointer<CAClockBeats>
) -> OSStatus {
    outBeats.pointee = clock(inCAClock).beats(at: inBarBeatTime.pointee)
    return noErr
}

/// Gives a clock MIDI to follow, as its sync mode has it.
@discardableResult
public func CAClockParseMIDI(_ inCAClock: CAClockRef, _ inMIDIPacketList: UnsafePointer<MIDIPacketList>) -> OSStatus {
    clock(inCAClock).parse(inMIDIPacketList)
    return noErr
}

@discardableResult
public func CAClockSMPTETimeToSeconds(
    _ inCAClock: CAClockRef, _ inSMPTETime: UnsafePointer<SMPTETime>, _ outSeconds: UnsafeMutablePointer<CAClockSeconds>
) -> OSStatus {
    outSeconds.pointee = clock(inCAClock).seconds(at: inSMPTETime.pointee)
    return noErr
}

/// Seconds as hours, minutes, seconds and frames in the clock's format.
@discardableResult
public func CAClockSecondsToSMPTETime(
    _ inCAClock: CAClockRef,
    _ inSeconds: CAClockSeconds,
    _ inSubframeDivisor: UInt16,
    _ outSMPTETime: UnsafeMutablePointer<SMPTETime>
) -> OSStatus {
    outSMPTETime.pointee = clock(inCAClock).smpteTime(at: inSeconds, divisor: inSubframeDivisor)
    return noErr
}
