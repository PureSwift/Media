// On Linux, `import AudioToolbox` resolves to this module, so sources written
// against Apple's compile unchanged. This target exists only on Linux; see
// the manifest.

@_exported import CoreAudioTypes
@_exported import CoreVideo

// The types, properties and results of an audio converter, as Apple names
// them.

public typealias AudioConverterPropertyID = UInt32

/// The frames a converter needs before its first and after its last to
/// give a stream whole: an encoder's priming, a filter's reach.
public struct AudioConverterPrimeInfo: Hashable, Sendable {

    public var leadingFrames: UInt32

    public var trailingFrames: UInt32

    public init() {
        self.init(leadingFrames: 0, trailingFrames: 0)
    }

    public init(leadingFrames: UInt32, trailingFrames: UInt32) {
        self.leadingFrames = leadingFrames
        self.trailingFrames = trailingFrames
    }
}

// MARK: Properties

public let kAudioConverterPropertyMinimumInputBufferSize: AudioConverterPropertyID = 0x6D69_6273  // 'mibs'
public let kAudioConverterPropertyMinimumOutputBufferSize: AudioConverterPropertyID = 0x6D6F_6273  // 'mobs'
public let kAudioConverterPropertyMaximumInputPacketSize: AudioConverterPropertyID = 0x7869_7073  // 'xips'
public let kAudioConverterPropertyMaximumOutputPacketSize: AudioConverterPropertyID = 0x786F_7073  // 'xops'
public let kAudioConverterSampleRateConverterComplexity: AudioConverterPropertyID = 0x7372_6361  // 'srca'
public let kAudioConverterSampleRateConverterQuality: AudioConverterPropertyID = 0x7372_6371  // 'srcq'
public let kAudioConverterCodecQuality: AudioConverterPropertyID = 0x6364_7175  // 'cdqu'
public let kAudioConverterPrimeMethod: AudioConverterPropertyID = 0x7072_6D6D  // 'prmm'
public let kAudioConverterPrimeInfo: AudioConverterPropertyID = 0x7072_696D  // 'prim'
public let kAudioConverterChannelMap: AudioConverterPropertyID = 0x6368_6D70  // 'chmp'
public let kAudioConverterDecompressionMagicCookie: AudioConverterPropertyID = 0x646D_6763  // 'dmgc'
public let kAudioConverterCompressionMagicCookie: AudioConverterPropertyID = 0x636D_6763  // 'cmgc'
public let kAudioConverterEncodeBitRate: AudioConverterPropertyID = 0x6272_6174  // 'brat'
public let kAudioConverterCurrentOutputStreamDescription: AudioConverterPropertyID = 0x6163_6F64  // 'acod'
public let kAudioConverterCurrentInputStreamDescription: AudioConverterPropertyID = 0x6163_6964  // 'acid'
public let kAudioConverterInputChannelLayout: AudioConverterPropertyID = 0x6963_6C20  // 'icl '
public let kAudioConverterOutputChannelLayout: AudioConverterPropertyID = 0x6F63_6C20  // 'ocl '

// MARK: Values

public let kConverterPrimeMethod_Pre: UInt32 = 0
public let kConverterPrimeMethod_Normal: UInt32 = 1
public let kConverterPrimeMethod_None: UInt32 = 2

public let kAudioConverterQuality_Max: UInt32 = 0x7F
public let kAudioConverterQuality_High: UInt32 = 0x60
public let kAudioConverterQuality_Medium: UInt32 = 0x40
public let kAudioConverterQuality_Low: UInt32 = 0x20
public let kAudioConverterQuality_Min: UInt32 = 0

public let kAudioConverterSampleRateConverterComplexity_Linear: UInt32 = 0x6C69_6E65  // 'line'
public let kAudioConverterSampleRateConverterComplexity_Normal: UInt32 = 0x6E6F_726D  // 'norm'
public let kAudioConverterSampleRateConverterComplexity_Mastering: UInt32 = 0x6261_7473  // 'bats'
public let kAudioConverterSampleRateConverterComplexity_MinimumPhase: UInt32 = 0x6D69_6E70  // 'minp'

// MARK: Results

public let kAudio_UnimplementedError: OSStatus = -4
public let kAudio_FileNotFoundError: OSStatus = -43
public let kAudio_ParamError: OSStatus = -50
public let kAudio_MemFullError: OSStatus = -108

public let kAudioConverterErr_FormatNotSupported: OSStatus = 0x666D_743F  // 'fmt?'
public let kAudioConverterErr_OperationNotSupported: OSStatus = 0x6F70_3F3F  // 'op??'
public let kAudioConverterErr_PropertyNotSupported: OSStatus = 0x7072_6F70  // 'prop'
public let kAudioConverterErr_InvalidInputSize: OSStatus = 0x696E_737A  // 'insz'
public let kAudioConverterErr_InvalidOutputSize: OSStatus = 0x6F74_737A  // 'otsz'
public let kAudioConverterErr_UnspecifiedError: OSStatus = 0x7768_6174  // 'what'
public let kAudioConverterErr_BadPropertySizeError: OSStatus = 0x2173_697A  // '!siz'
public let kAudioConverterErr_RequiresPacketDescriptionsError: OSStatus = 0x2170_6B64  // '!pkd'
public let kAudioConverterErr_InputSampleRateOutOfRange: OSStatus = 0x2169_7372  // '!isr'
public let kAudioConverterErr_OutputSampleRateOutOfRange: OSStatus = 0x216F_7372  // '!osr'

public let kAudioCodecUnsupportedFormatError: OSStatus = 0x2164_6174  // '!dat'
public let kAudioCodecBadDataError: OSStatus = 0x6261_6461  // 'bada'
