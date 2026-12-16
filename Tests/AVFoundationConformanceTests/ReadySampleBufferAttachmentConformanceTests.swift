// These are macOS 27's, whose CoreVideo is version 758.
#if !canImport(Darwin) || canImport(CoreVideo, _version: 758)
import CoreMedia
import CoreVideo
import Foundation
import Testing

/// Block and sample buffers' attachments as properties, by Apple's CoreMedia
/// on its platforms and by this package's on Linux.
@Suite struct ReadySampleBufferAttachmentConformanceTests {

    @available(macOS 27, iOS 27, tvOS 27, watchOS 27, visionOS 27, *)
    @Test func aReadOnlyBuffersAttachmentsAreItsOwn() throws {
        var bytes = CMReadOnlyDataBlockBuffer(Data(0..<3))
        bytes.attachments["key"] = (5, .shouldPropagate)
        let copy = bytes
        bytes.attachments["key"] = (6, .shouldPropagate)
        #expect(copy.attachments["key", as: Int.self]?.value == 5)
        #expect(bytes.attachments["key", as: Int.self]?.value == 6)
    }

    @available(macOS 27, iOS 27, tvOS 27, watchOS 27, visionOS 27, *)
    @Test func itsAttachmentsHaveTypes() throws {
        var samples = CMReadySampleBuffer(
            dataBuffer: CMReadOnlyDataBlockBuffer(Data(0..<30)), formatDescription: try CMFormatDescription(
                mediaType: .muxed, mediaSubType: .init(rawValue: 0x6D70_3173)),
            sampleProperties: .init(sampleCount: 1, sizes: .uniform(30), timings: nil))
        #expect(!samples.attachments.emptyMedia && samples.attachments.trimDurationAtStart == .zero)
        samples.attachments.trimDurationAtStart = CMTime(value: 3, timescale: 10)
        samples.attachments.transitionID = 5
        samples.attachments.droppedFrameReason = .frameWasLate
        samples.attachments.stillImageLensStabilizationInfo = .active
        #expect(samples.attachments.trimDurationAtStart == CMTime(value: 3, timescale: 10) && samples.attachments.droppedFrameReason == .frameWasLate)
        samples.withUnsafeSampleBuffer { buffer in
            #expect(buffer.attachments.nonPropagated.keys.map { $0 } == ["TransitionID"])
            #expect(buffer.attachments[.droppedFrameReason]?.value as? String == "FrameWasLate")
        }
        let old = samples
        samples.attachments.speedMultiplier = 2
        #expect(samples.attachments.speedMultiplier == 2 && old.attachments.speedMultiplier == 1)
    }
}
#endif
