import CoreMedia
import Foundation
import Testing

/// Format descriptions as the bytes of a movie's sample descriptions, by
/// Apple's CoreMedia on its platforms and by this package's on Linux.
@Suite struct FormatDescriptionBridgeConformanceTests {

    /// The encoding of a codec's name.
    private let macRoman: CFStringEncoding = 0

    private func data(_ hex: String) -> Data {
        var bytes = Data()
        var index = hex.startIndex
        while index < hex.endIndex {
            let next = hex.index(index, offsetBy: 2)
            bytes.append(UInt8(hex[index..<next], radix: 16)!)
            index = next
        }
        return bytes
    }

    private func bytes(_ body: (inout CMBlockBuffer?) -> OSStatus) throws -> Data {
        var buffer: CMBlockBuffer?
        #expect(body(&buffer) == noErr)
        return try #require(buffer).dataBytes()
    }

    private func made(_ data: Data, _ body: (UnsafePointer<UInt8>, Int, inout CMFormatDescription?) -> OSStatus) throws -> CMFormatDescription {
        var format: CMFormatDescription?
        let status = data.withUnsafeBytes { body($0.bindMemory(to: UInt8.self).baseAddress!, $0.count, &format) }
        #expect(status == noErr)
        return try #require(format)
    }

    @Test func videoIsAnImageDescription() throws {
        let sets = [data("27640028ac56501e0089f966a020202040"), data("28ee3cb0")]
        let format = try CMFormatDescription(h264ParameterSets: sets)
        #expect(format.nalUnitHeaderLength == 4 && Array(format.parameterSets) == sets)
        let dimensions = format.dimensions
        #expect(dimensions.width > 0 && dimensions.height > 0)
        for flavor in [nil, CMImageDescriptionFlavor.isoFamily] {
            let bytes = try bytes {
                CMVideoFormatDescriptionCopyAsBigEndianImageDescriptionBlockBuffer(
                    allocator: nil, videoFormatDescription: format, stringEncoding: macRoman, flavor: flavor,
                    blockBufferOut: &$0)
            }
            #expect(bytes.prefix(4).reduce(0) { $0 << 8 | Int($1) } == bytes.count)
            #expect(bytes[4..<8] == Data("avc1".utf8))
            let again = try made(bytes) {
                CMVideoFormatDescriptionCreateFromBigEndianImageDescriptionData(
                    allocator: nil, bigEndianImageDescriptionData: $0, size: $1, stringEncoding: macRoman, flavor: flavor,
                    formatDescriptionOut: &$2)
            }
            #expect(again.mediaSubType == .h264 && again.dimensions.width == dimensions.width && again.dimensions.height == dimensions.height)
            #expect(Array(again.parameterSets) == sets)
        }
    }

    @Test func audioIsASoundDescription() throws {
        let format = try CMFormatDescription(audioStreamBasicDescription: AudioStreamBasicDescription(
            mSampleRate: 44100, mFormatID: kAudioFormatLinearPCM, mFormatFlags: 12, mBytesPerPacket: 4, mFramesPerPacket: 1,
            mBytesPerFrame: 4, mChannelsPerFrame: 2, mBitsPerChannel: 16, mReserved: 0))
        let bytes = try bytes {
            CMAudioFormatDescriptionCopyAsBigEndianSoundDescriptionBlockBuffer(
                allocator: nil, audioFormatDescription: format, flavor: nil, blockBufferOut: &$0)
        }
        let again = try made(bytes) {
            CMAudioFormatDescriptionCreateFromBigEndianSoundDescriptionData(
                allocator: nil, bigEndianSoundDescriptionData: $0, size: $1, flavor: nil, formatDescriptionOut: &$2)
        }
        let description = try #require(again.audioStreamBasicDescription)
        #expect(description.mSampleRate == 44100 && description.mFormatID == kAudioFormatLinearPCM)
        #expect(description.mChannelsPerFrame == 2 && description.mBitsPerChannel == 16 && description.mBytesPerFrame == 4)
    }

    @Test func timeCodesAreDescribed() throws {
        let format = try CMFormatDescription(
            timeCodeFormatType: .timeCode32, frameDuration: CMTime(value: 1001, timescale: 30000), frameQuanta: 30, flags: [.dropFrame])
        #expect(format.frameQuanta == 30 && format.timeCodeFlags == .dropFrame)
        let bytes = try bytes {
            CMTimeCodeFormatDescriptionCopyAsBigEndianTimeCodeDescriptionBlockBuffer(
                allocator: nil, timeCodeFormatDescription: format, flavor: nil, blockBufferOut: &$0)
        }
        let again = try made(bytes) {
            CMTimeCodeFormatDescriptionCreateFromBigEndianTimeCodeDescriptionData(
                allocator: nil, bigEndianTimeCodeDescriptionData: $0, size: $1, flavor: nil, formatDescriptionOut: &$2)
        }
        #expect(again.frameDuration == CMTime(value: 1001, timescale: 30000))
        #expect(again.frameQuanta == 30 && again.timeCodeFlags == .dropFrame)
        // Its words are swapped in place, and swapped back.
        var swapped = bytes
        swapped.withUnsafeMutableBytes {
            let pointer = $0.bindMemory(to: UInt8.self).baseAddress!
            #expect(CMSwapBigEndianTimeCodeDescriptionToHost(pointer, bytes.count) == noErr)
        }
        #expect(swapped != bytes && swapped.prefix(4) == Data(bytes.prefix(4).reversed()))
        swapped.withUnsafeMutableBytes {
            let pointer = $0.bindMemory(to: UInt8.self).baseAddress!
            #expect(CMSwapHostEndianTimeCodeDescriptionToBig(pointer, bytes.count) == noErr)
        }
        #expect(swapped == bytes)
    }

    @Test func extensionsAreValues() throws {
        var extensions = CMFormatDescription.Extensions()
        extensions[.colorPrimaries] = .colorPrimaries(.p3_D65)
        extensions[.pixelAspectRatio] = .pixelAspectRatio(horizontalSpacing: 4, verticalSpacing: 3)
        extensions[.cleanAperture] = .cleanAperture(width: 80, height: 50, horizontalOffet: 0, verticalOffset: 0)
        let format = try CMFormatDescription(videoCodecType: .proRes422, width: 100, height: 60, extensions: extensions)
        #expect(format.extensions[.colorPrimaries]?.propertyListRepresentation as? String == "P3_D65")
        let ratio = format.extensions[.pixelAspectRatio]?.propertyListRepresentation as? NSDictionary
        #expect(ratio == ["HorizontalSpacing": 4, "VerticalSpacing": 3])
        #expect(format.cleanAperture(originIsAtTopLeft: true) == CGRect(x: 10, y: 5, width: 80, height: 50))
    }

    /// A description of 720 by 480 pictures.
    private func picture(_ extensions: [CMFormatDescription.Extensions.Key: CMFormatDescription.Extensions.Value]) throws -> CMFormatDescription {
        var all = CMFormatDescription.Extensions()
        for (key, value) in extensions { all[key] = value }
        return try CMFormatDescription(videoCodecType: .h264, width: 720, height: 480, extensions: all)
    }

    @Test func picturesShowAtTheirAspectRatioAndCleanAperture() throws {
        let format = try picture([
            .pixelAspectRatio: .pixelAspectRatio(horizontalSpacing: 4, verticalSpacing: 3),
            .cleanAperture: .cleanAperture(width: 600, height: 400, horizontalOffet: 10, verticalOffset: 5),
        ])
        #expect(format.presentationDimensions() == CGSize(width: 800, height: 400))
        #expect(format.presentationDimensions(useCleanAperture: false) == CGSize(width: 960, height: 480))
        #expect(format.presentationDimensions(usePixelAspectRatio: false) == CGSize(width: 600, height: 400))
        #expect(format.presentationDimensions(usePixelAspectRatio: false, useCleanAperture: false) == CGSize(width: 720, height: 480))
        #expect(format.cleanAperture(originIsAtTopLeft: true) == CGRect(x: 70, y: 45, width: 600, height: 400))
        #expect(format.cleanAperture(originIsAtTopLeft: false) == CGRect(x: 70, y: 35, width: 600, height: 400))
    }

    @Test func anApertureOutsideThePictureIsAllOfIt() throws {
        let whole = CGRect(x: 0, y: 0, width: 720, height: 480)
        let large = try picture([.cleanAperture: .cleanAperture(width: 800, height: 400, horizontalOffet: 0, verticalOffset: 0)])
        #expect(large.presentationDimensions() == whole.size && large.cleanAperture(originIsAtTopLeft: true) == whole)
        let aside = try picture([.cleanAperture: .cleanAperture(width: 716, height: 480, horizontalOffet: 10, verticalOffset: 0)])
        #expect(aside.presentationDimensions() == CGSize(width: 716, height: 480))
        #expect(aside.cleanAperture(originIsAtTopLeft: true) == whole)
    }

    @Test func dolbyAudioIsCheckedByItsBox() throws {
        // `ac-3` at 48 kHz whose box ends in this.
        func described(_ config: String) -> (OSStatus, CMFormatDescription?) {
            let entry = data("0000002f61632d33000000000000ffff00000000000000000002001000000000bb8000000000000b64616333" + config)
            var made: CMFormatDescription?
            let status = entry.withUnsafeBytes {
                CMAudioFormatDescriptionCreateFromBigEndianSoundDescriptionData(
                    allocator: nil, bigEndianSoundDescriptionData: $0.bindMemory(to: UInt8.self).baseAddress!, size: entry.count,
                    flavor: .isoFamily, formatDescriptionOut: &made)
            }
            return (status, made)
        }
        #expect(described("103dc0").1?.audioStreamBasicDescription?.mChannelsPerFrame == 6)
        #expect(described("503dc0").1?.audioStreamBasicDescription?.mSampleRate == 44100)
        // A bit rate and a sample rate that don't exist.
        #expect(described("102fc0").0 == kCMFormatDescriptionBridgeError_InvalidSerializedSampleDescription)
        #expect(described("d03dc0").0 == kCMFormatDescriptionBridgeError_InvalidSerializedSampleDescription)
    }
}
