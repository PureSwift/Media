// Metadata's identifiers, key spaces and data types, by their names.

public nonisolated(unsafe) let kCMMetadataBaseDataType_AffineTransformF64: CFString = "com.apple.metadata.affine-transform-float64"
public nonisolated(unsafe) let kCMMetadataBaseDataType_BMP: CFString = "com.apple.metadata.datatype.BMP"
public nonisolated(unsafe) let kCMMetadataBaseDataType_DimensionsF32: CFString = "com.apple.metadata.datatype.dimensions-float32"
public nonisolated(unsafe) let kCMMetadataBaseDataType_ExtendedRasterRectangleValue: CFString = "com.apple.metadata.datatype.extended-raster-rectangle-value"
public nonisolated(unsafe) let kCMMetadataBaseDataType_Float32: CFString = "com.apple.metadata.datatype.float32"
public nonisolated(unsafe) let kCMMetadataBaseDataType_Float64: CFString = "com.apple.metadata.datatype.float64"
public nonisolated(unsafe) let kCMMetadataBaseDataType_GIF: CFString = "com.apple.metadata.datatype.GIF"
public nonisolated(unsafe) let kCMMetadataBaseDataType_ISOLatin1: CFString = "com.apple.metadata.datatype.ISO-8859-1"
public nonisolated(unsafe) let kCMMetadataBaseDataType_JPEG: CFString = "com.apple.metadata.datatype.JPEG"
public nonisolated(unsafe) let kCMMetadataBaseDataType_JSON: CFString = "com.apple.metadata.datatype.JSON"
public nonisolated(unsafe) let kCMMetadataBaseDataType_MacRoman: CFString = "com.apple.metadata.datatype.MacRoman"
public nonisolated(unsafe) let kCMMetadataBaseDataType_PNG: CFString = "com.apple.metadata.datatype.PNG"
public nonisolated(unsafe) let kCMMetadataBaseDataType_PerspectiveTransformF64: CFString = "com.apple.metadata.perspective-transform-float64"
public nonisolated(unsafe) let kCMMetadataBaseDataType_PointF32: CFString = "com.apple.metadata.datatype.point-float32"
public nonisolated(unsafe) let kCMMetadataBaseDataType_PolygonF32: CFString = "com.apple.metadata.datatype.polygon-float32"
public nonisolated(unsafe) let kCMMetadataBaseDataType_PolylineF32: CFString = "com.apple.metadata.datatype.polyline-float32"
public nonisolated(unsafe) let kCMMetadataBaseDataType_RasterRectangleValue: CFString = "com.apple.metadata.datatype.raster-rectangle-value"
public nonisolated(unsafe) let kCMMetadataBaseDataType_RawData: CFString = "com.apple.metadata.datatype.raw-data"
public nonisolated(unsafe) let kCMMetadataBaseDataType_RectF32: CFString = "com.apple.metadata.datatype.rectangle-float32"
public nonisolated(unsafe) let kCMMetadataBaseDataType_SInt16: CFString = "com.apple.metadata.datatype.int16"
public nonisolated(unsafe) let kCMMetadataBaseDataType_SInt32: CFString = "com.apple.metadata.datatype.int32"
public nonisolated(unsafe) let kCMMetadataBaseDataType_SInt64: CFString = "com.apple.metadata.datatype.int64"
public nonisolated(unsafe) let kCMMetadataBaseDataType_SInt8: CFString = "com.apple.metadata.datatype.int8"
public nonisolated(unsafe) let kCMMetadataBaseDataType_UInt16: CFString = "com.apple.metadata.datatype.uint16"
public nonisolated(unsafe) let kCMMetadataBaseDataType_UInt32: CFString = "com.apple.metadata.datatype.uint32"
public nonisolated(unsafe) let kCMMetadataBaseDataType_UInt64: CFString = "com.apple.metadata.datatype.uint64"
public nonisolated(unsafe) let kCMMetadataBaseDataType_UInt8: CFString = "com.apple.metadata.datatype.uint8"
public nonisolated(unsafe) let kCMMetadataBaseDataType_UTF16: CFString = "com.apple.metadata.datatype.UTF-16"
public nonisolated(unsafe) let kCMMetadataBaseDataType_UTF8: CFString = "com.apple.metadata.datatype.UTF-8"

public nonisolated(unsafe) let kCMMetadataDataType_QuickTimeMetadataDirection: CFString = "com.apple.quicktime.direction"
public nonisolated(unsafe) let kCMMetadataDataType_QuickTimeMetadataLocation_ISO6709: CFString = "com.apple.quicktime.location.ISO6709"
public nonisolated(unsafe) let kCMMetadataDataType_QuickTimeMetadataMilliLux: CFString = "com.apple.quicktime.milli-lux"
public nonisolated(unsafe) let kCMMetadataDataType_QuickTimeMetadataSMPTE2094_50: CFString = "com.apple.quicktime.smpte2094-50"
public nonisolated(unsafe) let kCMMetadataDataType_QuickTimeMetadataUUID: CFString = "com.apple.quicktime.uuid"

public let kCMMetadataDataTypeRegistryError_AllocationFailed: OSStatus = -16310
public let kCMMetadataDataTypeRegistryError_BadDataTypeIdentifier: OSStatus = -16312
public let kCMMetadataDataTypeRegistryError_DataTypeAlreadyRegistered: OSStatus = -16313
public let kCMMetadataDataTypeRegistryError_MultipleConformingBaseTypes: OSStatus = -16315
public let kCMMetadataDataTypeRegistryError_RequiredParameterMissing: OSStatus = -16311
public let kCMMetadataDataTypeRegistryError_RequiresConformingBaseType: OSStatus = -16314

public nonisolated(unsafe) let kCMMetadataIdentifier_ITUT_T35MetadataSMPTE2094_50: CFString = "it35/B500900001:SMPTE-ST2094-50"
public nonisolated(unsafe) let kCMMetadataIdentifier_QuickTimeMetadataDirection_Facing: CFString = "mdta/com.apple.quicktime.direction.facing"
public nonisolated(unsafe) let kCMMetadataIdentifier_QuickTimeMetadataDisplayMaskRectangleMono: CFString = "mdta/com.apple.quicktime.video.display-mask-rect.mono"
public nonisolated(unsafe) let kCMMetadataIdentifier_QuickTimeMetadataDisplayMaskRectangleStereoLeft: CFString = "mdta/com.apple.quicktime.video.display-mask-rect.stereo-left"
public nonisolated(unsafe) let kCMMetadataIdentifier_QuickTimeMetadataDisplayMaskRectangleStereoRight: CFString = "mdta/com.apple.quicktime.video.display-mask-rect.stereo-right"
public nonisolated(unsafe) let kCMMetadataIdentifier_QuickTimeMetadataLivePhotoStillImageTransform: CFString = "mdta/com.apple.quicktime.live-photo-still-image-transform"
public nonisolated(unsafe) let kCMMetadataIdentifier_QuickTimeMetadataLivePhotoStillImageTransformReferenceDimensions: CFString = "mdta/com.apple.quicktime.live-photo-still-image-transform-reference-dimensions"
public nonisolated(unsafe) let kCMMetadataIdentifier_QuickTimeMetadataLocation_ISO6709: CFString = "mdta/com.apple.quicktime.location.ISO6709"
public nonisolated(unsafe) let kCMMetadataIdentifier_QuickTimeMetadataPreferredAffineTransform: CFString = "mdta/com.apple.quicktime.preferred-affine-transform"
public nonisolated(unsafe) let kCMMetadataIdentifier_QuickTimeMetadataPresentationImmersiveMedia: CFString = "mdta/com.apple.quicktime.video.presentation.immersive-media"
public nonisolated(unsafe) let kCMMetadataIdentifier_QuickTimeMetadataSceneIlluminance: CFString = "mdta/com.apple.quicktime.scene-illuminance"
public nonisolated(unsafe) let kCMMetadataIdentifier_QuickTimeMetadataSegmentIdentifier: CFString = "mdta/com.apple.quicktime.segment-identifier"
public nonisolated(unsafe) let kCMMetadataIdentifier_QuickTimeMetadataSpatialAudioMix: CFString = "mdta/com.apple.quicktime.cinematic-audio"
public nonisolated(unsafe) let kCMMetadataIdentifier_QuickTimeMetadataVideoOrientation: CFString = "mdta/com.apple.quicktime.video-orientation"

public let kCMMetadataIdentifierError_AllocationFailed: OSStatus = -16300
public let kCMMetadataIdentifierError_BadIdentifier: OSStatus = -16307
public let kCMMetadataIdentifierError_BadKey: OSStatus = -16302
public let kCMMetadataIdentifierError_BadKeyLength: OSStatus = -16303
public let kCMMetadataIdentifierError_BadKeySpace: OSStatus = -16306
public let kCMMetadataIdentifierError_BadKeyType: OSStatus = -16304
public let kCMMetadataIdentifierError_BadNumberKey: OSStatus = -16305
public let kCMMetadataIdentifierError_NoKeyValueAvailable: OSStatus = -16308
public let kCMMetadataIdentifierError_RequiredParameterMissing: OSStatus = -16301

public nonisolated(unsafe) let kCMMetadataKeySpace_HLSDateRange: CFString = "lsdr"
public nonisolated(unsafe) let kCMMetadataKeySpace_ID3: CFString = "org.id3"
public nonisolated(unsafe) let kCMMetadataKeySpace_ISOUserData: CFString = "uiso"
public nonisolated(unsafe) let kCMMetadataKeySpace_Icy: CFString = "icy"
public nonisolated(unsafe) let kCMMetadataKeySpace_QuickTimeMetadata: CFString = "mdta"
public nonisolated(unsafe) let kCMMetadataKeySpace_QuickTimeUserData: CFString = "udta"
public nonisolated(unsafe) let kCMMetadataKeySpace_iTunes: CFString = "itsk"
