import CoreVideo
import Foundation

/// A picture to show, of AppKit's on a Mac: here an image, and its size in
/// points.
public final class NSImage: NSObject, @unchecked Sendable {

    public let size: CGSize

    private let image: CGImage

    public init(cgImage: CGImage, size: CGSize) {
        image = cgImage
        self.size = size == .zero ? CGSize(width: cgImage.width, height: cgImage.height) : size
    }

    public func cgImage() -> CGImage? { image }
}

/// The icon of the bundle a component is from: nil, as for any of Apple's
/// that's from none. A component here is the program's own.
@available(*, deprecated, renamed: "AudioComponentCopyIcon")
@discardableResult
public func AudioComponentGetIcon(_ comp: AudioComponent) -> NSImage? { nil }

/// The icon of the bundle a component is from: nil, as for any of Apple's
/// that's from none. A component here is the program's own.
@discardableResult
public func AudioComponentCopyIcon(_ comp: AudioComponent) -> NSImage? { nil }
