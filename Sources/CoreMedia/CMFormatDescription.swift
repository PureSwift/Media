import PixelBuffers

/// What a track's samples are: their media type and subtype (a codec, or a
/// pixel format), extensions that say more of them, and for video its size
/// and for audio its stream description and magic cookie.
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

    init(
        mediaType: CMMediaType,
        mediaSubType: FourCharCode,
        extensions: CFDictionary?,
        videoDimensions: CMVideoDimensions? = nil,
        streamDescription: AudioStreamBasicDescription? = nil,
        magicCookie: [UInt8] = []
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
        if magicCookie.isEmpty {
            self.magicCookieBytes = nil
        } else {
            let copy = UnsafeMutableRawBufferPointer.allocate(byteCount: magicCookie.count, alignment: 16)
            magicCookie.withUnsafeBytes { copy.copyMemory(from: $0) }
            self.magicCookieBytes = copy
        }
    }

    deinit {
        streamDescription?.deallocate()
        magicCookieBytes?.deallocate()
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

/// A description of audio: its stream description, which must have a
/// sample rate, and its magic cookie. The channel layout isn't kept.
public func CMAudioFormatDescriptionCreate(
    allocator: CFAllocator?,
    asbd: UnsafePointer<AudioStreamBasicDescription>,
    layoutSize: Int,
    layout: UnsafePointer<AudioChannelLayout>?,
    magicCookieSize: Int,
    magicCookie: UnsafeRawPointer?,
    extensions: CFDictionary?,
    formatDescriptionOut: UnsafeMutablePointer<CMAudioFormatDescription?>
) -> OSStatus {
    let description = asbd.pointee
    guard description.mSampleRate > 0, magicCookieSize >= 0, magicCookieSize == 0 || magicCookie != nil else {
        return kCMFormatDescriptionError_InvalidParameter
    }
    formatDescriptionOut.pointee = CMFormatDescription(
        mediaType: kCMMediaType_Audio,
        mediaSubType: description.mFormatID,
        extensions: extensions,
        streamDescription: description,
        magicCookie: Array(UnsafeRawBufferPointer(start: magicCookie, count: magicCookieSize))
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

/// The size the pictures show at.
public func CMVideoFormatDescriptionGetPresentationDimensions(
    _ videoDesc: CMVideoFormatDescription,
    usePixelAspectRatio: Bool,
    useCleanAperture: Bool
) -> CGSize {
    let dimensions = CMVideoFormatDescriptionGetDimensions(videoDesc)
    return CGSize(width: Int(dimensions.width), height: Int(dimensions.height))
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
/// both have, as Apple's lists them.
private let extensionKeysCommonWithImageBuffers: [String] = [
    "CVCleanAperture", "CVFieldCount", "CVFieldDetail", "CVPixelAspectRatio", "CVImageBufferColorPrimaries",
    "CVImageBufferTransferFunction", "CVImageBufferGammaLevel", "CVImageBufferYCbCrMatrix", "CVImageBufferICCProfile",
    "CVImageBufferChromaLocationTopField", "CVImageBufferChromaLocationBottomField", "MasteringDisplayColorVolume",
    "ContentLightLevelInfo", "ContentColorVolume", "AmbientViewingEnvironment", "LogTransferFunction",
]

/// An audio description's stream description, which stays put while the
/// description does; nil for another's.
public func CMAudioFormatDescriptionGetStreamBasicDescription(_ desc: CMAudioFormatDescription) -> UnsafePointer<AudioStreamBasicDescription>? {
    desc.streamDescription.map { UnsafePointer($0) }
}

/// An audio description's magic cookie and its size, which stays put while
/// the description does; nil and 0 if it has none.
public func CMAudioFormatDescriptionGetMagicCookie(_ desc: CMAudioFormatDescription, sizeOut: UnsafeMutablePointer<Int>?) -> UnsafeRawPointer? {
    sizeOut?.pointee = desc.magicCookieBytes?.count ?? 0
    return desc.magicCookieBytes.flatMap { UnsafeRawPointer($0.baseAddress) }
}

extension CMFormatDescription: Equatable {

    public static func == (lhs: CMFormatDescription, rhs: CMFormatDescription) -> Bool {
        if lhs === rhs { return true }
        guard lhs.mediaTypeCode == rhs.mediaTypeCode, lhs.mediaSubTypeCode == rhs.mediaSubTypeCode,
            lhs.videoDimensions == rhs.videoDimensions, lhs.streamDescription?.pointee == rhs.streamDescription?.pointee,
            lhs.magicCookie == rhs.magicCookie
        else { return false }
        return (lhs.extensionDictionary ?? NSDictionary()).isEqual(rhs.extensionDictionary ?? NSDictionary())
    }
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
        public static let mpeg4AAC = MediaSubType(rawValue: kAudioFormatMPEG4AAC)
        public static let mpeg4AAC_HE = MediaSubType(rawValue: kAudioFormatMPEG4AAC_HE)
        public static let appleLossless = MediaSubType(rawValue: kAudioFormatAppleLossless)
        public static let opus = MediaSubType(rawValue: kAudioFormatOpus)
        public static let flac = MediaSubType(rawValue: kAudioFormatFLAC)
        public static let ac3 = MediaSubType(rawValue: kAudioFormatAC3)
        public static let enhancedAC3 = MediaSubType(rawValue: kAudioFormatEnhancedAC3)
        public static let mpegLayer3 = MediaSubType(rawValue: kAudioFormatMPEGLayer3)
        public static let uLaw = MediaSubType(rawValue: kAudioFormatULaw)
        public static let aLaw = MediaSubType(rawValue: kAudioFormatALaw)

        public static let h264 = MediaSubType(rawValue: kCMVideoCodecType_H264)
        public static let hevc = MediaSubType(rawValue: kCMVideoCodecType_HEVC)
        public static let jpeg = MediaSubType(rawValue: kCMVideoCodecType_JPEG)
        public static let mpeg4Video = MediaSubType(rawValue: kCMVideoCodecType_MPEG4Video)
        public static let proRes422 = MediaSubType(rawValue: kCMVideoCodecType_AppleProRes422)
        public static let proRes4444 = MediaSubType(rawValue: kCMVideoCodecType_AppleProRes4444)

        public static let pixelFormat_32ARGB = MediaSubType(rawValue: kCVPixelFormatType_32ARGB)
        public static let pixelFormat_32BGRA = MediaSubType(rawValue: kCVPixelFormatType_32BGRA)
        public static let pixelFormat_24RGB = MediaSubType(rawValue: kCVPixelFormatType_24RGB)
        public static let pixelFormat_422YpCbCr8 = MediaSubType(rawValue: kCVPixelFormatType_422YpCbCr8)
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

    public convenience init(mediaType: MediaType, mediaSubType: MediaSubType) throws {
        self.init(
            mediaType: mediaType.rawValue,
            mediaSubType: mediaSubType.rawValue,
            extensions: nil,
            videoDimensions: mediaType == .video ? CMVideoDimensions() : nil
        )
    }

    public convenience init(videoCodecType: MediaSubType, width: Int, height: Int) throws {
        self.init(
            mediaType: kCMMediaType_Video,
            mediaSubType: videoCodecType.rawValue,
            extensions: nil,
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

    /// A description of audio, which must have a sample rate.
    public convenience init(audioStreamBasicDescription: AudioStreamBasicDescription, magicCookie: Data? = nil) throws {
        guard audioStreamBasicDescription.mSampleRate > 0 else { throw Error.invalidParameter }
        self.init(
            mediaType: kCMMediaType_Audio,
            mediaSubType: audioStreamBasicDescription.mFormatID,
            extensions: nil,
            streamDescription: audioStreamBasicDescription,
            magicCookie: magicCookie.map { Array($0) } ?? []
        )
    }

    public var mediaType: MediaType {
        MediaType(rawValue: mediaTypeCode)
    }

    public var mediaSubType: MediaSubType {
        MediaSubType(rawValue: mediaSubTypeCode)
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

    public var audioStreamBasicDescription: AudioStreamBasicDescription? {
        streamDescription?.pointee
    }

    public var magicCookie: Data? {
        magicCookieBytes.map { Data($0) }
    }

    public func withMagicCookie<R>(_ body: (UnsafeRawBufferPointer?) throws -> R) rethrows -> R {
        try body(magicCookieBytes.map { UnsafeRawBufferPointer($0) })
    }
}

/// A code's four characters, as Apple's descriptions print them: in
/// quotes, or as hexadecimal if they aren't all printable.
private func describe(_ code: FourCharCode) -> String {
    let bytes = (0..<4).map { UInt8(truncatingIfNeeded: code >> (24 - 8 * $0)) }
    guard bytes.allSatisfy({ (0x20..<0x7F).contains($0) }) else {
        let hex = String(code, radix: 16)
        return "0x" + String(repeating: "0", count: 8 - hex.count) + hex
    }
    return "'" + String(decoding: bytes, as: UTF8.self) + "'"
}

/// The code of up to four ASCII characters.
private func fourCharCode(_ string: String) -> FourCharCode {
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
