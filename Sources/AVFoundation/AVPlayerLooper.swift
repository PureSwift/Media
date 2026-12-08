import Foundation

/// Plays an item over and over in a queue player, until told to stop, or
/// it goes away.
///
/// It plays items of its own, made from the template's asset, each put
/// back at the end of the queue when it has played; the template isn't
/// played. Whatever was in the player's queue is taken out.
public final class AVPlayerLooper: NSObject, @unchecked Sendable {

    public enum Status: Int, Hashable, Sendable {
        case unknown = 0
        /// Looping.
        case ready = 1
        case failed = 2
        /// Told to stop: what's playing plays to its end.
        case cancelled = 3
    }

    private weak var player: AVQueuePlayer?

    private let replicas: [AVPlayerItem]

    private let lock = NSLock()

    // Guarded by the lock.
    private var isLooping = true
    private var count = 0
    private var observers: [NSObjectProtocol] = []

    /// Loops what `templateItem` plays in `player`.
    public init(player: AVQueuePlayer, templateItem: AVPlayerItem) {
        self.player = player
        replicas = (0..<2).map { _ in AVPlayerItem(asset: templateItem.asset) }
        super.init()
        observers = replicas.map { item in
            NotificationCenter.default.addObserver(
                forName: AVPlayerItem.didPlayToEndTimeNotification, object: item, queue: nil
            ) { [weak self] _ in self?.played(item) }
        }
        player.removeAllItems()
        for item in replicas { player.insert(item, after: nil) }
    }

    deinit {
        observers.forEach { NotificationCenter.default.removeObserver($0) }
    }

    public var status: Status {
        lock.withLock { isLooping ? .ready : .cancelled }
    }

    public var error: Error? { nil }

    /// How many times the item has played to its end.
    public var loopCount: Int {
        lock.withLock { count }
    }

    /// The items it plays in turn.
    public var loopingPlayerItems: [AVPlayerItem] { replicas }

    /// Stops after the loop that's playing: the player is left with
    /// nothing to play once it ends.
    public func disableLooping() {
        let was = lock.withLock {
            defer { isLooping = false }
            return isLooping
        }
        guard was, let player else { return }
        let current = player.currentItem
        for item in replicas where item !== current { player.remove(item) }
    }

    /// The player has gone on from `item`: back it goes, for another turn.
    private func played(_ item: AVPlayerItem) {
        let again = lock.withLock {
            count += 1
            return isLooping
        }
        guard again, let player else { return }
        player.insert(item, after: nil)
        // Stopped meanwhile, on another thread.
        if !lock.withLock({ isLooping }), player.currentItem !== item { player.remove(item) }
    }
}
