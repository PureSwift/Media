// What descriptions of audio say: its stream, cookie, channel layout, and
// the formats it can be decoded as.

import Foundation

/// The formats audio can be decoded as, the richest first: those its cookie
/// says for AAC, and its own otherwise, with the layout its channels have.
func decodableFormatList(_ description: AudioStreamBasicDescription, magicCookie: [UInt8], channelLayout: [UInt8]) -> [AudioFormatListItem] {
    let unknown = kAudioChannelLayoutTag_Unknown
    func item(_ description: AudioStreamBasicDescription, _ tag: AudioChannelLayoutTag) -> AudioFormatListItem {
        AudioFormatListItem(mASBD: description, mChannelLayoutTag: tag)
    }
    switch description.mFormatID {
    case kAudioFormatMPEG4AAC, kAudioFormatMPEG4AAC_HE, kAudioFormatMPEG4AAC_HE_V2:
        guard let format = audioSpecificConfig(inCookie: magicCookie).flatMap(AACStreamFormat.init(audioSpecificConfig:)) else { break }
        // HE-AAC's isn't said to be version 2, as Apple's has it.
        return format.formatList.filter { description.mFormatID != kAudioFormatMPEG4AAC_HE || $0.mASBD.mFormatID != kAudioFormatMPEG4AAC_HE_V2 }
    case kAudioFormatAppleLossless:
        if let described = appleLosslessDescription(cookie: magicCookie) {
            return [item(described, CoreAudioTypes.channelLayoutTag(codedChannels: described.mChannelsPerFrame))]
        }
        // Nothing else says how many frames its packets have.
        var described = description
        described.mFramesPerPacket = 0
        described.mFormatFlags = 0
        return [item(described, unknown)]
    case kAudioFormatAMR:
        // It has one rate and one channel.
        var described = description
        described.mSampleRate = 8000
        described.mFramesPerPacket = 160
        described.mChannelsPerFrame = 1
        return [item(described, kAudioChannelLayoutTag_Mono)]
    case kAudioFormatAMR_WB:
        var described = description
        described.mSampleRate = 16000
        described.mFramesPerPacket = 320
        described.mChannelsPerFrame = 1
        return [item(described, kAudioChannelLayoutTag_Mono)]
    case kAudioFormatAC3, kAudioFormatEnhancedAC3:
        // Its box says which speakers it's for.
        guard let tag = dolbyLayoutTag(box: magicCookie) else { break }
        var described = description
        described.mChannelsPerFrame = tag & 0xFFFF
        return [item(described, tag)]
    case kAudioFormatOpus where magicCookie.starts(with: Array("OpusHead".utf8)) && magicCookie.count >= 10:
        // Its packets say how many frames they have.
        var described = description
        described.mFramesPerPacket = 0
        described.mChannelsPerFrame = UInt32(magicCookie[9])
        return [item(described, layoutTag([], channels: described.mChannelsPerFrame) ?? unknown)]
    case kAudioFormatFLAC where magicCookie.isEmpty:
        return [item(description, unknown)]
    default:
        break
    }
    return [item(description, layoutTag(channelLayout, channels: description.mChannelsPerFrame) ?? unknown)]
}

/// The speakers that a `dac3` or `dec3` box says: its coding mode's, and one
/// for bass.
func dolbyLayoutTag(box: [UInt8]) -> AudioChannelLayoutTag? {
    guard box.count >= 11 else { return nil }
    let mode: UInt8
    let hasBass: Bool
    switch Array(box[4..<8]) {
    case Array("dac3".utf8): (mode, hasBass) = (box[9] >> 3 & 7, box[9] >> 2 & 1 == 1)
    case Array("dec3".utf8) where box.count >= 13: (mode, hasBass) = (box[11] >> 1 & 7, box[11] & 1 == 1)
    default: return nil
    }
    return switch (mode, hasBass) {
    case (1, false): kAudioChannelLayoutTag_Mono
    case (0, false), (2, false): kAudioChannelLayoutTag_Stereo
    case (3, false): kAudioChannelLayoutTag_AC3_3_0
    case (4, false): kAudioChannelLayoutTag_ITU_2_1
    case (5, false): kAudioChannelLayoutTag_AC3_3_1
    case (6, false): kAudioChannelLayoutTag_ITU_2_2
    case (7, false): kAudioChannelLayoutTag_MPEG_5_0_C
    case (1, true): kAudioChannelLayoutTag_AC3_1_0_1
    case (0, true), (2, true): kAudioChannelLayoutTag_DVD_4
    case (3, true): kAudioChannelLayoutTag_AC3_3_0_1
    case (4, true): kAudioChannelLayoutTag_AC3_2_1_1
    case (5, true): kAudioChannelLayoutTag_AC3_3_1_1
    case (6, true): kAudioChannelLayoutTag_DVD_18
    default: kAudioChannelLayoutTag_MPEG_5_1_C
    }
}

/// The tag of a layout, or of that mono and stereo have without one.
func layoutTag(_ layout: [UInt8], channels: UInt32) -> AudioChannelLayoutTag? {
    guard !layout.isEmpty else {
        switch channels {
        case 1: return kAudioChannelLayoutTag_Mono
        case 2: return kAudioChannelLayoutTag_Stereo
        default: return nil
        }
    }
    guard layout.count >= 12 else { return nil }
    let words = layout.withUnsafeBytes { bytes in (0..<3).map { bytes.loadUnaligned(fromByteOffset: $0 * 4, as: UInt32.self) } }
    switch words[0] {
    case kAudioChannelLayoutTag_UseChannelDescriptions: return nil
    case kAudioChannelLayoutTag_UseChannelBitmap:
        switch AudioChannelBitmap(rawValue: words[1]) {
        case [.bit_Left, .bit_Right]: return kAudioChannelLayoutTag_Stereo
        case .bit_Center: return kAudioChannelLayoutTag_Mono
        default: return nil
        }
    case let tag: return tag & 0xFFFF_0000 == kAudioChannelLayoutTag_Unknown ? nil : tag
    }
}

/// The formats Apple's frameworks have decoders for.
private let decodableFormats: Set<AudioFormatID> = [
    kAudioFormatLinearPCM, kAudioFormatAC3, kAudioFormatEnhancedAC3, kAudioFormatAppleIMA4, kAudioFormatMPEG4AAC, kAudioFormatMPEG4AAC_HE,
    kAudioFormatMPEG4AAC_HE_V2, kAudioFormatMPEG4AAC_LD, kAudioFormatMPEG4AAC_ELD, kAudioFormatMPEG4AAC_ELD_SBR, kAudioFormatMPEG4AAC_ELD_V2,
    kAudioFormatULaw, kAudioFormatALaw, kAudioFormatMPEGLayer1, kAudioFormatMPEGLayer2, kAudioFormatMPEGLayer3, kAudioFormatAppleLossless,
    kAudioFormatAMR, kAudioFormatAMR_WB, kAudioFormatiLBC, kAudioFormatDVIIntelIMA, kAudioFormatMicrosoftGSM, kAudioFormatFLAC, kAudioFormatOpus,
]

// MARK: - Functions

/// A description of audio: its stream description, which must have a
/// sample rate, its magic cookie, and its channel layout if that has as
/// many channels.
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
    guard description.mSampleRate > 0, magicCookieSize >= 0, magicCookieSize == 0 || magicCookie != nil,
        layoutSize >= 0, layoutSize == 0 || layout != nil
    else { return kCMFormatDescriptionError_InvalidParameter }
    var layoutBytes = Array(UnsafeRawBufferPointer(start: layout, count: layoutSize))
    // One too short to say how many isn't looked at.
    if layoutSize >= 12, let layout {
        let header = UnsafeRawPointer(layout)
        let tag = header.load(as: UInt32.self)
        let channels = switch tag {
        case kAudioChannelLayoutTag_UseChannelDescriptions: Int(header.load(fromByteOffset: 8, as: UInt32.self))
        case kAudioChannelLayoutTag_UseChannelBitmap: header.load(fromByteOffset: 4, as: UInt32.self).nonzeroBitCount
        default: Int(tag & 0xFFFF)
        }
        if channels != Int(description.mChannelsPerFrame) { layoutBytes = [] }
    }
    formatDescriptionOut.pointee = CMFormatDescription(
        mediaType: kCMMediaType_Audio,
        mediaSubType: description.mFormatID,
        extensions: extensions,
        streamDescription: description,
        magicCookie: Array(UnsafeRawBufferPointer(start: magicCookie, count: magicCookieSize)),
        channelLayout: layoutBytes
    )
    return noErr
}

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

/// An audio description's channel layout and its size, which stays put
/// while the description does; nil and 0 if it has none.
public func CMAudioFormatDescriptionGetChannelLayout(_ desc: CMAudioFormatDescription, sizeOut: UnsafeMutablePointer<Int>?) -> UnsafePointer<AudioChannelLayout>? {
    sizeOut?.pointee = desc.channelLayoutBytes?.count ?? 0
    return desc.channelLayoutBytes?.baseAddress.map { UnsafePointer($0.assumingMemoryBound(to: AudioChannelLayout.self)) }
}

/// The formats audio can be decoded as, the richest first, and the size of
/// their list.
public func CMAudioFormatDescriptionGetFormatList(_ desc: CMAudioFormatDescription, sizeOut: UnsafeMutablePointer<Int>?) -> UnsafePointer<AudioFormatListItem>? {
    sizeOut?.pointee = (desc.formatList?.count ?? 0) * MemoryLayout<AudioFormatListItem>.stride
    return desc.formatList?.baseAddress.map { UnsafePointer($0) }
}

/// The richest format that there's a decoder for; nil if there's none.
public func CMAudioFormatDescriptionGetRichestDecodableFormat(_ desc: CMAudioFormatDescription) -> UnsafePointer<AudioFormatListItem>? {
    guard let list = desc.formatList, let start = list.baseAddress else { return nil }
    return list.firstIndex { decodableFormats.contains($0.mASBD.mFormatID) }.map { UnsafePointer(start + $0) }
}

/// The plainest format, which most can decode.
public func CMAudioFormatDescriptionGetMostCompatibleFormat(_ desc: CMAudioFormatDescription) -> UnsafePointer<AudioFormatListItem>? {
    guard let list = desc.formatList, let start = list.baseAddress, !list.isEmpty else { return nil }
    return UnsafePointer(start + list.count - 1)
}

/// Whether the parts of two audio descriptions that a mask has are equal;
/// and which are.
public func CMAudioFormatDescriptionEqual(
    _ formatDescription: CMAudioFormatDescription, otherFormatDescription: CMAudioFormatDescription,
    equalityMask: CMAudioFormatDescriptionMask, equalityMaskOut: UnsafeMutablePointer<CMAudioFormatDescriptionMask>?
) -> Bool {
    let (isEqual, equal) = formatDescription.equalTo(otherFormatDescription, equalityMask: .init(rawValue: equalityMask))
    equalityMaskOut?.pointee = equal.rawValue
    return isEqual
}

/// The linear PCM that a description of each of an array can be mixed to:
/// the highest rate of them and the most channels.
public func CMAudioFormatDescriptionCreateSummary(
    allocator: CFAllocator?, formatDescriptionArray: CFArray, flags: UInt32,
    formatDescriptionOut: UnsafeMutablePointer<CMAudioFormatDescription?>
) -> OSStatus {
    status { formatDescriptionOut.pointee = try .summary(formatDescriptionArray.compactMap { $0 as? CMFormatDescription }) }
}

// MARK: - Swift

extension CMFormatDescription {

    /// A description of audio, which must have a sample rate. A layout of
    /// another number of channels isn't kept.
    public convenience init(
        audioStreamBasicDescription: AudioStreamBasicDescription, layoutSize: Int, layout: UnsafePointer<AudioChannelLayout>?, magicCookie: Data?,
        extensions: Extensions? = nil
    ) throws {
        var made: CMFormatDescription?
        let cookie = magicCookie.map { Array($0) } ?? []
        try withUnsafePointer(to: audioStreamBasicDescription) { description in
            try cookie.withUnsafeBytes { cookie in
                try check(
                    CMAudioFormatDescriptionCreate(
                        allocator: nil, asbd: description, layoutSize: layout == nil ? 0 : layoutSize, layout: layout, magicCookieSize: cookie.count,
                        magicCookie: cookie.baseAddress, extensions: extensions?.dictionary, formatDescriptionOut: &made))
            }
        }
        self.init(copying: made!)
    }

    public convenience init(
        audioStreamBasicDescription: AudioStreamBasicDescription, layout: ManagedAudioChannelLayout? = nil, magicCookie: Data? = nil,
        extensions: Extensions? = nil
    ) throws {
        guard let layout else {
            try self.init(
                audioStreamBasicDescription: audioStreamBasicDescription, layoutSize: 0, layout: nil, magicCookie: magicCookie,
                extensions: extensions)
            return
        }
        let made = try layout.withUnsafePointer { pointer in
            try CMFormatDescription(
                audioStreamBasicDescription: audioStreamBasicDescription, layoutSize: layout.sizeInBytes, layout: pointer, magicCookie: magicCookie,
                extensions: extensions)
        }
        self.init(copying: made)
    }

    /// The linear PCM that each can be mixed to: the highest rate of them
    /// and the most channels.
    public convenience init(audioFormatDescriptionArray: [CMAudioFormatDescription]) throws {
        self.init(copying: try Self.summary(audioFormatDescriptionArray))
    }

    fileprivate static func summary(_ descriptions: [CMFormatDescription]) throws -> CMFormatDescription {
        let audio = descriptions.compactMap { description in
            description.streamDescription.map { ($0.pointee, layoutTag(description.layoutArray, channels: $0.pointee.mChannelsPerFrame)) }
        }
        guard let rate = audio.map(\.0.mSampleRate).max() else { throw Error.invalidParameter }
        // Those whose channels are known are gone by, if there are any.
        let known = audio.filter { $0.1 != nil }
        let widest = (known.isEmpty ? audio : known).reduce(audio[0]) { widest, next in
            (widest.1 == nil) == known.isEmpty && widest.0.mChannelsPerFrame >= next.0.mChannelsPerFrame ? widest : next
        }
        let channels = widest.0.mChannelsPerFrame
        let description = AudioStreamBasicDescription(
            mSampleRate: rate, mFormatID: kAudioFormatLinearPCM, mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked,
            mBytesPerPacket: 4 * channels, mFramesPerPacket: 1, mBytesPerFrame: 4 * channels, mChannelsPerFrame: channels, mBitsPerChannel: 32,
            mReserved: 0)
        guard let tag = widest.1 else { return try CMFormatDescription(audioStreamBasicDescription: description) }
        var layout = AudioChannelLayout()
        layout.mChannelLayoutTag = tag
        return try CMFormatDescription(
            audioStreamBasicDescription: description, layoutSize: MemoryLayout<AudioChannelLayout>.size, layout: &layout, magicCookie: nil)
    }

    private var layoutArray: [UInt8] { channelLayoutBytes.map { Array($0) } ?? [] }

    /// Whether two have the same channel layout. Mono's and stereo's are
    /// the same as none.
    func hasSameLayout(as other: CMFormatDescription) -> Bool {
        if layoutArray == other.layoutArray { return true }
        guard let description = streamDescription?.pointee, let otherDescription = other.streamDescription?.pointee,
            let tag = layoutTag(layoutArray, channels: description.mChannelsPerFrame)
        else { return false }
        return tag == layoutTag(other.layoutArray, channels: otherDescription.mChannelsPerFrame)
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

    public var audioChannelLayout: ManagedAudioChannelLayout? {
        guard let bytes = channelLayoutBytes else { return nil }
        // Its descriptions begin after three numbers, and there's room for
        // one at least.
        let size = max(bytes.count, MemoryLayout<AudioChannelLayout>.size)
        let copy = UnsafeMutableRawBufferPointer.allocate(byteCount: size, alignment: 16)
        copy.initializeMemory(as: UInt8.self, repeating: 0)
        copy.copyMemory(from: UnsafeRawBufferPointer(bytes))
        let layout = copy.baseAddress!.assumingMemoryBound(to: AudioChannelLayout.self)
        return ManagedAudioChannelLayout(audioChannelLayoutPointer: .init(UnsafePointer(layout))) { UnsafeRawPointer($0.unsafePointer).deallocate() }
    }

    /// The formats it can be decoded as, the richest first.
    public var audioFormatList: [AudioFormatListItem] {
        formatList.map { Array($0) } ?? []
    }

    /// The richest format that there's a decoder for.
    public var richestDecodableFormat: AudioFormatListItem? {
        CMAudioFormatDescriptionGetRichestDecodableFormat(self)?.pointee
    }

    /// The plainest format, which most can decode.
    public var mostCompatibleFormat: AudioFormatListItem? {
        CMAudioFormatDescriptionGetMostCompatibleFormat(self)?.pointee
    }

    /// Parts of an audio description, to compare.
    public struct EqualityMask: OptionSet, Sendable {

        public let rawValue: CMAudioFormatDescriptionMask

        public init(rawValue: CMAudioFormatDescriptionMask) {
            self.rawValue = rawValue
        }

        public static let streamBasicDescription = EqualityMask(rawValue: kCMAudioFormatDescriptionMask_StreamBasicDescription)

        public static let magicCookie = EqualityMask(rawValue: kCMAudioFormatDescriptionMask_MagicCookie)

        public static let channelLayout = EqualityMask(rawValue: kCMAudioFormatDescriptionMask_ChannelLayout)

        public static let extensions = EqualityMask(rawValue: kCMAudioFormatDescriptionMask_Extensions)

        public static let all = EqualityMask(rawValue: kCMAudioFormatDescriptionMask_All)
    }

    /// Whether the parts asked for are equal, and which are.
    public func equalTo(
        _ otherFormatDescription: CMAudioFormatDescription, equalityMask: EqualityMask = .all
    ) -> (Bool, equalityMask: EqualityMask) {
        guard let description = streamDescription?.pointee, let otherDescription = otherFormatDescription.streamDescription?.pointee else {
            return (false, [])
        }
        var equal: EqualityMask = []
        if description == otherDescription { equal.insert(.streamBasicDescription) }
        if magicCookie == otherFormatDescription.magicCookie { equal.insert(.magicCookie) }
        if hasSameLayout(as: otherFormatDescription) { equal.insert(.channelLayout) }
        if extensions == otherFormatDescription.extensions { equal.insert(.extensions) }
        equal.formIntersection(equalityMask)
        return (equal == equalityMask, equal)
    }
}
