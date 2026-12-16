import MIDI
import Synchronization
import Testing

@Suite struct MIDITests {
    @Test func messages() throws {
        #expect(try MIDIMessage.noteOn(60, velocity: 100, channel: 2).bytes == [0x92, 60, 100])
        #expect(try MIDIMessage.noteOff(60).bytes == [0x80, 60, 0])
        #expect(try MIDIMessage.programChange(7).bytes == [0xc0, 7])
        #expect(try MIDIMessage.controlChange(1, value: 2).bytes == [0xb0, 1, 2])
        #expect(throws: MIDIError.invalidChannel) { try MIDIMessage.noteOn(0, velocity: 1, channel: 16) }
        #expect(throws: MIDIError.invalidData) { try MIDIMessage.noteOff(128) }
        #expect(throws: MIDIError.invalidLength) { try MIDIMessage(bytes: []) }
    }

    @Test func sourceAndInput() throws {
        let owner = MIDIClient(name: "Instrument")
        let client = MIDIClient(name: "Recorder")
        defer { client.close(); owner.close() }
        let source = try owner.makeSource(name: "Keys")
        let log = Mutex<[MIDIMessage]>([])
        let input = try client.makeInputPort(name: "Record") { sender, messages in
            #expect(sender === source)
            log.withLock { $0 += messages }
        }
        try input.connect(to: source)
        try input.connect(to: source)
        let message = try MIDIMessage.noteOn(57, velocity: 70, timeStamp: 42)
        try source.publish(message)
        try input.disconnect(from: source)
        try source.publish(message)
        #expect(log.withLock { $0 } == [message])
        #expect(throws: MIDIError.notConnected) { try input.disconnect(from: source) }
        #expect(MIDIClient.sources.contains { $0 === source })
        owner.close()
        #expect(!MIDIClient.sources.contains { $0 === source })
        #expect(throws: MIDIError.closed) { try source.publish(message) }
    }

    @Test func reentrantCloseAndCleanup() throws {
        var client: MIDIClient? = MIDIClient(name: "Sender")
        let output = try #require(client).makeOutputPort(name: "Output")
        let receiver = MIDIClient(name: "Receiver")
        let log = Mutex<[MIDIMessage]>([])
        let destination = try receiver.makeDestination(name: "Synth") { messages in
            log.withLock { $0 += messages }
            receiver.close()
        }
        let messages = try [MIDIMessage.noteOn(64, velocity: 75), MIDIMessage.noteOff(64)]
        try output.send(messages, to: destination)
        #expect(log.withLock { $0 } == messages)
        #expect(throws: MIDIError.closed) { try output.send(messages, to: destination) }
        client = nil
        #expect(output.isClosed)
        #expect(!MIDIClient.destinations.contains { $0 === destination })
    }
}
