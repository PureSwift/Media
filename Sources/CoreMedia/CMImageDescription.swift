// Image descriptions: what QuickTime and ISO files say of video.

import Foundation

/// A failure of the functions that read and write sample descriptions.
func bridgeError(_ status: OSStatus) -> NSError { osStatusError(status) }

/// How a description's name is encoded, of the ways Foundation has.
private struct NameEncoding {

    var encoding: CFStringEncoding

    /// Foundation's; nil for Mac OS Roman, and others are UTF-8.
    private var foundation: String.Encoding? {
        switch CFStringBuiltInEncodings(rawValue: encoding) {
        case .macRoman: nil
        case .windowsLatin1: .windowsCP1252
        case .isoLatin1: .isoLatin1
        case .nextStepLatin: .nextstep
        case .ASCII: .ascii
        default: .utf8
        }
    }

    func bytes(_ name: String) -> [UInt8] {
        guard let foundation else { return macRoman(name) ?? [] }
        return Array(name.data(using: foundation) ?? Data())
    }

    func name(_ bytes: some Sequence<UInt8>) -> String? {
        guard let foundation else { return string(macRoman: bytes) }
        return String(data: Data(bytes), encoding: foundation)
    }
}

/// ProRes's codes, which only QuickTime's files have.
private let proResCodecs: Set<CMVideoCodecType> = [
    kCMVideoCodecType_AppleProRes4444XQ, kCMVideoCodecType_AppleProRes4444, kCMVideoCodecType_AppleProRes422HQ, kCMVideoCodecType_AppleProRes422,
    kCMVideoCodecType_AppleProRes422LT, kCMVideoCodecType_AppleProRes422Proxy, kCMVideoCodecType_AppleProResRAW,
    kCMVideoCodecType_AppleProResRAWHQ,
]

/// QuickTime's code for pixels that aren't compressed, whose format its
/// depth says.
private let rawCode = fourCharCode("raw ")

/// ISO's code for JPEG.
private let isoJPEGCode = fourCharCode("mjpg")

/// How fields go together, by the number that a `fiel` atom has.
private nonisolated(unsafe) let fieldDetails: [(Int, CFString)] = [
    (1, kCMFormatDescriptionFieldDetail_TemporalTopFirst), (6, kCMFormatDescriptionFieldDetail_TemporalBottomFirst),
    (9, kCMFormatDescriptionFieldDetail_SpatialFirstLineEarly), (14, kCMFormatDescriptionFieldDetail_SpatialFirstLineLate),
]

/// Where chroma samples are, by the number that a `chrm` atom has.
private nonisolated(unsafe) let chromaLocations: [(Int, CFString)] = [
    (0, kCVImageBufferChromaLocation_Left), (1, kCVImageBufferChromaLocation_Center), (2, kCVImageBufferChromaLocation_TopLeft),
    (3, kCVImageBufferChromaLocation_Top), (4, kCVImageBufferChromaLocation_BottomLeft), (5, kCVImageBufferChromaLocation_Bottom),
    (255, kCVImageBufferChromaLocation_DV420),
]

/// A clean aperture's numbers, in the order that a `clap` atom has them:
/// the key of each and of it as a fraction.
private nonisolated(unsafe) let apertureKeys: [(CFString, CFString)] = [
    (kCVImageBufferCleanApertureWidthKey, kCMFormatDescriptionKey_CleanApertureWidthRational),
    (kCVImageBufferCleanApertureHeightKey, kCMFormatDescriptionKey_CleanApertureHeightRational),
    (kCVImageBufferCleanApertureHorizontalOffsetKey, kCMFormatDescriptionKey_CleanApertureHorizontalOffsetRational),
    (kCVImageBufferCleanApertureVerticalOffsetKey, kCMFormatDescriptionKey_CleanApertureVerticalOffsetRational),
]

/// Atoms that are an extension as they are.
private nonisolated(unsafe) let dataAtoms: [(String, CFString)] = [
    ("mdcv", kCMFormatDescriptionExtension_MasteringDisplayColorVolume), ("clli", kCMFormatDescriptionExtension_ContentLightLevelInfo),
    ("amve", kCMFormatDescriptionExtension_AmbientViewingEnvironment), ("cclv", kCMFormatDescriptionExtension_ContentColorVolume),
]

extension CMFormatDescription {

    /// The description it was read from, where it's written to the same
    /// kind of file. It's kept as it was, whatever the other extensions.
    private func verbatimImageDescription(_ flavor: CMImageDescriptionFlavor) -> [UInt8]? {
        let key: CFString
        switch flavor {
        case .quickTimeMovie: key = kCMFormatDescriptionExtension_VerbatimSampleDescription
        case .isoFamily: key = kCMFormatDescriptionExtension_VerbatimISOSampleEntry
        default: return nil
        }
        guard let data = extensions[key] as? NSData else { return nil }
        let description = SampleDescriptionBytes(bytes: Array(data as Data))
        guard description.bytes.count >= 86, Self.videoCodec(description) == mediaSubTypeCode,
            description.number(32, 2) == Int(dimensions.width), description.number(34, 2) == Int(dimensions.height)
        else { return nil }
        return description.bytes
    }

    /// The codec of an image description, or its pixel format.
    private static func videoCodec(_ description: SampleDescriptionBytes) -> CMVideoCodecType {
        switch description.code {
        case rawCode: FourCharCode(description.number(82, 2))
        case isoJPEGCode: kCMVideoCodecType_JPEG
        case let code: code
        }
    }

    fileprivate func imageDescription(_ encoding: NameEncoding, _ flavor: CMImageDescriptionFlavor) throws -> [UInt8] {
        guard mediaTypeCode == kCMMediaType_Video, let dimensions = videoDimensions else {
            throw bridgeError(kCMFormatDescriptionBridgeError_InvalidParameter)
        }
        if let verbatim = verbatimImageDescription(flavor) { return verbatim }
        let isQuickTime = flavor == .quickTimeMovie
        if !isQuickTime && proResCodecs.contains(mediaSubTypeCode) || flavor == .mobile3GPFamily && mediaSubTypeCode == kCMVideoCodecType_JPEG {
            throw bridgeError(kCMFormatDescriptionBridgeError_UnsupportedSampleDescriptionFlavor)
        }
        // Formats without a code are numbers: the bits a pixel has.
        let isRaw = (1...40).contains(mediaSubTypeCode)
        let code = isRaw ? rawCode : flavor == .isoFamily && mediaSubTypeCode == kCMVideoCodecType_JPEG ? isoJPEGCode : mediaSubTypeCode
        let values = extensions
        func number(_ key: CFString, _ other: Int = 0) -> Int { isQuickTime ? (values[key] as? NSNumber)?.intValue ?? other : 0 }
        var writer = SampleDescriptionWriter(code: code)
        writer.number(number(kCMFormatDescriptionExtension_Version), 2)
        writer.number(number(kCMFormatDescriptionExtension_RevisionLevel), 2)
        let vendor = isQuickTime ? values[kCMFormatDescriptionExtension_Vendor] as? NSString : nil
        writer.number(vendor.map { Int(fourCharCode($0 as String)) } ?? 0, 4)
        writer.number(number(kCMFormatDescriptionExtension_TemporalQuality, 512), 4)
        writer.number(number(kCMFormatDescriptionExtension_SpatialQuality, 512), 4)
        writer.number(Int(dimensions.width), 2)
        writer.number(Int(dimensions.height), 2)
        // 72 dots an inch across and down, no size, and a frame a sample.
        writer.number(72 << 16, 4)
        writer.number(72 << 16, 4)
        writer.number(0, 4)
        writer.number(1, 2)
        // A name too long for its place, or none, is the code.
        let name = (values[kCMFormatDescriptionExtension_FormatName] as? NSString).map { encoding.bytes($0 as String) }
        let codeName = encoding.bytes("'\(string(fourCharCode: code))'")
        let characters = isQuickTime ? name.flatMap { $0.count <= 31 ? Array($0) : nil } ?? Array(codeName) : []
        writer.number(characters.count, 1)
        writer.bytes += characters + [UInt8](repeating: 0, count: 31 - characters.count)
        writer.number(isRaw ? Int(mediaSubTypeCode) : number(kCMFormatDescriptionExtension_Depth, 24).nonzero ?? 24, 2)
        writer.number(0xFFFF, 2)
        let header = writer.bytes.count
        writer.atoms(values)
        writer.imageAtoms(values, flavor)
        // QuickTime's say where they end.
        if isQuickTime, writer.bytes.count > header { writer.number(0, 4) }
        return writer.finished
    }

    fileprivate static func make(
        imageDescription description: SampleDescriptionBytes, _ encoding: NameEncoding, _ flavor: CMImageDescriptionFlavor
    ) throws -> CMFormatDescription {
        guard description.bytes.count >= 86 else { throw bridgeError(kCMFormatDescriptionBridgeError_InvalidParameter) }
        guard (86...description.bytes.count).contains(description.size) else {
            throw bridgeError(kCMFormatDescriptionBridgeError_InvalidSerializedSampleDescription)
        }
        let codec = videoCodec(description)
        let depth = description.number(82, 2)
        var values = Extensions()
        var kept: [SampleDescriptionAtom] = []
        let atoms = description.atoms(86)
        for atom in atoms {
            // What its parameter sets say; other atoms say more.
            let record = string(fourCharCode: atom.code)
            for (key, value) in sequenceExtensions(atom: record, record: atom.body) { values[key] = value }
        }
        for atom in atoms where !values.read(atom) { kept.append(atom) }
        if values[kCMFormatDescriptionExtension_GammaLevel] != nil, values[kCMFormatDescriptionExtension_TransferFunction] == nil,
            atoms.contains(where: { $0.code == fourCharCode("colr") && $0.body.starts(with: Array("ncl".utf8)) })
        {
            values[kCMFormatDescriptionExtension_TransferFunction] = kCMFormatDescriptionTransferFunction_UseGamma
        }
        if let kept = atomExtension(kept) { values[kCMFormatDescriptionExtension_SampleDescriptionExtensionAtoms] = kept }
        if description.code != rawCode { values[kCMFormatDescriptionExtension_Depth] = NSNumber(value: depth) }
        let length = min(description.number(50, 1), 31)
        let name = length == 0 ? nil : encoding.name(description.bytes[51..<51 + length])
        values[kCMFormatDescriptionExtension_FormatName] = (name ?? "'\(string(fourCharCode: description.code))'") as NSString
        values[kCMFormatDescriptionExtension_Version] = NSNumber(value: description.number(16, 2))
        values[kCMFormatDescriptionExtension_RevisionLevel] = NSNumber(value: description.number(18, 2))
        values[kCMFormatDescriptionExtension_TemporalQuality] = NSNumber(value: description.number(24, 4))
        values[kCMFormatDescriptionExtension_SpatialQuality] = NSNumber(value: description.number(28, 4))
        if description.number(20, 4) != 0 {
            values[kCMFormatDescriptionExtension_Vendor] = string(fourCharCode: FourCharCode(description.number(20, 4))) as NSString
        }
        if proResCodecs.contains(codec), codec != kCMVideoCodecType_AppleProResRAW, codec != kCMVideoCodecType_AppleProResRAWHQ {
            let isWide = depth == 32 && (codec == kCMVideoCodecType_AppleProRes4444 || codec == kCMVideoCodecType_AppleProRes4444XQ)
            values[kCMFormatDescriptionExtension_BitsPerComponent] = NSNumber(value: isWide ? 16 : 12)
            if depth == 32 {
                values[kCMFormatDescriptionExtension_AlphaChannelMode] = kCMFormatDescriptionAlphaChannelMode_StraightAlpha
                values[kCMFormatDescriptionExtension_ContainsAlphaChannel] = kCFBooleanTrue
            }
        }
        values[flavor == .isoFamily ? kCMFormatDescriptionExtension_VerbatimISOSampleEntry : kCMFormatDescriptionExtension_VerbatimSampleDescription] =
            Data(description.bytes) as NSData
        return CMFormatDescription(
            mediaType: kCMMediaType_Video, mediaSubType: codec, extensions: values.dictionary,
            videoDimensions: CMVideoDimensions(width: Int32(description.number(32, 2)), height: Int32(description.number(34, 2))))
    }
}

extension Int {

    /// Itself, or nil for 0.
    fileprivate var nonzero: Int? { self == 0 ? nil : self }
}

extension SampleDescriptionWriter {

    /// Extensions that have atoms of their own.
    fileprivate mutating func imageAtoms(_ values: CMFormatDescription.Extensions, _ flavor: CMImageDescriptionFlavor) {
        func string(_ key: CFString) -> CFString? { values[key] as? NSString }
        func data(_ key: CFString) -> Data? { (values[key] as? NSData).map { $0 as Data } }
        let (primaries, transferFunction, matrix) = (
            string(kCMFormatDescriptionExtension_ColorPrimaries), string(kCMFormatDescriptionExtension_TransferFunction),
            string(kCMFormatDescriptionExtension_YCbCrMatrix)
        )
        if flavor != .mobile3GPFamily {
            if primaries != nil || transferFunction != nil || matrix != nil {
                atom("colr") { atom in
                    atom.bytes += Array((flavor == .quickTimeMovie ? "nclc" : "nclx").utf8)
                    // 2 is for what isn't said.
                    atom.number(primaries.map { Int(CVColorPrimariesGetIntegerCodePointForString($0)) } ?? 2, 2)
                    atom.number(transferFunction.map { Int(CVTransferFunctionGetIntegerCodePointForString($0)) } ?? 2, 2)
                    atom.number(matrix.map { Int(CVYCbCrMatrixGetIntegerCodePointForString($0)) } ?? 2, 2)
                    if flavor != .quickTimeMovie {
                        let isFull = (values[kCMFormatDescriptionExtension_FullRangeVideo] as? NSNumber).map { $0.isBoolean && $0.boolValue } ?? false
                        atom.number(isFull ? 0x80 : 0, 1)
                    }
                }
            } else if let profile = data(kCMFormatDescriptionExtension_ICCProfile) {
                atom("colr", Array("prof".utf8) + profile)
            }
        }
        if let gamma = values[kCMFormatDescriptionExtension_GammaLevel] as? NSNumber {
            atom("gama") { $0.number(Int(gamma.doubleValue * 65536), 4) }
        }
        if let count = values[kCMFormatDescriptionExtension_FieldCount] as? NSNumber {
            let detail = string(kCMFormatDescriptionExtension_FieldDetail)
            atom("fiel", [count.uint8Value, UInt8(fieldDetails.first { $0.1 as String == detail.map { $0 as String } }?.0 ?? 0)])
        }
        func chroma(_ key: CFString) -> UInt8? {
            let location = string(key).map { $0 as String }
            return chromaLocations.first { $0.1 as String == location }.map { UInt8($0.0) }
        }
        if let top = chroma(kCMFormatDescriptionExtension_ChromaLocationTopField) {
            atom("chrm", [top, chroma(kCMFormatDescriptionExtension_ChromaLocationBottomField) ?? top])
        }
        if let ratio = (values[kCMFormatDescriptionExtension_PixelAspectRatio] as? NSDictionary).map(CMFormatDescription.Extensions.init) {
            atom("pasp") { atom in
                for key in [kCMFormatDescriptionKey_PixelAspectRatioHorizontalSpacing, kCMFormatDescriptionKey_PixelAspectRatioVerticalSpacing] {
                    atom.number((ratio[key] as? NSNumber)?.intValue ?? 0, 4)
                }
            }
        }
        if let aperture = (values[kCMFormatDescriptionExtension_CleanAperture] as? NSDictionary).map(CMFormatDescription.Extensions.init) {
            atom("clap") { atom in
                for (key, rational) in apertureKeys {
                    let fraction = (aperture[rational] as? NSArray)?.compactMap { ($0 as? NSNumber)?.intValue } ?? []
                    atom.number(fraction.count == 2 ? fraction[0] : (aperture[key] as? NSNumber)?.intValue ?? 0, 4)
                    atom.number(fraction.count == 2 ? fraction[1] : 1, 4)
                }
            }
        }
        for (code, key) in dataAtoms {
            if let data = data(key) { atom(code, data) }
        }
    }
}

extension NSNumber {

    /// Whether it's true or false, and not a number.
    fileprivate var isBoolean: Bool {
        ["c", "B"].contains(String(cString: objCType))
    }
}

extension CMFormatDescription.Extensions {

    /// Reads an atom that an extension says; false for another.
    fileprivate mutating func read(_ atom: SampleDescriptionAtom) -> Bool {
        let body = SampleDescriptionBytes(bytes: atom.body)
        func name(_ code: Int, _ name: (Int32) -> Unmanaged<CFString>?) -> CFString? {
            code == 2 ? nil : name(Int32(code))?.takeUnretainedValue()
        }
        switch string(fourCharCode: atom.code) {
        case "colr":
            let kind = string(fourCharCode: FourCharCode(body.number(0, 4)))
            switch kind {
            case "nclc", "nclx":
                let primaries = body.number(4, 2)
                self[kCMFormatDescriptionExtension_ColorPrimaries] =
                    primaries == 22 ? kCMFormatDescriptionColorPrimaries_P22 : name(primaries, CVColorPrimariesGetStringForIntegerCodePoint)
                self[kCMFormatDescriptionExtension_TransferFunction] = name(body.number(6, 2), CVTransferFunctionGetStringForIntegerCodePoint)
                self[kCMFormatDescriptionExtension_YCbCrMatrix] = name(body.number(8, 2), CVYCbCrMatrixGetStringForIntegerCodePoint)
                if kind == "nclx" {
                    self[kCMFormatDescriptionExtension_FullRangeVideo] = body.number(10, 1) & 0x80 != 0 ? kCFBooleanTrue : kCFBooleanFalse
                }
            case "prof": self[kCMFormatDescriptionExtension_ICCProfile] = Data(atom.body.dropFirst(4)) as NSData
            default: return false
            }
        case "gama": self[kCMFormatDescriptionExtension_GammaLevel] = NSNumber(value: Double(body.number(0, 4)) / 65536)
        case "fiel":
            self[kCMFormatDescriptionExtension_FieldCount] = NSNumber(value: body.number(0, 1))
            self[kCMFormatDescriptionExtension_FieldDetail] = fieldDetails.first { $0.0 == body.number(1, 1) }?.1
        case "chrm":
            self[kCMFormatDescriptionExtension_ChromaLocationTopField] = chromaLocations.first { $0.0 == body.number(0, 1) }?.1
            self[kCMFormatDescriptionExtension_ChromaLocationBottomField] = chromaLocations.first { $0.0 == body.number(1, 1) }?.1
        case "pasp":
            self[kCMFormatDescriptionExtension_PixelAspectRatio] = NSDictionary(dictionary: [
                kCMFormatDescriptionKey_PixelAspectRatioHorizontalSpacing: NSNumber(value: body.number(0, 4)),
                kCMFormatDescriptionKey_PixelAspectRatioVerticalSpacing: NSNumber(value: body.number(4, 4)),
            ])
        case "clap":
            let aperture = NSMutableDictionary()
            for (index, (key, rational)) in apertureKeys.enumerated() {
                func part(_ offset: Int) -> Int { Int(Int32(truncatingIfNeeded: body.number(index * 8 + offset, 4))) }
                let (value, scale) = (part(0), part(4))
                if scale == 1 || scale == 0 {
                    aperture.setObject(NSNumber(value: value), forKey: key)
                } else {
                    aperture.setObject(NSNumber(value: Double(value) / Double(scale)), forKey: key)
                    aperture.setObject(NSArray(array: [NSNumber(value: value), NSNumber(value: scale)]), forKey: rational)
                }
            }
            self[kCMFormatDescriptionExtension_CleanAperture] = aperture.copy() as? NSDictionary
        case let code:
            guard let key = dataAtoms.first(where: { $0.0 == code })?.1 else { return false }
            self[key] = Data(atom.body) as NSData
        }
        return true
    }
}

// MARK: - Functions

/// Writes video's description as a file of a kind has it; QuickTime's
/// without a flavour.
public func CMVideoFormatDescriptionCopyAsBigEndianImageDescriptionBlockBuffer(
    allocator: CFAllocator?, videoFormatDescription: CMVideoFormatDescription, stringEncoding: CFStringEncoding,
    flavor: CMImageDescriptionFlavor?, blockBufferOut: UnsafeMutablePointer<CMBlockBuffer?>
) -> OSStatus {
    write(blockBufferOut) { try videoFormatDescription.imageDescription(NameEncoding(encoding: stringEncoding), flavor ?? .quickTimeMovie) }
}

/// Reads a file's description of video.
public func CMVideoFormatDescriptionCreateFromBigEndianImageDescriptionBlockBuffer(
    allocator: CFAllocator?, bigEndianImageDescriptionBlockBuffer imageDescriptionBlockBuffer: CMBlockBuffer, stringEncoding: CFStringEncoding,
    flavor: CMImageDescriptionFlavor?, formatDescriptionOut: UnsafeMutablePointer<CMVideoFormatDescription?>
) -> OSStatus {
    status {
        formatDescriptionOut.pointee = nil
        formatDescriptionOut.pointee = try .make(
            imageDescription: bytes(of: imageDescriptionBlockBuffer), NameEncoding(encoding: stringEncoding), flavor ?? .quickTimeMovie)
    }
}

/// Reads a file's description of video.
public func CMVideoFormatDescriptionCreateFromBigEndianImageDescriptionData(
    allocator: CFAllocator?, bigEndianImageDescriptionData imageDescriptionData: UnsafePointer<UInt8>, size: Int,
    stringEncoding: CFStringEncoding, flavor: CMImageDescriptionFlavor?, formatDescriptionOut: UnsafeMutablePointer<CMVideoFormatDescription?>
) -> OSStatus {
    status {
        formatDescriptionOut.pointee = nil
        formatDescriptionOut.pointee = try .make(
            imageDescription: bytes(imageDescriptionData, size), NameEncoding(encoding: stringEncoding), flavor ?? .quickTimeMovie)
    }
}
