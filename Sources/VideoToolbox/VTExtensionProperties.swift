import CoreMedia
import Foundation

/// What can be known of a codec's extension.
public struct VTExtensionPropertiesKey: RawRepresentable, Hashable, @unchecked Sendable {

    public var rawValue: CFString

    public init(rawValue: CFString) {
        self.rawValue = rawValue
    }

    public static let extensionIdentifier = VTExtensionPropertiesKey(rawValue: "MediaExtensionIdentifier")
    public static let extensionName = VTExtensionPropertiesKey(rawValue: "MediaExtensionName")
    public static let containingBundleName = VTExtensionPropertiesKey(rawValue: "MediaExtensionContainingBundleName")
    public static let extensionURL = VTExtensionPropertiesKey(rawValue: "MediaExtensionURL")
    public static let containingBundleURL = VTExtensionPropertiesKey(rawValue: "MediaExtensionContainingBundleURL")
}

/// What's known of the extension that decodes a track. There are no media
/// extensions here, so it throws what Apple's does for a codec without one:
/// `kVTCouldNotFindExtensionErr`.
public func VTVideoDecoderExtensionProperties(_ formatDesc: CMFormatDescription) throws -> [VTExtensionPropertiesKey: Any] {
    throw statusError(kVTCouldNotFindExtensionErr)
}

/// What's known of the extension that processes a track's RAW pictures:
/// as above, there are none.
public func VTRAWProcessorExtensionProperties(_ formatDesc: CMFormatDescription) throws -> [VTExtensionPropertiesKey: Any] {
    throw statusError(kVTCouldNotFindExtensionErr)
}
