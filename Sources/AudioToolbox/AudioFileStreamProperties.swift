// The types, properties and results of audio file streams, as Apple names
// them.

import CoreAudioTypes

/// A parser of an audio file's bytes as they come, as C code holds it.
public typealias AudioFileStreamID = OpaquePointer

public typealias AudioFileStreamPropertyID = UInt32

/// Told of each property as it's found.
public typealias AudioFileStream_PropertyListenerProc = @Sendable (
    _ inClientData: UnsafeMutableRawPointer,
    _ inAudioFileStream: AudioFileStreamID,
    _ inPropertyID: AudioFileStreamPropertyID,
    _ ioFlags: UnsafeMutablePointer<AudioFileStreamPropertyFlags>
) -> Void

/// Given packets as they're found: their descriptions, unless they're all
/// of one size, and their bytes, which stay only until it returns.
public typealias AudioFileStream_PacketsProc = @Sendable (
    _ inClientData: UnsafeMutableRawPointer,
    _ inNumberBytes: UInt32,
    _ inNumberPackets: UInt32,
    _ inInputData: UnsafeRawPointer,
    _ inPacketDescriptions: UnsafeMutablePointer<AudioStreamPacketDescription>?
) -> Void

/// Whether a property can be had later.
public struct AudioFileStreamPropertyFlags: OptionSet, Hashable, Sendable {

    public var rawValue: UInt32

    public init(rawValue: UInt32) {
        self.rawValue = rawValue
    }

    public static let propertyIsCached = AudioFileStreamPropertyFlags(rawValue: 1)

    /// Asks for the property to be kept. Every one is.
    public static let cacheProperty = AudioFileStreamPropertyFlags(rawValue: 2)
}

public struct AudioFileStreamParseFlags: OptionSet, Hashable, Sendable {

    public var rawValue: UInt32

    public init(rawValue: UInt32) {
        self.rawValue = rawValue
    }

    /// The bytes don't follow those before.
    public static let discontinuity = AudioFileStreamParseFlags(rawValue: 1)
}

public struct AudioFileStreamSeekFlags: OptionSet, Hashable, Sendable {

    public var rawValue: UInt32

    public init(rawValue: UInt32) {
        self.rawValue = rawValue
    }

    /// The offset is a guess, by the packets so far.
    public static let offsetIsEstimated = AudioFileStreamSeekFlags(rawValue: 1)
}

/// A packet and a byte of the audio, one found from the other.
public struct AudioBytePacketTranslation: Hashable, Sendable {

    public var mByte: Int64

    public var mPacket: Int64

    public var mByteOffsetInPacket: UInt32

    public var mFlags: AudioBytePacketTranslationFlags

    public init() {
        self.init(mByte: 0, mPacket: 0, mByteOffsetInPacket: 0, mFlags: [])
    }

    public init(mByte: Int64, mPacket: Int64, mByteOffsetInPacket: UInt32, mFlags: AudioBytePacketTranslationFlags) {
        self.mByte = mByte
        self.mPacket = mPacket
        self.mByteOffsetInPacket = mByteOffsetInPacket
        self.mFlags = mFlags
    }
}

public struct AudioBytePacketTranslationFlags: OptionSet, Hashable, Sendable {

    public var rawValue: UInt32

    public init(rawValue: UInt32) {
        self.rawValue = rawValue
    }

    public static let bytePacketTranslationFlag_IsEstimate = AudioBytePacketTranslationFlags(rawValue: 1)
}

/// A packet and a frame of the audio, one found from the other.
public struct AudioFramePacketTranslation: Hashable, Sendable {

    public var mFrame: Int64

    public var mPacket: Int64

    public var mFrameOffsetInPacket: UInt32

    /// C's structure ends at a multiple of eight bytes.
    private var padding: UInt32 = 0

    public init() {
        self.init(mFrame: 0, mPacket: 0, mFrameOffsetInPacket: 0)
    }

    public init(mFrame: Int64, mPacket: Int64, mFrameOffsetInPacket: UInt32) {
        self.mFrame = mFrame
        self.mPacket = mPacket
        self.mFrameOffsetInPacket = mFrameOffsetInPacket
    }
}

// MARK: Properties

public let kAudioFileStreamProperty_ReadyToProducePackets: AudioFileStreamPropertyID = 0x7265_6479  // 'redy'
public let kAudioFileStreamProperty_FileFormat: AudioFileStreamPropertyID = 0x6666_6D74  // 'ffmt'
public let kAudioFileStreamProperty_DataFormat: AudioFileStreamPropertyID = 0x6466_6D74  // 'dfmt'
public let kAudioFileStreamProperty_FormatList: AudioFileStreamPropertyID = 0x666C_7374  // 'flst'
public let kAudioFileStreamProperty_MagicCookieData: AudioFileStreamPropertyID = 0x6D67_6963  // 'mgic'
public let kAudioFileStreamProperty_AudioDataByteCount: AudioFileStreamPropertyID = 0x6263_6E74  // 'bcnt'
public let kAudioFileStreamProperty_AudioDataPacketCount: AudioFileStreamPropertyID = 0x7063_6E74  // 'pcnt'
public let kAudioFileStreamProperty_MaximumPacketSize: AudioFileStreamPropertyID = 0x7073_7A65  // 'psze'
public let kAudioFileStreamProperty_DataOffset: AudioFileStreamPropertyID = 0x646F_6666  // 'doff'
public let kAudioFileStreamProperty_ChannelLayout: AudioFileStreamPropertyID = 0x636D_6170  // 'cmap'
public let kAudioFileStreamProperty_PacketToFrame: AudioFileStreamPropertyID = 0x706B_6672  // 'pkfr'
public let kAudioFileStreamProperty_FrameToPacket: AudioFileStreamPropertyID = 0x6672_706B  // 'frpk'
public let kAudioFileStreamProperty_RestrictsRandomAccess: AudioFileStreamPropertyID = 0x7272_6170  // 'rrap'
public let kAudioFileStreamProperty_PacketToByte: AudioFileStreamPropertyID = 0x706B_6279  // 'pkby'
public let kAudioFileStreamProperty_ByteToPacket: AudioFileStreamPropertyID = 0x6279_706B  // 'bypk'
public let kAudioFileStreamProperty_PacketTableInfo: AudioFileStreamPropertyID = 0x706E_666F  // 'pnfo'
public let kAudioFileStreamProperty_PacketSizeUpperBound: AudioFileStreamPropertyID = 0x706B_7562  // 'pkub'
public let kAudioFileStreamProperty_AverageBytesPerPacket: AudioFileStreamPropertyID = 0x6162_7070  // 'abpp'
public let kAudioFileStreamProperty_BitRate: AudioFileStreamPropertyID = 0x6272_6174  // 'brat'

// MARK: Results

public let kAudioFileStreamError_UnsupportedFileType: OSStatus = 0x7479_703F  // 'typ?'
public let kAudioFileStreamError_UnsupportedDataFormat: OSStatus = 0x666D_743F  // 'fmt?'
public let kAudioFileStreamError_UnsupportedProperty: OSStatus = 0x7074_793F  // 'pty?'
public let kAudioFileStreamError_BadPropertySize: OSStatus = 0x2173_697A  // '!siz'
public let kAudioFileStreamError_NotOptimized: OSStatus = 0x6F70_746D  // 'optm'
public let kAudioFileStreamError_InvalidPacketOffset: OSStatus = 0x7063_6B3F  // 'pck?'
public let kAudioFileStreamError_InvalidFile: OSStatus = 0x6474_613F  // 'dta?'
public let kAudioFileStreamError_ValueUnknown: OSStatus = 0x756E_6B3F  // 'unk?'
public let kAudioFileStreamError_DataUnavailable: OSStatus = 0x6D6F_7265  // 'more'
public let kAudioFileStreamError_IllegalOperation: OSStatus = 0x6E6F_7065  // 'nope'
public let kAudioFileStreamError_UnspecifiedError: OSStatus = 0x7768_743F  // 'wht?'
public let kAudioFileStreamError_DiscontinuityCantRecover: OSStatus = 0x6473_6321  // 'dsc!'
