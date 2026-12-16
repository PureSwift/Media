#if os(Linux)
import AudioToolbox
import CoreMIDI
import Foundation
import Synchronization
import Testing

@Suite struct CoreMIDITests {
    @Test func umpRoutesToMatchingPortsAndDestinations() throws {
        let receipts = Mutex<[UInt32]>([])
        let messages: [UInt32] = [0x10f80000, 0x40903c00, 0xffff0000]
        let receive: MIDIReceiveBlock = { list, context in
            #expect(list.pointee.protocol == ._2_0)
            #expect(list.pointee.numPackets == 1)
            #expect(list.pointee.packet.timeStamp == 99)
            #expect(list.pointee.packet.wordCount == 3)
            #expect(list.pointee.packet.words.0 == 0x10f80000)
            #expect(list.pointee.packet.words.1 == 0x40903c00)
            receipts.withLock { $0.append(context == nil ? 0 : 1) }
        }
        var client: UInt32 = 0
        try #require(MIDIClientCreate("UMP", nil, nil, &client) == 0)
        defer { _ = MIDIClientDispose(client) }
        var input: UInt32 = 0, output: UInt32 = 0, source: UInt32 = 0, destination: UInt32 = 0
        try #require(MIDIInputPortCreateWithProtocol(client, "In", ._2_0, &input, receive) == 0)
        try #require(MIDIOutputPortCreate(client, "Out", &output) == 0)
        try #require(MIDISourceCreateWithProtocol(client, "Source", ._2_0, &source) == 0)
        try #require(MIDIDestinationCreateWithProtocol(client, "Destination", ._2_0, &destination, receive) == 0)
        try #require(MIDIPortConnectSource(input, source, UnsafeMutableRawPointer(bitPattern: 42)) == 0)
        var list = MIDIEventList()
        try withUnsafeMutablePointer(to: &list) { list in
            let first = MIDIEventListInit(list, ._2_0)
            try #require(MIDIEventListAdd(list, MemoryLayout<MIDIEventList>.stride, first, 99, messages.count, messages) != nil)
            #expect(MIDISendEventList(output, destination, list) == 0)
            #expect(MIDIReceivedEventList(source, list) == 0)
            #expect(MIDIPortDisconnectSource(input, source) == 0)
            #expect(MIDIReceivedEventList(source, list) == 0)
            first.pointee.wordCount = 2
            #expect(MIDISendEventList(output, destination, list) != 0)
            first.pointee.wordCount = 3
            list.pointee.protocol = ._1_0
            #expect(MIDISendEventList(output, destination, list) != 0)
        }
        #expect(receipts.withLock { $0 } == [0, 1])
    }

    @Test func packetLayoutAndCapacity() throws {
        #expect(MemoryLayout<MIDIPacketList>.offset(of: \.packet) == 4)
        #expect(MemoryLayout<MIDIPacket>.offset(of: \.data) == 10)
        #expect(MemoryLayout<MIDIPacket>.stride == 268)
        let list = UnsafeMutablePointer<MIDIPacketList>.allocate(capacity: 1)
        list.initialize(to: MIDIPacketList())
        defer { list.deinitialize(count: 1); list.deallocate() }
        let first = MIDIPacketListInit(list)
        let bytes: [UInt8] = [0x90, 60, 90]
        let time: UInt64 = 0x123456789abcdef0
        #expect(MIDIPacketListAdd(list, 16, first, time, 3, bytes) == nil)
        #expect(list.pointee.numPackets == 0)
        #expect(MIDIPacketListAdd(list, 17, first, time, 3, bytes) == first)
        #expect(first.pointee.timeStamp == time)
        #if arch(arm) || arch(arm64)
        let capacity = 33
        #else
        let capacity = 30
        #endif
        let next = try #require(MIDIPacketListAdd(list, capacity, first, time + 1, 3, bytes))
        #expect(next == MIDIPacketNext(first))
        #expect(list.pointee.numPackets == 2)
        #expect(MIDIPacketListAdd(list, capacity, next, time + 1, 3, bytes) == nil)
        #expect(UnsafeRawPointer(next).loadUnaligned(fromByteOffset: 8, as: UInt16.self) == 3)
        var events = MIDIEventList()
        withUnsafeMutablePointer(to: &events) { list in
            let start = MIDIEventListInit(list, ._2_0)
            let words: [UInt32] = [0x40903c00, 0x7fff0000]
            #expect(MIDIEventListAdd(list, 28, start, time, 2, words) == start)
            #expect(MIDIEventListAdd(list, 28, start, time, 2, words) == nil)
            #expect(start.pointee.wordCount == 2)
        }
    }

    @Test func portsAndSources() throws {
        var client: MIDIClientRef = 0, source: MIDIEndpointRef = 0, port: MIDIPortRef = 0
        #expect(MIDIClientCreate("Test", nil, nil, &client) == 0)
        defer { MIDIClientDispose(client) }
        #expect(MIDISourceCreate(client, "Keys", &source) == 0)
        let values = Mutex<[UInt64]>([])
        let read: MIDIReadProc = { packets, context, connection in
            guard Int(bitPattern: context) == 9, Int(bitPattern: connection) == 11 else { return }
            values.withLock { $0.append(packets.pointee.packet.timeStamp) }
        }
        #expect(MIDIInputPortCreate(client, "Input", read, UnsafeMutableRawPointer(bitPattern: 9), &port) == 0)
        #expect(MIDIPortConnectSource(port, source, UnsafeMutableRawPointer(bitPattern: 11)) == 0)
        var list = MIDIPacketList()
        list.numPackets = 1
        list.packet.timeStamp = 42
        list.packet.length = 1
        list.packet.data.0 = 0xf8
        #expect(MIDIReceived(source, &list) == 0)
        #expect(MIDIPortDisconnectSource(port, source) == 0)
        #expect(MIDIReceived(source, &list) == 0)
        #expect(values.withLock { $0 } == [42])
        #expect(MIDIEndpointDispose(source) == 0)
        #expect(MIDIReceived(source, &list) == kMIDIUnknownEndpoint)
    }

    @Test func playerSendsMessagesAndReleasesNotes() throws {
        var client: MIDIClientRef = 0, endpoint: MIDIEndpointRef = 0
        #expect(MIDIClientCreate("Player", nil, nil, &client) == 0)
        defer { MIDIClientDispose(client) }
        let log = Mutex<[[UInt8]]>([])
        let arrived = DispatchSemaphore(value: 0)
        let read: MIDIReadProc = { list, _, _ in
            let p = list.pointee.packet
            let message = withUnsafeBytes(of: p.data) { Array($0.prefix(Int(p.length))) }
            log.withLock { $0.append(message) }
            arrived.signal()
        }
        #expect(MIDIDestinationCreate(client, "Virtual", read, nil, &endpoint) == 0)
        var sequence: MusicSequence?, player: MusicPlayer?, track: MusicTrack?
        #expect(NewMusicSequence(&sequence) == 0)
        let song = try #require(sequence)
        defer { DisposeMusicSequence(song) }
        #expect(MusicSequenceSetMIDIEndpoint(song, endpoint) == 0)
        #expect(MusicSequenceNewTrack(song, &track) == 0)
        let part = try #require(track)
        var program = MIDIChannelMessage()
        program.status = 0xc1
        program.data1 = 8
        #expect(MusicTrackNewMIDIChannelEvent(part, 0, &program) == 0)
        var note = MIDINoteMessage()
        note.channel = 1
        note.note = 60
        note.velocity = 100
        note.releaseVelocity = 20
        note.duration = 0.05
        #expect(MusicTrackNewMIDINoteEvent(part, 0, &note) == 0)
        #expect(NewMusicPlayer(&player) == 0)
        let transport = try #require(player)
        defer { DisposeMusicPlayer(transport) }
        #expect(MusicPlayerSetSequence(transport, song) == 0)
        #expect(MusicPlayerStart(transport) == 0)
        for _ in 0..<3 { #expect(arrived.wait(timeout: .now() + 3) == .success) }
        #expect(MusicPlayerStop(transport) == 0)
        #expect(log.withLock { $0 } == [[0xc1, 8], [0x91, 60, 100], [0x81, 60, 20]])
    }
}
#endif
