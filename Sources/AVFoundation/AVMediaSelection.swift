import Foundation

/// What a track is for, which an asset's tracks are chosen among by.
public struct AVMediaCharacteristic: RawRepresentable, Hashable, Sendable {

    public var rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    /// Heard: its sound.
    public static let audible = AVMediaCharacteristic(rawValue: "AVMediaCharacteristicAudible")

    /// Read: its subtitles.
    public static let legible = AVMediaCharacteristic(rawValue: "AVMediaCharacteristicLegible")

    /// Seen: its pictures.
    public static let visual = AVMediaCharacteristic(rawValue: "AVMediaCharacteristicVisual")
}

/// Tracks of an asset of which one is played: of its sound, in another
/// language each, say.
public final class AVMediaSelectionGroup: NSObject, Sendable {

    /// One a track, in the file's order.
    public let options: [AVMediaSelectionOption]

    package init(options: [AVMediaSelectionOption]) {
        self.options = options
    }

    /// The one played unless another is chosen: the first the file has
    /// play, or the first.
    public var defaultOption: AVMediaSelectionOption? {
        options.first { $0.track.isEnabled } ?? options.first
    }

    /// Whether none may be chosen: it may, which leaves the item silent.
    public var allowsEmptySelection: Bool { true }

    /// The option of a track.
    package func option(for trackID: CMPersistentTrackID) -> AVMediaSelectionOption? {
        options.first { $0.track.trackID == trackID }
    }
}

/// One of a group's tracks.
public final class AVMediaSelectionOption: NSObject, Sendable {

    package let track: AVAssetTrack

    package init(track: AVAssetTrack) {
        self.track = track
    }

    public var mediaType: AVMediaType { track.mediaType }

    /// Whether it can be played: those read here can.
    public var isPlayable: Bool { true }

    /// Its language as a BCP 47 tag: "en" for English, "und" where the file
    /// doesn't say.
    public var extendedLanguageTag: String? {
        let code = track.languageCode
        guard code != "und" else { return code }
        return Locale.LanguageCode(code).identifier(.alpha2) ?? code
    }

    public var locale: Locale? {
        extendedLanguageTag.map(Locale.init(identifier:))
    }

    /// Its language, by name, in the user's own.
    public var displayName: String {
        guard let tag = extendedLanguageTag, tag != "und" else { return "Unknown language" }
        return Locale.current.localizedString(forLanguageCode: tag) ?? tag
    }

    public override func isEqual(_ object: Any?) -> Bool {
        (object as? AVMediaSelectionOption)?.track === track
    }

    public override var hash: Int { ObjectIdentifier(track).hashValue }
}

/// Which option of each group an item plays.
public final class AVMediaSelection: NSObject, @unchecked Sendable {

    private let sound: AVPlayerItem.SoundChoice

    package init(sound: AVPlayerItem.SoundChoice) {
        self.sound = sound
    }

    /// The option played of `group`; nil where none is.
    public func selectedMediaOption(in group: AVMediaSelectionGroup) -> AVMediaSelectionOption? {
        guard group.options.contains(where: { $0.mediaType == .audio }) else { return nil }
        switch sound {
        case .automatic: return group.defaultOption
        case .track(let id): return group.option(for: id)
        case .none: return nil
        }
    }
}
