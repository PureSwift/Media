import CoreMedia
import Foundation
import Testing

/// Tags, by Apple's CoreMedia on its platforms and by this package's on
/// Linux.
@Suite struct TagConformanceTests {

    @available(macOS 14, iOS 17, tvOS 17, watchOS 10, visionOS 1, *)
    @Test func aTagIsAValueInACategory() {
        let eye = CMTag.stereoView(.leftEye), layer = CMTag.videoLayerID(4)
        #expect(eye.value == .leftEye && eye.rawCategory == 0x6579_6573)
        #expect(eye.value(onlyIfMatching: .stereoView) == .leftEye && eye.value(onlyIfMatching: .videoLayerID) == nil)
        #expect(eye == CMTag.stereoView(.leftEye) && eye != CMTag.stereoView(.rightEye) && eye != layer)
        #expect(CMTag.mediaType(.video).value == .video && CMTag.projectionType(.equirectangular).value == .equirectangular)
        let tags: [CMTag] = [eye, layer, .videoLayerID(5)]
        #expect(tags.filter(matchingCategory: .videoLayerID).map(\.value) == [4, 5])
        #expect(tags.firstValue(matchingCategory: .videoLayerID) == 4 && tags.first(matchingCategory: .pixelFormat) == nil)
    }
}
