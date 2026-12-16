import CoreAudioTypes
import CoreVideo
import Foundation

// What's known of audio formats, as Apple's AudioToolbox answers it: their
// names, packets and codecs, and what their cookies say.

// MARK: - Formats

private enum KnownFormat {

    static let names: [AudioFormatID: String] = [
        kAudioFormatLinearPCM: "Linear PCM", kAudioFormatMPEG4AAC: "MPEG-4 AAC", kAudioFormatMPEG4AAC_HE: "MPEG-4 HE AAC",
        kAudioFormatMPEG4AAC_HE_V2: "MPEG-4 HE AAC V2", kAudioFormatAppleLossless: "Apple Lossless", kAudioFormatMPEGLayer3: "MPEG Layer 3",
        kAudioFormatMPEGLayer2: "MPEG Layer 2", kAudioFormatFLAC: "FLAC", kAudioFormatOpus: "Opus", kAudioFormatAC3: "Dolby Digital",
        kAudioFormatEnhancedAC3: "Dolby Digital Plus", kAudioFormatULaw: "μ-Law 2:1", kAudioFormatALaw: "A-Law 2:1",
    ]

    /// What `AudioConverter` encodes, and what it decodes.
    static let encoded: [AudioFormatID] = [kAudioFormatMPEG4AAC, kAudioFormatLinearPCM]

    static let decoded: [AudioFormatID] = [
        kAudioFormatMPEGLayer2, kAudioFormatMPEGLayer3, kAudioFormatMPEG4AAC, kAudioFormatMPEG4AAC_HE, kAudioFormatAC3,
        kAudioFormatAppleLossless, kAudioFormatEnhancedAC3, kAudioFormatFLAC, kAudioFormatLinearPCM, kAudioFormatOpus,
    ]

    static let encodeRates: [Double] = [8000, 11025, 12000, 16000, 22050, 24000, 32000, 44100, 48000]

    static let encodeBitRates: [Double] = [
        8, 12, 16, 20, 24, 28, 32, 40, 48, 56, 64, 72, 80, 96, 112, 128, 144, 160, 192, 224, 256, 288, 320, 384, 448, 512, 576, 640, 768, 960, 1280,
    ].map { $0 * 1000 }

    static func decodedChannels(_ id: AudioFormatID) -> [UInt32] {
        switch id {
        case kAudioFormatLinearPCM: [.max]
        case kAudioFormatMPEGLayer2, kAudioFormatMPEGLayer3: [1, 2]
        case kAudioFormatMPEG4AAC_HE: [1, 2, 4, 6, 7, 8]
        case kAudioFormatAC3: Array(1...6)
        default: Array(1...8)
        }
    }

    /// Whether its packets vary in size.
    static func varies(_ id: AudioFormatID) -> Bool {
        ![kAudioFormatLinearPCM, kAudioFormatULaw, kAudioFormatALaw].contains(id)
    }

    /// `format`, with what its kind and rate say of its packets filled in.
    static func complete(_ format: AudioStreamBasicDescription) -> (OSStatus, AudioStreamBasicDescription) {
        var format = format
        switch format.mFormatID {
        case kAudioFormatLinearPCM:
            if format.mFramesPerPacket == 0 { format.mFramesPerPacket = 1 }
        case kAudioFormatULaw, kAudioFormatALaw:
            format.mFramesPerPacket = 1
            format.mBytesPerFrame = format.mChannelsPerFrame
            format.mBytesPerPacket = format.mChannelsPerFrame
            format.mBitsPerChannel = 8
        case kAudioFormatMPEG4AAC, kAudioFormatMPEG4AAC_HE, kAudioFormatMPEG4AAC_HE_V2:
            if format.mFramesPerPacket == 0 { format.mFramesPerPacket = format.mFormatID == kAudioFormatMPEG4AAC ? 1024 : 2048 }
            if format.mChannelsPerFrame == 0 { format.mChannelsPerFrame = 1 }
        case kAudioFormatAppleLossless:
            if format.mFramesPerPacket == 0 { format.mFramesPerPacket = 4096 }
        case kAudioFormatMPEGLayer3:
            // The lower rates' packets are half as long.
            if format.mFramesPerPacket == 0 { format.mFramesPerPacket = (1..<32000).contains(format.mSampleRate) ? 576 : 1152 }
        case kAudioFormatMPEGLayer2:
            if format.mFramesPerPacket == 0 { format.mFramesPerPacket = 1152 }
        case kAudioFormatFLAC:
            if format.mFramesPerPacket == 0 { format.mFramesPerPacket = 4608 }
        case kAudioFormatOpus:
            // Its packets are any of several lengths.
            if format.mFramesPerPacket == 0 { return (0x2164_6174, format) }  // '!dat'
        case kAudioFormatAC3, kAudioFormatEnhancedAC3:
            break
        default:
            return (kAudioFormatUnsupportedDataFormatError, format)
        }
        return (noErr, format)
    }

    static func name(_ format: AudioStreamBasicDescription) -> String? {
        guard var name = names[format.mFormatID] else { return nil }
        if format.isLinearPCM, format.mBitsPerChannel > 0 {
            let order = format.mBitsPerChannel <= 8 ? "" : format.isBigEndian ? "big-endian " : "little-endian "
            let kind = format.isFloat ? "floating point" : format.isSignedInteger ? "signed integer" : "unsigned integer"
            name += ", \(format.mBitsPerChannel) bit \(order)\(kind)"
        }
        if format.mChannelsPerFrame > 0 { name += ", \(format.mChannelsPerFrame) channels" }
        if format.mSampleRate > 0 { name += ", " + String(format: "%g", locale: nil, format.mSampleRate) + " Hz" }
        return name
    }
}

// MARK: - Properties

private func bytes<T>(_ value: T) -> [UInt8] {
    withUnsafeBytes(of: value) { Array($0) }
}

private func bytes<T>(_ values: [T]) -> [UInt8] {
    values.withUnsafeBytes { Array($0) }
}

/// A property's value, of `specifier`; and for one that takes a partly
/// filled format in the same memory, of `given`.
private func formatProperty(_ id: AudioFormatPropertyID, _ specifier: UnsafeRawBufferPointer, given: UnsafeRawBufferPointer?) -> (OSStatus, [UInt8]) {
    func value<T>(_ type: T.Type) -> T? {
        specifier.count == MemoryLayout<T>.size ? specifier.loadUnaligned(as: type) : nil
    }
    let badSpecifier = (kAudioFormatBadSpecifierSizeError, [UInt8]())
    let badFormat = (kAudioFormatUnsupportedDataFormatError, [UInt8]())
    func ranges(_ values: [Double]) -> (OSStatus, [UInt8]) {
        (noErr, bytes(values.map { AudioValueRange(mMinimum: $0, mMaximum: $0) }))
    }
    switch id {
    case kAudioFormatProperty_FormatInfo:
        guard let given else { return (noErr, bytes(AudioStreamBasicDescription())) }
        guard given.count >= MemoryLayout<AudioStreamBasicDescription>.size else { return (kAudioFormatBadPropertySizeError, []) }
        let format = given.loadUnaligned(as: AudioStreamBasicDescription.self)
        if !specifier.isEmpty, let described = formatList(format, cookie: Array(specifier)).last {
            return (noErr, bytes(described.mASBD))
        }
        let (status, completed) = KnownFormat.complete(format)
        return (status, bytes(completed))
    case kAudioFormatProperty_FormatName:
        guard let format = value(AudioStreamBasicDescription.self) else { return badSpecifier }
        guard let name = KnownFormat.name(format) else { return badFormat }
        // A string the caller releases.
        return (noErr, given == nil ? bytes(UInt(0)) : bytes(Unmanaged.passRetained(name as CFString).toOpaque()))
    case kAudioFormatProperty_EncodeFormatIDs:
        return (noErr, bytes(KnownFormat.encoded))
    case kAudioFormatProperty_DecodeFormatIDs:
        return (noErr, bytes(KnownFormat.decoded))
    case kAudioFormatProperty_FormatIsVBR, kAudioFormatProperty_FormatIsExternallyFramed, kAudioFormatProperty_FormatEmploysDependentPackets:
        guard let format = value(AudioStreamBasicDescription.self) else { return badSpecifier }
        guard KnownFormat.names[format.mFormatID] != nil else { return badFormat }
        let isTrue = id != kAudioFormatProperty_FormatEmploysDependentPackets && KnownFormat.varies(format.mFormatID)
        return (noErr, bytes(UInt32(isTrue ? 1 : 0)))
    case kAudioFormatProperty_AvailableEncodeSampleRates:
        guard let format = value(AudioFormatID.self) else { return badSpecifier }
        guard KnownFormat.encoded.contains(format) else { return badFormat }
        return ranges(format == kAudioFormatLinearPCM ? [0] : KnownFormat.encodeRates)
    case kAudioFormatProperty_AvailableEncodeBitRates:
        guard let format = value(AudioFormatID.self) else { return badSpecifier }
        guard format != kAudioFormatLinearPCM else { return (kAudioFormatUnsupportedPropertyError, []) }
        guard KnownFormat.encoded.contains(format) else { return badFormat }
        return ranges(KnownFormat.encodeBitRates)
    case kAudioFormatProperty_AvailableEncodeNumberChannels:
        guard let format = value(AudioStreamBasicDescription.self) else { return badSpecifier }
        guard KnownFormat.encoded.contains(format.mFormatID) else { return badFormat }
        return (noErr, bytes(format.isLinearPCM ? [UInt32.max] : Array(1...8)))
    case kAudioFormatProperty_AvailableDecodeNumberChannels:
        guard let format = value(AudioStreamBasicDescription.self) else { return badSpecifier }
        guard KnownFormat.decoded.contains(format.mFormatID) else { return badFormat }
        return (noErr, bytes(KnownFormat.decodedChannels(format.mFormatID)))
    case kAudioFormatProperty_FormatList:
        guard let info = value(AudioFormatInfo.self) else { return badSpecifier }
        let list = formatList(info.mASBD, cookie: Array(UnsafeRawBufferPointer(start: info.mMagicCookie, count: Int(info.mMagicCookieSize))))
        return list.isEmpty ? badFormat : (noErr, bytes(list))
    case kAudioFormatProperty_FirstPlayableFormatFromList:
        let stride = MemoryLayout<AudioFormatListItem>.stride
        guard !specifier.isEmpty, specifier.count % stride == 0 else { return badSpecifier }
        let playable = (0..<(specifier.count / stride)).first {
            KnownFormat.decoded.contains(specifier.loadUnaligned(fromByteOffset: $0 * stride, as: AudioStreamBasicDescription.self).mFormatID)
        }
        return playable.map { (noErr, bytes(UInt32($0))) } ?? badFormat
    case kAudioFormatProperty_ASBDFromESDS, kAudioFormatProperty_ChannelLayoutFromESDS:
        guard let format = audioSpecificConfig(inCookie: Array(specifier)).flatMap(AACStreamFormat.init(audioSpecificConfig:)) else { return badFormat }
        if id == kAudioFormatProperty_ASBDFromESDS { return (noErr, bytes(format.description)) }
        var layout = AudioChannelLayout()
        layout.mChannelLayoutTag = channelLayoutTag(codedChannels: format.channels)
        return (noErr, bytes(layout))
    default:
        return (kAudioFormatUnsupportedPropertyError, [])
    }
}

/// The formats a stream can be decoded as, by its cookie: none if there's
/// no telling.
private func formatList(_ format: AudioStreamBasicDescription, cookie: [UInt8]) -> [AudioFormatListItem] {
    switch format.mFormatID {
    case kAudioFormatMPEG4AAC, kAudioFormatMPEG4AAC_HE, kAudioFormatMPEG4AAC_HE_V2:
        if let described = audioSpecificConfig(inCookie: cookie).flatMap(AACStreamFormat.init(audioSpecificConfig:)) { return described.formatList }
    case kAudioFormatAppleLossless:
        if let described = appleLosslessDescription(cookie: cookie) {
            return [AudioFormatListItem(mASBD: described, mChannelLayoutTag: channelLayoutTag(codedChannels: described.mChannelsPerFrame))]
        }
    default:
        break
    }
    let (status, completed) = KnownFormat.complete(format)
    return status == noErr ? [AudioFormatListItem(mASBD: completed, mChannelLayoutTag: channelLayoutTag(codedChannels: completed.mChannelsPerFrame))] : []
}

/// The size of what's known of a format, or of every format.
@discardableResult
public func AudioFormatGetPropertyInfo(
    _ inPropertyID: AudioFormatPropertyID,
    _ inSpecifierSize: UInt32,
    _ inSpecifier: UnsafeRawPointer?,
    _ outPropertyDataSize: UnsafeMutablePointer<UInt32>
) -> OSStatus {
    let (status, bytes) = formatProperty(inPropertyID, UnsafeRawBufferPointer(start: inSpecifier, count: inSpecifier == nil ? 0 : Int(inSpecifierSize)), given: nil)
    guard status == noErr else { return status }
    outPropertyDataSize.pointee = UInt32(bytes.count)
    return noErr
}

/// Copies what's known of a format, the one in `inSpecifier`, into
/// `outPropertyData`. `kAudioFormatProperty_FormatInfo` fills in what's
/// missing of the format there already.
@discardableResult
public func AudioFormatGetProperty(
    _ inPropertyID: AudioFormatPropertyID,
    _ inSpecifierSize: UInt32,
    _ inSpecifier: UnsafeRawPointer?,
    _ ioPropertyDataSize: UnsafeMutablePointer<UInt32>?,
    _ outPropertyData: UnsafeMutableRawPointer?
) -> OSStatus {
    guard let ioPropertyDataSize else { return kAudio_ParamError }
    let specifier = UnsafeRawBufferPointer(start: inSpecifier, count: inSpecifier == nil ? 0 : Int(inSpecifierSize))
    guard let outPropertyData else {
        return AudioFormatGetPropertyInfo(inPropertyID, inSpecifierSize, inSpecifier, ioPropertyDataSize)
    }
    let room = Int(ioPropertyDataSize.pointee)
    // A name is made for its caller to release: not if there's no room.
    if inPropertyID == kAudioFormatProperty_FormatName, room < MemoryLayout<UInt>.size { return kAudioFormatBadPropertySizeError }
    let (status, bytes) = formatProperty(inPropertyID, specifier, given: UnsafeRawBufferPointer(start: outPropertyData, count: room))
    guard status == noErr else { return status }
    guard room >= bytes.count else { return kAudioFormatBadPropertySizeError }
    bytes.withUnsafeBytes { if let base = $0.baseAddress { outPropertyData.copyMemory(from: base, byteCount: bytes.count) } }
    ioPropertyDataSize.pointee = UInt32(bytes.count)
    return noErr
}
