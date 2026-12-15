import AVFoundation
import Foundation
import Testing

/// When an item says its time jumped, by Apple's own AVFoundation on its
/// platforms and by this package's on Linux.
///
/// Sound alone isn't tested: Apple's says so too each time it starts to
/// play or its rate changes, which this package's doesn't.
@MainActor @Suite(.serialized) struct JumpConformanceTests {

    private func time(_ seconds: Double) -> CMTime {
        CMTime(seconds: seconds, preferredTimescale: 600)
    }

    /// Counts the times `item` says its time jumped, until the observer
    /// returned is removed.
    private func countJumps(of item: AVPlayerItem, in count: Shared<Int>) -> NSObjectProtocol {
        NotificationCenter.default.addObserver(forName: AVPlayerItem.timeJumpedNotification, object: item, queue: nil) { _ in
            count.update { $0 += 1 }
        }
    }

    /// Whether the count comes to `expected`, and stays.
    private func settles(_ count: Shared<Int>, at expected: Int) async -> Bool {
        _ = await eventually(within: 3) { count.value >= expected }
        await wait(0.3)
        if count.value != expected { Issue.record("\(count.value) jumps, not \(expected)") }
        return count.value == expected
    }

    @Test func itsTimeJumpsWhenItsSoughtAndAtItsEnd() async throws {
        let movie = try await ConformanceMovie()
        let item = AVPlayerItem(url: movie.url)
        let jumps = Shared(0)
        let observer = countJumps(of: item, in: jumps)
        defer { NotificationCenter.default.removeObserver(observer) }

        // Not with no player; once, when it's ready.
        #expect(await item.seek(to: time(0.1), toleranceBefore: .zero, toleranceAfter: .zero))
        #expect(await settles(jumps, at: 0))
        let player = AVPlayer(playerItem: item)
        player.isMuted = true
        #expect(await eventually { item.status == .readyToPlay })
        #expect(await settles(jumps, at: 1))

        // By a seek that moves it, and a step.
        #expect(await player.seek(to: time(0.5), toleranceBefore: .zero, toleranceAfter: .zero))
        #expect(await settles(jumps, at: 2))
        #expect(await player.seek(to: time(0.5), toleranceBefore: .zero, toleranceAfter: .zero))
        #expect(await settles(jumps, at: 2))
        #expect(await player.seek(to: time(0.3)))
        #expect(await settles(jumps, at: 3))
        item.step(byCount: 1)
        #expect(await settles(jumps, at: 4))

        // Not by playing, at any rate, or pausing.
        #expect(await player.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero))
        #expect(await settles(jumps, at: 5))
        player.play()
        #expect(await eventually(within: 3) { player.currentTime().seconds > 0.1 })
        player.rate = 2
        await wait(0.1)
        player.pause()
        #expect(await settles(jumps, at: 5))

        // When it pauses at its end, and not when told to play there.
        #expect(await player.seek(to: time(0.8), toleranceBefore: .zero, toleranceAfter: .zero))
        #expect(await settles(jumps, at: 6))
        player.play()
        #expect(await eventually(within: 3) { player.rate == 0 })
        #expect(await settles(jumps, at: 7))
        player.play()
        #expect(await settles(jumps, at: 7))
    }

    @Test func toldToDoNothingAtItsEndItsTimeDoesntJumpThere() async throws {
        let movie = try await ConformanceMovie()
        let item = AVPlayerItem(url: movie.url)
        let jumps = Shared(0)
        let observer = countJumps(of: item, in: jumps)
        defer { NotificationCenter.default.removeObserver(observer) }
        let player = AVPlayer(playerItem: item)
        player.isMuted = true
        player.actionAtItemEnd = .none
        #expect(await eventually { item.status == .readyToPlay })
        #expect(await settles(jumps, at: 1))
        player.play()
        #expect(await eventually(within: 3) { player.currentTime().seconds > 1.2 })
        player.pause()
        #expect(await settles(jumps, at: 1))
    }

    @Test func inAQueueEachItemsTimeJumpsOnceAsItsReady() async throws {
        let movie = try await ConformanceMovie()
        let first = AVPlayerItem(url: movie.url)
        let second = AVPlayerItem(url: movie.url)
        let (firstJumps, secondJumps) = (Shared(0), Shared(0))
        let observers = [countJumps(of: first, in: firstJumps), countJumps(of: second, in: secondJumps)]
        defer { observers.forEach { NotificationCenter.default.removeObserver($0) } }
        let player = AVQueuePlayer(items: [first, second])
        player.isMuted = true
        #expect(await eventually { first.status == .readyToPlay })
        player.play()
        #expect(await eventually(within: 3) { player.currentItem === second })
        #expect(await eventually(within: 3) { second.currentTime().seconds > 0.2 })
        player.pause()
        // Going on to the next isn't a jump.
        #expect(await settles(firstJumps, at: 1))
        #expect(await settles(secondJumps, at: 1))
    }
}
