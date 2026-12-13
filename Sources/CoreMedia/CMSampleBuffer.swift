/// When a sample shows, when it decodes, and how long it lasts.
public struct CMSampleTimingInfo: Sendable {

    public var duration: CMTime

    public var presentationTimeStamp: CMTime

    public var decodeTimeStamp: CMTime

    /// Every time invalid.
    public init() {
        self.init(duration: .invalid, presentationTimeStamp: .invalid, decodeTimeStamp: .invalid)
    }

    public init(duration: CMTime, presentationTimeStamp: CMTime, decodeTimeStamp: CMTime) {
        self.duration = duration
        self.presentationTimeStamp = presentationTimeStamp
        self.decodeTimeStamp = decodeTimeStamp
    }

    /// Every time invalid.
    public static let invalid = CMSampleTimingInfo()
}

public typealias CMItemCount = Int

public typealias CMItemIndex = Int

/// What makes a buffer's data ready. Apple's is a C function; here, where
/// a buffer is a Swift class, it's a Swift one, which the same functions
/// and non-capturing closures convert to.
public typealias CMSampleBufferMakeDataReadyCallback = (CMSampleBuffer, UnsafeMutableRawPointer?) -> OSStatus

/// Samples of a track: their bytes in a block buffer, or a picture in an
/// image buffer; what they are; when each shows and decodes; and how big
/// each is.
///
/// Timings and sizes are given one for each sample, or one for all of
/// them, or not at all. Its presentation time is the earliest of its
/// samples', and its duration theirs together.
public final class CMSampleBuffer: @unchecked Sendable {

    private let lock = NSLock()

    private var data: CMBlockBuffer?

    let image: CVImageBuffer?

    let format: CMFormatDescription?

    let count: Int

    let timings: [CMSampleTimingInfo]

    let sizes: [Int]

    private var ready: Bool

    private var failure: OSStatus?

    private var valid = true

    private let makeReady: (callback: CMSampleBufferMakeDataReadyCallback, refcon: UInt)?

    /// Each sample's attachments, once they're asked for.
    private var perSample: [[String: Any]]?

    init(
        data: CMBlockBuffer?,
        image: CVImageBuffer?,
        format: CMFormatDescription?,
        count: Int,
        timings: [CMSampleTimingInfo],
        sizes: [Int],
        ready: Bool,
        makeReady: (CMSampleBufferMakeDataReadyCallback, UnsafeMutableRawPointer?)?,
        attachments: [[String: Any]]? = nil
    ) {
        self.data = data
        self.image = image
        self.format = format
        self.count = count
        self.timings = timings
        self.sizes = sizes
        self.ready = ready
        self.makeReady = makeReady.map { ($0.0, UInt(bitPattern: $0.1)) }
        self.perSample = attachments
    }

    /// Whether it hasn't been invalidated.
    public var isValid: Bool { lock.withLock { valid } }

    /// The samples' bytes, if they're bytes.
    public var dataBuffer: CMBlockBuffer? { lock.withLock { data } }

    // MARK: Timing

    /// Sample `index`'s timing, from its own or from the one for all.
    func timing(at index: Int) -> CMSampleTimingInfo? {
        if timings.count == count, timings.indices.contains(index) { return timings[index] }
        guard timings.count == 1, index >= 0, index < max(count, 1) else { return nil }
        let first = timings[0]
        guard index > 0 else { return first }
        let offset = first.duration * Int64(index)
        return CMSampleTimingInfo(
            duration: first.duration,
            presentationTimeStamp: first.presentationTimeStamp + offset,
            decodeTimeStamp: first.decodeTimeStamp.isValid ? first.decodeTimeStamp + offset : .invalid
        )
    }

    /// The earliest sample's presentation time.
    var presentationTime: CMTime {
        guard isValid, !timings.isEmpty else { return .invalid }
        if timings.count == 1 { return timings[0].presentationTimeStamp }
        return timings.map(\.presentationTimeStamp).filter(\.isValid).min() ?? .invalid
    }

    /// The first sample's decode time.
    var decodeTime: CMTime {
        guard isValid, let first = timings.first else { return .invalid }
        return first.decodeTimeStamp
    }

    /// The samples' durations together.
    public var duration: CMTime {
        guard isValid, !timings.isEmpty else { return .invalid }
        if timings.count == 1 { return timings[0].duration * Int64(max(count, 1)) }
        return timings.dropFirst().reduce(timings[0].duration) { $0 + $1.duration }
    }

    // MARK: Sizes

    func size(at index: Int) -> Int {
        guard isValid, index >= 0, index < count else { return 0 }
        if sizes.count == 1 { return sizes[0] }
        return sizes.indices.contains(index) ? sizes[index] : 0
    }

    var totalSize: Int {
        guard isValid else { return 0 }
        if let image { return CVPixelBufferGetDataSize(image) }
        if sizes.count == 1 { return sizes[0] * count }
        return sizes.reduce(0, +)
    }

    // MARK: Readiness

    var isReady: Bool { lock.withLock { ready } }

    var failedStatus: OSStatus? { lock.withLock { failure } }

    func setReady() {
        lock.withLock { ready = true }
    }

    func setFailed(_ status: OSStatus) {
        lock.withLock { failure = status }
    }

    func prepareData() -> OSStatus {
        if isReady { return noErr }
        if let failure = failedStatus { return failure }
        guard let makeReady else { return kCMSampleBufferError_BufferNotReady }
        let status = makeReady.callback(self, UnsafeMutableRawPointer(bitPattern: makeReady.refcon))
        if status == noErr { setReady() } else { setFailed(status) }
        return status
    }

    func attach(data buffer: CMBlockBuffer) -> OSStatus {
        lock.withLock {
            guard data == nil, image == nil else { return kCMSampleBufferError_AlreadyHasDataBuffer }
            data = buffer
            return noErr
        }
    }

    func markInvalid() -> OSStatus {
        lock.withLock {
            guard valid else { return kCMSampleBufferError_Invalidated }
            valid = false
            return noErr
        }
    }

    // MARK: Attachments

    /// Each sample's attachments, made empty if they weren't yet when
    /// `create` is true.
    func sampleAttachments(create: Bool) -> [[String: Any]]? {
        lock.withLock {
            if perSample == nil, create { perSample = Array(repeating: [:], count: max(count, 1)) }
            return perSample
        }
    }

    func sampleAttachment(_ key: String, at index: Int) -> Any? {
        lock.withLock { perSample.flatMap { $0.indices.contains(index) ? $0[index][key] : nil } }
    }

    func setSampleAttachment(_ key: String, _ value: Any?, at index: Int) {
        lock.withLock {
            if perSample == nil { perSample = Array(repeating: [:], count: max(count, 1)) }
            guard perSample!.indices.contains(index) else { return }
            perSample![index][key] = value
        }
    }
}

// MARK: - Making

/// Checks that timings and sizes are given one for each sample, one for
/// all, or none.
private func check(count: Int, timingCount: Int, timings: UnsafePointer<CMSampleTimingInfo>?, sizeCount: Int, sizes: UnsafePointer<Int>?) -> OSStatus {
    guard count >= 0 else { return kCMSampleBufferError_InvalidEntryCount }
    guard [0, 1, count].contains(timingCount), [0, 1, count].contains(sizeCount) else { return kCMSampleBufferError_InvalidEntryCount }
    guard timingCount == 0 || timings != nil, sizeCount == 0 || sizes != nil else { return kCMSampleBufferError_RequiredParameterMissing }
    return noErr
}

/// Samples of bytes, or none: a marker carrying only timing.
public func CMSampleBufferCreate(
    allocator: CFAllocator?,
    dataBuffer: CMBlockBuffer?,
    dataReady: Bool,
    makeDataReadyCallback: CMSampleBufferMakeDataReadyCallback?,
    refcon makeDataReadyRefcon: UnsafeMutableRawPointer?,
    formatDescription: CMFormatDescription?,
    sampleCount numSamples: CMItemCount,
    sampleTimingEntryCount numSampleTimingEntries: CMItemCount,
    sampleTimingArray: UnsafePointer<CMSampleTimingInfo>?,
    sampleSizeEntryCount numSampleSizeEntries: CMItemCount,
    sampleSizeArray: UnsafePointer<Int>?,
    sampleBufferOut: UnsafeMutablePointer<CMSampleBuffer?>
) -> OSStatus {
    let status = check(
        count: numSamples, timingCount: numSampleTimingEntries, timings: sampleTimingArray,
        sizeCount: numSampleSizeEntries, sizes: sampleSizeArray
    )
    guard status == noErr else { return status }
    sampleBufferOut.pointee = CMSampleBuffer(
        data: dataBuffer,
        image: nil,
        format: formatDescription,
        count: numSamples,
        timings: Array(UnsafeBufferPointer(start: sampleTimingArray, count: numSampleTimingEntries)),
        sizes: Array(UnsafeBufferPointer(start: sampleSizeArray, count: numSampleSizeEntries)),
        ready: dataReady,
        makeReady: makeDataReadyCallback.map { ($0, makeDataReadyRefcon) }
    )
    return noErr
}

/// Samples of bytes that are there now.
public func CMSampleBufferCreateReady(
    allocator: CFAllocator?,
    dataBuffer: CMBlockBuffer?,
    formatDescription: CMFormatDescription?,
    sampleCount numSamples: CMItemCount,
    sampleTimingEntryCount numSampleTimingEntries: CMItemCount,
    sampleTimingArray: UnsafePointer<CMSampleTimingInfo>?,
    sampleSizeEntryCount numSampleSizeEntries: CMItemCount,
    sampleSizeArray: UnsafePointer<Int>?,
    sampleBufferOut: UnsafeMutablePointer<CMSampleBuffer?>
) -> OSStatus {
    CMSampleBufferCreate(
        allocator: allocator, dataBuffer: dataBuffer, dataReady: true, makeDataReadyCallback: nil, refcon: nil,
        formatDescription: formatDescription, sampleCount: numSamples, sampleTimingEntryCount: numSampleTimingEntries,
        sampleTimingArray: sampleTimingArray, sampleSizeEntryCount: numSampleSizeEntries, sampleSizeArray: sampleSizeArray,
        sampleBufferOut: sampleBufferOut
    )
}

/// A picture, which the description must match.
public func CMSampleBufferCreateForImageBuffer(
    allocator: CFAllocator?,
    imageBuffer: CVImageBuffer,
    dataReady: Bool,
    makeDataReadyCallback: CMSampleBufferMakeDataReadyCallback?,
    refcon makeDataReadyRefcon: UnsafeMutableRawPointer?,
    formatDescription: CMVideoFormatDescription,
    sampleTiming: UnsafePointer<CMSampleTimingInfo>,
    sampleBufferOut: UnsafeMutablePointer<CMSampleBuffer?>
) -> OSStatus {
    guard CMVideoFormatDescriptionMatchesImageBuffer(formatDescription, imageBuffer: imageBuffer) else {
        return kCMSampleBufferError_InvalidMediaFormat
    }
    sampleBufferOut.pointee = CMSampleBuffer(
        data: nil,
        image: imageBuffer,
        format: formatDescription,
        count: 1,
        timings: [sampleTiming.pointee],
        sizes: [],
        ready: dataReady,
        makeReady: makeDataReadyCallback.map { ($0, makeDataReadyRefcon) }
    )
    return noErr
}

/// A picture that is there now, which the description must match.
public func CMSampleBufferCreateReadyWithImageBuffer(
    allocator: CFAllocator?,
    imageBuffer: CVImageBuffer,
    formatDescription: CMVideoFormatDescription,
    sampleTiming: UnsafePointer<CMSampleTimingInfo>,
    sampleBufferOut: UnsafeMutablePointer<CMSampleBuffer?>
) -> OSStatus {
    CMSampleBufferCreateForImageBuffer(
        allocator: allocator, imageBuffer: imageBuffer, dataReady: true, makeDataReadyCallback: nil, refcon: nil,
        formatDescription: formatDescription, sampleTiming: sampleTiming, sampleBufferOut: sampleBufferOut
    )
}

/// Audio from `presentationTimeStamp`: `sampleCount` frames of linear PCM,
/// or `sampleCount` packets of coded audio where the packet descriptions
/// say.
public func CMAudioSampleBufferCreateWithPacketDescriptions(
    allocator: CFAllocator?,
    dataBuffer: CMBlockBuffer?,
    dataReady: Bool,
    makeDataReadyCallback: CMSampleBufferMakeDataReadyCallback?,
    refcon makeDataReadyRefcon: UnsafeMutableRawPointer?,
    formatDescription: CMAudioFormatDescription,
    sampleCount numSamples: CMItemCount,
    presentationTimeStamp: CMTime,
    packetDescriptions: UnsafePointer<AudioStreamPacketDescription>?,
    sampleBufferOut: UnsafeMutablePointer<CMSampleBuffer?>
) -> OSStatus {
    guard let description = formatDescription.audioStreamBasicDescription, description.mSampleRate > 0 else {
        return kCMSampleBufferError_InvalidMediaFormat
    }
    guard numSamples > 0 else { return kCMSampleBufferError_InvalidEntryCount }
    let rate = Int32(description.mSampleRate.rounded())
    var timings: [CMSampleTimingInfo]
    var sizes: [Int]
    if let packetDescriptions {
        let packets = UnsafeBufferPointer(start: packetDescriptions, count: numSamples)
        sizes = packets.map { Int($0.mDataByteSize) }
        let frames = packets.map { Int64($0.mVariableFramesInPacket != 0 ? $0.mVariableFramesInPacket : description.mFramesPerPacket) }
        if Set(frames).count == 1 {
            timings = [CMSampleTimingInfo(duration: CMTime(value: frames[0], timescale: rate), presentationTimeStamp: presentationTimeStamp, decodeTimeStamp: .invalid)]
        } else {
            var time = presentationTimeStamp
            timings = frames.map { frames in
                defer { time = time + CMTime(value: frames, timescale: rate) }
                return CMSampleTimingInfo(duration: CMTime(value: frames, timescale: rate), presentationTimeStamp: time, decodeTimeStamp: .invalid)
            }
        }
    } else {
        guard description.mFormatID == kAudioFormatLinearPCM, description.mBytesPerFrame > 0 else {
            return kCMSampleBufferError_RequiredParameterMissing
        }
        sizes = [Int(description.mBytesPerFrame)]
        timings = [CMSampleTimingInfo(duration: CMTime(value: 1, timescale: rate), presentationTimeStamp: presentationTimeStamp, decodeTimeStamp: .invalid)]
    }
    sampleBufferOut.pointee = CMSampleBuffer(
        data: dataBuffer,
        image: nil,
        format: formatDescription,
        count: numSamples,
        timings: timings,
        sizes: sizes,
        ready: dataReady,
        makeReady: makeDataReadyCallback.map { ($0, makeDataReadyRefcon) }
    )
    return noErr
}

/// Audio that is there now.
public func CMAudioSampleBufferCreateReadyWithPacketDescriptions(
    allocator: CFAllocator?,
    dataBuffer: CMBlockBuffer,
    formatDescription: CMAudioFormatDescription,
    sampleCount numSamples: CMItemCount,
    presentationTimeStamp: CMTime,
    packetDescriptions: UnsafePointer<AudioStreamPacketDescription>?,
    sampleBufferOut: UnsafeMutablePointer<CMSampleBuffer?>
) -> OSStatus {
    CMAudioSampleBufferCreateWithPacketDescriptions(
        allocator: allocator, dataBuffer: dataBuffer, dataReady: true, makeDataReadyCallback: nil, refcon: nil,
        formatDescription: formatDescription, sampleCount: numSamples, presentationTimeStamp: presentationTimeStamp,
        packetDescriptions: packetDescriptions, sampleBufferOut: sampleBufferOut
    )
}

/// Another sample buffer, sharing its bytes or picture.
public func CMSampleBufferCreateCopy(
    allocator: CFAllocator?,
    sampleBuffer sbuf: CMSampleBuffer,
    sampleBufferOut: UnsafeMutablePointer<CMSampleBuffer?>
) -> OSStatus {
    guard sbuf.isValid else { return kCMSampleBufferError_Invalidated }
    sampleBufferOut.pointee = CMSampleBuffer(
        data: sbuf.dataBuffer, image: sbuf.image, format: sbuf.format, count: sbuf.count, timings: sbuf.timings,
        sizes: sbuf.sizes, ready: sbuf.isReady, makeReady: nil, attachments: sbuf.sampleAttachments(create: false)
    )
    return noErr
}

/// Another sample buffer with other timings, sharing its bytes or picture.
public func CMSampleBufferCreateCopyWithNewTiming(
    allocator: CFAllocator?,
    sampleBuffer originalSBuf: CMSampleBuffer,
    sampleTimingEntryCount numSampleTimingEntries: CMItemCount,
    sampleTimingArray: UnsafePointer<CMSampleTimingInfo>?,
    sampleBufferOut: UnsafeMutablePointer<CMSampleBuffer?>
) -> OSStatus {
    guard originalSBuf.isValid else { return kCMSampleBufferError_Invalidated }
    let status = check(
        count: originalSBuf.count, timingCount: numSampleTimingEntries, timings: sampleTimingArray, sizeCount: 0, sizes: nil
    )
    guard status == noErr else { return status }
    sampleBufferOut.pointee = CMSampleBuffer(
        data: originalSBuf.dataBuffer, image: originalSBuf.image, format: originalSBuf.format, count: originalSBuf.count,
        timings: Array(UnsafeBufferPointer(start: sampleTimingArray, count: numSampleTimingEntries)),
        sizes: originalSBuf.sizes, ready: originalSBuf.isReady, makeReady: nil,
        attachments: originalSBuf.sampleAttachments(create: false)
    )
    return noErr
}

/// Some of a buffer's samples, sharing their bytes.
public func CMSampleBufferCopySampleBufferForRange(
    allocator: CFAllocator?,
    sampleBuffer sbuf: CMSampleBuffer,
    sampleRange: CFRange,
    sampleBufferOut: UnsafeMutablePointer<CMSampleBuffer?>
) -> OSStatus {
    guard sbuf.isValid else { return kCMSampleBufferError_Invalidated }
    let range = sampleRange.location..<sampleRange.location + sampleRange.length
    guard range.lowerBound >= 0, range.upperBound <= sbuf.count, !range.isEmpty else { return kCMSampleBufferError_SampleIndexOutOfRange }
    guard sbuf.image == nil else { return kCMSampleBufferError_CannotSubdivide }
    var data: CMBlockBuffer?
    if let whole = sbuf.dataBuffer {
        guard !sbuf.sizes.isEmpty else { return kCMSampleBufferError_BufferHasNoSampleSizes }
        let offset = (0..<range.lowerBound).reduce(0) { $0 + sbuf.size(at: $1) }
        let length = range.reduce(0) { $0 + sbuf.size(at: $1) }
        if length > 0 {
            let status = CMBlockBufferCreateWithBufferReference(
                allocator: nil, referenceBuffer: whole, offsetToData: offset, dataLength: length, flags: 0, blockBufferOut: &data
            )
            guard status == noErr else { return status }
        }
    }
    let timings: [CMSampleTimingInfo] = sbuf.timings.count == 1 ? [sbuf.timing(at: range.lowerBound)!] : range.compactMap(sbuf.timing)
    let sizes = sbuf.sizes.count == 1 ? sbuf.sizes : sbuf.sizes.isEmpty ? [] : Array(sbuf.sizes[range])
    let attachments = sbuf.sampleAttachments(create: false).map { Array($0[range]) }
    sampleBufferOut.pointee = CMSampleBuffer(
        data: data, image: nil, format: sbuf.format, count: range.count, timings: sbuf.timings.isEmpty ? [] : timings,
        sizes: sizes, ready: sbuf.isReady, makeReady: nil, attachments: attachments
    )
    return noErr
}

// MARK: - Reading

public func CMSampleBufferGetDataBuffer(_ sbuf: CMSampleBuffer) -> CMBlockBuffer? {
    sbuf.dataBuffer
}

public func CMSampleBufferGetImageBuffer(_ sbuf: CMSampleBuffer) -> CVImageBuffer? {
    sbuf.image
}

public func CMSampleBufferGetFormatDescription(_ sbuf: CMSampleBuffer) -> CMFormatDescription? {
    sbuf.format
}

/// The samples; 0 once the buffer is invalidated.
public func CMSampleBufferGetNumSamples(_ sbuf: CMSampleBuffer) -> CMItemCount {
    sbuf.isValid ? sbuf.count : 0
}

/// The earliest of the samples' presentation times.
public func CMSampleBufferGetPresentationTimeStamp(_ sbuf: CMSampleBuffer) -> CMTime {
    sbuf.presentationTime
}

/// The first sample's decode time.
public func CMSampleBufferGetDecodeTimeStamp(_ sbuf: CMSampleBuffer) -> CMTime {
    sbuf.decodeTime
}

/// The samples' durations together.
public func CMSampleBufferGetDuration(_ sbuf: CMSampleBuffer) -> CMTime {
    sbuf.duration
}

/// When the samples are output: when they present, as nothing trims them.
public func CMSampleBufferGetOutputPresentationTimeStamp(_ sbuf: CMSampleBuffer) -> CMTime {
    sbuf.presentationTime
}

public func CMSampleBufferGetOutputDecodeTimeStamp(_ sbuf: CMSampleBuffer) -> CMTime {
    sbuf.decodeTime
}

public func CMSampleBufferGetOutputDuration(_ sbuf: CMSampleBuffer) -> CMTime {
    sbuf.duration
}

/// Sample `sampleIndex`'s timing.
public func CMSampleBufferGetSampleTimingInfo(
    _ sbuf: CMSampleBuffer,
    at sampleIndex: CMItemIndex,
    timingInfoOut: UnsafeMutablePointer<CMSampleTimingInfo>
) -> OSStatus {
    guard sbuf.isValid else { return kCMSampleBufferError_Invalidated }
    guard !sbuf.timings.isEmpty else { return kCMSampleBufferError_BufferHasNoSampleTimingInfo }
    guard let timing = sbuf.timing(at: sampleIndex) else { return kCMSampleBufferError_SampleIndexOutOfRange }
    timingInfoOut.pointee = timing
    return noErr
}

/// The timings as given, one for each sample or one for all: how many in
/// `entriesNeededOut`, and themselves in `timingArrayOut` if it has room.
public func CMSampleBufferGetSampleTimingInfoArray(
    _ sbuf: CMSampleBuffer,
    entryCount: CMItemCount,
    arrayToFill timingArrayOut: UnsafeMutablePointer<CMSampleTimingInfo>?,
    entriesNeededOut timingArrayEntriesNeededOut: UnsafeMutablePointer<CMItemCount>?
) -> OSStatus {
    guard sbuf.isValid else { return kCMSampleBufferError_Invalidated }
    guard !sbuf.timings.isEmpty else { return kCMSampleBufferError_BufferHasNoSampleTimingInfo }
    return fill(sbuf.timings, entryCount, timingArrayOut, timingArrayEntriesNeededOut)
}

public func CMSampleBufferGetOutputSampleTimingInfoArray(
    _ sbuf: CMSampleBuffer,
    entryCount timingArrayEntries: CMItemCount,
    arrayToFill timingArrayOut: UnsafeMutablePointer<CMSampleTimingInfo>?,
    entriesNeededOut timingArrayEntriesNeededOut: UnsafeMutablePointer<CMItemCount>?
) -> OSStatus {
    CMSampleBufferGetSampleTimingInfoArray(
        sbuf, entryCount: timingArrayEntries, arrayToFill: timingArrayOut, entriesNeededOut: timingArrayEntriesNeededOut
    )
}

/// The sizes as given, one for each sample or one for all.
public func CMSampleBufferGetSampleSizeArray(
    _ sbuf: CMSampleBuffer,
    entryCount: CMItemCount,
    arrayToFill sizeArrayOut: UnsafeMutablePointer<Int>?,
    entriesNeededOut sizeArrayEntriesNeededOut: UnsafeMutablePointer<CMItemCount>?
) -> OSStatus {
    guard sbuf.isValid else { return kCMSampleBufferError_Invalidated }
    guard !sbuf.sizes.isEmpty else { return kCMSampleBufferError_BufferHasNoSampleSizes }
    return fill(sbuf.sizes, entryCount, sizeArrayOut, sizeArrayEntriesNeededOut)
}

private func fill<Element>(_ elements: [Element], _ capacity: Int, _ out: UnsafeMutablePointer<Element>?, _ needed: UnsafeMutablePointer<CMItemCount>?) -> OSStatus {
    needed?.pointee = elements.count
    guard let out else { return noErr }
    guard capacity >= elements.count else { return kCMSampleBufferError_ArrayTooSmall }
    out.update(from: elements, count: elements.count)
    return noErr
}

/// Sample `sampleIndex`'s size in bytes; 0 for one out of range, or a
/// buffer without sizes.
public func CMSampleBufferGetSampleSize(_ sbuf: CMSampleBuffer, at sampleIndex: CMItemIndex) -> Int {
    sbuf.size(at: sampleIndex)
}

/// The samples' sizes together; for a picture, its pixels' bytes.
public func CMSampleBufferGetTotalSampleSize(_ sbuf: CMSampleBuffer) -> Int {
    sbuf.totalSize
}

public func CMSampleBufferIsValid(_ sbuf: CMSampleBuffer) -> Bool {
    sbuf.isValid
}

/// Marks the buffer invalid: it has no samples, and no times.
public func CMSampleBufferInvalidate(_ sbuf: CMSampleBuffer) -> OSStatus {
    sbuf.markInvalid()
}

// MARK: - Readiness

public func CMSampleBufferDataIsReady(_ sbuf: CMSampleBuffer) -> Bool {
    sbuf.isReady
}

public func CMSampleBufferSetDataReady(_ sbuf: CMSampleBuffer) -> OSStatus {
    sbuf.setReady()
    return noErr
}

/// Calls the buffer's callback to make its data ready, if it isn't.
public func CMSampleBufferMakeDataReady(_ sbuf: CMSampleBuffer) -> OSStatus {
    sbuf.prepareData()
}

public func CMSampleBufferSetDataFailed(_ sbuf: CMSampleBuffer, status: OSStatus) -> OSStatus {
    sbuf.setFailed(status)
    return noErr
}

public func CMSampleBufferHasDataFailed(_ sbuf: CMSampleBuffer, statusOut: UnsafeMutablePointer<OSStatus>?) -> Bool {
    guard let status = sbuf.failedStatus else { return false }
    statusOut?.pointee = status
    return true
}

/// Gives a buffer made without bytes its bytes.
public func CMSampleBufferSetDataBuffer(_ sbuf: CMSampleBuffer, _ dataBuffer: CMBlockBuffer) -> OSStatus {
    sbuf.attach(data: dataBuffer)
}

// MARK: - Attachments

/// Each sample's attachments, made empty if `createIfNecessary`; nil if
/// there are none yet. A copy: on Linux an array's dictionaries can't be
/// changed in place, so attachments are set through `sampleAttachments`.
public func CMSampleBufferGetSampleAttachmentsArray(_ sbuf: CMSampleBuffer, createIfNecessary: Bool) -> CFArray? {
    guard let attachments = sbuf.sampleAttachments(create: createIfNecessary) else { return nil }
    return NSArray(array: attachments.map { NSMutableDictionary(dictionary: $0) })
}

public nonisolated(unsafe) let kCMSampleAttachmentKey_NotSync: CFString = "NotSync"
public nonisolated(unsafe) let kCMSampleAttachmentKey_PartialSync: CFString = "PartialSync"
public nonisolated(unsafe) let kCMSampleAttachmentKey_HasRedundantCoding: CFString = "HasRedundantCoding"
public nonisolated(unsafe) let kCMSampleAttachmentKey_IsDependedOnByOthers: CFString = "IsDependedOnByOthers"
public nonisolated(unsafe) let kCMSampleAttachmentKey_DependsOnOthers: CFString = "DependsOnOthers"
public nonisolated(unsafe) let kCMSampleAttachmentKey_EarlierDisplayTimesAllowed: CFString = "EarlierDisplayTimesAllowed"
public nonisolated(unsafe) let kCMSampleAttachmentKey_DisplayImmediately: CFString = "DisplayImmediately"
public nonisolated(unsafe) let kCMSampleAttachmentKey_DoNotDisplay: CFString = "DoNotDisplay"

public nonisolated(unsafe) let kCMSampleBufferAttachmentKey_ResetDecoderBeforeDecoding: CFString = "ResetDecoderBeforeDecoding"
public nonisolated(unsafe) let kCMSampleBufferAttachmentKey_DrainAfterDecoding: CFString = "DrainAfterDecoding"
public nonisolated(unsafe) let kCMSampleBufferAttachmentKey_TrimDurationAtStart: CFString = "TrimDurationAtStart"
public nonisolated(unsafe) let kCMSampleBufferAttachmentKey_TrimDurationAtEnd: CFString = "TrimDurationAtEnd"

// MARK: - Errors

public let kCMSampleBufferError_AllocationFailed: OSStatus = -12730
public let kCMSampleBufferError_RequiredParameterMissing: OSStatus = -12731
public let kCMSampleBufferError_AlreadyHasDataBuffer: OSStatus = -12732
public let kCMSampleBufferError_BufferNotReady: OSStatus = -12733
public let kCMSampleBufferError_SampleIndexOutOfRange: OSStatus = -12734
public let kCMSampleBufferError_BufferHasNoSampleSizes: OSStatus = -12735
public let kCMSampleBufferError_BufferHasNoSampleTimingInfo: OSStatus = -12736
public let kCMSampleBufferError_ArrayTooSmall: OSStatus = -12737
public let kCMSampleBufferError_InvalidEntryCount: OSStatus = -12738
public let kCMSampleBufferError_CannotSubdivide: OSStatus = -12739
public let kCMSampleBufferError_SampleTimingInfoInvalid: OSStatus = -12740
public let kCMSampleBufferError_InvalidMediaTypeForOperation: OSStatus = -12741
public let kCMSampleBufferError_InvalidSampleData: OSStatus = -12742
public let kCMSampleBufferError_InvalidMediaFormat: OSStatus = -12743
public let kCMSampleBufferError_Invalidated: OSStatus = -12744
public let kCMSampleBufferError_DataFailed: OSStatus = -16750
public let kCMSampleBufferError_DataCanceled: OSStatus = -16751

// MARK: - Swift

extension CMSampleBuffer {

    /// The errors the buffer's methods throw: an `NSError` in
    /// `NSOSStatusErrorDomain` with the status as its code.
    public struct Error: Sendable {
        public static var allocationFailed: NSError { status(kCMSampleBufferError_AllocationFailed) }
        public static var requiredParameterMissing: NSError { status(kCMSampleBufferError_RequiredParameterMissing) }
        public static var alreadyHasDataBuffer: NSError { status(kCMSampleBufferError_AlreadyHasDataBuffer) }
        public static var bufferNotReady: NSError { status(kCMSampleBufferError_BufferNotReady) }
        public static var sampleIndexOutOfRange: NSError { status(kCMSampleBufferError_SampleIndexOutOfRange) }
        public static var bufferHasNoSampleSizes: NSError { status(kCMSampleBufferError_BufferHasNoSampleSizes) }
        public static var bufferHasNoSampleTimingInfo: NSError { status(kCMSampleBufferError_BufferHasNoSampleTimingInfo) }
        public static var arrayTooSmall: NSError { status(kCMSampleBufferError_ArrayTooSmall) }
        public static var invalidEntryCount: NSError { status(kCMSampleBufferError_InvalidEntryCount) }
        public static var cannotSubdivide: NSError { status(kCMSampleBufferError_CannotSubdivide) }
        public static var sampleTimingInfoInvalid: NSError { status(kCMSampleBufferError_SampleTimingInfoInvalid) }
        public static var invalidMediaTypeForOperation: NSError { status(kCMSampleBufferError_InvalidMediaTypeForOperation) }
        public static var invalidSampleData: NSError { status(kCMSampleBufferError_InvalidSampleData) }
        public static var invalidMediaFormat: NSError { status(kCMSampleBufferError_InvalidMediaFormat) }
        public static var invalidated: NSError { status(kCMSampleBufferError_Invalidated) }
        public static var dataFailed: NSError { status(kCMSampleBufferError_DataFailed) }
        public static var dataCanceled: NSError { status(kCMSampleBufferError_DataCanceled) }

        static func status(_ status: OSStatus) -> NSError {
            NSError(domain: NSOSStatusErrorDomain, code: Int(status))
        }
    }

    public enum DataReadiness: Hashable, Sendable {
        case notReady
        case ready
        case failed(OSStatus)
    }

    private static func check(_ status: OSStatus) throws {
        guard status == noErr else { throw Error.status(status) }
    }

    // MARK: Making

    /// Samples of bytes, or none.
    public convenience init(
        dataBuffer: CMBlockBuffer?,
        formatDescription: CMFormatDescription?,
        numSamples: CMItemCount,
        sampleTimings: [CMSampleTimingInfo],
        sampleSizes: [Int]
    ) throws {
        guard numSamples >= 0, [0, 1, numSamples].contains(sampleTimings.count), [0, 1, numSamples].contains(sampleSizes.count) else {
            throw Error.invalidEntryCount
        }
        self.init(
            data: dataBuffer, image: nil, format: formatDescription, count: numSamples, timings: sampleTimings,
            sizes: sampleSizes, ready: true, makeReady: nil
        )
    }

    /// A picture, which the description must match.
    public convenience init(imageBuffer: CVImageBuffer, formatDescription: CMVideoFormatDescription, sampleTiming: CMSampleTimingInfo) throws {
        guard CMVideoFormatDescriptionMatchesImageBuffer(formatDescription, imageBuffer: imageBuffer) else {
            throw Error.invalidMediaFormat
        }
        self.init(
            data: nil, image: imageBuffer, format: formatDescription, count: 1, timings: [sampleTiming], sizes: [], ready: true,
            makeReady: nil
        )
    }

    /// Audio: frames of linear PCM, or packets of coded audio where the
    /// packet descriptions say.
    public convenience init(
        dataBuffer: CMBlockBuffer?,
        formatDescription: CMFormatDescription,
        numSamples: CMItemCount,
        presentationTimeStamp: CMTime,
        packetDescriptions: [AudioStreamPacketDescription]
    ) throws {
        var made: CMSampleBuffer?
        let status = packetDescriptions.withUnsafeBufferPointer { packets in
            CMAudioSampleBufferCreateWithPacketDescriptions(
                allocator: nil, dataBuffer: dataBuffer, dataReady: true, makeDataReadyCallback: nil, refcon: nil,
                formatDescription: formatDescription, sampleCount: numSamples, presentationTimeStamp: presentationTimeStamp,
                packetDescriptions: packets.isEmpty ? nil : packets.baseAddress, sampleBufferOut: &made
            )
        }
        try Self.check(status)
        try self.init(copying: made!)
    }

    public convenience init(copying sampleBuffer: CMSampleBuffer) throws {
        guard sampleBuffer.isValid else { throw Error.invalidated }
        self.init(
            data: sampleBuffer.dataBuffer, image: sampleBuffer.image, format: sampleBuffer.format, count: sampleBuffer.count,
            timings: sampleBuffer.timings, sizes: sampleBuffer.sizes, ready: sampleBuffer.isReady, makeReady: nil,
            attachments: sampleBuffer.sampleAttachments(create: false)
        )
    }

    public convenience init(copying sampleBuffer: CMSampleBuffer, withNewTiming sampleTimings: [CMSampleTimingInfo]) throws {
        var made: CMSampleBuffer?
        let status = sampleTimings.withUnsafeBufferPointer {
            CMSampleBufferCreateCopyWithNewTiming(
                allocator: nil, sampleBuffer: sampleBuffer, sampleTimingEntryCount: $0.count, sampleTimingArray: $0.baseAddress,
                sampleBufferOut: &made
            )
        }
        try Self.check(status)
        try self.init(copying: made!)
    }

    public convenience init(copying sampleBuffer: CMSampleBuffer, forRange range: Range<Int>) throws {
        var made: CMSampleBuffer?
        try Self.check(
            CMSampleBufferCopySampleBufferForRange(
                allocator: nil, sampleBuffer: sampleBuffer, sampleRange: CFRange(location: range.lowerBound, length: range.count),
                sampleBufferOut: &made
            )
        )
        try self.init(copying: made!)
    }

    // MARK: Reading

    public var formatDescription: CMFormatDescription? { format }

    public var imageBuffer: CVImageBuffer? { image }

    public var numSamples: Int { CMSampleBufferGetNumSamples(self) }

    public var presentationTimeStamp: CMTime { presentationTime }

    public var decodeTimeStamp: CMTime { decodeTime }

    public var outputPresentationTimeStamp: CMTime { presentationTime }

    public var outputDecodeTimeStamp: CMTime { decodeTime }

    public var outputDuration: CMTime { duration }

    public var totalSampleSize: Int { totalSize }

    public func sampleSize(at sampleIndex: Int) -> Int {
        size(at: sampleIndex)
    }

    public func sampleSizes() throws -> [Int] {
        guard isValid else { throw Error.invalidated }
        guard !sizes.isEmpty else { throw Error.bufferHasNoSampleSizes }
        return sizes
    }

    public func sampleTimingInfo(at sampleIndex: CMItemIndex) throws -> CMSampleTimingInfo {
        var timing = CMSampleTimingInfo()
        try Self.check(CMSampleBufferGetSampleTimingInfo(self, at: sampleIndex, timingInfoOut: &timing))
        return timing
    }

    public func sampleTimingInfos() throws -> [CMSampleTimingInfo] {
        guard isValid else { throw Error.invalidated }
        guard !timings.isEmpty else { throw Error.bufferHasNoSampleTimingInfo }
        return timings
    }

    public func outputSampleTimingInfos() throws -> [CMSampleTimingInfo] {
        try sampleTimingInfos()
    }

    public func setDataBuffer(_ dataBuffer: CMBlockBuffer) throws {
        try Self.check(attach(data: dataBuffer))
    }

    public var dataReadiness: DataReadiness {
        if let failure = failedStatus { return .failed(failure) }
        return isReady ? .ready : .notReady
    }

    public func setDataReadiness(_ newValue: DataReadiness) throws {
        switch newValue {
        case .ready: setReady()
        case .failed(let status): setFailed(status)
        case .notReady: break
        }
    }

    public func makeDataReady() throws {
        try Self.check(prepareData())
    }

    public func invalidate() throws {
        try Self.check(markInvalid())
    }

    // MARK: Attachments

    /// Each sample's attachments, to read and to set:
    /// `sampleBuffer.sampleAttachments[0][.notSync] = true`.
    public var sampleAttachments: SampleAttachmentsArray {
        SampleAttachmentsArray(buffer: self)
    }

    public struct SampleAttachmentsArray: Collection {

        let buffer: CMSampleBuffer

        public var startIndex: Int { 0 }

        public var endIndex: Int { Swift.max(buffer.count, 1) }

        public func index(after i: Int) -> Int { i + 1 }

        public subscript(sample: Int) -> PerSampleAttachmentsDictionary {
            PerSampleAttachmentsDictionary(buffer: buffer, index: sample)
        }
    }

    /// One sample's attachments, which setting changes in the buffer.
    public struct PerSampleAttachmentsDictionary: Sequence {

        public struct Key: RawRepresentable, Hashable, @unchecked Sendable {

            public var rawValue: CFString

            public init(rawValue: CFString) {
                self.rawValue = rawValue
            }

            public static let notSync = Key(rawValue: kCMSampleAttachmentKey_NotSync)
            public static let partialSync = Key(rawValue: kCMSampleAttachmentKey_PartialSync)
            public static let hasRedundantCoding = Key(rawValue: kCMSampleAttachmentKey_HasRedundantCoding)
            public static let isDependedOnByOthers = Key(rawValue: kCMSampleAttachmentKey_IsDependedOnByOthers)
            public static let dependsOnOthers = Key(rawValue: kCMSampleAttachmentKey_DependsOnOthers)
            public static let earlierDisplayTimesAllowed = Key(rawValue: kCMSampleAttachmentKey_EarlierDisplayTimesAllowed)
            public static let displayImmediately = Key(rawValue: kCMSampleAttachmentKey_DisplayImmediately)
            public static let doNotDisplay = Key(rawValue: kCMSampleAttachmentKey_DoNotDisplay)
        }

        public typealias Element = (key: Key, value: Any)

        let buffer: CMSampleBuffer

        let index: Int

        public subscript(key: Key) -> Any? {
            get { buffer.sampleAttachment(key.rawValue as String, at: index) }
            nonmutating set { buffer.setSampleAttachment(key.rawValue as String, newValue, at: index) }
        }

        public func makeIterator() -> IndexingIterator<[Element]> {
            let attachments = buffer.sampleAttachments(create: false).flatMap { $0.indices.contains(index) ? $0[index] : nil } ?? [:]
            return attachments.map { (key: Key(rawValue: $0.key as NSString), value: $0.value) }.makeIterator()
        }
    }
}
