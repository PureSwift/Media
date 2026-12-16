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
}
