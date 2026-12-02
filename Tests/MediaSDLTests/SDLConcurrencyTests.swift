import Foundation
import MediaCore
import MediaPlayback
import MediaSDL
import Testing

/// Outputs made, opened and dropped on several threads at once, as players
/// on threads of their own make them.
@Suite(.serialized) struct SDLConcurrencyTests {

    init() {
        setenv("SDL_AUDIO_DRIVER", "dummy", 1)
    }

    @Test func outputsComeAndGoOnThreadsAtOnce() {
        let format = AudioFormat.linearPCM(sampleRate: 48000, channelLayout: .stereo, layout: .float32)
        let group = DispatchGroup()
        let failures = Counter()
        for _ in 0..<8 {
            group.enter()
            Thread.detachNewThread {
                for _ in 0..<200 {
                    do {
                        let output = try SDLAudioOutput()
                        try output.open(format)
                        output.isPaused = false
                        output.flush()
                    } catch {
                        failures.add()
                    }
                }
                group.leave()
            }
        }
        #expect(group.wait(timeout: .now() + 60) == .success, "an output never came back")
        #expect(failures.value == 0)
    }
}

private final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    func add() { lock.lock(); count += 1; lock.unlock() }
    var value: Int { lock.lock(); defer { lock.unlock() }; return count }
}
