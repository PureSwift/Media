import CoreMedia
import CoreVideo
import Foundation
import Synchronization
import Testing
import VideoToolbox

/// What VideoToolbox says of itself, and its smaller parts, by Apple's on
/// its platforms, and by this package's on Linux.
@Suite struct VideoToolboxConformanceTests {

    private static func compression(_ codec: CMVideoCodecType = kCMVideoCodecType_H264) -> VTCompressionSession {
        var made: VTCompressionSession?
        VTCompressionSessionCreate(
            allocator: nil, width: 320, height: 240, codecType: codec, encoderSpecification: nil, imageBufferAttributes: nil,
            compressedDataAllocator: nil, outputCallback: nil, refcon: nil, compressionSessionOut: &made)
        return made!
    }

    private static func buffer(width: Int = 320, height: Int = 240) -> CVPixelBuffer {
        var made: CVPixelBuffer?
        CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_32BGRA, nil, &made)
        return made!
    }

    private static func property(_ properties: CFDictionary?, _ key: CFString) -> [String: Any]? {
        (properties as? [String: Any])?[key as String] as? [String: Any]
    }

    // MARK: Properties

    @Test func compressionProperties() {
        var properties: CFDictionary?
        #expect(VTSessionCopySupportedPropertyDictionary(Self.compression(), supportedPropertyDictionaryOut: &properties) == noErr)
        for (key, type) in [
            (kVTCompressionPropertyKey_AllowFrameReordering, kVTPropertyType_Boolean), (kVTCompressionPropertyKey_RealTime, kVTPropertyType_Boolean),
            (kVTCompressionPropertyKey_AverageBitRate, kVTPropertyType_Number), (kVTCompressionPropertyKey_MaxKeyFrameInterval, kVTPropertyType_Number),
            (kVTCompressionPropertyKey_ProfileLevel, kVTPropertyType_Enumeration), (kVTCompressionPropertyKey_YCbCrMatrix, kVTPropertyType_Enumeration),
        ] {
            let property = Self.property(properties, key)
            #expect(property?[kVTPropertyTypeKey as String] as? String == type as String)
            #expect(property?[kVTPropertyReadWriteStatusKey as String] as? String == "ReadWrite")
        }
        let matrices = Self.property(properties, kVTCompressionPropertyKey_YCbCrMatrix)?[kVTPropertySupportedValueListKey as String] as? [String]
        #expect(matrices?.contains("ITU_R_709_2") == true)
        #expect(Self.property(properties, kVTCompressionPropertyKey_MultiPassStorage) != nil)
    }

    @Test func transferProperties() {
        var session: VTPixelTransferSession?
        VTPixelTransferSessionCreate(allocator: nil, pixelTransferSessionOut: &session)
        var properties: CFDictionary?
        #expect(VTSessionCopySupportedPropertyDictionary(session!, supportedPropertyDictionaryOut: &properties) == noErr)
        let modes = Self.property(properties, kVTPixelTransferPropertyKey_ScalingMode)?[kVTPropertySupportedValueListKey as String] as? [String]
        #expect(modes == ["Normal", "CropSourceToCleanAperture", "Letterbox", "Trim"])
        #expect(Self.property(properties, kVTPixelTransferPropertyKey_DestinationCleanAperture) != nil)
        #expect(VTSessionCopySerializableProperties(session!, allocator: nil, dictionaryOut: &properties) == kVTParameterErr)
        #expect(VTSessionCopySerializableProperties(Self.compression(), allocator: nil, dictionaryOut: &properties) == noErr)
    }

    // MARK: Encoders

    @Test func encoders() {
        var list: CFArray?
        #expect(VTCopyVideoEncoderList(nil, &list) == noErr)
        let encoders = (list as? [Any])?.compactMap { $0 as? [String: Any] } ?? []
        let encoder = encoders.first { ($0[kVTVideoEncoderList_CodecType as String] as? NSNumber)?.uint32Value == kCMVideoCodecType_H264 }
        #expect(encoder?[kVTVideoEncoderList_CodecName as String] as? String == "H.264")
        #expect(encoder?[kVTVideoEncoderList_EncoderID as String] is String)
        #expect(encoder?[kVTVideoEncoderList_DisplayName as String] is String)

        var identifier: CFString?, properties: CFDictionary?
        #expect(VTCopySupportedPropertyDictionaryForEncoder(
            width: 320, height: 240, codecType: kCMVideoCodecType_H264, encoderSpecification: nil, encoderIDOut: &identifier,
            supportedPropertiesOut: &properties) == noErr)
        #expect(identifier != nil)
        #expect(Self.property(properties, kVTCompressionPropertyKey_AverageBitRate) != nil)
        #expect(VTCopySupportedPropertyDictionaryForEncoder(
            width: 320, height: 240, codecType: 0x7878_7878, encoderSpecification: nil, encoderIDOut: &identifier,
            supportedPropertiesOut: &properties) == kVTCouldNotFindVideoEncoderErr)
    }

    @available(macOS 14, iOS 17, tvOS 17, watchOS 10, visionOS 1, *)
    @Test func encodingPicturesThatGoTogether() {
        let session = Self.compression()
        final class Statuses: Sendable { let all = Mutex<[OSStatus]>([]) }
        let statuses = Statuses()
        func encode(_ buffers: [CMTaggedBuffer]) -> OSStatus {
            VTCompressionSessionEncodeMultiImageFrame(
                session, taggedBuffers: buffers, presentationTimeStamp: .zero, duration: .invalid, frameProperties: nil, infoFlagsOut: nil
            ) { status, _, sample in
                #expect(sample == nil)
                statuses.all.withLock { $0.append(status) }
            }
        }
        #expect(encode([]) == kVTParameterErr)
        #expect(encode([
            CMTaggedBuffer(tags: [.videoLayerID(0), .stereoView(.leftEye)], pixelBuffer: Self.buffer()),
            CMTaggedBuffer(tags: [.videoLayerID(1), .stereoView(.rightEye)], pixelBuffer: Self.buffer()),
        ]) == noErr)
        VTCompressionSessionCompleteFrames(session, untilPresentationTimeStamp: .invalid)
        #expect(statuses.all.withLock { $0 } == [-12782])
    }

    // MARK: Tags

    @available(macOS 14, iOS 17, tvOS 17, watchOS 10, visionOS 1, *)
    @Test func tags() {
        #expect(CMTag.mediaType(.video).description == "{category:'mdia' value:'vide' <OSType>}")
        #expect(CMTag.trackID(5).description == "{category:'trak' value:5 <int64>}")
        #expect(CMTag.stereoView([.leftEye, .rightEye]).description == "{category:'eyes' value:0x3 <flags>}")
        #expect(CMTag.projectionType(.halfEquirectangular).rawTagValue == .osType(0x6865_7175))
        #expect(CMTag.packingType(.sideBySide).rawTagValue == .osType(0x7369_6465))
        #expect(CMTag.stereoViewInterpretation(.additionalViews).rawTagValue == .flags(2))
        #expect(CMPackingType.overUnder.rawValue == 0x6F76_6572)
        let tags: [CMTag] = [.videoLayerID(7), .trackID(2)]
        #expect(tags.firstValue(matchingCategory: .trackID) == 2)
        #expect(tags.firstValue(matchingCategory: .pixelFormat) == nil)
        #expect(tags.filter(matchingCategory: .videoLayerID).map(\.value) == [7])
        #expect(tags[0] == .videoLayerID(7))
        #expect(tags[0] != .channelID(7))
        #expect(tags[1].value(onlyIfMatching: .trackID) == 2)
    }

    // MARK: Extensions

    @Test func extensions() throws {
        guard #available(macOS 15, *) else { return }
        #if os(macOS) || os(Linux)
        let description = try CMFormatDescription(videoCodecType: .h264, width: 64, height: 64)
        #expect(throws: NSError(domain: NSOSStatusErrorDomain, code: -19510)) { try VTVideoDecoderExtensionProperties(description) }
        #expect(throws: NSError(domain: NSOSStatusErrorDomain, code: -19510)) { try VTRAWProcessorExtensionProperties(description) }
        #expect(throws: NSError(domain: NSOSStatusErrorDomain, code: -12907)) {
            try VTRAWProcessingSession(formatDescription: description, outputPixelBufferAttributes: [:])
        }
        #endif
    }

    @available(macOS 15.4, iOS 26, *)
    @Test func frameProcessorErrors() {
        #if os(macOS) || os(iOS) || os(Linux)
        #expect(VTFrameProcessorError.errorDomain == "VTFrameProcessorErrorDomain")
        #expect((VTFrameProcessorError(.sessionNotStarted) as NSError).code == -19732)
        #expect((VTFrameProcessorError(.assetDownloadFailed) as NSError).code == -19743)
        #expect(VTFrameProcessorError.Code(rawValue: -19741) == .invalidParameterError)
        #endif
    }
}
