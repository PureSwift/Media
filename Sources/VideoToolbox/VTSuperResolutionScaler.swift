import CoreMedia
import Foundation

/// Makes a picture larger, with detail it makes up.
open class VTSuperResolutionScalerConfiguration: NSObject, VTFrameProcessorConfiguration, @unchecked Sendable {

    /// How good to be.
    public enum QualityPrioritization: Int, Sendable {
        case normal = 1
    }

    /// A version of the processor.
    public enum Revision: Int, Sendable {
        case revision1 = 1
    }

    /// Whether the pictures are of a movie, or each alone.
    public enum InputType: Int, Sendable {
        case video = 1
        case image = 2
    }

    /// Whether the model it needs is there.
    public enum ModelStatus: Int, Sendable {
        case downloadRequired = 0
        case downloading = 1
        case ready = 2
    }

    public let frameWidth: Int

    public let frameHeight: Int

    public let scaleFactor: Int

    public let inputType: InputType

    public let usesPrecomputedFlow: Bool

    public let qualityPrioritization: QualityPrioritization

    public let revision: Revision

    /// Nil, as it isn't supported.
    public init?(frameWidth: Int, frameHeight: Int, scaleFactor: Int, inputType: InputType, usePrecomputedFlow: Bool, qualityPrioritization: QualityPrioritization, revision: Revision) {
        return nil
    }

    open var configurationModelStatus: ModelStatus { .downloadRequired }

    open var configurationModelPercentageAvailable: Float { 0 }

    /// Gives `assetDownloadFailed`: there's no model to download here.
    open func downloadConfigurationModel(completionHandler: @escaping @Sendable ((any Error)?) -> Void) {
        completionHandler(VTFrameProcessorError(.assetDownloadFailed))
    }

    open func downloadConfigurationModel() async throws {
        throw VTFrameProcessorError(.assetDownloadFailed)
    }

    open class var supportedRevisions: IndexSet { IndexSet() }

    open class var defaultRevision: Revision { .revision1 }

    open class var isSupported: Bool { false }

    open var sourcePixelBufferAttributes: [String: any Sendable] { frameAttributes(width: frameWidth, height: frameHeight) }

    open var destinationPixelBufferAttributes: [String: any Sendable] {
        frameAttributes(width: frameWidth * scaleFactor, height: frameHeight * scaleFactor)
    }

    public var supportedPixelFormats: [OSType] { [] }

    open class var supportedScaleFactors: [Int] { [] }
}

/// A picture, the one before and what was made of it, and where this one
/// goes.
open class VTSuperResolutionScalerParameters: NSObject, VTFrameProcessorParameters, DestinationParameters {

    /// Whether pictures come in order, which is quicker.
    public enum SubmissionMode: Int, Sendable {
        case random = 1
        case sequential = 2
    }

    public let sourceFrame: VTFrameProcessorFrame

    public let previousFrame: VTFrameProcessorFrame?

    public let previousOutputFrame: VTFrameProcessorFrame?

    public let opticalFlow: VTFrameProcessorOpticalFlow?

    public let submissionMode: SubmissionMode

    let destinations: [VTFrameProcessorFrame]

    let hasManyDestinations = false

    public init?(
        sourceFrame: VTFrameProcessorFrame,
        previousFrame: VTFrameProcessorFrame?,
        previousOutputFrame: VTFrameProcessorFrame?,
        opticalFlow: VTFrameProcessorOpticalFlow?,
        submissionMode: SubmissionMode,
        destinationFrame: VTFrameProcessorFrame
    ) {
        self.sourceFrame = sourceFrame
        self.previousFrame = previousFrame
        self.previousOutputFrame = previousOutputFrame
        self.opticalFlow = opticalFlow
        self.submissionMode = submissionMode
        destinations = [destinationFrame]
    }
}
