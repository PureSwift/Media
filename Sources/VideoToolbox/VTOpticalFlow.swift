import CoreMedia
import Foundation

/// Finds where each pixel of a picture is in the next.
open class VTOpticalFlowConfiguration: NSObject, VTFrameProcessorConfiguration, @unchecked Sendable {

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

    public let qualityPrioritization: QualityPrioritization

    public let revision: Revision

    /// Nil, as it isn't supported.
    public init?(frameWidth: Int, frameHeight: Int, qualityPrioritization: QualityPrioritization, revision: Revision) {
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

/// A picture and the next, and where the flow between them goes.
open class VTOpticalFlowParameters: NSObject, VTFrameProcessorParameters {

    /// Whether pictures come in order, which is quicker.
    public enum SubmissionMode: Int, Sendable {
        case random = 1
        case sequential = 2
    }

    public let sourceFrame: VTFrameProcessorFrame

    public let nextFrame: VTFrameProcessorFrame

    public let submissionMode: SubmissionMode

    public let destinationOpticalFlow: VTFrameProcessorOpticalFlow

    public init?(
        sourceFrame: VTFrameProcessorFrame,
        nextFrame: VTFrameProcessorFrame,
        submissionMode: SubmissionMode,
        destinationOpticalFlow: VTFrameProcessorOpticalFlow
    ) {
        self.sourceFrame = sourceFrame
        self.nextFrame = nextFrame
        self.submissionMode = submissionMode
        self.destinationOpticalFlow = destinationOpticalFlow
    }
}
