import CoreMedia
import Foundation

/// Takes noise out of a picture, by those beside it.
open class VTTemporalNoiseFilterConfiguration: NSObject, VTFrameProcessorConfiguration, @unchecked Sendable {

    public let frameWidth: Int

    public let frameHeight: Int

    let sourcePixelFormat: OSType

    /// Nil, as it isn't supported.
    public init?(frameWidth: Int, frameHeight: Int, sourcePixelFormat: OSType) {
        return nil
    }

    open class var isSupported: Bool { false }

    open var sourcePixelBufferAttributes: [String: any Sendable] { frameAttributes(width: frameWidth, height: frameHeight) }

    open var destinationPixelBufferAttributes: [String: any Sendable] { frameAttributes(width: frameWidth, height: frameHeight) }

    public var supportedPixelFormats: [OSType] { [] }

    open class var supportedSourcePixelFormats: [OSType] { [] }
}

/// A picture and those beside it, how much to filter it, from 0 to 1, and
/// where it goes.
open class VTTemporalNoiseFilterParameters: NSObject, VTFrameProcessorParameters, DestinationParameters {

    public let sourceFrame: VTFrameProcessorFrame

    public let nextFrames: [VTFrameProcessorFrame]

    public let previousFrames: [VTFrameProcessorFrame]

    open var filterStrength: Float

    open var hasDiscontinuity: Bool

    let destinations: [VTFrameProcessorFrame]

    let hasManyDestinations = false

    public init?(
        sourceFrame: VTFrameProcessorFrame,
        nextFrames: [VTFrameProcessorFrame],
        previousFrames: [VTFrameProcessorFrame],
        destinationFrame: VTFrameProcessorFrame,
        filterStrength: Float,
        hasDiscontinuity: Bool
    ) {
        self.sourceFrame = sourceFrame
        self.nextFrames = nextFrames
        self.previousFrames = previousFrames
        self.filterStrength = filterStrength
        self.hasDiscontinuity = hasDiscontinuity
        destinations = [destinationFrame]
    }
}
