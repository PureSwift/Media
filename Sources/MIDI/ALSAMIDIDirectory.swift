#if os(Linux)
import Foundation

final class ALSAMIDIDirectory: @unchecked Sendable {
    static let shared = ALSAMIDIDirectory()

    private struct Entry {
        let port: ALSAMIDIPort
        let source: MIDISource?
        let destination: MIDIDestination?
    }

    private let lock = NSLock()
    private var entries: [Entry] = []
    private var inputPorts: [Int32: MIDISource] = [:]
    private var observers: [UUID: AsyncStream<[MIDIDevice]>.Continuation] = [:]
    private var sequencer: ALSAMIDISequencer?

    private init() {
        sequencer = ALSAMIDISequencer(received: { port, _, bytes in
            Self.shared.receive(port, bytes)
        }, changed: { Self.shared.refresh() })
    }

    func snapshot() -> [MIDIDevice] {
        lock.withLock { updateAndNotify() }
    }

    func changes() -> AsyncStream<[MIDIDevice]> {
        let (stream, continuation) = AsyncStream.makeStream(of: [MIDIDevice].self, bufferingPolicy: .bufferingNewest(1))
        let id = UUID()
        lock.withLock {
            continuation.yield(updateAndNotify())
            observers[id] = continuation
        }
        continuation.onTermination = { [weak self] _ in
            _ = self?.lock.withLock { self?.observers.removeValue(forKey: id) }
        }
        return stream
    }

    private func refresh() {
        lock.withLock { _ = updateAndNotify() }
    }

    private func updateAndNotify() -> [MIDIDevice] {
        let previous = entries.map(\.port)
        let devices = update()
        if previous != entries.map(\.port) {
            for observer in observers.values { observer.yield(devices) }
        }
        return devices
    }

    private func update() -> [MIDIDevice] {
        guard let sequencer else { return [] }
        let ports = sequencer.ports()
        let active = entries.filter {
            ports.contains($0.port) && $0.source?.isClosed != true && $0.destination?.isClosed != true
        }
        for entry in entries where !active.contains(where: { $0.port == entry.port }) {
            if let source = entry.source {
                if let input = inputPorts.first(where: { $0.value === source })?.key {
                    inputPorts.removeValue(forKey: input)
                    sequencer.deleteInputPort(input)
                }
                source.close()
            } else {
                entry.destination?.close()
                sequencer.forget(entry.port.address)
            }
        }
        entries = ports.map { port in
            if let entry = active.first(where: { $0.port == port }) { return entry }
            if port.isSource {
                let source = MIDISource(name: port.portName, subscribe: { [weak self] source in
                    guard let self else { throw MIDIError.transportUnavailable }
                    try self.subscribe(source, port: port)
                })
                return Entry(port: port, source: source, destination: nil)
            }
            let destination = MIDIDestination(name: port.portName, flush: {
                if !sequencer.flush(port.address) { throw MIDIError.transportUnavailable }
            }) { messages in
                let delivered = sequencer.send(messages.map { ($0.timeStamp, $0.bytes) }, to: port.address) { time in
                    let now = MIDIClient.hostTime
                    return time > now ? time - now : 0
                }
                if !delivered { throw MIDIError.transportUnavailable }
            }
            return Entry(port: port, source: nil, destination: destination)
        }
        let groups = Dictionary(grouping: entries, by: { $0.port.address.client })
        return groups.keys.sorted().compactMap { id in
            guard let ports = groups[id], let first = ports.first else { return nil }
            return MIDIDevice(id: id, name: first.port.clientName, persistentIdentifier: first.port.persistentDeviceID,
                              sources: ports.compactMap(\.source), destinations: ports.compactMap(\.destination))
        }
    }

    private func subscribe(_ source: MIDISource, port: ALSAMIDIPort) throws {
        try lock.withLock {
            guard let sequencer, entries.contains(where: { $0.source === source }), !source.isClosed else {
                throw MIDIError.closed
            }
            if inputPorts.values.contains(where: { $0 === source }) { return }
            guard let input = sequencer.createInputPort(port.portName) else { throw MIDIError.transportUnavailable }
            guard sequencer.connect(input, from: port.address) else {
                sequencer.deleteInputPort(input)
                throw MIDIError.transportUnavailable
            }
            inputPorts[input] = source
        }
    }

    private func receive(_ port: Int32, _ bytes: [UInt8]) {
        guard let message = try? MIDIMessage(bytes: bytes, timeStamp: MIDIClient.hostTime) else { return }
        let source = lock.withLock { inputPorts[port] }
        try? source?.deliver([message])
    }
}
#endif
