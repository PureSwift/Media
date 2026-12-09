import Foundation
import MediaPlayback

/// Plays a queue of items, one after another: the first is the current
/// item, and when it ends the player goes on to the next, playing, unless
/// `actionAtItemEnd` says otherwise. After the last there is no current
/// item, and the player still waits to play: its `rate` is as it was, and
/// an item put into the queue plays at once, until it's paused. An item
/// that can't be played is passed over the same way, left with its
/// `status` failed and its `error`. Apple's does both.
///
/// The next item is opened a little before its turn. Where its sound is
/// the same PCM as the sound before it, with as many channels at the same
/// rate, it's queued behind that on the same stream, and follows without
/// a gap; where it isn't, it starts on a stream of its own. A seek, or
/// another rate, near an item's end lets the next go, to be opened again.
public class AVQueuePlayer: AVPlayer, @unchecked Sendable {

    /// Creates a player with nothing in its queue.
    public override init() {
        super.init()
        actionAtItemEnd = .advance
    }

    /// Creates a player with one item in its queue, or none.
    public override init(playerItem item: AVPlayerItem?) {
        super.init(playerItem: item)
        actionAtItemEnd = .advance
    }

    package override init(playerItem item: AVPlayerItem?, audioOutput: @escaping @Sendable () -> (any AudioOutput)?) {
        super.init(playerItem: item, audioOutput: audioOutput)
        actionAtItemEnd = .advance
    }

    /// Creates a player that plays `items` in order.
    public convenience init(items: [AVPlayerItem]) {
        self.init(playerItem: nil)
        for item in items { insert(item, after: nil) }
    }

    internal override var hasQueue: Bool { true }

    /// The items in the queue: the current one, then those after it.
    public func items() -> [AVPlayerItem] {
        queuedItems
    }

    /// Ends the current item's turn and goes on to the next, playing or
    /// paused as it was; to nothing, after the last.
    public func advanceToNextItem() {
        updateQueue { queue in
            if !queue.isEmpty { queue.removeFirst() }
            return nil
        }
    }

    /// Whether `item` can go into the queue after `afterItem`, or at its
    /// end for nil: not when it's in the queue already, or `afterItem`
    /// isn't.
    public func canInsert(_ item: AVPlayerItem, after afterItem: AVPlayerItem?) -> Bool {
        AVQueuePlayer.place(for: item, after: afterItem, in: queuedItems) != nil
    }

    /// Puts `item` into the queue after `afterItem`, or at its end for
    /// nil; it's the current item at once when the queue was empty.
    /// Nothing happens where `canInsert` says it can't. An item plays in
    /// one player only.
    public func insert(_ item: AVPlayerItem, after afterItem: AVPlayerItem?) {
        claim(item)
        updateQueue { queue in
            if let place = AVQueuePlayer.place(for: item, after: afterItem, in: queue) {
                queue.insert(item, at: place)
            }
            return nil
        }
    }

    /// Takes `item` out of the queue; the next is played in its place when
    /// it was the current one.
    public func remove(_ item: AVPlayerItem) {
        updateQueue { queue in
            queue.removeAll { $0 === item }
            return nil
        }
    }

    /// Empties the queue: there's no current item.
    public func removeAllItems() {
        updateQueue { queue in
            queue = []
            return nil
        }
    }

    /// Where in `queue` the item would go, or nil when it can't.
    private static func place(for item: AVPlayerItem, after afterItem: AVPlayerItem?, in queue: [AVPlayerItem]) -> Int? {
        guard !queue.contains(where: { $0 === item }) else { return nil }
        guard let afterItem else { return queue.count }
        return queue.firstIndex { $0 === afterItem }.map { $0 + 1 }
    }
}
