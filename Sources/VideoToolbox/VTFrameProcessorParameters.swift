import CoreMedia
import Foundation

/// What a frame processor is given for one picture: the picture, others it
/// needs, and where the result goes.
public protocol VTFrameProcessorParameters: NSObjectProtocol {

    var sourceFrame: VTFrameProcessorFrame { get }
}

extension VTFrameProcessorParameters {

    /// Where the result goes, if it's one picture.
    public var destinationFrame: VTFrameProcessorFrame? {
        guard let parameters = self as? DestinationParameters, !parameters.hasManyDestinations else { return nil }
        return parameters.destinations.first
    }

    /// Where the results go, if they can be several pictures.
    public var destinationFrames: [VTFrameProcessorFrame]? {
        guard let parameters = self as? DestinationParameters, parameters.hasManyDestinations else { return nil }
        return parameters.destinations
    }
}

/// Parameters whose results are pictures.
protocol DestinationParameters {

    var destinations: [VTFrameProcessorFrame] { get }

    var hasManyDestinations: Bool { get }
}
