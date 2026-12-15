// What Apple's CoreVideo says of each pixel format it names and keeps in plain
// memory. Formats compressed for a GPU aren't here, nor the old indexed and 16-bit
// ones that Apple's names but doesn't describe.

extension PixelFormatRecord {

    static let all: [PixelFormatRecord] = [
        PixelFormatRecord(
            kCVPixelFormatType_128RGBAFloat, bitsPerComponent: 32, contains: [.rgb, .alpha], lacks: [.yCbCr, .grayscale], range: .full, bitmapInfo: 8451, image: true, bitmapContext: true,
            planes: [Plane(bits: 128, black: [0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x80, 0x3F])]),
        PixelFormatRecord(
            kCVPixelFormatType_14Bayer_BGGR, bitsPerComponent: 14, contains: [.senselArray], lacks: [.rgb, .yCbCr, .grayscale, .alpha],
            planes: [Plane(bits: 16)]),
        PixelFormatRecord(
            kCVPixelFormatType_14Bayer_GBRG, bitsPerComponent: 14, contains: [.senselArray], lacks: [.rgb, .yCbCr, .grayscale, .alpha],
            planes: [Plane(bits: 16)]),
        PixelFormatRecord(
            kCVPixelFormatType_14Bayer_GRBG, bitsPerComponent: 14, contains: [.senselArray], lacks: [.rgb, .yCbCr, .grayscale, .alpha],
            planes: [Plane(bits: 16)]),
        PixelFormatRecord(
            kCVPixelFormatType_14Bayer_RGGB, bitsPerComponent: 14, contains: [.senselArray], lacks: [.rgb, .yCbCr, .grayscale, .alpha],
            planes: [Plane(bits: 16)]),
        PixelFormatRecord(
            kCVPixelFormatType_16BE555, bitsPerComponent: 5, contains: [.rgb, .alpha], lacks: [.yCbCr, .grayscale],
            planes: [Plane(bits: 16, black: [0x80, 0x00])]),
        PixelFormatRecord(
            kCVPixelFormatType_16Gray, bitsPerComponent: 16, contains: [.grayscale], lacks: [.rgb, .yCbCr, .alpha], range: .full,
            planes: [Plane(bits: 16)]),
        PixelFormatRecord(
            kCVPixelFormatType_16VersatileBayer, bitsPerComponent: 16, contains: [.senselArray], lacks: [.rgb, .yCbCr, .grayscale, .alpha], range: .full,
            planes: [Plane(bits: 16)]),
        PixelFormatRecord(
            kCVPixelFormatType_24RGB, bitsPerComponent: 8, contains: [.rgb], lacks: [.yCbCr, .grayscale, .alpha], bitmapInfo: 0, image: true, bitmapContext: false,
            planes: [Plane(bits: 24)]),
        PixelFormatRecord(
            kCVPixelFormatType_30RGB, bitsPerComponent: 10, contains: [.rgb], lacks: [.yCbCr, .grayscale, .alpha], range: .full,
            planes: [Plane(bits: 32)]),
        PixelFormatRecord(
            kCVPixelFormatType_30RGBLEPackedWideGamut, bitsPerComponent: 10, contains: [.rgb], lacks: [.yCbCr, .grayscale, .alpha], range: .wide, image: false, bitmapContext: false,
            planes: [Plane(bits: 32, black: [0x80, 0x01, 0x06, 0x18])]),
        PixelFormatRecord(
            kCVPixelFormatType_30RGBLE_8A_BiPlanar, bitsPerComponent: 10, contains: [.rgb, .alpha], lacks: [.yCbCr, .grayscale], range: .wide, image: false, bitmapContext: false, isPlanar: true,
            planes: [Plane(bits: 32), Plane(bits: 8, black: [0xFF])]),
        PixelFormatRecord(
            kCVPixelFormatType_30RGB_r210, bitsPerComponent: 10, contains: [.rgb], lacks: [.yCbCr, .grayscale, .alpha], range: .video,
            planes: [Plane(bits: 32)]),
        PixelFormatRecord(
            kCVPixelFormatType_32ARGB, bitsPerComponent: 8, contains: [.rgb, .alpha], lacks: [.yCbCr, .grayscale], range: .full, bitmapInfo: 16388, image: true, bitmapContext: true,
            planes: [Plane(bits: 32, black: [0xFF, 0x00, 0x00, 0x00])]),
        PixelFormatRecord(
            kCVPixelFormatType_32AlphaGray, bitsPerComponent: 32, contains: [.grayscale, .alpha], lacks: [.rgb, .yCbCr], range: .full,
            planes: [Plane(bits: 32, black: [0xFF, 0xFF, 0x00, 0x00])]),
        PixelFormatRecord(
            kCVPixelFormatType_32BGRA, bitsPerComponent: 8, contains: [.rgb, .alpha], lacks: [.yCbCr, .grayscale], range: .full, bitmapInfo: 8196, image: true, bitmapContext: true,
            planes: [Plane(bits: 32, black: [0x00, 0x00, 0x00, 0xFF])]),
        PixelFormatRecord(
            kCVPixelFormatType_40ARGBLEWideGamut, bitsPerComponent: 10, contains: [.rgb, .alpha], lacks: [.yCbCr, .grayscale], image: false, bitmapContext: false,
            planes: [Plane(bits: 64, black: [0x80, 0x01, 0x80, 0x01, 0x80, 0x01, 0x80, 0x01])]),
        PixelFormatRecord(
            kCVPixelFormatType_40ARGBLEWideGamutPremultiplied, bitsPerComponent: 10, contains: [.rgb, .alpha], lacks: [.yCbCr, .grayscale], range: .wide, image: false, bitmapContext: false,
            planes: [Plane(bits: 64, black: [0x80, 0x01, 0x80, 0x01, 0x80, 0x01, 0x80, 0x01])]),
        PixelFormatRecord(
            kCVPixelFormatType_420YpCbCr10BiPlanarFullRange, bitsPerComponent: 10, contains: [.yCbCr], lacks: [.rgb, .grayscale, .alpha], range: .full, image: false, bitmapContext: false, isPlanar: true,
            planes: [Plane(bits: 16), Plane(bits: 32, horizontal: 2, vertical: 2, black: [0x00, 0x80, 0x00, 0x80])]),
        PixelFormatRecord(
            kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange, bitsPerComponent: 10, contains: [.yCbCr], lacks: [.rgb, .grayscale, .alpha], range: .video, image: false, bitmapContext: false, isPlanar: true,
            planes: [Plane(bits: 16, black: [0x00, 0x10]), Plane(bits: 32, horizontal: 2, vertical: 2, black: [0x00, 0x80, 0x00, 0x80])]),
        PixelFormatRecord(
            kCVPixelFormatType_420YpCbCr8BiPlanarFullRange, bitsPerComponent: 8, contains: [.yCbCr], lacks: [.rgb, .grayscale, .alpha], range: .full, isPlanar: true,
            planes: [Plane(bits: 8, black: [0x00]), Plane(bits: 16, horizontal: 2, vertical: 2, black: [0x80, 0x80])]),
        PixelFormatRecord(
            kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, bitsPerComponent: 8, contains: [.yCbCr], lacks: [.rgb, .grayscale, .alpha], range: .video, isPlanar: true,
            planes: [Plane(bits: 8, black: [0x10]), Plane(bits: 16, horizontal: 2, vertical: 2, black: [0x80, 0x80])]),
        PixelFormatRecord(
            kCVPixelFormatType_420YpCbCr8Planar, bitsPerComponent: 8, contains: [.yCbCr], lacks: [.rgb, .grayscale, .alpha], range: .video, isPlanar: true,
            planes: [Plane(bits: 8, black: [0x10]), Plane(bits: 8, horizontal: 2, vertical: 2, black: [0x80]), Plane(bits: 8, horizontal: 2, vertical: 2, black: [0x80])]),
        PixelFormatRecord(
            kCVPixelFormatType_420YpCbCr8PlanarFullRange, bitsPerComponent: 8, contains: [.yCbCr], lacks: [.rgb, .grayscale, .alpha], range: .full, isPlanar: true,
            planes: [Plane(bits: 8, black: [0x00]), Plane(bits: 8, horizontal: 2, vertical: 2, black: [0x80]), Plane(bits: 8, horizontal: 2, vertical: 2, black: [0x80])]),
        PixelFormatRecord(
            kCVPixelFormatType_420YpCbCr8VideoRange_8A_TriPlanar, bitsPerComponent: 8, contains: [.yCbCr, .alpha], lacks: [.rgb, .grayscale], range: .video, isPlanar: true,
            planes: [Plane(bits: 8, black: [0x10]), Plane(bits: 16, horizontal: 2, vertical: 2, black: [0x80, 0x80]), Plane(bits: 8, black: [0x10])]),
        PixelFormatRecord(
            kCVPixelFormatType_422YpCbCr10, bitsPerComponent: 10, contains: [.yCbCr], lacks: [.rgb, .grayscale, .alpha], range: .video,
            planes: [Plane(bits: 128, blockWidth: 6, blockAlignment: 8, horizontal: 2, vertical: 1, black: [0x00, 0x02, 0x01, 0x20, 0x40, 0x00, 0x08, 0x04, 0x00, 0x02, 0x01, 0x20, 0x40, 0x00, 0x08, 0x04])]),
        PixelFormatRecord(
            kCVPixelFormatType_422YpCbCr10BiPlanarFullRange, bitsPerComponent: 10, contains: [.yCbCr], lacks: [.rgb, .grayscale, .alpha], range: .full, image: false, bitmapContext: false, isPlanar: true,
            planes: [Plane(bits: 16), Plane(bits: 32, horizontal: 2, vertical: 1, black: [0x00, 0x80, 0x00, 0x80])]),
        PixelFormatRecord(
            kCVPixelFormatType_422YpCbCr10BiPlanarVideoRange, bitsPerComponent: 10, contains: [.yCbCr], lacks: [.rgb, .grayscale, .alpha], range: .video, image: false, bitmapContext: false, isPlanar: true,
            planes: [Plane(bits: 16, black: [0x00, 0x10]), Plane(bits: 32, horizontal: 2, vertical: 1, black: [0x00, 0x80, 0x00, 0x80])]),
        PixelFormatRecord(
            kCVPixelFormatType_422YpCbCr16, bitsPerComponent: 16, contains: [.yCbCr], lacks: [.rgb, .grayscale, .alpha], range: .video,
            planes: [Plane(bits: 64, blockWidth: 2, horizontal: 2, vertical: 1, black: [0x00, 0x80, 0x00, 0x10, 0x00, 0x80, 0x00, 0x10])]),
        PixelFormatRecord(
            kCVPixelFormatType_422YpCbCr16BiPlanarVideoRange, bitsPerComponent: 16, contains: [.yCbCr], lacks: [.rgb, .grayscale, .alpha], range: .video, isPlanar: true,
            planes: [Plane(bits: 16, black: [0x00, 0x10]), Plane(bits: 32, horizontal: 2, vertical: 1, black: [0x00, 0x80, 0x00, 0x80])]),
        PixelFormatRecord(
            kCVPixelFormatType_422YpCbCr8, bitsPerComponent: 8, contains: [.yCbCr], lacks: [.rgb, .grayscale, .alpha], range: .video,
            planes: [Plane(bits: 32, blockWidth: 2, horizontal: 2, vertical: 1, black: [0x80, 0x10, 0x80, 0x10])]),
        PixelFormatRecord(
            kCVPixelFormatType_422YpCbCr8BiPlanarFullRange, bitsPerComponent: 8, contains: [.yCbCr], lacks: [.rgb, .grayscale, .alpha], range: .full, isPlanar: true,
            planes: [Plane(bits: 8, black: [0x00]), Plane(bits: 16, horizontal: 2, vertical: 1, black: [0x80, 0x80])]),
        PixelFormatRecord(
            kCVPixelFormatType_422YpCbCr8BiPlanarVideoRange, bitsPerComponent: 8, contains: [.yCbCr], lacks: [.rgb, .grayscale, .alpha], range: .video, isPlanar: true,
            planes: [Plane(bits: 8, black: [0x10]), Plane(bits: 16, horizontal: 2, vertical: 1, black: [0x80, 0x80])]),
        PixelFormatRecord(
            kCVPixelFormatType_422YpCbCr8FullRange, bitsPerComponent: 8, contains: [.yCbCr], lacks: [.rgb, .grayscale, .alpha], range: .full,
            planes: [Plane(bits: 32, blockWidth: 2, horizontal: 2, vertical: 1, black: [0x00, 0x80, 0x00, 0x80])]),
        PixelFormatRecord(
            kCVPixelFormatType_422YpCbCr8_yuvs, bitsPerComponent: 8, contains: [.yCbCr], lacks: [.rgb, .grayscale, .alpha], range: .video,
            planes: [Plane(bits: 32, blockWidth: 2, horizontal: 2, vertical: 1, black: [0x10, 0x80, 0x10, 0x80])]),
        PixelFormatRecord(
            kCVPixelFormatType_422YpCbCr_4A_8BiPlanar, bitsPerComponent: 8, contains: [.yCbCr, .alpha], lacks: [.rgb, .grayscale], range: .video, isPlanar: true, subsampling: 2,
            planes: [Plane(bits: 32, blockWidth: 2, black: [0x80, 0x10, 0x80, 0x10]), Plane(bits: 8, black: [0xFF])]),
        PixelFormatRecord(
            kCVPixelFormatType_4444AYpCbCr16, bitsPerComponent: 16, contains: [.yCbCr, .alpha], lacks: [.rgb, .grayscale], range: .video,
            planes: [Plane(bits: 64, black: [0xFF, 0xFF, 0x00, 0x10, 0x00, 0x80, 0x00, 0x80])]),
        PixelFormatRecord(
            kCVPixelFormatType_4444AYpCbCr8, bitsPerComponent: 8, contains: [.yCbCr, .alpha], lacks: [.rgb, .grayscale], range: .video,
            planes: [Plane(bits: 32, black: [0xFF, 0x10, 0x80, 0x80])]),
        PixelFormatRecord(
            kCVPixelFormatType_4444AYpCbCrFloat, bitsPerComponent: 32, contains: [.yCbCr, .alpha], lacks: [.rgb, .grayscale],
            planes: [Plane(bits: 128, black: [0x00, 0x00, 0x80, 0x3F, 0x00, 0x00, 0x00, 0x00, 0x81, 0x80, 0x00, 0x3F, 0x81, 0x80, 0x00, 0x3F])]),
        PixelFormatRecord(
            kCVPixelFormatType_4444YpCbCrA8, bitsPerComponent: 8, contains: [.yCbCr, .alpha], lacks: [.rgb, .grayscale], range: .video,
            planes: [Plane(bits: 32, black: [0x80, 0x10, 0x80, 0xEB])]),
        PixelFormatRecord(
            kCVPixelFormatType_4444YpCbCrA8R, bitsPerComponent: 8, contains: [.yCbCr, .alpha], lacks: [.rgb, .grayscale],
            planes: [Plane(bits: 32, black: [0xFF, 0x00, 0x80, 0x80])]),
        PixelFormatRecord(
            kCVPixelFormatType_444YpCbCr10, bitsPerComponent: 10, contains: [.yCbCr], lacks: [.rgb, .grayscale, .alpha], range: .video,
            planes: [Plane(bits: 32, black: [0x00, 0x08, 0x04, 0x80])]),
        PixelFormatRecord(
            kCVPixelFormatType_444YpCbCr10BiPlanarFullRange, bitsPerComponent: 10, contains: [.yCbCr], lacks: [.rgb, .grayscale, .alpha], range: .full, image: false, bitmapContext: false, isPlanar: true,
            planes: [Plane(bits: 16), Plane(bits: 32, black: [0x00, 0x80, 0x00, 0x80])]),
        PixelFormatRecord(
            kCVPixelFormatType_444YpCbCr10BiPlanarVideoRange, bitsPerComponent: 10, contains: [.yCbCr], lacks: [.rgb, .grayscale, .alpha], range: .video, image: false, bitmapContext: false, isPlanar: true,
            planes: [Plane(bits: 16, black: [0x00, 0x10]), Plane(bits: 32, black: [0x00, 0x80, 0x00, 0x80])]),
        PixelFormatRecord(
            kCVPixelFormatType_444YpCbCr16BiPlanarVideoRange, bitsPerComponent: 16, contains: [.yCbCr], lacks: [.rgb, .grayscale, .alpha], range: .video, isPlanar: true,
            planes: [Plane(bits: 16, black: [0x00, 0x10]), Plane(bits: 32, black: [0x00, 0x80, 0x00, 0x80])]),
        PixelFormatRecord(
            kCVPixelFormatType_444YpCbCr16VideoRange_16A_TriPlanar, bitsPerComponent: 16, contains: [.yCbCr, .alpha], lacks: [.rgb, .grayscale], range: .video, isPlanar: true,
            planes: [Plane(bits: 16, black: [0x00, 0x10]), Plane(bits: 32, black: [0x00, 0x80, 0x00, 0x80]), Plane(bits: 16, black: [0xFF, 0xFF])]),
        PixelFormatRecord(
            kCVPixelFormatType_444YpCbCr8, bitsPerComponent: 8, contains: [.yCbCr], lacks: [.rgb, .grayscale, .alpha], range: .video,
            planes: [Plane(bits: 24, black: [0x80, 0x10, 0x80])]),
        PixelFormatRecord(
            kCVPixelFormatType_444YpCbCr8BiPlanarFullRange, bitsPerComponent: 8, contains: [.yCbCr], lacks: [.rgb, .grayscale, .alpha], range: .full, isPlanar: true,
            planes: [Plane(bits: 8, black: [0x00]), Plane(bits: 16, black: [0x80, 0x80])]),
        PixelFormatRecord(
            kCVPixelFormatType_444YpCbCr8BiPlanarVideoRange, bitsPerComponent: 8, contains: [.yCbCr], lacks: [.rgb, .grayscale, .alpha], range: .video, isPlanar: true,
            planes: [Plane(bits: 8, black: [0x10]), Plane(bits: 16, black: [0x80, 0x80])]),
        PixelFormatRecord(
            kCVPixelFormatType_48RGB, bitsPerComponent: 16, contains: [.rgb], lacks: [.yCbCr, .grayscale, .alpha], range: .full,
            planes: [Plane(bits: 48)]),
        PixelFormatRecord(
            kCVPixelFormatType_64ARGB, bitsPerComponent: 16, contains: [.rgb, .alpha], lacks: [.yCbCr, .grayscale], range: .full,
            planes: [Plane(bits: 64, black: [0xFF, 0xFF, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00])]),
        PixelFormatRecord(
            kCVPixelFormatType_64RGBAHalf, bitsPerComponent: 16, contains: [.rgb, .alpha], lacks: [.yCbCr, .grayscale], range: .full, image: false, bitmapContext: false,
            planes: [Plane(bits: 64, black: [0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x3C])]),
        PixelFormatRecord(
            kCVPixelFormatType_64RGBALE, bitsPerComponent: 16, contains: [.rgb, .alpha], lacks: [.yCbCr, .grayscale],
            planes: [Plane(bits: 64, black: [0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0xFF, 0xFF])]),
        PixelFormatRecord(
            kCVPixelFormatType_64RGBA_DownscaledProResRAW, bitsPerComponent: 64, contains: [.rgb], lacks: [.yCbCr, .grayscale, .alpha], range: .full,
            planes: [Plane(bits: 64, black: [0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0xFF, 0xFF])]),
        PixelFormatRecord(
            kCVPixelFormatType_8IndexedGray_WhiteIsZero, bitsPerComponent: 8, contains: [.grayscale], lacks: [.rgb, .yCbCr, .alpha],
            planes: [Plane(bits: 8, black: [0xFF])]),
        PixelFormatRecord(
            kCVPixelFormatType_96VersatileBayerPacked12, bitsPerComponent: 12, contains: [.senselArray], lacks: [.rgb, .yCbCr, .grayscale, .alpha],
            planes: [Plane(bits: 96, blockWidth: 8)]),
        PixelFormatRecord(
            kCVPixelFormatType_ARGB2101010LEPacked, bitsPerComponent: 10, contains: [.rgb, .alpha], lacks: [.yCbCr, .grayscale], range: .full, image: false, bitmapContext: false,
            planes: [Plane(bits: 32, black: [0x00, 0x00, 0x00, 0xC0])]),
        PixelFormatRecord(
            kCVPixelFormatType_DepthFloat16, bitsPerComponent: 16, contains: [], lacks: [.rgb, .yCbCr, .grayscale, .alpha], range: .full, image: false, bitmapContext: false,
            planes: [Plane(bits: 16)]),
        PixelFormatRecord(
            kCVPixelFormatType_DepthFloat32, bitsPerComponent: 32, contains: [], lacks: [.rgb, .yCbCr, .grayscale, .alpha], range: .full, image: false, bitmapContext: false,
            planes: [Plane(bits: 32)]),
        PixelFormatRecord(
            kCVPixelFormatType_DisparityFloat16, bitsPerComponent: 16, contains: [], lacks: [.rgb, .yCbCr, .grayscale, .alpha], range: .full, image: false, bitmapContext: false,
            planes: [Plane(bits: 16)]),
        PixelFormatRecord(
            kCVPixelFormatType_DisparityFloat32, bitsPerComponent: 32, contains: [], lacks: [.rgb, .yCbCr, .grayscale, .alpha], range: .full, image: false, bitmapContext: false,
            planes: [Plane(bits: 32)]),
        PixelFormatRecord(
            kCVPixelFormatType_OneComponent10, bitsPerComponent: 10, contains: [.grayscale], lacks: [.rgb, .yCbCr, .alpha], range: .full, image: false, bitmapContext: false,
            planes: [Plane(bits: 16)]),
        PixelFormatRecord(
            kCVPixelFormatType_OneComponent12, bitsPerComponent: 12, contains: [.grayscale], lacks: [.rgb, .yCbCr, .alpha], range: .full, image: false, bitmapContext: false,
            planes: [Plane(bits: 16)]),
        PixelFormatRecord(
            kCVPixelFormatType_OneComponent16, bitsPerComponent: 16, contains: [.grayscale], lacks: [.rgb, .yCbCr, .alpha], range: .full, bitmapInfo: 0, image: true, bitmapContext: true,
            planes: [Plane(bits: 16)]),
        PixelFormatRecord(
            kCVPixelFormatType_OneComponent16Half, bitsPerComponent: 16, contains: [.grayscale], lacks: [.rgb, .yCbCr, .alpha], range: .full, image: false, bitmapContext: false,
            planes: [Plane(bits: 16)]),
        PixelFormatRecord(
            kCVPixelFormatType_OneComponent32Float, bitsPerComponent: 32, contains: [.grayscale], lacks: [.rgb, .yCbCr, .alpha], range: .full, bitmapInfo: 256, image: true, bitmapContext: true,
            planes: [Plane(bits: 32)]),
        PixelFormatRecord(
            kCVPixelFormatType_OneComponent8, bitsPerComponent: 8, contains: [.grayscale], lacks: [.rgb, .yCbCr, .alpha], range: .full, bitmapInfo: 0, image: true, bitmapContext: true,
            planes: [Plane(bits: 8)]),
        PixelFormatRecord(
            kCVPixelFormatType_TwoComponent16, bitsPerComponent: 16, contains: [], lacks: [.rgb, .yCbCr, .grayscale, .alpha],
            planes: [Plane(bits: 32)]),
        PixelFormatRecord(
            kCVPixelFormatType_TwoComponent16Half, bitsPerComponent: 16, contains: [], lacks: [.rgb, .yCbCr, .grayscale, .alpha], image: false, bitmapContext: false,
            planes: [Plane(bits: 32)]),
        PixelFormatRecord(
            kCVPixelFormatType_TwoComponent32Float, bitsPerComponent: 32, contains: [], lacks: [.rgb, .yCbCr, .grayscale, .alpha], image: false, bitmapContext: false,
            planes: [Plane(bits: 64)]),
        PixelFormatRecord(
            kCVPixelFormatType_TwoComponent8, bitsPerComponent: 8, contains: [], lacks: [.rgb, .yCbCr, .grayscale, .alpha],
            planes: [Plane(bits: 16)]),
    ]
}
