import CoreAudioTypes
import CoreVideo
import Foundation
import Glibc

/// What an object of AudioToolbox's is, in lines for a person to read.
private func describe(_ object: AnyObject) -> [String] {
    func code(_ code: UInt32) -> String {
        let bytes = withUnsafeBytes(of: code.bigEndian) { Array($0) }
        return bytes.allSatisfy { (32..<127).contains($0) } ? "'\(String(decoding: bytes, as: UTF8.self))'" : "\(code)"
    }
    func component(_ description: AudioComponentDescription) -> String {
        [description.componentType, description.componentSubType, description.componentManufacturer].map(code).joined(separator: " ")
    }
    switch object {
    case let graph as AudioUnitGraph:
        var lines = ["AudioUnitGraph, \(graph.isOpen ? "open" : "closed")\(graph.isInitialized ? ", initialized" : "")"
            + (graph.isRunning ? ", running" : "")]
        lines += graph.nodes.map { "  node \($0.id): \(component($0.description))" }
        for interaction in graph.interactions {
            if interaction.nodeInteractionType == UInt32(kAUNodeInteraction_Connection) {
                let connection = interaction.nodeInteraction.connection
                lines.append("  node \(connection.sourceNode) bus \(connection.sourceOutputNumber) => "
                    + "node \(connection.destNode) bus \(connection.destInputNumber)")
            } else {
                let callback = interaction.nodeInteraction.inputCallback
                lines.append("  callback => node \(callback.destNode) bus \(callback.destInputNumber)")
            }
        }
        return lines
    case let sequence as MusicSequenceObject:
        return sequence.lock.withLock {
            ["MusicSequence, \(sequence.tracks.count) tracks"] + describe(sequence.tempoTrack).map { "  " + $0 }
                + sequence.tracks.flatMap { describe($0).map { "  " + $0 } }
        }
    case let track as MusicTrackObject:
        return ["\(track.isTempo ? "tempo track" : "track"), length \(track.length), \(track.events.count) events"]
            + track.events.map { "  \($0.time): type \($0.type), \($0.size) bytes" }
    case let instance as ComponentInstance:
        return ["\(instance.component.name), \(component(instance.component.description))"]
    case let queue as AudioQueue:
        let format = queue.format
        return ["AudioQueue, \(queue.isInput ? "input" : "output"), \(code(format.mFormatID)) \(format.mSampleRate) Hz, "
            + "\(format.mChannelsPerFrame) channels"]
    default:
        return ["\(type(of: object))"]
    }
}

/// Prints what an object of AudioToolbox's is, such as a graph and its
/// connections, or a sequence and its events, to the standard output.
public func CAShow(_ inObject: UnsafeMutableRawPointer) {
    // The standard output's own stream, after what others have put there.
    fflush(nil)
    guard let output = fdopen(dup(STDOUT_FILENO), "w") else { return }
    CAShowFile(inObject, output)
    fclose(output)
}

/// Prints what an object of AudioToolbox's is to a file. It's for a person
/// to read: the lines aren't Apple's.
public func CAShowFile(_ inObject: UnsafeMutableRawPointer, _ inFile: UnsafeMutablePointer<FILE>) {
    let object = Unmanaged<AnyObject>.fromOpaque(inObject).takeUnretainedValue()
    var lines = describe(object)
    lines[0] = "\(lines[0]) @ \(inObject)"
    fputs(lines.joined(separator: "\n") + "\n", inFile)
}
