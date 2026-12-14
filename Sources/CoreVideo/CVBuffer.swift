// On Linux, `import CoreVideo` resolves to this module, so sources written
// against Apple's compile unchanged: its pixel buffers are PixelBuffers'.
// This target exists only on Linux; see the manifest.

import MediaCore
import PixelBuffers

/// A result: `kCVReturnSuccess`, or what went wrong.
public typealias CVReturn = Int32

public typealias CVOptionFlags = UInt64

/// A picture's pixels, and attachments that say more of them: its color,
/// its pixel aspect ratio.
///
/// As on Apple's platforms, an image buffer and a pixel buffer are the same
/// thing, and a buffer is one of them: `CVImageBuffer` and `CVPixelBuffer`
/// are other names for it. Its pixels are a PixelBuffers `PixelBuffer`,
/// read and written between `CVPixelBufferLockBaseAddress` and
/// `CVPixelBufferUnlockBaseAddress`.
public final class CVBuffer: @unchecked Sendable {

    /// The pixels.
    package let pixelBuffer: PixelBuffer

    /// The code the buffer was made with, which says its range as well as
    /// its layout.
    package let pixelFormatType: OSType

    /// The pool the buffer is from, kept while the buffer is.
    let pool: CVPixelBufferPool?

    /// The bytes given with the pixels, for `CVPixelBufferGetDataSize`; nil
    /// for the buffer's own.
    let givenDataSize: Int?

    private let lock = NSLock()

    /// How many locks of the base address are held.
    private var locks = 0

    private var attachments: [String: (value: CFTypeRef, mode: CVAttachmentMode)] = [:]

    package init(pixelBuffer: PixelBuffer, pixelFormatType: OSType, pool: CVPixelBufferPool? = nil, dataSize: Int? = nil) {
        self.pixelBuffer = pixelBuffer
        self.pixelFormatType = pixelFormatType
        self.pool = pool
        self.givenDataSize = dataSize
    }

    // MARK: Locking

    func lockBaseAddress() -> CVReturn {
        guard pixelBuffer.isInMemory else { return kCVReturnError }
        lock.withLock { locks += 1 }
        return kCVReturnSuccess
    }

    func unlockBaseAddress() -> CVReturn {
        lock.withLock {
            guard locks > 0 else { return kCVReturnError }
            locks -= 1
            return kCVReturnSuccess
        }
    }

    var isLocked: Bool {
        lock.withLock { locks > 0 }
    }

    // MARK: Attachments

    func attachment(_ key: String) -> (value: CFTypeRef, mode: CVAttachmentMode)? {
        lock.withLock { attachments[key] }
    }

    func setAttachment(_ key: String, _ value: CFTypeRef, mode: CVAttachmentMode) {
        lock.withLock { attachments[key] = (value, mode) }
    }

    func removeAttachment(_ key: String) {
        lock.withLock { _ = attachments.removeValue(forKey: key) }
    }

    func removeAllAttachments() {
        lock.withLock { attachments.removeAll() }
    }

    /// The attachments of one mode, or of both, as a dictionary.
    package func attachments(_ mode: CVAttachmentMode? = nil) -> [String: CFTypeRef] {
        lock.withLock { attachments.filter { mode == nil || $0.value.mode == mode }.mapValues(\.value) }
    }
}

public typealias CVImageBuffer = CVBuffer

public typealias CVPixelBuffer = CVBuffer

// MARK: - Attachments

/// Whether an attachment goes with what is made from a buffer: a decoded
/// picture's color, say, but not where it was captured.
public enum CVAttachmentMode: UInt32, Sendable {
    case shouldNotPropagate = 0
    case shouldPropagate = 1
}

public func CVBufferSetAttachment(_ buffer: CVBuffer, _ key: CFString, _ value: CFTypeRef, _ attachmentMode: CVAttachmentMode) {
    buffer.setAttachment(key as String, value, mode: attachmentMode)
}

/// An attachment's value, and its mode in `attachmentMode`; nil if the
/// buffer hasn't one by `key`.
public func CVBufferCopyAttachment(_ buffer: CVBuffer, _ key: CFString, _ attachmentMode: UnsafeMutablePointer<CVAttachmentMode>?) -> CFTypeRef? {
    guard let attachment = buffer.attachment(key as String) else { return nil }
    attachmentMode?.pointee = attachment.mode
    return attachment.value
}

public func CVBufferHasAttachment(_ buffer: CVBuffer, _ key: CFString) -> Bool {
    buffer.attachment(key as String) != nil
}

public func CVBufferRemoveAttachment(_ buffer: CVBuffer, _ key: CFString) {
    buffer.removeAttachment(key as String)
}

public func CVBufferRemoveAllAttachments(_ buffer: CVBuffer) {
    buffer.removeAllAttachments()
}

/// The attachments of one mode: an empty dictionary when there are none.
public func CVBufferCopyAttachments(_ buffer: CVBuffer, _ attachmentMode: CVAttachmentMode) -> CFDictionary? {
    NSDictionary(dictionary: buffer.attachments(attachmentMode))
}

/// Sets each of a dictionary's entries as an attachment of one mode.
public func CVBufferSetAttachments(_ buffer: CVBuffer, _ theAttachments: CFDictionary, _ attachmentMode: CVAttachmentMode) {
    for case let (key as String, value) in theAttachments as? [AnyHashable: Any] ?? [:] {
        buffer.setAttachment(key, value as AnyObject, mode: attachmentMode)
    }
}

/// Copies the attachments that propagate from one buffer to another.
public func CVBufferPropagateAttachments(_ sourceBuffer: CVBuffer, _ destinationBuffer: CVBuffer) {
    for (key, value) in sourceBuffer.attachments(.shouldPropagate) {
        destinationBuffer.setAttachment(key, value, mode: .shouldPropagate)
    }
}

// MARK: - Image buffers

/// The picture's size in pixels.
public func CVImageBufferGetEncodedSize(_ imageBuffer: CVImageBuffer) -> CGSize {
    CGSize(width: imageBuffer.pixelBuffer.width, height: imageBuffer.pixelBuffer.height)
}

/// The size the picture shows at.
public func CVImageBufferGetDisplaySize(_ imageBuffer: CVImageBuffer) -> CGSize {
    CVImageBufferGetEncodedSize(imageBuffer)
}

/// The part of the picture that shows: all of it.
public func CVImageBufferGetCleanRect(_ imageBuffer: CVImageBuffer) -> CGRect {
    CGRect(origin: .zero, size: CVImageBufferGetEncodedSize(imageBuffer))
}

/// Whether the picture's first row is its bottom one: never.
public func CVImageBufferIsFlipped(_ imageBuffer: CVImageBuffer) -> Bool {
    false
}

// MARK: - Results

public let kCVReturnSuccess: CVReturn = 0
public let kCVReturnFirst: CVReturn = -6660
public let kCVReturnError: CVReturn = -6660
public let kCVReturnInvalidArgument: CVReturn = -6661
public let kCVReturnAllocationFailed: CVReturn = -6662
public let kCVReturnUnsupported: CVReturn = -6663
public let kCVReturnInvalidDisplay: CVReturn = -6670
public let kCVReturnDisplayLinkAlreadyRunning: CVReturn = -6671
public let kCVReturnDisplayLinkNotRunning: CVReturn = -6672
public let kCVReturnDisplayLinkCallbacksNotSet: CVReturn = -6673
public let kCVReturnInvalidPixelFormat: CVReturn = -6680
public let kCVReturnInvalidSize: CVReturn = -6681
public let kCVReturnInvalidPixelBufferAttributes: CVReturn = -6682
public let kCVReturnPixelBufferNotOpenGLCompatible: CVReturn = -6683
public let kCVReturnPixelBufferNotMetalCompatible: CVReturn = -6684
public let kCVReturnWouldExceedAllocationThreshold: CVReturn = -6689
public let kCVReturnPoolAllocationFailed: CVReturn = -6690
public let kCVReturnInvalidPoolAttributes: CVReturn = -6691
public let kCVReturnRetry: CVReturn = -6692
public let kCVReturnLast: CVReturn = -6699

// MARK: - Attachment keys

public nonisolated(unsafe) let kCVImageBufferYCbCrMatrixKey: CFString = "CVImageBufferYCbCrMatrix"
public nonisolated(unsafe) let kCVImageBufferYCbCrMatrix_ITU_R_709_2: CFString = "ITU_R_709_2"
public nonisolated(unsafe) let kCVImageBufferYCbCrMatrix_ITU_R_601_4: CFString = "ITU_R_601_4"
public nonisolated(unsafe) let kCVImageBufferYCbCrMatrix_ITU_R_2020: CFString = "ITU_R_2020"

public nonisolated(unsafe) let kCVImageBufferColorPrimariesKey: CFString = "CVImageBufferColorPrimaries"
public nonisolated(unsafe) let kCVImageBufferColorPrimaries_ITU_R_709_2: CFString = "ITU_R_709_2"
public nonisolated(unsafe) let kCVImageBufferColorPrimaries_EBU_3213: CFString = "EBU_3213"
public nonisolated(unsafe) let kCVImageBufferColorPrimaries_SMPTE_C: CFString = "SMPTE_C"
public nonisolated(unsafe) let kCVImageBufferColorPrimaries_ITU_R_2020: CFString = "ITU_R_2020"
public nonisolated(unsafe) let kCVImageBufferColorPrimaries_P3_D65: CFString = "P3_D65"

public nonisolated(unsafe) let kCVImageBufferTransferFunctionKey: CFString = "CVImageBufferTransferFunction"
public nonisolated(unsafe) let kCVImageBufferTransferFunction_ITU_R_709_2: CFString = "ITU_R_709_2"
public nonisolated(unsafe) let kCVImageBufferTransferFunction_SMPTE_ST_2084_PQ: CFString = "SMPTE_ST_2084_PQ"
public nonisolated(unsafe) let kCVImageBufferTransferFunction_ITU_R_2100_HLG: CFString = "ITU_R_2100_HLG"
public nonisolated(unsafe) let kCVImageBufferTransferFunction_sRGB: CFString = "IEC_sRGB"
public nonisolated(unsafe) let kCVImageBufferTransferFunction_Linear: CFString = "Linear"
public nonisolated(unsafe) let kCVImageBufferTransferFunction_ITU_R_2020: CFString = "ITU_R_2020"

public nonisolated(unsafe) let kCVImageBufferPixelAspectRatioKey: CFString = "CVPixelAspectRatio"
public nonisolated(unsafe) let kCVImageBufferPixelAspectRatioHorizontalSpacingKey: CFString = "HorizontalSpacing"
public nonisolated(unsafe) let kCVImageBufferPixelAspectRatioVerticalSpacingKey: CFString = "VerticalSpacing"
public nonisolated(unsafe) let kCVImageBufferChromaLocationTopFieldKey: CFString = "CVImageBufferChromaLocationTopField"
public nonisolated(unsafe) let kCVImageBufferCleanApertureKey: CFString = "CVCleanAperture"
public nonisolated(unsafe) let kCVImageBufferCleanApertureWidthKey: CFString = "Width"
public nonisolated(unsafe) let kCVImageBufferCleanApertureHeightKey: CFString = "Height"
public nonisolated(unsafe) let kCVImageBufferCleanApertureHorizontalOffsetKey: CFString = "HorizontalOffset"
public nonisolated(unsafe) let kCVImageBufferCleanApertureVerticalOffsetKey: CFString = "VerticalOffset"
public nonisolated(unsafe) let kCVImageBufferAlphaChannelIsOpaque: CFString = "AlphaChannelIsOpaque"
