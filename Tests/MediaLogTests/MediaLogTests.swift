import MediaCore
import MediaLog
import Synchronization
import Testing
import VideoCodec

/// One at a time: the log is the whole process's.
@Suite(.serialized) struct MediaLogTests {

    private final class Messages: Sendable {
        private let all = Mutex<[(MediaLog.Level, String)]>([])

        func add(_ level: MediaLog.Level, _ message: String) { all.withLock { $0.append((level, message)) } }

        /// Those so far, which it then hasn't.
        func take() -> [(MediaLog.Level, String)] {
            all.withLock { all in
                defer { all = [] }
                return all
            }
        }
    }

    /// Has libavcodec say something: H.264 that isn't.
    private func decodeNonsense() throws {
        let decoder = try VideoDecoder(format: VideoFormat(codec: .h264, width: 16, height: 16), options: .init(threadCount: 1))
        let sample = SampleBuffer(
            data: BlockBuffer(bytes: [UInt8](repeating: 7, count: 64)), format: nil,
            timing: SampleTiming(presentationTime: .zero), flags: .sync
        )
        _ = try? decoder.decode(sample)
        _ = try? decoder.finish()
    }

    @Test func givesMessagesToTheHandler() throws {
        let before = MediaLog.level
        defer {
            MediaLog.setHandler(nil)
            MediaLog.level = before
        }
        #expect(before == .info)
        let messages = Messages()
        MediaLog.setHandler { level, message in messages.add(level, message) }
        MediaLog.level = .debug
        #expect(MediaLog.level == .debug)
        try decodeNonsense()
        let found = messages.take()
        #expect(found.contains { $0.0 <= .error })
        #expect(found.contains { $0.1.contains("h264") }, "says what it's from")
        #expect(found.allSatisfy { !$0.1.isEmpty && !$0.1.hasSuffix("\n") })

        // Less is let through, and then nothing.
        MediaLog.level = .error
        try decodeNonsense()
        let errors = messages.take()
        #expect(!errors.isEmpty && errors.allSatisfy { $0.0 <= .error })
        MediaLog.level = .quiet
        try decodeNonsense()
        #expect(messages.take().isEmpty)
    }
}
