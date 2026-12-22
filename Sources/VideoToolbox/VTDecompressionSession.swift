import Foundation
import MediaCore
import PixelBuffers
import VideoCodec

// MARK: Flags and callbacks

/// What a decode may do.
public struct VTDecodeFrameFlags: OptionSet, Hashable, Sendable {

    public var rawValue: UInt32

    public init(rawValue: UInt32) {
        self.rawValue = rawValue
    }

    public static let _EnableAsynchronousDecompression = VTDecodeFrameFlags(rawValue: 1 << 0)
    public static let _DoNotOutputFrame = VTDecodeFrameFlags(rawValue: 1 << 1)
    public static let _1xRealTimePlayback = VTDecodeFrameFlags(rawValue: 1 << 2)
    public static let _EnableTemporalProcessing = VTDecodeFrameFlags(rawValue: 1 << 3)
}

/// What became of a decode.
public struct VTDecodeInfoFlags: OptionSet, Hashable, Sendable {

    public var rawValue: UInt32

    public init(rawValue: UInt32) {
        self.rawValue = rawValue
    }

    public static let asynchronous = VTDecodeInfoFlags(rawValue: 1 << 0)
    public static let frameDropped = VTDecodeInfoFlags(rawValue: 1 << 1)
    public static let imageBufferModifiable = VTDecodeInfoFlags(rawValue: 1 << 2)
    public static let skippedLeadingFrameDropped = VTDecodeInfoFlags(rawValue: 1 << 3)
    public static let frameInterrupted = VTDecodeInfoFlags(rawValue: 1 << 4)
}

/// Where a session's pictures go: its refcon, the frame's, how the decode
/// went, and the picture, with its time and how long it lasts. Apple's is a
/// C function; here, where a picture is a Swift class, it's a Swift one,
/// which the same functions and non-capturing closures convert to.
public typealias VTDecompressionOutputCallback = (
    _ decompressionOutputRefCon: UnsafeMutableRawPointer?,
    _ sourceFrameRefCon: UnsafeMutableRawPointer?,
    _ status: OSStatus,
    _ infoFlags: VTDecodeInfoFlags,
    _ imageBuffer: CVImageBuffer?,
    _ presentationTimeStamp: CMTime,
    _ presentationDuration: CMTime
) -> Void

/// A session's callback, and the refcon it's called with.
public struct VTDecompressionOutputCallbackRecord {

    public var decompressionOutputCallback: VTDecompressionOutputCallback?

    public var decompressionOutputRefCon: UnsafeMutableRawPointer?

    public init() {}

    public init(decompressionOutputCallback: VTDecompressionOutputCallback?, decompressionOutputRefCon: UnsafeMutableRawPointer?) {
        self.decompressionOutputCallback = decompressionOutputCallback
        self.decompressionOutputRefCon = decompressionOutputRefCon
    }
}

/// Where one decode's pictures go.
public typealias VTDecompressionOutputHandler = (
    _ status: OSStatus,
    _ infoFlags: VTDecodeInfoFlags,
    _ imageBuffer: CVImageBuffer?,
    _ presentationTimeStamp: CMTime,
    _ presentationDuration: CMTime
) -> Void

/// Where a session's pictures that go together go, as those of two eyes.
/// None do here: there's no decoder of them.
public typealias VTDecompressionOutputMultiImageCallback = (
    _ decompressionOutputRefCon: UnsafeMutableRawPointer?,
    _ sourceFrameRefCon: UnsafeMutableRawPointer?,
    _ status: OSStatus,
    _ infoFlags: VTDecodeInfoFlags,
    _ taggedBufferGroup: __CMTaggedBufferGroup?,
    _ presentationTimeStamp: CMTime,
    _ presentationDuration: CMTime
) -> Void

/// Where one decode's picture goes, or its pictures that go together.
public typealias VTDecompressionMultiImageCapableOutputHandler = @Sendable (
    _ status: OSStatus,
    _ infoFlags: VTDecodeInfoFlags,
    _ imageBuffer: CVImageBuffer?,
    _ taggedBufferGroup: __CMTaggedBufferGroup?,
    _ presentationTimeStamp: CMTime,
    _ presentationDuration: CMTime
) -> Void

// MARK: Session

/// Decodes a track's samples to pixel buffers, on this package's
/// `VideoDecoder`.
///
/// Each picture is called back with its sample's time and duration, in a
/// pixel buffer of its own: by default bi-planar 4:2:0 in the stream's
/// range (`420v`, `420f`, or `x420` for ten bits), as Apple's H.264 and
/// HEVC decoders give, or the format and size the destination attributes
/// ask for. A picture comes before `DecodeFrame` returns, as Apple's do,
/// unless the stream reorders its pictures: then libavcodec holds them
/// back, as many as the stream says, and they come in presentation order,
/// the last when the session finishes its delayed frames. A sample that
/// gives no picture is called back with `kVTVideoDecoderBadDataErr`'s old
/// code, as Apple's is, once a later picture shows it gave none.
public final class VTDecompressionSession: @unchecked Sendable {

    /// A decode waiting for its picture.
    private struct Pending {
        var presentationTime: CMTime
        var duration: CMTime
        var output: Output
        var outputsFrame: Bool
    }

    /// Where a decode's picture goes.
    fileprivate enum Output {
        case callback(sourceFrameRefCon: UnsafeMutableRawPointer?)
        case handler(VTDecompressionOutputHandler)
    }

    /// What a decode that gave no picture is called back with: Apple's
    /// decoders' code for bad data.
    static let badData: OSStatus = -8969

    private let lock = NSRecursiveLock()

    let formatDescription: CMVideoFormatDescription

    private let videoFormat: VideoFormat

    private let callback: VTDecompressionOutputCallbackRecord?

    private let destinationAttributes: [String: Any]

    /// The pixel format and size asked for, or nil for the stream's own.
    private let requestedPixelFormat: OSType?

    private let requestedSize: (width: Int, height: Int)?

    private let hardware: VideoDecoder.Hardware

    private var decoder: VideoDecoder?

    private var isInvalid = false

    private var pending: [Pending] = []

    private var outputPool: (key: OutputKey, pool: CVPixelBufferPool)?

    private var converter: PixelConverter?

    private var properties: [String: CFTypeRef] = [
        kVTDecompressionPropertyKey_RealTime as String: kCFBooleanTrue,
        kVTDecompressionPropertyKey_ThreadCount as String: NSNumber(value: 0),
    ]

    private struct OutputKey: Equatable {
        var width: Int
        var height: Int
        var pixelFormat: OSType
    }

    fileprivate init(
        formatDescription: CMVideoFormatDescription,
        videoFormat: VideoFormat,
        decoderSpecification: [String: Any],
        destinationAttributes: [String: Any],
        callback: VTDecompressionOutputCallbackRecord?
    ) {
        self.formatDescription = formatDescription
        self.videoFormat = videoFormat
        self.callback = callback
        self.destinationAttributes = destinationAttributes
        self.requestedPixelFormat = integer(destinationAttributes[kCVPixelBufferPixelFormatTypeKey as String]).map { OSType(truncatingIfNeeded: $0) }
        if let width = integer(destinationAttributes[kCVPixelBufferWidthKey as String]),
           let height = integer(destinationAttributes[kCVPixelBufferHeightKey as String]), width > 0, height > 0 {
            self.requestedSize = (width, height)
        } else {
            self.requestedSize = nil
        }
        let enable = kVTVideoDecoderSpecification_EnableHardwareAcceleratedVideoDecoder as String
        let require = kVTVideoDecoderSpecification_RequireHardwareAcceleratedVideoDecoder as String
        self.hardware = boolean(decoderSpecification[enable]) == true || boolean(decoderSpecification[require]) == true
            ? .vaapi() : .none
    }

    /// The decoder, made at the first sample, with the threads asked for.
    private func makeDecoder() throws -> VideoDecoder {
        if let decoder { return decoder }
        let threads = integer(properties[kVTDecompressionPropertyKey_ThreadCount as String]) ?? 0
        let made = try VideoDecoder(format: videoFormat, options: VideoDecoder.Options(
            threadCount: threads, hardware: hardware, decodesPicturesInParallel: false
        ))
        decoder = made
        return made
    }

    // MARK: Decoding

    fileprivate func decode(_ sampleBuffer: CMSampleBuffer, flags: VTDecodeFrameFlags, output: Output, infoFlagsOut: UnsafeMutablePointer<VTDecodeInfoFlags>?) -> OSStatus {
        lock.lock()
        defer { lock.unlock() }
        infoFlagsOut?.pointee = []
        guard !isInvalid else { return kVTInvalidSessionErr }
        switch output {
        case .callback: guard callback?.decompressionOutputCallback != nil else { return kVTParameterErr }
        case .handler: guard callback?.decompressionOutputCallback == nil else { return kVTParameterErr }
        }
        let count = CMSampleBufferGetNumSamples(sampleBuffer)
        guard count > 0, let data = CMSampleBufferGetDataBuffer(sampleBuffer) else { return kVTParameterErr }
        if !CMSampleBufferDataIsReady(sampleBuffer) {
            guard CMSampleBufferMakeDataReady(sampleBuffer) == noErr else { return kVTVideoDecoderBadDataErr }
        }
        let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) as? [[String: Any]]
        var offset = 0
        for index in 0..<count {
            let size = CMSampleBufferGetSampleSize(sampleBuffer, at: index)
            var timing = CMSampleTimingInfo()
            if CMSampleBufferGetSampleTimingInfo(sampleBuffer, at: index, timingInfoOut: &timing) != noErr {
                timing = CMSampleTimingInfo(
                    duration: CMSampleBufferGetDuration(sampleBuffer),
                    presentationTimeStamp: CMSampleBufferGetPresentationTimeStamp(sampleBuffer),
                    decodeTimeStamp: CMSampleBufferGetDecodeTimeStamp(sampleBuffer)
                )
            }
            let length = size > 0 ? size : CMBlockBufferGetDataLength(data) - offset
            var bytes = [UInt8](repeating: 0, count: max(length, 0))
            let copied = length > 0 ? CMBlockBufferCopyDataBytes(data, atOffset: offset, dataLength: length, destination: &bytes) : kVTParameterErr
            offset += length
            let entry = Pending(
                presentationTime: timing.presentationTimeStamp, duration: timing.duration, output: output,
                outputsFrame: !flags.contains(._DoNotOutputFrame)
            )
            guard copied == noErr else {
                emit(entry, status: Self.badData, image: nil)
                continue
            }
            let notSync = (attachments?.indices.contains(index) == true ? attachments?[index] : nil)?[kCMSampleAttachmentKey_NotSync as String]
            let sample = SampleBuffer(
                data: BlockBuffer(bytes: bytes), format: .video(videoFormat),
                timing: SampleTiming(presentationTime: timing.presentationTimeStamp, decodeTime: timing.decodeTimeStamp, duration: timing.duration),
                flags: boolean(notSync) == true ? [] : .sync
            )
            pending.append(entry)
            do {
                let pictures = try makeDecoder().decode(sample)
                deliver(pictures)
            } catch {
                // libavcodec refused the sample: it gives no picture.
                if let last = pending.lastIndex(where: { $0.presentationTime == entry.presentationTime }) {
                    emit(pending.remove(at: last), status: Self.badData, image: nil)
                }
            }
        }
        return noErr
    }

    /// Calls back each picture with the decode it came from, after the
    /// decodes before it in presentation order that gave none.
    private func deliver(_ pictures: [SampleBuffer]) {
        for picture in pictures {
            guard !pending.isEmpty else { return }
            let time = picture.presentationTime
            let index = pending.firstIndex { $0.presentationTime == time }
                ?? pending.indices.min { pending[$0].presentationTime < pending[$1].presentationTime }!
            let entry = pending.remove(at: index)
            // Pictures come in presentation order: one before this never will.
            if entry.presentationTime.isNumeric {
                while let missed = pending.firstIndex(where: { $0.presentationTime.isNumeric && $0.presentationTime < entry.presentationTime }) {
                    emit(pending.remove(at: missed), status: Self.badData, image: nil)
                }
            }
            guard entry.outputsFrame, let pixels = picture.image as? PixelBuffer else {
                emit(entry, status: noErr, image: nil)
                continue
            }
            let (status, image) = makeImage(of: pixels)
            emit(entry, status: status, image: image)
        }
    }

    /// Calls a decode's output.
    private func emit(_ entry: Pending, status: OSStatus, image: CVImageBuffer?) {
        let flags: VTDecodeInfoFlags = image != nil && (requestedPixelFormat != nil || requestedSize != nil) ? .imageBufferModifiable : []
        switch entry.output {
        case .callback(let sourceFrameRefCon):
            callback?.decompressionOutputCallback?(
                callback?.decompressionOutputRefCon, sourceFrameRefCon, status, flags, image, entry.presentationTime, entry.duration
            )
        case .handler(let handler):
            handler(status, flags, image, entry.presentationTime, entry.duration)
        }
    }

    /// Calls back every picture held back, and then each decode still
    /// waiting, as giving none. The decoder starts over: its next picture
    /// must be a keyframe.
    fileprivate func finishDelayedFrames() -> OSStatus {
        lock.lock()
        defer { lock.unlock() }
        guard !isInvalid else { return kVTInvalidSessionErr }
        guard !pending.isEmpty, let decoder else { return noErr }
        if let pictures = try? decoder.finish() { deliver(pictures) }
        while !pending.isEmpty {
            emit(pending.removeFirst(), status: Self.badData, image: nil)
        }
        return noErr
    }

    fileprivate func invalidate() {
        lock.lock()
        defer { lock.unlock() }
        isInvalid = true
        decoder = nil
        pending.removeAll()
        outputPool = nil
        converter = nil
    }

    // MARK: Pictures

    /// The format pictures are given in: the one asked for, or bi-planar
    /// 4:2:0 in the picture's range and depth.
    private func outputPixelFormat(for pixels: PixelBuffer?) -> OSType {
        if let requestedPixelFormat { return requestedPixelFormat }
        let full = pixels?.color.range == .full || (pixels == nil && videoFormat.color.range == .full)
        if pixels?.format == .p010 {
            return full ? kCVPixelFormatType_420YpCbCr10BiPlanarFullRange : kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange
        }
        return full ? kCVPixelFormatType_420YpCbCr8BiPlanarFullRange : kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
    }

    /// A pixel buffer from the session's pool, for pictures of this size
    /// and format.
    private func makeBuffer(width: Int, height: Int, pixelFormat: OSType) -> (OSStatus, CVPixelBuffer?) {
        let key = OutputKey(width: width, height: height, pixelFormat: pixelFormat)
        if outputPool?.key != key {
            var attributes = destinationAttributes
            attributes[kCVPixelBufferWidthKey as String] = width
            attributes[kCVPixelBufferHeightKey as String] = height
            attributes[kCVPixelBufferPixelFormatTypeKey as String] = pixelFormat
            var pool: CVPixelBufferPool?
            let status = CVPixelBufferPoolCreate(nil, nil, attributes as NSDictionary, &pool)
            guard status == kCVReturnSuccess, let pool else { return (status, nil) }
            outputPool = (key, pool)
        }
        var buffer: CVPixelBuffer?
        let status = CVPixelBufferPoolCreatePixelBuffer(nil, outputPool!.pool, &buffer)
        return (status, buffer)
    }

    /// A decoded picture in a pixel buffer of the format and size asked for.
    private func makeImage(of pixels: PixelBuffer) -> (OSStatus, CVImageBuffer?) {
        let pixelFormat = outputPixelFormat(for: pixels)
        guard let format = PixelFormat(pixelFormatType: pixelFormat) else { return (kCVReturnInvalidPixelFormat, nil) }
        let (width, height) = requestedSize ?? (pixels.width, pixels.height)
        let (status, made) = makeBuffer(width: width, height: height, pixelFormat: pixelFormat)
        guard let buffer = made else { return (status, nil) }
        do {
            if converter?.format != format { converter = try PixelConverter(to: format) }
            try converter!.convert(pixels, into: buffer.pixelBuffer)
        } catch {
            return (kVTPixelTransferNotSupportedErr, nil)
        }
        attachColor(pixels.color, to: buffer, isYUV: format.isYUV)
        return (noErr, buffer)
    }

    /// A black picture, as the session gives them.
    fileprivate func copyBlackPixelBuffer(_ out: UnsafeMutablePointer<CVPixelBuffer?>) -> OSStatus {
        lock.lock()
        defer { lock.unlock() }
        guard !isInvalid else { return kVTInvalidSessionErr }
        let pixelFormat = outputPixelFormat(for: nil)
        guard let format = PixelFormat(pixelFormatType: pixelFormat) else { return kCVReturnInvalidPixelFormat }
        let (width, height) = requestedSize ?? (videoFormat.width, videoFormat.height)
        let (status, made) = makeBuffer(width: width, height: height, pixelFormat: pixelFormat)
        guard let buffer = made else { return status }
        let video = ColorInfo(pixelFormatType: pixelFormat).range == .video
        for plane in format.planes.indices {
            buffer.pixelBuffer.withMutablePlane(plane) { bytes in
                switch format {
                case .p010:
                    let value: UInt16 = plane == 0 ? (video ? 64 << 6 : 0) : 512 << 6
                    bytes.withMemoryRebound(to: UInt16.self) { $0.update(repeating: value.littleEndian) }
                case .bgra8, .rgba8:
                    for pixel in stride(from: 0, to: bytes.count - 3, by: 4) {
                        (bytes[pixel], bytes[pixel + 1], bytes[pixel + 2], bytes[pixel + 3]) = (0, 0, 0, 255)
                    }
                case .gray8:
                    _ = bytes.initializeMemory(as: UInt8.self, repeating: 0)
                default:
                    _ = bytes.initializeMemory(as: UInt8.self, repeating: plane == 0 ? (video ? 16 : 0) : 128)
                }
            }
        }
        out.pointee = buffer
        return noErr
    }

    fileprivate func canAccept(_ description: CMFormatDescription) -> Bool {
        guard CMFormatDescriptionGetMediaSubType(description) == CMFormatDescriptionGetMediaSubType(formatDescription) else { return false }
        let a = CMVideoFormatDescriptionGetDimensions(description), b = CMVideoFormatDescriptionGetDimensions(formatDescription)
        guard a.width == b.width, a.height == b.height else { return false }
        return configuration(of: description).isEmpty == videoFormat.configuration.isEmpty
    }
}

extension VTDecompressionSession: VTPropertySession {

    func copySupportedProperties() -> (status: OSStatus, properties: [String: Any]?) {
        lock.lock()
        defer { lock.unlock() }
        guard !isInvalid else { return (kVTInvalidSessionErr, nil) }
        return (noErr, [
            kVTDecompressionPropertyKey_RealTime as String: describeProperty(type: kVTPropertyType_Boolean),
            kVTDecompressionPropertyKey_ThreadCount as String: describeProperty(type: kVTPropertyType_Number),
            kVTDecompressionPropertyKey_OutputPoolRequestedMinimumBufferCount as String: describeProperty(type: kVTPropertyType_Number),
            kVTDecompressionPropertyKey_UsingHardwareAcceleratedVideoDecoder as String:
                describeProperty(type: kVTPropertyType_Boolean, isReadOnly: true),
            kVTDecompressionPropertyKey_PixelBufferPool as String: describeProperty(isReadOnly: true),
        ])
    }

    func copyProperty(_ key: String) -> (status: OSStatus, value: CFTypeRef?) {
        lock.lock()
        defer { lock.unlock() }
        guard !isInvalid else { return (kVTInvalidSessionErr, nil) }
        switch key as CFString {
        case kVTDecompressionPropertyKey_RealTime,
             kVTDecompressionPropertyKey_ThreadCount,
             kVTDecompressionPropertyKey_OutputPoolRequestedMinimumBufferCount:
            return (noErr, properties[key])
        case kVTDecompressionPropertyKey_UsingHardwareAcceleratedVideoDecoder:
            guard let decoder, decoder.isHardwareAccelerated else { return (kVTPropertyNotSupportedErr, nil) }
            return (noErr, kCFBooleanTrue)
        case kVTDecompressionPropertyKey_PixelBufferPool:
            let pixelFormat = outputPixelFormat(for: nil)
            let (width, height) = requestedSize ?? (videoFormat.width, videoFormat.height)
            if outputPool?.key != OutputKey(width: width, height: height, pixelFormat: pixelFormat) {
                _ = makeBuffer(width: width, height: height, pixelFormat: pixelFormat)
            }
            return (noErr, outputPool?.pool)
        default:
            return (kVTPropertyNotSupportedErr, nil)
        }
    }

    func setProperty(_ key: String, _ value: CFTypeRef?) -> OSStatus {
        lock.lock()
        defer { lock.unlock() }
        guard !isInvalid else { return kVTInvalidSessionErr }
        switch key as CFString {
        case kVTDecompressionPropertyKey_RealTime:
            guard let value, boolean(value) != nil else { return -12780 }
            properties[key] = boolean(value)! ? kCFBooleanTrue : kCFBooleanFalse
        case kVTDecompressionPropertyKey_ThreadCount,
             kVTDecompressionPropertyKey_OutputPoolRequestedMinimumBufferCount:
            guard let value, let number = integer(value) else { return -12780 }
            properties[key] = NSNumber(value: number)
        default:
            return kVTPropertyNotSupportedErr
        }
        return noErr
    }
}

// MARK: Functions

/// A session that decodes samples described by `videoFormatDescription`,
/// to `outputCallback`, or, without one, to each decode's handler:
/// `kVTCouldNotFindVideoDecoderErr` for a codec libavcodec can't decode,
/// and, as Apple's, for uncompressed video.
@discardableResult
public func VTDecompressionSessionCreate(
    allocator: CFAllocator?,
    formatDescription videoFormatDescription: CMVideoFormatDescription,
    decoderSpecification videoDecoderSpecification: CFDictionary?,
    imageBufferAttributes destinationImageBufferAttributes: CFDictionary?,
    outputCallback: UnsafePointer<VTDecompressionOutputCallbackRecord>?,
    decompressionSessionOut: UnsafeMutablePointer<VTDecompressionSession?>
) -> OSStatus {
    decompressionSessionOut.pointee = nil
    guard CMFormatDescriptionGetMediaType(videoFormatDescription) == kCMMediaType_Video else { return kVTParameterErr }
    let subtype = CMFormatDescriptionGetMediaSubType(videoFormatDescription)
    let dimensions = CMVideoFormatDescriptionGetDimensions(videoFormatDescription)
    let videoFormat = VideoFormat(
        codec: CodecType(rawValue: FourCharacterCode(rawValue: subtype)),
        width: Int(dimensions.width), height: Int(dimensions.height),
        configuration: configuration(of: videoFormatDescription)
    )
    // A decoder for the codec, or none.
    guard !videoFormat.codec.isUncompressedVideo, (try? VideoDecoder(format: videoFormat)) != nil else { return kVTCouldNotFindVideoDecoderErr }
    decompressionSessionOut.pointee = VTDecompressionSession(
        formatDescription: videoFormatDescription,
        videoFormat: videoFormat,
        decoderSpecification: (videoDecoderSpecification as? [String: Any]) ?? [:],
        destinationAttributes: (destinationImageBufferAttributes as? [String: Any]) ?? [:],
        callback: outputCallback?.pointee
    )
    return noErr
}

/// A session without a callback, which decodes to each decode's handler.
@discardableResult
public func VTDecompressionSessionCreate(
    allocator: CFAllocator?,
    formatDescription videoFormatDescription: CMVideoFormatDescription,
    decoderSpecification videoDecoderSpecification: CFDictionary?,
    imageBufferAttributes destinationImageBufferAttributes: CFDictionary?,
    decompressionSessionOut: UnsafeMutablePointer<VTDecompressionSession?>
) -> OSStatus {
    VTDecompressionSessionCreate(
        allocator: allocator, formatDescription: videoFormatDescription, decoderSpecification: videoDecoderSpecification,
        imageBufferAttributes: destinationImageBufferAttributes, outputCallback: nil, decompressionSessionOut: decompressionSessionOut
    )
}

/// Ends a session: it decodes no more.
public func VTDecompressionSessionInvalidate(_ session: VTDecompressionSession) {
    session.invalidate()
}

@discardableResult
public func VTDecompressionSessionGetTypeID() -> CFTypeID {
    75
}

/// Decodes a sample buffer's samples, each picture to the session's
/// callback with `sourceFrameRefCon`.
@discardableResult
public func VTDecompressionSessionDecodeFrame(
    _ session: VTDecompressionSession,
    sampleBuffer: CMSampleBuffer,
    flags decodeFlags: VTDecodeFrameFlags,
    frameRefcon sourceFrameRefCon: UnsafeMutableRawPointer?,
    infoFlagsOut: UnsafeMutablePointer<VTDecodeInfoFlags>?
) -> OSStatus {
    session.decode(sampleBuffer, flags: decodeFlags, output: .callback(sourceFrameRefCon: sourceFrameRefCon), infoFlagsOut: infoFlagsOut)
}

/// Decodes a sample buffer's samples, each picture to `outputHandler`, in
/// a session made without a callback.
@discardableResult
public func VTDecompressionSessionDecodeFrame(
    _ session: VTDecompressionSession,
    sampleBuffer: CMSampleBuffer,
    flags decodeFlags: VTDecodeFrameFlags,
    infoFlagsOut: UnsafeMutablePointer<VTDecodeInfoFlags>?,
    outputHandler: @escaping VTDecompressionOutputHandler
) -> OSStatus {
    session.decode(sampleBuffer, flags: decodeFlags, output: .handler(outputHandler), infoFlagsOut: infoFlagsOut)
}

/// Decodes a sample buffer's samples to the session's callback, with
/// options for the decoder. Those Apple names are for its RAW and HEVC
/// decoders, so they change nothing here.
@discardableResult
public func VTDecompressionSessionDecodeFrame(
    _ session: VTDecompressionSession,
    sampleBuffer: CMSampleBuffer,
    flags decodeFlags: VTDecodeFrameFlags,
    frameOptions: CFDictionary?,
    frameRefcon sourceFrameRefCon: UnsafeMutableRawPointer?,
    infoFlagsOut: UnsafeMutablePointer<VTDecodeInfoFlags>?
) -> OSStatus {
    session.decode(sampleBuffer, flags: decodeFlags, output: .callback(sourceFrameRefCon: sourceFrameRefCon), infoFlagsOut: infoFlagsOut)
}

/// Decodes a sample buffer's samples to `outputHandler`, with options for
/// the decoder, which change nothing here.
@discardableResult
public func VTDecompressionSessionDecodeFrame(
    _ session: VTDecompressionSession,
    sampleBuffer: CMSampleBuffer,
    flags decodeFlags: VTDecodeFrameFlags,
    frameOptions: CFDictionary?,
    infoFlagsOut: UnsafeMutablePointer<VTDecodeInfoFlags>?,
    outputHandler: @escaping VTDecompressionOutputHandler
) -> OSStatus {
    session.decode(sampleBuffer, flags: decodeFlags, output: .handler(outputHandler), infoFlagsOut: infoFlagsOut)
}

/// Decodes a sample buffer's samples to a handler that can take pictures
/// that go together. There are never any here.
@discardableResult
public func VTDecompressionSessionDecodeFrame(
    _ session: VTDecompressionSession,
    sampleBuffer: CMSampleBuffer,
    flags decodeFlags: VTDecodeFrameFlags,
    infoFlagsOut: UnsafeMutablePointer<VTDecodeInfoFlags>?,
    completionHandler: @escaping @Sendable (
        _ status: OSStatus,
        _ infoFlags: VTDecodeInfoFlags,
        _ imageBuffer: CVImageBuffer?,
        _ taggedBuffers: [CMTaggedBuffer]?,
        _ presentationTimeStamp: CMTime,
        _ presentationDuration: CMTime
    ) -> Void
) -> OSStatus {
    session.decode(sampleBuffer, flags: decodeFlags, output: .handler { status, flags, image, time, duration in
        completionHandler(status, flags, image, nil, time, duration)
    }, infoFlagsOut: infoFlagsOut)
}

/// Calls back the pictures the decoder holds back.
@discardableResult
public func VTDecompressionSessionFinishDelayedFrames(_ session: VTDecompressionSession) -> OSStatus {
    session.finishDelayedFrames()
}

/// Calls back every picture still to come: decodes are never
/// asynchronous here, so those held back.
@discardableResult
public func VTDecompressionSessionWaitForAsynchronousFrames(_ session: VTDecompressionSession) -> OSStatus {
    session.finishDelayedFrames()
}

/// Whether the session can go on to samples `newFormatDesc` describes:
/// the same codec and size.
@discardableResult
public func VTDecompressionSessionCanAcceptFormatDescription(_ session: VTDecompressionSession, formatDescription newFormatDesc: CMFormatDescription) -> Bool {
    session.canAccept(newFormatDesc)
}

/// A black picture in the format and size the session gives.
@discardableResult
public func VTDecompressionSessionCopyBlackPixelBuffer(_ session: VTDecompressionSession, pixelBufferOut: UnsafeMutablePointer<CVPixelBuffer?>) -> OSStatus {
    session.copyBlackPixelBuffer(pixelBufferOut)
}

/// Whether the system decodes the codec in hardware: false here, where
/// sessions decode in software unless their specification asks for
/// VA-API.
@discardableResult
public func VTIsHardwareDecodeSupported(_ codecType: CMVideoCodecType) -> Bool {
    false
}

/// Whether two eyes' pictures can be decoded from one HEVC stream: not here.
@discardableResult
public func VTIsStereoMVHEVCDecodeSupported() -> Bool {
    false
}

/// Asks for a decoder the system has apart from those it always has. There
/// are none here: libavcodec's are always there.
public func VTRegisterSupplementalVideoDecoderIfAvailable(_ codecType: CMVideoCodecType) {}

/// Asks for the decoders professional video needs, which are always there.
public func VTRegisterProfessionalVideoWorkflowVideoDecoders() {}

/// Asks for the encoders professional video needs. There are none here.
public func VTRegisterProfessionalVideoWorkflowVideoEncoders() {}

// MARK: Helpers

/// The codec's configuration record in a description's sample description
/// atoms: its `avcC`, `hvcC`, `av1C` or `vpcC`.
func configuration(of description: CMFormatDescription) -> [UInt8] {
    let atoms = CMFormatDescriptionGetExtension(description, extensionKey: kCMFormatDescriptionExtension_SampleDescriptionExtensionAtoms)
    guard let atoms = atoms as? [String: Any] else { return [] }
    for key in ["avcC", "hvcC", "av1C", "vpcC"] {
        switch atoms[key] {
        case let data as Data: return [UInt8](data)
        case let data as NSData: return [UInt8](data as Data)
        case let bytes as [UInt8]: return bytes
        default: continue
        }
    }
    return []
}

/// A picture's color, as the attachments Apple's decoders give.
private func attachColor(_ color: ColorInfo, to buffer: CVBuffer, isYUV: Bool) {
    let matrix: CFString? = switch color.matrix {
    case .bt709: kCVImageBufferYCbCrMatrix_ITU_R_709_2
    case .smpte170M, .bt470BG: kCVImageBufferYCbCrMatrix_ITU_R_601_4
    case .bt2020NonConstant: kCVImageBufferYCbCrMatrix_ITU_R_2020
    default: nil
    }
    let primaries: CFString? = switch color.primaries {
    case .bt709: kCVImageBufferColorPrimaries_ITU_R_709_2
    case .smpte170M: kCVImageBufferColorPrimaries_SMPTE_C
    case .bt470BG: kCVImageBufferColorPrimaries_EBU_3213
    case .bt2020: kCVImageBufferColorPrimaries_ITU_R_2020
    case .p3D65: kCVImageBufferColorPrimaries_P3_D65
    default: nil
    }
    let transfer: CFString? = switch color.transferFunction {
    case .bt709, .smpte170M: kCVImageBufferTransferFunction_ITU_R_709_2
    case .sRGB: kCVImageBufferTransferFunction_sRGB
    case .pq: kCVImageBufferTransferFunction_SMPTE_ST_2084_PQ
    case .hlg: kCVImageBufferTransferFunction_ITU_R_2100_HLG
    case .linear: kCVImageBufferTransferFunction_Linear
    case .bt2020TenBit: kCVImageBufferTransferFunction_ITU_R_2020
    default: nil
    }
    if isYUV, let matrix { CVBufferSetAttachment(buffer, kCVImageBufferYCbCrMatrixKey, matrix, .shouldPropagate) }
    if let primaries { CVBufferSetAttachment(buffer, kCVImageBufferColorPrimariesKey, primaries, .shouldPropagate) }
    if let transfer { CVBufferSetAttachment(buffer, kCVImageBufferTransferFunctionKey, transfer, .shouldPropagate) }
}

/// A number from a dictionary's value.
func integer(_ value: Any?) -> Int? {
    switch value {
    case let number as NSNumber: number.intValue
    case let number as Int: number
    case let number as UInt32: Int(number)
    case let number as Int32: Int(number)
    case let numbers as [Any]: numbers.first.flatMap(integer)
    default: nil
    }
}

/// A boolean from a dictionary's value.
func boolean(_ value: Any?) -> Bool? {
    switch value {
    case let flag as Bool: flag
    case let number as NSNumber: number.boolValue
    default: nil
    }
}
