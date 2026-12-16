import Foundation

extension CMFormatDescription {

    /// What a description says beyond its types and size, by key: a
    /// property list for each.
    public struct Extensions: @unchecked Sendable {

        /// What an extension is of.
        public struct Key: RawRepresentable, Hashable, @unchecked Sendable {

            public var rawValue: CFString

            public init(rawValue: CFString) {
                self.rawValue = rawValue
            }

            public static let originalCompressionSettings = Key(rawValue: kCMFormatDescriptionExtension_OriginalCompressionSettings)
            public static let sampleDescriptionExtensionAtoms = Key(rawValue: kCMFormatDescriptionExtension_SampleDescriptionExtensionAtoms)
            public static let verbatimSampleDescription = Key(rawValue: kCMFormatDescriptionExtension_VerbatimSampleDescription)
            public static let verbatimISOSampleEntry = Key(rawValue: kCMFormatDescriptionExtension_VerbatimISOSampleEntry)
            public static let formatName = Key(rawValue: kCMFormatDescriptionExtension_FormatName)
            public static let depth = Key(rawValue: kCMFormatDescriptionExtension_Depth)
            public static let cleanAperture = Key(rawValue: kCMFormatDescriptionExtension_CleanAperture)
            public static let fieldCount = Key(rawValue: kCMFormatDescriptionExtension_FieldCount)
            public static let fieldDetail = Key(rawValue: kCMFormatDescriptionExtension_FieldDetail)
            public static let pixelAspectRatio = Key(rawValue: kCMFormatDescriptionExtension_PixelAspectRatio)
            public static let colorPrimaries = Key(rawValue: kCMFormatDescriptionExtension_ColorPrimaries)
            public static let transferFunction = Key(rawValue: kCMFormatDescriptionExtension_TransferFunction)
            public static let gammaLevel = Key(rawValue: kCMFormatDescriptionExtension_GammaLevel)
            public static let yCbCrMatrix = Key(rawValue: kCMFormatDescriptionExtension_YCbCrMatrix)
            public static let fullRangeVideo = Key(rawValue: kCMFormatDescriptionExtension_FullRangeVideo)
            public static let iccProfile = Key(rawValue: kCMFormatDescriptionExtension_ICCProfile)
            public static let bytesPerRow = Key(rawValue: kCMFormatDescriptionExtension_BytesPerRow)
            public static let chromaLocationTopField = Key(rawValue: kCMFormatDescriptionExtension_ChromaLocationTopField)
            public static let chromaLocationBottomField = Key(rawValue: kCMFormatDescriptionExtension_ChromaLocationBottomField)
            public static let conformsToMPEG2VideoProfile = Key(rawValue: kCMFormatDescriptionConformsToMPEG2VideoProfile)
            public static let protectedContentOriginalFormat = Key(rawValue: kCMFormatDescriptionExtension_ProtectedContentOriginalFormat)
            public static let temporalQuality = Key(rawValue: kCMFormatDescriptionExtension_TemporalQuality)
            public static let spatialQuality = Key(rawValue: kCMFormatDescriptionExtension_SpatialQuality)
            public static let version = Key(rawValue: kCMFormatDescriptionExtension_Version)
            public static let revisionLevel = Key(rawValue: kCMFormatDescriptionExtension_RevisionLevel)
            public static let vendor = Key(rawValue: kCMFormatDescriptionExtension_Vendor)
            public static let masteringDisplayColorVolume = Key(rawValue: kCMFormatDescriptionExtension_MasteringDisplayColorVolume)
            public static let contentLightLevelInfo = Key(rawValue: kCMFormatDescriptionExtension_ContentLightLevelInfo)
            public static let contentColorVolume = Key(rawValue: kCMFormatDescriptionExtension_ContentColorVolume)
            public static let alternativeTransferCharacteristics = Key(rawValue: kCMFormatDescriptionExtension_AlternativeTransferCharacteristics)
            public static let auxiliaryTypeInfo = Key(rawValue: kCMFormatDescriptionExtension_AuxiliaryTypeInfo)
            public static let alphaChannelMode = Key(rawValue: kCMFormatDescriptionExtension_AlphaChannelMode)
            public static let containsAlphaChannel = Key(rawValue: kCMFormatDescriptionExtension_ContainsAlphaChannel)
            public static let displayFlags = Key(rawValue: kCMTextFormatDescriptionExtension_DisplayFlags)
            public static let backgroundColor = Key(rawValue: kCMTextFormatDescriptionExtension_BackgroundColor)
            public static let defaultTextBox = Key(rawValue: kCMTextFormatDescriptionExtension_DefaultTextBox)
            public static let defaultStyle = Key(rawValue: kCMTextFormatDescriptionExtension_DefaultStyle)
            public static let horizontalJustification = Key(rawValue: kCMTextFormatDescriptionExtension_HorizontalJustification)
            public static let verticalJustification = Key(rawValue: kCMTextFormatDescriptionExtension_VerticalJustification)
            public static let fontTable = Key(rawValue: kCMTextFormatDescriptionExtension_FontTable)
            public static let textJustification = Key(rawValue: kCMTextFormatDescriptionExtension_TextJustification)
            public static let defaultFontName = Key(rawValue: kCMTextFormatDescriptionExtension_DefaultFontName)
            public static let sourceReferenceName = Key(rawValue: kCMTimeCodeFormatDescriptionExtension_SourceReferenceName)
            public static let metadataKeyTable = Key(rawValue: kCMFormatDescriptionExtensionKey_MetadataKeyTable)
            public static let ambientViewingEnvironment = Key(rawValue: kCMFormatDescriptionExtension_AmbientViewingEnvironment)
            public static let bitsPerComponent = Key(rawValue: kCMFormatDescriptionExtension_BitsPerComponent)
            public static let horizontalFieldOfView = Key(rawValue: kCMFormatDescriptionExtension_HorizontalFieldOfView)
            public static let logTransferFunction = Key(rawValue: kCMFormatDescriptionExtension_LogTransferFunction)
            public static let heroEye = Key(rawValue: kCMFormatDescriptionExtension_HeroEye)
            public static let stereoCameraBaseline = Key(rawValue: kCMFormatDescriptionExtension_StereoCameraBaseline)
            public static let horizontalDisparityAdjustment = Key(rawValue: kCMFormatDescriptionExtension_HorizontalDisparityAdjustment)
            public static let hasLeftStereoEyeView = Key(rawValue: kCMFormatDescriptionExtension_HasLeftStereoEyeView)
            public static let hasRightStereoEyeView = Key(rawValue: kCMFormatDescriptionExtension_HasRightStereoEyeView)
            public static let hasAdditionalViews = Key(rawValue: kCMFormatDescriptionExtension_HasAdditionalViews)
            public static let convertedFromExternalSphericalTags = Key(rawValue: kCMFormatDescriptionExtension_ConvertedFromExternalSphericalTags)
            public static let projectionKind = Key(rawValue: kCMFormatDescriptionExtension_ProjectionKind)
            public static let viewPackingKind = Key(rawValue: kCMFormatDescriptionExtension_ViewPackingKind)
            public static let cameraCalibrationDataLensCollection = Key(rawValue: kCMFormatDescriptionExtension_CameraCalibrationDataLensCollection)
        }

        /// An extension's value, a property list. Its functions make those
        /// that Apple's keys have.
        public struct Value: @unchecked Sendable {

            public var propertyListRepresentation: CFPropertyList

            public init(_ plist: CFPropertyList) {
                propertyListRepresentation = plist
            }
        }

        private var values: [String: CFPropertyList]

        public init() {
            values = [:]
        }

        public init(base: [CFString: CFPropertyList]?) {
            values = [:]
            for (key, value) in base ?? [:] { values[key as String] = value }
        }

        /// A description's extensions.
        init(_ dictionary: CFDictionary?) {
            values = [:]
            for case let (key, value) in dictionary ?? [:] {
                guard let key = key as? String, let value = CVAttachmentRawValue(any: value) else { continue }
                values[key] = value.object
            }
        }

        /// Nil without any, as a description has none then.
        var dictionary: CFDictionary? {
            values.isEmpty ? nil : NSDictionary(dictionary: values)
        }

        public subscript(key: Key) -> Value? {
            get { values[key.rawValue as String].map(Value.init) }
            set { values[key.rawValue as String] = newValue?.propertyListRepresentation }
        }

        public subscript(key: CFString) -> CFPropertyList? {
            get { values[key as String] }
            set { values[key as String] = newValue }
        }
    }
}

extension CMFormatDescription.Extensions: Collection {

    public typealias Element = (key: CFString, value: CFPropertyList)

    public struct Index: Comparable, Hashable, @unchecked Sendable {

        fileprivate var index: Dictionary<String, CFPropertyList>.Index

        public static func < (lhs: Index, rhs: Index) -> Bool { lhs.index < rhs.index }
    }

    public var startIndex: Index { Index(index: values.startIndex) }

    public var endIndex: Index { Index(index: values.endIndex) }

    public subscript(position: Index) -> (key: CFString, value: CFPropertyList) {
        let (key, value) = values[position.index]
        return (key as NSString, value)
    }

    public func index(after i: Index) -> Index { Index(index: values.index(after: i.index)) }
}

extension CMFormatDescription.Extensions: Hashable {

    public static func == (lhs: Self, rhs: Self) -> Bool {
        NSDictionary(dictionary: lhs.values).isEqual(NSDictionary(dictionary: rhs.values))
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(Set(values.keys))
    }
}

extension CMFormatDescription.Extensions.Value: Hashable {

    public static func == (lhs: Self, rhs: Self) -> Bool {
        guard let a = lhs.propertyListRepresentation as? NSObject else { return lhs.propertyListRepresentation === rhs.propertyListRepresentation }
        return a.isEqual(rhs.propertyListRepresentation)
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine((propertyListRepresentation as? NSObject)?.hash)
    }
}

// MARK: - Values

/// A number as a property list has it.
private func number<T: Numeric>(_ value: T) -> NSObject {
    CVAttachmentRawValue(any: value)?.object ?? NSNumber(value: 0)
}

extension CMFormatDescription.Extensions {

    /// A dictionary value, by constants for its keys.
    fileprivate static func dictionary(_ items: KeyValuePairs<CFString, NSObject?>) -> Value {
        let dictionary = NSMutableDictionary()
        for case let (key, value?) in items { dictionary.setObject(value, forKey: key) }
        return Value(dictionary.copy() as AnyObject)
    }
}

extension CMFormatDescription.Extensions.Value {

    fileprivate typealias Extensions = CMFormatDescription.Extensions

    public static func number<T>(_ value: T) -> Self where T: Numeric {
        Self(CoreMedia.number(value))
    }

    public static func string(_ value: String) -> Self {
        Self(value as NSString)
    }

    @_disfavoredOverload
    public static func string(_ value: CFString) -> Self {
        Self(value)
    }

    public static func data(_ value: CFData) -> Self {
        Self(value)
    }

    public static func cleanAperture<Width, Height, Horizontal, Vertical>(
        width: Width, height: Height, horizontalOffet: Horizontal, verticalOffset: Vertical
    ) -> Self where Width: Numeric, Height: Numeric, Horizontal: Numeric, Vertical: Numeric {
        Extensions.dictionary([
            kCVImageBufferCleanApertureWidthKey: CoreMedia.number(width), kCVImageBufferCleanApertureHeightKey: CoreMedia.number(height),
            kCVImageBufferCleanApertureHorizontalOffsetKey: CoreMedia.number(horizontalOffet),
            kCVImageBufferCleanApertureVerticalOffsetKey: CoreMedia.number(verticalOffset),
        ])
    }

    /// A clean aperture of fractions, which says each as a number too.
    public static func cleanAperture(
        width: (numerator: Int, denominator: Int), height: (numerator: Int, denominator: Int),
        horizontalOffet: (numerator: Int, denominator: Int), verticalOffset: (numerator: Int, denominator: Int)
    ) -> Self {
        func real(_ value: (numerator: Int, denominator: Int)) -> NSNumber { NSNumber(value: Double(value.numerator) / Double(value.denominator)) }
        func rational(_ value: (numerator: Int, denominator: Int)) -> NSArray {
            NSArray(array: [NSNumber(value: value.numerator), NSNumber(value: value.denominator)])
        }
        return Extensions.dictionary([
            kCVImageBufferCleanApertureWidthKey: real(width), kCVImageBufferCleanApertureHeightKey: real(height),
            kCVImageBufferCleanApertureHorizontalOffsetKey: real(horizontalOffet),
            kCVImageBufferCleanApertureVerticalOffsetKey: real(verticalOffset),
            kCMFormatDescriptionKey_CleanApertureWidthRational: rational(width),
            kCMFormatDescriptionKey_CleanApertureHeightRational: rational(height),
            kCMFormatDescriptionKey_CleanApertureHorizontalOffsetRational: rational(horizontalOffet),
            kCMFormatDescriptionKey_CleanApertureVerticalOffsetRational: rational(verticalOffset),
        ])
    }

    public static func pixelAspectRatio<Horizontal, Vertical>(
        horizontalSpacing: Horizontal, verticalSpacing: Vertical
    ) -> Self where Horizontal: Numeric, Vertical: Numeric {
        Extensions.dictionary([
            kCVImageBufferPixelAspectRatioHorizontalSpacingKey: CoreMedia.number(horizontalSpacing),
            kCVImageBufferPixelAspectRatioVerticalSpacingKey: CoreMedia.number(verticalSpacing),
        ])
    }

    /// Which of a frame's two fields comes first.
    public struct FieldDetail: RawRepresentable, Hashable, @unchecked Sendable {

        public var rawValue: CFString

        public init(rawValue: CFString) {
            self.rawValue = rawValue
        }

        public static let temporalTopFirst = FieldDetail(rawValue: kCMFormatDescriptionFieldDetail_TemporalTopFirst)
        public static let temporalBottomFirst = FieldDetail(rawValue: kCMFormatDescriptionFieldDetail_TemporalBottomFirst)
        public static let spatialFirstLineEarly = FieldDetail(rawValue: kCMFormatDescriptionFieldDetail_SpatialFirstLineEarly)
        public static let spatialFirstLineLate = FieldDetail(rawValue: kCMFormatDescriptionFieldDetail_SpatialFirstLineLate)
    }

    public static func fieldDetail(_ fieldDetail: FieldDetail) -> Self {
        Self(fieldDetail.rawValue)
    }

    /// The colours red, green and blue are.
    public struct ColorPrimaries: RawRepresentable, Hashable, @unchecked Sendable {

        public var rawValue: CFString

        public init(rawValue: CFString) {
            self.rawValue = rawValue
        }

        public static let itu_R_709_2 = ColorPrimaries(rawValue: kCMFormatDescriptionColorPrimaries_ITU_R_709_2)
        public static let ebu_3213 = ColorPrimaries(rawValue: kCMFormatDescriptionColorPrimaries_EBU_3213)
        public static let smpte_C = ColorPrimaries(rawValue: kCMFormatDescriptionColorPrimaries_SMPTE_C)
        public static let dci_P3 = ColorPrimaries(rawValue: kCMFormatDescriptionColorPrimaries_DCI_P3)
        public static let p3_D65 = ColorPrimaries(rawValue: kCMFormatDescriptionColorPrimaries_P3_D65)
        public static let itu_R_2020 = ColorPrimaries(rawValue: kCMFormatDescriptionColorPrimaries_ITU_R_2020)
        public static let p22 = ColorPrimaries(rawValue: kCMFormatDescriptionColorPrimaries_P22)
    }

    public static func colorPrimaries(_ colorPrimaries: ColorPrimaries) -> Self {
        Self(colorPrimaries.rawValue)
    }

    /// How light relates to the values that say it.
    public struct TransferFunction: RawRepresentable, Hashable, @unchecked Sendable {

        public var rawValue: CFString

        public init(rawValue: CFString) {
            self.rawValue = rawValue
        }

        public static let itu_R_709_2 = TransferFunction(rawValue: kCMFormatDescriptionTransferFunction_ITU_R_709_2)
        public static let smpte_240M_1995 = TransferFunction(rawValue: kCMFormatDescriptionTransferFunction_SMPTE_240M_1995)
        public static let useGamma = TransferFunction(rawValue: kCMFormatDescriptionTransferFunction_UseGamma)
        public static let itu_R_2020 = TransferFunction(rawValue: kCMFormatDescriptionTransferFunction_ITU_R_2020)
        public static let smpte_ST_428_1 = TransferFunction(rawValue: kCMFormatDescriptionTransferFunction_SMPTE_ST_428_1)
        public static let smpte_ST_2084_PQ = TransferFunction(rawValue: kCMFormatDescriptionTransferFunction_SMPTE_ST_2084_PQ)
        public static let itu_R_2100_HLG = TransferFunction(rawValue: kCMFormatDescriptionTransferFunction_ITU_R_2100_HLG)
        public static let linear = TransferFunction(rawValue: kCMFormatDescriptionTransferFunction_Linear)
        public static let sRGB = TransferFunction(rawValue: kCMFormatDescriptionTransferFunction_sRGB)
    }

    public static func transferFunction(_ transferFunction: TransferFunction) -> Self {
        Self(transferFunction.rawValue)
    }

    /// How luma and chroma are made of red, green and blue.
    public struct YCbCrMatrix: RawRepresentable, Hashable, @unchecked Sendable {

        public var rawValue: CFString

        public init(rawValue: CFString) {
            self.rawValue = rawValue
        }

        public static let itu_R_709_2 = YCbCrMatrix(rawValue: kCMFormatDescriptionYCbCrMatrix_ITU_R_709_2)
        public static let itu_R_601_4 = YCbCrMatrix(rawValue: kCMFormatDescriptionYCbCrMatrix_ITU_R_601_4)
        public static let smpted_240M_1995 = YCbCrMatrix(rawValue: kCMFormatDescriptionYCbCrMatrix_SMPTE_240M_1995)
        public static let itu_R_2020 = YCbCrMatrix(rawValue: kCMFormatDescriptionYCbCrMatrix_ITU_R_2020)
    }

    public static func yCbCrMatrix(_ yCbCrMatrix: YCbCrMatrix) -> Self {
        Self(yCbCrMatrix.rawValue)
    }

    /// Where a chroma sample is, among the luma's.
    public struct ChromaLocation: RawRepresentable, Hashable, @unchecked Sendable {

        public var rawValue: CFString

        public init(rawValue: CFString) {
            self.rawValue = rawValue
        }

        public static let left = ChromaLocation(rawValue: kCMFormatDescriptionChromaLocation_Left)
        public static let center = ChromaLocation(rawValue: kCMFormatDescriptionChromaLocation_Center)
        public static let topLeft = ChromaLocation(rawValue: kCMFormatDescriptionChromaLocation_TopLeft)
        public static let top = ChromaLocation(rawValue: kCMFormatDescriptionChromaLocation_Top)
        public static let bottomLeft = ChromaLocation(rawValue: kCMFormatDescriptionChromaLocation_BottomLeft)
        public static let bottom = ChromaLocation(rawValue: kCMFormatDescriptionChromaLocation_Bottom)
        public static let dv420 = ChromaLocation(rawValue: kCMFormatDescriptionChromaLocation_DV420)
    }

    public static func chromaLocation(_ chromaLocation: ChromaLocation) -> Self {
        Self(chromaLocation.rawValue)
    }

    /// A profile of MPEG-2 that a camera's format keeps to.
    public struct MPEG2VideoProfile: RawRepresentable, Hashable, CustomStringConvertible, Sendable {

        public var rawValue: FourCharCode

        public init(rawValue: FourCharCode) {
            self.rawValue = rawValue
        }

        public init(rawValue: Int32) {
            self.rawValue = FourCharCode(bitPattern: rawValue)
        }

        public init(string: String) {
            self.init(rawValue: fourCharCode(string))
        }

        public var description: String { describe(rawValue) }

        public static let hdv_720p30 = MPEG2VideoProfile(rawValue: kCMMPEG2VideoProfile_HDV_720p30)
        public static let hdv_1080i60 = MPEG2VideoProfile(rawValue: kCMMPEG2VideoProfile_HDV_1080i60)
        public static let hdv_1080i50 = MPEG2VideoProfile(rawValue: kCMMPEG2VideoProfile_HDV_1080i50)
        public static let hdv_720p24 = MPEG2VideoProfile(rawValue: kCMMPEG2VideoProfile_HDV_720p24)
        public static let hdv_720p25 = MPEG2VideoProfile(rawValue: kCMMPEG2VideoProfile_HDV_720p25)
        public static let hdv_1080p24 = MPEG2VideoProfile(rawValue: kCMMPEG2VideoProfile_HDV_1080p24)
        public static let hdv_1080p25 = MPEG2VideoProfile(rawValue: kCMMPEG2VideoProfile_HDV_1080p25)
        public static let hdv_1080p30 = MPEG2VideoProfile(rawValue: kCMMPEG2VideoProfile_HDV_1080p30)
        public static let hdv_720p60 = MPEG2VideoProfile(rawValue: kCMMPEG2VideoProfile_HDV_720p60)
        public static let hdv_720p50 = MPEG2VideoProfile(rawValue: kCMMPEG2VideoProfile_HDV_720p50)
        public static let xdcam_HD_1080i60_VBR35 = MPEG2VideoProfile(rawValue: kCMMPEG2VideoProfile_XDCAM_HD_1080i60_VBR35)
        public static let xdcam_HD_1080i50_VBR35 = MPEG2VideoProfile(rawValue: kCMMPEG2VideoProfile_XDCAM_HD_1080i50_VBR35)
        public static let xdcam_HD_1080p24_VBR35 = MPEG2VideoProfile(rawValue: kCMMPEG2VideoProfile_XDCAM_HD_1080p24_VBR35)
        public static let xdcam_HD_1080p25_VBR35 = MPEG2VideoProfile(rawValue: kCMMPEG2VideoProfile_XDCAM_HD_1080p25_VBR35)
        public static let xdcam_HD_1080p30_VBR35 = MPEG2VideoProfile(rawValue: kCMMPEG2VideoProfile_XDCAM_HD_1080p30_VBR35)
        public static let xdcam_EX_720p24_VBR35 = MPEG2VideoProfile(rawValue: kCMMPEG2VideoProfile_XDCAM_EX_720p24_VBR35)
        public static let xdcam_EX_720p25_VBR35 = MPEG2VideoProfile(rawValue: kCMMPEG2VideoProfile_XDCAM_EX_720p25_VBR35)
        public static let xdcam_EX_720p30_VBR35 = MPEG2VideoProfile(rawValue: kCMMPEG2VideoProfile_XDCAM_EX_720p30_VBR35)
        public static let xdcam_EX_720p50_VBR35 = MPEG2VideoProfile(rawValue: kCMMPEG2VideoProfile_XDCAM_EX_720p50_VBR35)
        public static let xdcam_EX_720p60_VBR35 = MPEG2VideoProfile(rawValue: kCMMPEG2VideoProfile_XDCAM_EX_720p60_VBR35)
        public static let xdcam_EX_1080i60_VBR35 = MPEG2VideoProfile(rawValue: kCMMPEG2VideoProfile_XDCAM_EX_1080i60_VBR35)
        public static let xdcam_EX_1080i50_VBR35 = MPEG2VideoProfile(rawValue: kCMMPEG2VideoProfile_XDCAM_EX_1080i50_VBR35)
        public static let xdcam_EX_1080p24_VBR35 = MPEG2VideoProfile(rawValue: kCMMPEG2VideoProfile_XDCAM_EX_1080p24_VBR35)
        public static let xdcam_EX_1080p25_VBR35 = MPEG2VideoProfile(rawValue: kCMMPEG2VideoProfile_XDCAM_EX_1080p25_VBR35)
        public static let xdcam_EX_1080p30_VBR35 = MPEG2VideoProfile(rawValue: kCMMPEG2VideoProfile_XDCAM_EX_1080p30_VBR35)
        public static let xdcam_HD422_720p50_CBR50 = MPEG2VideoProfile(rawValue: kCMMPEG2VideoProfile_XDCAM_HD422_720p50_CBR50)
        public static let xdcam_HD422_720p60_CBR50 = MPEG2VideoProfile(rawValue: kCMMPEG2VideoProfile_XDCAM_HD422_720p60_CBR50)
        public static let xdcam_HD422_1080i60_CBR50 = MPEG2VideoProfile(rawValue: kCMMPEG2VideoProfile_XDCAM_HD422_1080i60_CBR50)
        public static let xdcam_HD422_1080i50_CBR50 = MPEG2VideoProfile(rawValue: kCMMPEG2VideoProfile_XDCAM_HD422_1080i50_CBR50)
        public static let xdcam_HD422_1080p24_CBR50 = MPEG2VideoProfile(rawValue: kCMMPEG2VideoProfile_XDCAM_HD422_1080p24_CBR50)
        public static let xdcam_HD422_1080p25_CBR50 = MPEG2VideoProfile(rawValue: kCMMPEG2VideoProfile_XDCAM_HD422_1080p25_CBR50)
        public static let xdcam_HD422_1080p30_CBR50 = MPEG2VideoProfile(rawValue: kCMMPEG2VideoProfile_XDCAM_HD422_1080p30_CBR50)
        public static let xdcam_HD_540p = MPEG2VideoProfile(rawValue: kCMMPEG2VideoProfile_XDCAM_HD_540p)
        public static let xdcam_HD422_540p = MPEG2VideoProfile(rawValue: kCMMPEG2VideoProfile_XDCAM_HD422_540p)
        public static let xdcam_HD422_720p24_CBR50 = MPEG2VideoProfile(rawValue: kCMMPEG2VideoProfile_XDCAM_HD422_720p24_CBR50)
        public static let xdcam_HD422_720p25_CBR50 = MPEG2VideoProfile(rawValue: kCMMPEG2VideoProfile_XDCAM_HD422_720p25_CBR50)
        public static let xdcam_HD422_720p30_CBR50 = MPEG2VideoProfile(rawValue: kCMMPEG2VideoProfile_XDCAM_HD422_720p30_CBR50)
        public static let xf = MPEG2VideoProfile(rawValue: kCMMPEG2VideoProfile_XF)
    }

    public static func mpeg2VideoProfile(_ mpeg2VideoProfile: MPEG2VideoProfile) -> Self {
        Self(NSNumber(value: Int32(bitPattern: mpeg2VideoProfile.rawValue)))
    }

    /// Who made the encoder.
    public struct Vendor: RawRepresentable, Hashable, @unchecked Sendable {

        public var rawValue: CFString

        public init(rawValue: CFString) {
            self.rawValue = rawValue
        }

        public static let apple = Vendor(rawValue: kCMFormatDescriptionVendor_Apple)
    }

    public static func vendor(_ vendor: Vendor) -> Self {
        Self(vendor.rawValue)
    }

    public static func vendor(_ fourCC: String) -> Self {
        string(fourCC)
    }

    /// Whether colours are multiplied by their alpha already.
    public struct AlphaChannelMode: RawRepresentable, Hashable, @unchecked Sendable {

        public var rawValue: CFString

        public init(rawValue: CFString) {
            self.rawValue = rawValue
        }

        public static let straightAlpha = AlphaChannelMode(rawValue: kCMFormatDescriptionAlphaChannelMode_StraightAlpha)
        public static let premultipliedAlpha = AlphaChannelMode(rawValue: kCMFormatDescriptionAlphaChannelMode_PremultipliedAlpha)
    }

    public static func alphaChannelMode(_ alphaChannelMode: AlphaChannelMode) -> Self {
        Self(alphaChannelMode.rawValue)
    }

    /// A logarithmic transfer function of a camera's.
    public struct LogTransferFunction: RawRepresentable, Hashable, @unchecked Sendable {

        public var rawValue: CFString

        public init(rawValue: CFString) {
            self.rawValue = rawValue
        }

        public static let appleLog = LogTransferFunction(rawValue: kCMFormatDescriptionLogTransferFunction_AppleLog)
        public static let appleLog2 = LogTransferFunction(rawValue: kCMFormatDescriptionLogTransferFunction_AppleLog2)
    }

    public static func logTransferFunction(_ logTransferFunction: LogTransferFunction) -> Self {
        Self(logTransferFunction.rawValue)
    }

    /// The eye to show where only one can be.
    public struct HeroEye: RawRepresentable, Hashable, @unchecked Sendable {

        public var rawValue: CFString

        public init(rawValue: CFString) {
            self.rawValue = rawValue
        }

        public static let left = HeroEye(rawValue: kCMFormatDescriptionHeroEye_Left)
        public static let right = HeroEye(rawValue: kCMFormatDescriptionHeroEye_Right)
    }

    public static func heroEye(_ heroEye: HeroEye) -> Self {
        Self(heroEye.rawValue)
    }

    /// How a picture wraps around its viewer.
    public struct ProjectionKind: RawRepresentable, Hashable, @unchecked Sendable {

        public var rawValue: CFString

        public init(rawValue: CFString) {
            self.rawValue = rawValue
        }

        public static let rectilinear = ProjectionKind(rawValue: kCMFormatDescriptionProjectionKind_Rectilinear)
        public static let equirectangular = ProjectionKind(rawValue: kCMFormatDescriptionProjectionKind_Equirectangular)
        public static let halfEquirectangular = ProjectionKind(rawValue: kCMFormatDescriptionProjectionKind_HalfEquirectangular)
        public static let parametricImmersive = ProjectionKind(rawValue: kCMFormatDescriptionProjectionKind_ParametricImmersive)
        public static let appleImmersiveVideo = ProjectionKind(rawValue: kCMFormatDescriptionProjectionKind_AppleImmersiveVideo)
    }

    public static func projectionKind(_ projectionKind: ProjectionKind) -> Self {
        Self(projectionKind.rawValue)
    }

    /// How two eyes' views share a frame.
    public struct ViewPackingKind: RawRepresentable, Hashable, @unchecked Sendable {

        public var rawValue: CFString

        public init(rawValue: CFString) {
            self.rawValue = rawValue
        }

        public static let sideBySide = ViewPackingKind(rawValue: kCMFormatDescriptionViewPackingKind_SideBySide)
        public static let overUnder = ViewPackingKind(rawValue: kCMFormatDescriptionViewPackingKind_OverUnder)
    }

    public static func viewPackingKind(_ viewPackingKind: ViewPackingKind) -> Self {
        Self(viewPackingKind.rawValue)
    }
}

// MARK: - Text

extension CMFormatDescription.Extensions.Value {

    /// A colour of QuickTime text: components of up to 65535, and no
    /// alpha.
    public static func qtTextColor(red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat) -> Self {
        Extensions.dictionary([
            kCMTextFormatDescriptionColor_Red: CoreMedia.number(Double(red * 65535)),
            kCMTextFormatDescriptionColor_Green: CoreMedia.number(Double(green * 65535)),
            kCMTextFormatDescriptionColor_Blue: CoreMedia.number(Double(blue * 65535)),
        ])
    }

    /// A colour of 3GPP text: components of up to 255.
    public static func mobile3GPPTextColor(red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat) -> Self {
        Extensions.dictionary([
            kCMTextFormatDescriptionColor_Red: CoreMedia.number(Double(red * 255)),
            kCMTextFormatDescriptionColor_Green: CoreMedia.number(Double(green * 255)),
            kCMTextFormatDescriptionColor_Blue: CoreMedia.number(Double(blue * 255)),
            kCMTextFormatDescriptionColor_Alpha: CoreMedia.number(Double(alpha * 255)),
        ])
    }

    /// Fonts' names, by the numbers text has for them.
    public static func fontTable(_ fontTable: [Int: String]) -> Self {
        let table = NSMutableDictionary()
        for (id, name) in fontTable { table.setObject(name as NSString, forKey: String(id) as NSString) }
        return Self(table.copy() as AnyObject)
    }

    /// Bold, italic and underlined text.
    public struct FontFace: OptionSet, Hashable, Sendable {

        public var rawValue: UInt8

        public init(rawValue: UInt8) {
            self.rawValue = rawValue
        }

        public static let bold = FontFace(rawValue: 1)
        public static let italic = FontFace(rawValue: 2)
        public static let underline = FontFace(rawValue: 4)
        public static let all = FontFace(rawValue: 0x7)
    }

    public static func qtTextDefaultStyle(
        startChar: Int, height: Int, ascent: Int, localFontID: Int, fontFace: FontFace, fontSize: Int,
        foregroundColor: CMFormatDescription.Extensions.Value, defaultFontName: String?
    ) -> Self {
        Extensions.dictionary([
            kCMTextFormatDescriptionStyle_StartChar: CoreMedia.number(startChar),
            kCMTextFormatDescriptionStyle_Height: CoreMedia.number(height),
            kCMTextFormatDescriptionStyle_Ascent: CoreMedia.number(ascent),
            kCMTextFormatDescriptionStyle_Font: CoreMedia.number(localFontID),
            kCMTextFormatDescriptionStyle_FontFace: CoreMedia.number(fontFace.rawValue),
            kCMTextFormatDescriptionStyle_FontSize: CoreMedia.number(fontSize),
            kCMTextFormatDescriptionStyle_ForegroundColor: foregroundColor.propertyListRepresentation as? NSObject,
            kCMTextFormatDescriptionExtension_DefaultFontName: defaultFontName.map { $0 as NSString },
        ])
    }

    public static func mobile3GPPTextDefaultStyle(
        startChar: Int, endChar: Int, localFontID: Int, fontFace: FontFace, fontSize: Int,
        foregroundColor: CMFormatDescription.Extensions.Value
    ) -> Self {
        Extensions.dictionary([
            kCMTextFormatDescriptionStyle_StartChar: CoreMedia.number(startChar),
            kCMTextFormatDescriptionStyle_EndChar: CoreMedia.number(endChar),
            kCMTextFormatDescriptionStyle_Font: CoreMedia.number(localFontID),
            kCMTextFormatDescriptionStyle_FontFace: CoreMedia.number(fontFace.rawValue),
            kCMTextFormatDescriptionStyle_FontSize: CoreMedia.number(fontSize),
            kCMTextFormatDescriptionStyle_ForegroundColor: foregroundColor.propertyListRepresentation as? NSObject,
        ])
    }

    public static func textRect(top: Int, left: Int, bottom: Int, right: Int) -> Self {
        Extensions.dictionary([
            kCMTextFormatDescriptionRect_Top: CoreMedia.number(top), kCMTextFormatDescriptionRect_Left: CoreMedia.number(left),
            kCMTextFormatDescriptionRect_Bottom: CoreMedia.number(bottom), kCMTextFormatDescriptionRect_Right: CoreMedia.number(right),
        ])
    }

    /// How text is to be shown.
    public struct TextDisplayFlags: RawRepresentable, Hashable, Sendable {

        public var rawValue: CMTextDisplayFlags

        public init(rawValue: CMTextDisplayFlags) {
            self.rawValue = rawValue
        }

        public static let scrollIn = TextDisplayFlags(rawValue: kCMTextDisplayFlag_scrollIn)
        public static let scrollOut = TextDisplayFlags(rawValue: kCMTextDisplayFlag_scrollOut)
        public static let scrollDirectionMask = TextDisplayFlags(rawValue: kCMTextDisplayFlag_scrollDirectionMask)
        public static let scrollDirection_bottomToTop = TextDisplayFlags(rawValue: kCMTextDisplayFlag_scrollDirection_bottomToTop)
        public static let scrollDirection_rightToLeft = TextDisplayFlags(rawValue: kCMTextDisplayFlag_scrollDirection_rightToLeft)
        public static let scrollDirection_topToBottom = TextDisplayFlags(rawValue: kCMTextDisplayFlag_scrollDirection_topToBottom)
        public static let scrollDirection_leftToRight = TextDisplayFlags(rawValue: kCMTextDisplayFlag_scrollDirection_leftToRight)
        public static let continuousKaraoke = TextDisplayFlags(rawValue: kCMTextDisplayFlag_continuousKaraoke)
        public static let writeTextVertically = TextDisplayFlags(rawValue: kCMTextDisplayFlag_writeTextVertically)
        public static let fillTextRegion = TextDisplayFlags(rawValue: kCMTextDisplayFlag_fillTextRegion)
        public static let obeySubtitleFormatting = TextDisplayFlags(rawValue: kCMTextDisplayFlag_obeySubtitleFormatting)
        public static let forcedSubtitlesPresent = TextDisplayFlags(rawValue: kCMTextDisplayFlag_forcedSubtitlesPresent)
        public static let allSubtitlesForced = TextDisplayFlags(rawValue: kCMTextDisplayFlag_allSubtitlesForced)

        /// The way it scrolls alone.
        public var scrollDirection: TextDisplayFlags {
            TextDisplayFlags(rawValue: rawValue & Self.scrollDirectionMask.rawValue)
        }
    }

    public static func textDisplayFlags(_ textDisplayFlags: Set<TextDisplayFlags>) -> Self {
        Self(NSNumber(value: textDisplayFlags.reduce(0) { $0 | $1.rawValue }))
    }

    /// Where text goes in its box, across or down.
    public struct TextJustification: RawRepresentable, Hashable, Sendable {

        public var rawValue: Int8

        public init(rawValue: Int8) {
            self.rawValue = rawValue
        }

        public static let left = TextJustification(rawValue: kCMTextJustification_left_top)
        public static let top = TextJustification(rawValue: kCMTextJustification_left_top)
        public static let centered = TextJustification(rawValue: kCMTextJustification_centered)
        public static let bottom = TextJustification(rawValue: kCMTextJustification_bottom_right)
        public static let right = TextJustification(rawValue: kCMTextJustification_bottom_right)
    }

    public static func textJustification(_ textJustification: TextJustification) -> Self {
        number(textJustification.rawValue)
    }

    /// The name of what a time code was recorded on.
    public static func sourceReferenceName(value: String, langCode: Int) -> Self {
        Extensions.dictionary([
            kCMTimeCodeFormatDescriptionKey_Value: value as NSString, kCMTimeCodeFormatDescriptionKey_LangCode: CoreMedia.number(langCode),
        ])
    }
}

// MARK: - Content colour volume

extension CMFormatDescription.Extensions.Value {

    /// The colours and brightness that the content has, of all that its
    /// format can show.
    public struct ContentColorVolume: Sendable, Hashable, RawRepresentable {

        /// A coordinate of each primary, in 50000ths.
        public struct ColorVolume: Sendable, Hashable {

            public var green: Int32

            public var blue: Int32

            public var red: Int32

            public init(green: Int32, blue: Int32, red: Int32) {
                self.green = green
                self.blue = blue
                self.red = red
            }
        }

        public struct ColorPrimaries: Sendable, Hashable {

            public var x: ColorVolume

            public var y: ColorVolume

            public init(x: ColorVolume, y: ColorVolume) {
                self.x = x
                self.y = y
            }
        }

        public var colorPrimaries: ColorPrimaries?

        /// Luminances are in ten millionths of a candela per square metre.
        public var minimumLuminance: UInt32?

        public var maximumLuminance: UInt32?

        public var averageLuminance: UInt32?

        public init(
            colorPrimaries: ColorPrimaries? = nil, minimumLuminance: UInt32? = nil, maximumLuminance: UInt32? = nil,
            averageLuminance: UInt32? = nil
        ) {
            self.colorPrimaries = colorPrimaries
            self.minimumLuminance = minimumLuminance
            self.maximumLuminance = maximumLuminance
            self.averageLuminance = averageLuminance
        }

        /// A byte of which there are, as HEVC's message has it, and those,
        /// little-endian as Apple writes them.
        public var rawValue: CMFormatDescription.Extensions.Value {
            var bytes: [UInt8] = [0]
            func append(_ value: UInt32) { bytes += (0..<4).map { UInt8(truncatingIfNeeded: value >> (8 * $0)) } }
            if let colorPrimaries {
                bytes[0] |= 0x20
                for volume in [colorPrimaries.x, colorPrimaries.y] {
                    for value in [volume.green, volume.blue, volume.red] { append(UInt32(bitPattern: value)) }
                }
            }
            for (value, flag) in [(minimumLuminance, 0x10), (maximumLuminance, 0x08), (averageLuminance, 0x04)] as [(UInt32?, UInt8)] {
                guard let value else { continue }
                bytes[0] |= flag
                append(value)
            }
            return CMFormatDescription.Extensions.Value(Data(bytes) as NSData)
        }

        /// Nil for a value that isn't data, or ends too soon.
        public init?(rawValue: CMFormatDescription.Extensions.Value) {
            guard let data = rawValue.propertyListRepresentation as? NSData, data.length > 1 else { return nil }
            let bytes = Array(data as Data)
            var position = 1
            var isShort = false
            func next() -> UInt32 {
                guard position + 4 <= bytes.count else {
                    isShort = true
                    return 0
                }
                defer { position += 4 }
                return (0..<4).reduce(0) { $0 | UInt32(bytes[position + $1]) << (8 * $1) }
            }
            func volume() -> ColorVolume {
                let (green, blue, red) = (next(), next(), next())
                return ColorVolume(green: Int32(bitPattern: green), blue: Int32(bitPattern: blue), red: Int32(bitPattern: red))
            }
            let flags = bytes[0]
            if flags & 0x20 != 0 {
                let x = volume()
                colorPrimaries = ColorPrimaries(x: x, y: volume())
            }
            if flags & 0x10 != 0 { minimumLuminance = next() }
            if flags & 0x08 != 0 { maximumLuminance = next() }
            if flags & 0x04 != 0 { averageLuminance = next() }
            if isShort { return nil }
        }
    }
}

// MARK: - Camera calibration

extension CMFormatDescription.Extensions.Value {

    /// The lenses a picture was taken through, and how each bends it.
    public enum CameraCalibrationDataLensCollection: Sendable, RawRepresentable {

        /// How a lens is described.
        public enum AlgorithmKind: Sendable, RawRepresentable {

            case parametric

            public var rawValue: CFString { kCMFormatDescriptionCameraCalibrationLensAlgorithmKind_ParametricLens }

            public init?(rawValue: CFString) {
                guard rawValue.isEqual(Self.parametric.rawValue) else { return nil }
                self = .parametric
            }
        }

        /// The eye a lens is for.
        public enum LensRole: Sendable, RawRepresentable {

            case mono

            case left

            case right

            public var rawValue: CFString {
                switch self {
                case .mono: kCMFormatDescriptionCameraCalibrationLensRole_Mono
                case .left: kCMFormatDescriptionCameraCalibrationLensRole_Left
                case .right: kCMFormatDescriptionCameraCalibrationLensRole_Right
                }
            }

            public init?(rawValue: CFString) {
                guard let role = [Self.mono, .left, .right].first(where: { rawValue.isEqual($0.rawValue) }) else { return nil }
                self = role
            }
        }

        /// What a lens takes pictures of.
        public enum LensDomain: Sendable, RawRepresentable {

            case color

            public var rawValue: CFString { kCMFormatDescriptionCameraCalibrationLensDomain_Color }

            public init?(rawValue: CFString) {
                guard rawValue.isEqual(Self.color.rawValue) else { return nil }
                self = .color
            }
        }

        /// What a lens's place is measured from.
        public enum ExtrinsicOriginSource: Sendable, RawRepresentable {

            case stereoCameraSystemBaseline

            public var rawValue: CFString { kCMFormatDescriptionCameraCalibrationExtrinsicOriginSource_StereoCameraSystemBaseline }

            public init?(rawValue: CFString) {
                guard rawValue.isEqual(Self.stereoCameraSystemBaseline.rawValue) else { return nil }
                self = .stereoCameraSystemBaseline
            }
        }

        /// A lens.
        public struct Calibration: Sendable, RawRepresentable {

            public var algorithmKind: AlgorithmKind

            public var identifier: Int32

            public var domain: LensDomain

            public var role: LensRole

            public var distortionCoefficients: SIMD4<Float>

            public var xFrameAdjustmentsPolynomial: SIMD3<Float>

            public var yFrameAdjustmentsPolynomial: SIMD3<Float>

            public var radialAngleLimit: Float

            public var intrinsicMatrix: simd_float3x3

            public var intrinsicMatrixProjectionOffset: Float

            public var intrinsicMatrixReferenceDimensions: CGSize

            public var extrinsicOriginSource: ExtrinsicOriginSource

            public var extrinsicOrientationQuaternion: SIMD3<Float>

            public init(
                algorithmKind: AlgorithmKind, identifier: Int32, domain: LensDomain, role: LensRole,
                distortionCoefficients: SIMD4<Float>, xFrameAdjustmentsPolynomial: SIMD3<Float>,
                yFrameAdjustmentsPolynomial: SIMD3<Float>, radialAngleLimit: Float, intrinsicMatrix: simd_float3x3,
                intrinsicMatrixProjectionOffset: Float, intrinsicMatrixReferenceDimensions: CGSize,
                extrinsicOriginSource: ExtrinsicOriginSource, extrinsicOrientationQuaternion: SIMD3<Float>
            ) {
                self.algorithmKind = algorithmKind
                self.identifier = identifier
                self.domain = domain
                self.role = role
                self.distortionCoefficients = distortionCoefficients
                self.xFrameAdjustmentsPolynomial = xFrameAdjustmentsPolynomial
                self.yFrameAdjustmentsPolynomial = yFrameAdjustmentsPolynomial
                self.radialAngleLimit = radialAngleLimit
                self.intrinsicMatrix = intrinsicMatrix
                self.intrinsicMatrixProjectionOffset = intrinsicMatrixProjectionOffset
                self.intrinsicMatrixReferenceDimensions = intrinsicMatrixReferenceDimensions
                self.extrinsicOriginSource = extrinsicOriginSource
                self.extrinsicOrientationQuaternion = extrinsicOrientationQuaternion
            }

            public var rawValue: CFDictionary {
                func floats<V: SIMD>(_ vector: V) -> NSArray where V.Scalar == Float {
                    NSArray(array: vector.indices.map { NSNumber(value: vector[$0]) })
                }
                let matrix = withUnsafeBytes(of: intrinsicMatrix) { bytes in
                    // The fourth of each column is padding, and may be anything.
                    Data((0..<48).map { $0 % 16 < 12 ? bytes[$0] : 0 })
                }
                let size = NSDictionary(dictionary: [
                    "Width": NSNumber(value: Double(intrinsicMatrixReferenceDimensions.width)),
                    "Height": NSNumber(value: Double(intrinsicMatrixReferenceDimensions.height)),
                ])
                let items: [CFString: NSObject] = [
                    kCMFormatDescriptionCameraCalibration_LensAlgorithmKind: algorithmKind.rawValue,
                    kCMFormatDescriptionCameraCalibration_LensIdentifier: NSNumber(value: identifier),
                    kCMFormatDescriptionCameraCalibration_LensDomain: domain.rawValue,
                    kCMFormatDescriptionCameraCalibration_LensRole: role.rawValue,
                    kCMFormatDescriptionCameraCalibration_LensDistortions: floats(distortionCoefficients),
                    kCMFormatDescriptionCameraCalibration_LensFrameAdjustmentsPolynomialX: floats(xFrameAdjustmentsPolynomial),
                    kCMFormatDescriptionCameraCalibration_LensFrameAdjustmentsPolynomialY: floats(yFrameAdjustmentsPolynomial),
                    kCMFormatDescriptionCameraCalibration_RadialAngleLimit: NSNumber(value: radialAngleLimit),
                    kCMFormatDescriptionCameraCalibration_IntrinsicMatrix: matrix as NSData,
                    kCMFormatDescriptionCameraCalibration_IntrinsicMatrixProjectionOffset: NSNumber(value: intrinsicMatrixProjectionOffset),
                    kCMFormatDescriptionCameraCalibration_IntrinsicMatrixReferenceDimensions: size,
                    kCMFormatDescriptionCameraCalibration_ExtrinsicOriginSource: extrinsicOriginSource.rawValue,
                    kCMFormatDescriptionCameraCalibration_ExtrinsicOrientationQuaternion: floats(extrinsicOrientationQuaternion),
                ]
                return NSDictionary(dictionary: items)
            }

            /// Nil for a dictionary without all that describes a lens.
            public init?(rawValue: CFDictionary) {
                let values = CMFormatDescription.Extensions(rawValue)
                func number(_ key: CFString) -> Float? { (values[key] as? NSNumber)?.floatValue }
                func string(_ key: CFString) -> CFString? { values[key] as? NSString }
                func floats(_ key: CFString, _ count: Int) -> [Float]? {
                    guard let array = values[key] as? NSArray, array.count == count else { return nil }
                    let numbers = array.compactMap { CVAttachmentRawValue(any: $0)?.object as? NSNumber }
                    return numbers.count == count ? numbers.map(\.floatValue) : nil
                }
                func vector(_ key: CFString) -> SIMD3<Float>? { floats(key, 3).map { SIMD3($0[0], $0[1], $0[2]) } }
                guard let algorithm = string(kCMFormatDescriptionCameraCalibration_LensAlgorithmKind).flatMap(AlgorithmKind.init),
                    let identifier = (values[kCMFormatDescriptionCameraCalibration_LensIdentifier] as? NSNumber)?.int32Value,
                    let domain = string(kCMFormatDescriptionCameraCalibration_LensDomain).flatMap(LensDomain.init),
                    let role = string(kCMFormatDescriptionCameraCalibration_LensRole).flatMap(LensRole.init),
                    let distortions = floats(kCMFormatDescriptionCameraCalibration_LensDistortions, 4),
                    let x = vector(kCMFormatDescriptionCameraCalibration_LensFrameAdjustmentsPolynomialX),
                    let y = vector(kCMFormatDescriptionCameraCalibration_LensFrameAdjustmentsPolynomialY),
                    let limit = number(kCMFormatDescriptionCameraCalibration_RadialAngleLimit),
                    let data = values[kCMFormatDescriptionCameraCalibration_IntrinsicMatrix] as? NSData,
                    data.length == MemoryLayout<simd_float3x3>.size,
                    let offset = number(kCMFormatDescriptionCameraCalibration_IntrinsicMatrixProjectionOffset),
                    let dimensions = values[kCMFormatDescriptionCameraCalibration_IntrinsicMatrixReferenceDimensions] as? NSDictionary,
                    let source = string(kCMFormatDescriptionCameraCalibration_ExtrinsicOriginSource).flatMap(ExtrinsicOriginSource.init),
                    let quaternion = vector(kCMFormatDescriptionCameraCalibration_ExtrinsicOrientationQuaternion)
                else { return nil }
                let size = CMFormatDescription.Extensions(dimensions)
                guard let width = size["Width" as CFString] as? NSNumber, let height = size["Height" as CFString] as? NSNumber else {
                    return nil
                }
                self.init(
                    algorithmKind: algorithm, identifier: identifier, domain: domain, role: role,
                    distortionCoefficients: SIMD4(distortions[0], distortions[1], distortions[2], distortions[3]),
                    xFrameAdjustmentsPolynomial: x, yFrameAdjustmentsPolynomial: y, radialAngleLimit: limit,
                    intrinsicMatrix: (data as Data).withUnsafeBytes { $0.loadUnaligned(as: simd_float3x3.self) },
                    intrinsicMatrixProjectionOffset: offset,
                    intrinsicMatrixReferenceDimensions: CGSize(width: width.doubleValue, height: height.doubleValue),
                    extrinsicOriginSource: source, extrinsicOrientationQuaternion: quaternion)
            }
        }

        case mono(Calibration)

        case stereo(left: Calibration, right: Calibration)

        public var rawValue: CFArray {
            switch self {
            case .mono(let lens): NSArray(array: [lens.rawValue])
            case .stereo(let left, let right): NSArray(array: [left.rawValue, right.rawValue])
            }
        }

        /// One lens for both eyes, or a left and a right in either order;
        /// nil for others.
        public init?(rawValue: CFArray) {
            let lenses = rawValue.compactMap { (CVAttachmentRawValue(any: $0)?.object as? NSDictionary).flatMap(Calibration.init) }
            guard lenses.count == rawValue.count else { return nil }
            switch lenses.count {
            case 1 where lenses[0].role == .mono:
                self = .mono(lenses[0])
            case 2:
                guard let left = lenses.first(where: { $0.role == .left }), let right = lenses.first(where: { $0.role == .right }) else {
                    return nil
                }
                self = .stereo(left: left, right: right)
            default:
                return nil
            }
        }
    }

    public static func cameraCalibrationDataLensCollection(_ value: CameraCalibrationDataLensCollection) -> Self {
        Self(value.rawValue)
    }
}

/// Three columns of three numbers, as `simd` has them on Apple's platforms.
public struct simd_float3x3: Equatable, Sendable {

    public var columns: (SIMD3<Float>, SIMD3<Float>, SIMD3<Float>)

    /// All zero.
    public init() {
        columns = (.zero, .zero, .zero)
    }

    public init(_ col0: SIMD3<Float>, _ col1: SIMD3<Float>, _ col2: SIMD3<Float>) {
        columns = (col0, col1, col2)
    }

    public init(columns: (SIMD3<Float>, SIMD3<Float>, SIMD3<Float>)) {
        self.columns = columns
    }

    public init(_ columns: [SIMD3<Float>]) {
        precondition(columns.count == 3)
        self.init(columns[0], columns[1], columns[2])
    }

    /// `scalar` along the diagonal, and zero elsewhere.
    public init(_ scalar: Float) {
        self.init(diagonal: SIMD3(repeating: scalar))
    }

    public init(diagonal: SIMD3<Float>) {
        self.init(SIMD3(diagonal.x, 0, 0), SIMD3(0, diagonal.y, 0), SIMD3(0, 0, diagonal.z))
    }

    public subscript(column: Int) -> SIMD3<Float> {
        get { [columns.0, columns.1, columns.2][column] }
        set {
            switch column {
            case 0: columns.0 = newValue
            case 1: columns.1 = newValue
            case 2: columns.2 = newValue
            default: preconditionFailure()
            }
        }
    }

    public subscript(column: Int, row: Int) -> Float {
        get { self[column][row] }
        set { self[column][row] = newValue }
    }

    public static func == (lhs: simd_float3x3, rhs: simd_float3x3) -> Bool { lhs.columns == rhs.columns }
}

public typealias float3x3 = simd_float3x3

public typealias matrix_float3x3 = simd_float3x3
