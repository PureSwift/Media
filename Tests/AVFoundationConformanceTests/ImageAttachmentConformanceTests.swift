import CoreVideo
import Foundation
import Testing

/// What's attached to pictures, and what it makes of them, by Apple's
/// CoreVideo on its platforms and by this package's on Linux.
@Suite struct ImageAttachmentConformanceTests {

    private func make(_ width: Int = 100, _ height: Int = 60) throws -> CVPixelBuffer {
        var buffer: CVPixelBuffer?
        #expect(CVPixelBufferCreate(kCFAllocatorDefault, width, height, kCVPixelFormatType_32BGRA, nil, &buffer) == kCVReturnSuccess)
        return try #require(buffer)
    }

    // MARK: Sizes

    @Test func itsFirstRowIsItsTop() throws {
        #expect(CVImageBufferIsFlipped(try make()))
    }

    @Test func itsCleanApertureIsFromTheMiddle() throws {
        let buffer = try make()
        func attach(_ aperture: NSDictionary) { CVBufferSetAttachment(buffer, kCVImageBufferCleanApertureKey, aperture, .shouldPropagate) }
        attach([
            kCVImageBufferCleanApertureWidthKey: 80, kCVImageBufferCleanApertureHeightKey: 40, kCVImageBufferCleanApertureHorizontalOffsetKey: 3,
            kCVImageBufferCleanApertureVerticalOffsetKey: 2,
        ])
        #expect(CVImageBufferGetCleanRect(buffer) == CGRect(x: 13, y: 8, width: 80, height: 40))
        #expect(CVImageBufferGetDisplaySize(buffer) == CGSize(width: 80, height: 40))
        // One that isn't whole is as if there were none.
        attach([kCVImageBufferCleanApertureWidthKey: 80, kCVImageBufferCleanApertureHeightKey: 40])
        #expect(CVImageBufferGetCleanRect(buffer) == CGRect(x: 0, y: 0, width: 100, height: 60))
        attach([
            kCVImageBufferCleanApertureWidthKey: 200, kCVImageBufferCleanApertureHeightKey: 40, kCVImageBufferCleanApertureHorizontalOffsetKey: 0,
            kCVImageBufferCleanApertureVerticalOffsetKey: 0,
        ])
        #expect(CVImageBufferGetCleanRect(buffer) == CGRect(x: -50, y: 10, width: 200, height: 40))
    }

    @Test func itShowsAsWideAsItsPixelsMakeIt() throws {
        let buffer = try make()
        CVBufferSetAttachment(
            buffer, kCVImageBufferPixelAspectRatioKey,
            [kCVImageBufferPixelAspectRatioHorizontalSpacingKey: 4, kCVImageBufferPixelAspectRatioVerticalSpacingKey: 3] as NSDictionary, .shouldPropagate)
        let size = CVImageBufferGetDisplaySize(buffer)
        #expect(abs(size.width - 400.0 / 3) < 0.01 && size.height == 60)
        CVBufferSetAttachment(
            buffer, kCVImageBufferDisplayDimensionsKey, [kCVImageBufferDisplayWidthKey: 70, kCVImageBufferDisplayHeightKey: 30] as NSDictionary,
            .shouldPropagate)
        #expect(CVImageBufferGetDisplaySize(buffer) == CGSize(width: 70, height: 30))
    }

    // MARK: Numbers for colors

    @Test func colorsHaveNumbers() {
        #expect(CVColorPrimariesGetIntegerCodePointForString(kCVImageBufferColorPrimaries_ITU_R_2020) == 9)
        #expect(CVColorPrimariesGetIntegerCodePointForString(kCVImageBufferColorPrimaries_P3_D65) == 12)
        #expect(CVColorPrimariesGetIntegerCodePointForString("no such" as CFString) == 2)
        #expect(CVColorPrimariesGetIntegerCodePointForString(nil) == 2)
        #expect(CVTransferFunctionGetIntegerCodePointForString(kCVImageBufferTransferFunction_SMPTE_ST_2084_PQ) == 16)
        #expect(CVTransferFunctionGetIntegerCodePointForString(kCVImageBufferTransferFunction_ITU_R_2020) == 1)
        #expect(CVTransferFunctionGetIntegerCodePointForString(kCVImageBufferTransferFunction_UseGamma) == 2)
        #expect(CVYCbCrMatrixGetIntegerCodePointForString(kCVImageBufferYCbCrMatrix_ITU_R_601_4) == 6)
    }

    @Test func numbersHaveColors() {
        func string(_ value: Unmanaged<CFString>?) -> String? { value.map { $0.takeUnretainedValue() as String } }
        #expect(string(CVColorPrimariesGetStringForIntegerCodePoint(1)) == kCVImageBufferColorPrimaries_ITU_R_709_2 as String)
        #expect(CVColorPrimariesGetStringForIntegerCodePoint(2) == nil)
        #expect(CVColorPrimariesGetStringForIntegerCodePoint(0) == nil)
        #expect(string(CVColorPrimariesGetStringForIntegerCodePoint(4)) == "ColorPrimaries#4")
        #expect(string(CVTransferFunctionGetStringForIntegerCodePoint(14)) == kCVImageBufferTransferFunction_ITU_R_709_2 as String)
        #expect(string(CVTransferFunctionGetStringForIntegerCodePoint(18)) == kCVImageBufferTransferFunction_ITU_R_2100_HLG as String)
        #expect(string(CVYCbCrMatrixGetStringForIntegerCodePoint(9)) == kCVImageBufferYCbCrMatrix_ITU_R_2020 as String)
        #expect(string(CVYCbCrMatrixGetStringForIntegerCodePoint(5)) == "YCbCrMatrix#5")
    }
}
