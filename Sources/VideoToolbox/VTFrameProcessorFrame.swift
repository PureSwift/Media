import CoreMedia
import Foundation

/// A picture for a frame processor, and when it's shown.
open class VTFrameProcessorFrame: NSObject, @unchecked Sendable {

    open private(set) var buffer: CVPixelBuffer

    open private(set) var presentationTimeStamp: CMTime

    /// Nil for a buffer that isn't an IOSurface's.
    public init?(buffer: CVPixelBuffer, presentationTimeStamp: CMTime) {
        guard CVPixelBufferGetIOSurface(buffer) != nil else { return nil }
        self.buffer = buffer
        self.presentationTimeStamp = presentationTimeStamp
    }

    /// A picture that's been processed.
    public struct ReadOnlyFrame: Sendable {

        public var frame: CVReadOnlyPixelBuffer

        public var timeStamp: CMTime

        public init(frame: CVReadOnlyPixelBuffer, timeStamp: CMTime) {
            self.frame = frame
            self.timeStamp = timeStamp
        }
    }
}

/// Where each pixel of one picture is in the next, and of the next in it.
open class VTFrameProcessorOpticalFlow: NSObject, @unchecked Sendable {

    open private(set) var forwardFlow: CVPixelBuffer

    open private(set) var backwardFlow: CVPixelBuffer

    /// Nil for a buffer that isn't an IOSurface's.
    public init?(forwardFlow: CVPixelBuffer, backwardFlow: CVPixelBuffer) {
        guard CVPixelBufferGetIOSurface(forwardFlow) != nil, CVPixelBufferGetIOSurface(backwardFlow) != nil else { return nil }
        self.forwardFlow = forwardFlow
        self.backwardFlow = backwardFlow
    }
}
