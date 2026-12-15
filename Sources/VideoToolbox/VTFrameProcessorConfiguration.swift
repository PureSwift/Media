import CoreMedia
import Foundation

/// What a frame processor is to do, and to pictures of what size.
///
/// Apple's processors run on the Neural Engine and GPUs of Apple silicon.
/// There are none here: each configuration's `isSupported` is false, as on
/// a Mac that can't run it, and one that can be nil is.
public protocol VTFrameProcessorConfiguration: NSObjectProtocol, Sendable {

    static var isSupported: Bool { get }

    var sourcePixelBufferAttributes: [String: any Sendable] { get }

    var destinationPixelBufferAttributes: [String: any Sendable] { get }
}

extension VTFrameProcessorConfiguration {

    /// How many pictures after a picture it looks at; nil if it doesn't say.
    public var nextFrameCount: Int? { nil }

    /// How many pictures before a picture it looks at; nil if it doesn't say.
    public var previousFrameCount: Int? { nil }

    public static var maximumDimensions: CMVideoDimensions? { nil }

    public static var minimumDimensions: CMVideoDimensions? { nil }
}

/// The attributes of pictures of a size, in the format the processors take.
func frameAttributes(width: Int, height: Int) -> [String: any Sendable] {
    [
        kCVPixelBufferWidthKey as String: width,
        kCVPixelBufferHeightKey as String: height,
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
    ]
}
