import CoreVideo
import Foundation

// What can be attached to a sample buffer, and to each of its samples, as
// Swift's types.

// MARK: - To a buffer

/// The attachments a sample buffer has.
public enum CMSampleBufferAttachmentKeyDefinitions: CMAttachmentKeyDefinitions {

    public static let emptyMedia = KeyWithDefault<ShouldPropagate, Bool>("EmptyMedia", default: false)
    public static let permanentEmptyMedia = KeyWithDefault<ShouldPropagate, Bool>("PermanentEmptyMedia", default: false)
    public static let displayEmptyMediaImmediately = KeyWithDefault<ShouldPropagate, Bool>("DisplayEmptyMediaImmediately", default: false)
    public static let drainAfterDecoding = KeyWithDefault<ShouldPropagate, Bool>("DrainAfterDecoding", default: false)
    public static let droppedFrameReason = Key<ShouldPropagate, CMDroppedFrameReason>("DroppedFrameReason")
    public static let droppedFrameReasonInfo = Key<ShouldPropagate, CMDroppedFrameReason.Info>("DroppedFrameReasonInfo")
    public static let endsPreviousSampleDuration = KeyWithDefault<ShouldPropagate, Bool>("EndsPreviousSampleDuration", default: false)
    public static let fillDiscontinuitiesWithSilence = KeyWithDefault<ShouldPropagate, Bool>("FillDiscontinuitiesWithSilence", default: false)
    public static let cameraIntrinsicMatrix = Key<ShouldPropagate, CMCameraIntrinsicMatrix>("CameraIntrinsicMatrix")
    public static let forceKeyFrame = KeyWithDefault<ShouldPropagate, Bool>("ForceKeyFrame", default: false)
    public static let gradualDecoderRefresh = Key<ShouldPropagate, Int16>("GradualDecoderRefresh")
    public static let postNotificationWhenConsumed = Key<ShouldPropagate, CMCustomNotificationInfo>("PostNotificationWhenConsumed")
    public static let resetDecoderBeforeDecoding = KeyWithDefault<ShouldPropagate, Bool>("ResetDecoderBeforeDecoding", default: false)
    public static let resumeOutput = KeyWithDefault<ShouldPropagate, Bool>("ResumeOutput", default: false)
    public static let reverse = KeyWithDefault<ShouldPropagate, Bool>("Reverse", default: false)
    public static let speedMultiplier = KeyWithDefault<ShouldPropagate, Float>("SpeedMultiplier", default: 1)
    public static let stillImageLensStabilizationInfo = Key<ShouldPropagate, CMStillImageLensStabilization>("StillImageLensStabilizationInfo")
    public static let transitionID = Key<ShouldNotPropagate, Int>("TransitionID")
    public static let trimDurationAtEnd = KeyWithDefault<ShouldPropagate, CMTime>("TrimDurationAtEnd", default: .zero)
    public static let trimDurationAtStart = KeyWithDefault<ShouldPropagate, CMTime>("TrimDurationAtStart", default: .zero)
}

/// Why a camera's frame didn't come.
public enum CMDroppedFrameReason: String, Sendable, Hashable, CMAttachmentValueRepresentable {

    case frameWasLate = "FrameWasLate"
    case outOfBuffers = "OutOfBuffers"
    case discontinuity = "Discontinuity"

    /// What more is known of it.
    public enum Info: String, Sendable, Hashable, CMAttachmentValueRepresentable {
        case cameraModeSwitch = "CameraModeSwitch"
    }
}

/// Whether a still picture's lens was steadied.
public enum CMStillImageLensStabilization: String, Sendable, Hashable, CMAttachmentValueRepresentable {
    case active = "Active"
    case outOfRange = "OutOfRange"
    case unavailable = "Unavailable"
    case off = "Off"
}

/// What a notification says that's posted once a buffer is consumed.
public struct CMCustomNotificationInfo: Sendable, ExpressibleByDictionaryLiteral, CMAttachmentValueRepresentable {

    public typealias Key = String

    public typealias Value = any Sendable

    public var userInfo: [String: any Sendable]

    public init(userInfo: [String: any Sendable]) {
        self.userInfo = userInfo
    }

    public init(dictionaryLiteral elements: (String, any Sendable)...) {
        userInfo = Dictionary(elements) { $1 }
    }

    public static func makeFromRawAttachmentValue(_ repr: CVAttachmentRawValue) -> CMCustomNotificationInfo? {
        (repr.object as? NSDictionary).map { CMCustomNotificationInfo(userInfo: sendable($0)) }
    }

    public var rawAttachmentValueRepresentation: CVAttachmentRawValue { CVAttachmentRawValue(dictionary(userInfo)) }
}

/// A camera's intrinsic matrix: what takes its coordinates to its pixels'.
public struct CMCameraIntrinsicMatrix: Sendable, Equatable, CMAttachmentValueRepresentable {

    public var matrix: simd_float3x3

    public init(matrix: simd_float3x3) {
        self.matrix = matrix
    }

    public static func makeFromRawAttachmentValue(_ repr: CMAttachmentRawValue) -> CMCameraIntrinsicMatrix? {
        guard let data = repr.object as? NSData, data.length == MemoryLayout<simd_float3x3>.size else { return nil }
        return CMCameraIntrinsicMatrix(matrix: (data as Data).withUnsafeBytes { $0.loadUnaligned(as: simd_float3x3.self) })
    }

    /// The matrix's 48 bytes, as it is in memory.
    public var rawAttachmentValueRepresentation: CMAttachmentRawValue {
        var columns = [matrix.columns.0, matrix.columns.1, matrix.columns.2].map { SIMD4<Float>($0, 0) }
        return CVAttachmentRawValue(NSData(bytes: &columns, length: 48))
    }
}

// MARK: - Dictionaries

/// A dictionary's values, which are a property list's, as ones that can go
/// anywhere.
func sendable(_ dictionary: NSDictionary) -> [String: any Sendable] {
    var values: [String: any Sendable] = [:]
    for (key, value) in dictionary {
        guard let key = swift(key) as? String else { continue }
        values[key] = sendable(value: value)
    }
    return values
}

private func sendable(value: Any) -> (any Sendable)? {
    switch CVAttachmentRawValue(any: value)?.object {
    case let string as NSString: string as String
    case let data as NSData: data as Data
    case let number as NSNumber: number
    case let date as NSDate: date as Date
    case let array as NSArray: array.compactMap { sendable(value: $0) }
    case let dictionary as NSDictionary: sendable(dictionary)
    default: nil
    }
}

/// A dictionary of Foundation's objects.
func dictionary(_ values: [String: any Sendable]) -> NSMutableDictionary {
    let dictionary = NSMutableDictionary()
    for (key, value) in values { dictionary.setObject(CVAttachmentRawValue(any: value).map { $0.object as Any } ?? value, forKey: key as NSString) }
    return dictionary
}

// MARK: - To a sample

extension CMSampleBuffer {

    /// What's attached to one sample.
    public struct SampleAttachments: Sendable, Equatable {

        public private(set) var dictionaryRepresentation: [String: any Sendable]

        public init(_ dictionaryRepresentation: [String: any Sendable] = [:]) {
            self.dictionaryRepresentation = dictionaryRepresentation
        }

        public subscript(rawAttachment key: String) -> (any Sendable)? {
            get { dictionaryRepresentation[key] }
            set { dictionaryRepresentation[key] = newValue }
        }

        private func value<Value: CVAttachmentValueRepresentable>(_ key: CFString) -> Value? {
            CVAttachmentRawValue(any: dictionaryRepresentation[key as String]).flatMap(Value.makeFromRawAttachmentValue)
        }

        /// A flag that's only there when it's true.
        private subscript(flag key: CFString) -> Bool {
            get { value(key) ?? false }
            set { dictionaryRepresentation[key as String] = newValue ? true : nil }
        }

        private subscript<Value: CVAttachmentValueRepresentable & Sendable>(key: CFString) -> Value? {
            get { value(key) }
            set { dictionaryRepresentation[key as String] = newValue }
        }

        /// Whether decoding can't start at it.
        public var isNotSync: Bool {
            get { self[flag: kCMSampleAttachmentKey_NotSync] }
            set { self[flag: kCMSampleAttachmentKey_NotSync] = newValue }
        }

        public var isPartialSync: Bool {
            get { self[flag: kCMSampleAttachmentKey_PartialSync] }
            set { self[flag: kCMSampleAttachmentKey_PartialSync] = newValue }
        }

        public var hasRedundantCoding: Bool? {
            get { self[kCMSampleAttachmentKey_HasRedundantCoding] }
            set { self[kCMSampleAttachmentKey_HasRedundantCoding] = newValue }
        }

        public var isDependedOnByOthers: Bool? {
            get { self[kCMSampleAttachmentKey_IsDependedOnByOthers] }
            set { self[kCMSampleAttachmentKey_IsDependedOnByOthers] = newValue }
        }

        public var dependsOnOthers: Bool? {
            get { self[kCMSampleAttachmentKey_DependsOnOthers] }
            set { self[kCMSampleAttachmentKey_DependsOnOthers] = newValue }
        }

        public var earlierDisplayTimesAllowed: Bool? {
            get { self[kCMSampleAttachmentKey_EarlierDisplayTimesAllowed] }
            set { self[kCMSampleAttachmentKey_EarlierDisplayTimesAllowed] = newValue }
        }

        public var displayImmediately: Bool {
            get { self[flag: kCMSampleAttachmentKey_DisplayImmediately] }
            set { self[flag: kCMSampleAttachmentKey_DisplayImmediately] = newValue }
        }

        public var doNotDisplay: Bool {
            get { self[flag: kCMSampleAttachmentKey_DoNotDisplay] }
            set { self[flag: kCMSampleAttachmentKey_DoNotDisplay] = newValue }
        }

        public var hevcTemporalInfo: HEVCTemporalInfo? {
            get {
                CVAttachmentRawValue(any: dictionaryRepresentation[kCMSampleAttachmentKey_HEVCTemporalLevelInfo as String])
                    .flatMap(HEVCTemporalInfo.init)
            }
            set { dictionaryRepresentation[kCMSampleAttachmentKey_HEVCTemporalLevelInfo as String] = newValue?.dictionary }
        }

        public var hevcTemporalSubLayerAccess: Bool {
            get { self[flag: kCMSampleAttachmentKey_HEVCTemporalSubLayerAccess] }
            set { self[flag: kCMSampleAttachmentKey_HEVCTemporalSubLayerAccess] = newValue }
        }

        public var hevcStepwiseTemporalSubLayerAccess: Bool {
            get { self[flag: kCMSampleAttachmentKey_HEVCStepwiseTemporalSubLayerAccess] }
            set { self[flag: kCMSampleAttachmentKey_HEVCStepwiseTemporalSubLayerAccess] = newValue }
        }

        public var hevcSyncSampleNALUnitType: Int? {
            get { self[kCMSampleAttachmentKey_HEVCSyncSampleNALUnitType] }
            set { self[kCMSampleAttachmentKey_HEVCSyncSampleNALUnitType] = newValue }
        }

        public var audioIndependentSampleDecoderRefreshCount: Int? {
            get { self[kCMSampleAttachmentKey_AudioIndependentSampleDecoderRefreshCount] }
            set { self[kCMSampleAttachmentKey_AudioIndependentSampleDecoderRefreshCount] = newValue }
        }

        public var cryptorSubsampleAuxiliaryData: Data? {
            get { self[kCMSampleAttachmentKey_CryptorSubsampleAuxiliaryData] }
            set { self[kCMSampleAttachmentKey_CryptorSubsampleAuxiliaryData] = newValue }
        }

        public var hdr10PlusPerFrameData: Data? {
            get { self[kCMSampleAttachmentKey_HDR10PlusPerFrameData] }
            set { self[kCMSampleAttachmentKey_HDR10PlusPerFrameData] = newValue }
        }

        public var postDecodeProcessingMetadata: [String: any Sendable]? {
            get {
                (CVAttachmentRawValue(any: dictionaryRepresentation[kCMSampleAttachmentKey_PostDecodeProcessingMetadata as String])?.object
                    as? NSDictionary).map(sendable)
            }
            set { dictionaryRepresentation[kCMSampleAttachmentKey_PostDecodeProcessingMetadata as String] = newValue }
        }

        public static func == (a: SampleAttachments, b: SampleAttachments) -> Bool {
            dictionary(a.dictionaryRepresentation).isEqual(dictionary(b.dictionaryRepresentation))
        }
    }

    /// The layer, profile and level that an HEVC sample is of.
    public struct HEVCTemporalInfo: Equatable, Sendable {

        public var temporalLayerID: Int
        public var profileSpace: Int
        public var tierFlag: Int
        public var profileIndex: Int
        public var profileCompatibilityFlags: Data?
        public var constraintIndicatorFlags: Data?
        public var levelIndex: Int

        public init(
            temporalLayerID: Int, profileSpace: Int, tierFlag: Int, profileIndex: Int, profileCompatibilityFlags: Data?,
            constraintIndicatorFlags: Data?, levelIndex: Int
        ) {
            self.temporalLayerID = temporalLayerID
            self.profileSpace = profileSpace
            self.tierFlag = tierFlag
            self.profileIndex = profileIndex
            self.profileCompatibilityFlags = profileCompatibilityFlags
            self.constraintIndicatorFlags = constraintIndicatorFlags
            self.levelIndex = levelIndex
        }

        init?(_ raw: CVAttachmentRawValue) {
            func int(_ key: CFString) -> Int? { raw[key as String, as: Int.self] }
            guard let layer = int(kCMHEVCTemporalLevelInfoKey_TemporalLevel), let space = int(kCMHEVCTemporalLevelInfoKey_ProfileSpace),
                let tier = int(kCMHEVCTemporalLevelInfoKey_TierFlag), let profile = int(kCMHEVCTemporalLevelInfoKey_ProfileIndex),
                let level = int(kCMHEVCTemporalLevelInfoKey_LevelIndex)
            else { return nil }
            self.init(
                temporalLayerID: layer, profileSpace: space, tierFlag: tier, profileIndex: profile,
                profileCompatibilityFlags: raw[kCMHEVCTemporalLevelInfoKey_ProfileCompatibilityFlags as String, as: Data.self],
                constraintIndicatorFlags: raw[kCMHEVCTemporalLevelInfoKey_ConstraintIndicatorFlags as String, as: Data.self], levelIndex: level)
        }

        var dictionary: [String: any Sendable] {
            var values: [String: any Sendable] = [
                kCMHEVCTemporalLevelInfoKey_TemporalLevel as String: temporalLayerID,
                kCMHEVCTemporalLevelInfoKey_ProfileSpace as String: profileSpace,
                kCMHEVCTemporalLevelInfoKey_TierFlag as String: tierFlag,
                kCMHEVCTemporalLevelInfoKey_ProfileIndex as String: profileIndex,
                kCMHEVCTemporalLevelInfoKey_LevelIndex as String: levelIndex,
            ]
            values[kCMHEVCTemporalLevelInfoKey_ProfileCompatibilityFlags as String] = profileCompatibilityFlags
            values[kCMHEVCTemporalLevelInfoKey_ConstraintIndicatorFlags as String] = constraintIndicatorFlags
            return values
        }
    }
}
