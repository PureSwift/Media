// These are macOS 27's, whose CoreVideo is version 758.
#if !canImport(Darwin) || canImport(CoreVideo, _version: 758)
import CoreVideo
import Foundation
import Testing

/// Pictures' attachments as properties, by Apple's CoreVideo on its
/// platforms and by this package's on Linux.
@Suite struct AttachmentAccessConformanceTests {

    private func make(_ width: Int = 100, _ height: Int = 60) throws -> CVPixelBuffer {
        var buffer: CVPixelBuffer?
        #expect(CVPixelBufferCreate(kCFAllocatorDefault, width, height, kCVPixelFormatType_32BGRA, nil, &buffer) == kCVReturnSuccess)
        return try #require(buffer)
    }

    @available(macOS 27, iOS 27, tvOS 27, watchOS 27, visionOS 27, *)
    @Test func itsAttachmentsAreProperties() throws {
        let buffer = try make()
        CVBufferSetAttachment(buffer, kCVImageBufferColorPrimariesKey, kCVImageBufferColorPrimaries_P3_D65, .shouldPropagate)
        var pixels = CVMutablePixelBuffer(unsafeBuffer: buffer)
        #expect(pixels.attachments.colorPrimaries == .p3_D65)
        #expect(pixels.attachments.transferFunction == nil)
        pixels.attachments.transferFunction = .smpte_ST_2084_PQ
        pixels.attachments.cleanAperture = CVImageCleanAperture(width: 80, height: 40, horizontalOffset: 3, verticalOffset: 2)
        pixels.attachments.horizontalDisparityAdjustment = 5
        pixels.attachments.chromaField = CVImageChromaField(fieldLocation: .progressive(.topLeft), subsampling: .`4:2:0`)
        #expect(pixels.cleanRect == CGRect(x: 13, y: 8, width: 80, height: 40))
        #expect(pixels.attachments.attachedMode(of: \.transferFunction) == .shouldPropagate)
        #expect(pixels.attachments["CVFieldCount", as: Int.self]?.value == 1)
        #expect(pixels.attachments["CVFieldCount", as: String.self] == nil)
        pixels.attachments.colorPrimaries = nil
        pixels.attachments.horizontalDisparityAdjustment = 0
        let keys = pixels.withUnsafeBuffer { ((CVBufferCopyAttachments($0, .shouldPropagate) as? [String: Any]) ?? [:]).keys.sorted() }
        let expected: [CFString] = [
            kCVImageBufferChromaLocationTopFieldKey, kCVImageBufferChromaSubsamplingKey, kCVImageBufferCleanApertureKey, kCVImageBufferFieldCountKey,
            kCVImageBufferTransferFunctionKey,
        ]
        #expect(keys == expected.map { $0 as String }.sorted())
        pixels.attachments.removeAll()
        #expect(pixels.attachments.cleanAperture == nil)
    }

    @available(macOS 27, iOS 27, tvOS 27, watchOS 27, visionOS 27, *)
    @Test func attachmentsAreTakenFromAndGivenToBuffers() throws {
        var pixels = CVMutablePixelBuffer(unsafeBuffer: try make())
        pixels.attachments.yCbCrMatrix = .itu_R_2020
        pixels.attachments.senselArrayPattern = .bayerGBRG
        let copy = pixels.attachments.copy()
        #expect(copy.yCbCrMatrix == .itu_R_2020)
        #expect(copy.attachedMode(of: \.senselArrayPattern) == .shouldNotPropagate)
        var other = CVMutablePixelBuffer(unsafeBuffer: try make())
        other.attachments.propagate(from: pixels.attachments)
        #expect(other.attachments.yCbCrMatrix == .itu_R_2020)
        #expect(other.attachments.senselArrayPattern == nil)
        other.attachments.update(from: copy)
        #expect(other.attachments.senselArrayPattern == .bayerGBRG)
    }

    @available(macOS 27, iOS 27, tvOS 27, watchOS 27, visionOS 27, *)
    @Test func proResRawMetadataIsManyKeys() throws {
        var pixels = CVMutablePixelBuffer(unsafeBuffer: try make())
        #expect(pixels.attachments.proResRawMetadata == nil)
        let matrix: InlineArray<9, Float32> = [1, 2, 3, 4, 5, 6, 7, 8, 9]
        pixels.attachments.proResRawMetadata = CVProResRawMetadata(
            blackLevel: 10, whiteLevel: 1000, whiteBalanceRedFactor: 1.5, whiteBalanceBlueFactor: 2.5, colorMatrix: matrix, gainFactor: 2)
        #expect(pixels.attachments[kCVPixelBufferProResRAWKey_BlackLevel as String, as: Int32.self]?.value == 10)
        #expect(pixels.attachments[kCVPixelBufferProResRAWKey_ColorMatrix as String, as: Data.self]?.value.count == 36)
        let metadata = pixels.attachments.proResRawMetadata
        let read = try #require(metadata)
        #expect(read.colorMatrix[8] == 9 && read.gainFactor == 2 && read.whiteLevel == 1000)
    }
}
#endif
