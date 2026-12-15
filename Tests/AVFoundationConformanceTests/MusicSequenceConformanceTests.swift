import AudioToolbox
import Foundation
import Testing

/// What Apple's music sequences, tracks and players do, by Apple's
/// AudioToolbox on its platforms, and by this package's on Linux.
@Suite(.serialized) struct MusicSequenceConformanceTests {

    private func sequence() throws -> MusicSequence {
        var sequence: MusicSequence?
        #expect(NewMusicSequence(&sequence) == noErr)
        return try #require(sequence)
    }

    private func track(_ sequence: MusicSequence, notes: [(MusicTimeStamp, UInt8)] = [], duration: Float32 = 1) throws -> MusicTrack {
        var made: MusicTrack?
        #expect(MusicSequenceNewTrack(sequence, &made) == noErr)
        let track = try #require(made)
        for (time, note) in notes {
            var message = MIDINoteMessage(channel: 0, note: note, velocity: 100, releaseVelocity: 64, duration: duration)
            #expect(MusicTrackNewMIDINoteEvent(track, time, &message) == noErr)
        }
        return track
    }

    /// A track's notes, as "time:note".
    private func notes(_ track: MusicTrack) -> [String] {
        events(track) { time, type, data in
            type == kMusicEventType_MIDINoteMessage ? "\(time):\(data.load(as: MIDINoteMessage.self).note)" : nil
        }
    }

    private func events<T>(_ track: MusicTrack, _ read: (MusicTimeStamp, MusicEventType, UnsafeRawPointer) -> T?) -> [T] {
        var made: MusicEventIterator?
        guard NewMusicEventIterator(track, &made) == noErr, let iterator = made else { return [] }
        defer { DisposeMusicEventIterator(iterator) }
        var found: [T] = []
        var has: DarwinBoolean = false
        MusicEventIteratorHasCurrentEvent(iterator, &has)
        while has.boolValue {
            var time = 0.0
            var type: MusicEventType = 0
            var data: UnsafeRawPointer?
            var size: UInt32 = 0
            MusicEventIteratorGetEventInfo(iterator, &time, &type, &data, &size)
            if let data, let event = read(time, type, data) { found.append(event) }
            MusicEventIteratorNextEvent(iterator)
            MusicEventIteratorHasCurrentEvent(iterator, &has)
        }
        return found
    }

    private func length(_ track: MusicTrack) -> MusicTimeStamp {
        var length = 0.0
        var size: UInt32 = 8
        MusicTrackGetProperty(track, kSequenceTrackProperty_TrackLength, &length, &size)
        return length
    }

    @Test func itStartsEmptyAndInBeats() throws {
        let sequence = try sequence()
        var count: UInt32 = 9
        #expect(MusicSequenceGetTrackCount(sequence, &count) == noErr)
        #expect(count == 0)
        var type = MusicSequenceType.samples
        #expect(MusicSequenceGetSequenceType(sequence, &type) == noErr)
        #expect(type == .beats)
        #expect(DisposeMusicSequence(sequence) == noErr)
    }

    @Test func aTrackIsAsLongAsItsNotes() throws {
        let sequence = try sequence()
        defer { DisposeMusicSequence(sequence) }
        let track = try track(sequence, notes: [(0, 60), (1, 61), (2, 62), (3, 63)], duration: 0.5)
        #expect(length(track) == 3.5)
        #expect(notes(track) == ["0.0:60", "1.0:61", "2.0:62", "3.0:63"])
        var longer = 5.0
        #expect(MusicTrackSetProperty(track, kSequenceTrackProperty_TrackLength, &longer, 8) == noErr)
        #expect(length(track) == 5)
    }

    @Test func anIteratorGoesThroughItsEvents() throws {
        let sequence = try sequence()
        defer { DisposeMusicSequence(sequence) }
        let track = try track(sequence, notes: [(0, 60), (1, 61), (2, 62), (3, 63)], duration: 0.5)
        var made: MusicEventIterator?
        #expect(NewMusicEventIterator(track, &made) == noErr)
        let iterator = try #require(made)
        defer { DisposeMusicEventIterator(iterator) }

        func time() -> MusicTimeStamp? {
            var time = -1.0
            var type: MusicEventType = 0
            var data: UnsafeRawPointer?
            var size: UInt32 = 0
            return MusicEventIteratorGetEventInfo(iterator, &time, &type, &data, &size) == noErr ? time : nil
        }
        #expect(MusicEventIteratorPreviousEvent(iterator) == kAudioToolboxErr_StartOfTrack)
        #expect(time() == 0)
        for _ in 0..<4 { #expect(MusicEventIteratorNextEvent(iterator) == noErr) }
        #expect(time() == nil)
        #expect(MusicEventIteratorNextEvent(iterator) == kAudioToolboxErr_EndOfTrack)
        #expect(MusicEventIteratorPreviousEvent(iterator) == noErr)
        #expect(time() == 3)
        MusicEventIteratorSeek(iterator, 1.5)
        #expect(time() == 2)
        MusicEventIteratorSeek(iterator, 0)
        // Where it was has another event once one is moved.
        #expect(MusicEventIteratorSetEventTime(iterator, 2.5) == noErr)
        #expect(time() == 1)
        #expect(notes(track) == ["1.0:61", "2.0:62", "2.5:60", "3.0:63"])
        #expect(MusicEventIteratorDeleteEvent(iterator) == noErr)
        #expect(time() == 2)
        #expect(notes(track) == ["2.0:62", "2.5:60", "3.0:63"])
    }

    @Test func eventsAreCopiedCutAndMoved() throws {
        let sequence = try sequence()
        defer { DisposeMusicSequence(sequence) }
        let source = try track(sequence, notes: (0..<6).map { (Double($0), UInt8(60 + $0)) })
        let copy = try track(sequence)
        #expect(MusicTrackCopyInsert(source, 1, 3, copy, 0) == noErr)
        #expect(notes(copy) == ["0.0:61", "1.0:62"])
        #expect(MusicTrackCopyInsert(source, 4, 6, copy, 1) == noErr)
        #expect(notes(copy) == ["0.0:61", "1.0:64", "2.0:65", "3.0:62"])
        #expect(MusicTrackClear(source, 1, 3) == noErr)
        #expect(notes(source) == ["0.0:60", "3.0:63", "4.0:64", "5.0:65"])
        #expect(MusicTrackCut(source, 1, 3) == noErr)
        #expect(notes(source) == ["0.0:60", "1.0:63", "2.0:64", "3.0:65"])
    }

    @Test func theTempoTrackTellsBeatsFromSeconds() throws {
        let sequence = try sequence()
        defer { DisposeMusicSequence(sequence) }
        var seconds = 0.0
        MusicSequenceGetSecondsForBeats(sequence, 4, &seconds)
        #expect(seconds == 2)
        var found: MusicTrack?
        #expect(MusicSequenceGetTempoTrack(sequence, &found) == noErr)
        let tempo = try #require(found)
        MusicTrackNewExtendedTempoEvent(tempo, 0, 90)
        MusicTrackNewExtendedTempoEvent(tempo, 2, 180)
        MusicSequenceGetSecondsForBeats(sequence, 4, &seconds)
        #expect(abs(seconds - 2) < 1e-9)
        var beats = 0.0
        MusicSequenceGetBeatsForSeconds(sequence, 2, &beats)
        #expect(abs(beats - 4) < 1e-9)
    }

    @Test func beatsAreCountedInBars() throws {
        let sequence = try sequence()
        defer { DisposeMusicSequence(sequence) }
        // Apple's crashes with nothing on the tempo track.
        var tempo: MusicTrack?
        MusicSequenceGetTempoTrack(sequence, &tempo)
        MusicTrackNewExtendedTempoEvent(try #require(tempo), 0, 120)
        var time = CABarBeatTime()
        #expect(MusicSequenceBeatsToBarBeatTime(sequence, 4.25, 480, &time) == noErr)
        let counted = [Int(time.bar), Int(time.beat), Int(time.subbeat), Int(time.subbeatDivisor)]
        #expect(counted == [2, 1, 120, 480])
        var beats = 0.0
        #expect(MusicSequenceBarBeatTimeToBeats(sequence, &time, &beats) == noErr)
        #expect(beats == 4.25)
    }

    @Test func aFileKeepsItsTracks() throws {
        let sequence = try sequence()
        defer { DisposeMusicSequence(sequence) }
        _ = try track(sequence, notes: [(0, 60), (1, 61)])
        _ = try track(sequence, notes: [(0.5, 72)])
        var data: Unmanaged<CFData>?
        #expect(MusicSequenceFileCreateData(sequence, .midiType, [], 480, &data) == noErr)
        let file = try #require(data).takeRetainedValue() as Data
        #expect(file.prefix(4) == Data("MThd".utf8))

        let read = try self.sequence()
        defer { DisposeMusicSequence(read) }
        #expect(MusicSequenceFileLoadData(read, file as CFData, .anyType, []) == noErr)
        var count: UInt32 = 0
        MusicSequenceGetTrackCount(read, &count)
        #expect(count == 2)
        var first: MusicTrack?
        #expect(MusicSequenceGetIndTrack(read, 0, &first) == noErr)
        #expect(notes(try #require(first)) == ["0.0:60", "1.0:61"])
        #expect(MusicSequenceFileLoadData(read, Data([1, 2, 3]) as CFData, .anyType, []) != noErr)
    }

    @Test func itPlaysFromTheStart() async throws {
        let sequence = try sequence()
        let track = try track(sequence)
        final class Times: @unchecked Sendable { let lock = NSLock(); var beats: [MusicTimeStamp] = [] }
        let times = Times()
        #expect(MusicSequenceSetUserCallback(sequence, { data, _, _, time, _, _, _ in
            let times = Unmanaged<Times>.fromOpaque(data!).takeUnretainedValue()
            times.lock.withLock { times.beats.append(time) }
        }, Unmanaged.passUnretained(times).toOpaque()) == noErr)
        for time in [0.0, 0.2] {
            var event = MusicEventUserData(length: 1, data: 7)
            #expect(MusicTrackNewUserEvent(track, time, &event) == noErr)
        }
        var made: MusicPlayer?
        #expect(NewMusicPlayer(&made) == noErr)
        let player = try #require(made)
        #expect(MusicPlayerSetSequence(player, sequence) == noErr)
        var playing: DarwinBoolean = true
        #expect(MusicPlayerIsPlaying(player, &playing) == noErr)
        #expect(playing == false)
        #expect(MusicPlayerStart(player) == noErr)
        MusicPlayerIsPlaying(player, &playing)
        #expect(playing == true)
        for _ in 0..<40 where times.lock.withLock({ times.beats.count }) < 2 { try await Task.sleep(nanoseconds: 50_000_000) }
        #expect(MusicPlayerStop(player) == noErr)
        #expect(times.lock.withLock { times.beats } == [0, 0.2])
        DisposeMusicPlayer(player)
        DisposeMusicSequence(sequence)
    }
}
