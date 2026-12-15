import CoreMedia
import Foundation

/// Makes pictures from others, as its session's configuration says.
/// Nothing here can, so no session starts: `startSession` throws
/// `initializationFailed`, and `process` gives `sessionNotStarted`.
open class VTFrameProcessor: NSObject, @unchecked Sendable {

    public override init() {}

    open func startSession(configuration: any VTFrameProcessorConfiguration) throws {
        throw VTFrameProcessorError(.initializationFailed)
    }

    open func process(
        parameters: any VTFrameProcessorParameters,
        completionHandler: @escaping @Sendable (any VTFrameProcessorParameters, (any Error)?) -> Void
    ) {
        completionHandler(parameters, VTFrameProcessorError(.sessionNotStarted))
    }

    open func process(parameters: any VTFrameProcessorParameters) async throws -> any VTFrameProcessorParameters {
        throw VTFrameProcessorError(.sessionNotStarted)
    }

    /// Adds the work to a GPU's: none, as no session is started.
    open func process(with commandBuffer: any MTLCommandBuffer, parameters: any VTFrameProcessorParameters) {}

    /// The pictures made, each as it's ready.
    public func process(parameters: any VTFrameProcessorParameters) -> some AsyncSequence<VTFrameProcessorFrame.ReadOnlyFrame, any Error> {
        AsyncThrowingStream<VTFrameProcessorFrame.ReadOnlyFrame, any Error> { $0.finish(throwing: VTFrameProcessorError(.sessionNotStarted)) }
    }

    open func endSession() {}
}
