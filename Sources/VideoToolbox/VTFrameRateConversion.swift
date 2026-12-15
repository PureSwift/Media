import CoreMedia
import Foundation

/// Makes pictures between a picture and the next.
open class VTFrameRateConversionConfiguration: NSObject, VTFrameProcessorConfiguration, @unchecked Sendable {

    /// Whether to be quick, or good.
    public enum QualityPrioritization: Int, Sendable {
        case normal = 1
        case quality = 2
    }

    /// A version of the processor.
    public enum Revision: Int, Sendable {
        case revision1 = 1
    }

    public let frameWidth: Int

    public let frameHeight: Int

    public let usePrecomputedFlow: Bool

    public let qualityPrioritization: QualityPrioritization

    public let revision: Revision

    /// Nil, as it isn't supported.
    public init?(frameWidth: Int, frameHeight: Int, usePrecomputedFlow: Bool, qualityPrioritization: QualityPrioritization, revision: Revision) {
        return nil
    }

    open class var supportedRevisions: IndexSet { IndexSet() }

    open class var defaultRevision: Revision { .revision1 }

    open class var isSupported: Bool { false }

    @available(*, deprecated, renamed: "isSupported")
    open class var processorSupported: Bool { isSupported }

    open var sourcePixelBufferAttributes: [String: any Sendable] { frameAttributes(width: frameWidth, height: frameHeight) }

    open var destinationPixelBufferAttributes: [String: any Sendable] { frameAttributes(width: frameWidth, height: frameHeight) }

    public var frameSupportedPixelFormats: [NSNumber] { supportedPixelFormats.map { NSNumber(value: $0) } }

    public var supportedPixelFormats: [OSType] { [] }
}

/// A picture and the next, how far between them to make others, from 0 to
/// 1, and where they go.
open class VTFrameRateConversionParameters: NSObject, VTFrameProcessorParameters, DestinationParameters {

    /// Whether pictures come in order, which is quicker.
    public enum SubmissionMode: Int, Sendable {
        case random = 1
        case sequential = 2
        case sequentialReferencesUnchanged = 3
    }

    public let sourceFrame: VTFrameProcessorFrame

    public let nextFrame: VTFrameProcessorFrame?

    public let opticalFlow: VTFrameProcessorOpticalFlow?

    public let interpolationPhase: [Float]

    public let submissionMode: SubmissionMode

    let destinations: [VTFrameProcessorFrame]

    let hasManyDestinations = true

    public init?(
        sourceFrame: VTFrameProcessorFrame,
        nextFrame: VTFrameProcessorFrame,
        opticalFlow: VTFrameProcessorOpticalFlow?,
        interpolationPhase: [Float],
        submissionMode: SubmissionMode,
        destinationFrames: [VTFrameProcessorFrame]
    ) {
        self.sourceFrame = sourceFrame
        self.nextFrame = nextFrame
        self.opticalFlow = opticalFlow
        self.interpolationPhase = interpolationPhase
        self.submissionMode = submissionMode
        destinations = destinationFrames
    }
}
