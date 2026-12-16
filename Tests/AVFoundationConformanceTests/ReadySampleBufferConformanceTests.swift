import CoreMedia
import CoreVideo
import Foundation
import Testing

/// Block and sample buffers as Swift's values, by Apple's CoreMedia on its
/// platforms and by this package's on Linux.
@Suite struct ReadySampleBufferConformanceTests {

    private func time(_ value: Int64) -> CMTime { CMTime(value: value, timescale: 10) }

    private func timing(_ duration: Int64, _ presentation: Int64) -> CMSampleTimingInfo {
        CMSampleTimingInfo(duration: time(duration), presentationTimeStamp: time(presentation), decodeTimeStamp: .invalid)
    }

    private func format() throws -> CMFormatDescription {
        try CMFormatDescription(mediaType: .muxed, mediaSubType: .init(rawValue: 0x6D70_3173))
    }

    // MARK: Data

    @available(macOS 26, iOS 26, tvOS 26, watchOS 26, visionOS 26, *)
    @Test func readOnlyBytesAreSlicedAndJoined() throws {
        var bytes = CMReadOnlyDataBlockBuffer(Data(0..<10))
        #expect(bytes.count == 10 && bytes.isContiguous && bytes.regions.count == 1)
        let slice = bytes[3..<7]
        #expect(slice.startIndex == 3 && slice.endIndex == 7 && slice[3] == 3)
        let whole = bytes
        bytes.append(referenceOf: CMReadOnlyDataBlockBuffer(Data(20..<25)))
        #expect(whole.count == 10)
        #expect(Array(bytes) == Array(0..<10) + Array(20..<25))
        #expect(!bytes.isContiguous && bytes.regions.map(\.startIndex) == [0, 10])
        #expect(bytes[8..<12].regions.map { Array($0) } == [[8, 9], [20, 21]] || bytes[8..<12].regions.map(\.startIndex) == [8, 10])
        #expect(bytes.withContiguousStorageIfAvailable { (raw: UnsafeRawBufferPointer) in raw.count } == nil)
        #expect(Array(slice + slice) == [3, 4, 5, 6, 3, 4, 5, 6] && (slice + slice).startIndex == 0)
        #expect(CMReadOnlyDataBlockBuffer().isEmpty)
    }

    @available(macOS 26, iOS 26, tvOS 26, watchOS 26, visionOS 26, *)
    @Test func bytesAreWrittenAndThenShared() throws {
        var bytes = CMMutableDataBlockBuffer(count: 8)
        bytes.replaceAll(repeating: 3)
        bytes[2] = 9
        bytes.replaceSubrange(6..<8, repeating: 7)
        #expect((0..<8).map { bytes[$0] } == [3, 3, 9, 3, 3, 3, 7, 7])
        bytes.extend(by: 4)
        #expect(bytes.count == 12 && !bytes.isContiguous)
        #expect(bytes.isRangeContiguous(0..<8) && !bytes.isRangeContiguous(6..<10))
        bytes.replaceSubrange(8..<12, repeating: 1)
        var other = CMMutableDataBlockBuffer(count: 3)
        other.replaceAll(with: Data([5, 6, 7]))
        bytes.append(referenceOf: other)
        var copied = [UInt8](repeating: 0, count: 5)
        copied.withUnsafeMutableBytes { bytes.copyBytes(to: $0, from: 10...) }
        #expect(copied == [1, 1, 5, 6, 7])
        let shared = CMReadOnlyDataBlockBuffer(bytes)
        #expect(Array(shared) == [3, 3, 9, 3, 3, 3, 7, 7, 1, 1, 1, 1, 5, 6, 7])
        #expect(shared.regions.count == 3)
    }

    @available(macOS 26, iOS 26, tvOS 26, watchOS 26, visionOS 26, *)
    @Test func blocksComeFromTheirSource() throws {
        nonisolated(unsafe) var log: [String] = []
        let source = CMMutableDataBlockBuffer.BlockSource {
            log.append("allocate \($0)")
            return .allocate(byteCount: $0, alignment: 16)
        } deallocate: {
            log.append("free \($0.count)")
            $0.deallocate()
        }
        do {
            var bytes = CMMutableDataBlockBuffer(count: 5, blockSource: source)
            bytes.replaceAll(repeating: 1)
        }
        #expect(log == ["allocate 5", "free 5"])
        let pool = CMMutableDataBlockBuffer.MemoryPool()
        var pooled = pool.makeBlockBuffer(count: 100)
        pooled.replaceAll(repeating: 2)
        #expect(pooled.count == 100 && pooled[99] == 2)
        pool.flush()
    }

    // MARK: Properties

    @available(macOS 26, iOS 26, tvOS 26, watchOS 26, visionOS 26, *)
    @Test func propertiesAreKeptAsOneForAllWhereTheyCanBe() throws {
        typealias Properties = CMSampleBuffer.SamplePropertiesCollection
        var properties: Properties = [.init(size: 4, timing: timing(1, 0)), .init(size: 4, timing: timing(1, 1))]
        guard case .uniform(4)? = properties.sizes, case .sequential(let first)? = properties.timings else {
            Issue.record("They aren't one for all")
            return
        }
        #expect(first == timing(1, 0) && properties.attachments == nil)
        #expect(properties == Properties(sampleCount: 2, sizes: .uniform(4), timings: .sequential(startingAt: timing(1, 0))))
        properties[1].size = nil
        guard case .distinct(let sizes)? = properties.sizes else {
            Issue.record("They aren't each their own")
            return
        }
        #expect(sizes == [4, 0] && properties[1].size == nil)
        properties[0].attachments.isNotSync = true
        #expect(properties.attachments?.map(\.isNotSync) == [true, false])
        #expect(CMSampleBuffer.SizePerSample.uniform(4) == [4, 4])
    }

    @available(macOS 26, iOS 26, tvOS 26, watchOS 26, visionOS 26, *)
    @Test func flagsAreOnlyThereWhenTheyAreTrue() throws {
        var attachments = CMSampleBuffer.SampleAttachments()
        #expect(!attachments.isNotSync && attachments.dependsOnOthers == nil)
        attachments.isNotSync = true
        attachments.isPartialSync = false
        attachments.dependsOnOthers = false
        #expect(Set(attachments.dictionaryRepresentation.keys) == ["NotSync", "DependsOnOthers"])
        attachments.isNotSync = false
        #expect(Set(attachments.dictionaryRepresentation.keys) == ["DependsOnOthers"])
        let info = CMSampleBuffer.HEVCTemporalInfo(
            temporalLayerID: 1, profileSpace: 2, tierFlag: 3, profileIndex: 4, profileCompatibilityFlags: Data(0..<4),
            constraintIndicatorFlags: nil, levelIndex: 5)
        attachments.hevcTemporalInfo = info
        // macOS 26 gives nil for what was just set.
        if #available(macOS 27, iOS 27, tvOS 27, watchOS 27, visionOS 27, *) {
            #expect(attachments.hevcTemporalInfo == info)
        }
    }

    // MARK: Samples

    @available(macOS 26, iOS 26, tvOS 26, watchOS 26, visionOS 26, *)
    @Test func changingOneLeavesItsCopies() throws {
        var samples = CMReadySampleBuffer(
            dataBuffer: CMReadOnlyDataBlockBuffer(Data(0..<30)), formatDescription: try format(),
            sampleProperties: .init(sampleCount: 3, sizes: .uniform(10), timings: .sequential(startingAt: timing(1, 4))))
        #expect(samples.contentType == .dataBuffer && samples.sampleCount == 3 && samples.totalSampleSize == 30)
        #expect(samples.duration == time(3) && samples.presentationTimeStamp == time(4))
        let old = samples
        samples.sampleProperties[1].size = 5
        samples.outputPresentationTimeStamp = time(50)
        #expect(samples.totalSampleSize == 25 && old.totalSampleSize == 30)
        #expect(samples.outputPresentationTimeStamp == time(50) && old.outputPresentationTimeStamp == time(4))
        let split = old.splitSamples()
        #expect(split.map(\.presentationTimeStamp) == [time(4), time(5), time(6)])
        #expect(split.map { Array($0.content) } == [Array(0..<10), Array(10..<20), Array(20..<30)])
    }

    @available(macOS 26, iOS 26, tvOS 26, watchOS 26, visionOS 26, *)
    @Test func itsTypeIsFoundAgain() throws {
        let marker = CMReadySampleBuffer<Never>(markerAt: time(4))
        #expect(marker.contentType == .markerOnly && marker.markerTimeStamp == time(4) && !marker.duration.isValid)
        let any = CMReadySampleBuffer<CMSampleBuffer.DynamicContent>(marker)
        #expect(CMReadySampleBuffer<Never>(any) != nil)
        #expect(CMReadySampleBuffer<CMReadOnlyDataBlockBuffer>(any) == nil)

        var reference = CMReadySampleBuffer(
            sampleDataReference: .init(containerLocation: URL(fileURLWithPath: "/a/b.mov"), byteOffset: 7), formatDescription: try format(),
            sampleProperties: .init(sampleCount: 2, sizes: .uniform(10), timings: nil))
        #expect(reference.contentType == .sampleReference && reference.totalSampleSize == 20)
        reference.content.byteOffset = 9
        #expect(reference.content == .init(containerLocation: URL(fileURLWithPath: "/a/b.mov"), byteOffset: 9))
    }

    @available(macOS 26, iOS 26, tvOS 26, watchOS 26, visionOS 26, *)
    @Test func itHoldsPicturesAndGroups() throws {
        let pixels = CVReadOnlyPixelBuffer(
            try CVMutablePixelBuffer(
                CVPixelBufferCreationAttributes(
                    pixelFormatType: .init(rawValue: kCVPixelFormatType_32BGRA), size: .init(width: 64, height: 48))))
        var picture = CMReadySampleBuffer(pixelBuffer: pixels, presentationTimeStamp: time(3), duration: time(1))
        #expect(picture.contentType == .pixelBuffer && picture.formatDescription.mediaType == .video)
        picture.presentationTimeStamp = time(8)
        picture.sampleAttachments.displayImmediately = true
        #expect(picture.presentationTimeStamp == time(8) && picture.duration == time(1) && picture.sampleAttachments.displayImmediately)

        let buffers = [
            CMTaggedDynamicBuffer(tags: [.stereoView(.leftEye)], content: pixels),
            CMTaggedDynamicBuffer(tags: [.stereoView(.rightEye)], content: picture),
        ]
        let group = CMReadySampleBuffer(taggedBuffers: buffers, presentationTimeStamp: time(1))
        #expect(group.contentType == .taggedBuffers && group.content.count == 2)
        #expect(group.formatDescription.mediaType == .taggedBufferGroup)
        guard case .pixelSampleBuffer(let second) = group.content[1].content else {
            Issue.record("It's of something else")
            return
        }
        #expect(second.presentationTimeStamp == time(8))
    }
}
