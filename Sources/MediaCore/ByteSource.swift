/// Bytes read from wherever they are, by their place: memory, an archive's
/// entry, a cache of what's downloaded.
///
/// Reads may come from any thread, and from several readers at once: each
/// says where it starts, so a source keeps no position.
public protocol ByteSource: AnyObject, Sendable {

    /// How many bytes there are; nil when that isn't known, which leaves a
    /// file whose index is at its end unreadable.
    var count: Int64? { get }

    /// Reads bytes from `offset` on, as many as fit `buffer` or fewer, and
    /// returns how many: 0 only at the end. It waits for those it doesn't
    /// have yet.
    func read(into buffer: UnsafeMutableRawBufferPointer, at offset: Int64) throws -> Int
}

/// Where a file's bytes come from: a path or a URL, or a `ByteSource`.
///
/// Two are equal when they have the same URL, or the same `ByteSource`, not
/// one with the same bytes, and the same `stillDuration`.
public struct MediaSource: Hashable, Sendable {

    package enum Storage: Sendable {
        case url(String)
        case bytes(any ByteSource)
    }

    package let storage: Storage

    /// The path or URL, or what the bytes were named, empty by default. The
    /// name's extension is a hint to what they are, no more.
    public let name: String

    /// How long it lasts, where it's a still picture: a file of one, such as
    /// a JPEG or PNG. Nil leaves it to the file, and FFmpeg gives those that
    /// don't say a twenty-fifth of a second. Any other file isn't changed.
    public var stillDuration: MediaTime?

    /// The bytes `source` has.
    public init(_ source: any ByteSource, name: String = "") {
        self.storage = .bytes(source)
        self.name = name
    }

    private init(url: String) {
        self.storage = .url(url)
        self.name = url
    }

    /// A path, or a URL in any protocol FFmpeg has.
    public static func url(_ url: String) -> MediaSource {
        MediaSource(url: url)
    }

    /// Bytes in memory, which aren't copied. Another made from the same
    /// bytes is another source: keep this one to compare by.
    public static func data(_ data: BlockBuffer, name: String = "") -> MediaSource {
        MediaSource(MemoryByteSource(data), name: name)
    }

    /// This source, lasting `duration` where it's a still picture.
    public func showing(for duration: MediaTime) -> MediaSource {
        var source = self
        source.stillDuration = duration
        return source
    }

    public static func == (lhs: MediaSource, rhs: MediaSource) -> Bool {
        guard lhs.stillDuration == rhs.stillDuration else { return false }
        return switch (lhs.storage, rhs.storage) {
        case (.url(let a), .url(let b)): a == b
        case (.bytes(let a), .bytes(let b)): a === b
        default: false
        }
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(stillDuration)
        switch storage {
        case .url(let url): hasher.combine(url)
        case .bytes(let source): hasher.combine(ObjectIdentifier(source))
        }
    }
}

/// Bytes in memory, as a source.
private final class MemoryByteSource: ByteSource {

    private let data: BlockBuffer

    init(_ data: BlockBuffer) {
        self.data = data
    }

    var count: Int64? { Int64(data.count) }

    func read(into buffer: UnsafeMutableRawBufferPointer, at offset: Int64) throws -> Int {
        guard offset >= 0, offset < Int64(data.count) else { return 0 }
        let start = Int(offset)
        let length = min(buffer.count, data.count - start)
        data.withUnsafeBytes { buffer.copyMemory(from: UnsafeRawBufferPointer(rebasing: $0[start..<start + length])) }
        return length
    }
}
