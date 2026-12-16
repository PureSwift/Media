import CoreVideo
import Foundation

/// What a buffer of a group is: its track, its layer, which eye it's for,
/// or how its picture is packed or projected. A category, by its
/// four-character code, and a value of the category's kind.
public class CMTag: Equatable, CustomStringConvertible, @unchecked Sendable {

    public typealias RawCategory = FourCharCode

    /// A tag's value, as one of the four kinds there are.
    public enum Value: Sendable, Equatable {
        case int64(Int64)
        case float64(Float64)
        case osType(OSType)
        case flags(UInt64)
    }

    public final let rawCategory: RawCategory

    public final let rawTagValue: Value

    public init(rawCategory: RawCategory, rawTagValue: Value) {
        self.rawCategory = rawCategory
        self.rawTagValue = rawTagValue
    }

    /// The tag's value, if it's of `category`.
    public func value<T>(onlyIfMatching category: CMTypedTag<T>.Category) -> T? where T: Sendable {
        rawCategory == category.rawCategory ? category.value(for: rawTagValue) : nil
    }

    public static func == (lhs: CMTag, rhs: CMTag) -> Bool {
        lhs.rawCategory == rhs.rawCategory && lhs.rawTagValue == rhs.rawTagValue
    }

    public var description: String {
        let value = switch rawTagValue {
        case .int64(let number): "\(number) <int64>"
        case .float64(let number): "\(number) <float64>"
        case .osType(let code): "\(describe(code)) <OSType>"
        case .flags(let flags): "0x\(String(flags, radix: 16)) <flags>"
        }
        return "{category:\(describe(rawCategory)) value:\(value)}"
    }
}

/// A tag whose value's type is known.
public class CMTypedTag<TypedValue>: CMTag, @unchecked Sendable where TypedValue: Sendable {

    /// A kind of tag: its code, and how its values are kept.
    public struct Category: Sendable {

        public let rawCategory: RawCategory

        private let typed: @Sendable (CMTag.Value) -> TypedValue?

        private let raw: @Sendable (TypedValue) -> CMTag.Value

        public init(
            rawCategory: RawCategory,
            valueForTagValue: @escaping @Sendable (CMTag.Value) -> TypedValue?,
            tagValueForValue: @escaping @Sendable (TypedValue) -> CMTag.Value
        ) {
            self.rawCategory = rawCategory
            typed = valueForTagValue
            raw = tagValueForValue
        }

        public func value(for tagValue: CMTag.Value) -> TypedValue? { typed(tagValue) }

        public func tagValue(for value: TypedValue) -> CMTag.Value { raw(value) }
    }

    public final let category: Category

    private let typedValue: TypedValue

    public var value: TypedValue { typedValue }

    public init(category: Category, value: TypedValue) {
        self.category = category
        typedValue = value
        super.init(rawCategory: category.rawCategory, rawTagValue: category.tagValue(for: value))
    }
}

// MARK: Values

/// How the pictures of two eyes share one.
public enum CMPackingType: UInt64, Sendable, CVAttachmentValueRepresentable {
    /// They don't.
    case none = 0x6E6F_6E65
    case sideBySide = 0x7369_6465
    case overUnder = 0x6F76_6572
}

/// How a picture's surface is projected on it.
public enum CMProjectionType: UInt64, Sendable, CVAttachmentValueRepresentable {
    case rectangular = 0x7265_6374
    case equirectangular = 0x6571_7569
    case halfEquirectangular = 0x6865_7175
    case fisheye = 0x6669_7368
    case parametricImmersive = 0x7072_696D
}

/// The eyes a picture is for.
public struct CMStereoViewComponents: OptionSet, Sendable, CVAttachmentValueRepresentable {

    public var rawValue: UInt64

    public init(rawValue: UInt64) {
        self.rawValue = rawValue
    }

    public static var leftEye: CMStereoViewComponents { CMStereoViewComponents(rawValue: 1 << 0) }
    public static var rightEye: CMStereoViewComponents { CMStereoViewComponents(rawValue: 1 << 1) }
}

/// What to know of a stereo picture's views.
public struct CMStereoViewInterpretationOptions: OptionSet, Sendable, CVAttachmentValueRepresentable {

    public var rawValue: UInt64

    public init(rawValue: UInt64) {
        self.rawValue = rawValue
    }

    public static var stereoOrderReversed: CMStereoViewInterpretationOptions { CMStereoViewInterpretationOptions(rawValue: 1 << 0) }
    public static var additionalViews: CMStereoViewInterpretationOptions { CMStereoViewInterpretationOptions(rawValue: 1 << 1) }
}

// MARK: Categories

private let mediaTypeCategory: FourCharCode = 0x6D64_6961
private let mediaSubTypeCategory: FourCharCode = 0x6D73_7562
private let trackIDCategory: FourCharCode = 0x7472_616B
private let channelIDCategory: FourCharCode = 0x7663_686E
private let videoLayerIDCategory: FourCharCode = 0x766C_6179
private let pixelFormatCategory: FourCharCode = 0x7069_7866
private let packingTypeCategory: FourCharCode = 0x7061_636B
private let projectionTypeCategory: FourCharCode = 0x7072_6F6A
private let stereoViewCategory: FourCharCode = 0x6579_6573
private let stereoViewInterpretationCategory: FourCharCode = 0x6579_6970

extension CMTypedTag.Category {

    /// A category of codes, as `TypedValue`.
    private static func codes(
        _ category: FourCharCode, _ value: @escaping @Sendable (OSType) -> TypedValue?, _ code: @escaping @Sendable (TypedValue) -> OSType
    ) -> Self {
        Self(rawCategory: category, valueForTagValue: { if case .osType(let raw) = $0 { value(raw) } else { nil } },
             tagValueForValue: { .osType(code($0)) })
    }

    /// A category of numbers.
    private static func numbers(
        _ category: FourCharCode, _ value: @escaping @Sendable (Int64) -> TypedValue?, _ number: @escaping @Sendable (TypedValue) -> Int64
    ) -> Self {
        Self(rawCategory: category, valueForTagValue: { if case .int64(let raw) = $0 { value(raw) } else { nil } },
             tagValueForValue: { .int64(number($0)) })
    }

    /// A category of flags.
    private static func flags(
        _ category: FourCharCode, _ value: @escaping @Sendable (UInt64) -> TypedValue?, _ flags: @escaping @Sendable (TypedValue) -> UInt64
    ) -> Self {
        Self(rawCategory: category, valueForTagValue: { if case .flags(let raw) = $0 { value(raw) } else { nil } },
             tagValueForValue: { .flags(flags($0)) })
    }

    public static var mediaType: CMTypedTag<CMFormatDescription.MediaType>.Category {
        .codes(mediaTypeCategory, { CMFormatDescription.MediaType(rawValue: $0) }, { $0.rawValue })
    }

    public static var mediaSubType: CMTypedTag<CMFormatDescription.MediaSubType>.Category {
        .codes(mediaSubTypeCategory, { CMFormatDescription.MediaSubType(rawValue: $0) }, { $0.rawValue })
    }

    public static var trackID: CMTypedTag<CMPersistentTrackID>.Category {
        .numbers(trackIDCategory, { CMPersistentTrackID(exactly: $0) }, { Int64($0) })
    }

    public static var channelID: CMTypedTag<Int64>.Category {
        .numbers(channelIDCategory, { $0 }, { $0 })
    }

    public static var videoLayerID: CMTypedTag<Int64>.Category {
        .numbers(videoLayerIDCategory, { $0 }, { $0 })
    }

    public static var pixelFormat: CMTypedTag<OSType>.Category {
        .codes(pixelFormatCategory, { $0 }, { $0 })
    }

    public static var packingType: CMTypedTag<CMPackingType>.Category {
        .codes(packingTypeCategory, { CMPackingType(rawValue: UInt64($0)) }, { OSType($0.rawValue) })
    }

    public static var projectionType: CMTypedTag<CMProjectionType>.Category {
        .codes(projectionTypeCategory, { CMProjectionType(rawValue: UInt64($0)) }, { OSType($0.rawValue) })
    }

    public static var stereoView: CMTypedTag<CMStereoViewComponents>.Category {
        .flags(stereoViewCategory, { CMStereoViewComponents(rawValue: $0) }, { $0.rawValue })
    }

    public static var stereoViewInterpretation: CMTypedTag<CMStereoViewInterpretationOptions>.Category {
        .flags(stereoViewInterpretationCategory, { CMStereoViewInterpretationOptions(rawValue: $0) }, { $0.rawValue })
    }
}

extension CMTag {

    public static func mediaType(_ value: CMFormatDescription.MediaType) -> CMTypedTag<CMFormatDescription.MediaType> {
        CMTypedTag(category: .mediaType, value: value)
    }

    public static func mediaSubType(_ value: CMFormatDescription.MediaSubType) -> CMTypedTag<CMFormatDescription.MediaSubType> {
        CMTypedTag(category: .mediaSubType, value: value)
    }

    public static func trackID(_ value: CMPersistentTrackID) -> CMTypedTag<CMPersistentTrackID> {
        CMTypedTag(category: .trackID, value: value)
    }

    public static func channelID(_ value: Int64) -> CMTypedTag<Int64> {
        CMTypedTag(category: .channelID, value: value)
    }

    public static func videoLayerID(_ value: Int64) -> CMTypedTag<Int64> {
        CMTypedTag(category: .videoLayerID, value: value)
    }

    public static func pixelFormat(_ value: OSType) -> CMTypedTag<OSType> {
        CMTypedTag(category: .pixelFormat, value: value)
    }

    public static func packingType(_ value: CMPackingType) -> CMTypedTag<CMPackingType> {
        CMTypedTag(category: .packingType, value: value)
    }

    public static func projectionType(_ value: CMProjectionType) -> CMTypedTag<CMProjectionType> {
        CMTypedTag(category: .projectionType, value: value)
    }

    public static func stereoView(_ value: CMStereoViewComponents) -> CMTypedTag<CMStereoViewComponents> {
        CMTypedTag(category: .stereoView, value: value)
    }

    public static func stereoViewInterpretation(_ value: CMStereoViewInterpretationOptions) -> CMTypedTag<CMStereoViewInterpretationOptions> {
        CMTypedTag(category: .stereoViewInterpretation, value: value)
    }
}

extension Sequence where Element: CMTag {

    /// The tags of `category`.
    public func filter<T>(matchingCategory category: CMTypedTag<T>.Category) -> [CMTypedTag<T>] where T: Sendable {
        compactMap { tag in tag.value(onlyIfMatching: category).map { CMTypedTag(category: category, value: $0) } }
    }

    /// The value of the first tag of `category`.
    public func firstValue<T>(matchingCategory category: CMTypedTag<T>.Category) -> T? where T: Sendable {
        first(matchingCategory: category)?.value
    }

    /// The first tag of `category`.
    public func first<T>(matchingCategory category: CMTypedTag<T>.Category) -> CMTypedTag<T>? where T: Sendable {
        for tag in self {
            if let value = tag.value(onlyIfMatching: category) { return CMTypedTag(category: category, value: value) }
        }
        return nil
    }
}

/// A tag as C has it, which in Swift is `CMTag`.
public struct __CMTag: Hashable, Sendable {

    public var category: UInt32

    public var dataType: UInt32

    public var value: UInt64

    public init(category: UInt32, dataType: UInt32, value: UInt64) {
        self.category = category
        self.dataType = dataType
        self.value = value
    }
}

/// The projection of half a sphere, which is the one tag that Apple's SDK
/// doesn't keep from Swift.
public let kCMTagProjectionTypeHalfEquirectangular = __CMTag(
    category: 0x7072_6F6A, dataType: 5, value: CMProjectionType.halfEquirectangular.rawValue)

// MARK: Buffers

/// A sample or pixel buffer, and the tags that say which of a group it is.
public struct CMTaggedBuffer: CustomStringConvertible, @unchecked Sendable {

    public enum Buffer: @unchecked Sendable {
        case sampleBuffer(CMSampleBuffer)
        case pixelBuffer(CVPixelBuffer)
    }

    public let tags: [CMTag]

    public let buffer: Buffer

    public init(tags: [CMTag], buffer: Buffer) {
        self.tags = tags
        self.buffer = buffer
    }

    public init(tags: [CMTag], sampleBuffer: CMSampleBuffer) {
        self.init(tags: tags, buffer: .sampleBuffer(sampleBuffer))
    }

    public init(tags: [CMTag], pixelBuffer: CVPixelBuffer) {
        self.init(tags: tags, buffer: .pixelBuffer(pixelBuffer))
    }

    public var description: String {
        "tags: \(tags), buffer: \(buffer)"
    }
}

/// Buffers that go together, such as those of two eyes: what Apple's C
/// callbacks are given, and `[CMTaggedBuffer]` is in Swift.
public final class __CMTaggedBufferGroup: Sendable {

    public let taggedBuffers: [CMTaggedBuffer]

    public init(taggedBuffers: [CMTaggedBuffer]) {
        self.taggedBuffers = taggedBuffers
    }
}

// MARK: - Descriptions of groups

extension CMFormatDescription {

    /// A group of buffers, with the tags and format of each.
    public convenience init(taggedBuffers: [CMTaggedBuffer]) {
        self.init(taggedBuffers: taggedBuffers, extensions: nil)
    }

    public convenience init(taggedBuffers: [CMTaggedBuffer], extensions: Extensions?) {
        self.init(
            mediaType: kCMMediaType_TaggedBufferGroup, mediaSubType: kCMMediaType_TaggedBufferGroup, extensions: extensions?.dictionary,
            taggedFormats: taggedBuffers.map { ($0.tags, $0.format) })
    }

    /// Whether a group has as many buffers as the one this was made of,
    /// which is all Apple's looks at: their tags and formats may be others.
    public func matchesTaggedBufferGroup(_ taggedBuffers: [CMTaggedBuffer]) -> Bool {
        taggedFormats?.count == taggedBuffers.count
    }

    /// The tags of each of the buffers that a description of video decodes
    /// to. None are told here.
    public var tagCollections: [[CMTag]]? { nil }
}

extension CMTaggedBuffer {

    /// What its buffer is of.
    fileprivate var format: CMFormatDescription? {
        switch buffer {
        case .sampleBuffer(let buffer): CMSampleBufferGetFormatDescription(buffer)
        case .pixelBuffer(let buffer): try? CMFormatDescription(imageBuffer: buffer)
        }
    }
}
