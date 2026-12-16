import AVFoundation
import Foundation
import Testing

/// What a queue of items, and a looper, do: by Apple's AVFoundation on its
/// platforms and by this package's on Linux.
@MainActor @Suite(.serialized) struct QueueConformanceTests {

    /// Lists the items that played to their end, in order, until the
    /// observers returned are removed.
    private func ends(of items: [AVPlayerItem], in ended: Shared<[Int]>) -> [NSObjectProtocol] {
        items.enumerated().map { index, item in
            NotificationCenter.default.addObserver(
                forName: AVPlayerItem.didPlayToEndTimeNotification, object: item, queue: nil
            ) { _ in ended.update { $0.append(index) } }
        }
    }

    /// Lists the items still to come whenever one of `items` ends, so that
    /// a turn too short for a busy machine to see is still known of. The
    /// one that ended may be in the queue yet, and isn't listed.
    private func following(_ items: [AVPlayerItem], in player: AVQueuePlayer, to turns: Shared<[[Int]]>) -> [NSObjectProtocol] {
        items.map { item in
            NotificationCenter.default.addObserver(
                forName: AVPlayerItem.didPlayToEndTimeNotification, object: item, queue: nil
            ) { _ in
                let rest = player.items().filter { $0 !== item }
                turns.update { $0.append(rest.compactMap { next in items.firstIndex { $0 === next } }) }
            }
        }
    }

    private func items(_ count: Int, of movie: ConformanceMovie) -> [AVPlayerItem] {
        (0..<count).map { _ in AVPlayerItem(url: movie.url) }
    }

    @Test func itPlaysItsItemsInTurn() async throws {
        let movie = try await ConformanceMovie()
        let items = items(3, of: movie)
        let ended = Shared<[Int]>([])
        let observers = ends(of: items, in: ended)
        defer { observers.forEach { NotificationCenter.default.removeObserver($0) } }
        let rateChanges = Shared(0)
        let player = AVQueuePlayer(items: items)
        let turns = Shared<[[Int]]>([])
        let turnObservers = following(items, in: player, to: turns)
        defer { turnObservers.forEach { NotificationCenter.default.removeObserver($0) } }
        let rateObserver = NotificationCenter.default.addObserver(
            forName: AVPlayer.rateDidChangeNotification, object: player, queue: nil
        ) { _ in rateChanges.update { $0 += 1 } }
        defer { NotificationCenter.default.removeObserver(rateObserver) }

        #expect(player.actionAtItemEnd == .advance)
        #expect(player.items() == items)
        #expect(player.currentItem === items[0])
        player.playImmediately(atRate: 2)

        // After the last there's nothing, and it still waits to play.
        #expect(await eventually { player.currentItem == nil })
        #expect(player.items().isEmpty)
        #expect(player.rate == 2)
        #expect(player.timeControlStatus == .waitingToPlayAtSpecifiedRate)
        #expect(await eventually { ended.value == [0, 1, 2] })
        #expect(await eventually { turns.value == [[1, 2], [2], []] })
        #expect(rateChanges.value == 1)

        // What's put in then plays at once, until it's paused.
        let more = self.items(2, of: movie)
        player.insert(more[0], after: nil)
        #expect(player.currentItem === more[0])
        #expect(await eventually { more[0].currentTime().seconds > 0.5 })
        #expect(player.rate == 2)
        #expect(await eventually { player.currentItem == nil })
        player.pause()
        #expect(player.rate == 0)
        #expect(player.timeControlStatus == .paused)
        player.insert(more[1], after: nil)
        #expect(await eventually { more[1].status == .readyToPlay })
        #expect(player.rate == 0)
        #expect(more[1].currentTime() == .zero)
    }

    @Test func itsQueueIsChanged() async throws {
        let movie = try await ConformanceMovie()
        let items = items(4, of: movie)
        let player = AVQueuePlayer()
        #expect(player.items().isEmpty)
        #expect(player.currentItem == nil)

        #expect(player.canInsert(items[0], after: nil))
        player.insert(items[0], after: nil)
        #expect(player.currentItem === items[0])
        #expect(!player.canInsert(items[0], after: nil))

        player.insert(items[2], after: nil)
        player.insert(items[1], after: items[0])
        #expect(player.items() == [items[0], items[1], items[2]])
        #expect(player.canInsert(items[3], after: items[1]))

        // One that's waiting goes, and the current one stays.
        player.remove(items[1])
        #expect(player.items() == [items[0], items[2]])
        #expect(player.currentItem === items[0])

        // Without the current one, the next is.
        player.remove(items[0])
        #expect(await eventually { player.currentItem === items[2] })
        #expect(player.items() == [items[2]])

        // On to the next, paused as it was, and to nothing after the last.
        player.insert(items[3], after: nil)
        player.advanceToNextItem()
        #expect(await eventually { player.currentItem === items[3] })
        #expect(player.rate == 0)
        player.advanceToNextItem()
        #expect(await eventually { player.currentItem == nil })
        player.advanceToNextItem()
        #expect(player.items().isEmpty)

        // One taken out goes back in.
        player.insert(items[0], after: nil)
        player.insert(items[1], after: nil)
        #expect(player.items() == [items[0], items[1]])
        player.removeAllItems()
        #expect(player.items().isEmpty)
        #expect(player.currentItem == nil)
    }

    @Test func itPassesOverItemsThatCannotBePlayed() async throws {
        let movie = try await ConformanceMovie()
        let items = [
            AVPlayerItem(url: ConformanceMovie.missing), AVPlayerItem(url: movie.url),
            AVPlayerItem(url: ConformanceMovie.missing), AVPlayerItem(url: movie.url),
            AVPlayerItem(url: ConformanceMovie.missing),
        ]
        let ended = Shared<[Int]>([])
        let observers = ends(of: items, in: ended)
        defer { observers.forEach { NotificationCenter.default.removeObserver($0) } }

        // Paused, it goes on to the first it can play, and stays paused.
        let player = AVQueuePlayer(items: items)
        #expect(await eventually { player.currentItem === items[1] })
        #expect(await eventually { items[0].status == .failed })
        #expect(items[0].error != nil)
        #expect(player.rate == 0)
        #expect(await eventually { items[1].status == .readyToPlay })

        // Playing, past the one between, and past the last to nothing.
        player.playImmediately(atRate: 2)
        #expect(await eventually { player.currentItem == nil })
        #expect(items[2].status == .failed)
        #expect(await eventually { items[4].status == .failed })
        #expect(player.rate == 2)
        #expect(player.items().isEmpty)
        #expect(await eventually { ended.value == [1, 3] })
    }

    @Test func toldToPauseItStaysOnAnItem() async throws {
        let movie = try await ConformanceMovie()
        let items = items(2, of: movie)
        let player = AVQueuePlayer(items: items)
        player.actionAtItemEnd = .pause
        player.playImmediately(atRate: 2)
        #expect(await eventually { player.rate == 0 && items[0].currentTime().seconds > 0.9 })
        #expect(player.currentItem === items[0])
        #expect(player.items() == items)
        player.play()
        await wait(0.2)
        #expect(player.rate == 0)
        #expect(player.currentItem === items[0])

        // And on one that can't be played.
        let stuck = AVQueuePlayer()
        stuck.actionAtItemEnd = .pause
        let bad = AVPlayerItem(url: ConformanceMovie.missing)
        stuck.insert(bad, after: nil)
        stuck.insert(AVPlayerItem(url: movie.url), after: nil)
        #expect(await eventually { bad.status == .failed })
        await wait(0.1)
        #expect(stuck.currentItem === bad)
    }

    @Test func toldToDoNothingItStaysOnAnItemPlaying() async throws {
        let movie = try await ConformanceMovie()
        let items = items(2, of: movie)
        let player = AVQueuePlayer(items: items)
        player.actionAtItemEnd = .none
        player.playImmediately(atRate: 2)
        #expect(await eventually { items[0].currentTime().seconds > 1.2 })
        #expect(player.currentItem === items[0])
        #expect(player.rate == 2)
        player.advanceToNextItem()
        #expect(await eventually { player.currentItem === items[1] })
        #expect(await eventually { items[1].currentTime().seconds > 1.2 })
        #expect(player.rate == 2)
        player.pause()
    }

    @Test func anItemIsLooped() async throws {
        let movie = try await ConformanceMovie()
        let template = AVPlayerItem(url: movie.url)
        let player = AVQueuePlayer()
        let looper = AVPlayerLooper(player: player, templateItem: template)
        #expect(await eventually { looper.status == .ready })
        #expect(looper.error == nil)
        #expect(looper.loopCount == 0)
        // Its own items, of the template's asset.
        #expect(!looper.loopingPlayerItems.isEmpty)
        #expect(!looper.loopingPlayerItems.contains(template))
        #expect(!player.items().contains(template))
        #expect(player.currentItem != nil)

        player.playImmediately(atRate: 2)
        #expect(await eventually { looper.loopCount >= 3 })
        #expect(player.rate == 2)

        // The loop that's playing is the last.
        looper.disableLooping()
        let count = looper.loopCount
        #expect(await eventually { player.currentItem == nil })
        #expect(looper.loopCount <= count + 1)
        #expect(player.rate == 2)
        player.pause()
    }
}
