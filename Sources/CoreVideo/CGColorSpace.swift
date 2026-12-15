import Foundation

// CoreGraphics' types that CoreVideo and VideoToolbox take and give. Linux
// has no CoreGraphics: these say what colors and pixels are, and draw
// nothing.

/// What a color space's components are.
public enum CGColorSpaceModel: Int32, Sendable {
    case unknown = -1
    case monochrome
    case rgb
    case cmyk
    case lab
    case deviceN
    case indexed
    case pattern
    case XYZ
}

/// What colors a picture's numbers are: one CoreGraphics has a name for, or
/// the primaries and the transfer function attached to a buffer.
///
/// Apple's gives any of them as an ICC profile. This gives only the profile
/// it was made from.
public final class CGColorSpace: NSObject, @unchecked Sendable {

    private enum Kind: Hashable {
        case named(String)
        case attached(primaries: String, transferFunction: String, gamma: Double?)
        case profile(Data)
    }

    private let kind: Kind

    private init(_ kind: Kind) {
        self.kind = kind
    }

    /// Nil for a name that's no color space's.
    public convenience init?(name: CFString) {
        guard Self.known[name as String] != nil else { return nil }
        self.init(.named(name as String))
    }

    /// The color space an RGB profile describes, without its name, unlike
    /// Apple's; nil for data that isn't an ICC profile.
    public convenience init?(iccData: CFData) {
        let data = iccData as Data
        // The header: 128 bytes, with the profile's signature at 36.
        guard data.count >= 128, data.dropFirst(36).prefix(4).elementsEqual("acsp".utf8),
            data.dropFirst(16).prefix(4).elementsEqual("RGB ".utf8)
        else { return nil }
        self.init(.profile(data))
    }

    /// The color space of a buffer with these attached, under its name if it
    /// has one.
    init(primaries: String, transferFunction: String, gamma: Double?) {
        let name = Self.names.first { $0.primaries == primaries && $0.transferFunction == transferFunction }?.name
        kind = name.map { .named($0) } ?? .attached(primaries: primaries, transferFunction: transferFunction, gamma: gamma)
    }

    /// Its name, if it has one.
    public var name: CFString? {
        guard case .named(let name) = kind else { return nil }
        return name as CFString
    }

    public var model: CGColorSpaceModel { isGray ? .monochrome : .rgb }

    public var numberOfComponents: Int { isGray ? 1 : 3 }

    /// Whether it holds colors well past sRGB's.
    public var isWideGamutRGB: Bool {
        switch kind {
        case .named(let name): Self.known[name]?.isWide ?? false
        case .attached(let primaries, _, _): Self.widePrimaries.contains(primaries)
        case .profile: false
        }
    }

    /// Whether pictures can be drawn in it, as in any here.
    public var supportsOutput: Bool { true }

    /// The profile it was made from, if it was.
    public func copyICCData() -> CFData? {
        guard case .profile(let data) = kind else { return nil }
        return data as CFData
    }

    public override func isEqual(_ object: Any?) -> Bool { (object as? CGColorSpace)?.kind == kind }

    public override var hash: Int { kind.hashValue }

    private var isGray: Bool {
        guard case .named(let name) = kind else { return false }
        return Self.known[name]?.isGray ?? false
    }

    // MARK: Those with names

    public nonisolated(unsafe) static let sRGB: CFString = "kCGColorSpaceSRGB"
    public nonisolated(unsafe) static let linearSRGB: CFString = "kCGColorSpaceLinearSRGB"
    public nonisolated(unsafe) static let extendedSRGB: CFString = "kCGColorSpaceExtendedSRGB"
    public nonisolated(unsafe) static let extendedLinearSRGB: CFString = "kCGColorSpaceExtendedLinearSRGB"
    public nonisolated(unsafe) static let genericRGBLinear: CFString = "kCGColorSpaceGenericRGBLinear"
    public nonisolated(unsafe) static let adobeRGB1998: CFString = "kCGColorSpaceAdobeRGB1998"
    public nonisolated(unsafe) static let displayP3: CFString = "kCGColorSpaceDisplayP3"
    public nonisolated(unsafe) static let displayP3_PQ: CFString = "kCGColorSpaceDisplayP3_PQ"
    public nonisolated(unsafe) static let displayP3_HLG: CFString = "kCGColorSpaceDisplayP3_HLG"
    public nonisolated(unsafe) static let extendedLinearDisplayP3: CFString = "kCGColorSpaceExtendedLinearDisplayP3"
    public nonisolated(unsafe) static let dcip3: CFString = "kCGColorSpaceDCIP3"
    public nonisolated(unsafe) static let itur_709: CFString = "kCGColorSpaceITUR_709"
    public nonisolated(unsafe) static let itur_2020: CFString = "kCGColorSpaceITUR_2020"
    public nonisolated(unsafe) static let itur_2100_PQ: CFString = "kCGColorSpaceITUR_2100_PQ"
    public nonisolated(unsafe) static let itur_2100_HLG: CFString = "kCGColorSpaceITUR_2100_HLG"
    public nonisolated(unsafe) static let extendedLinearITUR_2020: CFString = "kCGColorSpaceExtendedLinearITUR_2020"
    public nonisolated(unsafe) static let genericGrayGamma2_2: CFString = "kCGColorSpaceGenericGrayGamma2_2"
    public nonisolated(unsafe) static let linearGray: CFString = "kCGColorSpaceLinearGray"

    private static let known: [String: (isGray: Bool, isWide: Bool)] = {
        var known: [String: (isGray: Bool, isWide: Bool)] = ["kCGColorSpaceCoreMedia709": (false, false)]
        for name in [sRGB, linearSRGB, extendedSRGB, extendedLinearSRGB, genericRGBLinear, itur_709] { known[name as String] = (false, false) }
        for name in [
            adobeRGB1998, displayP3, displayP3_PQ, displayP3_HLG, extendedLinearDisplayP3, dcip3, itur_2020, itur_2100_PQ, itur_2100_HLG,
            extendedLinearITUR_2020,
        ] { known[name as String] = (false, true) }
        for name in [genericGrayGamma2_2, linearGray] { known[name as String] = (true, false) }
        return known
    }()

    /// The names of what's attached, as Apple's gives them.
    private static let names: [(primaries: String, transferFunction: String, name: String)] = {
        let p3 = kCVImageBufferColorPrimaries_P3_D65 as String, wide = kCVImageBufferColorPrimaries_ITU_R_2020 as String
        let pq = kCVImageBufferTransferFunction_SMPTE_ST_2084_PQ as String, hlg = kCVImageBufferTransferFunction_ITU_R_2100_HLG as String
        let linear = kCVImageBufferTransferFunction_Linear as String
        return [
            (kCVImageBufferColorPrimaries_ITU_R_709_2 as String, kCVImageBufferTransferFunction_ITU_R_709_2 as String, "kCGColorSpaceCoreMedia709"),
            (p3, pq, displayP3_PQ as String), (p3, hlg, displayP3_HLG as String), (p3, linear, extendedLinearDisplayP3 as String),
            (wide, pq, itur_2100_PQ as String), (wide, hlg, itur_2100_HLG as String), (wide, linear, extendedLinearITUR_2020 as String),
        ]
    }()

    private static let widePrimaries: Set<String> = [
        kCVImageBufferColorPrimaries_P3_D65 as String, kCVImageBufferColorPrimaries_DCI_P3 as String, kCVImageBufferColorPrimaries_ITU_R_2020 as String,
    ]
}

// MARK: - Buffers' color spaces

extension CGColorSpace: CVAttachmentValueRepresentable {}

extension CVAttachmentValueRepresentable where Self: NSObject {

    public static func makeFromRawAttachmentValue(_ repr: CVAttachmentRawValue) -> Self? { repr.object as? Self }

    public var rawAttachmentValueRepresentation: CVAttachmentRawValue { CVAttachmentRawValue(self) }
}

extension CVImageBufferRepresentable where Self: ~Copyable {

    /// The color space attached to the picture, if one is.
    public var colorSpace: CGColorSpace? { CVImageBufferGetColorSpace(unsafeBuffer)?.takeUnretainedValue() }
}

/// The color space attached to a picture as `kCVImageBufferCGColorSpaceKey`,
/// which the picture keeps. What else is attached doesn't say:
/// `CVImageBufferCreateColorSpaceFromAttachments` makes one of that.
@discardableResult
public func CVImageBufferGetColorSpace(_ imageBuffer: CVImageBuffer) -> Unmanaged<CGColorSpace>? {
    (CVBufferCopyAttachment(imageBuffer, kCVImageBufferCGColorSpaceKey, nil) as? CGColorSpace).map { Unmanaged.passUnretained($0) }
}

/// The color space of a picture with these attached: its ICC profile's, or
/// that of its primaries and its transfer function. Nil without them.
@discardableResult
public func CVImageBufferCreateColorSpaceFromAttachments(_ attachments: CFDictionary) -> Unmanaged<CGColorSpace>? {
    if let profile = attachments[kCVImageBufferICCProfileKey] {
        guard let data = CVAttachmentRawValue.object(profile) as? NSData else { return nil }
        return CGColorSpace(iccData: data).map { Unmanaged.passRetained($0) }
    }
    guard let primaries = attachments[kCVImageBufferColorPrimariesKey].flatMap(CVAttachmentRawValue.object) as? NSString,
        let transferFunction = attachments[kCVImageBufferTransferFunctionKey].flatMap(CVAttachmentRawValue.object) as? NSString
    else { return nil }
    let gamma = attachments[kCVImageBufferGammaLevelKey].flatMap(CVAttachmentRawValue.object) as? NSNumber
    return Unmanaged.passRetained(
        CGColorSpace(primaries: primaries as String, transferFunction: transferFunction as String, gamma: gamma?.doubleValue))
}
