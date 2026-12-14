import CoreVideo
import Foundation
import Testing
import VideoToolbox

/// What a pixel transfer session does, by Apple's VideoToolbox on its
/// platforms, and by this package's on Linux.
///
/// Each test makes a session of its own: Apple's takes its scaling mode
/// once, at its first transfer.
@Suite struct PixelTransferSessionConformanceTests {

    // MARK: Pictures

    private static func buffer(_ format: OSType, width: Int = 16, height: Int = 16) -> CVPixelBuffer {
        var made: CVPixelBuffer?
        CVPixelBufferCreate(nil, width, height, format, nil, &made)
        return made!
    }

    /// A picture of one BGRA color.
    private static func bgra(_ red: UInt8, _ green: UInt8, _ blue: UInt8, width: Int = 16, height: Int = 16) -> CVPixelBuffer {
        bgra(width: width, height: height) { _, _ in [blue, green, red] }
    }

    /// A BGRA picture, opaque, of the color of each pixel.
    private static func bgra(width: Int, height: Int, _ color: (Int, Int) -> [UInt8]) -> CVPixelBuffer {
        let buffer = buffer(kCVPixelFormatType_32BGRA, width: width, height: height)
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        let base = CVPixelBufferGetBaseAddress(buffer)!.assumingMemoryBound(to: UInt8.self)
        let rows = CVPixelBufferGetBytesPerRow(buffer)
        for y in 0..<height {
            for x in 0..<width {
                let pixel = color(x, y)
                for channel in 0..<3 { base[y * rows + x * 4 + channel] = pixel[channel] }
                base[y * rows + x * 4 + 3] = 255
            }
        }
        return buffer
    }

    /// Bi-planar 4:2:0 in video range, all luma 81, chroma 90 and 240: red.
    private static func yuv(matrix: CFString? = nil) -> CVPixelBuffer {
        let buffer = buffer(kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange)
        CVPixelBufferLockBaseAddress(buffer, [])
        memset(CVPixelBufferGetBaseAddressOfPlane(buffer, 0)!, 81, CVPixelBufferGetBytesPerRowOfPlane(buffer, 0) * 16)
        let chroma = CVPixelBufferGetBaseAddressOfPlane(buffer, 1)!.assumingMemoryBound(to: UInt8.self)
        for index in 0..<(CVPixelBufferGetBytesPerRowOfPlane(buffer, 1) * 8) { chroma[index] = index % 2 == 0 ? 90 : 240 }
        CVPixelBufferUnlockBaseAddress(buffer, [])
        if let matrix { CVBufferSetAttachment(buffer, kCVImageBufferYCbCrMatrixKey, matrix, .shouldPropagate) }
        return buffer
    }

    private static func gray(_ value: UInt8) -> CVPixelBuffer {
        let buffer = buffer(kCVPixelFormatType_OneComponent8)
        CVPixelBufferLockBaseAddress(buffer, [])
        memset(CVPixelBufferGetBaseAddress(buffer)!, Int32(value), CVPixelBufferGetBytesPerRow(buffer) * 16)
        CVPixelBufferUnlockBaseAddress(buffer, [])
        return buffer
    }

    /// A pixel's bytes: luma and chroma of YUV, its channels of the rest.
    private static func pixel(_ buffer: CVPixelBuffer, x: Int = 4, y: Int = 4) -> [Int] {
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        let format = CVPixelBufferGetPixelFormatType(buffer)
        if CVPixelBufferIsPlanar(buffer) {
            let size = format == kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange ? 2 : 1
            return (0..<CVPixelBufferGetPlaneCount(buffer)).flatMap { plane -> [Int] in
                let base = CVPixelBufferGetBaseAddressOfPlane(buffer, plane)!.assumingMemoryBound(to: UInt8.self)
                let rows = CVPixelBufferGetBytesPerRowOfPlane(buffer, plane)
                let samples = plane == 0 || CVPixelBufferGetPlaneCount(buffer) == 3 ? 1 : 2
                let px = x * CVPixelBufferGetWidthOfPlane(buffer, plane) / CVPixelBufferGetWidth(buffer)
                let py = y * CVPixelBufferGetHeightOfPlane(buffer, plane) / CVPixelBufferGetHeight(buffer)
                return (0..<samples).map { sample in
                    let offset = py * rows + (px * samples + sample) * size
                    return size == 1 ? Int(base[offset]) : Int(base[offset]) | Int(base[offset + 1]) << 8
                }
            }
        }
        let base = CVPixelBufferGetBaseAddress(buffer)!.assumingMemoryBound(to: UInt8.self)
        let rows = CVPixelBufferGetBytesPerRow(buffer)
        let size = format == kCVPixelFormatType_OneComponent8 ? 1 : 4
        return (0..<size).map { Int(base[y * rows + x * size + $0]) }
    }

    private static func near(_ value: [Int], _ expected: [Int], within tolerance: Int = 2) -> Bool {
        value.count == expected.count && zip(value, expected).allSatisfy { abs($0 - $1) <= tolerance }
    }

    private static func attachments(_ buffer: CVPixelBuffer) -> [String: Any] {
        CVBufferCopyAttachments(buffer, .shouldPropagate) as? [String: Any] ?? [:]
    }

    private static func matrix(_ buffer: CVPixelBuffer) -> String? {
        attachments(buffer)[kCVImageBufferYCbCrMatrixKey as String] as? String
    }

    private static func isOpaque(_ buffer: CVPixelBuffer) -> Bool {
        (attachments(buffer)[kCVImageBufferAlphaChannelIsOpaque as String] as? NSNumber)?.boolValue == true
    }

    private func transfer(
        _ source: CVPixelBuffer,
        to destination: CVPixelBuffer,
        _ properties: [CFString: CFTypeRef] = [:]
    ) throws -> CVPixelBuffer {
        var made: VTPixelTransferSession?
        #expect(VTPixelTransferSessionCreate(allocator: nil, pixelTransferSessionOut: &made) == noErr)
        let session = try #require(made)
        defer { VTPixelTransferSessionInvalidate(session) }
        for (key, value) in properties {
            #expect(VTSessionSetProperty(session, key: key, value: value) == noErr)
        }
        #expect(VTPixelTransferSessionTransferImage(session, from: source, to: destination) == noErr)
        return destination
    }

    // MARK: Color

    @Test func itMakesRGBIntoYUVOfBT709() throws {
        let red = Self.bgra(255, 0, 0)
        let video = try transfer(red, to: Self.buffer(kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange))
        #expect(Self.near(Self.pixel(video), [63, 102, 241]), "\(Self.pixel(video))")
        #expect(Self.matrix(video) == "ITU_R_709_2")
        let full = try transfer(red, to: Self.buffer(kCVPixelFormatType_420YpCbCr8BiPlanarFullRange))
        #expect(Self.near(Self.pixel(full), [54, 99, 255]), "\(Self.pixel(full))")
        #expect(Self.matrix(full) == "ITU_R_709_2")
        let planar = try transfer(red, to: Self.buffer(kCVPixelFormatType_420YpCbCr8Planar))
        #expect(Self.near(Self.pixel(planar), [63, 102, 241]), "\(Self.pixel(planar))")
        let tenBit = try transfer(red, to: Self.buffer(kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange))
        #expect(Self.near(Self.pixel(tenBit).map { $0 >> 6 }, [63 * 4, 102 * 4, 240 * 4], within: 8), "\(Self.pixel(tenBit))")
        let gray = try transfer(red, to: Self.buffer(kCVPixelFormatType_OneComponent8))
        #expect(Self.near(Self.pixel(gray), [54]), "\(Self.pixel(gray))")
        // And large pictures alike.
        let large = try transfer(Self.bgra(255, 0, 0, width: 1280, height: 720),
                                 to: Self.buffer(kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, width: 1280, height: 720))
        #expect(Self.near(Self.pixel(large), [63, 102, 241]), "\(Self.pixel(large))")
    }

    @Test func itMakesRGBIntoYUVOfTheMatrixAskedFor() throws {
        let red = Self.bgra(255, 0, 0)
        let bt601 = try transfer(red, to: Self.buffer(kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange),
                                 [kVTPixelTransferPropertyKey_DestinationYCbCrMatrix: kCVImageBufferYCbCrMatrix_ITU_R_601_4])
        #expect(Self.near(Self.pixel(bt601), [81, 90, 240]), "\(Self.pixel(bt601))")
        #expect(Self.matrix(bt601) == "ITU_R_601_4")
        let bt2020 = try transfer(red, to: Self.buffer(kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange),
                                  [kVTPixelTransferPropertyKey_DestinationYCbCrMatrix: kCVImageBufferYCbCrMatrix_ITU_R_2020])
        #expect(Self.near(Self.pixel(bt2020), [74, 97, 240]), "\(Self.pixel(bt2020))")
        #expect(Self.matrix(bt2020) == "ITU_R_2020")
        // A destination's own matrix is replaced.
        let tagged = Self.buffer(kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange)
        CVBufferSetAttachment(tagged, kCVImageBufferYCbCrMatrixKey, kCVImageBufferYCbCrMatrix_ITU_R_601_4, .shouldPropagate)
        #expect(Self.matrix(try transfer(red, to: tagged)) == "ITU_R_709_2")
    }

    @Test func itMakesYUVIntoRGBByItsMatrixOrBT709() throws {
        let untagged = try transfer(Self.yuv(), to: Self.buffer(kCVPixelFormatType_32BGRA))
        #expect(Self.near(Self.pixel(untagged), [0, 24, 255, 255]), "\(Self.pixel(untagged))")
        #expect(Self.isOpaque(untagged))
        #expect(Self.matrix(untagged) == nil)
        let bt601 = try transfer(Self.yuv(matrix: kCVImageBufferYCbCrMatrix_ITU_R_601_4), to: Self.buffer(kCVPixelFormatType_32BGRA))
        #expect(Self.near(Self.pixel(bt601), [0, 0, 254, 255]), "\(Self.pixel(bt601))")
        #expect(Self.matrix(bt601) == "ITU_R_601_4")
        // RGB has no matrix to ask for.
        let asked = try transfer(Self.yuv(matrix: kCVImageBufferYCbCrMatrix_ITU_R_601_4), to: Self.buffer(kCVPixelFormatType_32BGRA),
                                 [kVTPixelTransferPropertyKey_DestinationYCbCrMatrix: kCVImageBufferYCbCrMatrix_ITU_R_709_2])
        #expect(Self.near(Self.pixel(asked), [0, 0, 254, 255]), "\(Self.pixel(asked))")
    }

    @Test func itMakesYUVIntoYUVOfAnotherRangeOrMatrix() throws {
        let full = try transfer(Self.yuv(), to: Self.buffer(kCVPixelFormatType_420YpCbCr8BiPlanarFullRange))
        #expect(Self.near(Self.pixel(full), [76, 84, 255]), "\(Self.pixel(full))")
        #expect(Self.matrix(full) == nil)
        let gray = try transfer(Self.yuv(), to: Self.buffer(kCVPixelFormatType_OneComponent8))
        #expect(Self.near(Self.pixel(gray), [76]), "\(Self.pixel(gray))")
        let same = try transfer(Self.yuv(), to: Self.buffer(kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange),
                                [kVTPixelTransferPropertyKey_DestinationYCbCrMatrix: kCVImageBufferYCbCrMatrix_ITU_R_709_2])
        #expect(Self.near(Self.pixel(same), [81, 90, 240]), "\(Self.pixel(same))")
        #expect(Self.matrix(same) == "ITU_R_709_2")
        let converted = try transfer(Self.yuv(matrix: kCVImageBufferYCbCrMatrix_ITU_R_601_4), to: Self.buffer(kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange),
                                     [kVTPixelTransferPropertyKey_DestinationYCbCrMatrix: kCVImageBufferYCbCrMatrix_ITU_R_709_2])
        #expect(Self.near(Self.pixel(converted), [62, 102, 239], within: 3), "\(Self.pixel(converted))")
        #expect(Self.matrix(converted) == "ITU_R_709_2")
    }

    @Test func itMakesGrayIntoRGBAndYUV() throws {
        let rgb = try transfer(Self.gray(100), to: Self.buffer(kCVPixelFormatType_32BGRA))
        #expect(Self.near(Self.pixel(rgb), [100, 100, 100, 255]), "\(Self.pixel(rgb))")
        #expect(Self.isOpaque(rgb))
        let yuv = try transfer(Self.gray(100), to: Self.buffer(kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange))
        #expect(Self.near(Self.pixel(yuv), [102, 128, 128]), "\(Self.pixel(yuv))")
        #expect(Self.matrix(yuv) == nil)
    }

    @Test func itCopiesTheSourcesAttachmentsAndKeepsTheDestinations() throws {
        let source = Self.bgra(255, 0, 0)
        CVBufferSetAttachment(source, "Custom" as CFString, "x" as CFString, .shouldPropagate)
        CVBufferSetAttachment(source, "Private" as CFString, "y" as CFString, .shouldNotPropagate)
        let destination = Self.buffer(kCVPixelFormatType_32BGRA)
        CVBufferSetAttachment(destination, "Own" as CFString, "z" as CFString, .shouldPropagate)
        let copied = try transfer(source, to: destination)
        #expect(Self.near(Self.pixel(copied), [0, 0, 255, 255], within: 0), "\(Self.pixel(copied))")
        let attachments = Self.attachments(copied)
        #expect(attachments["Custom"] as? String == "x")
        #expect(attachments["Own"] as? String == "z")
        #expect(attachments["Private"] == nil)
        #expect(!Self.isOpaque(copied))
    }

    // MARK: Scaling

    /// 16 by 4: black on the left, white on the right, between a row of 50
    /// and one of 200.
    private static func halves() -> CVPixelBuffer {
        bgra(width: 16, height: 4) { x, y in
            let value: UInt8 = y == 0 ? 50 : y == 3 ? 200 : x < 8 ? 0 : 255
            return [value, value, value]
        }
    }

    @Test func itStretchesTheSourceToTheDestination() throws {
        let stretched = try transfer(Self.halves(), to: Self.buffer(kCVPixelFormatType_32BGRA, width: 8, height: 8))
        #expect(Self.pixel(stretched, x: 1, y: 4)[0] < 30)
        #expect(Self.pixel(stretched, x: 6, y: 4)[0] > 225)
        #expect(Self.pixel(stretched, x: 1, y: 7)[0] > 150)
        let odd = try transfer(Self.bgra(255, 0, 0, width: 15, height: 9),
                               to: Self.buffer(kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, width: 15, height: 9))
        #expect(Self.near(Self.pixel(odd), [63, 102, 241]), "\(Self.pixel(odd))")
    }

    @Test func itLetterboxesTheSource() throws {
        let rgb = try transfer(Self.halves(), to: Self.buffer(kCVPixelFormatType_32BGRA, width: 8, height: 8),
                               [kVTPixelTransferPropertyKey_ScalingMode: kVTScalingMode_Letterbox])
        for y in [0, 1, 2, 5, 6, 7] {
            #expect((0..<8).allSatisfy { Self.pixel(rgb, x: $0, y: y) == [0, 0, 0, 255] }, "row \(y)")
        }
        #expect([3, 4].allSatisfy { Self.pixel(rgb, x: 6, y: $0)[0] > 100 })
        let yuv = try transfer(Self.halves(), to: Self.buffer(kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, width: 8, height: 8),
                               [kVTPixelTransferPropertyKey_ScalingMode: kVTScalingMode_Letterbox])
        for y in [0, 1, 4, 5, 6, 7] {
            #expect((0..<8).allSatisfy { Self.pixel(yuv, x: $0, y: y) == [16, 128, 128] }, "row \(y)")
        }
        #expect([2, 3].allSatisfy { Self.pixel(yuv, x: 6, y: $0)[0] > 100 })
    }

    @Test func itCropsTheSourceToItsCleanAperture() throws {
        for mode in [kVTScalingMode_CropSourceToCleanAperture, kVTScalingMode_Trim] {
            let source = Self.halves()
            CVBufferSetAttachment(source, kCVImageBufferCleanApertureKey, [
                kCVImageBufferCleanApertureWidthKey as String: 8, kCVImageBufferCleanApertureHeightKey as String: 2,
                kCVImageBufferCleanApertureHorizontalOffsetKey as String: 0, kCVImageBufferCleanApertureVerticalOffsetKey as String: 0,
            ] as CFDictionary, .shouldPropagate)
            let cropped = try transfer(source, to: Self.buffer(kCVPixelFormatType_32BGRA, width: 8, height: 2),
                                       [kVTPixelTransferPropertyKey_ScalingMode: mode])
            for y in 0..<2 {
                #expect((0..<3).allSatisfy { Self.pixel(cropped, x: $0, y: y)[0] < 10 })
                #expect((5..<8).allSatisfy { Self.pixel(cropped, x: $0, y: y)[0] > 245 })
            }
        }
    }

    // MARK: Session

    @Test func itsPropertiesAreApples() throws {
        var made: VTPixelTransferSession?
        #expect(VTPixelTransferSessionCreate(allocator: nil, pixelTransferSessionOut: &made) == noErr)
        let session = try #require(made)
        func copy(_ key: CFString) -> (OSStatus, CFTypeRef?) {
            var value: CFTypeRef?
            let status = withUnsafeMutablePointer(to: &value) { VTSessionCopyProperty(session, key: key, allocator: nil, valueOut: $0) }
            return (status, value)
        }
        for key in [kVTPixelTransferPropertyKey_ScalingMode, kVTPixelTransferPropertyKey_DestinationYCbCrMatrix, kVTPixelTransferPropertyKey_DestinationColorPrimaries,
                    kVTPixelTransferPropertyKey_DestinationTransferFunction, kVTPixelTransferPropertyKey_DownsamplingMode,
                    kVTPixelTransferPropertyKey_RealTime] {
            let (status, value) = copy(key)
            #expect(status == noErr)
            #expect(value == nil)
        }
        #expect(VTSessionSetProperty(session, key: kVTPixelTransferPropertyKey_ScalingMode, value: kVTScalingMode_Letterbox) == noErr)
        #expect(copy(kVTPixelTransferPropertyKey_ScalingMode).1 as? String == "Letterbox")
        #expect(VTSessionSetProperty(session, key: kVTPixelTransferPropertyKey_DestinationYCbCrMatrix, value: nil) == noErr)
        #expect(copy("Bogus" as CFString).0 == kVTPropertyNotSupportedErr)
        #expect(VTSessionSetProperty(session, key: "Bogus" as CFString, value: kCFBooleanTrue) == kVTPropertyNotSupportedErr)

        VTPixelTransferSessionInvalidate(session)
        #expect(VTPixelTransferSessionTransferImage(session, from: Self.bgra(0, 0, 0), to: Self.buffer(kCVPixelFormatType_32BGRA)) == kVTInvalidSessionErr)
        #expect(copy(kVTPixelTransferPropertyKey_ScalingMode).0 == kVTInvalidSessionErr)
        #expect(VTSessionSetProperty(session, key: kVTPixelTransferPropertyKey_ScalingMode, value: kVTScalingMode_Normal) == kVTInvalidSessionErr)
    }
}
