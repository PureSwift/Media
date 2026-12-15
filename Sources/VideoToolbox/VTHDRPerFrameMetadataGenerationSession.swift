import CoreMedia
import Foundation

/// A kind of metadata that a session makes.
public struct VTHDRPerFrameMetadataGenerationHDRFormatType: RawRepresentable, Hashable, @unchecked Sendable {

    public var rawValue: CFString

    public init(rawValue: CFString) {
        self.rawValue = rawValue
    }

    public init(_ rawValue: CFString) {
        self.init(rawValue: rawValue)
    }
}

/// Makes each HDR picture's metadata, for Dolby Vision. Nothing here can,
/// so there's never one: making it throws `kVTCouldNotCreateInstanceErr`.
public class VTHDRPerFrameMetadataGenerationSession: @unchecked Sendable {

    public enum HDRFormat: Int, Sendable {
        case dolbyVision
    }

    public init(framesPerSecond: Float, hdrFormats: [HDRFormat]? = nil) throws {
        guard framesPerSecond > 0 else { throw statusError(kVTParameterErr) }
        throw statusError(kVTCouldNotCreateInstanceErr)
    }

    public func attachMetadata(to: CVPixelBuffer, sceneChange: Bool = false) throws {
        throw statusError(kVTInvalidSessionErr)
    }
}
