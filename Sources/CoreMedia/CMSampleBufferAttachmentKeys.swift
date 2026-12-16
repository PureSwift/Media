import Foundation

// What's attached to a sample buffer as a whole, and what it posts.

extension CMSampleBuffer {

    /// What's attached to a sample buffer, not to one of its samples.
    public struct AttachmentKey: RawRepresentable, Hashable, @unchecked Sendable {

        public var rawValue: CFString

        public init(rawValue: CFString) {
            self.rawValue = rawValue
        }

        public static let resetDecoderBeforeDecoding = AttachmentKey(rawValue: kCMSampleBufferAttachmentKey_ResetDecoderBeforeDecoding)
        public static let drainAfterDecoding = AttachmentKey(rawValue: kCMSampleBufferAttachmentKey_DrainAfterDecoding)
        public static let postNotificationWhenConsumed = AttachmentKey(rawValue: kCMSampleBufferAttachmentKey_PostNotificationWhenConsumed)
        public static let resumeOutput = AttachmentKey(rawValue: kCMSampleBufferAttachmentKey_ResumeOutput)
        public static let transitionID = AttachmentKey(rawValue: kCMSampleBufferAttachmentKey_TransitionID)
        public static let trimDurationAtStart = AttachmentKey(rawValue: kCMSampleBufferAttachmentKey_TrimDurationAtStart)
        public static let trimDurationAtEnd = AttachmentKey(rawValue: kCMSampleBufferAttachmentKey_TrimDurationAtEnd)
        public static let speedMultiplier = AttachmentKey(rawValue: kCMSampleBufferAttachmentKey_SpeedMultiplier)
        public static let reverse = AttachmentKey(rawValue: kCMSampleBufferAttachmentKey_Reverse)
        public static let fillDiscontinuitiesWithSilence = AttachmentKey(rawValue: kCMSampleBufferAttachmentKey_FillDiscontinuitiesWithSilence)
        public static let emptyMedia = AttachmentKey(rawValue: kCMSampleBufferAttachmentKey_EmptyMedia)
        public static let permanentEmptyMedia = AttachmentKey(rawValue: kCMSampleBufferAttachmentKey_PermanentEmptyMedia)
        public static let displayEmptyMediaImmediately = AttachmentKey(rawValue: kCMSampleBufferAttachmentKey_DisplayEmptyMediaImmediately)
        public static let endsPreviousSampleDuration = AttachmentKey(rawValue: kCMSampleBufferAttachmentKey_EndsPreviousSampleDuration)
        public static let sampleReferenceURL = AttachmentKey(rawValue: kCMSampleBufferAttachmentKey_SampleReferenceURL)
        public static let sampleReferenceByteOffset = AttachmentKey(rawValue: kCMSampleBufferAttachmentKey_SampleReferenceByteOffset)
        public static let gradualDecoderRefresh = AttachmentKey(rawValue: kCMSampleBufferAttachmentKey_GradualDecoderRefresh)
        public static let droppedFrameReason = AttachmentKey(rawValue: kCMSampleBufferAttachmentKey_DroppedFrameReason)
        public static let droppedFrameReasonInfo = AttachmentKey(rawValue: kCMSampleBufferAttachmentKey_DroppedFrameReasonInfo)
        public static let stillImageLensStabilizationInfo = AttachmentKey(rawValue: kCMSampleBufferAttachmentKey_StillImageLensStabilizationInfo)
        public static let cameraIntrinsicMatrix = AttachmentKey(rawValue: kCMSampleBufferAttachmentKey_CameraIntrinsicMatrix)
        public static let forceKeyFrame = AttachmentKey(rawValue: kCMSampleBufferAttachmentKey_ForceKeyFrame)
    }

    /// Posted once a buffer's data is ready.
    public static let dataBecameReady = NSNotification.Name(kCMSampleBufferNotification_DataBecameReady as String)

    /// Posted once a buffer's data can't be had, with the status.
    public static let dataFailed = NSNotification.Name(kCMSampleBufferNotification_DataFailed as String)

    /// What's in a notification.
    public struct NotificationKey: RawRepresentable, Hashable, @unchecked Sendable {

        public var rawValue: CFString

        public init(rawValue: CFString) {
            self.rawValue = rawValue
        }

        public static let status = NotificationKey(rawValue: kCMSampleBufferNotificationParameter_OSStatus)
    }
}

extension CMAttachmentBearerAttachments {

    public subscript(key: CMSampleBuffer.AttachmentKey) -> Value? {
        get { self[key.rawValue as String] }
        set { self[key.rawValue as String] = newValue }
    }
}
