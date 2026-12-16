// What QuickTime and ISO files say of text, time codes, closed captions
// and metadata, which have one way for every kind of file.

import Foundation

private let invalidParameter = kCMFormatDescriptionBridgeError_InvalidParameter

private let invalidSample = kCMFormatDescriptionBridgeError_InvalidSerializedSampleDescription

/// A number in extensions; nil if there's none.
private func number(_ values: CMFormatDescription.Extensions?, _ key: CFString) throws -> Int {
    guard let number = values?[key] as? NSNumber else { throw bridgeError(kCMFormatDescriptionBridgeError_InvalidFormatDescription) }
    return number.intValue
}

private func dictionary(_ values: CMFormatDescription.Extensions?, _ key: CFString) -> CMFormatDescription.Extensions? {
    (values?[key] as? NSDictionary).map(CMFormatDescription.Extensions.init)
}

/// A dictionary of numbers.
private func numbers(_ values: [(CFString, Int)]) -> NSMutableDictionary {
    let dictionary = NSMutableDictionary()
    for (key, value) in values { dictionary.setObject(NSNumber(value: value), forKey: key) }
    return dictionary
}

// MARK: - Text

private nonisolated(unsafe) let sides = [
    kCMTextFormatDescriptionRect_Top, kCMTextFormatDescriptionRect_Left, kCMTextFormatDescriptionRect_Bottom, kCMTextFormatDescriptionRect_Right,
]

private nonisolated(unsafe) let colors = [kCMTextFormatDescriptionColor_Red, kCMTextFormatDescriptionColor_Green, kCMTextFormatDescriptionColor_Blue]

private nonisolated(unsafe) let colorsAndAlpha = colors + [kCMTextFormatDescriptionColor_Alpha]

extension SampleDescriptionWriter {

    /// Numbers as wide as each other; they must all be there.
    fileprivate mutating func numbers(_ values: CMFormatDescription.Extensions?, _ keys: [CFString], _ width: Int) throws {
        for key in keys { number(try CoreMedia.number(values, key), width) }
    }

    /// A string after its length in a byte.
    fileprivate mutating func pascalString(_ string: String) {
        let characters = Array(string.utf8).prefix(255)
        number(characters.count, 1)
        bytes += characters
    }
}

extension CMFormatDescription {

    fileprivate func textDescription() throws -> [UInt8] {
        guard mediaTypeCode == kCMMediaType_Text || mediaTypeCode == kCMMediaType_Subtitle else { throw bridgeError(invalidParameter) }
        let values = extensions
        var writer = SampleDescriptionWriter(code: mediaSubTypeCode)
        switch mediaSubTypeCode {
        case kCMTextFormatType_QTText:
            guard !values.isEmpty else { throw bridgeError(invalidParameter) }
            let style = dictionary(values, kCMTextFormatDescriptionExtension_DefaultStyle)
            try writer.numbers(values, [kCMTextFormatDescriptionExtension_DisplayFlags, kCMTextFormatDescriptionExtension_TextJustification], 4)
            try writer.numbers(dictionary(values, kCMTextFormatDescriptionExtension_BackgroundColor), colors, 2)
            try writer.numbers(dictionary(values, kCMTextFormatDescriptionExtension_DefaultTextBox), sides, 2)
            writer.number(try number(style, kCMTextFormatDescriptionStyle_StartChar), 4)
            try writer.numbers(
                style, [kCMTextFormatDescriptionStyle_Height, kCMTextFormatDescriptionStyle_Ascent, kCMTextFormatDescriptionStyle_Font], 2)
            writer.number(try number(style, kCMTextFormatDescriptionStyle_FontFace), 1)
            writer.number(0, 1)
            writer.number(try number(style, kCMTextFormatDescriptionStyle_FontSize), 2)
            try writer.numbers(dictionary(style, kCMTextFormatDescriptionStyle_ForegroundColor), colors, 2)
            writer.pascalString((values[kCMTextFormatDescriptionExtension_DefaultFontName] as? NSString).map { $0 as String } ?? "")
        case kCMTextFormatType_3GText:
            guard !values.isEmpty else { throw bridgeError(invalidParameter) }
            let style = dictionary(values, kCMTextFormatDescriptionExtension_DefaultStyle)
            writer.number(try number(values, kCMTextFormatDescriptionExtension_DisplayFlags), 4)
            try writer.numbers(
                values, [kCMTextFormatDescriptionExtension_HorizontalJustification, kCMTextFormatDescriptionExtension_VerticalJustification], 1)
            try writer.numbers(dictionary(values, kCMTextFormatDescriptionExtension_BackgroundColor), colorsAndAlpha, 1)
            try writer.numbers(dictionary(values, kCMTextFormatDescriptionExtension_DefaultTextBox), sides, 2)
            try writer.numbers(
                style, [kCMTextFormatDescriptionStyle_StartChar, kCMTextFormatDescriptionStyle_EndChar, kCMTextFormatDescriptionStyle_Font], 2)
            try writer.numbers(style, [kCMTextFormatDescriptionStyle_FontFace, kCMTextFormatDescriptionStyle_FontSize], 1)
            try writer.numbers(dictionary(style, kCMTextFormatDescriptionStyle_ForegroundColor), colorsAndAlpha, 1)
            if let table = dictionary(values, kCMTextFormatDescriptionExtension_FontTable) {
                let fonts = table.compactMap { name, font in Int(name as String).flatMap { id in (font as? NSString).map { (id, $0 as String) } } }
                writer.atom("ftab") { atom in
                    atom.number(fonts.count, 2)
                    for (id, name) in fonts.sorted(by: { $0.0 < $1.0 }) {
                        atom.number(id, 2)
                        atom.pascalString(name)
                    }
                }
            }
        case kCMSubtitleFormatType_WebVTT: writer.atoms(values)
        default: throw bridgeError(invalidParameter)
        }
        return writer.finished
    }

    fileprivate static func make(textDescription bytes: SampleDescriptionBytes, mediaType: CMMediaType) throws -> CMFormatDescription {
        guard bytes.bytes.count >= 16 else { throw bridgeError(invalidSample) }
        func signed8(_ offset: Int) -> Int { Int(Int8(truncatingIfNeeded: bytes.number(offset, 1))) }
        func pascalString(_ offset: Int) -> String {
            let characters = bytes.bytes.dropFirst(offset + 1).prefix(bytes.number(offset, 1))
            return String(decoding: characters, as: UTF8.self)
        }
        func box(_ offset: Int) -> NSDictionary { numbers(sides.enumerated().map { ($1, bytes.signed16(offset + $0 * 2)) }) }
        var values = Extensions()
        let code = bytes.code
        let flags = Int(Int32(truncatingIfNeeded: bytes.number(16, 4)))
        switch code {
        case kCMTextFormatType_QTText:
            guard bytes.size <= bytes.bytes.count, bytes.size >= 59 else { throw bridgeError(invalidSample) }
            func color(_ offset: Int) -> NSDictionary { numbers(colors.enumerated().map { ($1, bytes.signed16(offset + $0 * 2)) }) }
            values[kCMTextFormatDescriptionExtension_DisplayFlags] = NSNumber(value: flags)
            values[kCMTextFormatDescriptionExtension_TextJustification] = NSNumber(value: Int(Int32(truncatingIfNeeded: bytes.number(20, 4))))
            values[kCMTextFormatDescriptionExtension_BackgroundColor] = color(24)
            values[kCMTextFormatDescriptionExtension_DefaultTextBox] = box(30)
            let style = numbers([
                (kCMTextFormatDescriptionStyle_StartChar, bytes.number(38, 4)), (kCMTextFormatDescriptionStyle_Height, bytes.signed16(42)),
                (kCMTextFormatDescriptionStyle_Ascent, bytes.signed16(44)), (kCMTextFormatDescriptionStyle_Font, bytes.signed16(46)),
                (kCMTextFormatDescriptionStyle_FontFace, bytes.number(48, 1)), (kCMTextFormatDescriptionStyle_FontSize, bytes.signed16(50)),
            ])
            style.setObject(color(52), forKey: kCMTextFormatDescriptionStyle_ForegroundColor)
            values[kCMTextFormatDescriptionExtension_DefaultStyle] = style
            values[kCMTextFormatDescriptionExtension_DefaultFontName] = pascalString(58) as NSString
        case kCMTextFormatType_3GText:
            guard bytes.size <= bytes.bytes.count, bytes.size >= 46 else { throw bridgeError(invalidSample) }
            func color(_ offset: Int) -> NSDictionary { numbers(colorsAndAlpha.enumerated().map { ($1, signed8(offset + $0)) }) }
            values[kCMTextFormatDescriptionExtension_DisplayFlags] = NSNumber(value: flags)
            values[kCMTextFormatDescriptionExtension_HorizontalJustification] = NSNumber(value: signed8(20))
            values[kCMTextFormatDescriptionExtension_VerticalJustification] = NSNumber(value: signed8(21))
            values[kCMTextFormatDescriptionExtension_BackgroundColor] = color(22)
            values[kCMTextFormatDescriptionExtension_DefaultTextBox] = box(26)
            let style = numbers([
                (kCMTextFormatDescriptionStyle_StartChar, bytes.number(34, 2)), (kCMTextFormatDescriptionStyle_EndChar, bytes.number(36, 2)),
                (kCMTextFormatDescriptionStyle_Font, bytes.signed16(38)), (kCMTextFormatDescriptionStyle_FontFace, bytes.number(40, 1)),
                (kCMTextFormatDescriptionStyle_FontSize, bytes.number(41, 1)),
            ])
            style.setObject(color(42), forKey: kCMTextFormatDescriptionStyle_ForegroundColor)
            values[kCMTextFormatDescriptionExtension_DefaultStyle] = style
            if let atom = bytes.atoms(46).first(where: { $0.code == fourCharCode("ftab") }) {
                let table = NSMutableDictionary()
                let fonts = SampleDescriptionBytes(bytes: atom.body)
                var offset = 2
                for _ in 0..<fonts.number(0, 2) where offset + 3 <= atom.body.count {
                    let length = fonts.number(offset + 2, 1)
                    let name = String(decoding: atom.body.dropFirst(offset + 3).prefix(length), as: UTF8.self)
                    table.setObject(name as NSString, forKey: String(fonts.number(offset, 2)) as NSString)
                    offset += 3 + length
                }
                values[kCMTextFormatDescriptionExtension_FontTable] = table.copy() as? NSDictionary
            }
        case kCMSubtitleFormatType_WebVTT:
            if let atoms = atomExtension(bytes.atoms(16)) { values[kCMFormatDescriptionExtension_SampleDescriptionExtensionAtoms] = atoms }
            // It has extensions, if none.
            return CMFormatDescription(mediaType: mediaType, mediaSubType: code, extensions: values.dictionary ?? NSDictionary())
        default: throw bridgeError(kCMFormatDescriptionBridgeError_UnsupportedSampleDescriptionFlavor)
        }
        return CMFormatDescription(mediaType: mediaType, mediaSubType: code, extensions: values.dictionary)
    }
}

/// Writes text's description as files have it.
public func CMTextFormatDescriptionCopyAsBigEndianTextDescriptionBlockBuffer(
    allocator: CFAllocator?, textFormatDescription: CMTextFormatDescription, flavor: CMTextDescriptionFlavor?,
    blockBufferOut: UnsafeMutablePointer<CMBlockBuffer?>
) -> OSStatus {
    write(blockBufferOut) { try textFormatDescription.textDescription() }
}

/// Reads a file's description of text, which is a track of text or of
/// subtitles.
public func CMTextFormatDescriptionCreateFromBigEndianTextDescriptionBlockBuffer(
    allocator: CFAllocator?, bigEndianTextDescriptionBlockBuffer textDescriptionBlockBuffer: CMBlockBuffer, flavor: CMTextDescriptionFlavor?,
    mediaType: CMMediaType, formatDescriptionOut: UnsafeMutablePointer<CMTextFormatDescription?>
) -> OSStatus {
    read(formatDescriptionOut) { try .make(textDescription: bytes(of: textDescriptionBlockBuffer), mediaType: mediaType) }
}

public func CMTextFormatDescriptionCreateFromBigEndianTextDescriptionData(
    allocator: CFAllocator?, bigEndianTextDescriptionData textDescriptionData: UnsafePointer<UInt8>, size: Int,
    flavor: CMTextDescriptionFlavor?, mediaType: CMMediaType, formatDescriptionOut: UnsafeMutablePointer<CMTextFormatDescription?>
) -> OSStatus {
    read(formatDescriptionOut) { try .make(textDescription: bytes(textDescriptionData, size), mediaType: mediaType) }
}

/// Reads a description, or says why it can't be.
private func read(_ formatDescriptionOut: UnsafeMutablePointer<CMFormatDescription?>, _ description: () throws -> CMFormatDescription) -> OSStatus {
    status {
        formatDescriptionOut.pointee = nil
        formatDescriptionOut.pointee = try description()
    }
}

// MARK: - Time codes

private let timeCodeTypes = [
    kCMTimeCodeFormatType_TimeCode32, kCMTimeCodeFormatType_TimeCode64, kCMTimeCodeFormatType_Counter32, kCMTimeCodeFormatType_Counter64,
]

extension CMFormatDescription {

    fileprivate func timeCodeDescription() throws -> [UInt8] {
        guard mediaTypeCode == kCMMediaType_TimeCode, let timeCode else { throw bridgeError(invalidParameter) }
        if let verbatim = extensions[kCMFormatDescriptionExtension_VerbatimSampleDescription] as? NSData { return Array(verbatim as Data) }
        var writer = SampleDescriptionWriter(code: mediaSubTypeCode)
        writer.number(0, 4)
        writer.number(Int(timeCode.flags.rawValue), 4)
        writer.number(Int(timeCode.frameDuration.timescale), 4)
        writer.number(Int(timeCode.frameDuration.value), 4)
        writer.number(Int(timeCode.frameQuanta), 1)
        writer.number(0, 1)
        let name = dictionary(extensions, kCMTimeCodeFormatDescriptionExtension_SourceReferenceName)
        if let value = name?[kCMTimeCodeFormatDescriptionKey_Value] as? NSString {
            let characters = Array((value as String).utf8)
            writer.atom("name") { atom in
                atom.number(characters.count, 2)
                atom.number((name?[kCMTimeCodeFormatDescriptionKey_LangCode] as? NSNumber)?.intValue ?? 0, 2)
                atom.bytes += characters
            }
        }
        return writer.finished
    }

    fileprivate static func make(timeCodeDescription bytes: SampleDescriptionBytes) throws -> CMFormatDescription {
        guard bytes.bytes.count >= 34, (34...bytes.bytes.count).contains(bytes.size), timeCodeTypes.contains(bytes.code) else {
            throw bridgeError(invalidParameter)
        }
        var values = Extensions()
        if let atom = bytes.atoms(34).first(where: { $0.code == fourCharCode("name") }), atom.body.count >= 4 {
            let body = SampleDescriptionBytes(bytes: atom.body)
            values[kCMTimeCodeFormatDescriptionExtension_SourceReferenceName] = NSDictionary(dictionary: [
                kCMTimeCodeFormatDescriptionKey_Value:
                    String(decoding: atom.body.dropFirst(4).prefix(body.number(0, 2)), as: UTF8.self) as NSString,
                kCMTimeCodeFormatDescriptionKey_LangCode: NSNumber(value: body.number(2, 2)),
            ])
        }
        values[kCMFormatDescriptionExtension_VerbatimSampleDescription] = Data(bytes.bytes) as NSData
        return try CMFormatDescription(
            timeCodeFormatType: .init(rawValue: bytes.code),
            frameDuration: CMTime(value: CMTimeValue(bytes.number(28, 4)), timescale: CMTimeScale(truncatingIfNeeded: bytes.number(24, 4))),
            frameQuanta: bytes.number(32, 1), flags: .init(rawValue: UInt32(bytes.number(20, 4))), extensions: values)
    }
}

/// Writes time codes' description as files have it.
public func CMTimeCodeFormatDescriptionCopyAsBigEndianTimeCodeDescriptionBlockBuffer(
    allocator: CFAllocator?, timeCodeFormatDescription: CMTimeCodeFormatDescription, flavor: CMTimeCodeDescriptionFlavor?,
    blockBufferOut: UnsafeMutablePointer<CMBlockBuffer?>
) -> OSStatus {
    write(blockBufferOut) { try timeCodeFormatDescription.timeCodeDescription() }
}

/// Reads a file's description of time codes.
public func CMTimeCodeFormatDescriptionCreateFromBigEndianTimeCodeDescriptionBlockBuffer(
    allocator: CFAllocator?, bigEndianTimeCodeDescriptionBlockBuffer timeCodeDescriptionBlockBuffer: CMBlockBuffer,
    flavor: CMTimeCodeDescriptionFlavor?, formatDescriptionOut: UnsafeMutablePointer<CMTimeCodeFormatDescription?>
) -> OSStatus {
    read(formatDescriptionOut) { try .make(timeCodeDescription: bytes(of: timeCodeDescriptionBlockBuffer)) }
}

public func CMTimeCodeFormatDescriptionCreateFromBigEndianTimeCodeDescriptionData(
    allocator: CFAllocator?, bigEndianTimeCodeDescriptionData timeCodeDescriptionData: UnsafePointer<UInt8>, size: Int,
    flavor: CMTimeCodeDescriptionFlavor?, formatDescriptionOut: UnsafeMutablePointer<CMTimeCodeFormatDescription?>
) -> OSStatus {
    read(formatDescriptionOut) { try .make(timeCodeDescription: bytes(timeCodeDescriptionData, size)) }
}

// MARK: - Closed captions

extension CMFormatDescription {

    fileprivate func closedCaptionDescription() throws -> [UInt8] {
        guard mediaTypeCode == kCMMediaType_ClosedCaption else { throw bridgeError(invalidParameter) }
        var writer = SampleDescriptionWriter(code: mediaSubTypeCode)
        writer.atoms(extensions)
        return writer.finished
    }

    fileprivate static func make(closedCaptionDescription bytes: SampleDescriptionBytes) throws -> CMFormatDescription {
        guard bytes.bytes.count >= 16 else { throw bridgeError(invalidParameter) }
        guard (16...bytes.bytes.count).contains(bytes.size) else { throw bridgeError(invalidSample) }
        var values = Extensions()
        if let atoms = atomExtension(bytes.atoms(16)) { values[kCMFormatDescriptionExtension_SampleDescriptionExtensionAtoms] = atoms }
        return CMFormatDescription(mediaType: kCMMediaType_ClosedCaption, mediaSubType: bytes.code, extensions: values.dictionary)
    }
}

/// Writes closed captions' description as files have it.
public func CMClosedCaptionFormatDescriptionCopyAsBigEndianClosedCaptionDescriptionBlockBuffer(
    allocator: CFAllocator?, closedCaptionFormatDescription: CMClosedCaptionFormatDescription, flavor: CMClosedCaptionDescriptionFlavor?,
    blockBufferOut: UnsafeMutablePointer<CMBlockBuffer?>
) -> OSStatus {
    write(blockBufferOut) { try closedCaptionFormatDescription.closedCaptionDescription() }
}

/// Reads a file's description of closed captions.
public func CMClosedCaptionFormatDescriptionCreateFromBigEndianClosedCaptionDescriptionBlockBuffer(
    allocator: CFAllocator?, bigEndianClosedCaptionDescriptionBlockBuffer closedCaptionDescriptionBlockBuffer: CMBlockBuffer,
    flavor: CMClosedCaptionDescriptionFlavor?, formatDescriptionOut: UnsafeMutablePointer<CMClosedCaptionFormatDescription?>
) -> OSStatus {
    read(formatDescriptionOut) { try .make(closedCaptionDescription: bytes(of: closedCaptionDescriptionBlockBuffer)) }
}

public func CMClosedCaptionFormatDescriptionCreateFromBigEndianClosedCaptionDescriptionData(
    allocator: CFAllocator?, bigEndianClosedCaptionDescriptionData closedCaptionDescriptionData: UnsafePointer<UInt8>, size: Int,
    flavor: CMClosedCaptionDescriptionFlavor?, formatDescriptionOut: UnsafeMutablePointer<CMClosedCaptionFormatDescription?>
) -> OSStatus {
    read(formatDescriptionOut) { try .make(closedCaptionDescription: bytes(closedCaptionDescriptionData, size)) }
}

// MARK: - Metadata

extension SampleDescriptionWriter {

    /// A number that says whose a type or key is, then the type or key.
    fileprivate mutating func named(_ code: String, _ key: CMFormatDescription.Extensions, _ namespace: CFString, _ value: CFString) {
        atom(code) { atom in
            atom.number((key[namespace] as? NSNumber)?.intValue ?? 0, 4)
            if let value = key[value] as? NSData { atom.bytes += Array(value as Data) }
        }
    }

    fileprivate mutating func type(_ key: CMFormatDescription.Extensions) {
        named("dtyp", key, kCMMetadataFormatDescriptionKey_DataTypeNamespace, kCMMetadataFormatDescriptionKey_DataType)
    }
}

extension CMFormatDescription {

    fileprivate func metadataDescription() throws -> [UInt8] {
        guard mediaTypeCode == kCMMediaType_Metadata, mediaSubTypeCode == kCMMetadataFormatType_Boxed,
            let table = dictionary(extensions, kCMFormatDescriptionExtensionKey_MetadataKeyTable)
        else { throw bridgeError(invalidParameter) }
        let keys = table.compactMap { name, key in
            UInt32(name as String).flatMap { id in (key as? NSDictionary).map { (id, Extensions($0)) } }
        }
        var writer = SampleDescriptionWriter(code: mediaSubTypeCode)
        writer.atom("keys") { atom in
            for (id, key) in keys.sorted(by: { $0.0 < $1.0 }) {
                atom.atom(id) { atom in
                    atom.named("keyd", key, kCMMetadataFormatDescriptionKey_Namespace, kCMMetadataFormatDescriptionKey_Value)
                    if key[kCMMetadataFormatDescriptionKey_DataType] != nil { atom.type(key) }
                    if let types = key[kCMMetadataFormatDescriptionKey_ConformingDataTypes] as? NSArray {
                        atom.atom("ctps") { atom in
                            for type in types {
                                if let type = CVAttachmentRawValue(any: type)?.object as? NSDictionary { atom.type(Extensions(type)) }
                            }
                        }
                    }
                    if let tag = key[kCMMetadataFormatDescriptionKey_LanguageTag] as? NSString { atom.atom("loca", Array((tag as String).utf8) + [0]) }
                    if let dependency = dictionary(key, kCMMetadataFormatDescriptionKey_StructuralDependency) {
                        let isInvalid = dependency[kCMMetadataFormatDescription_StructuralDependencyKey_DependencyIsInvalidFlag] as? NSNumber
                        atom.atom("sdpd") { $0.atom("sdpi", bigEndianBytes(isInvalid?.boolValue == true ? 1 : 0)) }
                    }
                    if let data = key[kCMMetadataFormatDescriptionKey_SetupData] as? NSData { atom.atom("setu", data as Data) }
                }
            }
        }
        return writer.finished
    }

    fileprivate static func make(metadataDescription bytes: SampleDescriptionBytes) throws -> CMFormatDescription {
        guard !bytes.bytes.isEmpty else { throw bridgeError(-12704) }
        guard bytes.bytes.count >= 16 else { throw bridgeError(-12703) }
        guard bytes.code == kCMMetadataFormatType_Boxed else {
            throw bridgeError(kCMFormatDescriptionBridgeError_UnsupportedSampleDescriptionFlavor)
        }
        guard (16...bytes.bytes.count).contains(bytes.size), let table = bytes.atoms(16).first(where: { $0.code == fourCharCode("keys") }) else {
            throw bridgeError(invalidSample)
        }
        let keys = SampleDescriptionBytes.atoms(in: table.body).map { atom -> [String: CFPropertyList] in
            var key: [String: CFPropertyList] = [kCMMetadataFormatDescriptionKey_LocalID as String: NSNumber(value: atom.code)]
            func type(_ body: [UInt8]) -> [CFString: NSObject] {
                [
                    kCMMetadataFormatDescriptionKey_DataTypeNamespace: NSNumber(value: UInt32(bigEndian: body.prefix(4))),
                    kCMMetadataFormatDescriptionKey_DataType: Data(body.dropFirst(4)) as NSData,
                ]
            }
            for part in SampleDescriptionBytes.atoms(in: atom.body) {
                switch string(fourCharCode: part.code) {
                case "keyd":
                    key[kCMMetadataFormatDescriptionKey_Namespace as String] = NSNumber(value: UInt32(bigEndian: part.body.prefix(4)))
                    key[kCMMetadataFormatDescriptionKey_Value as String] = Data(part.body.dropFirst(4)) as NSData
                case "dtyp": for (name, value) in type(part.body) { key[name as String] = value }
                case "ctps":
                    key[kCMMetadataFormatDescriptionKey_ConformingDataTypes as String] = NSArray(
                        array: SampleDescriptionBytes.atoms(in: part.body).map { NSDictionary(dictionary: type($0.body)) })
                case "loca":
                    key[kCMMetadataFormatDescriptionKey_LanguageTag as String] =
                        String(decoding: part.body.prefix { $0 != 0 }, as: UTF8.self) as NSString
                case "sdpd":
                    let flag = SampleDescriptionBytes.atoms(in: part.body).first { $0.code == fourCharCode("sdpi") }
                    let isInvalid = flag.map { $0.body.contains { $0 != 0 } } ?? false
                    key[kCMMetadataFormatDescriptionKey_StructuralDependency as String] = NSDictionary(dictionary: [
                        kCMMetadataFormatDescription_StructuralDependencyKey_DependencyIsInvalidFlag: isInvalid ? kCFBooleanTrue : kCFBooleanFalse
                    ])
                case "setu": key[kCMMetadataFormatDescriptionKey_SetupData as String] = Data(part.body) as NSData
                default: break
                }
            }
            return key
        }
        return try CMFormatDescription(boxedMetadataKeys: keys)
    }
}

/// Writes metadata's description as files have it, which only boxed
/// metadata has.
public func CMMetadataFormatDescriptionCopyAsBigEndianMetadataDescriptionBlockBuffer(
    allocator: CFAllocator?, metadataFormatDescription: CMMetadataFormatDescription, flavor: CMMetadataDescriptionFlavor?,
    blockBufferOut: UnsafeMutablePointer<CMBlockBuffer?>
) -> OSStatus {
    write(blockBufferOut) { try metadataFormatDescription.metadataDescription() }
}

/// Reads a file's description of metadata.
public func CMMetadataFormatDescriptionCreateFromBigEndianMetadataDescriptionBlockBuffer(
    allocator: CFAllocator?, bigEndianMetadataDescriptionBlockBuffer metadataDescriptionBlockBuffer: CMBlockBuffer,
    flavor: CMMetadataDescriptionFlavor?, formatDescriptionOut: UnsafeMutablePointer<CMMetadataFormatDescription?>
) -> OSStatus {
    read(formatDescriptionOut) { try .make(metadataDescription: bytes(of: metadataDescriptionBlockBuffer)) }
}

public func CMMetadataFormatDescriptionCreateFromBigEndianMetadataDescriptionData(
    allocator: CFAllocator?, bigEndianMetadataDescriptionData metadataDescriptionData: UnsafePointer<UInt8>, size: Int,
    flavor: CMMetadataDescriptionFlavor?, formatDescriptionOut: UnsafeMutablePointer<CMMetadataFormatDescription?>
) -> OSStatus {
    read(formatDescriptionOut) { try .make(metadataDescription: bytes(metadataDescriptionData, size)) }
}
