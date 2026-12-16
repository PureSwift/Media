// Copyright (c) 2026 Miller Technology
// SPDX-License-Identifier: MIT
#if os(Linux)
import Glibc
import Foundation

// The provider's connection to the ALSA sequencer: two clients of its own,
// one that receives (the system's announcements of clients and ports, and
// what sources send to the app's input ports) on a thread of its own, and
// one that sends, from a port per destination subscribed to it, as
// Chromium's ALSA backend does.

/// A port of the sequencer that is a source or destination.
@_spi(Transport) public struct ALSAMIDIPort: Equatable, Sendable {
    public let address: ALSAMIDIAddress
    public let clientName: String
    public let persistentDeviceID: String?
    public let portName: String
    public let isSource: Bool
}

@_spi(Transport) public final class ALSAMIDISequencer: @unchecked Sendable {
    /// The sequencer; nil without libasound or a sequencer to open.

    private let alsa: ALSA.Functions
    private let input: ALSA.Handle, output: ALSA.Handle
    private let inputClient: UInt8, outputClient: UInt8
    private let lock = NSLock()
    private var named = false
    /// The sending client's port to each destination, and its encoder.
    private var senders: [ALSAMIDIAddress: (port: Int32, encoder: OpaquePointer)] = [:]
    /// The queue that sends at a time to come.
    private var queue: Int32?
    /// Whether the system's announcements are heard: if not, the
    /// sequencer's ports are looked at again whenever they are counted.
    public private(set) var announced = false

    /// What is received: at an input port of the receiving client, from an
    /// address; and the announcements of a change of the ports.
    private let received: @Sendable (Int32, ALSAMIDIAddress, [UInt8]) -> Void
    private let changed: @Sendable () -> Void

    public init?(received: @escaping @Sendable (Int32, ALSAMIDIAddress, [UInt8]) -> Void,
                 changed: @escaping @Sendable () -> Void) {
        self.received = received
        self.changed = changed
        guard let alsa = ALSA.functions else { return nil }
        self.alsa = alsa
        var input: ALSA.Handle?, output: ALSA.Handle?
        var status = alsa.open(&input, "default", ALSA.openInput, 0)
        guard status == 0, let input else {
            midiTrace("no sequencer: \(String(cString: strerror(-status)))")
            return nil
        }
        status = alsa.open(&output, "default", ALSA.openOutput, 0)
        guard status == 0, let output else {
            midiTrace("no sequencer to send to: \(String(cString: strerror(-status)))")
            _ = alsa.close(input)
            return nil
        }
        self.input = input
        self.output = output
        inputClient = UInt8(truncatingIfNeeded: alsa.clientID(input))
        outputClient = UInt8(truncatingIfNeeded: alsa.clientID(output))
        midiTrace("sequencer clients \(inputClient) and \(outputClient)")

        let announcements = alsa.createPort(input, "Announcements", ALSA.capWrite | ALSA.capNoExport, ALSA.typeApplication)
        announced = announcements >= 0 && alsa.connectFrom(input, announcements, Int32(ALSA.systemClient), Int32(ALSA.announcePort)) == 0
        if !announced { midiTrace("the system's announcements are not heard") }

        var thread = pthread_t()
        let retained = Unmanaged.passRetained(self)
        let started = pthread_create(&thread, nil, { context in
            Unmanaged<ALSAMIDISequencer>.fromOpaque(context!).takeRetainedValue().receive()
            return nil
        }, retained.toOpaque())
        if started == 0 {
            pthread_detach(thread)
        } else {
            retained.release()
            announced = false
            midiTrace("no thread to receive on")
        }
    }

    deinit {
        for sender in senders.values { alsa.codecFree(sender.encoder) }
        _ = alsa.close(output)
        _ = alsa.close(input)
    }

    /// Names the provider's clients after the app's first MIDI client.
    public func name(_ name: String) {
        lock.withLock {
            guard !named else { return }
            named = true
            _ = alsa.setName(input, name)
            _ = alsa.setName(output, name)
        }
    }

    // MARK: - Ports

    /// The sequencer's sources and destinations, but for the system's and
    /// the provider's own ports, in the order of their addresses.
    public func ports() -> [ALSAMIDIPort] {
        var clientInfo: OpaquePointer?, portInfo: OpaquePointer?
        guard alsa.clientInfoMalloc(&clientInfo) == 0, let clientInfo else { return [] }
        defer { alsa.clientInfoFree(clientInfo) }
        guard alsa.portInfoMalloc(&portInfo) == 0, let portInfo else { return [] }
        defer { alsa.portInfoFree(portInfo) }

        var ports: [ALSAMIDIPort] = []
        alsa.clientInfoSetClient(clientInfo, -1)
        while alsa.queryNextClient(input, clientInfo) >= 0 {
            let client = alsa.clientInfoGetClient(clientInfo)
            guard client != Int32(ALSA.systemClient), client != Int32(inputClient), client != Int32(outputClient) else { continue }
            let clientName = alsa.clientInfoGetName(clientInfo).map { String(cString: $0) } ?? ""
            let card = alsa.clientInfoGetCard?(clientInfo) ?? -1
            let persistentID = card >= 0 ? Self.hardwarePath(card: card) : nil
            alsa.portInfoSetClient(portInfo, client)
            alsa.portInfoSetPort(portInfo, -1)
            while alsa.queryNextPort(input, portInfo) >= 0 {
                let capability = alsa.portInfoGetCapability(portInfo)
                guard capability & ALSA.capNoExport == 0 else { continue }
                let address = ALSAMIDIAddress(client: UInt8(truncatingIfNeeded: client), port: UInt8(truncatingIfNeeded: alsa.portInfoGetPort(portInfo)))
                let portName = alsa.portInfoGetName(portInfo).map { String(cString: $0) } ?? ""
                let readable = ALSA.capRead | ALSA.capSubsRead, writable = ALSA.capWrite | ALSA.capSubsWrite
                if capability & readable == readable {
                    ports.append(ALSAMIDIPort(address: address, clientName: clientName, persistentDeviceID: persistentID, portName: portName, isSource: true))
                }
                if capability & writable == writable {
                    ports.append(ALSAMIDIPort(address: address, clientName: clientName, persistentDeviceID: persistentID, portName: portName, isSource: false))
                }
            }
        }
        return ports
    }

    private static func hardwarePath(card: Int32) -> String? {
        let url = URL(fileURLWithPath: "/sys/class/sound/card\(card)/device")
        guard let link = try? FileManager.default.destinationOfSymbolicLink(atPath: url.path) else { return nil }
        let target = URL(fileURLWithPath: link, relativeTo: url.deletingLastPathComponent())
        return target.resolvingSymlinksInPath().standardizedFileURL.path
    }

    /// A port of the receiving client, which sources are connected to.
    public func createInputPort(_ name: String) -> Int32? {
        let port = alsa.createPort(input, name, ALSA.capWrite | ALSA.capNoExport, ALSA.typeMIDIGeneric | ALSA.typeApplication)
        guard port >= 0 else {
            midiTrace("no input port \(name): \(String(cString: strerror(-port)))")
            return nil
        }
        return port
    }

    public func deleteInputPort(_ port: Int32) { _ = alsa.deletePort(input, port) }

    public func connect(_ port: Int32, from source: ALSAMIDIAddress) -> Bool {
        let status = alsa.connectFrom(input, port, Int32(source.client), Int32(source.port))
        if status < 0 { midiTrace("\(source.client):\(source.port) not connected: \(String(cString: strerror(-status)))") }
        return status >= 0
    }

    public func disconnect(_ port: Int32, from source: ALSAMIDIAddress) {
        _ = alsa.disconnectFrom(input, port, Int32(source.client), Int32(source.port))
    }

    // MARK: - Receiving

    private func receive() {
        var decoder: OpaquePointer?
        guard alsa.codecNew(0, &decoder) == 0, let decoder else { return }
        defer { alsa.codecFree(decoder) }
        alsa.noStatus(decoder, 1)
        var buffer = [UInt8](repeating: 0, count: 4096)
        while true {
            var event: UnsafeMutableRawPointer?
            let status = alsa.input(input, &event)
            if status == -ENOSPC || status == -EAGAIN || status == -EINTR { continue }
            guard status >= 0, let event else {
                midiTrace("receiving stopped: \(String(cString: strerror(-status)))")
                return
            }
            let type = event.load(fromByteOffset: ALSA.Event.type, as: UInt8.self)
            let source = ALSA.Event.address(event, ALSA.Event.source)
            if source == ALSAMIDIAddress(client: ALSA.systemClient, port: ALSA.announcePort) {
                if (ALSA.eventClientStart...ALSA.eventPortChange).contains(type) { changed() }
                continue
            }
            if type == ALSA.eventSystemExclusive {
                let length = Int(event.loadUnaligned(fromByteOffset: ALSA.Event.data, as: UInt32.self))
                if length > buffer.count { buffer = [UInt8](repeating: 0, count: length) }
            }
            let count = buffer.withUnsafeMutableBufferPointer { alsa.decode(decoder, $0.baseAddress!, $0.count, event) }
            guard count > 0 else { continue }
            let destination = ALSA.Event.address(event, ALSA.Event.destination)
            received(Int32(destination.port), source, Array(buffer[..<count]))
        }
    }

    // MARK: - Sending

    /// Sends the bytes to the destination: at once, or at a host time to
    /// come.
    @discardableResult
    public func send(_ packets: [(time: UInt64, bytes: [UInt8])], to destination: ALSAMIDIAddress,
                     delayNanoseconds: (UInt64) -> UInt64) -> Bool {
        lock.withLock {
            guard let sender = sender(destination) else { return false }
            var success = true
            let event = UnsafeMutableRawPointer.allocate(byteCount: 32, alignment: 8)
            defer { event.deallocate() }
            for packet in packets {
                let delay = delayNanoseconds(packet.time)
                let scheduled = delay > 0 ? scheduleQueue() : nil
                if delay > 0 && scheduled == nil { return false }
                packet.bytes.withUnsafeBufferPointer { bytes in
                    var offset = 0
                    while offset < bytes.count {
                        event.initializeMemory(as: UInt8.self, repeating: 0, count: 32)
                        let used = alsa.encode(sender.encoder, bytes.baseAddress! + offset, bytes.count - offset, event)
                        guard used > 0 else {
                            success = false
                            alsa.resetEncode(sender.encoder)
                            return
                        }
                        offset += used
                        guard event.load(fromByteOffset: ALSA.Event.type, as: UInt8.self) != ALSA.eventNone else { continue }
                        ALSA.Event.setAddress(event, ALSA.Event.source, ALSAMIDIAddress(client: outputClient, port: UInt8(truncatingIfNeeded: sender.port)))
                        ALSA.Event.setAddress(event, ALSA.Event.destination, destination)
                        if let scheduled {
                            let flags = event.load(fromByteOffset: ALSA.Event.flags, as: UInt8.self) & ~(ALSA.timeStampReal | ALSA.timeModeRelative)
                            event.storeBytes(of: flags | ALSA.timeStampReal | ALSA.timeModeRelative, toByteOffset: ALSA.Event.flags, as: UInt8.self)
                            event.storeBytes(of: UInt8(truncatingIfNeeded: scheduled), toByteOffset: ALSA.Event.queue, as: UInt8.self)
                            event.storeBytes(of: UInt32(clamping: delay / 1_000_000_000), toByteOffset: ALSA.Event.seconds, as: UInt32.self)
                            event.storeBytes(of: UInt32(delay % 1_000_000_000), toByteOffset: ALSA.Event.nanoseconds, as: UInt32.self)
                        } else {
                            event.storeBytes(of: ALSA.queueDirect, toByteOffset: ALSA.Event.queue, as: UInt8.self)
                        }
                        let status = alsa.outputDirect(output, event)
                        if status < 0 {
                            success = false
                            alsa.resetEncode(sender.encoder)
                            midiTrace("not sent to \(destination.client):\(destination.port): \(String(cString: strerror(-status)))")
                            return
                        }
                    }
                }
            }
            return success
        }
    }

    /// The sending port subscribed to the destination, made at its first send.
    private func sender(_ destination: ALSAMIDIAddress) -> (port: Int32, encoder: OpaquePointer)? {
        if let sender = senders[destination] { return sender }
        let port = alsa.createPort(output, "\(destination.client):\(destination.port)", ALSA.capRead | ALSA.capNoExport,
                                   ALSA.typeMIDIGeneric | ALSA.typeApplication)
        guard port >= 0 else { return nil }
        let status = alsa.connectTo(output, port, Int32(destination.client), Int32(destination.port))
        var encoder: OpaquePointer?
        guard status >= 0, alsa.codecNew(256, &encoder) == 0, let encoder else {
            midiTrace("\(destination.client):\(destination.port) not connected: \(String(cString: strerror(-status)))")
            _ = alsa.deletePort(output, port)
            return nil
        }
        senders[destination] = (port, encoder)
        return (port, encoder)
    }

    /// The sending client's queue, started at its first scheduled send.
    private func scheduleQueue() -> Int32? {
        if let queue { return queue }
        let queue = alsa.allocQueue(output)
        guard queue >= 0 else { return nil }
        guard alsa.controlQueue(output, queue, Int32(ALSA.eventStart), 0, nil) >= 0, alsa.drain(output) >= 0 else {
            _ = alsa.freeQueue(output, queue)
            return nil
        }
        self.queue = queue
        return queue
    }

    /// Cancels queued output for one destination, or for all destinations.
    @discardableResult
    public func flush(_ destination: ALSAMIDIAddress? = nil) -> Bool {
        lock.withLock {
            var info: OpaquePointer?
            guard alsa.removeEventsMalloc(&info) == 0, let info else { return false }
            defer { alsa.removeEventsFree(info) }
            let outputEvents: UInt32 = 1 << 1
            let matchDestination: UInt32 = 1 << 2
            alsa.removeEventsCondition(info, destination == nil ? outputEvents : outputEvents | matchDestination)
            if let destination {
                var address = (destination.client, destination.port)
                withUnsafeBytes(of: &address) { alsa.removeEventsDestination(info, $0.baseAddress!) }
            }
            return alsa.removeEvents(output, info) >= 0
        }
    }

    /// Forgets the sending port to a destination that has gone.
    public func forget(_ destination: ALSAMIDIAddress) {
        lock.withLock {
            guard let sender = senders.removeValue(forKey: destination) else { return }
            alsa.codecFree(sender.encoder)
            _ = alsa.deletePort(output, sender.port)
        }
    }
}
#endif
