// Sound descriptions: what QuickTime and ISO files say of audio.

import Foundation

/// What AudioToolbox's functions, which Apple's writes sound descriptions
/// with, give for a format they can't write, or can't tell the channels of.
private let unsupportedDataFormat: OSStatus = 0x666D_743F  // 'fmt?'

private let unsupportedData: OSStatus = 0x2164_6174  // '!dat'

private let unsupportedLayout: OSStatus = 0x2166_6D74  // '!fmt'

/// AAC's, which files have one code for: their cookies say which it is.
private let aacFormats: Set<AudioFormatID> = [
    kAudioFormatMPEG4AAC, kAudioFormatMPEG4AAC_HE, kAudioFormatMPEG4AAC_HE_V2, kAudioFormatMPEG4AAC_LD, kAudioFormatMPEG4AAC_ELD,
    kAudioFormatMPEG4AAC_ELD_SBR, kAudioFormatMPEG4AAC_ELD_V2, kAudioFormatMPEG4AAC_Spatial, kAudioFormatMPEGD_USAC,
]

private let mp4aCode = fourCharCode("mp4a")

/// ISO's code for Opus; QuickTime's is Core Audio's.
private let isoOpusCode = fourCharCode("Opus")

private let isoFLACCode = fourCharCode("fLaC")

private let samrCode = fourCharCode("samr")

// MARK: - Channels

/// Where channels are, by the numbers MPEG has for speakers.
private let speakers: [AudioChannelLabel] = [
    kAudioChannelLabel_Left, kAudioChannelLabel_Right, kAudioChannelLabel_Center, kAudioChannelLabel_LFEScreen, kAudioChannelLabel_LeftSurround,
    kAudioChannelLabel_RightSurround, kAudioChannelLabel_LeftCenter, kAudioChannelLabel_RightCenter, kAudioChannelLabel_RearSurroundLeft,
    kAudioChannelLabel_RearSurroundRight, kAudioChannelLabel_CenterSurround, kAudioChannelLabel_LeftSurroundDirect,
    kAudioChannelLabel_RightSurroundDirect, kAudioChannelLabel_LeftSideSurround, kAudioChannelLabel_RightSideSurround,
    kAudioChannelLabel_LeftWide, kAudioChannelLabel_RightWide, kAudioChannelLabel_VerticalHeightLeft, kAudioChannelLabel_VerticalHeightRight,
    kAudioChannelLabel_VerticalHeightCenter, kAudioChannelLabel_LeftTopRear, kAudioChannelLabel_RightTopRear, kAudioChannelLabel_CenterTopRear,
    kAudioChannelLabel_LeftTopMiddle, kAudioChannelLabel_RightTopMiddle, kAudioChannelLabel_CenterTopMiddle, kAudioChannelLabel_LFE2,
]

/// The number of a speaker that isn't one of those, whose direction
/// follows it.
private let explicitSpeaker = 126

/// The layouts MPEG has numbers for.
private let numberedLayouts: [(Int, AudioChannelLayoutTag)] = [
    (1, kAudioChannelLayoutTag_Mono), (2, kAudioChannelLayoutTag_Stereo), (3, kAudioChannelLayoutTag_AAC_3_0),
    (4, kAudioChannelLayoutTag_AAC_4_0), (5, kAudioChannelLayoutTag_AAC_5_0), (6, kAudioChannelLayoutTag_AAC_5_1),
    (7, kAudioChannelLayoutTag_AAC_7_1), (9, kAudioChannelLayoutTag_ITU_2_1), (10, kAudioChannelLayoutTag_ITU_2_2),
    (11, kAudioChannelLayoutTag_AAC_6_1), (12, kAudioChannelLayoutTag_AAC_7_1_B), (14, kAudioChannelLayoutTag_AAC_7_1_C),
    (13, kAudioChannelLayoutTag_CICP_13), (15, kAudioChannelLayoutTag_CICP_15), (16, kAudioChannelLayoutTag_CICP_16),
    (17, kAudioChannelLayoutTag_CICP_17), (18, kAudioChannelLayoutTag_CICP_18), (19, kAudioChannelLayoutTag_CICP_19),
    (20, kAudioChannelLayoutTag_CICP_20),
]

/// The speakers of other layouts, in their tags' order.
private let speakersOfLayouts: [(AudioChannelLayoutTag, [Int])] = [
    (kAudioChannelLayoutTag_Stereo, [0, 1]), (kAudioChannelLayoutTag_Quadraphonic, [0, 1, 4, 5]),
    (kAudioChannelLayoutTag_Pentagonal, [0, 1, 4, 5, 2]), (kAudioChannelLayoutTag_Hexagonal, [0, 1, 4, 5, 2, 10]),
    (kAudioChannelLayoutTag_Octagonal, [0, 1, 4, 5, 2, 10, 15, 16]), (kAudioChannelLayoutTag_MPEG_3_0_A, [0, 1, 2]),
    (kAudioChannelLayoutTag_MPEG_4_0_A, [0, 1, 2, 10]), (kAudioChannelLayoutTag_MPEG_5_0_A, [0, 1, 2, 4, 5]),
    (kAudioChannelLayoutTag_MPEG_5_0_B, [0, 1, 4, 5, 2]), (kAudioChannelLayoutTag_MPEG_5_0_C, [0, 2, 1, 4, 5]),
    (kAudioChannelLayoutTag_MPEG_5_1_A, [0, 1, 2, 3, 4, 5]), (kAudioChannelLayoutTag_MPEG_5_1_B, [0, 1, 4, 5, 2, 3]),
    (kAudioChannelLayoutTag_MPEG_5_1_C, [0, 2, 1, 4, 5, 3]), (kAudioChannelLayoutTag_MPEG_6_1_A, [0, 1, 2, 3, 4, 5, 10]),
    (kAudioChannelLayoutTag_MPEG_7_1_A, [0, 1, 2, 3, 4, 5, 6, 7]), (kAudioChannelLayoutTag_MPEG_7_1_C, [0, 1, 2, 3, 4, 5, 8, 9]),
    (kAudioChannelLayoutTag_Emagic_Default_7_1, [0, 1, 4, 5, 2, 3, 6, 7]), (kAudioChannelLayoutTag_DVD_4, [0, 1, 3]),
    (kAudioChannelLayoutTag_DVD_5, [0, 1, 3, 10]), (kAudioChannelLayoutTag_DVD_6, [0, 1, 3, 4, 5]), (kAudioChannelLayoutTag_DVD_10, [0, 1, 2, 3]),
    (kAudioChannelLayoutTag_DVD_11, [0, 1, 2, 3, 10]), (kAudioChannelLayoutTag_DVD_18, [0, 1, 4, 5, 3]),
    (kAudioChannelLayoutTag_AudioUnit_6_0, [0, 1, 4, 5, 2, 10]), (kAudioChannelLayoutTag_AudioUnit_7_0, [0, 1, 4, 5, 2, 8, 9]),
    (kAudioChannelLayoutTag_AAC_6_0, [2, 0, 1, 4, 5, 10]), (kAudioChannelLayoutTag_AAC_7_0, [2, 0, 1, 4, 5, 8, 9]),
    (kAudioChannelLayoutTag_AAC_Octagonal, [2, 0, 1, 4, 5, 8, 9, 10]), (kAudioChannelLayoutTag_AudioUnit_7_0_Front, [0, 1, 4, 5, 2, 6, 7]),
    (kAudioChannelLayoutTag_WAVE_4_0_B, [0, 1, 8, 9]), (kAudioChannelLayoutTag_WAVE_5_0_B, [0, 1, 2, 8, 9]),
    (kAudioChannelLayoutTag_WAVE_5_1_B, [0, 1, 2, 3, 8, 9]), (kAudioChannelLayoutTag_WAVE_6_1, [0, 1, 2, 3, 10, 4, 5]),
    (kAudioChannelLayoutTag_WAVE_7_1, [0, 1, 2, 3, 8, 9, 4, 5]), (kAudioChannelLayoutTag_Atmos_5_1_2, [0, 1, 2, 3, 4, 5, 23, 24]),
]

/// A layout as memory has it: its tag, bitmap and descriptions.
private func layout(tag: AudioChannelLayoutTag, bitmap: UInt32 = 0, labels: [AudioChannelLabel] = []) -> [UInt8] {
    let words: [UInt32] = [tag, bitmap, UInt32(labels.count)] + labels.flatMap { [$0, 0, 0, 0, 0] }
    return words.withUnsafeBytes { Array($0) }
}

/// The numbers of a layout, as memory has them.
private func words(_ layout: [UInt8]) -> [UInt32] {
    layout.withUnsafeBytes { bytes in (0..<bytes.count / 4).map { bytes.loadUnaligned(fromByteOffset: $0 * 4, as: UInt32.self) } }
}

/// What a `chnl` atom says of a layout.
private func channelAtom(_ layout: [UInt8], channels: Int) throws -> [UInt8] {
    // Its version, that it's of channels, in this order, and how many.
    let start: [UInt8] = [1, 0, 0, 0, 0x11, UInt8(truncatingIfNeeded: channels)]
    let words = words(layout)
    var positions: [Int] = []
    switch words.first {
    case nil where channels == 2: return start + [2, 0]
    case nil: throw bridgeError(kCMFormatDescriptionError_InvalidParameter)
    case kAudioChannelLayoutTag_UseChannelBitmap?:
        // Its bits are in the order of the labels.
        positions = (0..<18).filter { words[1] >> $0 & 1 == 1 }.compactMap { bit in speakers.firstIndex(of: AudioChannelLabel(bit + 1)) }
    case kAudioChannelLayoutTag_UseChannelDescriptions?:
        positions = (0..<Int(words[2])).compactMap { index in
            3 + index * 5 < words.count ? speakers.firstIndex(of: words[3 + index * 5]) ?? explicitSpeaker : nil
        }
    case let tag?:
        if let number = numberedLayouts.first(where: { $0.1 == tag })?.0 { return start + [UInt8(number), 0] }
        if let known = speakersOfLayouts.first(where: { $0.0 == tag })?.1 {
            positions = known
        } else if tag & 0xFFFF_0000 == kAudioChannelLayoutTag_DiscreteInOrder {
            positions = [Int](repeating: explicitSpeaker, count: channels)
        } else {
            throw bridgeError(tag & 0xFFFF_0000 == kAudioChannelLayoutTag_Unknown ? unsupportedLayout : unsupportedDataFormat)
        }
    }
    guard positions.count == channels else { throw bridgeError(unsupportedDataFormat) }
    return start + [0, UInt8(truncatingIfNeeded: channels)]
        + positions.flatMap { $0 == explicitSpeaker ? [UInt8(explicitSpeaker), 0, 0, 0] : [UInt8($0)] }
}

/// The layout a `chnl` atom says; none if it's of the first version, which
/// Apple's doesn't read. Nil if it's wrong.
private func channelLayout(atom body: [UInt8], channels: Int) -> [UInt8]? {
    guard body.first == 1 else { return [] }
    // Only channels, and not objects.
    guard body.count >= 8, body[4] >> 4 == 1 else { return nil }
    if body[6] != 0 {
        guard let tag = numberedLayouts.first(where: { $0.0 == Int(body[6]) })?.1, Int(tag & 0xFFFF) == channels else { return nil }
        return layout(tag: tag)
    }
    var rest = body.dropFirst(8)
    var positions: [Int] = []
    for _ in 0..<body[7] {
        guard let position = rest.popFirst() else { return [] }
        if position == explicitSpeaker { rest = rest.dropFirst(3) }
        positions.append(Int(position))
    }
    guard positions.count == channels else { return [] }
    if let tag = speakersOfLayouts.first(where: { $0.1 == positions })?.0 { return layout(tag: tag) }
    return layout(
        tag: kAudioChannelLayoutTag_UseChannelDescriptions,
        labels: positions.map { speakers.indices.contains($0) ? speakers[$0] : kAudioChannelLabel_Unknown })
}

/// A layout's numbers in the other order, as a `chan` atom has them after
/// its version, or of one, as memory has them.
private func swappedLayout(_ bytes: some Collection<UInt8>) -> [UInt8] {
    words(Array(bytes)).map(\.byteSwapped).withUnsafeBytes { Array($0) }
}

// MARK: - Linear PCM

/// The codes QuickTime has for linear PCM that is packed, with channels one
/// after another: big-endian's, and that of 16 bits the other way. Other
/// little-endian PCM says so in an atom.
private func linearPCMCode(_ description: AudioStreamBasicDescription) -> (code: String, needsOrder: Bool)? {
    let flags = description.mFormatFlags
    let isBig = flags & kAudioFormatFlagIsBigEndian != 0
    guard flags & kAudioFormatFlagIsPacked != 0, flags & kAudioFormatFlagIsNonInterleaved == 0,
        description.mBytesPerFrame == description.mBitsPerChannel / 8 * description.mChannelsPerFrame
    else { return nil }
    if flags & kAudioFormatFlagIsFloat != 0 {
        switch description.mBitsPerChannel {
        case 32: return ("fl32", !isBig)
        case 64: return ("fl64", !isBig)
        default: return nil
        }
    }
    let isSigned = flags & kAudioFormatFlagIsSignedInteger != 0
    switch description.mBitsPerChannel {
    case 8: return (isSigned ? isBig ? "twos" : "sowt" : "raw ", false)
    case 16 where isSigned: return (isBig ? "twos" : "sowt", false)
    case 24 where isSigned: return ("in24", !isBig)
    case 32 where isSigned: return ("in32", !isBig)
    default: return nil
    }
}

private func linearPCM(_ rate: Double, _ channels: Int, _ bits: Int, _ flags: AudioFormatFlags) -> AudioStreamBasicDescription {
    let size = UInt32(bits / 8 * channels)
    return AudioStreamBasicDescription(
        mSampleRate: rate, mFormatID: kAudioFormatLinearPCM, mFormatFlags: flags | kAudioFormatFlagIsPacked, mBytesPerPacket: size,
        mFramesPerPacket: 1, mBytesPerFrame: size, mChannelsPerFrame: UInt32(channels), mBitsPerChannel: UInt32(bits), mReserved: 0)
}

// MARK: - Opus

/// A `dOps` atom's bytes from Opus's header, which has its numbers the
/// other way and starts with its name.
private func opusAtom(header: [UInt8]) -> [UInt8]? {
    guard header.count >= 19, header.starts(with: Array("OpusHead".utf8)) else { return nil }
    return [0, header[9], header[11], header[10], header[15], header[14], header[13], header[12], header[17], header[16]] + header[18...]
}

private func opusHeader(atom body: [UInt8]) -> [UInt8]? {
    guard body.count >= 11 else { return nil }
    return Array("OpusHead".utf8) + [1, body[1], body[3], body[2], body[7], body[6], body[5], body[4], body[9], body[8]] + body[10...]
}

// MARK: - FLAC

/// What the stream information in FLAC's box says.
private func flacDescription(box: [UInt8]) -> AudioStreamBasicDescription? {
    // The box's size, code and version, and the block's kind and size.
    guard box.count >= 50 else { return nil }
    let bytes = SampleDescriptionBytes(bytes: Array(box[16...]))
    let packed = bytes.number(10, 4)
    let (rate, channels, bits) = (packed >> 12, (packed >> 9 & 7) + 1, (packed >> 4 & 31) + 1)
    let flags: AudioFormatFlags = [16: 1, 20: 2, 24: 3, 32: 4][bits] ?? 0
    return AudioStreamBasicDescription(
        mSampleRate: Double(rate), mFormatID: kAudioFormatFLAC, mFormatFlags: flags, mBytesPerPacket: 0,
        mFramesPerPacket: UInt32(bytes.number(2, 2)), mBytesPerFrame: 0, mChannelsPerFrame: UInt32(channels), mBitsPerChannel: 0, mReserved: 0)
}

/// The order FLAC has channels in.
private func flacLayoutTag(channels: UInt32) -> AudioChannelLayoutTag {
    switch channels {
    case 1: kAudioChannelLayoutTag_Mono
    case 2: kAudioChannelLayoutTag_Stereo
    case 3: kAudioChannelLayoutTag_MPEG_3_0_A
    case 4: kAudioChannelLayoutTag_WAVE_4_0_B
    case 5: kAudioChannelLayoutTag_MPEG_5_0_A
    case 6: kAudioChannelLayoutTag_MPEG_5_1_A
    case 7: kAudioChannelLayoutTag_WAVE_6_1
    default: kAudioChannelLayoutTag_WAVE_7_1
    }
}

// MARK: - Writing

extension CMFormatDescription {

    /// The description it was read from, where it's written to the same
    /// kind of file.
    private func verbatimSoundDescription(_ flavor: CMSoundDescriptionFlavor) -> [UInt8]? {
        let key: CFString
        switch flavor {
        case .quickTimeMovie: key = kCMFormatDescriptionExtension_VerbatimSampleDescription
        case .isoFamily: key = kCMFormatDescriptionExtension_VerbatimISOSampleEntry
        default: return nil
        }
        return (extensions[key] as? NSData).map { Array($0 as Data) }
    }

    fileprivate func soundDescription(_ flavor: CMSoundDescriptionFlavor) throws -> [UInt8] {
        guard mediaTypeCode == kCMMediaType_Audio, let stream = streamDescription?.pointee else {
            throw bridgeError(kCMFormatDescriptionBridgeError_InvalidParameter)
        }
        if let verbatim = verbatimSoundDescription(flavor) { return verbatim }
        // The plainest, as files say AAC's that every decoder plays.
        var described = formatList?.last?.mASBD ?? stream
        let cookie = magicCookieBytes.map { Array($0) } ?? []
        // FLAC is what its own header says, where it has one.
        if described.mFormatID == kAudioFormatFLAC {
            if let said = box(cookie, "dfLa").flatMap(flacDescription) {
                if said.mSampleRate > 0 { described = said }
            } else {
                described.mFramesPerPacket = 0
            }
        }
        let layout = channelLayoutBytes.map { Array($0) } ?? []
        return switch flavor {
        case .isoFamily, .mobile3GPFamily: try isoSoundDescription(described, cookie, layout)
        default: try quickTimeSoundDescription(described, cookie, layout, isSecondVersion: flavor == .quickTimeMovieV2)
        }
    }

    /// The box a cookie starts with, if it's one with a code.
    private func box(_ cookie: [UInt8], _ code: String) -> [UInt8]? {
        let bytes = SampleDescriptionBytes(bytes: cookie)
        guard cookie.count > 8, bytes.code == fourCharCode(code), (8...cookie.count).contains(bytes.size) else { return nil }
        return Array(cookie.prefix(bytes.size))
    }

    private func quickTimeSoundDescription(
        _ description: AudioStreamBasicDescription, _ cookie: [UInt8], _ layout: [UInt8], isSecondVersion: Bool
    ) throws -> [UInt8] {
        let format = description.mFormatID
        let isPCM = format == kAudioFormatLinearPCM
        let isAAC = aacFormats.contains(format)
        let channels = Int(description.mChannelsPerFrame)
        let pcm = isPCM ? linearPCMCode(description) : nil
        // The first version has room for two channels and a lower rate.
        let isSecondVersion = isSecondVersion || channels > 2 || description.mSampleRate >= 65536 || isPCM && pcm == nil
        var code = isAAC ? mp4aCode : format
        let frames = Int(description.mFramesPerPacket)
        switch format {
        case kAudioFormatAMR, kAudioFormatAMR_WB:
            guard cookie.isEmpty else { throw bridgeError(kCMFormatDescriptionBridgeError_IncompatibleFormatDescription) }
        case kAudioFormatEnhancedAC3:
            guard box(cookie, "dec3") != nil else { throw bridgeError(kCMFormatDescriptionBridgeError_UnsupportedSampleDescriptionFlavor) }
        case kAudioFormatFLAC:
            guard cookie.isEmpty || box(cookie, "dfLa") != nil else { throw bridgeError(unsupportedDataFormat) }
        case kAudioFormatLinearPCM where !isSecondVersion: code = fourCharCode(pcm!.code)
        default: break
        }
        var writer = SampleDescriptionWriter(code: code)
        writer.number(isSecondVersion ? 2 : 1, 2)
        writer.number(0, 2)
        writer.number(0, 4)
        let bits = Int(description.mBitsPerChannel)
        let packetBytes = Int(description.mBytesPerPacket)
        if isSecondVersion {
            // What older readers make of it, then what it is.
            writer.number(3, 2)
            writer.number(16, 2)
            writer.number(0xFFFE, 2)
            writer.number(0, 2)
            writer.number(0x10000, 4)
            writer.number(72, 4)
            writer.number(Int(bitPattern: UInt(description.mSampleRate.bitPattern)), 8)
            writer.number(channels, 4)
            writer.number(0x7F00_0000, 4)
            writer.number(bits, 4)
            writer.number(Int(description.mFormatFlags), 4)
            writer.number(packetBytes, 4)
            writer.number(frames, 4)
        } else {
            let isConstant = packetBytes > 0
            writer.number(channels, 2)
            writer.number(bits == 8 ? 8 : 16, 2)
            writer.number(isConstant ? 0xFFFF : 0xFFFE, 2)
            writer.number(0, 2)
            writer.number(Int(description.mSampleRate * 65536), 4)
            writer.number(frames, 4)
            let frameBytes = isConstant ? packetBytes : 2
            writer.number(frameBytes / max(channels, 1), 4)
            writer.number(frameBytes, 4)
            writer.number(bits == 8 ? 1 : 2, 4)
        }
        writer.atoms(extensions)
        if let pcm, pcm.needsOrder, !isSecondVersion {
            writer.atom("wave") { wave in
                wave.atom("frma", Array(pcm.code.utf8))
                wave.atom("enda", [0, 1])
                wave.atom(0, [])
            }
        } else if !cookie.isEmpty, !isPCM {
            writer.atom("wave") { wave in
                if isAAC {
                    wave.atom("frma", bigEndianBytes(mp4aCode))
                    wave.atom("mp4a", [0, 0, 0, 0])
                    wave.atom("esds", [0, 0, 0, 0] + cookie)
                    wave.atom(0, [])
                } else if format == kAudioFormatAppleLossless, let config = appleLosslessConfig(inCookie: cookie) {
                    wave.atom("frma", bigEndianBytes(kAudioFormatAppleLossless))
                    wave.atom("alac", [0, 0, 0, 0] + config)
                    wave.atom(0, [])
                } else if let box = box(cookie, "dfLa") ?? box(cookie, "dac3") ?? box(cookie, "dec3") {
                    wave.bytes += box
                } else if format != kAudioFormatAC3 {
                    wave.bytes += cookie
                }
            }
        }
        // Mono and stereo go without saying.
        if !layout.isEmpty, ![kAudioChannelLayoutTag_Mono, kAudioChannelLayoutTag_Stereo].contains(words(layout).first) {
            writer.atom("chan", [0, 0, 0, 0] + swappedLayout(layout))
        }
        return writer.finished
    }

    private func isoSoundDescription(_ description: AudioStreamBasicDescription, _ cookie: [UInt8], _ layout: [UInt8]) throws -> [UInt8] {
        let format = description.mFormatID
        let isPCM = format == kAudioFormatLinearPCM
        let isFloat = isPCM && description.mFormatFlags & kAudioFormatFlagIsFloat != 0
        let channels = Int(description.mChannelsPerFrame)
        let bits = Int(description.mBitsPerChannel)
        let code: FourCharCode
        switch format {
        case kAudioFormatLinearPCM:
            guard (isFloat ? [32, 64] : [16, 24, 32]).contains(bits) else { throw bridgeError(unsupportedDataFormat) }
            code = fourCharCode(isFloat ? "fpcm" : "ipcm")
        case _ where aacFormats.contains(format): code = mp4aCode
        case kAudioFormatAppleLossless, kAudioFormatAC3: code = format
        case kAudioFormatEnhancedAC3:
            guard box(cookie, "dec3") != nil else { throw bridgeError(kCMFormatDescriptionBridgeError_UnsupportedSampleDescriptionFlavor) }
            code = format
        case kAudioFormatOpus, isoOpusCode: code = isoOpusCode
        case kAudioFormatFLAC: code = isoFLACCode
        case kAudioFormatAMR, kAudioFormatAMR_WB: throw bridgeError(kCMFormatDescriptionBridgeError_UnsupportedSampleDescriptionFlavor)
        default: throw bridgeError(kCMFormatDescriptionBridgeError_IncompatibleFormatDescription)
        }
        // A rate it hasn't room for is in an atom, for PCM.
        let isHighRate = description.mSampleRate >= 65536
        var writer = SampleDescriptionWriter(code: code)
        writer.number(isHighRate && isPCM ? 1 : 0, 2)
        writer.number(0, 6)
        // Compressed audio always says two channels of 16 bits.
        writer.number(isPCM ? channels : 2, 2)
        writer.number(16, 2)
        writer.number(0, 4)
        writer.number(isHighRate ? 0x10000 : Int(description.mSampleRate * 65536), 4)
        switch code {
        case mp4aCode where !cookie.isEmpty: writer.atom("esds", [0, 0, 0, 0] + cookie)
        case kAudioFormatAppleLossless: if let config = appleLosslessConfig(inCookie: cookie) { writer.atom("alac", [0, 0, 0, 0] + config) }
        case kAudioFormatEnhancedAC3: writer.bytes += cookie
        case kAudioFormatAC3 where !cookie.isEmpty:
            guard let box = box(cookie, "dac3") else { throw bridgeError(-12704) }
            writer.bytes += box
        case isoOpusCode where !cookie.isEmpty:
            guard let atom = opusAtom(header: cookie) else { throw bridgeError(unsupportedDataFormat) }
            writer.atom("dOps", atom)
        case isoFLACCode where !cookie.isEmpty:
            guard let box = box(cookie, "dfLa") else { throw bridgeError(unsupportedDataFormat) }
            writer.bytes += box
        default: break
        }
        if isPCM {
            writer.atom("pcmC", [0, 0, 0, 0, description.mFormatFlags & kAudioFormatFlagIsBigEndian == 0 ? 1 : 0, UInt8(bits)])
            if isHighRate { writer.atom("srat", [0, 0, 0, 0] + bigEndianBytes(UInt32(description.mSampleRate))) }
            if channels > 1 { writer.atom("chnl", try channelAtom(layout, channels: channels)) }
        }
        writer.atoms(extensions)
        return writer.finished
    }
}

// MARK: - Reading

/// What a sound description says before its atoms.
private struct SoundDescriptionHeader {

    var rate: Double

    var channels: Int

    var bits: Int

    var flags: AudioFormatFlags = 0

    var framesPerPacket = 0

    var bytesPerPacket = 0

    /// Where its atoms are.
    var end: Int

    init?(_ bytes: SampleDescriptionBytes, isISO: Bool) {
        rate = Double(bytes.number(32, 4)) / 65536
        channels = bytes.number(24, 2)
        bits = bytes.number(26, 2)
        end = 36
        switch bytes.number(16, 2) {
        // ISO's first version has nothing more, and no compression.
        case 1 where !isISO || bytes.number(28, 2) != 0:
            guard bytes.size >= 52 else { return nil }
            framesPerPacket = bytes.number(36, 4)
            if bytes.number(28, 2) == 0xFFFF { bytesPerPacket = bytes.number(44, 4) }
            end = 52
        case 2 where !isISO:
            guard bytes.size >= 72 else { return nil }
            rate = Double(bitPattern: UInt64(bytes.number(40, 4)) << 32 | UInt64(bytes.number(44, 4)))
            channels = bytes.number(48, 4)
            bits = bytes.number(56, 4)
            flags = AudioFormatFlags(bytes.number(60, 4))
            bytesPerPacket = bytes.number(64, 4)
            framesPerPacket = bytes.number(68, 4)
            end = max(bytes.number(36, 4), 72)
        default: break
        }
    }
}

extension CMFormatDescription {

    /// Linear PCM by QuickTime's codes; nil for another's.
    private static func quickTimePCM(
        _ code: String, _ header: SoundDescriptionHeader, isSecondVersion: Bool, isLittle: Bool
    ) -> AudioStreamBasicDescription? {
        let (rate, channels) = (header.rate, header.channels)
        let order = isLittle ? 0 : kAudioFormatFlagIsBigEndian
        let signed = kAudioFormatFlagIsSignedInteger
        switch code {
        case "sowt": return linearPCM(rate, channels, header.bits, signed)
        case "twos": return linearPCM(rate, channels, header.bits, signed | kAudioFormatFlagIsBigEndian)
        case "raw ", "NONE":
            return linearPCM(rate, channels, header.bits, header.bits == 8 ? order : signed | order)
        case "in24": return linearPCM(rate, channels, 24, signed | order)
        case "in32": return linearPCM(rate, channels, 32, signed | order)
        case "fl32": return linearPCM(rate, channels, 32, kAudioFormatFlagIsFloat | order)
        case "fl64": return linearPCM(rate, channels, 64, kAudioFormatFlagIsFloat | order)
        case "lpcm" where isSecondVersion:
            return AudioStreamBasicDescription(
                mSampleRate: rate, mFormatID: kAudioFormatLinearPCM, mFormatFlags: header.flags, mBytesPerPacket: UInt32(header.bytesPerPacket),
                mFramesPerPacket: UInt32(header.framesPerPacket), mBytesPerFrame: UInt32(header.bytesPerPacket),
                mChannelsPerFrame: UInt32(channels), mBitsPerChannel: UInt32(header.bits), mReserved: 0)
        case "lpcm": return linearPCM(rate, channels, header.bits, signed | kAudioFormatFlagIsBigEndian)
        case "ipcm", "fpcm":
            return AudioStreamBasicDescription(
                mSampleRate: rate, mFormatID: kAudioFormatLinearPCM, mFormatFlags: 0, mBytesPerPacket: 0, mFramesPerPacket: 1, mBytesPerFrame: 0,
                mChannelsPerFrame: UInt32(channels), mBitsPerChannel: 0, mReserved: 0)
        default: return nil
        }
    }

    fileprivate static func make(
        soundDescription bytes: SampleDescriptionBytes, _ flavor: CMSoundDescriptionFlavor
    ) throws -> CMFormatDescription {
        let invalid = bridgeError(kCMFormatDescriptionBridgeError_InvalidSerializedSampleDescription)
        guard !bytes.bytes.isEmpty else { throw bridgeError(-12704) }
        guard bytes.bytes.count >= 36 else { throw bridgeError(-12703) }
        guard (36...bytes.bytes.count).contains(bytes.size) else { throw Error.invalidParameter }
        let isISO = flavor == .isoFamily || flavor == .mobile3GPFamily
        guard var header = SoundDescriptionHeader(bytes, isISO: isISO) else { throw invalid }
        var atoms = bytes.atoms(header.end)
        func take(_ code: String) -> [UInt8]? {
            atoms.firstIndex { $0.code == fourCharCode(code) }.map { atoms.remove(at: $0).body }
        }
        let wave = isISO ? nil : take("wave")
        let inner = wave.map { SampleDescriptionBytes.atoms(in: $0) } ?? []
        /// An atom of a codec's, in the one QuickTime has for them or not.
        func codecAtom(_ code: String) -> [UInt8]? {
            inner.first { $0.code == fourCharCode(code) }?.body ?? take(code)
        }
        func wholeBox(_ code: String, _ body: [UInt8]) -> [UInt8] { bigEndianBytes(UInt32(body.count + 8)) + Array(code.utf8) + body }

        var layout: [UInt8] = []
        var cookie: [UInt8] = []
        let code = string(fourCharCode: bytes.code)
        func compressed(_ format: AudioFormatID, frames: Int, flags: AudioFormatFlags = 0) -> AudioStreamBasicDescription {
            AudioStreamBasicDescription(
                mSampleRate: header.rate, mFormatID: format, mFormatFlags: flags, mBytesPerPacket: 0, mFramesPerPacket: UInt32(frames),
                mBytesPerFrame: 0, mChannelsPerFrame: UInt32(header.channels), mBitsPerChannel: 0, mReserved: 0)
        }
        func frames(_ usual: Int) -> Int { header.framesPerPacket == 0 ? usual : header.framesPerPacket }
        var description: AudioStreamBasicDescription
        switch code {
        case "ipcm" where isISO, "fpcm" where isISO:
            guard let config = take("pcmC"), config.count >= 6 else { throw invalid }
            if let rate = take("srat"), rate.count >= 8 { header.rate = Double(SampleDescriptionBytes(bytes: rate).number(4, 4)) }
            description = linearPCM(
                header.rate, header.channels, Int(config[5]),
                (code == "fpcm" ? kAudioFormatFlagIsFloat : kAudioFormatFlagIsSignedInteger)
                    | (config[4] & 1 == 1 ? 0 : kAudioFormatFlagIsBigEndian))
            // It's kept as it is too.
            if let channels = atoms.first(where: { $0.code == fourCharCode("chnl") })?.body {
                guard let said = channelLayout(atom: channels, channels: header.channels) else { throw invalid }
                layout = said
            }
        case "mp4a":
            description = compressed(kAudioFormatMPEG4AAC, frames: frames(1024))
            if let esds = codecAtom("esds") {
                cookie = Array(esds.dropFirst(4))
                guard let format = audioSpecificConfig(inCookie: cookie).flatMap(AACStreamFormat.init(audioSpecificConfig:)) else { throw invalid }
                description = format.description
                layout = CoreMedia.layout(tag: channelLayoutTag(codedChannels: description.mChannelsPerFrame))
            }
        case "alac":
            description = compressed(kAudioFormatAppleLossless, frames: frames(4096))
            if let atom = codecAtom("alac") {
                let config = Array(atom.dropFirst(4))
                guard let described = appleLosslessDescription(cookie: config) else { throw invalid }
                description = described
                cookie = wave ?? wholeBox("frma", Array("alac".utf8)) + wholeBox("alac", atom) + [0, 0, 0, 8, 0, 0, 0, 0]
                layout = CoreMedia.layout(tag: channelLayoutTag(codedChannels: description.mChannelsPerFrame))
            } else if isISO {
                throw invalid
            }
        case "ac-3", "ec-3":
            let isEnhanced = code == "ec-3"
            description = compressed(bytes.code, frames: header.framesPerPacket)
            let name = isEnhanced ? "dec3" : "dac3"
            if let atom = codecAtom(name) {
                cookie = wholeBox(name, atom)
                guard let tag = dolbyLayoutTag(box: cookie) else { throw invalid }
                // The code of its sample rate, which 3 isn't one of, and
                // the stream's version or the code of its bit rate.
                let rate = Int((isEnhanced ? cookie[10] : cookie[8]) >> 6)
                guard rate < 3, isEnhanced || (cookie[9] & 3) << 3 | cookie[10] >> 5 <= 18 else { throw invalid }
                description.mSampleRate = [48000, 44100, 32000][rate]
                description.mFramesPerPacket = 1536
                description.mChannelsPerFrame = tag & 0xFFFF
                let version = cookie[10] >> 1 & 31
                if !isEnhanced || version <= 8 || (11...16).contains(version) { layout = CoreMedia.layout(tag: tag) }
            } else if isEnhanced {
                throw invalid
            }
        case "fLaC", "flac":
            description = compressed(kAudioFormatFLAC, frames: frames(4608))
            if let atom = codecAtom("dfLa") {
                cookie = wholeBox("dfLa", atom)
                guard let described = flacDescription(box: cookie) else { throw Error.invalidParameter }
                guard described.mSampleRate > 0 else { throw bridgeError(unsupportedData) }
                description = described
                layout = CoreMedia.layout(tag: flacLayoutTag(channels: description.mChannelsPerFrame))
            } else if isISO {
                throw invalid
            }
        case "Opus", "opus":
            description = compressed(bytes.code, frames: header.framesPerPacket)
            if let header = codecAtom("dOps").flatMap(opusHeader) ?? wave, !header.isEmpty {
                cookie = header
                description.mFormatID = kAudioFormatOpus
                if header.starts(with: Array("OpusHead".utf8)), header.count >= 10 {
                    description.mFramesPerPacket = 0
                    description.mChannelsPerFrame = UInt32(header[9])
                    if let tag = layoutTag([], channels: description.mChannelsPerFrame) { layout = CoreMedia.layout(tag: tag) }
                }
            }
        case "samr", "sawb": throw invalid
        case "ulaw", "alaw":
            description = compressed(bytes.code, frames: 1)
            description.mBitsPerChannel = 8
            description.mBytesPerPacket = description.mChannelsPerFrame
            description.mBytesPerFrame = description.mChannelsPerFrame
            cookie = wave ?? []
        case "ima4":
            description = compressed(bytes.code, frames: 64)
            description.mBytesPerPacket = 34 * description.mChannelsPerFrame
            cookie = wave ?? []
        default:
            // Little-endian PCM says so in an atom.
            let isLittle = inner.first { $0.code == fourCharCode("enda") }?.body == [0, 1]
            if let pcm = quickTimePCM(code, header, isSecondVersion: bytes.number(16, 2) == 2, isLittle: isLittle) {
                description = pcm
            } else {
                description = compressed(bytes.code, frames: code == ".mp3" ? frames(1152) : header.framesPerPacket, flags: header.flags)
                description.mBytesPerPacket = UInt32(header.bytesPerPacket)
                cookie = wave ?? []
            }
        }
        if !isISO, let said = take("chan"), said.count >= 16 { layout = swappedLayout(said.dropFirst(4)) }
        var values = Extensions()
        if let kept = atomExtension(atoms) { values[kCMFormatDescriptionExtension_SampleDescriptionExtensionAtoms] = kept }
        values[isISO ? kCMFormatDescriptionExtension_VerbatimISOSampleEntry : kCMFormatDescriptionExtension_VerbatimSampleDescription] =
            Data(bytes.bytes) as NSData
        guard description.mSampleRate > 0 else { throw Error.invalidParameter }
        return CMFormatDescription(
            mediaType: kCMMediaType_Audio, mediaSubType: description.mFormatID, extensions: values.dictionary, streamDescription: description,
            magicCookie: cookie, channelLayout: layout)
    }
}

// MARK: - Functions

/// Writes audio's description as a file of a kind has it; QuickTime's
/// without a flavour.
public func CMAudioFormatDescriptionCopyAsBigEndianSoundDescriptionBlockBuffer(
    allocator: CFAllocator?, audioFormatDescription: CMAudioFormatDescription, flavor: CMSoundDescriptionFlavor?,
    blockBufferOut: UnsafeMutablePointer<CMBlockBuffer?>
) -> OSStatus {
    write(blockBufferOut) { try audioFormatDescription.soundDescription(flavor ?? .quickTimeMovie) }
}

/// Reads a file's description of audio.
public func CMAudioFormatDescriptionCreateFromBigEndianSoundDescriptionBlockBuffer(
    allocator: CFAllocator?, bigEndianSoundDescriptionBlockBuffer soundDescriptionBlockBuffer: CMBlockBuffer,
    flavor: CMSoundDescriptionFlavor?, formatDescriptionOut: UnsafeMutablePointer<CMAudioFormatDescription?>
) -> OSStatus {
    status {
        formatDescriptionOut.pointee = nil
        formatDescriptionOut.pointee = try .make(soundDescription: bytes(of: soundDescriptionBlockBuffer), flavor ?? .quickTimeMovie)
    }
}

/// Reads a file's description of audio.
public func CMAudioFormatDescriptionCreateFromBigEndianSoundDescriptionData(
    allocator: CFAllocator?, bigEndianSoundDescriptionData soundDescriptionData: UnsafePointer<UInt8>, size: Int,
    flavor: CMSoundDescriptionFlavor?, formatDescriptionOut: UnsafeMutablePointer<CMAudioFormatDescription?>
) -> OSStatus {
    status {
        formatDescriptionOut.pointee = nil
        formatDescriptionOut.pointee = try .make(soundDescription: bytes(soundDescriptionData, size), flavor ?? .quickTimeMovie)
    }
}

/// Whether a file with this description counts its samples in frames and
/// not in packets, as QuickTime's files do for the first versions and
/// formats whose packets are all as large.
public func CMDoesBigEndianSoundDescriptionRequireLegacyCBRSampleTableLayout(
    _ soundDescriptionBlockBuffer: CMBlockBuffer, flavor: CMSoundDescriptionFlavor?
) -> Bool {
    guard let description = try? bytes(of: soundDescriptionBlockBuffer), description.bytes.count >= 36 else { return false }
    return switch description.number(16, 2) {
    case 0: flavor != .isoFamily && flavor != .mobile3GPFamily
    case 1: description.number(28, 2) == 0xFFFF
    default: false
    }
}
