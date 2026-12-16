// What AAC's and Apple Lossless's cookies say of their streams, for
// AudioToolbox and CoreMedia.

/// What AAC's AudioSpecificConfig says of its stream.
package struct AACStreamFormat {

    /// The rate and channels of the AAC that every decoder plays.
    package var sampleRate: Double

    package var channels: UInt32

    package var framesPerPacket: UInt32 = 1024

    /// The rate with spectral band replication, for HE-AAC.
    package var replicatedRate: Double?

    /// Whether its stereo is parametric, for HE-AAC version 2.
    package var hasParametricStereo = false

    package static let sampleRates: [Double] = [96000, 88200, 64000, 48000, 44100, 32000, 24000, 22050, 16000, 12000, 11025, 8000, 7350]

    package static func channels(configuration: Int) -> UInt32 {
        configuration == 7 ? 8 : UInt32(configuration)
    }

    package init(sampleRate: Double, channels: UInt32) {
        self.sampleRate = sampleRate
        self.channels = channels
    }

    package init?(audioSpecificConfig bytes: [UInt8]) {
        var reader = BitReader(bytes: bytes)
        func objectType() -> Int? {
            guard let type = reader.read(5) else { return nil }
            return type == 31 ? reader.read(6).map { 32 + $0 } : type
        }
        func rate() -> Double? {
            guard let index = reader.read(4) else { return nil }
            if index == 15 { return reader.read(24).map(Double.init) }
            return Self.sampleRates.indices.contains(index) ? Self.sampleRates[index] : nil
        }
        guard var type = objectType(), let base = rate(), let configuration = reader.read(4) else { return nil }
        sampleRate = base
        channels = Self.channels(configuration: configuration)
        if type == 5 || type == 29 {
            hasParametricStereo = type == 29
            replicatedRate = rate()
            guard replicatedRate != nil, let core = objectType() else { return nil }
            type = core
        }
        guard (1...4).contains(type), configuration > 0, let short = reader.read(1), let depends = reader.read(1) else { return }
        if short == 1 { framesPerPacket = 960 }
        if depends == 1 { _ = reader.read(14) }
        _ = reader.read(1)
        // The extension at the end, which decoders of plain AAC skip.
        guard replicatedRate == nil, reader.read(11) == 0x2B7, objectType() == 5, reader.read(1) == 1 else { return }
        replicatedRate = rate()
        if reader.read(11) == 0x548, reader.read(1) == 1 { hasParametricStereo = true }
    }

    /// The format every decoder plays.
    package var description: AudioStreamBasicDescription {
        description(kAudioFormatMPEG4AAC, rate: sampleRate, channels: channels, frames: framesPerPacket)
    }

    /// The formats it can be decoded as, the richest first.
    package var formatList: [AudioFormatListItem] {
        var formats: [AudioStreamBasicDescription] = []
        if let replicatedRate {
            if hasParametricStereo { formats.append(description(kAudioFormatMPEG4AAC_HE_V2, rate: replicatedRate, channels: 2, frames: framesPerPacket * 2)) }
            formats.append(description(kAudioFormatMPEG4AAC_HE, rate: replicatedRate, channels: channels, frames: framesPerPacket * 2))
        }
        formats.append(description)
        return formats.map { AudioFormatListItem(mASBD: $0, mChannelLayoutTag: channelLayoutTag(codedChannels: $0.mChannelsPerFrame)) }
    }

    private func description(_ id: AudioFormatID, rate: Double, channels: UInt32, frames: UInt32) -> AudioStreamBasicDescription {
        AudioStreamBasicDescription(mSampleRate: rate, mFormatID: id, mFormatFlags: 0, mBytesPerPacket: 0, mFramesPerPacket: frames,
                                    mBytesPerFrame: 0, mChannelsPerFrame: channels, mBitsPerChannel: 0, mReserved: 0)
    }
}

/// The speakers AAC's and Apple Lossless's channels are for, by how many.
package func channelLayoutTag(codedChannels channels: UInt32) -> AudioChannelLayoutTag {
    switch channels {
    case 1: kAudioChannelLayoutTag_Mono
    case 2: kAudioChannelLayoutTag_Stereo
    case 3: kAudioChannelLayoutTag_AAC_3_0
    case 4: kAudioChannelLayoutTag_AAC_4_0
    case 5: kAudioChannelLayoutTag_AAC_5_0
    case 6: kAudioChannelLayoutTag_AAC_5_1
    case 8: kAudioChannelLayoutTag_AAC_7_1
    default: kAudioChannelLayoutTag_DiscreteInOrder | channels
    }
}

/// The 24 bytes of Apple Lossless's cookie, which can be in the atoms that
/// QuickTime's files have it in; nil if there aren't as many.
package func appleLosslessConfig(inCookie cookie: [UInt8]) -> [UInt8]? {
    var rest = cookie[...]
    if rest.count >= 12, Array(rest.dropFirst(4).prefix(4)) == Array("frma".utf8) { rest = rest.dropFirst(12) }
    if rest.count >= 12, Array(rest.dropFirst(4).prefix(4)) == Array("alac".utf8) { rest = rest.dropFirst(12) }
    return rest.count >= 24 ? Array(rest.prefix(24)) : nil
}

/// Apple Lossless's format, by its cookie.
package func appleLosslessDescription(cookie: [UInt8]) -> AudioStreamBasicDescription? {
    guard let cookie = appleLosslessConfig(inCookie: cookie) else { return nil }
    guard cookie.count >= 24 else { return nil }
    let (frames, rate) = (bigEndian(cookie[0..<4]), bigEndian(cookie[20..<24]))
    // The flags say how many bits its source had.
    let flags: AudioFormatFlags = switch cookie[5] {
    case 16: 1
    case 20: 2
    case 24: 3
    case 32: 4
    default: 0
    }
    return AudioStreamBasicDescription(mSampleRate: Double(rate), mFormatID: kAudioFormatAppleLossless, mFormatFlags: flags, mBytesPerPacket: 0,
                                       mFramesPerPacket: frames, mBytesPerFrame: 0, mChannelsPerFrame: UInt32(cookie[9]), mBitsPerChannel: 0, mReserved: 0)
}

/// A big-endian number.
private func bigEndian(_ bytes: ArraySlice<UInt8>) -> UInt32 {
    bytes.reduce(0) { $0 << 8 | UInt32($1) }
}

/// Bits, most significant first.
private struct BitReader {

    var bytes: [UInt8]

    private var position = 0

    init(bytes: [UInt8]) {
        self.bytes = bytes
    }

    mutating func read(_ count: Int) -> Int? {
        guard position + count <= bytes.count * 8 else { return nil }
        var value = 0
        for _ in 0..<count {
            value = value << 1 | Int(bytes[position / 8] >> UInt8(7 - position % 8) & 1)
            position += 1
        }
        return value
    }
}

/// The AudioSpecificConfig in a descriptor, or in an `esds` box's body or
/// the whole box; nil if there's none.
package func audioSpecificConfig(inCookie cookie: [UInt8]) -> [UInt8]? {
    var reader = DescriptorReader(bytes: cookie[...])
    // A whole box: its size, type, version and flags first.
    if cookie.count > 12, Array(cookie[4..<8]) == Array("esds".utf8) {
        reader = DescriptorReader(bytes: cookie[12...])
    } else if cookie.first == 0, cookie.count > 4 {
        // A box's body, with its version and flags.
        reader = DescriptorReader(bytes: cookie[4...])
    }
    guard let stream = reader.descriptor(), stream.tag == 0x03, stream.body.count >= 3 else { return nil }
    var body = stream.body.dropFirst(3)
    let flags = stream.body[stream.body.startIndex + 2]
    if flags & 0x80 != 0 { body = body.dropFirst(2) }
    if flags & 0x40 != 0, let length = body.first { body = body.dropFirst(1 + Int(length)) }
    if flags & 0x20 != 0 { body = body.dropFirst(2) }
    var inner = DescriptorReader(bytes: body)
    while let configuration = inner.descriptor() {
        guard configuration.tag == 0x04, configuration.body.count >= 13 else { continue }
        var specific = DescriptorReader(bytes: configuration.body.dropFirst(13))
        while let info = specific.descriptor() {
            guard info.tag == 0x05 else { continue }
            return info.body.isEmpty ? nil : Array(info.body)
        }
    }
    return nil
}

/// MPEG-4 descriptors, one after another: a tag, a length of seven bits
/// a byte, and as many bytes.
private struct DescriptorReader {

    var bytes: ArraySlice<UInt8>

    mutating func descriptor() -> (tag: UInt8, body: ArraySlice<UInt8>)? {
        guard let tag = bytes.first else { return nil }
        bytes = bytes.dropFirst()
        var length = 0
        for _ in 0..<4 {
            guard let byte = bytes.first else { return nil }
            bytes = bytes.dropFirst()
            length = length << 7 | Int(byte & 0x7F)
            if byte & 0x80 == 0 { break }
        }
        guard bytes.count >= length else { return nil }
        let body = bytes.prefix(length)
        bytes = bytes.dropFirst(length)
        return (tag, body)
    }
}
