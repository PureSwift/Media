import AVFoundation
import Foundation
import Testing

/// Plays movies a second long, four times as fast, one after another.
@Suite(.serialized) struct AVQueuePlayerTests {

    /// What a stream gives until it ends.
    private func values<Value: Sendable>(of stream: AsyncStream<Value>) async -> [Value] {
        var values: [Value] = []
        for await value in stream { values.append(value) }
        return values
    }

    /// Counts the times `item` plays to its end, while the observer's kept.
    private func ends(of item: AVPlayerItem, in count: Shared<[AVPlayerItem]>) -> NSObjectProtocol {
        NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: nil
        ) { _ in count.update { $0.append(item) } }
    }

    @Test func itPlaysItsItemsInTurn() async throws {
        let movies = [try Movie(), try Movie(width: 32)]
        let items = movies.map { AVPlayerItem(url: $0.url) }
        let ended = Shared<[AVPlayerItem]>([])
        let observers = items.map { ends(of: $0, in: ended) }
        defer { observers.forEach { NotificationCenter.default.removeObserver($0) } }

        let rates: AsyncStream<Float>
        let current: AsyncStream<AVPlayerItem?>
        do {
            let player = AVQueuePlayer(items: items)
            #expect(player.actionAtItemEnd == .advance)
            #expect(player.items() == items)
            #expect(player.currentItem === items[0])
            rates = player.rateUpdates
            current = player.currentItemUpdates
            #expect(await eventually { items[0].status == .readyToPlay })
            // The next isn't opened until its turn is near.
            #expect(items[1].status == .unknown)

            player.playImmediately(atRate: 4)
            #expect(await eventually { player.currentItem === items[1] })
            #expect(player.items() == [items[1]])
            #expect(player.rate == 4)
            #expect(await eventually { items[1].presentationSize.width == 32 })

            // After the last there's nothing, and it waits to play more.
            #expect(await eventually { player.currentItem == nil })
            #expect(player.items().isEmpty)
            #expect(player.rate == 4)
            #expect(player.timeControlStatus == .waitingToPlayAtSpecifiedRate)
            #expect(await eventually { ended.value == items })
        }
        // It played from the first to the last without pausing between.
        #expect(await values(of: rates) == [0, 4])
        #expect(await values(of: current) == [items[0], items[1], nil])
    }

    /// A queue player of items for `movies`, whose sound goes to `output`.
    private func player(of movies: [Movie], into output: HeardOutput) -> (AVQueuePlayer, [AVPlayerItem]) {
        let items = movies.map { AVPlayerItem(url: $0.url) }
        let player = AVQueuePlayer(playerItem: nil, audioOutput: { output })
        for item in items { player.insert(item, after: nil) }
        return (player, items)
    }

    @Test func oneItemsSoundFollowsAnothersWithoutAGap() async throws {
        let movie = try Movie(sound: true)
        let output = HeardOutput()
        let (player, items) = player(of: [movie, movie, movie], into: output)
        let ended = Shared<[AVPlayerItem]>([])
        let observers = items.map { ends(of: $0, in: ended) }
        defer { observers.forEach { NotificationCenter.default.removeObserver($0) } }

        // Twice as fast, so through the tempo too.
        player.volume = 0.5
        player.playImmediately(atRate: 2)
        #expect(await eventually { player.currentItem == nil })
        #expect(await eventually { ended.value == items })
        #expect(player.rate == 2)
        // One stream for the three, never without sound to play, and all
        // of their sound through it: three seconds, in half the time.
        #expect(output.opens == 1)
        #expect(output.gaps == 0)
        #expect(output.seconds > 1.35 && output.seconds < 1.75)
        #expect(output.peak > 0.2)
        #expect(output.gain == 0.5)
    }

    @Test func soundOfAnotherKindStartsOnAStreamOfItsOwn() async throws {
        // Stereo, then mono, then none, then stereo.
        let movies = [try Movie(sound: true), try Movie(sound: true, mono: true), try Movie(), try Movie(sound: true)]
        let output = HeardOutput()
        let (player, items) = player(of: movies, into: output)
        player.playImmediately(atRate: 2)
        #expect(await eventually { player.currentItem === items[1] })
        #expect(output.opens == 2)
        #expect(await eventually { player.currentItem === items[3] })
        #expect(await eventually { player.currentItem == nil })
        #expect(output.opens == 3)
        #expect(output.seconds > 1.35 && output.seconds < 1.75)
    }

    @Test func aSeekNearTheEndLetsTheNextItemGo() async throws {
        let movie = try Movie(sound: true)
        let output = HeardOutput()
        let (player, items) = player(of: [movie, movie], into: output)
        player.play()
        // In the last of its sound, the next item's is queued behind it.
        #expect(await eventually { items[0].currentTime().seconds > 0.8 })
        #expect(items[1].status == .readyToPlay)
        // Back to the start: the first plays again, whole, and then the
        // next, whole, once.
        #expect(await player.seek(to: .zero))
        #expect(player.currentItem === items[0])
        #expect(await eventually { player.currentItem === items[1] })
        #expect(await eventually { player.currentItem == nil })
        #expect(output.opens == 1)
        #expect(output.seconds > 2.6 && output.seconds < 3.2)
    }

    @Test func itPassesOverItemsThatCannotBePlayed() async throws {
        let movie = try Movie()
        let missing = URL(fileURLWithPath: "/nonexistent/movie.mkv")
        let items = [
            AVPlayerItem(url: missing), AVPlayerItem(url: movie.url), AVPlayerItem(url: missing),
            AVPlayerItem(url: movie.url), AVPlayerItem(url: missing),
        ]
        let ended = Shared<[AVPlayerItem]>([])
        let observers = items.map { ends(of: $0, in: ended) }
        defer { observers.forEach { NotificationCenter.default.removeObserver($0) } }

        // Paused, it goes on to the first it can play, and stays paused.
        let player = AVQueuePlayer(items: items)
        #expect(await eventually { player.currentItem === items[1] })
        #expect(items[0].status == .failed)
        #expect(items[0].error != nil)
        #expect(player.rate == 0)
        #expect(await eventually { items[1].status == .readyToPlay })

        // Playing, past the one between, whether opened ahead or in its
        // turn, and past the last to nothing.
        player.playImmediately(atRate: 4)
        #expect(await eventually { player.currentItem === items[3] })
        #expect(items[2].status == .failed)
        #expect(player.rate == 4)
        #expect(await eventually { player.currentItem == nil })
        #expect(items[4].status == .failed)
        #expect(player.rate == 4)
        #expect(player.items().isEmpty)
        // Only those that played are said to have played to their end.
        #expect(await eventually { ended.value == [items[1], items[3]] })

        // Told to pause at an item's end, it stays on one that failed.
        let stuck = AVQueuePlayer()
        stuck.actionAtItemEnd = .pause
        let bad = AVPlayerItem(url: missing)
        stuck.insert(bad, after: nil)
        stuck.insert(AVPlayerItem(url: movie.url), after: nil)
        #expect(await eventually { bad.status == .failed })
        #expect(stuck.currentItem === bad)
    }

    @Test func whatIsPutInAfterTheLastPlaysAtOnce() async throws {
        let movie = try Movie()
        let items = (0..<3).map { _ in AVPlayerItem(url: movie.url) }
        let player = AVQueuePlayer(items: [items[0]])
        let rateChanges = Shared(0)
        let observer = NotificationCenter.default.addObserver(
            forName: AVPlayer.rateDidChangeNotification, object: player, queue: nil
        ) { _ in rateChanges.update { $0 += 1 } }
        defer { NotificationCenter.default.removeObserver(observer) }

        player.playImmediately(atRate: 4)
        #expect(await eventually { player.currentItem == nil })
        #expect(player.timeControlStatus == .waitingToPlayAtSpecifiedRate)
        #expect(rateChanges.value == 1)

        // Still asked to play: the next in plays, with nothing more said.
        player.insert(items[1], after: nil)
        #expect(player.currentItem === items[1])
        #expect(await eventually { items[1].currentTime().seconds > 0.5 })
        #expect(player.rate == 4)
        #expect(await eventually { player.currentItem == nil })
        #expect(rateChanges.value == 1)

        // Until it's paused: then what's put in waits.
        player.pause()
        #expect(player.rate == 0)
        #expect(player.timeControlStatus == .paused)
        #expect(rateChanges.value == 2)
        player.insert(items[2], after: nil)
        #expect(await eventually { items[2].status == .readyToPlay })
        #expect(player.rate == 0)
        #expect(items[2].currentTime() == .zero)
    }

    @Test func itsQueueIsChanged() async throws {
        let movie = try Movie()
        let items = (0..<4).map { _ in AVPlayerItem(url: movie.url) }
        let player = AVQueuePlayer()
        #expect(player.items().isEmpty)
        #expect(player.currentItem == nil)

        // The first in is the current item.
        #expect(player.canInsert(items[0], after: nil))
        player.insert(items[0], after: nil)
        #expect(player.currentItem === items[0])
        #expect(!player.canInsert(items[0], after: nil))
        // After one that isn't there: nowhere.
        #expect(!player.canInsert(items[1], after: items[2]))
        player.insert(items[1], after: items[2])
        #expect(player.items() == [items[0]])

        player.insert(items[2], after: nil)
        player.insert(items[1], after: items[0])
        player.insert(items[1], after: nil)
        #expect(player.items() == [items[0], items[1], items[2]])
        #expect(await eventually { items[0].status == .readyToPlay })

        // One that's waiting goes, and the current one stays.
        player.remove(items[1])
        #expect(player.items() == [items[0], items[2]])
        #expect(player.currentItem === items[0])

        // Without the current one, the next is.
        player.remove(items[0])
        #expect(player.currentItem === items[2])
        #expect(await eventually { items[2].status == .readyToPlay })

        // One in place of the current, with those after it left.
        player.insert(items[1], after: nil)
        player.replaceCurrentItem(with: items[3])
        #expect(player.items() == [items[3], items[1]])
        player.replaceCurrentItem(with: items[1])
        #expect(player.items() == [items[1]])
        player.insert(items[0], after: nil)
        player.replaceCurrentItem(with: nil)
        #expect(player.items() == [items[0]])

        // On to the next, paused as it was, and to nothing after the last.
        player.insert(items[2], after: nil)
        player.advanceToNextItem()
        #expect(player.currentItem === items[2])
        #expect(player.rate == 0)
        player.advanceToNextItem()
        #expect(player.currentItem == nil)
        player.advanceToNextItem()
        #expect(player.items().isEmpty)

        player.insert(items[0], after: nil)
        player.insert(items[1], after: nil)
        player.removeAllItems()
        #expect(player.items().isEmpty)
        #expect(player.currentItem == nil)
    }

    @Test func itStaysOnAnItemWhenToldToPause() async throws {
        let movie = try Movie()
        let items = (0..<2).map { _ in AVPlayerItem(url: movie.url) }
        let player = AVQueuePlayer(items: items)
        player.actionAtItemEnd = .pause
        player.playImmediately(atRate: 4)
        #expect(await eventually { player.rate == 0 && items[0].currentTime().seconds > 0.9 })
        #expect(player.currentItem === items[0])
        #expect(player.items() == items)

        // Asked to play there, it plays nothing, and doesn't go on.
        player.play()
        try? await Task.sleep(nanoseconds: 100_000_000)
        #expect(player.rate == 0)
        #expect(player.currentItem === items[0])

        // Told to do nothing, it stays on the item, still playing, until
        // it's sent on.
        let others = (0..<2).map { _ in AVPlayerItem(url: movie.url) }
        let staying = AVQueuePlayer(items: others)
        staying.actionAtItemEnd = .none
        staying.playImmediately(atRate: 4)
        #expect(await eventually { others[0].currentTime().seconds > 1.2 })
        #expect(staying.currentItem === others[0])
        #expect(staying.rate == 4)
        staying.advanceToNextItem()
        #expect(staying.currentItem === others[1])
        #expect(await eventually { others[1].currentTime().seconds > 1.2 })
        #expect(staying.rate == 4)
        staying.pause()
    }

    @Test func anItemIsLooped() async throws {
        let movie = try Movie()
        let template = AVPlayerItem(url: movie.url)
        let stale = AVPlayerItem(url: movie.url)
        let player = AVQueuePlayer(items: [stale])
        let looper = AVPlayerLooper(player: player, templateItem: template)
        #expect(looper.status == .ready)
        #expect(looper.loopCount == 0)
        #expect(looper.loopingPlayerItems.count == 2)
        // Its own items, of the template's asset, in place of what was.
        #expect(player.items() == looper.loopingPlayerItems)
        #expect(!player.items().contains(template))

        player.playImmediately(atRate: 4)
        #expect(await eventually { looper.loopCount >= 3 })
        #expect(player.rate == 4)
        #expect(player.items().count == 2)

        // The loop that's playing is the last.
        looper.disableLooping()
        #expect(looper.status == .cancelled)
        let count = looper.loopCount
        #expect(await eventually { player.currentItem == nil })
        #expect(player.rate == 4)
        #expect(looper.loopCount <= count + 1)
    }

    @Test func aLoopsSoundHasNoGap() async throws {
        let movie = try Movie(sound: true)
        let output = HeardOutput()
        let player = AVQueuePlayer(playerItem: nil, audioOutput: { output })
        let looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: movie.url))
        player.playImmediately(atRate: 2)
        #expect(await eventually { looper.loopCount >= 3 })
        looper.disableLooping()
        #expect(await eventually { player.currentItem == nil })
        #expect(output.opens == 1)
        #expect(output.gaps == 0)
    }
}
