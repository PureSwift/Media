// The constants of Apple's CVPixelBuffer.h, with its values.

public let kCVPixelFormatType_1Monochrome: OSType = 1
public let kCVPixelFormatType_2Indexed: OSType = 2
public let kCVPixelFormatType_4Indexed: OSType = 4
public let kCVPixelFormatType_8Indexed: OSType = 8
public let kCVPixelFormatType_1IndexedGray_WhiteIsZero: OSType = 33
public let kCVPixelFormatType_2IndexedGray_WhiteIsZero: OSType = 34
public let kCVPixelFormatType_4IndexedGray_WhiteIsZero: OSType = 36
public let kCVPixelFormatType_8IndexedGray_WhiteIsZero: OSType = 40
public let kCVPixelFormatType_16BE555: OSType = 16
public let kCVPixelFormatType_16LE555: OSType = 0x4C35_3535  // 'L555'
public let kCVPixelFormatType_16LE5551: OSType = 0x3535_3531  // '5551'
public let kCVPixelFormatType_16BE565: OSType = 0x4235_3635  // 'B565'
public let kCVPixelFormatType_16LE565: OSType = 0x4C35_3635  // 'L565'
public let kCVPixelFormatType_24BGR: OSType = 0x3234_4247  // '24BG'
public let kCVPixelFormatType_64ARGB: OSType = 0x6236_3461  // 'b64a'
public let kCVPixelFormatType_64RGBALE: OSType = 0x6C36_3472  // 'l64r'
public let kCVPixelFormatType_48RGB: OSType = 0x6234_3872  // 'b48r'
public let kCVPixelFormatType_32AlphaGray: OSType = 0x6233_3261  // 'b32a'
public let kCVPixelFormatType_16Gray: OSType = 0x6231_3667  // 'b16g'
public let kCVPixelFormatType_30RGB: OSType = 0x5231_306B  // 'R10k'
public let kCVPixelFormatType_30RGB_r210: OSType = 0x7232_3130  // 'r210'
public let kCVPixelFormatType_4444YpCbCrA8: OSType = 0x7634_3038  // 'v408'
public let kCVPixelFormatType_4444YpCbCrA8R: OSType = 0x7234_3038  // 'r408'
public let kCVPixelFormatType_4444AYpCbCr8: OSType = 0x7934_3038  // 'y408'
public let kCVPixelFormatType_4444AYpCbCr16: OSType = 0x7934_3136  // 'y416'
public let kCVPixelFormatType_4444AYpCbCrFloat: OSType = 0x7234_666C  // 'r4fl'
public let kCVPixelFormatType_444YpCbCr8: OSType = 0x7633_3038  // 'v308'
public let kCVPixelFormatType_422YpCbCr16: OSType = 0x7632_3136  // 'v216'
public let kCVPixelFormatType_422YpCbCr10: OSType = 0x7632_3130  // 'v210'
public let kCVPixelFormatType_444YpCbCr10: OSType = 0x7634_3130  // 'v410'
public let kCVPixelFormatType_422YpCbCr_4A_8BiPlanar: OSType = 0x6132_7679  // 'a2vy'
public let kCVPixelFormatType_422YpCbCr8BiPlanarVideoRange: OSType = 0x3432_3276  // '422v'
public let kCVPixelFormatType_422YpCbCr8BiPlanarFullRange: OSType = 0x3432_3266  // '422f'
public let kCVPixelFormatType_444YpCbCr8BiPlanarVideoRange: OSType = 0x3434_3476  // '444v'
public let kCVPixelFormatType_444YpCbCr8BiPlanarFullRange: OSType = 0x3434_3466  // '444f'
public let kCVPixelFormatType_422YpCbCr8_yuvs: OSType = 0x7975_7673  // 'yuvs'
public let kCVPixelFormatType_422YpCbCr8FullRange: OSType = 0x7975_7666  // 'yuvf'
public let kCVPixelFormatType_TwoComponent8: OSType = 0x3243_3038  // '2C08'
public let kCVPixelFormatType_30RGBLEPackedWideGamut: OSType = 0x7733_3072  // 'w30r'
public let kCVPixelFormatType_ARGB2101010LEPacked: OSType = 0x6C31_3072  // 'l10r'
public let kCVPixelFormatType_40ARGBLEWideGamut: OSType = 0x7734_3061  // 'w40a'
public let kCVPixelFormatType_40ARGBLEWideGamutPremultiplied: OSType = 0x7734_306D  // 'w40m'
public let kCVPixelFormatType_OneComponent10: OSType = 0x4C30_3130  // 'L010'
public let kCVPixelFormatType_OneComponent12: OSType = 0x4C30_3132  // 'L012'
public let kCVPixelFormatType_OneComponent16: OSType = 0x4C30_3136  // 'L016'
public let kCVPixelFormatType_TwoComponent16: OSType = 0x3243_3136  // '2C16'
public let kCVPixelFormatType_OneComponent16Half: OSType = 0x4C30_3068  // 'L00h'
public let kCVPixelFormatType_OneComponent32Float: OSType = 0x4C30_3066  // 'L00f'
public let kCVPixelFormatType_TwoComponent16Half: OSType = 0x3243_3068  // '2C0h'
public let kCVPixelFormatType_TwoComponent32Float: OSType = 0x3243_3066  // '2C0f'
public let kCVPixelFormatType_64RGBAHalf: OSType = 0x5247_6841  // 'RGhA'
public let kCVPixelFormatType_128RGBAFloat: OSType = 0x5247_6641  // 'RGfA'
public let kCVPixelFormatType_14Bayer_GRBG: OSType = 0x6772_6234  // 'grb4'
public let kCVPixelFormatType_14Bayer_RGGB: OSType = 0x7267_6734  // 'rgg4'
public let kCVPixelFormatType_14Bayer_BGGR: OSType = 0x6267_6734  // 'bgg4'
public let kCVPixelFormatType_14Bayer_GBRG: OSType = 0x6762_7234  // 'gbr4'
public let kCVPixelFormatType_DisparityFloat16: OSType = 0x6864_6973  // 'hdis'
public let kCVPixelFormatType_DisparityFloat32: OSType = 0x6664_6973  // 'fdis'
public let kCVPixelFormatType_DepthFloat16: OSType = 0x6864_6570  // 'hdep'
public let kCVPixelFormatType_DepthFloat32: OSType = 0x6664_6570  // 'fdep'
public let kCVPixelFormatType_422YpCbCr10BiPlanarVideoRange: OSType = 0x7834_3232  // 'x422'
public let kCVPixelFormatType_444YpCbCr10BiPlanarVideoRange: OSType = 0x7834_3434  // 'x444'
public let kCVPixelFormatType_422YpCbCr10BiPlanarFullRange: OSType = 0x7866_3232  // 'xf22'
public let kCVPixelFormatType_444YpCbCr10BiPlanarFullRange: OSType = 0x7866_3434  // 'xf44'
public let kCVPixelFormatType_420YpCbCr8VideoRange_8A_TriPlanar: OSType = 0x7630_6138  // 'v0a8'
public let kCVPixelFormatType_16VersatileBayer: OSType = 0x6270_3136  // 'bp16'
public let kCVPixelFormatType_96VersatileBayerPacked12: OSType = 0x6274_7032  // 'btp2'
public let kCVPixelFormatType_64RGBA_DownscaledProResRAW: OSType = 0x6270_3634  // 'bp64'
public let kCVPixelFormatType_422YpCbCr16BiPlanarVideoRange: OSType = 0x7376_3232  // 'sv22'
public let kCVPixelFormatType_444YpCbCr16BiPlanarVideoRange: OSType = 0x7376_3434  // 'sv44'
public let kCVPixelFormatType_444YpCbCr16VideoRange_16A_TriPlanar: OSType = 0x7334_6173  // 's4as'
public let kCVPixelFormatType_30RGBLE_8A_BiPlanar: OSType = 0x6233_6138  // 'b3a8'

public let kCVPixelFormatType_Lossless_32BGRA: OSType = 0x2642_4741  // '&BGA'
public let kCVPixelFormatType_Lossless_64RGBAHalf: OSType = 0x2652_6841  // '&RhA'
public let kCVPixelFormatType_Lossless_420YpCbCr8BiPlanarVideoRange: OSType = 0x2638_7630  // '&8v0'
public let kCVPixelFormatType_Lossless_420YpCbCr8BiPlanarFullRange: OSType = 0x2638_6630  // '&8f0'
public let kCVPixelFormatType_Lossless_420YpCbCr10PackedBiPlanarVideoRange: OSType = 0x2678_7630  // '&xv0'
public let kCVPixelFormatType_Lossless_422YpCbCr10PackedBiPlanarVideoRange: OSType = 0x2678_7632  // '&xv2'
public let kCVPixelFormatType_Lossless_420YpCbCr10PackedBiPlanarFullRange: OSType = 0x2678_6630  // '&xf0'
public let kCVPixelFormatType_Lossless_30RGBLE_8A_BiPlanar: OSType = 0x2662_3338  // '&b38'
public let kCVPixelFormatType_Lossless_30RGBLEPackedWideGamut: OSType = 0x2677_3372  // '&w3r'

public let kCVPixelFormatType_Lossy_32BGRA: OSType = 0x2D42_4741  // '-BGA'
public let kCVPixelFormatType_Lossy_420YpCbCr8BiPlanarVideoRange: OSType = 0x2D38_7630  // '-8v0'
public let kCVPixelFormatType_Lossy_420YpCbCr8BiPlanarFullRange: OSType = 0x2D38_6630  // '-8f0'
public let kCVPixelFormatType_Lossy_420YpCbCr10PackedBiPlanarVideoRange: OSType = 0x2D78_7630  // '-xv0'
public let kCVPixelFormatType_Lossy_422YpCbCr10PackedBiPlanarVideoRange: OSType = 0x2D78_7632  // '-xv2'

public nonisolated(unsafe) let kCVPixelBufferMemoryAllocatorKey: CFString = "MemoryAllocator"
public nonisolated(unsafe) let kCVPixelBufferExtendedPixelsLeftKey: CFString = "ExtendedPixelsLeft"
public nonisolated(unsafe) let kCVPixelBufferExtendedPixelsTopKey: CFString = "ExtendedPixelsTop"
public nonisolated(unsafe) let kCVPixelBufferExtendedPixelsRightKey: CFString = "ExtendedPixelsRight"
public nonisolated(unsafe) let kCVPixelBufferExtendedPixelsBottomKey: CFString = "ExtendedPixelsBottom"
public nonisolated(unsafe) let kCVPixelBufferPlaneAlignmentKey: CFString = "PlaneAlignment"
public nonisolated(unsafe) let kCVPixelBufferOpenGLTextureCacheCompatibilityKey: CFString = "OpenGLTextureCacheCompatibility"
public nonisolated(unsafe) let kCVPixelBufferVersatileBayerKey_BayerPattern: CFString = "ProResRAW_BayerPattern"

public let kCVVersatileBayer_BayerPattern_RGGB: Int = 0
public let kCVVersatileBayer_BayerPattern_GRBG: Int = 1
public let kCVVersatileBayer_BayerPattern_GBRG: Int = 2
public let kCVVersatileBayer_BayerPattern_BGGR: Int = 3
public nonisolated(unsafe) let kCVPixelBufferProResRAWKey_SenselSitingOffsets: CFString = "ProResRAW_SenselSitingOffsets"

public nonisolated(unsafe) let kCVPixelBufferProResRAWKey_BlackLevel: CFString = "ProResRAW_BlackLevel"

public nonisolated(unsafe) let kCVPixelBufferProResRAWKey_WhiteLevel: CFString = "ProResRAW_WhiteLevel"

public nonisolated(unsafe) let kCVPixelBufferProResRAWKey_WhiteBalanceCCT: CFString = "ProResRAW_WhiteBalanceCCT"

public nonisolated(unsafe) let kCVPixelBufferProResRAWKey_WhiteBalanceRedFactor: CFString = "ProResRAW_WhiteBalanceRedFactor"

public nonisolated(unsafe) let kCVPixelBufferProResRAWKey_WhiteBalanceBlueFactor: CFString = "ProResRAW_WhiteBalanceBlueFactor"

public nonisolated(unsafe) let kCVPixelBufferProResRAWKey_ColorMatrix: CFString = "ProResRAW_ColorMatrix"

public nonisolated(unsafe) let kCVPixelBufferProResRAWKey_GainFactor: CFString = "ProResRAW_GainFactor"

public nonisolated(unsafe) let kCVPixelBufferProResRAWKey_RecommendedCrop: CFString = "ProResRAW_RecommendedCrop"

public nonisolated(unsafe) let kCVPixelBufferProResRAWKey_MetadataExtension: CFString = "ProResRAW_MetadataExtension"

public nonisolated(unsafe) let kCVPixelBufferIOSurfacePurgeableKey: CFString = "IOSurfacePurgeable"
