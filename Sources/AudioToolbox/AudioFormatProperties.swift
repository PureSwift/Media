// The types, properties and results of audio formats, as Apple names them.

import CoreAudioTypes

public typealias AudioFormatPropertyID = UInt32

/// A format, and the cookie that says more of it: what
/// `kAudioFormatProperty_FormatList` is asked about.
public struct AudioFormatInfo {

    public var mASBD: AudioStreamBasicDescription

    public var mMagicCookie: UnsafeRawPointer

    public var mMagicCookieSize: UInt32

    /// C's structure ends at a multiple of eight bytes.
    private var padding: UInt32 = 0

    public init(mASBD: AudioStreamBasicDescription, mMagicCookie: UnsafeRawPointer, mMagicCookieSize: UInt32) {
        self.mASBD = mASBD
        self.mMagicCookie = mMagicCookie
        self.mMagicCookieSize = mMagicCookieSize
    }
}

/// One of the formats a stream can be decoded as, and its speakers.
public struct AudioFormatListItem: Hashable, Sendable {

    public var mASBD: AudioStreamBasicDescription

    public var mChannelLayoutTag: AudioChannelLayoutTag

    /// C's structure ends at a multiple of eight bytes.
    private var padding: UInt32 = 0

    public init() {
        self.init(mASBD: AudioStreamBasicDescription(), mChannelLayoutTag: 0)
    }

    public init(mASBD: AudioStreamBasicDescription, mChannelLayoutTag: AudioChannelLayoutTag) {
        self.mASBD = mASBD
        self.mChannelLayoutTag = mChannelLayoutTag
    }
}

// MARK: Properties

public let kAudioFormatProperty_FormatInfo: AudioFormatPropertyID = 0x666D_7469  // 'fmti'
public let kAudioFormatProperty_FormatName: AudioFormatPropertyID = 0x666E_616D  // 'fnam'
public let kAudioFormatProperty_EncodeFormatIDs: AudioFormatPropertyID = 0x6163_6F66  // 'acof'
public let kAudioFormatProperty_DecodeFormatIDs: AudioFormatPropertyID = 0x6163_6966  // 'acif'
public let kAudioFormatProperty_FormatList: AudioFormatPropertyID = 0x666C_7374  // 'flst'
public let kAudioFormatProperty_ASBDFromESDS: AudioFormatPropertyID = 0x6573_7364  // 'essd'
public let kAudioFormatProperty_ChannelLayoutFromESDS: AudioFormatPropertyID = 0x6573_636C  // 'escl'
public let kAudioFormatProperty_FirstPlayableFormatFromList: AudioFormatPropertyID = 0x6670_666C  // 'fpfl'
public let kAudioFormatProperty_FormatIsVBR: AudioFormatPropertyID = 0x6676_6272  // 'fvbr'
public let kAudioFormatProperty_FormatIsExternallyFramed: AudioFormatPropertyID = 0x6665_7866  // 'fexf'
public let kAudioFormatProperty_FormatEmploysDependentPackets: AudioFormatPropertyID = 0x6664_6570  // 'fdep'
public let kAudioFormatProperty_AvailableEncodeBitRates: AudioFormatPropertyID = 0x6165_6272  // 'aebr'
public let kAudioFormatProperty_AvailableEncodeSampleRates: AudioFormatPropertyID = 0x6165_7372  // 'aesr'
public let kAudioFormatProperty_AvailableEncodeNumberChannels: AudioFormatPropertyID = 0x6176_6E63  // 'avnc'
public let kAudioFormatProperty_AvailableDecodeNumberChannels: AudioFormatPropertyID = 0x6164_6E63  // 'adnc'

// MARK: Results

public let kAudioFormatUnspecifiedError: OSStatus = 0x7768_6174  // 'what'
public let kAudioFormatUnsupportedPropertyError: OSStatus = 0x7072_6F70  // 'prop'
public let kAudioFormatBadPropertySizeError: OSStatus = 0x2173_697A  // '!siz'
public let kAudioFormatBadSpecifierSizeError: OSStatus = 0x2173_7063  // '!spc'
public let kAudioFormatUnsupportedDataFormatError: OSStatus = 0x666D_743F  // 'fmt?'
public let kAudioFormatUnknownFormatError: OSStatus = 0x2166_6D74  // '!fmt'
