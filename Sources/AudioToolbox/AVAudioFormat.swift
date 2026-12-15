import CoreAudioTypes
import Foundation

/// The kinds of sample `AVAudioFormat` has names for.
public enum AVAudioCommonFormat: UInt, Sendable {

    case otherFormat = 0

    case pcmFormatFloat32 = 1

    case pcmFormatFloat64 = 2

    case pcmFormatInt16 = 3

    case pcmFormatInt32 = 4
}

/// Where the channels of a format are.
public final class AVAudioChannelLayout: NSObject, @unchecked Sendable {

    private let bytes: UnsafeMutableRawPointer
    private let size: Int

    /// The layout's tag, or `kAudioChannelLayoutTag_UseChannelDescriptions`.
    public var layoutTag: AudioChannelLayoutTag { layout.pointee.mChannelLayoutTag }

    /// The layout, for as long as this object is kept.
    public var layout: UnsafePointer<AudioChannelLayout> { UnsafePointer(bytes.assumingMemoryBound(to: AudioChannelLayout.self)) }

    public var channelCount: UInt32 {
        switch layoutTag {
        case kAudioChannelLayoutTag_UseChannelDescriptions: layout.pointee.mNumberChannelDescriptions
        case kAudioChannelLayoutTag_UseChannelBitmap: UInt32(layout.pointee.mChannelBitmap.rawValue.nonzeroBitCount)
        default: layoutTag & 0xFFFF
        }
    }

    /// The layout of a tag: nil for the tags that only say the layout is
    /// given some other way.
    public convenience init?(layoutTag: AudioChannelLayoutTag) {
        guard layoutTag != kAudioChannelLayoutTag_UseChannelDescriptions, layoutTag != kAudioChannelLayoutTag_UseChannelBitmap else {
            return nil
        }
        var layout = AudioChannelLayout()
        layout.mChannelLayoutTag = layoutTag
        self.init(layout: &layout)
    }

    public init(layout: UnsafePointer<AudioChannelLayout>) {
        let count = Int(layout.pointee.mNumberChannelDescriptions)
        size = max(MemoryLayout<AudioChannelLayout>.size,
                   MemoryLayout<AudioChannelLayout>.offset(of: \.mChannelDescriptions)! + count * MemoryLayout<AudioChannelDescription>.stride)
        bytes = .allocate(byteCount: size, alignment: MemoryLayout<AudioChannelLayout>.alignment)
        // With no descriptions, there may be none to read.
        let given = count == 0 ? MemoryLayout<AudioChannelLayout>.offset(of: \.mChannelDescriptions)! : size
        bytes.initializeMemory(as: UInt8.self, repeating: 0, count: size)
        bytes.copyMemory(from: layout, byteCount: given)
    }

    deinit { bytes.deallocate() }

    var data: Data { Data(bytes: bytes, count: size) }

    public override func isEqual(_ object: Any?) -> Bool {
        guard let other = object as? AVAudioChannelLayout else { return false }
        return data == other.data
    }

    public override var hash: Int { Int(layoutTag) }
}

/// How audio is laid out: a stream description, and where its channels are.
///
/// Apple's is AVFAudio's. It's here as `AUAudioUnitBus` gives its format as
/// one.
public final class AVAudioFormat: NSObject, @unchecked Sendable {

    private let description_: UnsafeMutablePointer<AudioStreamBasicDescription>

    /// The format, for as long as this object is kept.
    public var streamDescription: UnsafePointer<AudioStreamBasicDescription> { UnsafePointer(description_) }

    public let channelLayout: AVAudioChannelLayout?

    /// What a codec needs besides the stream description.
    public var magicCookie: Data?

    private init(_ format: AudioStreamBasicDescription, _ layout: AVAudioChannelLayout?) {
        description_ = .allocate(capacity: 1)
        description_.initialize(to: format)
        channelLayout = layout
    }

    deinit { description_.deallocate() }

    private static func linear(_ format: AVAudioCommonFormat, _ rate: Double, _ channels: UInt32, _ interleaved: Bool) -> AudioStreamBasicDescription {
        let (bits, isFloat): (UInt32, Bool) = switch format {
        case .pcmFormatFloat32: (32, true)
        case .pcmFormatFloat64: (64, true)
        case .pcmFormatInt16: (16, false)
        case .pcmFormatInt32: (32, false)
        case .otherFormat: (0, false)
        }
        guard bits > 0 else { return AudioStreamBasicDescription() }
        let interleavedFormat = AudioStreamBasicDescription.linearPCM(rate: rate, channels: channels, bits: bits, float: isFloat)
        return interleaved ? interleavedFormat : interleavedFormat.nonInterleaved
    }

    /// Nil for more than two channels with no layout, which has to say
    /// where they are.
    public convenience init?(streamDescription asbd: UnsafePointer<AudioStreamBasicDescription>) {
        self.init(streamDescription: asbd, channelLayout: nil)
    }

    public convenience init?(streamDescription asbd: UnsafePointer<AudioStreamBasicDescription>, channelLayout layout: AVAudioChannelLayout?) {
        guard asbd.pointee.mChannelsPerFrame <= 2 || layout != nil else { return nil }
        self.init(asbd.pointee, layout)
    }

    /// The standard format: 32-bit float, a buffer to each channel.
    public convenience init?(standardFormatWithSampleRate sampleRate: Double, channels: UInt32) {
        self.init(commonFormat: .pcmFormatFloat32, sampleRate: sampleRate, channels: channels, interleaved: false)
    }

    public convenience init(standardFormatWithSampleRate sampleRate: Double, channelLayout layout: AVAudioChannelLayout) {
        self.init(commonFormat: .pcmFormatFloat32, sampleRate: sampleRate, interleaved: false, channelLayout: layout)
    }

    public convenience init?(commonFormat format: AVAudioCommonFormat, sampleRate: Double, channels: UInt32, interleaved: Bool) {
        guard channels <= 2 else { return nil }
        self.init(Self.linear(format, sampleRate, channels, interleaved), nil)
    }

    public convenience init(commonFormat format: AVAudioCommonFormat, sampleRate: Double, interleaved: Bool, channelLayout layout: AVAudioChannelLayout) {
        self.init(Self.linear(format, sampleRate, layout.channelCount, interleaved), layout)
    }

    /// A format from the settings a recorder or a writer takes.
    public convenience init?(settings: [String: Any]) {
        func number(_ key: String) -> NSNumber? {
            (settings[key] as? NSNumber) ?? (settings[key] as? UInt32).map { NSNumber(value: $0) } ?? (settings[key] as? Int).map { NSNumber(value: $0) }
                ?? (settings[key] as? Double).map { NSNumber(value: $0) } ?? (settings[key] as? Bool).map { NSNumber(value: $0) }
        }
        let layout = (settings["AVChannelLayoutKey"] as? Data).flatMap { data -> AVAudioChannelLayout? in
            guard data.count >= 12 else { return nil }
            var bytes = [UInt8](repeating: 0, count: max(data.count, MemoryLayout<AudioChannelLayout>.size))
            bytes.replaceSubrange(0..<data.count, with: data)
            return bytes.withUnsafeBytes { raw in
                let copy = UnsafeMutableRawPointer.allocate(byteCount: raw.count, alignment: MemoryLayout<AudioChannelLayout>.alignment)
                defer { copy.deallocate() }
                copy.copyMemory(from: raw.baseAddress!, byteCount: raw.count)
                let layout = copy.assumingMemoryBound(to: AudioChannelLayout.self)
                let room = (raw.count - MemoryLayout<AudioChannelLayout>.offset(of: \.mChannelDescriptions)!) / MemoryLayout<AudioChannelDescription>.stride
                layout.pointee.mNumberChannelDescriptions = min(layout.pointee.mNumberChannelDescriptions, UInt32(room))
                return AVAudioChannelLayout(layout: layout)
            }
        }
        let rate = number("AVSampleRateKey")?.doubleValue ?? 8000
        let channels = layout?.channelCount ?? number("AVNumberOfChannelsKey")?.uint32Value ?? 1
        guard channels <= 2 || layout != nil else { return nil }
        let id = number("AVFormatIDKey")?.uint32Value ?? kAudioFormatLinearPCM
        guard id == kAudioFormatLinearPCM else {
            var format = AudioStreamBasicDescription()
            format.mSampleRate = rate
            format.mFormatID = id
            format.mChannelsPerFrame = channels
            self.init(format, layout)
            return
        }
        let bits = number("AVLinearPCMBitDepthKey")?.uint32Value ?? 16
        let isFloat = number("AVLinearPCMIsFloatKey")?.boolValue ?? false
        guard bits > 0, bits <= 64, !isFloat || bits >= 32 else { return nil }
        var format = AudioStreamBasicDescription.linearPCM(rate: rate, channels: channels, bits: bits, float: isFloat)
        if number("AVLinearPCMIsBigEndianKey")?.boolValue ?? false { format.mFormatFlags |= kAudioFormatFlagIsBigEndian }
        if number("AVLinearPCMIsNonInterleaved")?.boolValue ?? false { format = format.nonInterleaved }
        self.init(format, layout)
    }

    /// Whether it's the standard format, 32-bit float with a buffer to each
    /// channel.
    public var isStandard: Bool { commonFormat == .pcmFormatFloat32 && !isInterleaved }

    public var commonFormat: AVAudioCommonFormat {
        let format = description_.pointee
        guard format.mFormatID == kAudioFormatLinearPCM, format.mFormatFlags & kAudioFormatFlagIsBigEndian == 0,
              format.mFormatFlags & kAudioFormatFlagIsPacked != 0 else { return .otherFormat }
        let isFloat = format.mFormatFlags & kAudioFormatFlagIsFloat != 0
        let isSigned = format.mFormatFlags & kAudioFormatFlagIsSignedInteger != 0
        return switch format.mBitsPerChannel {
        case 32 where isFloat: .pcmFormatFloat32
        case 64 where isFloat: .pcmFormatFloat64
        case 16 where isSigned: .pcmFormatInt16
        case 32 where isSigned: .pcmFormatInt32
        default: .otherFormat
        }
    }

    public var channelCount: UInt32 { description_.pointee.mChannelsPerFrame }

    public var sampleRate: Double { description_.pointee.mSampleRate }

    /// Whether the channels share a buffer. Coded audio's always do.
    public var isInterleaved: Bool { description_.pointee.mFormatFlags & kAudioFormatFlagIsNonInterleaved == 0 || !isLinear }

    private var isLinear: Bool { description_.pointee.mFormatID == kAudioFormatLinearPCM }

    /// The format as a recorder's or a writer's settings.
    public var settings: [String: Any] {
        let format = description_.pointee
        var settings: [String: Any] = [
            "AVFormatIDKey": NSNumber(value: format.mFormatID), "AVSampleRateKey": NSNumber(value: format.mSampleRate),
            "AVNumberOfChannelsKey": NSNumber(value: format.mChannelsPerFrame),
        ]
        if isLinear {
            settings["AVLinearPCMBitDepthKey"] = NSNumber(value: format.mBitsPerChannel)
            settings["AVLinearPCMIsBigEndianKey"] = NSNumber(value: format.mFormatFlags & kAudioFormatFlagIsBigEndian != 0)
            settings["AVLinearPCMIsFloatKey"] = NSNumber(value: format.mFormatFlags & kAudioFormatFlagIsFloat != 0)
            settings["AVLinearPCMIsNonInterleaved"] = NSNumber(value: !isInterleaved)
        }
        if let channelLayout { settings["AVChannelLayoutKey"] = channelLayout.data }
        return settings
    }

    public override func isEqual(_ object: Any?) -> Bool {
        guard let other = object as? AVAudioFormat else { return false }
        return description_.pointee == other.description_.pointee && channelLayout == other.channelLayout
    }

    public override var hash: Int {
        var hasher = Hasher()
        hasher.combine(sampleRate)
        hasher.combine(channelCount)
        hasher.combine(description_.pointee.mFormatID)
        hasher.combine(description_.pointee.mFormatFlags)
        return hasher.finalize()
    }
}
