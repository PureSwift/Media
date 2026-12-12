import Foundation

/// One of an asset's tracks, as an item plays it: whether its pictures are
/// shown, or its sound heard.
///
/// An item has one for each of its asset's tracks once it's ready. The
/// player plays the first track of pictures and the first of sound it can
/// decode: disabling that one hides the pictures, or silences the sound,
/// while the item plays on as it did.
public final class AVPlayerItemTrack: NSObject, @unchecked Sendable {

    /// The asset's track this is.
    public let assetTrack: AVAssetTrack?

    private let lock = NSLock()

    private var enabled = true

    /// Told when it's enabled or disabled.
    private let changed: @Sendable () -> Void

    package init(assetTrack: AVAssetTrack, changed: @escaping @Sendable () -> Void) {
        self.assetTrack = assetTrack
        self.changed = changed
    }

    /// Whether the track is shown or heard: it is, to begin with.
    public var isEnabled: Bool {
        get { lock.withLock { enabled } }
        set {
            let isChange = lock.withLock {
                defer { enabled = newValue }
                return enabled != newValue
            }
            if isChange { changed() }
        }
    }
}
