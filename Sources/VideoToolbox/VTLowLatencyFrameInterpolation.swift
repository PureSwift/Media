import CoreMedia
import Foundation

/// Makes pictures between a picture and the one before, quickly enough for
/// a call or a game.
open class VTLowLatencyFrameInterpolationConfiguration: NSObject, VTFrameProcessorConfiguration, @unchecked Sendable {

    public let frameWidth: Int

    public let frameHeight: Int

    public let numberOfInterpolatedFrames: Int

    public let spatialScaleFactor: Int

    /// Nil, as it isn't supported.
    public init?(frameWidth: Int, frameHeight: Int, numberOfInterpolatedFrames: Int) {
        return nil
    }

    /// As above, with pictures made larger too.
    public init?(frameWidth: Int, frameHeight: Int, spatialScaleFactor: Int) {
        return nil
    }

    open class var isSupported: Bool { false }

    open var sourcePixelBufferAttributes: [String: any Sendable] { frameAttributes(width: frameWidth, height: frameHeight) }

    open var destinationPixelBufferAttributes: [String: any Sendable] { frameAttributes(width: frameWidth, height: frameHeight) }

    public var supportedPixelFormats: [OSType] { [] }

    /// The longest a side can be; nil for a scale it can't do, and it can
    /// do none.
    open class func maximumDimension(forSpatialScaleFactor spatialScaleFactor: Int) -> Int? { nil }

    open class func maximumPixelCount(forSpatialScaleFactor spatialScaleFactor: Int) -> Int? { nil }
}

/// A picture and the one before, how far between them to make others, from
/// 0 to 1, and where they go.
open class VTLowLatencyFrameInterpolationParameters: NSObject, VTFrameProcessorParameters, DestinationParameters {

    public let sourceFrame: VTFrameProcessorFrame

    public let previousFrame: VTFrameProcessorFrame

    public let interpolationPhase: [Float]

    let destinations: [VTFrameProcessorFrame]

    let hasManyDestinations = true

    public init?(
        sourceFrame: VTFrameProcessorFrame,
        previousFrame: VTFrameProcessorFrame,
        interpolationPhase: [Float],
        destinationFrames: [VTFrameProcessorFrame]
    ) {
        self.sourceFrame = sourceFrame
        self.previousFrame = previousFrame
        self.interpolationPhase = interpolationPhase
        destinations = destinationFrames
    }
}
