// Codecs, pixel formats and the other kinds of media there are; the keys of
// a description's extensions, and their values.

public let kCMAudioCodecType_AAC_AudibleProtected: CMAudioCodecType = 0x6161_6163  // 'aaac'
public let kCMAudioCodecType_AAC_LCProtected: CMAudioCodecType = 0x7061_6163  // 'paac'

public let kCMAudioFormatDescriptionMask_All: CMAudioFormatDescriptionMask = 15
public let kCMAudioFormatDescriptionMask_ChannelLayout: CMAudioFormatDescriptionMask = 4
public let kCMAudioFormatDescriptionMask_Extensions: CMAudioFormatDescriptionMask = 8
public let kCMAudioFormatDescriptionMask_MagicCookie: CMAudioFormatDescriptionMask = 2
public let kCMAudioFormatDescriptionMask_StreamBasicDescription: CMAudioFormatDescriptionMask = 1

public let kCMClosedCaptionFormatType_ATSC: CMClosedCaptionFormatType = 0x6174_6363  // 'atcc'
public let kCMClosedCaptionFormatType_CEA608: CMClosedCaptionFormatType = 0x6336_3038  // 'c608'
public let kCMClosedCaptionFormatType_CEA708: CMClosedCaptionFormatType = 0x6337_3038  // 'c708'

public nonisolated(unsafe) let kCMFormatDescriptionConformsToMPEG2VideoProfile: CFString = "ConformsToMPEG2VideoProfile"

public nonisolated(unsafe) let kCMFormatDescriptionAlphaChannelMode_PremultipliedAlpha: CFString = "PremultipliedAlpha"
public nonisolated(unsafe) let kCMFormatDescriptionAlphaChannelMode_StraightAlpha: CFString = "StraightAlpha"

public nonisolated(unsafe) let kCMFormatDescriptionCameraCalibration_ExtrinsicOrientationQuaternion: CFString = "ExtrinsicOrientationQuaternion"
public nonisolated(unsafe) let kCMFormatDescriptionCameraCalibration_ExtrinsicOriginSource: CFString = "ExtrinsicOriginSource"
public nonisolated(unsafe) let kCMFormatDescriptionCameraCalibration_IntrinsicMatrix: CFString = "IntrinsicMatrix"
public nonisolated(unsafe) let kCMFormatDescriptionCameraCalibration_IntrinsicMatrixProjectionOffset: CFString = "IntrinsicMatrixProjectionOffset"
public nonisolated(unsafe) let kCMFormatDescriptionCameraCalibration_IntrinsicMatrixReferenceDimensions: CFString = "IntrinsicMatrixReferenceDimensions"
public nonisolated(unsafe) let kCMFormatDescriptionCameraCalibration_LensAlgorithmKind: CFString = "LensAlgorithmKind"
public nonisolated(unsafe) let kCMFormatDescriptionCameraCalibration_LensDistortions: CFString = "LensDistortions"
public nonisolated(unsafe) let kCMFormatDescriptionCameraCalibration_LensDomain: CFString = "LensDomain"
public nonisolated(unsafe) let kCMFormatDescriptionCameraCalibration_LensFrameAdjustmentsPolynomialX: CFString = "LensFrameAdjustmentsPolynomialX"
public nonisolated(unsafe) let kCMFormatDescriptionCameraCalibration_LensFrameAdjustmentsPolynomialY: CFString = "LensFrameAdjustmentsPolynomialY"
public nonisolated(unsafe) let kCMFormatDescriptionCameraCalibration_LensIdentifier: CFString = "LensIdentifier"
public nonisolated(unsafe) let kCMFormatDescriptionCameraCalibration_LensRole: CFString = "LensRole"
public nonisolated(unsafe) let kCMFormatDescriptionCameraCalibration_RadialAngleLimit: CFString = "RadialAngleLimit"

public nonisolated(unsafe) let kCMFormatDescriptionCameraCalibrationExtrinsicOriginSource_StereoCameraSystemBaseline: CFString = "StereoCameraSystemBaseline"

public nonisolated(unsafe) let kCMFormatDescriptionCameraCalibrationLensAlgorithmKind_ParametricLens: CFString = "ParametricLens"

public nonisolated(unsafe) let kCMFormatDescriptionCameraCalibrationLensDomain_Color: CFString = "Color"

public nonisolated(unsafe) let kCMFormatDescriptionCameraCalibrationLensRole_Left: CFString = "Left"
public nonisolated(unsafe) let kCMFormatDescriptionCameraCalibrationLensRole_Mono: CFString = "Mono"
public nonisolated(unsafe) let kCMFormatDescriptionCameraCalibrationLensRole_Right: CFString = "Right"

public nonisolated(unsafe) let kCMFormatDescriptionChromaLocation_Bottom: CFString = "Bottom"
public nonisolated(unsafe) let kCMFormatDescriptionChromaLocation_BottomLeft: CFString = "BottomLeft"
public nonisolated(unsafe) let kCMFormatDescriptionChromaLocation_Center: CFString = "Center"
public nonisolated(unsafe) let kCMFormatDescriptionChromaLocation_DV420: CFString = "DV 4:2:0"
public nonisolated(unsafe) let kCMFormatDescriptionChromaLocation_Left: CFString = "Left"
public nonisolated(unsafe) let kCMFormatDescriptionChromaLocation_Top: CFString = "Top"
public nonisolated(unsafe) let kCMFormatDescriptionChromaLocation_TopLeft: CFString = "TopLeft"

public nonisolated(unsafe) let kCMFormatDescriptionColorPrimaries_DCI_P3: CFString = "DCI_P3"
public nonisolated(unsafe) let kCMFormatDescriptionColorPrimaries_EBU_3213: CFString = "EBU_3213"
public nonisolated(unsafe) let kCMFormatDescriptionColorPrimaries_ITU_R_2020: CFString = "ITU_R_2020"
public nonisolated(unsafe) let kCMFormatDescriptionColorPrimaries_ITU_R_709_2: CFString = "ITU_R_709_2"
public nonisolated(unsafe) let kCMFormatDescriptionColorPrimaries_P22: CFString = "P22"
public nonisolated(unsafe) let kCMFormatDescriptionColorPrimaries_P3_D65: CFString = "P3_D65"
public nonisolated(unsafe) let kCMFormatDescriptionColorPrimaries_SMPTE_C: CFString = "SMPTE_C"

public nonisolated(unsafe) let kCMFormatDescriptionExtension_AlphaChannelMode: CFString = "AlphaChannelMode"
public nonisolated(unsafe) let kCMFormatDescriptionExtension_AlternativeTransferCharacteristics: CFString = "AlternativeTransferCharacteristics"
public nonisolated(unsafe) let kCMFormatDescriptionExtension_AmbientViewingEnvironment: CFString = "AmbientViewingEnvironment"
public nonisolated(unsafe) let kCMFormatDescriptionExtension_AuxiliaryTypeInfo: CFString = "AuxiliaryTypeInfo"
public nonisolated(unsafe) let kCMFormatDescriptionExtension_BitsPerComponent: CFString = "BitsPerComponent"
public nonisolated(unsafe) let kCMFormatDescriptionExtension_CameraCalibrationDataLensCollection: CFString = "CameraCalibrationDataLensCollection"
public nonisolated(unsafe) let kCMFormatDescriptionExtension_ChromaLocationBottomField: CFString = "CVImageBufferChromaLocationBottomField"
public nonisolated(unsafe) let kCMFormatDescriptionExtension_ChromaLocationTopField: CFString = "CVImageBufferChromaLocationTopField"
public nonisolated(unsafe) let kCMFormatDescriptionExtension_ContainsAlphaChannel: CFString = "ContainsAlphaChannel"
public nonisolated(unsafe) let kCMFormatDescriptionExtension_ContentColorVolume: CFString = "ContentColorVolume"
public nonisolated(unsafe) let kCMFormatDescriptionExtension_ContentLightLevelInfo: CFString = "ContentLightLevelInfo"
public nonisolated(unsafe) let kCMFormatDescriptionExtension_ConvertedFromExternalSphericalTags: CFString = "ConvertedFromExternalSphericalTags"
public nonisolated(unsafe) let kCMFormatDescriptionExtension_Depth: CFString = "Depth"
public nonisolated(unsafe) let kCMFormatDescriptionExtension_FieldCount: CFString = "CVFieldCount"
public nonisolated(unsafe) let kCMFormatDescriptionExtension_FieldDetail: CFString = "CVFieldDetail"
public nonisolated(unsafe) let kCMFormatDescriptionExtension_GammaLevel: CFString = "CVImageBufferGammaLevel"
public nonisolated(unsafe) let kCMFormatDescriptionExtension_HasAdditionalViews: CFString = "HasAdditionalViews"
public nonisolated(unsafe) let kCMFormatDescriptionExtension_HasLeftStereoEyeView: CFString = "HasLeftStereoEyeView"
public nonisolated(unsafe) let kCMFormatDescriptionExtension_HasRightStereoEyeView: CFString = "HasRightStereoEyeView"
public nonisolated(unsafe) let kCMFormatDescriptionExtension_HeroEye: CFString = "HeroEye"
public nonisolated(unsafe) let kCMFormatDescriptionExtension_HorizontalDisparityAdjustment: CFString = "HorizontalDisparityAdjustment"
public nonisolated(unsafe) let kCMFormatDescriptionExtension_HorizontalFieldOfView: CFString = "HorizontalFieldOfView"
public nonisolated(unsafe) let kCMFormatDescriptionExtension_ICCProfile: CFString = "CVImageBufferICCProfile"
public nonisolated(unsafe) let kCMFormatDescriptionExtension_LogTransferFunction: CFString = "LogTransferFunction"
public nonisolated(unsafe) let kCMFormatDescriptionExtension_MasteringDisplayColorVolume: CFString = "MasteringDisplayColorVolume"
public nonisolated(unsafe) let kCMFormatDescriptionExtension_OriginalCompressionSettings: CFString = "com.apple.fig.format_description.original_compression_settings"
public nonisolated(unsafe) let kCMFormatDescriptionExtension_ProjectionKind: CFString = "ProjectionKind"
public nonisolated(unsafe) let kCMFormatDescriptionExtension_ProtectedContentOriginalFormat: CFString = "CommonEncryptionOriginalFormat"
public nonisolated(unsafe) let kCMFormatDescriptionExtension_RevisionLevel: CFString = "RevisionLevel"
public nonisolated(unsafe) let kCMFormatDescriptionExtension_SpatialQuality: CFString = "SpatialQuality"
public nonisolated(unsafe) let kCMFormatDescriptionExtension_StereoCameraBaseline: CFString = "StereoCameraBaseline"
public nonisolated(unsafe) let kCMFormatDescriptionExtension_TemporalQuality: CFString = "TemporalQuality"
public nonisolated(unsafe) let kCMFormatDescriptionExtension_Vendor: CFString = "Vendor"
public nonisolated(unsafe) let kCMFormatDescriptionExtension_VerbatimISOSampleEntry: CFString = "VerbatimISOSampleEntry"
public nonisolated(unsafe) let kCMFormatDescriptionExtension_VerbatimImageDescription: CFString = "VerbatimSampleDescription"
public nonisolated(unsafe) let kCMFormatDescriptionExtension_VerbatimSampleDescription: CFString = "VerbatimSampleDescription"
public nonisolated(unsafe) let kCMFormatDescriptionExtension_ViewPackingKind: CFString = "ViewPackingKind"

public nonisolated(unsafe) let kCMFormatDescriptionExtensionKey_MetadataKeyTable: CFString = "MetadataKeyTable"

public nonisolated(unsafe) let kCMFormatDescriptionFieldDetail_SpatialFirstLineEarly: CFString = "SpatialFirstLineEarly"
public nonisolated(unsafe) let kCMFormatDescriptionFieldDetail_SpatialFirstLineLate: CFString = "SpatialFirstLineLate"
public nonisolated(unsafe) let kCMFormatDescriptionFieldDetail_TemporalBottomFirst: CFString = "TemporalBottomFirst"
public nonisolated(unsafe) let kCMFormatDescriptionFieldDetail_TemporalTopFirst: CFString = "TemporalTopFirst"

public nonisolated(unsafe) let kCMFormatDescriptionHeroEye_Left: CFString = "Left"
public nonisolated(unsafe) let kCMFormatDescriptionHeroEye_Right: CFString = "Right"

public nonisolated(unsafe) let kCMFormatDescriptionKey_CleanApertureHeight: CFString = "Height"
public nonisolated(unsafe) let kCMFormatDescriptionKey_CleanApertureHeightRational: CFString = "HeightAsRational"
public nonisolated(unsafe) let kCMFormatDescriptionKey_CleanApertureHorizontalOffset: CFString = "HorizontalOffset"
public nonisolated(unsafe) let kCMFormatDescriptionKey_CleanApertureHorizontalOffsetRational: CFString = "HorizontalOffsetAsRational"
public nonisolated(unsafe) let kCMFormatDescriptionKey_CleanApertureVerticalOffset: CFString = "VerticalOffset"
public nonisolated(unsafe) let kCMFormatDescriptionKey_CleanApertureVerticalOffsetRational: CFString = "VerticalOffsetAsRational"
public nonisolated(unsafe) let kCMFormatDescriptionKey_CleanApertureWidth: CFString = "Width"
public nonisolated(unsafe) let kCMFormatDescriptionKey_CleanApertureWidthRational: CFString = "WidthAsRational"
public nonisolated(unsafe) let kCMFormatDescriptionKey_PixelAspectRatioHorizontalSpacing: CFString = "HorizontalSpacing"
public nonisolated(unsafe) let kCMFormatDescriptionKey_PixelAspectRatioVerticalSpacing: CFString = "VerticalSpacing"

public nonisolated(unsafe) let kCMFormatDescriptionLogTransferFunction_AppleLog: CFString = "com.apple.rec2020.apple-log"
public nonisolated(unsafe) let kCMFormatDescriptionLogTransferFunction_AppleLog2: CFString = "com.apple.apple-wide-gamut.apple-log"

public nonisolated(unsafe) let kCMFormatDescriptionProjectionKind_AppleImmersiveVideo: CFString = "AppleImmersiveVideo"
public nonisolated(unsafe) let kCMFormatDescriptionProjectionKind_Equirectangular: CFString = "Equirectangular"
public nonisolated(unsafe) let kCMFormatDescriptionProjectionKind_HalfEquirectangular: CFString = "HalfEquirectangular"
public nonisolated(unsafe) let kCMFormatDescriptionProjectionKind_ParametricImmersive: CFString = "ParametricImmersive"
public nonisolated(unsafe) let kCMFormatDescriptionProjectionKind_Rectilinear: CFString = "Rectilinear"

public nonisolated(unsafe) let kCMFormatDescriptionTransferFunction_ITU_R_2020: CFString = "ITU_R_2020"
public nonisolated(unsafe) let kCMFormatDescriptionTransferFunction_ITU_R_2100_HLG: CFString = "ITU_R_2100_HLG"
public nonisolated(unsafe) let kCMFormatDescriptionTransferFunction_ITU_R_709_2: CFString = "ITU_R_709_2"
public nonisolated(unsafe) let kCMFormatDescriptionTransferFunction_Linear: CFString = "Linear"
public nonisolated(unsafe) let kCMFormatDescriptionTransferFunction_SMPTE_240M_1995: CFString = "SMPTE_240M_1995"
public nonisolated(unsafe) let kCMFormatDescriptionTransferFunction_SMPTE_ST_2084_PQ: CFString = "SMPTE_ST_2084_PQ"
public nonisolated(unsafe) let kCMFormatDescriptionTransferFunction_SMPTE_ST_428_1: CFString = "SMPTE_ST_428_1"
public nonisolated(unsafe) let kCMFormatDescriptionTransferFunction_UseGamma: CFString = "UseGamma"
public nonisolated(unsafe) let kCMFormatDescriptionTransferFunction_sRGB: CFString = "IEC_sRGB"

public nonisolated(unsafe) let kCMFormatDescriptionVendor_Apple: CFString = "appl"

public nonisolated(unsafe) let kCMFormatDescriptionViewPackingKind_OverUnder: CFString = "OverUnder"
public nonisolated(unsafe) let kCMFormatDescriptionViewPackingKind_SideBySide: CFString = "SideBySide"

public nonisolated(unsafe) let kCMFormatDescriptionYCbCrMatrix_ITU_R_2020: CFString = "ITU_R_2020"
public nonisolated(unsafe) let kCMFormatDescriptionYCbCrMatrix_ITU_R_601_4: CFString = "ITU_R_601_4"
public nonisolated(unsafe) let kCMFormatDescriptionYCbCrMatrix_ITU_R_709_2: CFString = "ITU_R_709_2"
public nonisolated(unsafe) let kCMFormatDescriptionYCbCrMatrix_SMPTE_240M_1995: CFString = "SMPTE_240M_1995"

public let kCMMPEG2VideoProfile_HDV_1080i50: Int32 = 1751414323
public let kCMMPEG2VideoProfile_HDV_1080i60: Int32 = 1751414322
public let kCMMPEG2VideoProfile_HDV_1080p24: Int32 = 1751414326
public let kCMMPEG2VideoProfile_HDV_1080p25: Int32 = 1751414327
public let kCMMPEG2VideoProfile_HDV_1080p30: Int32 = 1751414328
public let kCMMPEG2VideoProfile_HDV_720p24: Int32 = 1751414324
public let kCMMPEG2VideoProfile_HDV_720p25: Int32 = 1751414325
public let kCMMPEG2VideoProfile_HDV_720p30: Int32 = 1751414321
public let kCMMPEG2VideoProfile_HDV_720p50: Int32 = 1751414369
public let kCMMPEG2VideoProfile_HDV_720p60: Int32 = 1751414329
public let kCMMPEG2VideoProfile_XDCAM_EX_1080i50_VBR35: Int32 = 2019849827
public let kCMMPEG2VideoProfile_XDCAM_EX_1080i60_VBR35: Int32 = 2019849826
public let kCMMPEG2VideoProfile_XDCAM_EX_1080p24_VBR35: Int32 = 2019849828
public let kCMMPEG2VideoProfile_XDCAM_EX_1080p25_VBR35: Int32 = 2019849829
public let kCMMPEG2VideoProfile_XDCAM_EX_1080p30_VBR35: Int32 = 2019849830
public let kCMMPEG2VideoProfile_XDCAM_EX_720p24_VBR35: Int32 = 2019849780
public let kCMMPEG2VideoProfile_XDCAM_EX_720p25_VBR35: Int32 = 2019849781
public let kCMMPEG2VideoProfile_XDCAM_EX_720p30_VBR35: Int32 = 2019849777
public let kCMMPEG2VideoProfile_XDCAM_EX_720p50_VBR35: Int32 = 2019849825
public let kCMMPEG2VideoProfile_XDCAM_EX_720p60_VBR35: Int32 = 2019849785
public let kCMMPEG2VideoProfile_XDCAM_HD422_1080i50_CBR50: Int32 = 2019833187
public let kCMMPEG2VideoProfile_XDCAM_HD422_1080i60_CBR50: Int32 = 2019833186
public let kCMMPEG2VideoProfile_XDCAM_HD422_1080p24_CBR50: Int32 = 2019833188
public let kCMMPEG2VideoProfile_XDCAM_HD422_1080p25_CBR50: Int32 = 2019833189
public let kCMMPEG2VideoProfile_XDCAM_HD422_1080p30_CBR50: Int32 = 2019833190
public let kCMMPEG2VideoProfile_XDCAM_HD422_540p: Int32 = 2019846194
public let kCMMPEG2VideoProfile_XDCAM_HD422_720p24_CBR50: Int32 = 2019833140
public let kCMMPEG2VideoProfile_XDCAM_HD422_720p25_CBR50: Int32 = 2019833141
public let kCMMPEG2VideoProfile_XDCAM_HD422_720p30_CBR50: Int32 = 2019833137
public let kCMMPEG2VideoProfile_XDCAM_HD422_720p50_CBR50: Int32 = 2019833185
public let kCMMPEG2VideoProfile_XDCAM_HD422_720p60_CBR50: Int32 = 2019833145
public let kCMMPEG2VideoProfile_XDCAM_HD_1080i50_VBR35: Int32 = 2019849779
public let kCMMPEG2VideoProfile_XDCAM_HD_1080i60_VBR35: Int32 = 2019849778
public let kCMMPEG2VideoProfile_XDCAM_HD_1080p24_VBR35: Int32 = 2019849782
public let kCMMPEG2VideoProfile_XDCAM_HD_1080p25_VBR35: Int32 = 2019849783
public let kCMMPEG2VideoProfile_XDCAM_HD_1080p30_VBR35: Int32 = 2019849784
public let kCMMPEG2VideoProfile_XDCAM_HD_540p: Int32 = 2019846244
public let kCMMPEG2VideoProfile_XF: Int32 = 2019981873

public let kCMMediaType_AuxiliaryPicture: CMMediaType = 0x6175_7876  // 'auxv'
public let kCMMediaType_TaggedBufferGroup: CMMediaType = 0x7462_6772  // 'tbgr'

public nonisolated(unsafe) let kCMMetadataFormatDescription_StructuralDependencyKey_DependencyIsInvalidFlag: CFString = "StructuralDependencyIsInvalidFlag"

public nonisolated(unsafe) let kCMMetadataFormatDescriptionKey_ConformingDataTypes: CFString = "MetadataKeyConformingDataTypes"
public nonisolated(unsafe) let kCMMetadataFormatDescriptionKey_DataType: CFString = "MetadataKeyDataType"
public nonisolated(unsafe) let kCMMetadataFormatDescriptionKey_DataTypeNamespace: CFString = "MetadataKeyDataTypeNameSpace"
public nonisolated(unsafe) let kCMMetadataFormatDescriptionKey_HumanReadableString: CFString = "MetadataKeyHumanReadableString"
public nonisolated(unsafe) let kCMMetadataFormatDescriptionKey_LanguageTag: CFString = "MetadataKeyLanguageTag"
public nonisolated(unsafe) let kCMMetadataFormatDescriptionKey_LocalID: CFString = "MetadataKeyLocalID"
public nonisolated(unsafe) let kCMMetadataFormatDescriptionKey_Namespace: CFString = "MetadataKeyNamespace"
public nonisolated(unsafe) let kCMMetadataFormatDescriptionKey_SetupData: CFString = "MetadataKeySetupData"
public nonisolated(unsafe) let kCMMetadataFormatDescriptionKey_StructuralDependency: CFString = "MetadataKeyStructuralDependency"
public nonisolated(unsafe) let kCMMetadataFormatDescriptionKey_Value: CFString = "MetadataKeyValue"

public nonisolated(unsafe) let kCMMetadataFormatDescriptionMetadataSpecificationKey_DataType: CFString = "MetadataDataType"
public nonisolated(unsafe) let kCMMetadataFormatDescriptionMetadataSpecificationKey_ExtendedLanguageTag: CFString = "MetadataExtendedLanguageTag"
public nonisolated(unsafe) let kCMMetadataFormatDescriptionMetadataSpecificationKey_HumanReadableString: CFString = "HumanReadableString"
public nonisolated(unsafe) let kCMMetadataFormatDescriptionMetadataSpecificationKey_Identifier: CFString = "MetadataIdentifier"
public nonisolated(unsafe) let kCMMetadataFormatDescriptionMetadataSpecificationKey_SetupData: CFString = "MetadataKeySetupData"
public nonisolated(unsafe) let kCMMetadataFormatDescriptionMetadataSpecificationKey_StructuralDependency: CFString = "StructuralDependency"

public let kCMMetadataFormatType_Boxed: CMMetadataFormatType = 0x6D65_6278  // 'mebx'
public let kCMMetadataFormatType_EMSG: CMMetadataFormatType = 0x656D_7367  // 'emsg'
public let kCMMetadataFormatType_ICY: CMMetadataFormatType = 0x6963_7920  // 'icy '
public let kCMMetadataFormatType_ID3: CMMetadataFormatType = 0x6964_3320  // 'id3 '

public let kCMMuxedStreamType_DV: CMMuxedStreamType = 0x6476_2020  // 'dv  '
public let kCMMuxedStreamType_EmbeddedDeviceScreenRecording: CMMuxedStreamType = 0x6973_7220  // 'isr '
public let kCMMuxedStreamType_MPEG1System: CMMuxedStreamType = 0x6D70_3173  // 'mp1s'
public let kCMMuxedStreamType_MPEG2Program: CMMuxedStreamType = 0x6D70_3270  // 'mp2p'
public let kCMMuxedStreamType_MPEG2Transport: CMMuxedStreamType = 0x6D70_3274  // 'mp2t'

public let kCMPixelFormat_16BE555: CMPixelFormatType = 0x0000_0010
public let kCMPixelFormat_16BE565: CMPixelFormatType = 0x4235_3635  // 'B565'
public let kCMPixelFormat_16LE555: CMPixelFormatType = 0x4C35_3535  // 'L555'
public let kCMPixelFormat_16LE5551: CMPixelFormatType = 0x3535_3531  // '5551'
public let kCMPixelFormat_16LE565: CMPixelFormatType = 0x4C35_3635  // 'L565'
public let kCMPixelFormat_24RGB: CMPixelFormatType = 0x0000_0018
public let kCMPixelFormat_32ARGB: CMPixelFormatType = 0x0000_0020
public let kCMPixelFormat_32BGRA: CMPixelFormatType = 0x4247_5241  // 'BGRA'
public let kCMPixelFormat_422YpCbCr10: CMPixelFormatType = 0x7632_3130  // 'v210'
public let kCMPixelFormat_422YpCbCr16: CMPixelFormatType = 0x7632_3136  // 'v216'
public let kCMPixelFormat_422YpCbCr8: CMPixelFormatType = 0x3276_7579  // '2vuy'
public let kCMPixelFormat_422YpCbCr8_yuvs: CMPixelFormatType = 0x7975_7673  // 'yuvs'
public let kCMPixelFormat_4444YpCbCrA8: CMPixelFormatType = 0x7634_3038  // 'v408'
public let kCMPixelFormat_444YpCbCr10: CMPixelFormatType = 0x7634_3130  // 'v410'
public let kCMPixelFormat_444YpCbCr8: CMPixelFormatType = 0x7633_3038  // 'v308'
public let kCMPixelFormat_8IndexedGray_WhiteIsZero: CMPixelFormatType = 0x0000_0028

public let kCMSubtitleFormatType_3GText: CMSubtitleFormatType = 0x7478_3367  // 'tx3g'
public let kCMSubtitleFormatType_WebVTT: CMSubtitleFormatType = 0x7776_7474  // 'wvtt'

public let kCMTextDisplayFlag_allSubtitlesForced: CMTextDisplayFlags = 0x80000000
public let kCMTextDisplayFlag_continuousKaraoke: CMTextDisplayFlags = 0x00000800
public let kCMTextDisplayFlag_fillTextRegion: CMTextDisplayFlags = 0x00040000
public let kCMTextDisplayFlag_forcedSubtitlesPresent: CMTextDisplayFlags = 0x40000000
public let kCMTextDisplayFlag_obeySubtitleFormatting: CMTextDisplayFlags = 0x20000000
public let kCMTextDisplayFlag_scrollDirectionMask: CMTextDisplayFlags = 0x00000180
public let kCMTextDisplayFlag_scrollDirection_bottomToTop: CMTextDisplayFlags = 0x00000000
public let kCMTextDisplayFlag_scrollDirection_leftToRight: CMTextDisplayFlags = 0x00000180
public let kCMTextDisplayFlag_scrollDirection_rightToLeft: CMTextDisplayFlags = 0x00000080
public let kCMTextDisplayFlag_scrollDirection_topToBottom: CMTextDisplayFlags = 0x00000100
public let kCMTextDisplayFlag_scrollIn: CMTextDisplayFlags = 0x00000020
public let kCMTextDisplayFlag_scrollOut: CMTextDisplayFlags = 0x00000040
public let kCMTextDisplayFlag_writeTextVertically: CMTextDisplayFlags = 0x00020000

public nonisolated(unsafe) let kCMTextFormatDescriptionColor_Alpha: CFString = "Alpha"
public nonisolated(unsafe) let kCMTextFormatDescriptionColor_Blue: CFString = "Blue"
public nonisolated(unsafe) let kCMTextFormatDescriptionColor_Green: CFString = "Green"
public nonisolated(unsafe) let kCMTextFormatDescriptionColor_Red: CFString = "Red"

public nonisolated(unsafe) let kCMTextFormatDescriptionExtension_BackgroundColor: CFString = "BackgroundColor"
public nonisolated(unsafe) let kCMTextFormatDescriptionExtension_DefaultFontName: CFString = "DefaultFontName"
public nonisolated(unsafe) let kCMTextFormatDescriptionExtension_DefaultStyle: CFString = "DefaultStyle"
public nonisolated(unsafe) let kCMTextFormatDescriptionExtension_DefaultTextBox: CFString = "DefaultTextBox"
public nonisolated(unsafe) let kCMTextFormatDescriptionExtension_DisplayFlags: CFString = "DisplayFlags"
public nonisolated(unsafe) let kCMTextFormatDescriptionExtension_FontTable: CFString = "FontTable"
public nonisolated(unsafe) let kCMTextFormatDescriptionExtension_HorizontalJustification: CFString = "HorizontalJustification"
public nonisolated(unsafe) let kCMTextFormatDescriptionExtension_TextJustification: CFString = "TextJustification"
public nonisolated(unsafe) let kCMTextFormatDescriptionExtension_VerticalJustification: CFString = "VerticalJustification"

public nonisolated(unsafe) let kCMTextFormatDescriptionRect_Bottom: CFString = "Bottom"
public nonisolated(unsafe) let kCMTextFormatDescriptionRect_Left: CFString = "Left"
public nonisolated(unsafe) let kCMTextFormatDescriptionRect_Right: CFString = "Right"
public nonisolated(unsafe) let kCMTextFormatDescriptionRect_Top: CFString = "Top"

public nonisolated(unsafe) let kCMTextFormatDescriptionStyle_Ascent: CFString = "Ascent"
public nonisolated(unsafe) let kCMTextFormatDescriptionStyle_EndChar: CFString = "EndChar"
public nonisolated(unsafe) let kCMTextFormatDescriptionStyle_Font: CFString = "Font"
public nonisolated(unsafe) let kCMTextFormatDescriptionStyle_FontFace: CFString = "FontFace"
public nonisolated(unsafe) let kCMTextFormatDescriptionStyle_FontSize: CFString = "FontSize"
public nonisolated(unsafe) let kCMTextFormatDescriptionStyle_ForegroundColor: CFString = "ForegroundColor"
public nonisolated(unsafe) let kCMTextFormatDescriptionStyle_Height: CFString = "Height"
public nonisolated(unsafe) let kCMTextFormatDescriptionStyle_StartChar: CFString = "StartChar"

public let kCMTextFormatType_3GText: CMTextFormatType = 0x7478_3367  // 'tx3g'
public let kCMTextFormatType_QTText: CMTextFormatType = 0x7465_7874  // 'text'

public let kCMTextJustification_bottom_right: CMTextJustificationValue = -1
public let kCMTextJustification_centered: CMTextJustificationValue = 1
public let kCMTextJustification_left_top: CMTextJustificationValue = 0

public let kCMTimeCodeFlag_24HourMax: UInt32 = 2
public let kCMTimeCodeFlag_DropFrame: UInt32 = 1
public let kCMTimeCodeFlag_NegTimesOK: UInt32 = 4

public nonisolated(unsafe) let kCMTimeCodeFormatDescriptionExtension_SourceReferenceName: CFString = "TimeCode_SourceReferenceName"

public nonisolated(unsafe) let kCMTimeCodeFormatDescriptionKey_LangCode: CFString = "TimeCode_SourceReferenceName_LangCode"
public nonisolated(unsafe) let kCMTimeCodeFormatDescriptionKey_Value: CFString = "TimeCode_SourceReferenceName_Value"

public let kCMTimeCodeFormatType_Counter32: CMTimeCodeFormatType = 0x636E_3332  // 'cn32'
public let kCMTimeCodeFormatType_Counter64: CMTimeCodeFormatType = 0x636E_3634  // 'cn64'
public let kCMTimeCodeFormatType_TimeCode32: CMTimeCodeFormatType = 0x746D_6364  // 'tmcd'
public let kCMTimeCodeFormatType_TimeCode64: CMTimeCodeFormatType = 0x7463_3634  // 'tc64'

public let kCMVideoCodecType_422YpCbCr8: CMVideoCodecType = 0x3276_7579  // '2vuy'
public let kCMVideoCodecType_Animation: CMVideoCodecType = 0x726C_6520  // 'rle '
public let kCMVideoCodecType_AppleProRes422HQ: CMVideoCodecType = 0x6170_6368  // 'apch'
public let kCMVideoCodecType_AppleProRes422LT: CMVideoCodecType = 0x6170_6373  // 'apcs'
public let kCMVideoCodecType_AppleProRes422Proxy: CMVideoCodecType = 0x6170_636F  // 'apco'
public let kCMVideoCodecType_AppleProRes4444XQ: CMVideoCodecType = 0x6170_3478  // 'ap4x'
public let kCMVideoCodecType_AppleProResRAW: CMVideoCodecType = 0x6170_726E  // 'aprn'
public let kCMVideoCodecType_AppleProResRAWHQ: CMVideoCodecType = 0x6170_7268  // 'aprh'
public let kCMVideoCodecType_Cinepak: CMVideoCodecType = 0x6376_6964  // 'cvid'
public let kCMVideoCodecType_DVCNTSC: CMVideoCodecType = 0x6476_6320  // 'dvc '
public let kCMVideoCodecType_DVCPAL: CMVideoCodecType = 0x6476_6370  // 'dvcp'
public let kCMVideoCodecType_DVCPROHD1080i50: CMVideoCodecType = 0x6476_6835  // 'dvh5'
public let kCMVideoCodecType_DVCPROHD1080i60: CMVideoCodecType = 0x6476_6836  // 'dvh6'
public let kCMVideoCodecType_DVCPROHD1080p25: CMVideoCodecType = 0x6476_6832  // 'dvh2'
public let kCMVideoCodecType_DVCPROHD1080p30: CMVideoCodecType = 0x6476_6833  // 'dvh3'
public let kCMVideoCodecType_DVCPROHD720p50: CMVideoCodecType = 0x6476_6871  // 'dvhq'
public let kCMVideoCodecType_DVCPROHD720p60: CMVideoCodecType = 0x6476_6870  // 'dvhp'
public let kCMVideoCodecType_DVCPro50NTSC: CMVideoCodecType = 0x6476_356E  // 'dv5n'
public let kCMVideoCodecType_DVCPro50PAL: CMVideoCodecType = 0x6476_3570  // 'dv5p'
public let kCMVideoCodecType_DVCProPAL: CMVideoCodecType = 0x6476_7070  // 'dvpp'
public let kCMVideoCodecType_DepthHEVC: CMVideoCodecType = 0x6465_7068  // 'deph'
public let kCMVideoCodecType_DisparityHEVC: CMVideoCodecType = 0x6469_7368  // 'dish'
public let kCMVideoCodecType_DolbyVisionHEVC: CMVideoCodecType = 0x6476_6831  // 'dvh1'
public let kCMVideoCodecType_H263: CMVideoCodecType = 0x6832_3633  // 'h263'
public let kCMVideoCodecType_HEVCWithAlpha: CMVideoCodecType = 0x6D75_7861  // 'muxa'
public let kCMVideoCodecType_JPEG_OpenDML: CMVideoCodecType = 0x646D_6231  // 'dmb1'
public let kCMVideoCodecType_JPEG_XL: CMVideoCodecType = 0x6A78_6C63  // 'jxlc'
public let kCMVideoCodecType_MPEG1Video: CMVideoCodecType = 0x6D70_3176  // 'mp1v'
public let kCMVideoCodecType_MPEG2Video: CMVideoCodecType = 0x6D70_3276  // 'mp2v'
public let kCMVideoCodecType_SorensonVideo: CMVideoCodecType = 0x5356_5131  // 'SVQ1'
public let kCMVideoCodecType_SorensonVideo3: CMVideoCodecType = 0x5356_5133  // 'SVQ3'
