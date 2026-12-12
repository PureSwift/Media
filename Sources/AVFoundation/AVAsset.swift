import Foundation
import MediaCore
import MediaFiles

/// Media at a URL: a file, or a stream FFmpeg can read (HTTP, HLS).
///
/// What it is, is read when first asked for, with `load`: how long it
/// lasts, and its tracks.
public class AVAsset: NSObject, @unchecked Sendable {

    /// Where the media is.
    package let location: URL

    /// What the file says of itself.
    fileprivate struct Contents {
        var duration: CMTime
        var tracks: [AVAssetTrack]
        /// Its tracks of sound, as a choice of one: nil without any.
        var audible: AVMediaSelectionGroup?
    }

    private let lock = NSLock()

    /// What was read, or why it couldn't be; nil until it's asked for.
    private var contents: Result<Contents, Error>?

    public init(url: URL) {
        self.location = url
    }

    /// Loads a property: `try await asset.load(.duration)`. Throws where
    /// the media can't be opened.
    public func load<Value>(_ property: AVAsyncProperty<AVAsset, Value>) async throws -> Value {
        try property.value(self, await read())
    }

    /// Loads two properties at once.
    public func load<A, B>(_ first: AVAsyncProperty<AVAsset, A>, _ second: AVAsyncProperty<AVAsset, B>) async throws -> (A, B) {
        let contents = try await read()
        return (try first.value(self, contents), try second.value(self, contents))
    }

    /// Loads three properties at once.
    public func load<A, B, C>(
        _ first: AVAsyncProperty<AVAsset, A>, _ second: AVAsyncProperty<AVAsset, B>, _ third: AVAsyncProperty<AVAsset, C>
    ) async throws -> (A, B, C) {
        let contents = try await read()
        return (try first.value(self, contents), try second.value(self, contents), try third.value(self, contents))
    }

    /// Its tracks of one kind, in the file's order.
    public func loadTracks(withMediaType mediaType: AVMediaType) async throws -> [AVAssetTrack] {
        try await read().tracks.filter { $0.mediaType == mediaType }
    }

    /// The choice of its tracks with a characteristic: of its sound, for
    /// `.audible`, one option a track; nil for others, and without sound.
    public func loadMediaSelectionGroup(for mediaCharacteristic: AVMediaCharacteristic) async throws -> AVMediaSelectionGroup? {
        let contents = try await read()
        return mediaCharacteristic == .audible ? contents.audible : nil
    }

    /// The choice of its sound, once read: nil before.
    package var audibleGroup: AVMediaSelectionGroup? {
        lock.withLock {
            guard case .success(let contents)? = contents else { return nil }
            return contents.audible
        }
    }

    /// Opens the media, the first time, off the caller's thread.
    private func read() async throws -> Contents {
        if let contents = lock.withLock({ self.contents }) { return try contents.get() }
        let location = location
        let result: Result<Contents, Error> = await withCheckedContinuation { continuation in
            DispatchQueue.global().async {
                continuation.resume(returning: Result { try AVAsset.contents(of: location) })
            }
        }
        // The first read is the one kept.
        return try lock.withLock {
            if contents == nil { contents = result }
            return contents ?? result
        }.get()
    }

    /// Its tracks, to the player that opened the media and read these of
    /// it: as already loaded, or from what the player read, so that the
    /// media isn't opened again for them.
    package func tracks(asReadBy tracks: [MediaReader.Track], lasting duration: MediaTime) -> [AVAssetTrack] {
        lock.withLock {
            if case .success(let contents)? = contents { return contents.tracks }
            let read = AVAsset.contents(of: tracks, lasting: duration)
            contents = .success(read)
            return read.tracks
        }
    }

    private static func contents(of location: URL) throws -> Contents {
        let reader = try MediaReader(url: location.isFileURL ? location.path : location.absoluteString)
        return contents(of: reader.tracks, lasting: reader.duration)
    }

    private static func contents(of read: [MediaReader.Track], lasting: MediaTime) -> Contents {
        let duration: CMTime = lasting.isNumeric ? lasting : .indefinite
        // Its pictures and sound: other tracks aren't told of.
        let tracks = read.compactMap { track -> AVAssetTrack? in
            var size = CGSize.zero
            let mediaType: AVMediaType
            switch track.format {
            case .video(let format):
                mediaType = .video
                let (horizontal, vertical) = format.pixelAspectRatio
                let widen = horizontal > 0 && vertical > 0 ? CGFloat(horizontal) / CGFloat(vertical) : 1
                size = CGSize(width: (CGFloat(format.width) * widen).rounded(), height: CGFloat(format.height))
            case .audio:
                mediaType = .audio
            case .other:
                return nil
            }
            let lasts = track.duration.isNumeric ? track.duration : duration
            return AVAssetTrack(
                trackID: CMPersistentTrackID(track.id + 1), mediaType: mediaType, naturalSize: size,
                nominalFrameRate: Float(track.frameRate), timeRange: CMTimeRange(start: .zero, duration: lasts),
                languageCode: track.language ?? "und", isEnabled: track.isDefault
            )
        }
        let sounds = tracks.filter { $0.mediaType == .audio }
        let audible = sounds.isEmpty ? nil : AVMediaSelectionGroup(options: sounds.map(AVMediaSelectionOption.init(track:)))
        return Contents(duration: duration, tracks: tracks, audible: audible)
    }
}

/// Media at a URL, which it tells.
public class AVURLAsset: AVAsset, @unchecked Sendable {

    public var url: URL { location }

    /// Creates an asset for the media at `url`. No options are used.
    public init(url: URL, options: [String: Any]? = nil) {
        super.init(url: url)
    }
}

/// What a track holds.
public struct AVMediaType: RawRepresentable, Hashable, Sendable {

    public var rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    public init(_ rawValue: String) {
        self.rawValue = rawValue
    }

    public static let video = AVMediaType(rawValue: "vide")

    public static let audio = AVMediaType(rawValue: "soun")
}

/// One of an asset's tracks: its pictures, or its sound.
public final class AVAssetTrack: NSObject, Sendable {

    /// Its number in the asset, from 1.
    public let trackID: CMPersistentTrackID

    public let mediaType: AVMediaType

    fileprivate let naturalSize: CGSize

    fileprivate let nominalFrameRate: Float

    fileprivate let timeRange: CMTimeRange

    /// Its language, as an ISO 639-2 code: "und" where the file doesn't say.
    package let languageCode: String

    /// Whether the file has it play: of several tracks of sound, the one
    /// played unless another is chosen.
    package let isEnabled: Bool

    fileprivate init(
        trackID: CMPersistentTrackID, mediaType: AVMediaType, naturalSize: CGSize, nominalFrameRate: Float, timeRange: CMTimeRange,
        languageCode: String, isEnabled: Bool
    ) {
        self.trackID = trackID
        self.mediaType = mediaType
        self.naturalSize = naturalSize
        self.nominalFrameRate = nominalFrameRate
        self.timeRange = timeRange
        self.languageCode = languageCode
        self.isEnabled = isEnabled
    }

    /// Loads a property: `try await track.load(.naturalSize)`.
    public func load<Value>(_ property: AVAsyncProperty<AVAssetTrack, Value>) async throws -> Value {
        try property.value(self, nil)
    }

    /// Loads two properties at once.
    public func load<A, B>(_ first: AVAsyncProperty<AVAssetTrack, A>, _ second: AVAsyncProperty<AVAssetTrack, B>) async throws -> (A, B) {
        (try first.value(self, nil), try second.value(self, nil))
    }

    /// Loads three properties at once.
    public func load<A, B, C>(
        _ first: AVAsyncProperty<AVAssetTrack, A>, _ second: AVAsyncProperty<AVAssetTrack, B>, _ third: AVAsyncProperty<AVAssetTrack, C>
    ) async throws -> (A, B, C) {
        (try first.value(self, nil), try second.value(self, nil), try third.value(self, nil))
    }
}

/// A property of an asset or a track that `load` reads: `.duration`,
/// `.tracks`, `.naturalSize`.
public struct AVAsyncProperty<Root, Value>: Sendable {

    /// The value, of what was read of an asset; a track has its own.
    fileprivate let value: @Sendable (Root, AVAsset.Contents?) throws -> Value
}

extension AVAsyncProperty where Root == AVAsset, Value == CMTime {

    /// How long it lasts; indefinite for a stream that doesn't say.
    public static var duration: AVAsyncProperty<AVAsset, CMTime> {
        AVAsyncProperty { _, contents in contents?.duration ?? .indefinite }
    }
}

extension AVAsyncProperty where Root == AVAsset, Value == [AVAssetTrack] {

    /// Its tracks, in the file's order.
    public static var tracks: AVAsyncProperty<AVAsset, [AVAssetTrack]> {
        AVAsyncProperty { _, contents in contents?.tracks ?? [] }
    }
}

extension AVAsyncProperty where Root == AVAsset, Value == Bool {

    /// Whether there's anything in it to play.
    public static var isPlayable: AVAsyncProperty<AVAsset, Bool> {
        AVAsyncProperty { _, contents in !(contents?.tracks.isEmpty ?? true) }
    }
}

extension AVAsyncProperty where Root == AVAssetTrack, Value == CGSize {

    /// The size of its pictures, with square pixels; zero for sound.
    public static var naturalSize: AVAsyncProperty<AVAssetTrack, CGSize> {
        AVAsyncProperty { track, _ in track.naturalSize }
    }
}

extension AVAsyncProperty where Root == AVAssetTrack, Value == Float {

    /// How many pictures a second it has, or packets of sound; zero when
    /// the file doesn't say.
    public static var nominalFrameRate: AVAsyncProperty<AVAssetTrack, Float> {
        AVAsyncProperty { track, _ in track.nominalFrameRate }
    }
}

extension AVAsyncProperty where Root == AVAssetTrack, Value == CMTimeRange {

    /// When in the asset it plays.
    public static var timeRange: AVAsyncProperty<AVAssetTrack, CMTimeRange> {
        AVAsyncProperty { track, _ in track.timeRange }
    }
}

extension AVAsyncProperty where Root == AVAssetTrack, Value == String? {

    /// Its language, as an ISO 639-2 code: "und" where the file doesn't say.
    public static var languageCode: AVAsyncProperty<AVAssetTrack, String?> {
        AVAsyncProperty { track, _ in track.languageCode }
    }

    /// Its language as a BCP 47 tag, where the file has one apart from
    /// its code: none read here do.
    public static var extendedLanguageTag: AVAsyncProperty<AVAssetTrack, String?> {
        AVAsyncProperty { _, _ in nil }
    }
}

extension AVAsyncProperty where Root == AVAssetTrack, Value == Bool {

    /// Whether the file has it play.
    public static var isEnabled: AVAsyncProperty<AVAssetTrack, Bool> {
        AVAsyncProperty { track, _ in track.isEnabled }
    }
}
