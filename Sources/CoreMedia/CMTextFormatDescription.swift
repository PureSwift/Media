// What descriptions of text, time codes and groups of buffers say.

import Foundation

extension CMFormatDescription {

    /// The extensions of text that's QuickTime's or 3GPP's, the two whose
    /// particulars are told.
    fileprivate func textExtensions() throws -> Extensions {
        guard [kCMMediaType_Text, kCMMediaType_Subtitle].contains(mediaTypeCode) else { throw Error.invalidParameter }
        guard [kCMTextFormatType_QTText, kCMTextFormatType_3GText].contains(mediaSubTypeCode) else { throw Error.valueNotAvailable }
        return extensions
    }

    fileprivate var is3GPPText: Bool { mediaSubTypeCode == kCMTextFormatType_3GText }

    fileprivate static func number(_ values: Extensions, _ key: CFString) throws -> NSNumber {
        guard let number = values[key] as? NSNumber else { throw Error.invalidParameter }
        return number
    }

    fileprivate static func dictionary(_ values: Extensions, _ key: CFString) throws -> Extensions {
        guard let dictionary = values[key] as? NSDictionary else { throw Error.invalidParameter }
        return Extensions(dictionary)
    }

    /// How text is shown.
    public func displayFlags() throws -> Extensions.Value.TextDisplayFlags {
        .init(rawValue: try Self.number(try textExtensions(), kCMTextFormatDescriptionExtension_DisplayFlags).uint32Value)
    }

    /// Where text goes in its box. QuickTime's says it only across.
    public func justification() throws -> (
        horizontal: Extensions.Value.TextJustification, vertical: Extensions.Value.TextJustification
    ) {
        let values = try textExtensions()
        guard is3GPPText else {
            return (.init(rawValue: try Self.number(values, kCMTextFormatDescriptionExtension_TextJustification).int8Value), .init(rawValue: 0))
        }
        return (
            .init(rawValue: try Self.number(values, kCMTextFormatDescriptionExtension_HorizontalJustification).int8Value),
            .init(rawValue: try Self.number(values, kCMTextFormatDescriptionExtension_VerticalJustification).int8Value)
        )
    }

    /// The box text goes in. Where the origin is at the bottom, its own is
    /// its top, as Apple's has it.
    public func defaultTextBox(originIsAtTopLeft: Bool, heightOfTextTrack: CGFloat) throws -> CGRect {
        let box = try Self.dictionary(try textExtensions(), kCMTextFormatDescriptionExtension_DefaultTextBox)
        func side(_ key: CFString) throws -> Double { try Self.number(box, key).doubleValue }
        let (top, left) = (try side(kCMTextFormatDescriptionRect_Top), try side(kCMTextFormatDescriptionRect_Left))
        let (bottom, right) = (try side(kCMTextFormatDescriptionRect_Bottom), try side(kCMTextFormatDescriptionRect_Right))
        return CGRect(x: left, y: originIsAtTopLeft ? top : Double(heightOfTextTrack) - top, width: right - left, height: bottom - top)
    }

    /// Text's font, by its number, how it looks, and its colour: red,
    /// green, blue and alpha, from 0 to 1.
    public func defaultStyle() throws -> (
        localFontID: Int, bold: Bool, italic: Bool, underline: Bool, fontSize: CGFloat, colorComponents: [CGFloat]
    ) {
        let style = try Self.dictionary(try textExtensions(), kCMTextFormatDescriptionExtension_DefaultStyle)
        let color = try Self.dictionary(style, kCMTextFormatDescriptionStyle_ForegroundColor)
        let whole: CGFloat = is3GPPText ? 255 : 65535
        func component(_ key: CFString) throws -> CGFloat { CGFloat(try Self.number(color, key).intValue) / whole }
        let face = Extensions.Value.FontFace(rawValue: try Self.number(style, kCMTextFormatDescriptionStyle_FontFace).uint8Value)
        return (
            try Self.number(style, kCMTextFormatDescriptionStyle_Font).intValue, face.contains(.bold), face.contains(.italic),
            face.contains(.underline), CGFloat(try Self.number(style, kCMTextFormatDescriptionStyle_FontSize).doubleValue),
            [
                try component(kCMTextFormatDescriptionColor_Red), try component(kCMTextFormatDescriptionColor_Green),
                try component(kCMTextFormatDescriptionColor_Blue), is3GPPText ? try component(kCMTextFormatDescriptionColor_Alpha) : 1,
            ]
        )
    }

    /// The name of a font, by the number 3GPP's text has for it.
    public func fontName(localFontID: Int) throws -> String {
        let values = try textExtensions()
        guard is3GPPText,
            let name = try Self.dictionary(values, kCMTextFormatDescriptionExtension_FontTable)[String(localFontID) as NSString] as? NSString
        else { throw Error.invalidParameter }
        return name as String
    }
}

/// How text is shown.
public func CMTextFormatDescriptionGetDisplayFlags(
    _ desc: CMFormatDescription, displayFlagsOut: UnsafeMutablePointer<CMTextDisplayFlags>
) -> OSStatus {
    status { displayFlagsOut.pointee = try desc.displayFlags().rawValue }
}

/// Where text goes in its box.
public func CMTextFormatDescriptionGetJustification(
    _ desc: CMFormatDescription, horizontalOut horizontaJustificationlOut: UnsafeMutablePointer<CMTextJustificationValue>?,
    verticalOut verticalJustificationOut: UnsafeMutablePointer<CMTextJustificationValue>?
) -> OSStatus {
    status {
        let (horizontal, vertical) = try desc.justification()
        horizontaJustificationlOut?.pointee = horizontal.rawValue
        verticalJustificationOut?.pointee = vertical.rawValue
    }
}

/// The box text goes in.
public func CMTextFormatDescriptionGetDefaultTextBox(
    _ desc: CMFormatDescription, originIsAtTopLeft: Bool, heightOfTextTrack: CGFloat, defaultTextBoxOut: UnsafeMutablePointer<CGRect>
) -> OSStatus {
    status { defaultTextBoxOut.pointee = try desc.defaultTextBox(originIsAtTopLeft: originIsAtTopLeft, heightOfTextTrack: heightOfTextTrack) }
}

/// How text looks. `colorComponentsOut` has room for red, green, blue and
/// alpha.
public func CMTextFormatDescriptionGetDefaultStyle(
    _ desc: CMFormatDescription, localFontIDOut: UnsafeMutablePointer<UInt16>?, boldOut: UnsafeMutablePointer<DarwinBoolean>?,
    italicOut: UnsafeMutablePointer<DarwinBoolean>?, underlineOut: UnsafeMutablePointer<DarwinBoolean>?,
    fontSizeOut: UnsafeMutablePointer<CGFloat>?, colorComponentsOut: UnsafeMutablePointer<CGFloat>?
) -> OSStatus {
    status {
        let style = try desc.defaultStyle()
        localFontIDOut?.pointee = UInt16(truncatingIfNeeded: style.localFontID)
        boldOut?.pointee = DarwinBoolean(style.bold)
        italicOut?.pointee = DarwinBoolean(style.italic)
        underlineOut?.pointee = DarwinBoolean(style.underline)
        fontSizeOut?.pointee = style.fontSize
        if let colorComponentsOut {
            for (index, component) in style.colorComponents.enumerated() { colorComponentsOut[index] = component }
        }
    }
}

/// The name of a font, by the number text has for it.
public func CMTextFormatDescriptionGetFontName(
    _ desc: CMFormatDescription, localFontID: UInt16, fontNameOut: UnsafeMutablePointer<CFString?>
) -> OSStatus {
    status { fontNameOut.pointee = try desc.fontName(localFontID: Int(localFontID)) as NSString }
}

// MARK: - Time codes

extension CMFormatDescription {

    public struct TimeCode: Sendable {

        /// How a time code counts.
        public struct Flag: OptionSet, Sendable {

            public let rawValue: UInt32

            public init(rawValue: UInt32) {
                self.rawValue = rawValue
            }

            /// Leaves out numbers, to keep NTSC's in step with the clock.
            public static let dropFrame = Flag(rawValue: kCMTimeCodeFlag_DropFrame)

            /// Starts again at 24 hours.
            public static let twentyFourHourMax = Flag(rawValue: kCMTimeCodeFlag_24HourMax)

            public static let negTimesOK = Flag(rawValue: kCMTimeCodeFlag_NegTimesOK)
        }

        var frameDuration: CMTime

        var frameQuanta: UInt32

        var flags: Flag
    }

    /// Time codes of frames that last `frameDuration`, counted
    /// `frameQuanta` to the second.
    public convenience init(
        timeCodeFormatType: MediaSubType, frameDuration: CMTime, frameQuanta: Int, flags: CMTimeCodeFormatDescription.TimeCode.Flag,
        extensions: Extensions? = nil
    ) throws {
        let types = [kCMTimeCodeFormatType_TimeCode32, kCMTimeCodeFormatType_TimeCode64, kCMTimeCodeFormatType_Counter32, kCMTimeCodeFormatType_Counter64]
        guard types.contains(timeCodeFormatType.rawValue), frameDuration.flags.contains(.valid), frameQuanta > 0 else {
            throw Error.invalidParameter
        }
        self.init(
            mediaType: kCMMediaType_TimeCode, mediaSubType: timeCodeFormatType.rawValue, extensions: extensions?.dictionary,
            timeCode: TimeCode(frameDuration: frameDuration, frameQuanta: UInt32(truncatingIfNeeded: frameQuanta), flags: flags))
    }

    /// How long each of a time code's frames is; invalid for what isn't a
    /// time code.
    public var frameDuration: CMTime { timeCode?.frameDuration ?? .invalid }

    /// How many frames a time code counts to the second.
    public var frameQuanta: UInt32 { timeCode?.frameQuanta ?? 0 }

    public var timeCodeFlags: TimeCode.Flag { timeCode?.flags ?? [] }
}

public func CMTimeCodeFormatDescriptionCreate(
    allocator: CFAllocator?, timeCodeFormatType: CMTimeCodeFormatType, frameDuration: CMTime, frameQuanta: UInt32, flags: UInt32,
    extensions: CFDictionary?, formatDescriptionOut: UnsafeMutablePointer<CMTimeCodeFormatDescription?>
) -> OSStatus {
    status {
        formatDescriptionOut.pointee = try CMFormatDescription(
            timeCodeFormatType: .init(rawValue: timeCodeFormatType), frameDuration: frameDuration, frameQuanta: Int(frameQuanta),
            flags: .init(rawValue: flags), extensions: extensions.map { .init($0) })
    }
}

public func CMTimeCodeFormatDescriptionGetFrameDuration(_ timeCodeFormatDescription: CMTimeCodeFormatDescription) -> CMTime {
    timeCodeFormatDescription.frameDuration
}

public func CMTimeCodeFormatDescriptionGetFrameQuanta(_ timeCodeFormatDescription: CMTimeCodeFormatDescription) -> UInt32 {
    timeCodeFormatDescription.frameQuanta
}

public func CMTimeCodeFormatDescriptionGetTimeCodeFlags(_ desc: CMTimeCodeFormatDescription) -> UInt32 {
    desc.timeCodeFlags.rawValue
}

// MARK: - Muxed

extension CMFormatDescription {

    /// A stream of more than one kind of media together.
    public convenience init(muxedStreamType: MediaSubType, extensions: Extensions? = nil) throws {
        self.init(mediaType: kCMMediaType_Muxed, mediaSubType: muxedStreamType.rawValue, extensions: extensions?.dictionary)
    }
}

public func CMMuxedFormatDescriptionCreate(
    allocator: CFAllocator?, muxType: CMMuxedStreamType, extensions: CFDictionary?,
    formatDescriptionOut: UnsafeMutablePointer<CMMuxedFormatDescription?>
) -> OSStatus {
    formatDescriptionOut.pointee = CMFormatDescription(mediaType: kCMMediaType_Muxed, mediaSubType: muxType, extensions: extensions)
    return noErr
}
