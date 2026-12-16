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

extension CMSampleTimingInfo: Equatable {}

public typealias CMItemCount = CFIndex

public typealias CMItemIndex = CFIndex

/// What makes a buffer's data ready. Apple's is a C function; here, where
/// a buffer is a Swift class, it's a Swift one, which the same functions
/// and non-capturing closures convert to.
public typealias CMSampleBufferMakeDataReadyCallback = (CMSampleBuffer, UnsafeMutableRawPointer?) -> OSStatus

/// What makes a buffer's data ready, as a closure.
public typealias CMSampleBufferMakeDataReadyHandler = (CMSampleBuffer) -> OSStatus

/// What's told that a buffer is being invalidated.
public typealias CMSampleBufferInvalidateHandler = (CMSampleBuffer) -> Void

public typealias CMSampleBufferInvalidateCallback = (CMSampleBuffer, UInt64) -> Void

/// Samples of a track: their bytes in a block buffer, or a picture in an
/// image buffer, or buffers with tags; what they are; when each shows and
/// decodes; and how big each is.
///
/// Timings and sizes are given one for each sample, or one for all of
/// them, or not at all. Its presentation time is the earliest of its
/// samples', and its duration theirs together.
public final class CMSampleBuffer: @unchecked Sendable {

    /// What it's of, which it loses once it's invalidated.
    struct Contents {

        var data: CMBlockBuffer?

        var image: CVImageBuffer?

        var taggedBuffers: [CMTaggedBuffer]?

        var format: CMFormatDescription?

        var count = 0

        var timings: [CMSampleTimingInfo] = []

        var sizes: [Int] = []

        /// Where coded audio's packets are, if not one after another by
        /// their sizes, or if they have their own numbers of frames.
        var packets: [AudioStreamPacketDescription]?

        /// Each sample's attachments, once they're asked for: dictionaries
        /// that whoever has them can change.
        var sampleAttachments: [NSMutableDictionary]?

        /// When its samples are output, if it was said.
        var outputTime: CMTime?
    }

    /// Whether its data is there, and what's to make it so.
    private struct Readiness {

        var isReady: Bool

        var failure: OSStatus?

        var make: CMSampleBufferMakeDataReadyHandler?

        /// The buffer whose data it waits for.
        var tracked: CMSampleBuffer?
    }

    private let lock = NSLock()

    let attachmentTable = AttachmentTable()

    private var stored: Contents

    private var readiness: Readiness

    private var valid = true

    private var invalidateHandler: CMSampleBufferInvalidateHandler?

    /// Packet descriptions that there's a pointer to, as long as it lives.
    private var keptPackets: UnsafeMutableBufferPointer<AudioStreamPacketDescription>?

    init(_ contents: Contents, isReady: Bool = true, makeReady: CMSampleBufferMakeDataReadyHandler? = nil) {
        stored = contents
        stored.sampleAttachments = contents.sampleAttachments?.map { $0.mutableCopy() as! NSMutableDictionary }
        readiness = Readiness(isReady: isReady, make: makeReady)
    }

    deinit {
        keptPackets?.deallocate()
    }

    var contents: Contents { lock.withLock { stored } }

    var data: CMBlockBuffer? { contents.data }

    var image: CVImageBuffer? { contents.image }

    var format: CMFormatDescription? { contents.format }

    var count: Int { contents.count }

    var timings: [CMSampleTimingInfo] { contents.timings }

    var sizes: [Int] { contents.sizes }

    /// Changes what it's of, where nothing else has it yet.
    func update(_ change: (inout Contents) -> Void) {
        lock.withLock { change(&stored) }
    }

    /// Another buffer of these, which becomes ready when this one does, and
    /// takes the attachments that propagate, or all.
    func copy(_ contents: Contents, allAttachments: Bool = false) -> CMSampleBuffer {
        let copy = CMSampleBuffer(contents)
        copy.takeAttachments(of: self, all: allAttachments)
        copy.takeReadiness(of: self)
        return copy
    }

    /// Whether it hasn't been invalidated.
    public var isValid: Bool { lock.withLock { valid } }

    /// The samples' bytes, if they're bytes.
    public var dataBuffer: CMBlockBuffer? { data }

    /// The buffers of a group, with the tags that say which each is.
    public var taggedBuffers: [CMTaggedBuffer]? { contents.taggedBuffers }

    // MARK: Timing

    /// Sample `index`'s timing, from its own or from the one for all, which
    /// says no decode time of several.
    func timing(at index: Int) -> CMSampleTimingInfo? {
        contents.timing(at: index)
    }

    /// The earliest sample's presentation time.
    var presentationTime: CMTime { contents.presentationTime }

    /// The first sample's decode time.
    var decodeTime: CMTime { timings.first?.decodeTimeStamp ?? .invalid }

    /// The samples' durations together.
    public var duration: CMTime { isValid ? contents.duration : .invalid }

    // MARK: Sizes

    func size(at index: Int) -> Int {
        contents.size(at: index)
    }

    var totalSize: Int {
        let contents = contents
        if let image = contents.image { return CVPixelBufferGetDataSize(image) }
        if contents.sizes.count == 1 { return contents.sizes[0] * contents.count }
        if contents.sizes.isEmpty, let packets = contents.packets { return packets.reduce(0) { $0 + Int($1.mDataByteSize) } }
        return contents.sizes.reduce(0, +)
    }

    // MARK: Readiness

    /// Whether its data is there. One that waits for another finds out when
    /// it's asked, and says so then, as Apple's does.
    var isReady: Bool { settle() == .ready }

    /// What its data failed with, found out likewise.
    var failedStatus: OSStatus? {
        if case .failed(let status) = settle() { return status }
        return nil
    }

    /// Whether its data is there, by itself or by the buffer it waits for.
    /// `waiting` are those that asked, as buffers can wait for each other.
    private func known(_ waiting: Set<ObjectIdentifier> = []) -> DataReadiness {
        let (isValid, current) = lock.withLock { (valid, readiness) }
        guard isValid else { return waiting.isEmpty ? .notReady : .failed(kCMSampleBufferError_DataCanceled) }
        if let failure = current.failure { return .failed(failure) }
        if current.isReady { return .ready }
        let waiting = waiting.union([ObjectIdentifier(self)])
        guard let tracked = current.tracked, !waiting.contains(ObjectIdentifier(tracked)) else { return .notReady }
        return tracked.known(waiting)
    }

    /// What's known, which it is from then on.
    @discardableResult
    private func settle() -> DataReadiness {
        let readiness = known()
        become(readiness)
        return readiness
    }

    /// Makes it ready or failed, unless it's either already, and says so if
    /// asked.
    private func become(_ new: DataReadiness, tells: Bool = true) {
        guard new != .notReady else { return }
        let isNew = lock.withLock {
            guard valid, !readiness.isReady, readiness.failure == nil else { return false }
            if case .failed(let status) = new { readiness = Readiness(isReady: false, failure: status) } else { readiness = Readiness(isReady: true) }
            return true
        }
        guard isNew, tells else { return }
        if case .failed(let status) = new {
            NotificationCenter.default.post(
                name: Self.dataFailed, object: self, userInfo: [kCMSampleBufferNotificationParameter_OSStatus as String: NSNumber(value: status)])
        } else {
            NotificationCenter.default.post(name: Self.dataBecameReady, object: self)
        }
    }

    /// What's wrong with changing its readiness, if it's done already.
    private var settledStatus: OSStatus? {
        lock.withLock {
            if !valid { return kCMSampleBufferError_Invalidated }
            return readiness.failure ?? (readiness.isReady ? kCMSampleBufferError_AlreadyHasDataBuffer : nil)
        }
    }

    func setReady() -> OSStatus {
        let (isValid, current) = lock.withLock { (valid, readiness) }
        guard isValid else { return kCMSampleBufferError_Invalidated }
        if let failure = current.failure { return failure }
        become(.ready)
        return noErr
    }

    func setFailed(_ status: OSStatus) -> OSStatus {
        let (isValid, current) = lock.withLock { (valid, readiness) }
        guard isValid else { return kCMSampleBufferError_Invalidated }
        guard current.failure == nil else { return kCMSampleBufferError_DataFailed }
        guard !current.isReady else { return kCMSampleBufferError_AlreadyHasDataBuffer }
        become(.failed(status == noErr ? kCMSampleBufferError_DataFailed : status))
        return noErr
    }

    /// Has the data made ready, by this buffer's handler or by that of the
    /// one it waits for. A handler that fails can be tried again.
    func prepareData(_ waiting: Set<ObjectIdentifier> = []) -> OSStatus {
        let (isValid, current) = lock.withLock { (valid, readiness) }
        guard isValid else { return waiting.isEmpty ? kCMSampleBufferError_Invalidated : kCMSampleBufferError_DataCanceled }
        if let failure = current.failure { return failure }
        if current.isReady { return noErr }
        let status: OSStatus
        if let make = current.make {
            status = make(self)
        } else {
            let waiting = waiting.union([ObjectIdentifier(self)])
            guard let tracked = current.tracked, !waiting.contains(ObjectIdentifier(tracked)) else { return kCMSampleBufferError_BufferNotReady }
            status = tracked.prepareData(waiting)
        }
        if status == noErr { become(.ready, tells: false) }
        return status
    }

    /// Makes it ready when another's data is, or fail when that fails.
    func track(_ other: CMSampleBuffer) -> OSStatus {
        if let settledStatus { return settledStatus }
        guard other !== self else { return kCMSampleBufferError_AlreadyHasDataBuffer }
        lock.withLock { readiness.tracked = other }
        settle()
        return noErr
    }

    /// Starts as ready as the buffer it's a copy of, which it waits for if
    /// that isn't. One of no more than an invalidated buffer has nothing to
    /// wait for.
    private func takeReadiness(of other: CMSampleBuffer) {
        let known = other.isValid ? other.known() : .ready
        lock.withLock {
            readiness =
                switch known {
                case .ready: Readiness(isReady: true)
                case .failed(let status): Readiness(isReady: false, failure: status)
                case .notReady: Readiness(isReady: false, tracked: other)
                }
        }
    }

    func attach(data buffer: CMBlockBuffer) -> OSStatus {
        lock.withLock {
            guard valid else { return kCMSampleBufferError_Invalidated }
            guard stored.data == nil, stored.image == nil else { return kCMSampleBufferError_AlreadyHasDataBuffer }
            stored.data = buffer
            return noErr
        }
    }

    // MARK: Invalidation

    func setInvalidateHandler(_ handler: @escaping CMSampleBufferInvalidateHandler) -> OSStatus {
        lock.withLock {
            guard valid else { return kCMSampleBufferError_Invalidated }
            guard invalidateHandler == nil else { return kCMSampleBufferError_RequiredParameterMissing }
            invalidateHandler = handler
            return noErr
        }
    }

    /// Tells its handler, which it's still valid for, and lets go of what
    /// it's of.
    func markInvalid() -> OSStatus {
        let handler = lock.withLock {
            defer { invalidateHandler = nil }
            return invalidateHandler
        }
        if isValid { handler?(self) }
        return lock.withLock {
            guard valid else { return kCMSampleBufferError_Invalidated }
            valid = false
            stored = Contents()
            readiness = Readiness(isReady: false)
            return noErr
        }
    }

    // MARK: Attachments

    /// Each sample's attachments, made empty if they weren't yet when
    /// `create` is true.
    func sampleAttachments(create: Bool) -> [NSMutableDictionary]? {
        lock.withLock {
            guard valid else { return nil }
            if stored.sampleAttachments == nil, create { stored.sampleAttachments = (0..<max(stored.count, 0)).map { _ in NSMutableDictionary() } }
            return stored.sampleAttachments
        }
    }

    func sampleAttachments(at index: Int, create: Bool = false) -> NSMutableDictionary? {
        sampleAttachments(create: create).flatMap { $0.indices.contains(index) ? $0[index] : nil }
    }

    func sampleAttachment(_ key: String, at index: Int) -> Any? {
        sampleAttachments(at: index)?.object(forKey: key as NSString)
    }

    func setSampleAttachment(_ key: String, _ value: Any?, at index: Int) {
        let attachments = sampleAttachments(at: index, create: true)
        if let value { attachments?.setObject(value, forKey: key as NSString) } else { attachments?.removeObject(forKey: key as NSString) }
    }

    // MARK: Packets

    /// Packet descriptions where they stay as long as the buffer does.
    func kept(_ packets: [AudioStreamPacketDescription]) -> UnsafeBufferPointer<AudioStreamPacketDescription> {
        lock.withLock {
            if let keptPackets { return UnsafeBufferPointer(keptPackets) }
            let copy = UnsafeMutableBufferPointer<AudioStreamPacketDescription>.allocate(capacity: packets.count)
            _ = copy.initialize(from: packets)
            keptPackets = copy
            return UnsafeBufferPointer(copy)
        }
    }
}

// MARK: - Contents

extension CMSampleBuffer.Contents {

    func timing(at index: Int) -> CMSampleTimingInfo? {
        if timings.count == count, timings.indices.contains(index) { return timings[index] }
        guard timings.count == 1, index >= 0, index < count else { return nil }
        let first = timings[0]
        return CMSampleTimingInfo(
            duration: first.duration, presentationTimeStamp: first.presentationTimeStamp + first.duration * Int64(index),
            decodeTimeStamp: .invalid)
    }

    var presentationTime: CMTime {
        if timings.count == 1 { return timings[0].presentationTimeStamp }
        return timings.map(\.presentationTimeStamp).filter(\.isValid).min() ?? .invalid
    }

    var duration: CMTime {
        guard let first = timings.first else { return .zero }
        if timings.count == 1 { return first.duration * Int64(count == 0 ? 1 : count) }
        return timings.dropFirst().reduce(first.duration) { $0 + $1.duration }
    }

    func size(at index: Int) -> Int {
        guard index >= 0, index < count else { return 0 }
        if sizes.count == 1 { return sizes[0] }
        if sizes.isEmpty, let packets { return Int(packets[index].mDataByteSize) }
        return sizes.indices.contains(index) ? sizes[index] : 0
    }
}

// MARK: - Output

/// What a buffer's attachments do to its samples' times: cut from their
/// start and end, and play them faster, slower or backwards.
private struct OutputEdit {

    var trimAtStart: CMTime?

    var trimAtEnd: CMTime?

    var speed = 1.0

    var isReversed = false

    init(_ buffer: CMSampleBuffer) {
        func object(_ key: CFString) -> CFTypeRef? { buffer.attachmentTable[key as String]?.value }
        func time(_ key: CFString) -> CMTime? {
            (object(key) as? NSDictionary).map { CMTimeMakeFromDictionary($0) }.flatMap { $0.isValid && $0 != .zero ? $0 : nil }
        }
        trimAtStart = time(kCMSampleBufferAttachmentKey_TrimDurationAtStart)
        trimAtEnd = time(kCMSampleBufferAttachmentKey_TrimDurationAtEnd)
        speed = (object(kCMSampleBufferAttachmentKey_SpeedMultiplier) as? NSNumber)?.doubleValue ?? 1
        isReversed = (object(kCMSampleBufferAttachmentKey_Reverse) as? NSNumber)?.boolValue ?? false
    }

    var isTrimmed: Bool { trimAtStart != nil || trimAtEnd != nil }

    var isNone: Bool { !isTrimmed && speed == 1 && !isReversed }

    /// A time as long as it lasts at the speed.
    func scaled(_ time: CMTime) -> CMTime { speed == 1 ? time : CMTimeMultiplyByFloat64(time, multiplier: 1 / speed) }

    func duration(_ duration: CMTime) -> CMTime {
        var duration = duration
        if let trimAtStart { duration = duration - trimAtStart }
        if let trimAtEnd { duration = duration - trimAtEnd }
        return scaled(duration)
    }
}

extension CMSampleBuffer {

    var outputDurationTime: CMTime { isValid ? OutputEdit(self).duration(duration) : .invalid }

    /// When output starts: what was said, or where the samples start once
    /// they're trimmed, or end if they're reversed.
    var outputPresentationTime: CMTime {
        let contents = contents
        if let time = contents.outputTime { return time }
        let edit = OutputEdit(self)
        let start = contents.presentationTime
        guard edit.isReversed else { return edit.trimAtStart.map { start + $0 } ?? start }
        let end = start + contents.duration
        return edit.trimAtEnd.map { end - $0 } ?? end
    }

    var outputDecodeTime: CMTime {
        let contents = contents
        guard let time = contents.timings.first?.decodeTimeStamp, time.isValid else { return .invalid }
        return OutputEdit(self).scaled(time - contents.presentationTime) + outputPresentationTime
    }

    func setOutputTime(_ time: CMTime) -> OSStatus {
        lock.withLock {
            guard valid else { return kCMSampleBufferError_Invalidated }
            stored.outputTime = time.isValid ? time : nil
            return noErr
        }
    }

    /// The samples' timings as they're output.
    var outputTimings: [CMSampleTimingInfo] {
        let contents = contents
        let edit = OutputEdit(self)
        guard !contents.timings.isEmpty, !edit.isNone || contents.outputTime != nil else {
            // One for several samples says no decode time.
            return contents.timings.count == contents.count || contents.count == 0
                ? contents.timings : contents.timings.map { CMSampleTimingInfo(duration: $0.duration, presentationTimeStamp: $0.presentationTimeStamp, decodeTimeStamp: .invalid) }
        }
        // Trimmed, each has its own.
        let isExpanded = edit.isTrimmed && contents.count > 1 && contents.timings.count == 1
        var timings = isExpanded ? (0..<contents.count).compactMap(contents.timing) : contents.timings
        if timings.count != contents.count || isExpanded { for index in timings.indices { timings[index].decodeTimeStamp = .invalid } }
        // Time is cut from the first samples on, and from the last back.
        if var rest = edit.trimAtStart {
            for index in timings.indices where rest > .zero {
                let duration = timings[index].duration
                timings[index].presentationTimeStamp = timings[index].presentationTimeStamp + rest
                if timings[index].decodeTimeStamp.isValid { timings[index].decodeTimeStamp = timings[index].decodeTimeStamp + rest }
                timings[index].duration = duration > rest ? duration - rest : .zero
                rest = rest > duration ? rest - duration : .zero
            }
        }
        if var rest = edit.trimAtEnd {
            for index in timings.indices.reversed() where rest > .zero {
                let duration = timings[index].duration
                timings[index].duration = duration > rest ? duration - rest : .zero
                rest = rest > duration ? rest - duration : .zero
            }
        }
        // Where the first sample's output starts in its media, and then.
        let first = contents.timings[0].presentationTimeStamp
        let start = edit.trimAtStart.map { first + $0 } ?? first
        var output = contents.outputTime ?? start
        if edit.isReversed, contents.outputTime != nil {
            output = output - edit.scaled(timings.dropFirst().reduce(timings[0].duration) { $0 + $1.duration })
        }
        return timings.map { timing in
            let time = edit.isReversed ? timing.presentationTimeStamp + timing.duration : timing.presentationTimeStamp
            return CMSampleTimingInfo(
                duration: edit.scaled(timing.duration), presentationTimeStamp: edit.scaled(time - start) + output,
                decodeTimeStamp: timing.decodeTimeStamp.isValid ? edit.scaled(timing.decodeTimeStamp - start) + output : .invalid)
        }
    }

    /// Some of its samples, with the trims that are theirs and the output
    /// times they had.
    func samples(_ range: Range<Int>) throws -> CMSampleBuffer {
        let contents = contents
        guard isValid else { return copy(Contents()) }
        guard range.lowerBound >= 0, range.upperBound <= contents.count else { throw Error.sampleIndexOutOfRange }
        var part = Contents(format: contents.format, count: range.count)
        part.sampleAttachments = contents.sampleAttachments.map { Array($0[range]) }
        guard !range.isEmpty else { return copy(part) }
        guard !contents.sizes.isEmpty || contents.packets != nil else { throw Error.bufferHasNoSampleSizes }
        if contents.sizes.isEmpty {
            // Packets that are anywhere stay where they are.
            part.data = contents.data
        } else if let whole = contents.data {
            let offset = (0..<range.lowerBound).reduce(0) { $0 + contents.size(at: $1) }
            let length = range.reduce(0) { $0 + contents.size(at: $1) }
            if length > 0 { part.data = try CMBlockBuffer(bufferReference: CMBlockBuffer.Slice(owner: whole, range: offset..<offset + length)) }
        }
        part.sizes = contents.sizes.count == contents.count ? Array(contents.sizes[range]) : contents.sizes
        if let packets = contents.packets {
            let start = contents.sizes.isEmpty ? 0 : packets[range.lowerBound].mStartOffset
            part.packets = packets[range].map {
                AudioStreamPacketDescription(
                    mStartOffset: $0.mStartOffset - start, mVariableFramesInPacket: $0.mVariableFramesInPacket, mDataByteSize: $0.mDataByteSize)
            }
        }
        if contents.timings.count == contents.count {
            part.timings = Array(contents.timings[range])
        } else if let timing = contents.timing(at: range.lowerBound) {
            part.timings = [timing]
        }
        let edit = OutputEdit(self)
        let outputs = outputTimings
        let buffer = copy(part)
        guard !part.timings.isEmpty, !edit.isNone || contents.outputTime != nil else { return buffer }
        if outputs.count == contents.count {
            let times = outputs[range].map(\.presentationTimeStamp).filter(\.isValid)
            buffer.stored.outputTime = edit.isReversed ? times.max() : times.min()
        } else if let output = outputs.first {
            // One for all of them, each after the one before.
            let index = edit.isReversed ? range.upperBound - 1 : range.lowerBound
            buffer.stored.outputTime = output.presentationTimeStamp + output.duration * Int64(index)
        }
        let (start, end) = (part.presentationTime, part.presentationTime + part.duration)
        func trim(_ key: CFString, _ time: CMTime) {
            let time = min(time, part.duration)
            buffer.setRawAttachment(
                key as String, time > .zero ? time.rawAttachmentValueRepresentation : nil, mode: .shouldPropagate)
        }
        if let time = edit.trimAtStart { trim(kCMSampleBufferAttachmentKey_TrimDurationAtStart, contents.presentationTime + time - start) }
        if let time = edit.trimAtEnd {
            trim(kCMSampleBufferAttachmentKey_TrimDurationAtEnd, end - (contents.presentationTime + contents.duration - time))
        }
        return buffer
    }

    /// Each of its samples in a buffer of its own, without attachments.
    func singles() throws -> [CMSampleBuffer] {
        let contents = contents
        guard isValid else { throw Error.invalidated }
        guard contents.count > 1 else { return contents.count == 1 ? [self] : [] }
        guard !contents.sizes.isEmpty || contents.packets != nil else { throw Error.cannotSubdivide }
        guard contents.data != nil else { throw CMBlockBuffer.Error.badPointerParameter }
        return try (0..<contents.count).map {
            let buffer = try samples($0..<$0 + 1)
            buffer.attachmentTable.removeAll()
            return buffer
        }
    }
}

// MARK: - Making

/// Checks that timings and sizes are given one for each sample, one for
/// all, or none. Apple's lets a count be negative, of no samples.
private func check(count: Int, timingCount: Int, timings: UnsafePointer<CMSampleTimingInfo>?, sizeCount: Int, sizes: UnsafePointer<Int>?) -> OSStatus {
    guard [0, 1, count].contains(timingCount), [0, 1, count].contains(sizeCount), count != 0 || sizeCount == 0 else {
        return kCMSampleBufferError_InvalidEntryCount
    }
    guard timingCount >= 0, sizeCount >= 0 else { return kCMSampleBufferError_AllocationFailed }
    guard timingCount == 0 || timings != nil, sizeCount == 0 || sizes != nil else { return kCMSampleBufferError_RequiredParameterMissing }
    return noErr
}

private func handler(_ callback: CMSampleBufferMakeDataReadyCallback?, _ refcon: UnsafeMutableRawPointer?) -> CMSampleBufferMakeDataReadyHandler? {
    callback.map { callback in { callback($0, refcon) } }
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
    CMSampleBufferCreateWithMakeDataReadyHandler(
        allocator, dataBuffer, dataReady, formatDescription, numSamples, numSampleTimingEntries, sampleTimingArray, numSampleSizeEntries,
        sampleSizeArray, sampleBufferOut, handler(makeDataReadyCallback, makeDataReadyRefcon))
}

/// Samples of bytes that a closure makes ready.
public func CMSampleBufferCreateWithMakeDataReadyHandler(
    _ allocator: CFAllocator?, _ dataBuffer: CMBlockBuffer?, _ dataReady: Bool, _ formatDescription: CMFormatDescription?,
    _ numSamples: CMItemCount, _ numSampleTimingEntries: CMItemCount, _ sampleTimingArray: UnsafePointer<CMSampleTimingInfo>?,
    _ numSampleSizeEntries: CMItemCount, _ sampleSizeArray: UnsafePointer<Int>?, _ sampleBufferOut: UnsafeMutablePointer<CMSampleBuffer?>,
    _ makeDataReadyHandler: CMSampleBufferMakeDataReadyHandler?
) -> OSStatus {
    let status = check(
        count: numSamples, timingCount: numSampleTimingEntries, timings: sampleTimingArray,
        sizeCount: numSampleSizeEntries, sizes: sampleSizeArray
    )
    guard status == noErr else { return status }
    sampleBufferOut.pointee = CMSampleBuffer(
        CMSampleBuffer.Contents(
            data: dataBuffer, format: formatDescription, count: numSamples,
            timings: Array(UnsafeBufferPointer(start: sampleTimingArray, count: numSampleTimingEntries)),
            sizes: Array(UnsafeBufferPointer(start: sampleSizeArray, count: numSampleSizeEntries))),
        isReady: dataReady, makeReady: makeDataReadyHandler)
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
    CMSampleBufferCreateForImageBufferWithMakeDataReadyHandler(
        allocator, imageBuffer, dataReady, formatDescription, sampleTiming, sampleBufferOut, handler(makeDataReadyCallback, makeDataReadyRefcon))
}

/// A picture that a closure makes ready.
public func CMSampleBufferCreateForImageBufferWithMakeDataReadyHandler(
    _ allocator: CFAllocator?, _ imageBuffer: CVImageBuffer, _ dataReady: Bool, _ formatDescription: CMVideoFormatDescription,
    _ sampleTiming: UnsafePointer<CMSampleTimingInfo>, _ sampleBufferOut: UnsafeMutablePointer<CMSampleBuffer?>,
    _ makeDataReadyHandler: CMSampleBufferMakeDataReadyHandler?
) -> OSStatus {
    guard CMVideoFormatDescriptionMatchesImageBuffer(formatDescription, imageBuffer: imageBuffer) else {
        return kCMSampleBufferError_InvalidMediaFormat
    }
    sampleBufferOut.pointee = CMSampleBuffer(
        CMSampleBuffer.Contents(image: imageBuffer, format: formatDescription, count: 1, timings: [sampleTiming.pointee]),
        isReady: dataReady, makeReady: makeDataReadyHandler)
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
    formatDescription: CMFormatDescription,
    sampleCount numSamples: CMItemCount,
    presentationTimeStamp: CMTime,
    packetDescriptions: UnsafePointer<AudioStreamPacketDescription>?,
    sampleBufferOut: UnsafeMutablePointer<CMSampleBuffer?>
) -> OSStatus {
    CMAudioSampleBufferCreateWithPacketDescriptionsAndMakeDataReadyHandler(
        allocator, dataBuffer, dataReady, formatDescription, numSamples, presentationTimeStamp, packetDescriptions, sampleBufferOut,
        handler(makeDataReadyCallback, makeDataReadyRefcon))
}

/// Audio that a closure makes ready.
public func CMAudioSampleBufferCreateWithPacketDescriptionsAndMakeDataReadyHandler(
    _ allocator: CFAllocator?, _ dataBuffer: CMBlockBuffer?, _ dataReady: Bool, _ formatDescription: CMFormatDescription,
    _ numSamples: CMItemCount, _ presentationTimeStamp: CMTime, _ packetDescriptions: UnsafePointer<AudioStreamPacketDescription>?,
    _ sampleBufferOut: UnsafeMutablePointer<CMSampleBuffer?>, _ makeDataReadyHandler: CMSampleBufferMakeDataReadyHandler?
) -> OSStatus {
    guard dataBuffer != nil || !dataReady, let description = formatDescription.audioStreamBasicDescription else {
        return kCMSampleBufferError_RequiredParameterMissing
    }
    guard numSamples > 0 else { return kCMSampleBufferError_InvalidEntryCount }
    let rate = Int32(max(min(description.mSampleRate, Double(Int32.max)), 0))
    func duration(_ frames: UInt32) -> CMTime { rate > 0 ? CMTime(value: Int64(frames), timescale: rate) : .invalid }
    var contents = CMSampleBuffer.Contents(data: dataBuffer, format: formatDescription, count: numSamples)
    contents.timings = [
        CMSampleTimingInfo(duration: duration(1), presentationTimeStamp: presentationTimeStamp, decodeTimeStamp: .invalid)
    ]
    if description.mFormatID == kAudioFormatLinearPCM {
        // Channels apart from each other have no size a frame.
        if description.mFormatFlags & kAudioFormatFlagIsNonInterleaved == 0 { contents.sizes = [Int(description.mBytesPerFrame)] }
    } else {
        guard let packetDescriptions else { return kCMSampleBufferError_RequiredParameterMissing }
        let packets = Array(UnsafeBufferPointer(start: packetDescriptions, count: numSamples))
        contents.packets = packets
        var end: Int64 = 0
        let isContiguous = packets.allSatisfy {
            defer { end = $0.mStartOffset + Int64($0.mDataByteSize) }
            return $0.mStartOffset == end
        }
        if isContiguous { contents.sizes = packets.map { Int($0.mDataByteSize) } }
        if description.mFramesPerPacket != 0 {
            contents.timings[0].duration = duration(description.mFramesPerPacket)
        } else {
            // Only the packets say how long they are.
            var time = presentationTimeStamp
            contents.timings = packets.map { packet in
                let duration = duration(packet.mVariableFramesInPacket)
                defer { time = time + duration }
                return CMSampleTimingInfo(duration: duration, presentationTimeStamp: time, decodeTimeStamp: .invalid)
            }
        }
    }
    sampleBufferOut.pointee = CMSampleBuffer(contents, isReady: dataReady, makeReady: makeDataReadyHandler)
    return noErr
}

/// Audio that is there now.
public func CMAudioSampleBufferCreateReadyWithPacketDescriptions(
    allocator: CFAllocator?,
    dataBuffer: CMBlockBuffer,
    formatDescription: CMFormatDescription,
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
    sampleBufferOut.pointee = sbuf.copy(sbuf.contents)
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
    let status = check(
        count: originalSBuf.count, timingCount: numSampleTimingEntries, timings: sampleTimingArray, sizeCount: 0, sizes: nil
    )
    guard status == noErr else { return status }
    var contents = originalSBuf.contents
    contents.timings = Array(UnsafeBufferPointer(start: sampleTimingArray, count: numSampleTimingEntries))
    contents.outputTime = nil
    sampleBufferOut.pointee = originalSBuf.copy(contents)
    return noErr
}

/// Some of a buffer's samples, sharing their bytes.
public func CMSampleBufferCopySampleBufferForRange(
    allocator: CFAllocator?,
    sampleBuffer sbuf: CMSampleBuffer,
    sampleRange: CFRange,
    sampleBufferOut: UnsafeMutablePointer<CMSampleBuffer?>
) -> OSStatus {
    guard sampleRange.location >= 0, sampleRange.length >= 0 else { return kCMSampleBufferError_SampleIndexOutOfRange }
    return status { sampleBufferOut.pointee = try sbuf.samples(sampleRange.location..<sampleRange.location + sampleRange.length) }
}

/// Calls a function with each sample in a buffer of its own, and its
/// index, until one fails.
public func CMSampleBufferCallForEachSample(
    _ sbuf: CMSampleBuffer, callback: (CMSampleBuffer, CMItemCount, UnsafeMutableRawPointer?) -> OSStatus, refcon: UnsafeMutableRawPointer?
) -> OSStatus {
    CMSampleBufferCallBlockForEachSample(sbuf) { callback($0, $1, refcon) }
}

public func CMSampleBufferCallBlockForEachSample(_ sbuf: CMSampleBuffer, _ handler: (CMSampleBuffer, CMItemCount) -> OSStatus) -> OSStatus {
    status {
        for (index, sample) in try sbuf.singles().enumerated() { try check(handler(sample, index)) }
    }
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

/// When the samples are output: what was set, or when they present once
/// they're trimmed.
public func CMSampleBufferGetOutputPresentationTimeStamp(_ sbuf: CMSampleBuffer) -> CMTime {
    sbuf.outputPresentationTime
}

/// Says when the samples are output; an invalid time leaves it to when they
/// present.
public func CMSampleBufferSetOutputPresentationTimeStamp(_ sbuf: CMSampleBuffer, newValue outputPresentationTimeStamp: CMTime) -> OSStatus {
    sbuf.setOutputTime(outputPresentationTimeStamp)
}

public func CMSampleBufferGetOutputDecodeTimeStamp(_ sbuf: CMSampleBuffer) -> CMTime {
    sbuf.outputDecodeTime
}

/// How long the samples last once they're trimmed, at their speed.
public func CMSampleBufferGetOutputDuration(_ sbuf: CMSampleBuffer) -> CMTime {
    sbuf.outputDurationTime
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
    entryCount numSampleTimingEntries: CMItemCount,
    arrayToFill timingArrayOut: UnsafeMutablePointer<CMSampleTimingInfo>?,
    entriesNeededOut timingArrayEntriesNeededOut: UnsafeMutablePointer<CMItemCount>?
) -> OSStatus {
    guard sbuf.isValid else { return kCMSampleBufferError_Invalidated }
    return fill(sbuf.timings, orStatus: kCMSampleBufferError_BufferHasNoSampleTimingInfo, numSampleTimingEntries, timingArrayOut, timingArrayEntriesNeededOut)
}

public func CMSampleBufferGetOutputSampleTimingInfoArray(
    _ sbuf: CMSampleBuffer,
    entryCount timingArrayEntries: CMItemCount,
    arrayToFill timingArrayOut: UnsafeMutablePointer<CMSampleTimingInfo>?,
    entriesNeededOut timingArrayEntriesNeededOut: UnsafeMutablePointer<CMItemCount>?
) -> OSStatus {
    guard sbuf.isValid else { return kCMSampleBufferError_Invalidated }
    return fill(sbuf.outputTimings, orStatus: kCMSampleBufferError_BufferHasNoSampleTimingInfo, timingArrayEntries, timingArrayOut, timingArrayEntriesNeededOut)
}

/// The sizes as given, one for each sample or one for all.
public func CMSampleBufferGetSampleSizeArray(
    _ sbuf: CMSampleBuffer,
    entryCount sizeArrayEntries: CMItemCount,
    arrayToFill sizeArrayOut: UnsafeMutablePointer<Int>?,
    entriesNeededOut sizeArrayEntriesNeededOut: UnsafeMutablePointer<CMItemCount>?
) -> OSStatus {
    guard sbuf.isValid else { return kCMSampleBufferError_Invalidated }
    return fill(sbuf.sizes, orStatus: kCMSampleBufferError_BufferHasNoSampleSizes, sizeArrayEntries, sizeArrayOut, sizeArrayEntriesNeededOut)
}

/// Copies elements if there's where to, and says how many there are;
/// `none` if there are none.
private func fill<Element>(
    _ elements: [Element], orStatus none: OSStatus, _ capacity: Int, _ out: UnsafeMutablePointer<Element>?,
    _ needed: UnsafeMutablePointer<CMItemCount>?
) -> OSStatus {
    needed?.pointee = elements.count
    guard !elements.isEmpty else { return none }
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

/// Marks the buffer invalid: it lets go of its data, and has no samples and
/// no times.
public func CMSampleBufferInvalidate(_ sbuf: CMSampleBuffer) -> OSStatus {
    sbuf.markInvalid()
}

/// Sets what's called when the buffer is invalidated, which can be set
/// once.
public func CMSampleBufferSetInvalidateCallback(
    _ sbuf: CMSampleBuffer, callback invalidateCallback: @escaping CMSampleBufferInvalidateCallback, refcon invalidateRefCon: UInt64
) -> OSStatus {
    sbuf.setInvalidateHandler { invalidateCallback($0, invalidateRefCon) }
}

public func CMSampleBufferSetInvalidateHandler(
    _ sbuf: CMSampleBuffer, invalidateHandler: @escaping CMSampleBufferInvalidateHandler
) -> OSStatus {
    sbuf.setInvalidateHandler(invalidateHandler)
}

public func CMSampleBufferGetTypeID() -> CFTypeID {
    CFTypeID(bitPattern: ObjectIdentifier(CMSampleBuffer.self).hashValue)
}

// MARK: - Readiness

public func CMSampleBufferDataIsReady(_ sbuf: CMSampleBuffer) -> Bool {
    sbuf.isReady
}

public func CMSampleBufferSetDataReady(_ sbuf: CMSampleBuffer) -> OSStatus {
    sbuf.setReady()
}

/// Calls the buffer's callback to make its data ready, if it isn't.
public func CMSampleBufferMakeDataReady(_ sbuf: CMSampleBuffer) -> OSStatus {
    sbuf.prepareData()
}

public func CMSampleBufferSetDataFailed(_ sbuf: CMSampleBuffer, status: OSStatus) -> OSStatus {
    sbuf.setFailed(status)
}

/// Makes a buffer ready when another's data is, or fail when it fails.
public func CMSampleBufferTrackDataReadiness(_ sbuf: CMSampleBuffer, sampleBufferToTrack: CMSampleBuffer) -> OSStatus {
    sbuf.track(sampleBufferToTrack)
}

public func CMSampleBufferHasDataFailed(_ sbuf: CMSampleBuffer, statusOut: UnsafeMutablePointer<OSStatus>?) -> Bool {
    guard let status = sbuf.failedStatus else { return false }
    statusOut?.pointee = status
    return true
}

/// Gives a buffer made without bytes its bytes.
public func CMSampleBufferSetDataBuffer(_ sbuf: CMSampleBuffer, newValue dataBuffer: CMBlockBuffer) -> OSStatus {
    sbuf.attach(data: dataBuffer)
}

// MARK: - Attachments

/// Each sample's attachments, made empty if `createIfNecessary`; nil if
/// there are none yet. A copy: on Linux an array's dictionaries can't be
/// changed in place, so attachments are set through `sampleAttachments`.
public func CMSampleBufferGetSampleAttachmentsArray(_ sbuf: CMSampleBuffer, createIfNecessary: Bool) -> CFArray? {
    guard let attachments = sbuf.sampleAttachments(create: createIfNecessary) else { return nil }
    return NSArray(array: attachments)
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
        try self.init(
            dataBuffer: dataBuffer, dataReady: true, formatDescription: formatDescription, numSamples: numSamples, sampleTimings: sampleTimings,
            sampleSizes: sampleSizes, handler: nil)
    }

    /// Samples of bytes that a closure makes ready.
    public convenience init(
        dataBuffer: CMBlockBuffer?, dataReady: Bool = false, formatDescription: CMFormatDescription?, numSamples: CMItemCount,
        sampleTimings: [CMSampleTimingInfo], sampleSizes: [Int], makeDataReadyHandler: @escaping CMSampleBufferMakeDataReadyHandler
    ) throws {
        try self.init(
            dataBuffer: dataBuffer, dataReady: dataReady, formatDescription: formatDescription, numSamples: numSamples,
            sampleTimings: sampleTimings, sampleSizes: sampleSizes, handler: makeDataReadyHandler)
    }

    private convenience init(
        dataBuffer: CMBlockBuffer?, dataReady: Bool, formatDescription: CMFormatDescription?, numSamples: CMItemCount,
        sampleTimings: [CMSampleTimingInfo], sampleSizes: [Int], handler: CMSampleBufferMakeDataReadyHandler?
    ) throws {
        guard [0, 1, numSamples].contains(sampleTimings.count), [0, 1, numSamples].contains(sampleSizes.count),
            numSamples != 0 || sampleSizes.isEmpty
        else {
            throw Error.invalidEntryCount
        }
        self.init(
            Contents(data: dataBuffer, format: formatDescription, count: numSamples, timings: sampleTimings, sizes: sampleSizes),
            isReady: dataReady, makeReady: handler)
    }

    /// A picture, which the description must match.
    public convenience init(imageBuffer: CVImageBuffer, formatDescription: CMVideoFormatDescription, sampleTiming: CMSampleTimingInfo) throws {
        try self.init(imageBuffer: imageBuffer, dataReady: true, formatDescription: formatDescription, sampleTiming: sampleTiming, handler: nil)
    }

    /// A picture that a closure makes ready.
    public convenience init(
        imageBuffer: CVImageBuffer, dataReady: Bool = false, formatDescription: CMVideoFormatDescription, sampleTiming: CMSampleTimingInfo,
        makeDataReadyHandler: @escaping CMSampleBufferMakeDataReadyHandler
    ) throws {
        try self.init(
            imageBuffer: imageBuffer, dataReady: dataReady, formatDescription: formatDescription, sampleTiming: sampleTiming,
            handler: makeDataReadyHandler)
    }

    private convenience init(
        imageBuffer: CVImageBuffer, dataReady: Bool, formatDescription: CMVideoFormatDescription, sampleTiming: CMSampleTimingInfo,
        handler: CMSampleBufferMakeDataReadyHandler?
    ) throws {
        guard CMVideoFormatDescriptionMatchesImageBuffer(formatDescription, imageBuffer: imageBuffer) else {
            throw Error.invalidMediaFormat
        }
        self.init(
            Contents(image: imageBuffer, format: formatDescription, count: 1, timings: [sampleTiming]), isReady: dataReady, makeReady: handler)
    }

    /// Buffers that go together, with the tags that say which each is.
    public convenience init(
        taggedBuffers: [CMTaggedBuffer], presentationTimeStamp: CMTime, duration: CMTime, formatDescription: CMTaggedBufferGroupFormatDescription
    ) {
        self.init(
            Contents(
                taggedBuffers: taggedBuffers, format: formatDescription, count: 1,
                timings: [CMSampleTimingInfo(duration: duration, presentationTimeStamp: presentationTimeStamp, decodeTimeStamp: .invalid)]))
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
        try self.init(
            dataBuffer: dataBuffer, dataReady: true, formatDescription: formatDescription, numSamples: numSamples,
            presentationTimeStamp: presentationTimeStamp, packetDescriptions: packetDescriptions, handler: nil)
    }

    /// Audio that a closure makes ready.
    public convenience init(
        dataBuffer: CMBlockBuffer?, dataReady: Bool = false, formatDescription: CMFormatDescription, numSamples: CMItemCount,
        presentationTimeStamp: CMTime, packetDescriptions: [AudioStreamPacketDescription],
        makeDataReadyHandler: @escaping CMSampleBufferMakeDataReadyHandler
    ) throws {
        try self.init(
            dataBuffer: dataBuffer, dataReady: dataReady, formatDescription: formatDescription, numSamples: numSamples,
            presentationTimeStamp: presentationTimeStamp, packetDescriptions: packetDescriptions, handler: makeDataReadyHandler)
    }

    private convenience init(
        dataBuffer: CMBlockBuffer?, dataReady: Bool, formatDescription: CMFormatDescription, numSamples: CMItemCount,
        presentationTimeStamp: CMTime, packetDescriptions: [AudioStreamPacketDescription], handler: CMSampleBufferMakeDataReadyHandler?
    ) throws {
        guard packetDescriptions.isEmpty || packetDescriptions.count >= numSamples else { throw Error.invalidEntryCount }
        var made: CMSampleBuffer?
        try Self.check(
            packetDescriptions.withUnsafeBufferPointer { packets in
                CMAudioSampleBufferCreateWithPacketDescriptionsAndMakeDataReadyHandler(
                    nil, dataBuffer, dataReady, formatDescription, numSamples, presentationTimeStamp, packets.isEmpty ? nil : packets.baseAddress,
                    &made, nil)
            })
        self.init(made!.contents, isReady: dataReady, makeReady: handler)
    }

    /// Another buffer of the same samples, sharing their bytes or picture.
    public convenience init(copying sampleBuffer: CMSampleBuffer) throws {
        self.init(sampleBuffer.contents, from: sampleBuffer)
    }

    /// Takes the attachments and readiness of the buffer it's of.
    private convenience init(_ contents: Contents, from other: CMSampleBuffer) {
        self.init(contents)
        takeAttachments(of: other)
        takeReadiness(of: other)
    }

    public convenience init(copying sampleBuffer: CMSampleBuffer, withNewTiming sampleTimings: [CMSampleTimingInfo]) throws {
        var contents = sampleBuffer.contents
        guard [0, 1, contents.count].contains(sampleTimings.count) else { throw Error.invalidEntryCount }
        contents.timings = sampleTimings
        contents.outputTime = nil
        self.init(contents, from: sampleBuffer)
    }

    public convenience init(copying sampleBuffer: CMSampleBuffer, forRange range: Range<Int>) throws {
        let samples = try sampleBuffer.samples(range)
        self.init(samples.contents, from: samples)
    }

    /// Each sample in a buffer of its own.
    public struct SingleSampleBuffers: Sequence, Sendable {

        fileprivate let buffers: [CMSampleBuffer]

        public struct Iterator: IteratorProtocol, Sendable {

            fileprivate var buffers: ArraySlice<CMSampleBuffer>

            public mutating func next() -> CMSampleBuffer? { buffers.popFirst() }
        }

        public func makeIterator() -> Iterator { Iterator(buffers: buffers[...]) }
    }

    public func singleSampleBuffers() throws -> SingleSampleBuffers {
        SingleSampleBuffers(buffers: try singles())
    }

    // MARK: Reading

    public var formatDescription: CMFormatDescription? { format }

    public var imageBuffer: CVImageBuffer? { image }

    public var numSamples: Int { CMSampleBufferGetNumSamples(self) }

    public var presentationTimeStamp: CMTime { presentationTime }

    public var decodeTimeStamp: CMTime { decodeTime }

    public var outputPresentationTimeStamp: CMTime { outputPresentationTime }

    public func setOutputPresentationTimeStamp(_ pts: CMTime) throws {
        try Self.check(setOutputTime(pts))
    }

    public var outputDecodeTimeStamp: CMTime { outputDecodeTime }

    public var outputDuration: CMTime { outputDurationTime }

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
        return timings
    }

    public func outputSampleTimingInfos() throws -> [CMSampleTimingInfo] {
        guard isValid else { throw Error.invalidated }
        return outputTimings
    }

    public func setDataBuffer(_ dataBuffer: CMBlockBuffer) throws {
        try Self.check(attach(data: dataBuffer))
    }

    public var dataReadiness: DataReadiness {
        settle()
    }

    public func setDataReadiness(_ newValue: DataReadiness) throws {
        switch newValue {
        case .ready: try Self.check(setReady())
        case .failed(let status): try Self.check(setFailed(status))
        case .notReady: break
        }
    }

    public func makeDataReady() throws {
        try Self.check(prepareData())
    }

    /// Becomes ready when another's data is, or fails when it fails.
    public func trackDataReadiness(_ sampleBufferToTrack: CMSampleBuffer) throws {
        try Self.check(track(sampleBufferToTrack))
    }

    /// Sets what's told that the buffer is being invalidated, once.
    public func setInvalidateHandler(_ body: @escaping (CMSampleBuffer) throws -> Void) throws {
        try Self.check(setInvalidateHandler { try? body($0) })
    }

    public static var typeID: CFTypeID { CMSampleBufferGetTypeID() }

    public func invalidate() throws {
        try Self.check(markInvalid())
    }

    // MARK: Attachments

    /// Each sample's attachments, to read and to set:
    /// `sampleBuffer.sampleAttachments[0][.notSync] = true`.
    public var sampleAttachments: SampleAttachmentsArray {
        get { SampleAttachmentsArray(buffer: self) }
        set {}
    }

    public struct SampleAttachmentsArray: Collection, Sendable {

        let buffer: CMSampleBuffer

        public var startIndex: Int { 0 }

        public var endIndex: Int { buffer.count }

        public func index(after i: Int) -> Int { i + 1 }

        public subscript(sample: Int) -> PerSampleAttachmentsDictionary {
            get { PerSampleAttachmentsDictionary(buffer: buffer, index: sample) }
            set {}
        }
    }

    /// One sample's attachments, which setting changes in the buffer.
    public struct PerSampleAttachmentsDictionary: Sequence, Sendable {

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
            public static let hevcTemporalLevelInfo = Key(rawValue: kCMSampleAttachmentKey_HEVCTemporalLevelInfo)
            public static let hevcTemporalSubLayerAccess = Key(rawValue: kCMSampleAttachmentKey_HEVCTemporalSubLayerAccess)
            public static let hevcStepwiseTemporalSubLayerAccess = Key(rawValue: kCMSampleAttachmentKey_HEVCStepwiseTemporalSubLayerAccess)
            public static let hevcSyncSampleNALUnitType = Key(rawValue: kCMSampleAttachmentKey_HEVCSyncSampleNALUnitType)
            public static let audioIndependentSampleDecoderRefreshCount = Key(
                rawValue: kCMSampleAttachmentKey_AudioIndependentSampleDecoderRefreshCount)
        }

        public typealias Element = (key: Key, value: Any)

        let buffer: CMSampleBuffer

        let index: Int

        public subscript(key: Key) -> Any? {
            get { buffer.sampleAttachment(key.rawValue as String, at: index) }
            nonmutating set { buffer.setSampleAttachment(key.rawValue as String, newValue, at: index) }
        }

        public struct Iterator: IteratorProtocol, @unchecked Sendable {

            fileprivate var attachments: ArraySlice<(key: Key, value: Any)>

            public mutating func next() -> (key: Key, value: Any)? { attachments.popFirst() }
        }

        public func makeIterator() -> Iterator {
            let attachments = buffer.sampleAttachments(at: index) ?? [:]
            return Iterator(attachments: attachments.compactMap { key, value in (swift(key) as? String).map { (key: Key(rawValue: $0 as NSString), value: value) } }[...])
        }
    }
}
