import Foundation

/// What encodes here: libavcodec's H.264, which is x264.
private let encoderID = "org.videolan.x264"

/// Copies a list of the encoders there are, each a dictionary of its codec,
/// name and abilities.
@discardableResult
public func VTCopyVideoEncoderList(_ options: CFDictionary?, _ listOfVideoEncodersOut: UnsafeMutablePointer<CFArray?>) -> OSStatus {
    guard encoderIsThere() else {
        listOfVideoEncodersOut.pointee = [] as NSArray
        return noErr
    }
    let encoder: [String: Any] = [
        kVTVideoEncoderList_CodecType as String: NSNumber(value: kCMVideoCodecType_H264),
        kVTVideoEncoderList_CodecName as String: "H.264",
        kVTVideoEncoderList_EncoderID as String: encoderID,
        kVTVideoEncoderList_EncoderName as String: "x264 H.264",
        kVTVideoEncoderList_DisplayName as String: "x264 H.264",
        kVTVideoEncoderList_PerformanceRating as String: NSNumber(value: 200),
        kVTVideoEncoderList_SupportsFrameReordering as String: NSNumber(value: true),
    ]
    listOfVideoEncodersOut.pointee = [encoder] as NSArray
    return noErr
}

/// Copies the encoder there is for a codec and size, and its properties:
/// `kVTCouldNotFindVideoEncoderErr` for a codec with none.
@discardableResult
public func VTCopySupportedPropertyDictionaryForEncoder(
    width: Int32,
    height: Int32,
    codecType: CMVideoCodecType,
    encoderSpecification: CFDictionary?,
    encoderIDOut: UnsafeMutablePointer<CFString?>?,
    supportedPropertiesOut: UnsafeMutablePointer<CFDictionary?>?
) -> OSStatus {
    encoderIDOut?.pointee = nil
    supportedPropertiesOut?.pointee = nil
    guard codecType == kCMVideoCodecType_H264, encoderIsThere() else { return kVTCouldNotFindVideoEncoderErr }
    encoderIDOut?.pointee = encoderID as NSString
    supportedPropertiesOut?.pointee = VTCompressionSession.supported as NSDictionary
    return noErr
}

/// Whether libavcodec was built with x264.
private func encoderIsThere() -> Bool {
    var session: VTCompressionSession?
    return VTCompressionSessionCreate(
        allocator: nil, width: 64, height: 64, codecType: kCMVideoCodecType_H264, encoderSpecification: nil, imageBufferAttributes: nil,
        compressedDataAllocator: nil, outputCallback: nil, refcon: nil, compressionSessionOut: &session
    ) == noErr
}
