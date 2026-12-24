import CFFmpeg
import Synchronization

/// What FFmpeg says as it works, which it writes to the standard error
/// unless it's told otherwise: how much of it, and where it goes.
///
/// FFmpeg has one log for the whole process, so these are for all of the
/// libraries here, and for anything else in the process that uses FFmpeg.
/// Set none of them, and it's as FFmpeg leaves it. They may be used from
/// any thread.
public enum MediaLog {

    /// How serious a message is, or how much is logged: messages of a level
    /// and those above it. Levels between these, as FFmpeg may add, are
    /// kept.
    public struct Level: RawRepresentable, Hashable, Comparable, Sendable {

        /// FFmpeg's number for it, less for the more serious.
        public var rawValue: Int32

        public init(rawValue: Int32) {
            self.rawValue = rawValue
        }

        /// Nothing at all.
        public static let quiet = Level(rawValue: -8)
        /// What it can't go on after, and the process may crash.
        public static let panic = Level(rawValue: 0)
        /// What it can't go on after.
        public static let fatal = Level(rawValue: 8)
        /// What was asked couldn't be done, or not all of it.
        public static let error = Level(rawValue: 16)
        /// What doesn't look right, and may not matter.
        public static let warning = Level(rawValue: 24)
        /// FFmpeg's own default.
        public static let info = Level(rawValue: 32)
        public static let verbose = Level(rawValue: 40)
        public static let debug = Level(rawValue: 48)
        public static let trace = Level(rawValue: 56)

        /// Whether less is logged at one than at the other.
        public static func < (lhs: Level, rhs: Level) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    /// How much is logged, wherever it goes.
    public static var level: Level {
        get { Level(rawValue: av_log_get_level()) }
        set { av_log_set_level(newValue.rawValue) }
    }

    /// Takes messages: each a line, or several, without its end, with what
    /// in FFmpeg it's from before it.
    public typealias Handler = @Sendable (_ level: Level, _ message: String) -> Void

    /// Sends the messages `level` lets through to `handler`, in place of the
    /// standard error; nil sends them back there.
    ///
    /// It's called on whichever of FFmpeg's threads has something to say,
    /// one at a time, and mustn't use FFmpeg itself.
    public static func setHandler(_ handler: Handler?) {
        state.withLock { $0 = State(handler: handler) }
        guard handler != nil else {
            cffmpeg_log_reset_callback()
            return
        }
        cffmpeg_log_install { level, part in
            guard let part else { return }
            MediaLog.receive(level, String(cString: part))
        }
    }

    private struct State {

        var handler: Handler?

        /// A line not ended yet: FFmpeg may say one in parts.
        var line = ""
    }

    private static let state = Mutex(State())

    /// A part of what FFmpeg says, in text, with libavutil's prefix at the
    /// start of each of its lines. The C side takes turns among FFmpeg's
    /// threads, as this once did with the lock.
    private static func receive(_ level: Int32, _ part: String) {
        state.withLock { state in
            guard let handler = state.handler else { return }
            state.line += part
            guard state.line.hasSuffix("\n") || state.line.utf8.count > 1 << 16 else { return }
            while state.line.hasSuffix("\n") { state.line.removeLast() }
            if !state.line.isEmpty { handler(Level(rawValue: level), state.line) }
            state.line = ""
        }
    }
}
