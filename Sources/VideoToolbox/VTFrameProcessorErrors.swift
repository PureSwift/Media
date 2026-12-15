import Foundation

/// Why a frame processor couldn't do what it was asked.
public struct VTFrameProcessorError: CustomNSError, Hashable, LocalizedError, @unchecked Sendable {

    public enum Code: Int, Sendable {
        case unknownError = -19730
        case unsupportedResolution = -19731
        case sessionNotStarted = -19732
        case sessionAlreadyActive = -19733
        case fatalError = -19734
        case sessionLevelError = -19735
        case initializationFailed = -19736
        case unsupportedInput = -19737
        case memoryAllocationFailure = -19738
        case revisionNotSupported = -19739
        case processingError = -19740
        case invalidParameterError = -19741
        case invalidFrameTiming = -19742
        case assetDownloadFailed = -19743
    }

    public let code: Code

    public let userInfo: [String: Any]

    public init(_ code: Code, userInfo: [String: Any] = [:]) {
        self.code = code
        self.userInfo = userInfo
    }

    public static var errorDomain: String { VTFrameProcessorErrorDomain }

    public var errorCode: Int { code.rawValue }

    public var errorUserInfo: [String: Any] { userInfo }

    public static func == (lhs: VTFrameProcessorError, rhs: VTFrameProcessorError) -> Bool {
        lhs.code == rhs.code && (lhs.userInfo as NSDictionary).isEqual(rhs.userInfo as NSDictionary)
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(code)
    }

    public static var unknownError: Code { .unknownError }
    public static var unsupportedResolution: Code { .unsupportedResolution }
    public static var sessionNotStarted: Code { .sessionNotStarted }
    public static var sessionAlreadyActive: Code { .sessionAlreadyActive }
    public static var fatalError: Code { .fatalError }
    public static var sessionLevelError: Code { .sessionLevelError }
    public static var initializationFailed: Code { .initializationFailed }
    public static var unsupportedInput: Code { .unsupportedInput }
    public static var memoryAllocationFailure: Code { .memoryAllocationFailure }
    public static var revisionNotSupported: Code { .revisionNotSupported }
    public static var processingError: Code { .processingError }
    public static var invalidParameterError: Code { .invalidParameterError }
    public static var invalidFrameTiming: Code { .invalidFrameTiming }
    public static var assetDownloadFailed: Code { .assetDownloadFailed }
}
