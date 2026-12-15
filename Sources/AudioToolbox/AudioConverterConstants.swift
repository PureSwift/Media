// The constants of Apple's AudioConverter.h, with its values.

public let kAudioConverterPropertyCalculateInputBufferSize: AudioConverterPropertyID = 0x6369_6273  // 'cibs'
public let kAudioConverterPropertyCalculateOutputBufferSize: AudioConverterPropertyID = 0x636F_6273  // 'cobs'
public let kAudioConverterPropertyInputCodecParameters: AudioConverterPropertyID = 0x6963_6470  // 'icdp'
public let kAudioConverterPropertyOutputCodecParameters: AudioConverterPropertyID = 0x6F63_6470  // 'ocdp'

public let kAudioConverterSampleRateConverterInitialPhase: AudioConverterPropertyID = 0x7372_6370  // 'srcp'

public let kAudioConverterEncodeAdjustableSampleRate: AudioConverterPropertyID = 0x616A_7372  // 'ajsr'

public let kAudioConverterApplicableEncodeBitRates: AudioConverterPropertyID = 0x6165_6272  // 'aebr'
public let kAudioConverterAvailableEncodeBitRates: AudioConverterPropertyID = 0x7665_6272  // 'vebr'
public let kAudioConverterApplicableEncodeSampleRates: AudioConverterPropertyID = 0x6165_7372  // 'aesr'
public let kAudioConverterAvailableEncodeSampleRates: AudioConverterPropertyID = 0x7665_7372  // 'vesr'
public let kAudioConverterAvailableEncodeChannelLayoutTags: AudioConverterPropertyID = 0x6165_636C  // 'aecl'

public let kAudioConverterPropertySettings: AudioConverterPropertyID = 0x6163_7073  // 'acps'
public let kAudioConverterPropertyBitDepthHint: AudioConverterPropertyID = 0x6163_6264  // 'acbd'

public let kAudioConverterPropertyFormatList: AudioConverterPropertyID = 0x666C_7374  // 'flst'
public let kAudioConverterPropertyPerformDownmix: AudioConverterPropertyID = 0x646D_6978  // 'dmix'
public let kAudioConverterPropertyChannelMixMap: AudioConverterPropertyID = 0x6D6D_6170  // 'mmap'

public let kAudioConverterPropertyDithering: AudioConverterPropertyID = 0x6469_7468  // 'dith'
public let kAudioConverterPropertyDitherBitDepth: AudioConverterPropertyID = 0x6462_6974  // 'dbit'

public let kDitherAlgorithm_TPDF: UInt32 = 1
public let kDitherAlgorithm_NoiseShaping: UInt32 = 2

public let kAudioConverterPropertyMaximumInputBufferSize: AudioConverterPropertyID = 0x7869_6273  // 'xibs'
public let kAudioConverterSampleRateConverterAlgorithm: AudioConverterPropertyID = 0x7372_6369  // 'srci'
