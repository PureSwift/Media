import Foundation
import MediaCore
import MediaPlayback

/// An item's place on the device its player's sound goes to.
///
/// Each item has a lane, and its `Player` plays into it as into a device
/// of its own. The lane of the item that's playing is the current one:
/// its sound goes to the device as it's queued. The lane of an item opened
/// ahead of its turn holds its sound back, until the item before it has
/// queued the last of its own; then, where the two are the same PCM, it
/// goes live, and queues its sound behind on the same stream, so that one
/// follows the other without a sample between. Where they aren't, it has
/// a stream of its own, started when its turn comes.
internal final class OutputLane: AudioOutput, @unchecked Sendable {

    /// Makes a device's stream, or nothing where there's none.
    typealias Maker = @Sendable () -> (any AudioOutput)?

    enum Error: Swift.Error {
        /// There's nothing to play the sound.
        case noOutput
    }

    /// A stream, and the PCM it was opened for.
    private final class Line {

        let output: any AudioOutput
        var format: AudioFormat

        init(output: any AudioOutput, format: AudioFormat) {
            self.output = output
            self.format = format
        }
    }

    /// The lanes of one player's items, one after another, share it.
    private let lock: NSLock

    private let make: Maker

    private weak var predecessor: OutputLane?

    // Guarded by the lock.
    private var line: Line?
    /// Whether its sound goes to the stream, and isn't held back.
    private var live: Bool
    /// Whether it's the lane of the item playing, which the stream obeys.
    private var isCurrent: Bool
    /// An item opened ahead whose turn won't come.
    private var isDropped = false
    private var held: [SampleBuffer] = []
    private var heldDuration = MediaTime.zero
    /// How much the lane after it has queued behind its own sound.
    private var givenAfter = MediaTime.zero
    /// Whether a lane that's gone left sound behind its own.
    private var isTainted = false
    private var paused = true
    private var loudness: Double = 1

    /// The lane of an item that plays now.
    init(make: @escaping Maker) {
        lock = NSLock()
        self.make = make
        live = true
        isCurrent = true
    }

    /// The lane of an item opened ahead, to play after `predecessor`'s.
    init(after predecessor: OutputLane) {
        lock = predecessor.lock
        make = predecessor.make
        self.predecessor = predecessor
        live = false
        isCurrent = false
    }

    // MARK: The player's

    func open(_ format: AudioFormat) throws {
        try lock.withLock {
            held = []
            heldDuration = .zero
            if let line, isCurrent || line !== predecessor?.line {
                // Its own stream, opened again.
                try line.output.open(format)
                line.format = format
                givenAfter = .zero
                isTainted = false
                return
            }
            if !isCurrent, let shared = predecessor?.sharedLine(for: format) {
                line = shared
                return
            }
            guard let output = make() else { throw Error.noOutput }
            try output.open(format)
            line = Line(output: output, format: format)
        }
    }

    /// Its stream, for the lane after it to queue behind: not when that's
    /// another PCM, or something is left behind its sound already.
    private func sharedLine(for format: AudioFormat) -> Line? {
        guard let line, line.format == format, !isDropped, !isTainted else { return nil }
        return line
    }

    func enqueue(_ pcm: SampleBuffer) throws {
        try lock.withLock {
            guard !isDropped, let line else { return }
            guard live else {
                held.append(pcm)
                heldDuration = heldDuration + pcm.duration
                return
            }
            try give(pcm, to: line)
        }
    }

    private func give(_ pcm: SampleBuffer, to line: Line) throws {
        try line.output.enqueue(pcm)
        if let predecessor, predecessor.line === line, pcm.duration.isNumeric {
            predecessor.givenAfter = predecessor.givenAfter + pcm.duration
        }
    }

    /// Its own sound still to play: held back, or on the stream ahead of
    /// what the lane after it queued. Live behind another's sound, that
    /// counts too, so that its player's time waits for it.
    var queuedDuration: MediaTime {
        lock.withLock {
            guard let line else { return .zero }
            guard live else { return heldDuration }
            return max(.zero, line.output.queuedDuration - givenAfter)
        }
    }

    var isPaused: Bool {
        get { lock.withLock { paused } }
        set {
            lock.withLock {
                paused = newValue
                if isCurrent { line?.output.isPaused = newValue }
            }
        }
    }

    var gain: Double {
        get { lock.withLock { loudness } }
        set {
            lock.withLock {
                loudness = newValue
                if isCurrent { line?.output.gain = newValue }
            }
        }
    }

    func flush() {
        lock.withLock {
            held = []
            heldDuration = .zero
            guard live, isCurrent, let line else { return }
            // With whatever was queued behind.
            line.output.flush()
            givenAfter = .zero
            isTainted = false
        }
    }

    // MARK: The session's

    /// Whether its sound goes to a stream as it's queued.
    var isLive: Bool {
        lock.withLock { live }
    }

    /// Queues what it held, and what comes, behind the sound of the lane
    /// before it. Returns whether it did: not with a stream of its own,
    /// which starts when its turn comes.
    func goLive() -> Bool {
        lock.withLock {
            guard !isDropped, !live, let line, let predecessor, predecessor.line === line else { return live }
            live = true
            for pcm in held { try? give(pcm, to: line) }
            held = []
            heldDuration = .zero
            return true
        }
    }

    /// Its item's turn has come: the stream is its own to pause, flush and
    /// make louder, and what it held is queued.
    func becomeCurrent() {
        lock.withLock {
            guard !isDropped else { return }
            isCurrent = true
            guard let line else {
                live = true
                return
            }
            if !live {
                live = true
                for pcm in held { try? give(pcm, to: line) }
                held = []
                heldDuration = .zero
            }
            line.output.gain = loudness
            line.output.isPaused = paused
        }
    }

    /// Its item's turn is over, and the next has the stream.
    func retire() {
        lock.withLock {
            isCurrent = false
            // What an item that never played left behind its sound.
            if isTainted { line?.output.flush() }
            isTainted = false
        }
    }

    /// Its item, opened ahead, won't play after all. What it queued behind
    /// the lane before it is still there, and no other may queue behind
    /// that, until that lane's stream is flushed.
    func drop() {
        lock.withLock {
            guard !isCurrent else { return }
            isDropped = true
            held = []
            heldDuration = .zero
            if live, let predecessor, predecessor.line === line, predecessor.givenAfter > .zero {
                predecessor.isTainted = true
            }
        }
    }

    /// Its item ended, and the player stays on it: nothing of the next
    /// item's is to be heard.
    func dropWhatFollows() {
        lock.withLock {
            guard isCurrent, givenAfter > .zero, let line else { return }
            line.output.flush()
            givenAfter = .zero
            isTainted = false
        }
    }
}
