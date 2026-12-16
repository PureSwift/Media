import CoreAudioTypes
import CoreVideo
import Foundation

// Sample buffers as Swift values, whose data is ready, and whose type says
// what they're of.

extension CMSampleBuffer {

    /// What a sample buffer is of.
    public enum ContentType: Sendable, Hashable {

        /// No samples: only a time.
        case markerOnly

        /// Samples whose bytes are in a file.
        case sampleReference

        case dataBuffer

        case pixelBuffer

        case taggedBuffers
    }

    /// What a `CMReadySampleBuffer` can be of.
    public protocol Content: Sendable {}

    /// Content of any number of samples.
    public protocol MultiSampleContent: Content {}

    /// Content that a format description always goes with.
    public protocol ContentWithFormatDescription: Content {}

    /// Content of any type.
    public enum DynamicContent: Sendable, MultiSampleContent {

        case markerOnly

        case sampleReference(CMSampleDataReference)

        case dataBuffer(CMReadOnlyDataBlockBuffer)

        case pixelBuffer(CVReadOnlyPixelBuffer)

        case taggedBuffers([CMTaggedDynamicBuffer])
    }

    public var contentType: ContentType {
        let contents = contents
        if contents.taggedBuffers != nil { return .taggedBuffers }
        if contents.image != nil { return .pixelBuffer }
        if contents.data != nil { return .dataBuffer }
        return contents.count > 0 ? .sampleReference : .markerOnly
    }
}

extension Never: CMSampleBuffer.Content {}

extension CMReadOnlyDataBlockBuffer: CMSampleBuffer.MultiSampleContent, CMSampleBuffer.ContentWithFormatDescription {}

extension CVReadOnlyPixelBuffer: CMSampleBuffer.ContentWithFormatDescription {}

extension Array: CMSampleBuffer.Content, CMSampleBuffer.ContentWithFormatDescription where Element == CMTaggedDynamicBuffer {}

/// Where samples' bytes are in a file.
public struct CMSampleDataReference: Sendable, Hashable, CMSampleBuffer.MultiSampleContent, CMSampleBuffer.ContentWithFormatDescription {

    public var containerLocation: URL

    /// Where the first sample starts.
    public var byteOffset: Int

    public init(containerLocation: URL, byteOffset: Int) {
        self.containerLocation = containerLocation
        self.byteOffset = byteOffset
    }
}

// MARK: - The buffer

/// A sample buffer whose data is ready. It's a value: changing one leaves
/// its copies as they were, and shares the data with them.
public struct CMReadySampleBuffer<Content>: Sendable where Content: CMSampleBuffer.Content {

    fileprivate var buffer: CMSampleBuffer

    fileprivate init(_ buffer: CMSampleBuffer) {
        self.buffer = buffer
    }

    /// Takes a buffer that nothing else is to change, and that has to be of
    /// a type.
    fileprivate init(_ buffer: CMSampleBuffer, of type: CMSampleBuffer.ContentType) {
        precondition(buffer.isReady, "the sample buffer's data isn't ready")
        precondition(buffer.contentType == type, "the sample buffer is of something else")
        self.buffer = buffer
    }

    /// Changes what it's of, for this value only.
    fileprivate mutating func change(_ change: (inout CMSampleBuffer.Contents) -> Void) {
        var contents = buffer.contents
        change(&contents)
        buffer = buffer.copy(contents, allAttachments: true)
    }

    public var contentType: CMSampleBuffer.ContentType { buffer.contentType }

    /// Calls `body` with the buffer, which it's not to change.
    public func withUnsafeSampleBuffer<R: ~Copyable>(_ body: (CMSampleBuffer) throws -> sending R) rethrows -> sending R {
        try body(buffer)
    }

    @_disfavoredOverload
    public var formatDescription: CMFormatDescription? { buffer.format }

    public var duration: CMTime { buffer.duration }

    public var presentationTimeStamp: CMTime { buffer.presentationTime }

    public var decodeTimeStamp: CMTime { buffer.decodeTime }

    public var outputDuration: CMTime { buffer.outputDurationTime }

    public var outputPresentationTimeStamp: CMTime {
        get { buffer.outputPresentationTime }
        set { change { $0.outputTime = newValue.isValid ? newValue : nil } }
    }

    public var outputDecodeTimeStamp: CMTime { buffer.outputDecodeTime }

    public typealias Attachments = CVAttachmentAccess<CMSampleBufferAttachmentKeyDefinitions>

    public var attachments: Attachments {
        _read { yield CVAttachmentAccess(buffer) }
        _modify {
            if !isKnownUniquelyReferenced(&buffer) { change { _ in } }
            var attachments = Attachments(buffer)
            yield &attachments
        }
    }
}

extension CMReadySampleBuffer where Content: CMSampleBuffer.ContentWithFormatDescription {

    public var formatDescription: CMFormatDescription {
        get { buffer.format! }
        set { change { $0.format = newValue } }
    }
}

extension CMReadySampleBuffer {

    /// The first sample's times, of which it may be the only one.
    fileprivate var timing: CMSampleTimingInfo {
        get { buffer.timings.first ?? .invalid }
        set { change { $0.timings = [newValue] } }
    }

    fileprivate var firstAttachments: CMSampleBuffer.SampleAttachments {
        get { buffer.sampleAttachments(at: 0).map { CMSampleBuffer.SampleAttachments(sendable($0)) } ?? CMSampleBuffer.SampleAttachments() }
        set { change { $0.sampleAttachments = [dictionary(newValue.dictionaryRepresentation)] } }
    }
}

extension CMReadySampleBuffer where Content: CMSampleBuffer.MultiSampleContent {

    public var sampleCount: Int { buffer.count }

    /// Each sample's size, times and attachments.
    public var sampleProperties: CMSampleBuffer.SamplePropertiesCollection {
        get {
            let contents = buffer.contents
            let attachments = contents.sampleAttachments.flatMap { all in
                all.allSatisfy { $0.count == 0 } ? nil : all.map { CMSampleBuffer.SampleAttachments(sendable($0)) }
            }
            return CMSampleBuffer.SamplePropertiesCollection(
                sampleCount: contents.count,
                sizes: contents.sizes.isEmpty ? nil : contents.sizes.count == 1 ? .uniform(contents.sizes[0]) : .distinct(contents.sizes),
                timings: contents.timings.perSample, attachments: attachments)
        }
        set { change { $0.set(newValue) } }
    }

    public var totalSampleSize: Int { buffer.totalSize }

    /// The samples' times as they're output: trimmed, at their speed.
    public var outputSampleTimings: CMSampleBuffer.TimingPerSample? { buffer.outputTimings.perSample }

    /// Each sample in a buffer of its own, without attachments to the
    /// whole; the buffer itself if it can't be split.
    public func splitSamples() -> [CMReadySampleBuffer<Content>] {
        guard buffer.count != 1, let buffers = try? buffer.singles() else { return [self] }
        return buffers.map { CMReadySampleBuffer($0) }
    }
}

extension [CMSampleTimingInfo] {

    /// One for all of them where there's one.
    fileprivate var perSample: CMSampleBuffer.TimingPerSample? {
        isEmpty ? nil : count == 1 ? .sequential(startingAt: self[0]) : .distinct(self)
    }
}

extension CMSampleBuffer.Contents {

    fileprivate init(format: CMFormatDescription, _ properties: CMSampleBuffer.SamplePropertiesCollection) {
        self.init(format: format)
        set(properties)
    }

    fileprivate mutating func set(_ properties: CMSampleBuffer.SamplePropertiesCollection) {
        count = properties.count
        sizes =
            switch properties.sizes {
            case nil: []
            case .uniform(let size)?: [size]
            case .distinct(let sizes)?: sizes
            }
        timings =
            switch properties.timings {
            case nil: []
            case .sequential(let first)?: [first]
            case .distinct(let timings)?: timings
            }
        sampleAttachments = properties.attachments.map { $0.map { dictionary($0.dictionaryRepresentation) } }
        // They were where packets of other sizes are.
        packets = nil
    }
}

// MARK: - Any content

extension CMReadySampleBuffer where Content == CMSampleBuffer.DynamicContent {

    public init(unsafeBuffer: sending CMSampleBuffer) {
        self.init(unsafeBuffer, of: unsafeBuffer.contentType)
    }

    public init(_ other: CMReadySampleBuffer<some CMSampleBuffer.Content>) {
        self.init(other.buffer)
    }

    public var content: CMSampleBuffer.DynamicContent {
        get {
            switch contentType {
            case .markerOnly: .markerOnly
            case .sampleReference: .sampleReference(buffer.dataReference)
            case .dataBuffer: .dataBuffer(CMReadOnlyDataBlockBuffer(sharing: buffer.data!))
            case .pixelBuffer: .pixelBuffer(CVReadOnlyPixelBuffer(unsafeBuffer: buffer.image!))
            case .taggedBuffers: .taggedBuffers(buffer.dynamicBuffers)
            }
        }
        set {
            change {
                $0.data = nil
                $0.image = nil
                $0.taggedBuffers = nil
                switch newValue {
                case .markerOnly: $0.count = 0
                case .sampleReference: $0.count = max($0.count, 1)
                case .dataBuffer(let data): $0.data = data.buffer
                case .pixelBuffer(let pixels): $0.set(pixels)
                case .taggedBuffers(let buffers): $0.set(buffers)
                }
            }
            if case .sampleReference(let reference) = newValue { buffer.dataReference = reference }
        }
    }
}

// MARK: - A marker

extension CMReadySampleBuffer where Content == Never {

    public init(unsafeMarkerOnlySampleBuffer unsafeBuffer: sending CMSampleBuffer) {
        self.init(unsafeBuffer, of: .markerOnly)
    }

    /// Nil for one that has samples.
    public init?(_ other: CMReadySampleBuffer<CMSampleBuffer.DynamicContent>) {
        guard other.contentType == .markerOnly else { return nil }
        self.init(other.buffer)
    }

    /// No samples at a time, which attachments can say something of.
    public init(markerAt markerTime: CMTime, duration: CMTime = .invalid) {
        self.init(
            CMSampleBuffer(
                CMSampleBuffer.Contents(timings: [
                    CMSampleTimingInfo(duration: duration, presentationTimeStamp: markerTime, decodeTimeStamp: .invalid)
                ])))
    }

    public var markerTimeStamp: CMTime {
        get { timing.presentationTimeStamp }
        set { timing.presentationTimeStamp = newValue }
    }

    public var duration: CMTime {
        get { timing.duration }
        set { timing.duration = newValue }
    }
}

// MARK: - Bytes

extension CMReadySampleBuffer where Content == CMReadOnlyDataBlockBuffer {

    public init(unsafeWithDataBuffer unsafeBuffer: sending CMSampleBuffer) {
        self.init(unsafeBuffer, of: .dataBuffer)
    }

    /// Nil for one of something else.
    public init?(_ other: CMReadySampleBuffer<CMSampleBuffer.DynamicContent>) {
        guard other.contentType == .dataBuffer else { return nil }
        self.init(other.buffer)
    }

    public init(dataBuffer content: Content, formatDescription: CMFormatDescription, sampleProperties: CMSampleBuffer.SamplePropertiesCollection) {
        var contents = CMSampleBuffer.Contents(format: formatDescription, sampleProperties)
        contents.data = content.buffer
        self.init(CMSampleBuffer(contents))
    }

    /// Frames of linear PCM.
    public init(audioDataBuffer content: Content, formatDescription: CMAudioFormatDescription, sampleCount: Int, presentationTimeStamp: CMTime) {
        self.init(audio: content, formatDescription, sampleCount, presentationTimeStamp, [])
    }

    /// Packets of coded audio.
    public init(
        compressedAudioDataBuffer content: Content, formatDescription: CMAudioFormatDescription, presentationTimeStamp: CMTime,
        packetDescriptions: [AudioStreamPacketDescription]
    ) {
        self.init(audio: content, formatDescription, packetDescriptions.count, presentationTimeStamp, packetDescriptions)
    }

    private init(
        audio content: Content, _ format: CMAudioFormatDescription, _ count: Int, _ time: CMTime, _ packets: [AudioStreamPacketDescription]
    ) {
        do {
            self.init(
                try CMSampleBuffer(
                    dataBuffer: content.buffer, formatDescription: format, numSamples: count, presentationTimeStamp: time,
                    packetDescriptions: packets))
        } catch {
            preconditionFailure("the format isn't of such audio: \(error)")
        }
    }

    public var content: CMReadOnlyDataBlockBuffer {
        get { CMReadOnlyDataBlockBuffer(sharing: buffer.data!) }
        set { change { $0.data = newValue.buffer } }
    }

    /// Where each packet of coded audio is; nil for linear PCM.
    public var audioStreamPacketDescriptions: [AudioStreamPacketDescription]? {
        let packets = buffer.packets
        return packets.isEmpty ? nil : packets
    }

    /// Copies frames of linear PCM to a list whose buffers have exactly
    /// their size.
    public func copyPCMData(fromRange range: Range<Int>, into bufferList: UnsafeMutablePointer<AudioBufferList>) throws {
        try buffer.copyPCMData(fromRange: range, into: bufferList)
    }
}

// MARK: - Bytes in a file

extension CMSampleBuffer {

    /// Where its samples are, which attachments say.
    fileprivate var dataReference: CMSampleDataReference {
        get {
            CMSampleDataReference(
                containerLocation: rawAttachment(kCMSampleBufferAttachmentKey_SampleReferenceURL as String)
                    .flatMap { URL.makeFromRawAttachmentValue($0.value) } ?? URL(fileURLWithPath: "/"),
                byteOffset: rawAttachment(kCMSampleBufferAttachmentKey_SampleReferenceByteOffset as String)
                    .flatMap { Int.makeFromRawAttachmentValue($0.value) } ?? 0)
        }
        set {
            setRawAttachment(
                kCMSampleBufferAttachmentKey_SampleReferenceURL as String, newValue.containerLocation.rawAttachmentValueRepresentation,
                mode: .shouldPropagate)
            setRawAttachment(
                kCMSampleBufferAttachmentKey_SampleReferenceByteOffset as String, newValue.byteOffset.rawAttachmentValueRepresentation,
                mode: .shouldPropagate)
        }
    }
}

extension CMReadySampleBuffer where Content == CMSampleDataReference {

    public init(unsafeSampleDataReferenceBuffer unsafeBuffer: sending CMSampleBuffer) {
        self.init(unsafeBuffer, of: .sampleReference)
    }

    public init(
        sampleDataReference content: Content, formatDescription: CMFormatDescription, sampleProperties: CMSampleBuffer.SamplePropertiesCollection
    ) {
        self.init(CMSampleBuffer(CMSampleBuffer.Contents(format: formatDescription, sampleProperties)))
        buffer.dataReference = content
    }

    public var content: CMSampleDataReference {
        get { buffer.dataReference }
        set {
            change { _ in }
            buffer.dataReference = newValue
        }
    }
}

// MARK: - A picture

extension CMSampleBuffer.Contents {

    /// Makes it of a picture, with a format that's the picture's.
    fileprivate mutating func set(_ pixels: CVReadOnlyPixelBuffer) {
        image = pixels.withUnsafeBuffer { $0 }
        count = 1
        if let image, format.map({ CMVideoFormatDescriptionMatchesImageBuffer($0, imageBuffer: image) }) != true {
            format = CMFormatDescription(pixelBuffer: pixels)
        }
    }

    fileprivate mutating func set(_ buffers: [CMTaggedDynamicBuffer]) {
        taggedBuffers = buffers.map(\.tagged)
        count = 1
        if format?.matchesTaggedBufferGroup(buffers) != true { format = CMFormatDescription(taggedBuffers: buffers) }
    }
}

extension CMReadySampleBuffer where Content == CVReadOnlyPixelBuffer {

    public init(unsafeWithPixelBuffer unsafeBuffer: sending CMSampleBuffer) {
        self.init(unsafeBuffer, of: .pixelBuffer)
    }

    /// Nil for one of something else.
    public init?(_ other: CMReadySampleBuffer<CMSampleBuffer.DynamicContent>) {
        guard other.contentType == .pixelBuffer else { return nil }
        self.init(other.buffer)
    }

    /// A picture. Its format is made from it if there's none, and has to
    /// match it.
    public init(
        pixelBuffer content: Content, formatDescription: CMVideoFormatDescription? = nil, presentationTimeStamp: CMTime, duration: CMTime = .invalid
    ) {
        let format = formatDescription ?? CMFormatDescription(pixelBuffer: content)
        do {
            self.init(
                try CMSampleBuffer(
                    imageBuffer: content.withUnsafeBuffer { $0 }, formatDescription: format,
                    sampleTiming: CMSampleTimingInfo(duration: duration, presentationTimeStamp: presentationTimeStamp, decodeTimeStamp: .invalid)))
        } catch {
            preconditionFailure("the format isn't the picture's: \(error)")
        }
    }

    public var content: CVReadOnlyPixelBuffer {
        get { CVReadOnlyPixelBuffer(unsafeBuffer: buffer.image!) }
        set { change { $0.set(newValue) } }
    }

    public var presentationTimeStamp: CMTime {
        get { timing.presentationTimeStamp }
        set { timing.presentationTimeStamp = newValue }
    }

    public var duration: CMTime {
        get { timing.duration }
        set { timing.duration = newValue }
    }

    public var sampleAttachments: CMSampleBuffer.SampleAttachments {
        get { firstAttachments }
        set { firstAttachments = newValue }
    }
}

// MARK: - Buffers with tags

extension CMSampleBuffer {

    fileprivate var dynamicBuffers: [CMTaggedDynamicBuffer] {
        (taggedBuffers ?? []).map { CMTaggedDynamicBuffer($0) }
    }
}

extension CMReadySampleBuffer where Content == [CMTaggedDynamicBuffer] {

    public init(unsafeWithTaggedBuffers unsafeBuffer: sending CMSampleBuffer) {
        self.init(unsafeBuffer, of: .taggedBuffers)
    }

    /// Nil for one of something else.
    public init?(_ other: CMReadySampleBuffer<CMSampleBuffer.DynamicContent>) {
        guard other.contentType == .taggedBuffers else { return nil }
        self.init(other.buffer)
    }

    public init(
        taggedBuffers content: Content, formatDescription: CMTaggedBufferGroupFormatDescription? = nil, presentationTimeStamp: CMTime,
        duration: CMTime = .invalid
    ) {
        self.init(
            CMSampleBuffer(
                taggedBuffers: content.map(\.tagged), presentationTimeStamp: presentationTimeStamp, duration: duration,
                formatDescription: formatDescription ?? CMFormatDescription(taggedBuffers: content)))
    }

    public var content: [CMTaggedDynamicBuffer] {
        get { buffer.dynamicBuffers }
        set { change { $0.set(newValue) } }
    }

    public var presentationTimeStamp: CMTime {
        get { timing.presentationTimeStamp }
        set { timing.presentationTimeStamp = newValue }
    }

    public var duration: CMTime {
        get { timing.duration }
        set { timing.duration = newValue }
    }

    public var sampleAttachments: CMSampleBuffer.SampleAttachments {
        get { firstAttachments }
        set { firstAttachments = newValue }
    }
}

/// A picture, or samples, with the tags that say which of a group it is.
public struct CMTaggedDynamicBuffer: Sendable {

    public enum Content: Sendable {

        case pixelBuffer(CVReadOnlyPixelBuffer)

        case pixelSampleBuffer(CMReadySampleBuffer<CVReadOnlyPixelBuffer>)

        case dataSampleBuffer(CMReadySampleBuffer<CMReadOnlyDataBlockBuffer>)
    }

    public var tags: [CMTag]

    public var content: Content

    public init(tags: [CMTag], content: Content) {
        self.tags = tags
        self.content = content
    }

    public init(tags: [CMTag], content: CVReadOnlyPixelBuffer) {
        self.init(tags: tags, content: .pixelBuffer(content))
    }

    public init(tags: [CMTag], content: CMReadySampleBuffer<CVReadOnlyPixelBuffer>) {
        self.init(tags: tags, content: .pixelSampleBuffer(content))
    }

    public init(tags: [CMTag], content: CMReadySampleBuffer<CMReadOnlyDataBlockBuffer>) {
        self.init(tags: tags, content: .dataSampleBuffer(content))
    }

    /// Takes a buffer that nothing else is to change, of a picture or of
    /// bytes.
    public init(unsafeBuffer: sending CMTaggedBuffer) {
        self.init(unsafeBuffer)
    }

    fileprivate init(_ tagged: CMTaggedBuffer) {
        switch tagged.buffer {
        case .pixelBuffer(let pixels): self.init(tags: tagged.tags, content: CVReadOnlyPixelBuffer(unsafeBuffer: pixels))
        case .sampleBuffer(let samples) where samples.image != nil:
            self.init(tags: tagged.tags, content: CMReadySampleBuffer<CVReadOnlyPixelBuffer>(samples, of: .pixelBuffer))
        case .sampleBuffer(let samples):
            self.init(tags: tagged.tags, content: CMReadySampleBuffer<CMReadOnlyDataBlockBuffer>(samples, of: .dataBuffer))
        }
    }

    fileprivate var tagged: CMTaggedBuffer {
        switch content {
        case .pixelBuffer(let pixels): CMTaggedBuffer(tags: tags, pixelBuffer: pixels.withUnsafeBuffer { $0 })
        case .pixelSampleBuffer(let samples): CMTaggedBuffer(tags: tags, sampleBuffer: samples.buffer)
        case .dataSampleBuffer(let samples): CMTaggedBuffer(tags: tags, sampleBuffer: samples.buffer)
        }
    }

    public func withUnsafeTaggedBuffer<R>(_ body: (CMTaggedBuffer) throws -> sending R) rethrows -> sending R {
        try body(tagged)
    }
}

extension Array where Element == CMTaggedDynamicBuffer {

    public func withUnsafeTaggedBuffers<R: ~Copyable>(_ body: ([CMTaggedBuffer]) throws -> sending R) rethrows -> sending R {
        try body(map(\.tagged))
    }
}

// MARK: - Descriptions

extension CMFormatDescription {

    public convenience init(pixelBuffer: CVReadOnlyPixelBuffer) {
        self.init(picture: pixelBuffer.withUnsafeBuffer { $0 })
    }

    public convenience init(pixelBuffer: borrowing CVMutablePixelBuffer) {
        self.init(picture: pixelBuffer.withUnsafeBuffer { $0 })
    }

    /// Every pixel buffer has a description.
    private convenience init(picture: CVPixelBuffer) {
        try! self.init(imageBuffer: picture)
    }

    /// A group of buffers, with the tags and format of each.
    public convenience init(taggedBuffers: [CMTaggedDynamicBuffer], extensions: Extensions? = nil) {
        self.init(taggedBuffers: taggedBuffers.map(\.tagged), extensions: extensions)
    }

    /// Whether a group has as many buffers as the one this was made of.
    public func matchesTaggedBufferGroup(_ taggedBuffers: [CMTaggedDynamicBuffer]) -> Bool {
        matchesTaggedBufferGroup(taggedBuffers.map(\.tagged))
    }
}
