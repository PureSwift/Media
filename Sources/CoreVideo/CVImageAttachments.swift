// The values attached to pictures, and their keys.

/// A size in pixels.
public struct CVImageSize: Hashable, Sendable {

    public var width: Int

    public var height: Int

    public init(width: Int, height: Int) {
        self.width = width
        self.height = height
    }

    public init(_ size: CGSize, rounded rule: FloatingPointRoundingRule = .down) {
        self.init(width: Int(size.width.rounded(rule)), height: Int(size.height.rounded(rule)))
    }

    public static let zero = CVImageSize(width: 0, height: 0)
}

extension CGSize {

    public init(_ size: CVImageSize) {
        self.init(width: size.width, height: size.height)
    }
}

/// Where a picture's first row is.
public enum CVImageBufferOriginPosition: Hashable, Sendable {
    case topLeft
    case bottomLeft
}

/// The part of a picture that shows, and how far its center is from the
/// picture's.
public struct CVImageCleanAperture: Hashable, Sendable, CVAttachmentValueRepresentable {

    public var width: Float
    public var height: Float
    public var horizontalOffset: Float
    public var verticalOffset: Float

    public init(width: Float, height: Float, horizontalOffset: Float, verticalOffset: Float) {
        self.width = width
        self.height = height
        self.horizontalOffset = horizontalOffset
        self.verticalOffset = verticalOffset
    }

    public static func makeFromRawAttachmentValue(_ repr: CVAttachmentRawValue) -> CVImageCleanAperture? {
        guard let width = repr["Width", as: Float.self], let height = repr["Height", as: Float.self],
            let horizontalOffset = repr["HorizontalOffset", as: Float.self], let verticalOffset = repr["VerticalOffset", as: Float.self]
        else { return nil }
        return CVImageCleanAperture(width: width, height: height, horizontalOffset: horizontalOffset, verticalOffset: verticalOffset)
    }

    public var rawAttachmentValueRepresentation: CVAttachmentRawValue {
        ["Width": width, "Height": height, "HorizontalOffset": horizontalOffset, "VerticalOffset": verticalOffset]
    }
}

/// The shape of a picture's pixels: their width to their height.
public struct CVImagePixelAspectRatio: Hashable, Sendable, CVAttachmentValueRepresentable {

    public var horizontalSpacing: Float
    public var verticalSpacing: Float

    public init(horizontalSpacing: Float, verticalSpacing: Float) {
        self.horizontalSpacing = horizontalSpacing
        self.verticalSpacing = verticalSpacing
    }

    public static func makeFromRawAttachmentValue(_ repr: CVAttachmentRawValue) -> CVImagePixelAspectRatio? {
        guard let horizontal = repr["HorizontalSpacing", as: Float.self], let vertical = repr["VerticalSpacing", as: Float.self] else { return nil }
        return CVImagePixelAspectRatio(horizontalSpacing: horizontal, verticalSpacing: vertical)
    }

    public var rawAttachmentValueRepresentation: CVAttachmentRawValue {
        ["HorizontalSpacing": horizontalSpacing, "VerticalSpacing": verticalSpacing]
    }
}

/// The order of an interlaced picture's fields.
public enum CVImageFieldDetail: String, Sendable, Hashable, CVAttachmentValueRepresentable {
    case temporalTopFirst = "TemporalTopFirst"
    case temporalBottomFirst = "TemporalBottomFirst"
    case spatialFirstLineEarly = "SpatialFirstLineEarly"
    case spatialFirstLineLate = "SpatialFirstLineLate"
}

public enum CVImageYCbCrMatrix: String, Sendable, Hashable, CVAttachmentValueRepresentable {
    case smpte_240M_1995 = "SMPTE_240M_1995"
    case itu_R_709_2 = "ITU_R_709_2"
    case itu_R_601_4 = "ITU_R_601_4"
    case itu_R_2020 = "ITU_R_2020"
}

public enum CVImageColorPrimaries: String, Sendable, Hashable, CVAttachmentValueRepresentable {
    case itu_R_709_2 = "ITU_R_709_2"
    case ebu_3213 = "EBU_3213"
    case smpte_C = "SMPTE_C"
    case p22 = "P22"
    case dci_P3 = "DCI_P3"
    case p3_D65 = "P3_D65"
    case itu_R_2020 = "ITU_R_2020"
}

public enum CVImageTransferFunction: String, Sendable, Hashable, CVAttachmentValueRepresentable {
    case linear = "Linear"
    case sRGB = "IEC_sRGB"
    case useGamma = "UseGamma"
    case smpte_240M_1995 = "SMPTE_240M_1995"
    case smpte_ST_428_1 = "SMPTE_ST_428_1"
    case smpte_ST_2084_PQ = "SMPTE_ST_2084_PQ"
    case itu_R_709_2 = "ITU_R_709_2"
    case itu_R_2020 = "ITU_R_2020"
    case itu_R_2100_HLG = "ITU_R_2100_HLG"
}

public enum CVImageAlphaChannelMode: String, Sendable, Hashable, CVAttachmentValueRepresentable {
    case straightAlpha = "StraightAlpha"
    case premultipliedAlpha = "PremultipliedAlpha"
}

public enum CVImageLogTransferFunction: String, Sendable, Hashable, CVAttachmentValueRepresentable {
    case appleLog = "com.apple.rec2020.apple-log"
    case appleLog2 = "com.apple.apple-wide-gamut.apple-log"
}

/// Where a picture's chroma samples are among its luma's, and how many.
public struct CVImageChromaField: Sendable, CVAttachmentValueRepresentable {

    public enum SampleLocation: String, Sendable, Hashable, CVAttachmentValueRepresentable {
        case left = "Left"
        case center = "Center"
        case topLeft = "TopLeft"
        case top = "Top"
        case bottomLeft = "BottomLeft"
        case bottom = "Bottom"
        case dv420 = "DV 4:2:0"
    }

    public enum FieldLocation: Sendable, CVAttachmentValueRepresentable {

        case progressive(SampleLocation)
        case interlaced(top: SampleLocation, bottom: SampleLocation)

        public static func makeFromRawAttachmentValue(_ repr: CVAttachmentRawValue) -> FieldLocation? {
            guard let top = repr[kCVImageBufferChromaLocationTopFieldKey as String, as: SampleLocation.self] else { return nil }
            guard repr[kCVImageBufferFieldCountKey as String, as: Int.self] == 2 else { return .progressive(top) }
            return .interlaced(top: top, bottom: repr[kCVImageBufferChromaLocationBottomFieldKey as String, as: SampleLocation.self] ?? top)
        }

        public var rawAttachmentValueRepresentation: CVAttachmentRawValue {
            switch self {
            case .progressive(let location):
                [kCVImageBufferFieldCountKey as String: 1, kCVImageBufferChromaLocationTopFieldKey as String: location]
            case .interlaced(let top, let bottom):
                [
                    kCVImageBufferFieldCountKey as String: 2, kCVImageBufferChromaLocationTopFieldKey as String: top,
                    kCVImageBufferChromaLocationBottomFieldKey as String: bottom,
                ]
            }
        }
    }

    public enum ChromaSubsampling: String, Sendable, Hashable, CVAttachmentValueRepresentable {
        case `4:2:0` = "4:2:0"
        case `4:2:2` = "4:2:2"
        case `4:1:1` = "4:1:1"
    }

    public var fieldLocation: FieldLocation

    public var subsampling: ChromaSubsampling

    public init(fieldLocation: FieldLocation, subsampling: ChromaSubsampling) {
        self.fieldLocation = fieldLocation
        self.subsampling = subsampling
    }

    public static func makeFromRawAttachmentValue(_ repr: CVAttachmentRawValue) -> CVImageChromaField? {
        guard let location = FieldLocation.makeFromRawAttachmentValue(repr),
            let subsampling = repr[kCVImageBufferChromaSubsamplingKey as String, as: ChromaSubsampling.self]
        else { return nil }
        return CVImageChromaField(fieldLocation: location, subsampling: subsampling)
    }

    public var rawAttachmentValueRepresentation: CVAttachmentRawValue {
        var value = fieldLocation.rawAttachmentValueRepresentation
        value[kCVImageBufferChromaSubsamplingKey as String] = subsampling
        return value
    }
}

/// The part of a picture to show, in a raster's pixels.
public struct CVImageDisplayMaskRectangle: Hashable, Sendable, CVAttachmentValueRepresentable {

    public var left: UInt16
    public var top: UInt16
    public var width: UInt16
    public var height: UInt16
    public var referenceRasterWidth: UInt16
    public var referenceRasterHeight: UInt16

    public init(left: UInt16, top: UInt16, width: UInt16, height: UInt16, referenceRasterWidth: UInt16, referenceRasterHeight: UInt16) {
        self.left = left
        self.top = top
        self.width = width
        self.height = height
        self.referenceRasterWidth = referenceRasterWidth
        self.referenceRasterHeight = referenceRasterHeight
    }

    public static func makeFromRawAttachmentValue(_ repr: CVAttachmentRawValue) -> CVImageDisplayMaskRectangle? {
        func number(_ key: CFString) -> UInt16? { repr[key as String] }
        guard let left = number(kCVImageBufferDisplayMaskRectangle_RectangleLeftKey), let top = number(kCVImageBufferDisplayMaskRectangle_RectangleTopKey),
            let width = number(kCVImageBufferDisplayMaskRectangle_RectangleWidthKey), let height = number(kCVImageBufferDisplayMaskRectangle_RectangleHeightKey),
            let rasterWidth = number(kCVImageBufferDisplayMaskRectangle_ReferenceRasterWidthKey),
            let rasterHeight = number(kCVImageBufferDisplayMaskRectangle_ReferenceRasterHeightKey)
        else { return nil }
        return CVImageDisplayMaskRectangle(
            left: left, top: top, width: width, height: height, referenceRasterWidth: rasterWidth, referenceRasterHeight: rasterHeight)
    }

    public var rawAttachmentValueRepresentation: CVAttachmentRawValue {
        [
            kCVImageBufferDisplayMaskRectangle_RectangleLeftKey as String: left, kCVImageBufferDisplayMaskRectangle_RectangleTopKey as String: top,
            kCVImageBufferDisplayMaskRectangle_RectangleWidthKey as String: width, kCVImageBufferDisplayMaskRectangle_RectangleHeightKey as String: height,
            kCVImageBufferDisplayMaskRectangle_ReferenceRasterWidthKey as String: referenceRasterWidth,
            kCVImageBufferDisplayMaskRectangle_ReferenceRasterHeightKey as String: referenceRasterHeight,
        ]
    }
}

/// The part of one eye's picture to show, with the lines of its left and
/// right edges.
public struct CVImageStereoDisplayMaskRectangle: Hashable, Sendable, CVAttachmentValueRepresentable {

    public struct EdgePoint: Hashable, Sendable {

        public var x: UInt16

        public var y: UInt16

        public init(x: UInt16, y: UInt16) {
            self.x = x
            self.y = y
        }
    }

    public var maskRectangle: CVImageDisplayMaskRectangle
    public var leftEdgePoints: [EdgePoint]
    public var rightEdgePoints: [EdgePoint]

    public init(maskRectangle: CVImageDisplayMaskRectangle, leftEdgePoints: [EdgePoint], rightEdgePoints: [EdgePoint]) {
        self.maskRectangle = maskRectangle
        self.leftEdgePoints = leftEdgePoints
        self.rightEdgePoints = rightEdgePoints
    }

    public static func makeFromRawAttachmentValue(_ repr: CVAttachmentRawValue) -> CVImageStereoDisplayMaskRectangle? {
        // Points are their x and y in turn.
        func points(_ key: CFString) -> [EdgePoint]? {
            guard let numbers = repr[key as String, as: [UInt16].self], numbers.count % 2 == 0 else { return nil }
            return stride(from: 0, to: numbers.count, by: 2).map { EdgePoint(x: numbers[$0], y: numbers[$0 + 1]) }
        }
        guard let mask = CVImageDisplayMaskRectangle.makeFromRawAttachmentValue(repr), let left = points(kCVImageBufferDisplayMaskRectangle_LeftEdgePointsKey),
            let right = points(kCVImageBufferDisplayMaskRectangle_RightEdgePointsKey)
        else { return nil }
        return CVImageStereoDisplayMaskRectangle(maskRectangle: mask, leftEdgePoints: left, rightEdgePoints: right)
    }

    public var rawAttachmentValueRepresentation: CVAttachmentRawValue {
        var value = maskRectangle.rawAttachmentValueRepresentation
        value[kCVImageBufferDisplayMaskRectangle_LeftEdgePointsKey as String] = leftEdgePoints.flatMap { [$0.x, $0.y] }
        value[kCVImageBufferDisplayMaskRectangle_RightEdgePointsKey as String] = rightEdgePoints.flatMap { [$0.x, $0.y] }
        return value
    }
}

// MARK: - Sensors' pictures

/// Which colors a sensor's first two pixels of its first two rows are.
public enum CVSenselArrayPattern: Int, Sendable, Hashable, CVAttachmentValueRepresentable {
    case bayerRGGB
    case bayerGRBG
    case bayerGBRG
    case bayerBGGR
}

/// Numbers one after another, as a ProRes RAW attachment holds them.
private func floats(_ data: Data, _ count: Int) -> [Float]? {
    guard data.count == count * 4 else { return nil }
    return data.withUnsafeBytes { bytes in (0..<count).map { bytes.loadUnaligned(fromByteOffset: $0 * 4, as: Float.self) } }
}

private func data(_ floats: [Float]) -> Data {
    floats.withUnsafeBytes { Data($0) }
}

/// How far each color's sensels are from where its pixels are to be.
public struct CVSenselSitingOffsets: RawRepresentable, Sendable, Hashable, CVAttachmentValueRepresentable {

    public struct Offset: Hashable, Sendable {

        public var horizontal: Float32

        public var vertical: Float32

        public init(horizontal: Float32, vertical: Float32) {
            self.horizontal = horizontal
            self.vertical = vertical
        }

        public static let zero = Offset(horizontal: 0, vertical: 0)
    }

    public var red: Offset
    public var green: Offset
    public var blue: Offset
    public var alpha: Offset

    public init(red: Offset, green: Offset, blue: Offset, alpha: Offset) {
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
    }

    public static let zero = CVSenselSitingOffsets(red: .zero, green: .zero, blue: .zero, alpha: .zero)

    public init?(rawValue: Data) {
        guard let numbers = floats(rawValue, 8) else { return nil }
        let offsets = (0..<4).map { Offset(horizontal: numbers[$0 * 2], vertical: numbers[$0 * 2 + 1]) }
        self.init(red: offsets[0], green: offsets[1], blue: offsets[2], alpha: offsets[3])
    }

    public var rawValue: Data {
        data([red, green, blue, alpha].flatMap { [$0.horizontal, $0.vertical] })
    }
}

/// What a ProRes RAW picture's sensels need to be made a picture to see.
public struct CVProResRawMetadata: Sendable, CVAttachmentValueRepresentable {

    public struct RecommendedCrop: RawRepresentable, Sendable, Hashable, CVAttachmentValueRepresentable {

        public var pixelsToDiscardAtStartOfEachRow: Float32
        public var pixelsToDiscardAtEndOfEachRow: Float32
        public var rowsOfPixelsToDiscardAtTop: Float32
        public var rowsOfPixelsToDiscardAtBottom: Float32

        public init(
            pixelsToDiscardAtStartOfEachRow: Float32, pixelsToDiscardAtEndOfEachRow: Float32, rowsOfPixelsToDiscardAtTop: Float32,
            rowsOfPixelsToDiscardAtBottom: Float32
        ) {
            self.pixelsToDiscardAtStartOfEachRow = pixelsToDiscardAtStartOfEachRow
            self.pixelsToDiscardAtEndOfEachRow = pixelsToDiscardAtEndOfEachRow
            self.rowsOfPixelsToDiscardAtTop = rowsOfPixelsToDiscardAtTop
            self.rowsOfPixelsToDiscardAtBottom = rowsOfPixelsToDiscardAtBottom
        }

        public static let zero = RecommendedCrop(
            pixelsToDiscardAtStartOfEachRow: 0, pixelsToDiscardAtEndOfEachRow: 0, rowsOfPixelsToDiscardAtTop: 0, rowsOfPixelsToDiscardAtBottom: 0)

        public init?(rawValue: Data) {
            guard let numbers = floats(rawValue, 4) else { return nil }
            self.init(
                pixelsToDiscardAtStartOfEachRow: numbers[0], pixelsToDiscardAtEndOfEachRow: numbers[1], rowsOfPixelsToDiscardAtTop: numbers[2],
                rowsOfPixelsToDiscardAtBottom: numbers[3])
        }

        public var rawValue: Data {
            data([pixelsToDiscardAtStartOfEachRow, pixelsToDiscardAtEndOfEachRow, rowsOfPixelsToDiscardAtTop, rowsOfPixelsToDiscardAtBottom])
        }
    }

    public var senselSitingOffsets: CVSenselSitingOffsets
    public var blackLevel: Int32
    public var whiteLevel: Int32
    public var whiteBalanceCCT: Float32?
    public var whiteBalanceRedFactor: Float32
    public var whiteBalanceBlueFactor: Float32
    public var colorMatrix: InlineArray<9, Float32>
    public var gainFactor: Float32
    public var recommendedCrop: RecommendedCrop
    public var extensions: Data?

    public init(
        senselSitingOffsets: CVSenselSitingOffsets = .zero, blackLevel: Int32, whiteLevel: Int32, whiteBalanceCCT: Float32? = nil,
        whiteBalanceRedFactor: Float32, whiteBalanceBlueFactor: Float32, colorMatrix: InlineArray<9, Float32>, gainFactor: Float32,
        recommendedCrop: RecommendedCrop = .zero, extensions: Data? = nil
    ) {
        self.senselSitingOffsets = senselSitingOffsets
        self.blackLevel = blackLevel
        self.whiteLevel = whiteLevel
        self.whiteBalanceCCT = whiteBalanceCCT
        self.whiteBalanceRedFactor = whiteBalanceRedFactor
        self.whiteBalanceBlueFactor = whiteBalanceBlueFactor
        self.colorMatrix = colorMatrix
        self.gainFactor = gainFactor
        self.recommendedCrop = recommendedCrop
        self.extensions = extensions
    }

    public static func makeFromRawAttachmentValue(_ repr: CVAttachmentRawValue) -> CVProResRawMetadata? {
        guard let blackLevel = repr[kCVPixelBufferProResRAWKey_BlackLevel as String, as: Int32.self],
            let whiteLevel = repr[kCVPixelBufferProResRAWKey_WhiteLevel as String, as: Int32.self],
            let red = repr[kCVPixelBufferProResRAWKey_WhiteBalanceRedFactor as String, as: Float32.self],
            let blue = repr[kCVPixelBufferProResRAWKey_WhiteBalanceBlueFactor as String, as: Float32.self],
            let numbers = repr[kCVPixelBufferProResRAWKey_ColorMatrix as String, as: Data.self].flatMap({ floats($0, 9) }),
            let gain = repr[kCVPixelBufferProResRAWKey_GainFactor as String, as: Float32.self]
        else { return nil }
        return CVProResRawMetadata(
            senselSitingOffsets: repr[kCVPixelBufferProResRAWKey_SenselSitingOffsets as String] ?? .zero, blackLevel: blackLevel, whiteLevel: whiteLevel,
            whiteBalanceCCT: repr[kCVPixelBufferProResRAWKey_WhiteBalanceCCT as String], whiteBalanceRedFactor: red, whiteBalanceBlueFactor: blue,
            colorMatrix: InlineArray { numbers[$0] }, gainFactor: gain,
            recommendedCrop: repr[kCVPixelBufferProResRAWKey_RecommendedCrop as String] ?? .zero,
            extensions: repr[kCVPixelBufferProResRAWKey_MetadataExtension as String])
    }

    public var rawAttachmentValueRepresentation: CVAttachmentRawValue {
        [
            kCVPixelBufferProResRAWKey_SenselSitingOffsets as String: senselSitingOffsets,
            kCVPixelBufferProResRAWKey_BlackLevel as String: blackLevel, kCVPixelBufferProResRAWKey_WhiteLevel as String: whiteLevel,
            kCVPixelBufferProResRAWKey_WhiteBalanceCCT as String: whiteBalanceCCT,
            kCVPixelBufferProResRAWKey_WhiteBalanceRedFactor as String: whiteBalanceRedFactor,
            kCVPixelBufferProResRAWKey_WhiteBalanceBlueFactor as String: whiteBalanceBlueFactor,
            kCVPixelBufferProResRAWKey_ColorMatrix as String: data((0..<9).map { colorMatrix[$0] }),
            kCVPixelBufferProResRAWKey_GainFactor as String: gainFactor,
            kCVPixelBufferProResRAWKey_RecommendedCrop as String: recommendedCrop,
            kCVPixelBufferProResRAWKey_MetadataExtension as String: extensions,
        ]
    }
}

// MARK: - Keys

/// The keys of what's attached to pictures.
public protocol CVImageBufferAttachmentKeyDefinitions: CVAttachmentKeyDefinitions {}

extension CVImageBufferAttachmentKeyDefinitions {
    public static var cleanAperture: CVAttachmentKeyDefinition<ShouldPropagate, CVImageCleanAperture> { .init(kCVImageBufferCleanApertureKey as String) }
    public static var fieldDetail: CVAttachmentKeyDefinition<ShouldPropagate, CVImageFieldDetail> { .init(kCVImageBufferFieldDetailKey as String) }
    public static var pixelAspectRatio: CVAttachmentKeyDefinition<ShouldPropagate, CVImagePixelAspectRatio> { .init(kCVImageBufferPixelAspectRatioKey as String) }
    public static var displayDimensions: CVAttachmentKeyDefinition<ShouldPropagate, CGSize> { .init(kCVImageBufferDisplayDimensionsKey as String) }
    public static var gammaLevel: CVAttachmentKeyDefinition<ShouldPropagate, Double> { .init(kCVImageBufferGammaLevelKey as String) }
    public static var colorSpace: CVAttachmentKeyDefinition<ShouldPropagate, CGColorSpace> { .init(kCVImageBufferCGColorSpaceKey as String) }
    public static var iccProfile: CVAttachmentKeyDefinition<ShouldPropagate, Data> { .init(kCVImageBufferICCProfileKey as String) }
    public static var yCbCrMatrix: CVAttachmentKeyDefinition<ShouldPropagate, CVImageYCbCrMatrix> { .init(kCVImageBufferYCbCrMatrixKey as String) }
    public static var colorPrimaries: CVAttachmentKeyDefinition<ShouldPropagate, CVImageColorPrimaries> { .init(kCVImageBufferColorPrimariesKey as String) }
    public static var transferFunction: CVAttachmentKeyDefinition<ShouldPropagate, CVImageTransferFunction> { .init(kCVImageBufferTransferFunctionKey as String) }
    public static var chromaField: CVAttachmentCompositeKeyDefinition<ShouldPropagate, CVImageChromaField> {
        [
            kCVImageBufferFieldCountKey as String, kCVImageBufferChromaLocationTopFieldKey as String, kCVImageBufferChromaLocationBottomFieldKey as String,
            kCVImageBufferChromaSubsamplingKey as String,
        ]
    }
    public static var alphaChannelIsOpaque: CVAttachmentKeyDefinition<ShouldPropagate, Bool> { .init(kCVImageBufferAlphaChannelIsOpaque as String) }
    public static var alphaChannelMode: CVAttachmentKeyDefinition<ShouldPropagate, CVImageAlphaChannelMode> { .init(kCVImageBufferAlphaChannelModeKey as String) }
    public static var masteringDisplayColorVolume: CVAttachmentKeyDefinition<ShouldPropagate, Data> { .init(kCVImageBufferMasteringDisplayColorVolumeKey as String) }
    public static var contentLightLevelInfo: CVAttachmentKeyDefinition<ShouldPropagate, Data> { .init(kCVImageBufferContentLightLevelInfoKey as String) }
    public static var ambientViewingEnvironment: CVAttachmentKeyDefinition<ShouldPropagate, Data> { .init(kCVImageBufferAmbientViewingEnvironmentKey as String) }
    public static var sceneIllumination: CVAttachmentKeyDefinition<ShouldPropagate, Int> { .init(kCVImageBufferSceneIlluminationKey as String) }
    public static var regionOfInterest: CVAttachmentKeyDefinition<ShouldPropagate, CGRect> { .init(kCVImageBufferRegionOfInterestKey as String) }
    public static var logTransferFunction: CVAttachmentKeyDefinition<ShouldPropagate, CVImageLogTransferFunction> { .init(kCVImageBufferLogTransferFunctionKey as String) }
    public static var displayMaskRectangle: CVAttachmentKeyDefinition<ShouldPropagate, CVImageDisplayMaskRectangle> { .init(kCVImageBufferDisplayMaskRectangleKey as String) }
    public static var leftStereoDisplayMaskRectangle: CVAttachmentKeyDefinition<ShouldPropagate, CVImageStereoDisplayMaskRectangle> { .init(kCVImageBufferDisplayMaskRectangleStereoLeftKey as String) }
    public static var rightStereoDisplayMaskRectangle: CVAttachmentKeyDefinition<ShouldPropagate, CVImageStereoDisplayMaskRectangle> { .init(kCVImageBufferDisplayMaskRectangleStereoRightKey as String) }
    public static var postDecodeProcessingSequenceMetadata: CVAttachmentKeyDefinition<ShouldPropagate, Data> { .init(kCVImageBufferPostDecodeProcessingSequenceMetadataKey as String) }
    public static var postDecodeProcessingFrameMetadata: CVAttachmentKeyDefinition<ShouldPropagate, Data> { .init(kCVImageBufferPostDecodeProcessingFrameMetadataKey as String) }
    public static var horizontalDisparityAdjustment: CVAttachmentKeyDefinitionWithDefault<ShouldPropagate, Int32> { .init(kCVImageBufferHorizontalDisparityAdjustmentKey as String, default: 0) }
}

/// The keys of what's attached to pixel buffers.
public enum CVPixelBufferAttachmentKeyDefinitions: CVImageBufferAttachmentKeyDefinitions {

    public static let senselArrayPattern: CVAttachmentKeyDefinition<ShouldNotPropagate, CVSenselArrayPattern> = .init(
        kCVPixelBufferVersatileBayerKey_BayerPattern as String)

    public static let proResRawMetadata: CVAttachmentCompositeKeyDefinition<ShouldPropagate, CVProResRawMetadata> = [
        kCVPixelBufferProResRAWKey_SenselSitingOffsets as String, kCVPixelBufferProResRAWKey_BlackLevel as String,
        kCVPixelBufferProResRAWKey_WhiteLevel as String, kCVPixelBufferProResRAWKey_WhiteBalanceCCT as String,
        kCVPixelBufferProResRAWKey_WhiteBalanceRedFactor as String, kCVPixelBufferProResRAWKey_WhiteBalanceBlueFactor as String,
        kCVPixelBufferProResRAWKey_ColorMatrix as String, kCVPixelBufferProResRAWKey_GainFactor as String,
        kCVPixelBufferProResRAWKey_RecommendedCrop as String, kCVPixelBufferProResRAWKey_MetadataExtension as String,
    ]
}
