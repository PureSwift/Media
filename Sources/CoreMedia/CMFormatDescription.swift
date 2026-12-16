import Foundation
import PixelBuffers
import Synchronization

/// What a track's samples are: their media type and subtype (a codec, or a
/// pixel format), extensions that say more of them, for video its size, and
/// for audio its stream description, magic cookie and channel layout.
public final class CMFormatDescription: @unchecked Sendable {

    let mediaTypeCode: CMMediaType

    let mediaSubTypeCode: FourCharCode

    let extensionDictionary: CFDictionary?

    /// For video, its size.
    let videoDimensions: CMVideoDimensions?

    /// For audio, its stream description, where a pointer to it stays put.
    let streamDescription: UnsafeMutablePointer<AudioStreamBasicDescription>?

    /// For audio, its magic cookie, where a pointer to it stays put.
    let magicCookieBytes: UnsafeMutableRawBufferPointer?

    /// For audio, its channel layout, where a pointer to it stays put.
    let channelLayoutBytes: UnsafeMutableRawBufferPointer?

    /// For audio, the formats it can be decoded as, the richest first,
    /// where a pointer to them stays put.
    let formatList: UnsafeMutableBufferPointer<AudioFormatListItem>?

    /// For time codes, how they count.
    let timeCode: TimeCode?

    /// For a group of buffers, the tags and format of each.
    let taggedFormats: [(tags: [CMTag], format: CMFormatDescription?)]?

    /// For H.264 and HEVC, the parameter sets its record has, once asked
    /// for.
    let parameterSetRecord = Mutex<ParameterSetRecord?>(nil)

    init(
        mediaType: CMMediaType,
        mediaSubType: FourCharCode,
        extensions: CFDictionary?,
        videoDimensions: CMVideoDimensions? = nil,
        streamDescription: AudioStreamBasicDescription? = nil,
        magicCookie: [UInt8] = [],
        channelLayout: [UInt8] = [],
        timeCode: TimeCode? = nil,
        taggedFormats: [(tags: [CMTag], format: CMFormatDescription?)]? = nil
    ) {
        self.mediaTypeCode = mediaType
        self.mediaSubTypeCode = mediaSubType
        self.extensionDictionary = extensions.map { $0.copy() as? NSDictionary ?? $0 }
        self.videoDimensions = videoDimensions
        self.streamDescription = streamDescription.map {
            let pointer = UnsafeMutablePointer<AudioStreamBasicDescription>.allocate(capacity: 1)
            pointer.initialize(to: $0)
            return pointer
        }
        self.magicCookieBytes = Self.stable(magicCookie)
        self.channelLayoutBytes = Self.stable(channelLayout)
        self.formatList = streamDescription.map { description in
            let list = decodableFormatList(description, magicCookie: magicCookie, channelLayout: channelLayout)
            let copy = UnsafeMutableBufferPointer<AudioFormatListItem>.allocate(capacity: list.count)
            _ = copy.initialize(from: list)
            return copy
        }
        self.timeCode = timeCode
        self.taggedFormats = taggedFormats
    }

    /// Bytes where a pointer to them stays put; nil for none.
    private static func stable(_ bytes: [UInt8]) -> UnsafeMutableRawBufferPointer? {
        guard !bytes.isEmpty else { return nil }
        let copy = UnsafeMutableRawBufferPointer.allocate(byteCount: bytes.count, alignment: 16)
        bytes.withUnsafeBytes { copy.copyMemory(from: $0) }
        return copy
    }

    /// Another's, for initializers that make theirs otherwise.
    convenience init(copying other: CMFormatDescription) {
        self.init(
            mediaType: other.mediaTypeCode,
            mediaSubType: other.mediaSubTypeCode,
            extensions: other.extensionDictionary,
            videoDimensions: other.videoDimensions,
            streamDescription: other.streamDescription?.pointee,
            magicCookie: other.magicCookieBytes.map { Array($0) } ?? [],
            channelLayout: other.channelLayoutBytes.map { Array($0) } ?? [],
            timeCode: other.timeCode,
            taggedFormats: other.taggedFormats
        )
    }

    deinit {
        streamDescription?.deallocate()
        magicCookieBytes?.deallocate()
        channelLayoutBytes?.deallocate()
        formatList?.deallocate()
    }

    /// The extensions as a Swift dictionary.
    var extensionValues: [String: AnyObject] {
        var values: [String: AnyObject] = [:]
        for case let (key, value) in extensionDictionary ?? [:] {
            guard let key = key as? String ?? (key as? NSString).map({ $0 as String }) else { continue }
            values[key] = value as AnyObject
        }
        return values
    }
}

public typealias CMVideoFormatDescription = CMFormatDescription

public typealias CMAudioFormatDescription = CMFormatDescription

public typealias CMMediaType = FourCharCode

public typealias CMVideoCodecType = FourCharCode

public typealias CMPixelFormatType = FourCharCode

public typealias CMAudioCodecType = FourCharCode

public typealias CMMuxedStreamType = FourCharCode

public typealias CMClosedCaptionFormatType = FourCharCode

public typealias CMTextFormatType = FourCharCode

public typealias CMSubtitleFormatType = FourCharCode

public typealias CMTimeCodeFormatType = FourCharCode

public typealias CMMetadataFormatType = FourCharCode

public typealias CMTaggedBufferGroupFormatType = FourCharCode

public typealias CMMuxedFormatDescription = CMFormatDescription

public typealias CMClosedCaptionFormatDescription = CMFormatDescription

public typealias CMTextFormatDescription = CMFormatDescription

public typealias CMTimeCodeFormatDescription = CMFormatDescription

public typealias CMMetadataFormatDescription = CMFormatDescription

public typealias CMTaggedBufferGroupFormatDescription = CMFormatDescription

/// Which parts an audio description's equality looks at.
public typealias CMAudioFormatDescriptionMask = UInt32

/// How text is to be shown, as QuickTime's text flags say it.
public typealias CMTextDisplayFlags = UInt32

/// Where text goes in its box: 0 to the start, 1 the middle, -1 the end.
public typealias CMTextJustificationValue = Int8

/// A picture's size in pixels.
public struct CMVideoDimensions: Hashable, Sendable {

    public var width: Int32

    public var height: Int32

    public init() {
        self.init(width: 0, height: 0)
    }

    public init(width: Int32, height: Int32) {
        self.width = width
        self.height = height
    }
}

// MARK: - Making

/// A description of a media type and subtype alone.
public func CMFormatDescriptionCreate(
    allocator: CFAllocator?,
    mediaType: CMMediaType,
    mediaSubType: FourCharCode,
    extensions: CFDictionary?,
    formatDescriptionOut: UnsafeMutablePointer<CMFormatDescription?>
) -> OSStatus {
    formatDescriptionOut.pointee = CMFormatDescription(
        mediaType: mediaType,
        mediaSubType: mediaSubType,
        extensions: extensions,
        videoDimensions: mediaType == kCMMediaType_Video ? CMVideoDimensions() : nil
    )
    return noErr
}

/// A description of video of a codec and size.
public func CMVideoFormatDescriptionCreate(
    allocator: CFAllocator?,
    codecType: CMVideoCodecType,
    width: Int32,
    height: Int32,
    extensions: CFDictionary?,
    formatDescriptionOut: UnsafeMutablePointer<CMVideoFormatDescription?>
) -> OSStatus {
    formatDescriptionOut.pointee = CMFormatDescription(
        mediaType: kCMMediaType_Video,
        mediaSubType: codecType,
        extensions: extensions,
        videoDimensions: CMVideoDimensions(width: width, height: height)
    )
    return noErr
}

/// A description of an image buffer's pictures: its pixel format and
/// size, its row stride, and its attachments that descriptions have too,
/// whether they propagate or not.
public func CMVideoFormatDescriptionCreateForImageBuffer(
    allocator: CFAllocator?,
    imageBuffer: CVImageBuffer,
    formatDescriptionOut: UnsafeMutablePointer<CMVideoFormatDescription?>
) -> OSStatus {
    var extensions: [String: AnyObject] = [:]
    for (key, value) in imageBuffer.attachments() where extensionKeysCommonWithImageBuffers.contains(key) {
        extensions[key] = value
    }
    extensions[kCMFormatDescriptionExtension_BytesPerRow as String] = CVPixelBufferGetBytesPerRow(imageBuffer) as NSNumber
    extensions[kCMFormatDescriptionExtension_Version as String] = 2 as NSNumber
    formatDescriptionOut.pointee = CMFormatDescription(
        mediaType: kCMMediaType_Video,
        mediaSubType: CVPixelBufferGetPixelFormatType(imageBuffer),
        extensions: NSDictionary(dictionary: extensions),
        videoDimensions: CMVideoDimensions(
            width: Int32(CVPixelBufferGetWidth(imageBuffer)),
            height: Int32(CVPixelBufferGetHeight(imageBuffer))
        )
    )
    return noErr
}

// MARK: - Reading

public func CMFormatDescriptionGetMediaType(_ desc: CMFormatDescription) -> CMMediaType {
    desc.mediaTypeCode
}

public func CMFormatDescriptionGetMediaSubType(_ desc: CMFormatDescription) -> FourCharCode {
    desc.mediaSubTypeCode
}

public func CMFormatDescriptionGetExtensions(_ desc: CMFormatDescription) -> CFDictionary? {
    desc.extensionDictionary
}

public func CMFormatDescriptionGetExtension(_ desc: CMFormatDescription, extensionKey: CFString) -> CFPropertyList? {
    desc.extensionValues[extensionKey as String]
}

/// Whether two descriptions describe the same: their types, their media's
/// particulars and their extensions.
public func CMFormatDescriptionEqual(_ formatDescription: CMFormatDescription?, otherFormatDescription: CMFormatDescription?) -> Bool {
    guard let formatDescription, let otherFormatDescription else { return formatDescription === otherFormatDescription }
    return formatDescription == otherFormatDescription
}

/// A video description's size; zero for another's.
public func CMVideoFormatDescriptionGetDimensions(_ videoDesc: CMVideoFormatDescription) -> CMVideoDimensions {
    videoDesc.videoDimensions ?? CMVideoDimensions()
}

/// The size the pictures show at: that of their clean aperture if asked,
/// and with a width for square pixels if asked.
public func CMVideoFormatDescriptionGetPresentationDimensions(
    _ videoDesc: CMVideoFormatDescription,
    usePixelAspectRatio: Bool,
    useCleanAperture: Bool
) -> CGSize {
    let dimensions = videoDesc.dimensions
    var width = Double(dimensions.width), height = Double(dimensions.height)
    if useCleanAperture, let size = videoDesc.cleanApertureSize { (width, height) = size }
    if usePixelAspectRatio, let aspect = videoDesc.extensionValues[kCMFormatDescriptionExtension_PixelAspectRatio as String] as? NSDictionary {
        let horizontal = (aspect.object(forKey: kCMFormatDescriptionKey_PixelAspectRatioHorizontalSpacing) as? NSNumber)?.doubleValue ?? 0
        let vertical = (aspect.object(forKey: kCMFormatDescriptionKey_PixelAspectRatioVerticalSpacing) as? NSNumber)?.doubleValue ?? 0
        if horizontal > 0, vertical > 0 { width *= horizontal / vertical }
    }
    return CGSize(width: width, height: height)
}

/// Whether an image buffer's pictures are what the description says: its
/// pixel format, its size, and the attachments it shares with
/// descriptions.
public func CMVideoFormatDescriptionMatchesImageBuffer(_ desc: CMVideoFormatDescription, imageBuffer: CVImageBuffer) -> Bool {
    guard desc.mediaTypeCode == kCMMediaType_Video,
        desc.mediaSubTypeCode == CVPixelBufferGetPixelFormatType(imageBuffer),
        let dimensions = desc.videoDimensions,
        Int(dimensions.width) == CVPixelBufferGetWidth(imageBuffer),
        Int(dimensions.height) == CVPixelBufferGetHeight(imageBuffer)
    else { return false }
    let extensions = desc.extensionValues
    let attachments = imageBuffer.attachments()
    return extensionKeysCommonWithImageBuffers.allSatisfy { key in
        switch (extensions[key], attachments[key]) {
        case (nil, nil): true
        case (let a?, let b?): (a as? NSObject)?.isEqual(b) ?? false
        default: false
        }
    }
}

/// The keys a description's extensions and an image buffer's attachments
/// both have.
public func CMVideoFormatDescriptionGetExtensionKeysCommonWithImageBuffers() -> CFArray {
    NSArray(array: extensionKeysCommonWithImageBuffers.map { $0 as NSString })
}

/// Those keys, as Apple's lists them.
let extensionKeysCommonWithImageBuffers: [String] = [
    "CVCleanAperture", "CVFieldCount", "CVFieldDetail", "CVPixelAspectRatio", "CVImageBufferColorPrimaries",
    "CVImageBufferTransferFunction", "CVImageBufferGammaLevel", "CVImageBufferYCbCrMatrix", "CVImageBufferICCProfile",
    "CVImageBufferChromaLocationTopField", "CVImageBufferChromaLocationBottomField", "MasteringDisplayColorVolume",
    "ContentLightLevelInfo", "ContentColorVolume", "AmbientViewingEnvironment", "LogTransferFunction",
]

extension CMFormatDescription: Equatable {

    public static func == (lhs: CMFormatDescription, rhs: CMFormatDescription) -> Bool {
        lhs === rhs || lhs.hasSameMedia(as: rhs) && lhs.extensions == rhs.extensions
    }

    /// Whether two describe the same, but for their extensions.
    private func hasSameMedia(as other: CMFormatDescription) -> Bool {
        mediaTypeCode == other.mediaTypeCode && mediaSubTypeCode == other.mediaSubTypeCode && videoDimensions == other.videoDimensions
            && timeCode?.frameDuration == other.timeCode?.frameDuration && timeCode?.frameQuanta == other.timeCode?.frameQuanta
            && timeCode?.flags == other.timeCode?.flags && streamDescription?.pointee == other.streamDescription?.pointee
            && magicCookie == other.magicCookie && hasSameLayout(as: other)
    }

    /// Whether two describe the same, but for some of their extensions and
    /// of the atoms that are in one.
    public func equalTo(
        _ otherFormatDescription: CMFormatDescription, extensionKeysToIgnore: [Extensions.Key] = [],
        sampleDescriptionExtensionAtomKeysToIgnore: [String] = []
    ) -> Bool {
        func compared(_ description: CMFormatDescription) -> Extensions {
            var extensions = description.extensions
            for key in extensionKeysToIgnore { extensions[key] = nil }
            if let atoms = extensions[.sampleDescriptionExtensionAtoms]?.propertyListRepresentation as? NSDictionary {
                var kept = Extensions(atoms)
                for key in sampleDescriptionExtensionAtomKeysToIgnore { kept[key as NSString] = nil }
                extensions[.sampleDescriptionExtensionAtoms] = Extensions.Value(kept.dictionary ?? NSDictionary())
            }
            return extensions
        }
        return hasSameMedia(as: otherFormatDescription) && compared(self) == compared(otherFormatDescription)
    }
}

/// Whether two descriptions describe the same, but for extensions and atoms
/// whose keys are given, one or an array.
public func CMFormatDescriptionEqualIgnoringExtensionKeys(
    _ formatDescription: CMFormatDescription?, otherFormatDescription: CMFormatDescription?,
    extensionKeysToIgnore formatDescriptionExtensionKeysToIgnore: CFTypeRef?, sampleDescriptionExtensionAtomKeysToIgnore: CFTypeRef?
) -> Bool {
    guard let formatDescription, let otherFormatDescription else { return formatDescription === otherFormatDescription }
    func keys(_ value: CFTypeRef?) -> [String] {
        if let key = value as? NSString { return [key as String] }
        return (value as? NSArray ?? NSArray()).compactMap { swift($0) as? String }
    }
    return formatDescription.equalTo(
        otherFormatDescription,
        extensionKeysToIgnore: keys(formatDescriptionExtensionKeysToIgnore).map { CMFormatDescription.Extensions.Key(rawValue: $0 as NSString) },
        sampleDescriptionExtensionAtomKeysToIgnore: keys(sampleDescriptionExtensionAtomKeysToIgnore))
}

public func CMFormatDescriptionGetTypeID() -> CFTypeID {
    CMFormatDescription.typeID
}

// MARK: - Swift

extension CMFormatDescription {

    /// A media type, by its four-character code.
    public struct MediaType: RawRepresentable, Hashable, Sendable, CustomStringConvertible {

        public var rawValue: CMMediaType

        public init(rawValue: CMMediaType) {
            self.rawValue = rawValue
        }

        public init(string: String) {
            self.init(rawValue: fourCharCode(string))
        }

        public var description: String { describe(rawValue) }

        public static let video = MediaType(rawValue: kCMMediaType_Video)
        public static let audio = MediaType(rawValue: kCMMediaType_Audio)
        public static let muxed = MediaType(rawValue: kCMMediaType_Muxed)
        public static let text = MediaType(rawValue: kCMMediaType_Text)
        public static let closedCaption = MediaType(rawValue: kCMMediaType_ClosedCaption)
        public static let subtitle = MediaType(rawValue: kCMMediaType_Subtitle)
        public static let timeCode = MediaType(rawValue: kCMMediaType_TimeCode)
        public static let metadata = MediaType(rawValue: kCMMediaType_Metadata)
        public static let taggedBufferGroup = MediaType(rawValue: kCMMediaType_TaggedBufferGroup)
    }

    /// A codec or pixel format, by its four-character code.
    public struct MediaSubType: RawRepresentable, Hashable, Sendable, CustomStringConvertible {

        public var rawValue: FourCharCode

        public init(rawValue: FourCharCode) {
            self.rawValue = rawValue
        }

        public init(string: String) {
            self.init(rawValue: fourCharCode(string))
        }

        public var description: String { describe(rawValue) }

        public static let linearPCM = MediaSubType(rawValue: kAudioFormatLinearPCM)
        public static let ac3 = MediaSubType(rawValue: kAudioFormatAC3)
        public static let iec60958AC3 = MediaSubType(rawValue: kAudioFormat60958AC3)
        public static let appleIMA4 = MediaSubType(rawValue: kAudioFormatAppleIMA4)
        public static let mpeg4AAC = MediaSubType(rawValue: kAudioFormatMPEG4AAC)
        public static let mpeg4CELP = MediaSubType(rawValue: kAudioFormatMPEG4CELP)
        public static let mpeg4HVXC = MediaSubType(rawValue: kAudioFormatMPEG4HVXC)
        public static let mpeg4TwinVQ = MediaSubType(rawValue: kAudioFormatMPEG4TwinVQ)
        public static let mace3 = MediaSubType(rawValue: kAudioFormatMACE3)
        public static let mace6 = MediaSubType(rawValue: kAudioFormatMACE6)
        public static let uLaw = MediaSubType(rawValue: kAudioFormatULaw)
        public static let aLaw = MediaSubType(rawValue: kAudioFormatALaw)
        public static let qDesign = MediaSubType(rawValue: kAudioFormatQDesign)
        public static let qDesign2 = MediaSubType(rawValue: kAudioFormatQDesign2)
        public static let qualcomm = MediaSubType(rawValue: kAudioFormatQUALCOMM)
        public static let mpegLayer1 = MediaSubType(rawValue: kAudioFormatMPEGLayer1)
        public static let mpegLayer2 = MediaSubType(rawValue: kAudioFormatMPEGLayer2)
        public static let mpegLayer3 = MediaSubType(rawValue: kAudioFormatMPEGLayer3)
        public static let timeCode = MediaSubType(rawValue: kAudioFormatTimeCode)
        public static let midiStream = MediaSubType(rawValue: kAudioFormatMIDIStream)
        public static let parameterValueStream = MediaSubType(rawValue: kAudioFormatParameterValueStream)
        public static let appleLossless = MediaSubType(rawValue: kAudioFormatAppleLossless)
        public static let mpeg4AAC_HE = MediaSubType(rawValue: kAudioFormatMPEG4AAC_HE)
        public static let mpeg4AAC_LD = MediaSubType(rawValue: kAudioFormatMPEG4AAC_LD)
        public static let mpeg4AAC_ELD = MediaSubType(rawValue: kAudioFormatMPEG4AAC_ELD)
        public static let mpeg4AAC_ELD_SBR = MediaSubType(rawValue: kAudioFormatMPEG4AAC_ELD_SBR)
        public static let mpeg4AAC_ELD_V2 = MediaSubType(rawValue: kAudioFormatMPEG4AAC_ELD_V2)
        public static let mpeg4AAC_HE_V2 = MediaSubType(rawValue: kAudioFormatMPEG4AAC_HE_V2)
        public static let mpeg4AAC_Spatial = MediaSubType(rawValue: kAudioFormatMPEG4AAC_Spatial)
        public static let mpegD_USAC = MediaSubType(rawValue: kAudioFormatMPEGD_USAC)
        public static let amr = MediaSubType(rawValue: kAudioFormatAMR)
        public static let amr_WB = MediaSubType(rawValue: kAudioFormatAMR_WB)
        public static let audible = MediaSubType(rawValue: kAudioFormatAudible)
        public static let iLBC = MediaSubType(rawValue: kAudioFormatiLBC)
        public static let dviIntelIMA = MediaSubType(rawValue: kAudioFormatDVIIntelIMA)
        public static let microsoftGSM = MediaSubType(rawValue: kAudioFormatMicrosoftGSM)
        public static let aes3 = MediaSubType(rawValue: kAudioFormatAES3)
        public static let enhancedAC3 = MediaSubType(rawValue: kAudioFormatEnhancedAC3)
        public static let flac = MediaSubType(rawValue: kAudioFormatFLAC)
        public static let opus = MediaSubType(rawValue: kAudioFormatOpus)
        public static let aacLCProtected = MediaSubType(rawValue: 0x7061_6163)
        public static let aacAudibleProtected = MediaSubType(rawValue: 0x6161_6163)
        public static let pixelFormat_32ARGB = MediaSubType(rawValue: kCMPixelFormat_32ARGB)
        public static let pixelFormat_32BGRA = MediaSubType(rawValue: kCMPixelFormat_32BGRA)
        public static let pixelFormat_24RGB = MediaSubType(rawValue: kCMPixelFormat_24RGB)
        public static let pixelFormat_16BE555 = MediaSubType(rawValue: kCMPixelFormat_16BE555)
        public static let pixelFormat_16BE565 = MediaSubType(rawValue: kCMPixelFormat_16BE565)
        public static let pixelFormat_16LE555 = MediaSubType(rawValue: kCMPixelFormat_16LE555)
        public static let pixelFormat_16LE565 = MediaSubType(rawValue: kCMPixelFormat_16LE565)
        public static let pixelFormat_16LE5551 = MediaSubType(rawValue: kCMPixelFormat_16LE5551)
        public static let pixelFormat_422YpCbCr8 = MediaSubType(rawValue: kCMPixelFormat_422YpCbCr8)
        public static let pixelFormat_422YpCbCr8_yuvs = MediaSubType(rawValue: kCMPixelFormat_422YpCbCr8_yuvs)
        public static let pixelFormat_444YpCbCr8 = MediaSubType(rawValue: kCMPixelFormat_444YpCbCr8)
        public static let pixelFormat_4444YpCbCrA8 = MediaSubType(rawValue: kCMPixelFormat_4444YpCbCrA8)
        public static let pixelFormat_422YpCbCr16 = MediaSubType(rawValue: kCMPixelFormat_422YpCbCr16)
        public static let pixelFormat_422YpCbCr10 = MediaSubType(rawValue: kCMPixelFormat_422YpCbCr10)
        public static let pixelFormat_444YpCbCr10 = MediaSubType(rawValue: kCMPixelFormat_444YpCbCr10)
        public static let pixelFormat_8IndexedGray_WhiteIsZero = MediaSubType(rawValue: kCMPixelFormat_8IndexedGray_WhiteIsZero)
        public static let animation = MediaSubType(rawValue: kCMVideoCodecType_Animation)
        public static let cinepak = MediaSubType(rawValue: kCMVideoCodecType_Cinepak)
        public static let jpeg = MediaSubType(rawValue: kCMVideoCodecType_JPEG)
        public static let jpeg_OpenDML = MediaSubType(rawValue: kCMVideoCodecType_JPEG_OpenDML)
        public static let sorensonVideo = MediaSubType(rawValue: kCMVideoCodecType_SorensonVideo)
        public static let sorensonVideo3 = MediaSubType(rawValue: kCMVideoCodecType_SorensonVideo3)
        public static let h263 = MediaSubType(rawValue: kCMVideoCodecType_H263)
        public static let h264 = MediaSubType(rawValue: kCMVideoCodecType_H264)
        public static let hevc = MediaSubType(rawValue: kCMVideoCodecType_HEVC)
        public static let hevcWithAlpha = MediaSubType(rawValue: kCMVideoCodecType_HEVCWithAlpha)
        public static let mpeg4Video = MediaSubType(rawValue: kCMVideoCodecType_MPEG4Video)
        public static let mpeg2Video = MediaSubType(rawValue: kCMVideoCodecType_MPEG2Video)
        public static let mpeg1Video = MediaSubType(rawValue: kCMVideoCodecType_MPEG1Video)
        public static let dvcNTSC = MediaSubType(rawValue: kCMVideoCodecType_DVCNTSC)
        public static let dvcPAL = MediaSubType(rawValue: kCMVideoCodecType_DVCPAL)
        public static let dvcProPAL = MediaSubType(rawValue: kCMVideoCodecType_DVCProPAL)
        public static let dvcPro50NTSC = MediaSubType(rawValue: kCMVideoCodecType_DVCPro50NTSC)
        public static let dvcPro50PAL = MediaSubType(rawValue: kCMVideoCodecType_DVCPro50PAL)
        public static let dvcPROHD720p60 = MediaSubType(rawValue: kCMVideoCodecType_DVCPROHD720p60)
        public static let dvcPROHD720p50 = MediaSubType(rawValue: kCMVideoCodecType_DVCPROHD720p50)
        public static let dvcPROHD1080i60 = MediaSubType(rawValue: kCMVideoCodecType_DVCPROHD1080i60)
        public static let dvcPROHD1080i50 = MediaSubType(rawValue: kCMVideoCodecType_DVCPROHD1080i50)
        public static let dvcPROHD1080p30 = MediaSubType(rawValue: kCMVideoCodecType_DVCPROHD1080p30)
        public static let dvcPROHD1080p25 = MediaSubType(rawValue: kCMVideoCodecType_DVCPROHD1080p25)
        public static let proRes4444XQ = MediaSubType(rawValue: kCMVideoCodecType_AppleProRes4444XQ)
        public static let proRes4444 = MediaSubType(rawValue: kCMVideoCodecType_AppleProRes4444)
        public static let proRes422HQ = MediaSubType(rawValue: kCMVideoCodecType_AppleProRes422HQ)
        public static let proRes422 = MediaSubType(rawValue: kCMVideoCodecType_AppleProRes422)
        public static let proRes422LT = MediaSubType(rawValue: kCMVideoCodecType_AppleProRes422LT)
        public static let proRes422Proxy = MediaSubType(rawValue: kCMVideoCodecType_AppleProRes422Proxy)
        public static let proResRAW = MediaSubType(rawValue: kCMVideoCodecType_AppleProResRAW)
        public static let proResRAWHQ = MediaSubType(rawValue: kCMVideoCodecType_AppleProResRAWHQ)
        public static let mpeg1System = MediaSubType(rawValue: kCMMuxedStreamType_MPEG1System)
        public static let mpeg2Transport = MediaSubType(rawValue: kCMMuxedStreamType_MPEG2Transport)
        public static let mpeg2Program = MediaSubType(rawValue: kCMMuxedStreamType_MPEG2Program)
        public static let dv = MediaSubType(rawValue: kCMMuxedStreamType_DV)
        public static let embeddedDeviceScreenRecording = MediaSubType(rawValue: kCMMuxedStreamType_EmbeddedDeviceScreenRecording)
        public static let cea608 = MediaSubType(rawValue: kCMClosedCaptionFormatType_CEA608)
        public static let cea708 = MediaSubType(rawValue: kCMClosedCaptionFormatType_CEA708)
        public static let atsc = MediaSubType(rawValue: kCMClosedCaptionFormatType_ATSC)
        public static let qt = MediaSubType(rawValue: kCMTextFormatType_QTText)
        public static let mobile3GPP = MediaSubType(rawValue: kCMTextFormatType_3GText)
        public static let webVTT = MediaSubType(rawValue: kCMSubtitleFormatType_WebVTT)
        public static let timeCode32 = MediaSubType(rawValue: kCMTimeCodeFormatType_TimeCode32)
        public static let timeCode64 = MediaSubType(rawValue: kCMTimeCodeFormatType_TimeCode64)
        public static let counter32 = MediaSubType(rawValue: kCMTimeCodeFormatType_Counter32)
        public static let counter64 = MediaSubType(rawValue: kCMTimeCodeFormatType_Counter64)
        public static let icy = MediaSubType(rawValue: kCMMetadataFormatType_ICY)
        public static let id3 = MediaSubType(rawValue: kCMMetadataFormatType_ID3)
        public static let boxed = MediaSubType(rawValue: kCMMetadataFormatType_Boxed)
        public static let emsg = MediaSubType(rawValue: kCMMetadataFormatType_EMSG)
        public static let tbgr = MediaSubType(rawValue: kCMMediaType_TaggedBufferGroup)
    }

    /// The errors the description's initializers throw: an `NSError` in
    /// `NSOSStatusErrorDomain` with the status as its code.
    public struct Error: Sendable {
        public static var invalidParameter: NSError { status(kCMFormatDescriptionError_InvalidParameter) }
        public static var allocationFailed: NSError { status(kCMFormatDescriptionError_AllocationFailed) }
        public static var valueNotAvailable: NSError { status(kCMFormatDescriptionError_ValueNotAvailable) }

        static func status(_ status: OSStatus) -> NSError {
            NSError(domain: NSOSStatusErrorDomain, code: Int(status))
        }
    }

    public static var typeID: CFTypeID { CFTypeID(bitPattern: ObjectIdentifier(CMFormatDescription.self).hashValue) }

    public convenience init(mediaType: MediaType, mediaSubType: MediaSubType, extensions: Extensions? = nil) throws {
        self.init(
            mediaType: mediaType.rawValue,
            mediaSubType: mediaSubType.rawValue,
            extensions: extensions?.dictionary,
            videoDimensions: mediaType == .video ? CMVideoDimensions() : nil
        )
    }

    public convenience init(videoCodecType: MediaSubType, width: Int, height: Int, extensions: Extensions? = nil) throws {
        self.init(
            mediaType: kCMMediaType_Video,
            mediaSubType: videoCodecType.rawValue,
            extensions: extensions?.dictionary,
            videoDimensions: CMVideoDimensions(width: Int32(width), height: Int32(height))
        )
    }

    public convenience init(imageBuffer: CVImageBuffer) throws {
        var made: CMFormatDescription?
        _ = CMVideoFormatDescriptionCreateForImageBuffer(allocator: nil, imageBuffer: imageBuffer, formatDescriptionOut: &made)
        self.init(
            mediaType: made!.mediaTypeCode,
            mediaSubType: made!.mediaSubTypeCode,
            extensions: made!.extensionDictionary,
            videoDimensions: made!.videoDimensions
        )
    }

    public var mediaType: MediaType {
        MediaType(rawValue: mediaTypeCode)
    }

    public var mediaSubType: MediaSubType {
        MediaSubType(rawValue: mediaSubTypeCode)
    }

    public var extensions: Extensions {
        Extensions(extensionDictionary)
    }

    public var dimensions: CMVideoDimensions {
        CMVideoFormatDescriptionGetDimensions(self)
    }

    public func presentationDimensions(usePixelAspectRatio: Bool = true, useCleanAperture: Bool = true) -> CGSize {
        CMVideoFormatDescriptionGetPresentationDimensions(self, usePixelAspectRatio: usePixelAspectRatio, useCleanAperture: useCleanAperture)
    }

    public func matchesImageBuffer(_ imageBuffer: CVImageBuffer) -> Bool {
        CMVideoFormatDescriptionMatchesImageBuffer(self, imageBuffer: imageBuffer)
    }
}

/// A code's four characters, as Apple's descriptions print them: in
/// quotes, or as hexadecimal if they aren't all printable.
func describe(_ code: FourCharCode) -> String {
    let bytes = (0..<4).map { UInt8(truncatingIfNeeded: code >> (24 - 8 * $0)) }
    guard bytes.allSatisfy({ (0x20..<0x7F).contains($0) }) else {
        let hex = String(code, radix: 16)
        return "0x" + String(repeating: "0", count: 8 - hex.count) + hex
    }
    return "'" + String(decoding: bytes, as: UTF8.self) + "'"
}

/// The code of up to four ASCII characters.
func fourCharCode(_ string: String) -> FourCharCode {
    var bytes = Array(string.utf8.prefix(4))
    while bytes.count < 4 { bytes.append(0x20) }
    return bytes.reduce(0) { $0 << 8 | FourCharCode($1) }
}

// MARK: - Constants

public let kCMMediaType_Video: CMMediaType = 0x7669_6465  // 'vide'
public let kCMMediaType_Audio: CMMediaType = 0x736F_756E  // 'soun'
public let kCMMediaType_Muxed: CMMediaType = 0x6D75_7878  // 'muxx'
public let kCMMediaType_Text: CMMediaType = 0x7465_7874  // 'text'
public let kCMMediaType_ClosedCaption: CMMediaType = 0x636C_6370  // 'clcp'
public let kCMMediaType_Subtitle: CMMediaType = 0x7362_746C  // 'sbtl'
public let kCMMediaType_TimeCode: CMMediaType = 0x746D_6364  // 'tmcd'
public let kCMMediaType_Metadata: CMMediaType = 0x6D65_7461  // 'meta'

public let kCMVideoCodecType_H264: CMVideoCodecType = 0x6176_6331  // 'avc1'
public let kCMVideoCodecType_HEVC: CMVideoCodecType = 0x6876_6331  // 'hvc1'
public let kCMVideoCodecType_AV1: CMVideoCodecType = 0x6176_3031  // 'av01'
public let kCMVideoCodecType_VP9: CMVideoCodecType = 0x7670_3039  // 'vp09'
public let kCMVideoCodecType_JPEG: CMVideoCodecType = 0x6A70_6567  // 'jpeg'
public let kCMVideoCodecType_MPEG4Video: CMVideoCodecType = 0x6D70_3476  // 'mp4v'
public let kCMVideoCodecType_AppleProRes422: CMVideoCodecType = 0x6170_636E  // 'apcn'
public let kCMVideoCodecType_AppleProRes4444: CMVideoCodecType = 0x6170_3468  // 'ap4h'

public let kCMFormatDescriptionError_InvalidParameter: OSStatus = -12710
public let kCMFormatDescriptionError_AllocationFailed: OSStatus = -12711
public let kCMFormatDescriptionError_ValueNotAvailable: OSStatus = -12718

public nonisolated(unsafe) let kCMFormatDescriptionExtension_BytesPerRow: CFString = "CVBytesPerRow"
public nonisolated(unsafe) let kCMFormatDescriptionExtension_Version: CFString = "Version"
public nonisolated(unsafe) let kCMFormatDescriptionExtension_FormatName: CFString = "FormatName"
public nonisolated(unsafe) let kCMFormatDescriptionExtension_FullRangeVideo: CFString = "FullRangeVideo"
public nonisolated(unsafe) let kCMFormatDescriptionExtension_SampleDescriptionExtensionAtoms: CFString = "SampleDescriptionExtensionAtoms"
public nonisolated(unsafe) let kCMFormatDescriptionExtension_YCbCrMatrix: CFString = kCVImageBufferYCbCrMatrixKey
public nonisolated(unsafe) let kCMFormatDescriptionExtension_ColorPrimaries: CFString = kCVImageBufferColorPrimariesKey
public nonisolated(unsafe) let kCMFormatDescriptionExtension_TransferFunction: CFString = kCVImageBufferTransferFunctionKey
public nonisolated(unsafe) let kCMFormatDescriptionExtension_PixelAspectRatio: CFString = kCVImageBufferPixelAspectRatioKey
public nonisolated(unsafe) let kCMFormatDescriptionExtension_CleanAperture: CFString = kCVImageBufferCleanApertureKey
