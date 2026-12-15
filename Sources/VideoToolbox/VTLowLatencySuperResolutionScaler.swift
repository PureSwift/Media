import CoreMedia
import Foundation

/// Makes a picture larger, quickly enough for a call or a game. Unlike the
/// others it can always be made, as Apple's can.
open class VTLowLatencySuperResolutionScalerConfiguration: NSObject, VTFrameProcessorConfiguration, @unchecked Sendable {

    public let frameWidth: Int

    public let frameHeight: Int

    public let scaleFactor: Float

    public init(frameWidth: Int, frameHeight: Int, scaleFactor: Float) {
        self.frameWidth = frameWidth
        self.frameHeight = frameHeight
        self.scaleFactor = scaleFactor
    }

    open class var isSupported: Bool { false }

    open var sourcePixelBufferAttributes: [String: any Sendable] { frameAttributes(width: frameWidth, height: frameHeight) }

    open var destinationPixelBufferAttributes: [String: any Sendable] {
        frameAttributes(width: Int(Float(frameWidth) * scaleFactor), height: Int(Float(frameHeight) * scaleFactor))
    }

    public var supportedPixelFormats: [OSType] { [] }

    /// The scales it can do for a size: none.
    open class func supportedScaleFactors(frameWidth: Int, frameHeight: Int) -> [Float] { [] }

    open class var supportedScaleFactors: [Float] { [] }

    /// The longest a side can be; nil for a scale it can't do, and it can
    /// do none.
    open class func maximumDimension(forSpatialScaleFactor spatialScaleFactor: Float) -> Int? { nil }

    open class func maximumPixelCount(forSpatialScaleFactor spatialScaleFactor: Float) -> Int? { nil }
}

/// A picture, and where the larger one goes.
open class VTLowLatencySuperResolutionScalerParameters: NSObject, VTFrameProcessorParameters, DestinationParameters {

    public let sourceFrame: VTFrameProcessorFrame

    let destinations: [VTFrameProcessorFrame]

    let hasManyDestinations = false

    public init(
        sourceFrame: VTFrameProcessorFrame,
        destinationFrame: VTFrameProcessorFrame
    ) {
        self.sourceFrame = sourceFrame
        destinations = [destinationFrame]
    }
}
