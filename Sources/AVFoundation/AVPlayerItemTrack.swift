import Foundation

/// One of an asset's tracks, as an item plays it: whether its pictures are
/// shown, or its sound heard.
///
/// An item has one for each of its asset's tracks once it's ready. The
/// player plays the first track of pictures it can decode, and the track
/// of sound the item's selection chooses: disabling either hides the
/// pictures, or silences the sound, while the item plays on as it did.
public final class AVPlayerItemTrack: NSObject, @unchecked Sendable {

    /// The asset's track this is.
    public let assetTrack: AVAssetTrack?

    private let lock = NSLock()

    /// As the file has it, until it's set.
    private var enabled: Bool

    private var isSet = false

    /// Told when it's enabled or disabled.
    private let changed: @Sendable () -> Void

    package init(assetTrack: AVAssetTrack, isEnabled: Bool, changed: @escaping @Sendable () -> Void) {
        self.assetTrack = assetTrack
        self.enabled = isEnabled
        self.changed = changed
    }

    /// Whether the track is shown or heard. To begin with, of its pictures
    /// as the file has it, and of its sound, whether it's the one chosen
    /// as the item opened; it isn't changed when another is chosen later,
    /// as Apple's isn't.
    public var isEnabled: Bool {
        get { lock.withLock { enabled } }
        set {
            let isChange = lock.withLock {
                defer { (enabled, isSet) = (newValue, true) }
                return enabled != newValue || !isSet
            }
            if isChange { changed() }
        }
    }

    /// Whether it was disabled: what the player plays of it isn't shown or
    /// heard then.
    package var isTurnedOff: Bool {
        lock.withLock { isSet && !enabled }
    }
}
