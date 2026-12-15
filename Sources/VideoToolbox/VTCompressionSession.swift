import Dispatch
import Foundation
import MediaCore
import PixelBuffers
import VideoCodec

// MARK: Flags and callbacks

/// What became of an encode.
public struct VTEncodeInfoFlags: OptionSet, Hashable, Sendable {

    public var rawValue: UInt32

    public init(rawValue: UInt32) {
        self.rawValue = rawValue
    }

    public static let asynchronous = VTEncodeInfoFlags(rawValue: 1 << 0)
    public static let frameDropped = VTEncodeInfoFlags(rawValue: 1 << 1)
}

/// How a pass of encoding is begun.
public struct VTCompressionSessionOptionFlags: OptionSet, Hashable, Sendable {

    public var rawValue: UInt32

    public init(rawValue: UInt32) {
        self.rawValue = rawValue
    }

    /// The last pass, whose samples are kept.
    public static let beginFinalPass = VTCompressionSessionOptionFlags(rawValue: 1 << 0)
}

/// Where a session's samples go: its refcon, the frame's, how the encode
/// went, and the sample. Apple's is a C function; here, where a sample
/// buffer is a Swift class, it's a Swift one, which the same functions and
/// non-capturing closures convert to.
public typealias VTCompressionOutputCallback = (
    _ outputCallbackRefCon: UnsafeMutableRawPointer?,
    _ sourceFrameRefCon: UnsafeMutableRawPointer?,
    _ status: OSStatus,
    _ infoFlags: VTEncodeInfoFlags,
    _ sampleBuffer: CMSampleBuffer?
) -> Void

/// Where one encode's sample goes.
public typealias VTCompressionOutputHandler = (
    _ status: OSStatus,
    _ infoFlags: VTEncodeInfoFlags,
    _ sampleBuffer: CMSampleBuffer?
) -> Void

// MARK: Session

/// Encodes pixel buffers to H.264, on this package's `VideoEncoder`, as
/// Apple's media frameworks carry it: samples of NAL units each after its
/// length, described by an `avcC`.
///
/// As with Apple's, samples come asynchronously, in decode order, each
/// with its picture's time and duration, its decode time the earliest
/// time of those not yet given; `CompleteFrames` gives those held back.
/// A keyframe is marked as depending on no other, any other as not a sync
/// sample, and a picture no other is predicted from as such. Properties
/// take effect from the next keyframe the session starts: its first, or
/// the first after `CompleteFrames`, which starts the stream again.
public final class VTCompressionSession: @unchecked Sendable {

    /// An encode waiting for its sample.
    private struct Pending {
        var encoderTime: Int64
        var presentationTime: CMTime
        var duration: CMTime
        var output: Output
    }

    fileprivate enum Output {
        case callback(sourceFrameRefCon: UnsafeMutableRawPointer?)
        case handler(VTCompressionOutputHandler)
    }

    private let lock = NSRecursiveLock()

    /// Where samples are called back, in order, off the encoding thread,
    /// as Apple's are.
    private let outputs = DispatchQueue(label: "VTCompressionSession.outputs")

    private static let outputsKey = DispatchSpecificKey<Bool>()

    let width: Int

    let height: Int

    private let callback: VTCompressionOutputCallback?

    private let refcon: UnsafeMutableRawPointer?

    private let sourceAttributes: [String: Any]

    private var encoder: VideoEncoder?

    private var converter: PixelConverter?

    private var description: (configuration: [UInt8], description: CMVideoFormatDescription)?

    private var pending: [Pending] = []

    /// The times of pictures given, earliest first, whose samples haven't
    /// come: each sample's decode time is the earliest.
    private var times: [CMTime] = []

    /// The encoder's last time, for pictures given none.
    private var lastEncoderTime: Int64 = -1

    private var isInvalid = false

    private var pool: CVPixelBufferPool?

    /// A pass over the pictures, while there's one.
    private struct Pass {
        var isFinal: Bool
        var number: Int
        /// The streams it has started: each keeps its own statistics.
        var streams = 0
        var start: CMTime?
        var end: CMTime?
    }

    private var pass: Pass?

    private var passCount = 0

    /// The time ranges for the next pass, in memory the session keeps, as
    /// Apple's does.
    private var nextRanges: UnsafeMutableBufferPointer<CMTimeRange>?

    private var storage: VTMultiPassStorage? {
        properties[kVTCompressionPropertyKey_MultiPassStorage as String] as? VTMultiPassStorage
    }

    private var properties: [String: CFTypeRef] = [
        kVTCompressionPropertyKey_AllowFrameReordering as String: kCFBooleanTrue,
        kVTCompressionPropertyKey_AllowTemporalCompression as String: kCFBooleanTrue,
        kVTCompressionPropertyKey_MaxKeyFrameInterval as String: NSNumber(value: 0),
        kVTCompressionPropertyKey_MaxKeyFrameIntervalDuration as String: NSNumber(value: 0),
        kVTCompressionPropertyKey_AverageBitRate as String: NSNumber(value: 0),
        kVTCompressionPropertyKey_ExpectedFrameRate as String: NSNumber(value: 0),
    ]

    fileprivate init(
        width: Int,
        height: Int,
        sourceAttributes: [String: Any],
        callback: VTCompressionOutputCallback?,
        refcon: UnsafeMutableRawPointer?
    ) {
        self.width = width
        self.height = height
        self.sourceAttributes = sourceAttributes
        self.callback = callback
        self.refcon = refcon
        outputs.setSpecific(key: Self.outputsKey, value: true)
    }

    deinit {
        nextRanges?.deallocate()
    }

    /// The encoder, made at a stream's first picture, with the session's
    /// properties and the picture's color.
    private func makeEncoder(timescale: Int32, color: ColorInfo) throws -> VideoEncoder {
        if let encoder { return encoder }
        let profile = (properties[kVTCompressionPropertyKey_ProfileLevel as String] as? String).flatMap(x264Profile)
        let bitRate = integer(properties[kVTCompressionPropertyKey_AverageBitRate as String]) ?? 0
        var interval = integer(properties[kVTCompressionPropertyKey_MaxKeyFrameInterval as String]) ?? 0
        if boolean(properties[kVTCompressionPropertyKey_AllowTemporalCompression as String]) == false { interval = 1 }
        var settings = VideoEncoder.Settings(
            codec: .h264, width: width, height: height, pixelFormat: .i420, timescale: timescale, color: color,
            bitRate: bitRate > 0 ? bitRate : nil,
            keyframeInterval: interval > 0 ? interval : nil,
            allowsReordering: boolean(properties[kVTCompressionPropertyKey_AllowFrameReordering as String]) != false && profile != "baseline",
            profile: profile
        )
        if let pass, let storage, settings.bitRate != nil {
            let before = storage.statisticsPath(pass: pass.number - 1, stream: pass.streams)
            let path = storage.statisticsPath(pass: pass.number, stream: pass.streams)
            let hasBefore = pass.number > 0 && storage.copyStatistics(from: before, to: path)
            settings.pass = VideoEncoder.Pass(isFirst: !hasBefore, isFinal: pass.isFinal, statisticsPath: path)
        }
        self.pass?.streams += 1
        let made: VideoEncoder
        do {
            made = try VideoEncoder(settings: settings)
        } catch {
            // Without the pass before's statistics, if they don't suit it.
            guard settings.pass != nil else { throw error }
            settings.pass = nil
            made = try VideoEncoder(settings: settings)
        }
        encoder = made
        return made
    }

    /// The color pictures are encoded with: the session's, or the first
    /// picture's.
    private func color(of image: CVImageBuffer) -> ColorInfo {
        var color = image.pixelBuffer.color
        func value(_ property: CFString, _ attachment: CFString) -> String? {
            (properties[property as String] as? String) ?? (CVBufferCopyAttachment(image, attachment, nil) as? String)
        }
        switch value(kVTCompressionPropertyKey_YCbCrMatrix, kCVImageBufferYCbCrMatrixKey) {
        case "ITU_R_709_2": color.matrix = .bt709
        case "ITU_R_601_4": color.matrix = .smpte170M
        case "ITU_R_2020": color.matrix = .bt2020NonConstant
        default: break
        }
        switch value(kVTCompressionPropertyKey_ColorPrimaries, kCVImageBufferColorPrimariesKey) {
        case "ITU_R_709_2": color.primaries = .bt709
        case "SMPTE_C": color.primaries = .smpte170M
        case "EBU_3213": color.primaries = .bt470BG
        case "ITU_R_2020": color.primaries = .bt2020
        case "P3_D65": color.primaries = .p3D65
        default: break
        }
        switch value(kVTCompressionPropertyKey_TransferFunction, kCVImageBufferTransferFunctionKey) {
        case "ITU_R_709_2": color.transferFunction = .bt709
        case "IEC_sRGB": color.transferFunction = .sRGB
        case "SMPTE_ST_2084_PQ": color.transferFunction = .pq
        case "ITU_R_2100_HLG": color.transferFunction = .hlg
        case "ITU_R_2020": color.transferFunction = .bt2020TenBit
        default: break
        }
        return color
    }

    // MARK: Encoding

    fileprivate func encode(
        _ image: CVImageBuffer,
        presentationTime: CMTime,
        duration: CMTime,
        frameProperties: CFDictionary?,
        output: Output,
        infoFlagsOut: UnsafeMutablePointer<VTEncodeInfoFlags>?
    ) -> OSStatus {
        lock.lock()
        defer { lock.unlock() }
        infoFlagsOut?.pointee = []
        guard !isInvalid else { return kVTInvalidSessionErr }
        switch output {
        case .callback: guard callback != nil else { return kVTParameterErr }
        case .handler: guard callback == nil else { return kVTParameterErr }
        }
        let encoder: VideoEncoder
        do {
            encoder = try makeEncoder(timescale: presentationTime.isNumeric ? presentationTime.timescale : 600, color: color(of: image))
        } catch {
            return kVTCouldNotCreateInstanceErr
        }
        // The picture as the encoder takes it: planar 4:2:0 at the
        // session's size.
        var picture = image.pixelBuffer
        if picture.format != .i420 || picture.width != width || picture.height != height || !picture.isInMemory {
            do {
                if converter == nil { converter = try PixelConverter(to: .i420, width: width, height: height) }
                picture = try converter!.convert(picture)
            } catch {
                return kVTPixelTransferNotSupportedErr
            }
        }
        var time = presentationTime.isNumeric
            ? presentationTime.converted(to: encoder.settings.timescale).value : lastEncoderTime + 1
        if time <= lastEncoderTime { time = lastEncoderTime + 1 }
        lastEncoderTime = time
        let keyframe = boolean((frameProperties as? [String: Any])?[kVTEncodeFrameOptionKey_ForceKeyFrame as String]) == true
        pending.append(Pending(encoderTime: time, presentationTime: presentationTime, duration: duration, output: output))
        times.append(presentationTime)
        times.sort()
        infoFlagsOut?.pointee = .asynchronous
        if pass != nil, presentationTime.isNumeric {
            let end = duration.isNumeric ? presentationTime + duration : presentationTime
            pass!.start = min(pass!.start ?? presentationTime, presentationTime)
            pass!.end = max(pass!.end ?? end, end)
        }
        do {
            let samples = try encoder.encode(picture, presentationTime: MediaTime(value: time, timescale: encoder.settings.timescale), keyframe: keyframe)
            deliver(samples, from: encoder)
        } catch {
            let entry = pending.removeLast()
            times.removeAll { $0 == entry.presentationTime }
            return kVTVideoEncoderMalfunctionErr
        }
        return noErr
    }

    /// Refuses buffers that go together, which H.264 has no way to keep,
    /// as Apple's encoder of it does: the encode is called back with why.
    fileprivate func encode(_ buffers: [CMTaggedBuffer], handler: @escaping VTCompressionOutputHandler, infoFlagsOut: UnsafeMutablePointer<VTEncodeInfoFlags>?) -> OSStatus {
        lock.lock()
        defer { lock.unlock() }
        infoFlagsOut?.pointee = []
        guard !isInvalid else { return kVTInvalidSessionErr }
        guard !buffers.isEmpty, callback == nil else { return kVTParameterErr }
        let entry = Pending(encoderTime: 0, presentationTime: .invalid, duration: .invalid, output: .handler(handler))
        emit(entry, status: -12782, flags: [], sample: nil)
        return noErr
    }

    // MARK: Passes

    fileprivate func beginPass(isFinal: Bool) -> OSStatus {
        lock.lock()
        defer { lock.unlock() }
        guard !isInvalid, storage != nil else { return kVTInvalidSessionErr }
        guard pass == nil else { return kVTParameterErr }
        pass = Pass(isFinal: isFinal, number: passCount)
        return noErr
    }

    /// Ends a pass once its samples have been given. As with Apple's,
    /// another is asked for, over all the time encoded, after any but the
    /// final one.
    fileprivate func endPass(_ furtherPasses: UnsafeMutablePointer<DarwinBoolean>?) -> OSStatus {
        do {
            lock.lock()
            defer { lock.unlock() }
            guard !isInvalid, storage != nil else { return kVTInvalidSessionErr }
            guard pass != nil else { return kVTParameterErr }
        }
        _ = completeFrames()
        lock.lock()
        defer { lock.unlock() }
        guard let pass else { return kVTParameterErr }
        self.pass = nil
        passCount += 1
        nextRanges?.deallocate()
        nextRanges = nil
        if !pass.isFinal, let start = pass.start, let end = pass.end {
            nextRanges = .allocate(capacity: 1)
            nextRanges!.initialize(repeating: CMTimeRange(start: start, duration: end - start))
        }
        furtherPasses?.pointee = DarwinBoolean(!pass.isFinal)
        return noErr
    }

    fileprivate func timeRangesForNextPass() -> (status: OSStatus, ranges: UnsafeBufferPointer<CMTimeRange>) {
        lock.lock()
        defer { lock.unlock() }
        guard !isInvalid, storage != nil else { return (kVTInvalidSessionErr, UnsafeBufferPointer(start: nil, count: 0)) }
        return (noErr, UnsafeBufferPointer(start: nextRanges.map { UnsafePointer($0.baseAddress!) }, count: nextRanges?.count ?? 0))
    }

    /// Calls back each sample with the encode of its picture.
    private func deliver(_ samples: [SampleBuffer], from encoder: VideoEncoder) {
        for sample in samples {
            let time = sample.timing.presentationTime.converted(to: encoder.settings.timescale).value
            guard let index = pending.firstIndex(where: { $0.encoderTime == time }) else { continue }
            let entry = pending.remove(at: index)
            let decodeTime = times.isEmpty ? entry.presentationTime : times.removeFirst()
            let made = makeSample(sample, entry: entry, decodeTime: decodeTime, configuration: encoder.format.configuration)
            emit(entry, status: made == nil ? kVTVideoEncoderMalfunctionErr : noErr, flags: [], sample: made)
        }
    }

    /// An encoded sample as Apple's are.
    private func makeSample(_ sample: SampleBuffer, entry: Pending, decodeTime: CMTime, configuration: [UInt8]) -> CMSampleBuffer? {
        guard let data = sample.data, let description = formatDescription(for: configuration) else { return nil }
        let annexB = data.withUnsafeBytes { Array($0) }
        let bytes = configuration.first == 1 ? annexB : lengthPrefixed(annexB: annexB)
        guard let block = try? CMBlockBuffer(length: bytes.count, flags: .assureMemoryNow),
              CMBlockBufferReplaceDataBytes(with: bytes, blockBuffer: block, offsetIntoDestination: 0, dataLength: bytes.count) == noErr
        else { return nil }
        var timing = CMSampleTimingInfo(duration: entry.duration, presentationTimeStamp: entry.presentationTime, decodeTimeStamp: decodeTime)
        var size = bytes.count
        var made: CMSampleBuffer?
        guard CMSampleBufferCreateReady(
            allocator: nil, dataBuffer: block, formatDescription: description, sampleCount: 1, sampleTimingEntryCount: 1,
            sampleTimingArray: &timing, sampleSizeEntryCount: 1, sampleSizeArray: &size, sampleBufferOut: &made
        ) == noErr, let buffer = made else { return nil }
        typealias Key = CMSampleBuffer.PerSampleAttachmentsDictionary.Key
        if sample.isSync {
            buffer.sampleAttachments[0][Key(rawValue: kCMSampleAttachmentKey_DependsOnOthers)] = false
        } else {
            buffer.sampleAttachments[0][.notSync] = true
            buffer.sampleAttachments[0][Key(rawValue: kCMSampleAttachmentKey_DependsOnOthers)] = true
            if configuration.first != 1 && isDisposable(annexB: annexB) {
                buffer.sampleAttachments[0][Key(rawValue: kCMSampleAttachmentKey_IsDependedOnByOthers)] = false
            }
        }
        return buffer
    }

    /// The description of samples with this configuration, the same for
    /// each while it is.
    private func formatDescription(for configuration: [UInt8]) -> CMVideoFormatDescription? {
        if let description, description.configuration == configuration { return description.description }
        guard let record = configuration.first == 1 ? configuration : avcConfiguration(annexB: configuration) else { return nil }
        var extensions: [String: Any] = [
            kCMFormatDescriptionExtension_SampleDescriptionExtensionAtoms as String: ["avcC": Data(record)],
            kCMFormatDescriptionExtension_FormatName as String: "H.264",
            "Depth": 24,
            "CVFieldCount": 1,
        ]
        if let encoder {
            let color = encoder.settings.color
            if let matrix = color.matrix.attachment { extensions["CVImageBufferYCbCrMatrix"] = matrix }
            if let primaries = color.primaries.attachment { extensions["CVImageBufferColorPrimaries"] = primaries }
            if let transfer = color.transferFunction.attachment { extensions["CVImageBufferTransferFunction"] = transfer }
        }
        var made: CMVideoFormatDescription?
        guard CMVideoFormatDescriptionCreate(
            allocator: nil, codecType: kCMVideoCodecType_H264, width: Int32(width), height: Int32(height),
            extensions: extensions as NSDictionary, formatDescriptionOut: &made
        ) == noErr, let made else { return nil }
        description = (configuration, made)
        return made
    }

    /// Calls an encode's output, off the encoding thread.
    private func emit(_ entry: Pending, status: OSStatus, flags: VTEncodeInfoFlags, sample: CMSampleBuffer?) {
        let call = Call(callback: callback, refcon: refcon, output: entry.output, status: status, flags: flags, sample: sample)
        outputs.async { call.run() }
    }

    /// An output to call, sent to the queue that calls back.
    private final class Call: @unchecked Sendable {

        let callback: VTCompressionOutputCallback?
        let refcon: UnsafeMutableRawPointer?
        let output: Output
        let status: OSStatus
        let flags: VTEncodeInfoFlags
        let sample: CMSampleBuffer?

        init(
            callback: VTCompressionOutputCallback?, refcon: UnsafeMutableRawPointer?, output: Output, status: OSStatus,
            flags: VTEncodeInfoFlags, sample: CMSampleBuffer?
        ) {
            self.callback = callback
            self.refcon = refcon
            self.output = output
            self.status = status
            self.flags = flags
            self.sample = sample
        }

        func run() {
            switch output {
            case .callback(let sourceFrameRefCon):
                callback?(refcon, sourceFrameRefCon, status, flags, sample)
            case .handler(let handler):
                handler(status, flags, sample)
            }
        }
    }

    /// Calls back every sample held back, and then each encode still
    /// waiting, as dropped; the next picture starts the stream again.
    fileprivate func completeFrames() -> OSStatus {
        do {
            lock.lock()
            defer { lock.unlock() }
            guard !isInvalid else { return kVTInvalidSessionErr }
            if let encoder {
                if let samples = try? encoder.finish() { deliver(samples, from: encoder) }
                self.encoder = nil
            }
            for entry in pending {
                emit(entry, status: noErr, flags: .frameDropped, sample: nil)
            }
            pending.removeAll()
            times.removeAll()
        }
        // Waits for them, unless it's called from a callback.
        if DispatchQueue.getSpecific(key: Self.outputsKey) != true {
            outputs.sync {}
        }
        return noErr
    }

    fileprivate func prepare() -> OSStatus {
        lock.lock()
        defer { lock.unlock() }
        return isInvalid ? kVTInvalidSessionErr : noErr
    }

    fileprivate func invalidate() {
        lock.lock()
        defer { lock.unlock() }
        isInvalid = true
        encoder = nil
        converter = nil
        pending.removeAll()
        times.removeAll()
        pool = nil
    }

    /// A pool of the pixel buffers the session takes best.
    fileprivate func pixelBufferPool() -> CVPixelBufferPool? {
        lock.lock()
        defer { lock.unlock() }
        guard !isInvalid else { return nil }
        if let pool { return pool }
        var attributes = sourceAttributes
        attributes[kCVPixelBufferWidthKey as String] = width
        attributes[kCVPixelBufferHeightKey as String] = height
        if attributes[kCVPixelBufferPixelFormatTypeKey as String] == nil {
            attributes[kCVPixelBufferPixelFormatTypeKey as String] = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        }
        attributes[kCVPixelBufferBytesPerRowAlignmentKey as String] = 64
        var made: CVPixelBufferPool?
        _ = CVPixelBufferPoolCreate(nil, nil, attributes as NSDictionary, &made)
        pool = made
        return made
    }
}

extension VTCompressionSession: VTPropertySession {

    /// The keys of properties of each kind.
    private static let booleans: Set<String> = [
        kVTCompressionPropertyKey_RealTime, kVTCompressionPropertyKey_AllowFrameReordering, kVTCompressionPropertyKey_AllowTemporalCompression,
    ].reduce(into: []) { $0.insert($1 as String) }

    private static let numbers: Set<String> = [
        kVTCompressionPropertyKey_MaxKeyFrameInterval, kVTCompressionPropertyKey_MaxKeyFrameIntervalDuration,
        kVTCompressionPropertyKey_AverageBitRate, kVTCompressionPropertyKey_ExpectedFrameRate, kVTCompressionPropertyKey_Quality,
    ].reduce(into: []) { $0.insert($1 as String) }

    private static let strings: Set<String> = [
        kVTCompressionPropertyKey_ProfileLevel, kVTCompressionPropertyKey_H264EntropyMode, kVTCompressionPropertyKey_YCbCrMatrix,
        kVTCompressionPropertyKey_ColorPrimaries, kVTCompressionPropertyKey_TransferFunction,
    ].reduce(into: []) { $0.insert($1 as String) }

    /// The properties every session has, and what they may be.
    nonisolated(unsafe) static let supported: [String: Any] = {
        var properties: [String: Any] = [:]
        for key in booleans { properties[key] = describeProperty(type: kVTPropertyType_Boolean) }
        for key in numbers { properties[key] = describeProperty(type: kVTPropertyType_Number) }
        for key in strings { properties[key] = describeProperty(type: kVTPropertyType_Enumeration) }
        func names(_ key: CFString, _ values: [String]) {
            properties[key as String] = describeProperty(type: kVTPropertyType_Enumeration, values: values)
        }
        names(kVTCompressionPropertyKey_YCbCrMatrix, ["ITU_R_709_2", "ITU_R_601_4", "ITU_R_2020"])
        names(kVTCompressionPropertyKey_ColorPrimaries, ["ITU_R_709_2", "EBU_3213", "SMPTE_C", "ITU_R_2020", "P3_D65"])
        names(kVTCompressionPropertyKey_TransferFunction, [
            "ITU_R_709_2", "IEC_sRGB", "ITU_R_2020", "SMPTE_ST_2084_PQ", "ITU_R_2100_HLG",
        ])
        properties[kVTCompressionPropertyKey_DataRateLimits as String] = describeProperty()
        properties[kVTCompressionPropertyKey_MultiPassStorage as String] = describeProperty()
        properties[kVTCompressionPropertyKey_NumberOfPendingFrames as String] = describeProperty(type: kVTPropertyType_Number, isReadOnly: true)
        return properties
    }()

    func copySupportedProperties() -> (status: OSStatus, properties: [String: Any]?) {
        lock.lock()
        defer { lock.unlock() }
        return isInvalid ? (kVTInvalidSessionErr, nil) : (noErr, Self.supported)
    }

    func copyProperty(_ key: String) -> (status: OSStatus, value: CFTypeRef?) {
        lock.lock()
        defer { lock.unlock() }
        guard !isInvalid else { return (kVTInvalidSessionErr, nil) }
        if key == kVTCompressionPropertyKey_NumberOfPendingFrames as String {
            return (noErr, NSNumber(value: pending.count))
        }
        if key == kVTCompressionPropertyKey_MultiPassStorage as String { return (noErr, properties[key]) }
        if key == kVTCompressionPropertyKey_DataRateLimits as String {
            return (noErr, properties[key] ?? NSArray())
        }
        guard Self.booleans.contains(key) || Self.numbers.contains(key) || Self.strings.contains(key) else {
            return (kVTPropertyNotSupportedErr, nil)
        }
        return (noErr, properties[key])
    }

    func setProperty(_ key: String, _ value: CFTypeRef?) -> OSStatus {
        lock.lock()
        defer { lock.unlock() }
        guard !isInvalid else { return kVTInvalidSessionErr }
        if key == kVTCompressionPropertyKey_NumberOfPendingFrames as String { return kVTPropertyReadOnlyErr }
        if key == kVTCompressionPropertyKey_MultiPassStorage as String {
            guard let value = value as? VTMultiPassStorage else { return kVTPropertyNotSupportedErr }
            properties[key] = value
            passCount = 0
        } else if Self.booleans.contains(key) {
            guard let flag = boolean(value) else { return kVTPropertyNotSupportedErr }
            properties[key] = flag ? kCFBooleanTrue : kCFBooleanFalse
        } else if Self.numbers.contains(key) {
            guard let number = value as? NSNumber ?? (value as? Int).map(NSNumber.init(value:)) ?? (value as? Double).map(NSNumber.init(value:))
            else { return kVTPropertyNotSupportedErr }
            properties[key] = number
        } else if Self.strings.contains(key) {
            guard let string = value as? String ?? (value as? NSString).map({ $0 as String }) else { return kVTPropertyNotSupportedErr }
            properties[key] = string as NSString
        } else if key == kVTCompressionPropertyKey_DataRateLimits as String {
            guard let limits = value as? NSArray else { return kVTPropertyNotSupportedErr }
            properties[key] = limits
        } else {
            return kVTPropertyNotSupportedErr
        }
        return noErr
    }
}

// MARK: Functions

/// A session that encodes `width` by `height` pictures as `codecType`, to
/// `outputCallback`, or, without one, to each encode's handler:
/// `kVTCouldNotFindVideoEncoderErr` for a codec other than H.264.
@discardableResult
public func VTCompressionSessionCreate(
    allocator: CFAllocator?,
    width: Int32,
    height: Int32,
    codecType: CMVideoCodecType,
    encoderSpecification: CFDictionary?,
    imageBufferAttributes sourceImageBufferAttributes: CFDictionary?,
    compressedDataAllocator: CFAllocator?,
    outputCallback: VTCompressionOutputCallback?,
    refcon outputCallbackRefCon: UnsafeMutableRawPointer?,
    compressionSessionOut: UnsafeMutablePointer<VTCompressionSession?>
) -> OSStatus {
    compressionSessionOut.pointee = nil
    guard width > 0, height > 0 else { return kVTParameterErr }
    guard codecType == kCMVideoCodecType_H264,
          (try? VideoEncoder(settings: VideoEncoder.Settings(codec: .h264, width: 64, height: 64, timescale: 600))) != nil
    else { return kVTCouldNotFindVideoEncoderErr }
    compressionSessionOut.pointee = VTCompressionSession(
        width: Int(width), height: Int(height),
        sourceAttributes: (sourceImageBufferAttributes as? [String: Any]) ?? [:],
        callback: outputCallback, refcon: outputCallbackRefCon
    )
    return noErr
}

/// Ends a session: it encodes no more.
public func VTCompressionSessionInvalidate(_ session: VTCompressionSession) {
    session.invalidate()
}

@discardableResult
public func VTCompressionSessionGetTypeID() -> CFTypeID {
    76
}

/// Encodes a picture shown at `presentationTimeStamp` for `duration`, its
/// sample to the session's callback with `sourceFrameRefcon`.
@discardableResult
public func VTCompressionSessionEncodeFrame(
    _ session: VTCompressionSession,
    imageBuffer: CVImageBuffer,
    presentationTimeStamp: CMTime,
    duration: CMTime,
    frameProperties: CFDictionary?,
    sourceFrameRefcon: UnsafeMutableRawPointer?,
    infoFlagsOut: UnsafeMutablePointer<VTEncodeInfoFlags>?
) -> OSStatus {
    session.encode(
        imageBuffer, presentationTime: presentationTimeStamp, duration: duration, frameProperties: frameProperties,
        output: .callback(sourceFrameRefCon: sourceFrameRefcon), infoFlagsOut: infoFlagsOut
    )
}

/// Encodes a picture, its sample to `outputHandler`, in a session made
/// without a callback.
@discardableResult
public func VTCompressionSessionEncodeFrame(
    _ session: VTCompressionSession,
    imageBuffer: CVImageBuffer,
    presentationTimeStamp: CMTime,
    duration: CMTime,
    frameProperties: CFDictionary?,
    infoFlagsOut: UnsafeMutablePointer<VTEncodeInfoFlags>?,
    outputHandler: @escaping VTCompressionOutputHandler
) -> OSStatus {
    session.encode(
        imageBuffer, presentationTime: presentationTimeStamp, duration: duration, frameProperties: frameProperties,
        output: .handler(outputHandler), infoFlagsOut: infoFlagsOut
    )
}

/// Encodes pictures that go together, such as two eyes', in a session made
/// without a callback. H.264, all there is here, has no way to keep them:
/// `outputHandler` is given the error Apple's encoder of it gives.
@discardableResult
public func VTCompressionSessionEncodeMultiImageFrame(
    _ session: VTCompressionSession,
    taggedBuffers: [CMTaggedBuffer],
    presentationTimeStamp: CMTime,
    duration: CMTime,
    frameProperties: CFDictionary?,
    infoFlagsOut: UnsafeMutablePointer<VTEncodeInfoFlags>?,
    outputHandler: @escaping VTCompressionOutputHandler
) -> OSStatus {
    session.encode(taggedBuffers, handler: outputHandler, infoFlagsOut: infoFlagsOut)
}

/// Whether two eyes' pictures can be encoded as one HEVC stream: not here.
@discardableResult
public func VTIsStereoMVHEVCEncodeSupported() -> Bool {
    false
}

/// Begins a pass over the pictures, in a session with a
/// `MultiPassStorage`; each ends with `VTCompressionSessionEndPass`. With
/// an average bit rate, a pass spends it by what the one before learnt.
@discardableResult
public func VTCompressionSessionBeginPass(
    _ session: VTCompressionSession,
    flags beginPassFlags: VTCompressionSessionOptionFlags,
    _ reserved: UnsafeMutablePointer<UInt32>?
) -> OSStatus {
    session.beginPass(isFinal: beginPassFlags.contains(.beginFinalPass))
}

/// Ends a pass, and says whether another would do better.
@discardableResult
public func VTCompressionSessionEndPass(
    _ session: VTCompressionSession,
    furtherPassesRequestedOut: UnsafeMutablePointer<DarwinBoolean>?,
    _ reserved: UnsafeMutablePointer<UInt32>?
) -> OSStatus {
    session.endPass(furtherPassesRequestedOut)
}

/// The times whose pictures the next pass wants, which the session keeps
/// until the pass after it ends.
@discardableResult
public func VTCompressionSessionGetTimeRangesForNextPass(
    _ session: VTCompressionSession,
    timeRangeCountOut: UnsafeMutablePointer<CMItemCount>,
    timeRangeArrayOut: UnsafeMutablePointer<UnsafePointer<CMTimeRange>?>
) -> OSStatus {
    let (status, ranges) = session.timeRangesForNextPass()
    timeRangeCountOut.pointee = ranges.count
    timeRangeArrayOut.pointee = ranges.baseAddress
    return status
}

/// Gives every sample held back, and waits for them to be called back.
/// Here it gives them all, whatever the time.
@discardableResult
public func VTCompressionSessionCompleteFrames(_ session: VTCompressionSession, untilPresentationTimeStamp completeUntilPresentationTimeStamp: CMTime) -> OSStatus {
    session.completeFrames()
}

/// Readies the session for its first picture.
@discardableResult
public func VTCompressionSessionPrepareToEncodeFrames(_ session: VTCompressionSession) -> OSStatus {
    session.prepare()
}

/// A pool of the pixel buffers the session takes best: bi-planar 4:2:0 in
/// video range at its size, or the format its attributes ask for.
@discardableResult
public func VTCompressionSessionGetPixelBufferPool(_ session: VTCompressionSession) -> CVPixelBufferPool? {
    session.pixelBufferPool()
}

// MARK: Helpers

/// libx264's name for an H.264 profile of Apple's.
private func x264Profile(_ profileLevel: String) -> String? {
    if profileLevel.hasPrefix("H264_Baseline") || profileLevel.hasPrefix("H264_ConstrainedBaseline") { return "baseline" }
    if profileLevel.hasPrefix("H264_Main") || profileLevel.hasPrefix("H264_Extended") { return "main" }
    if profileLevel.hasPrefix("H264_High") || profileLevel.hasPrefix("H264_ConstrainedHigh") { return "high" }
    return nil
}

extension MatrixCoefficients {
    /// Apple's name for the matrix.
    var attachment: String? {
        switch self {
        case .bt709: "ITU_R_709_2"
        case .smpte170M, .bt470BG: "ITU_R_601_4"
        case .bt2020NonConstant: "ITU_R_2020"
        default: nil
        }
    }
}

extension ColorPrimaries {
    /// Apple's name for the primaries.
    var attachment: String? {
        switch self {
        case .bt709: "ITU_R_709_2"
        case .smpte170M: "SMPTE_C"
        case .bt470BG: "EBU_3213"
        case .bt2020: "ITU_R_2020"
        case .p3D65: "P3_D65"
        default: nil
        }
    }
}

extension TransferFunction {
    /// Apple's name for the transfer function.
    var attachment: String? {
        switch self {
        case .bt709, .smpte170M: "ITU_R_709_2"
        case .sRGB: "IEC_sRGB"
        case .pq: "SMPTE_ST_2084_PQ"
        case .hlg: "ITU_R_2100_HLG"
        case .linear: "Linear"
        case .bt2020TenBit: "ITU_R_2020"
        default: nil
        }
    }
}
