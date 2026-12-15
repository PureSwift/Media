import CoreMedia
import Foundation

/// Processes a track's RAW pictures with a media extension. There are none
/// here, so there's never one: making it throws what Apple's does without
/// an extension for the format, `kVTCouldNotCreateInstanceErr`.
open class VTRAWProcessingSession: NSObject, _VTRAWProcessingSessionInitTrampoline, @unchecked Sendable {

    public typealias T = VTRAWProcessingSession

    public required init(referencing object: VTRAWProcessingSession) {}

    /// Something a processor lets be changed.
    public enum Parameter: Equatable, Sendable {

        case bool(BooleanParameter)
        case int(IntegerParameter)
        case float(FloatParameter)
        case list(ListParameter)
        case subgroup(details: Details, elements: [Parameter])

        public struct Details: Equatable, Sendable {
            public internal(set) var name: String
            public internal(set) var description: String
            public internal(set) var isEnabled: Bool
        }

        public struct Values<Value>: Equatable, Sendable where Value: Equatable, Value: Sendable {
            public internal(set) var initial: Value
            public internal(set) var current: Value
            public internal(set) var neutral: Value?
            public internal(set) var camera: Value?
            public internal(set) var minimum: Value?
            public internal(set) var maximum: Value?
        }

        public struct BooleanParameter: Equatable, Sendable {
            public internal(set) var details: Details
            public internal(set) var values: Values<Bool>
            public internal(set) var key: String
        }

        public struct IntegerParameter: Equatable, Sendable {
            public internal(set) var details: Details
            public internal(set) var values: Values<Int>
            public internal(set) var key: String
        }

        public struct FloatParameter: Equatable, Sendable {
            public internal(set) var details: Details
            public internal(set) var values: Values<Float>
            public internal(set) var key: String
        }

        public struct ListParameter: Equatable, Sendable {

            public struct Element: Equatable, Sendable {
                public internal(set) var id: Int
                public internal(set) var details: Details
            }

            public internal(set) var details: Details
            public internal(set) var values: Values<Int>
            public internal(set) var elements: [Element]
            public internal(set) var key: String
        }
    }

    public var processingParameters: [Parameter] {
        get throws { throw statusError(kVTInvalidSessionErr) }
    }

    /// The parameters, each time they change.
    public func parameters() -> any AsyncSequence<[Parameter], Never> {
        AsyncStream { $0.finish() }
    }

    public func updateParameter(values: [String: Any]) throws {
        throw statusError(kVTInvalidSessionErr)
    }

    public func process(frame: CVPixelBuffer) async throws -> CVPixelBuffer {
        throw statusError(kVTInvalidSessionErr)
    }
}

public protocol _VTRAWProcessingSessionInitTrampoline: _VTInitTrampoline where T == VTRAWProcessingSession {}

extension _VTRAWProcessingSessionInitTrampoline {

    public init(formatDescription: CMFormatDescription, outputPixelBufferAttributes: [String: any Sendable]) throws {
        throw statusError(kVTCouldNotCreateInstanceErr)
    }
}
