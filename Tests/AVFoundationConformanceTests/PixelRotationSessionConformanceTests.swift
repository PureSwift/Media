import CoreVideo
import Foundation
import Testing
import VideoToolbox

/// What a pixel rotation session does, by Apple's VideoToolbox on its
/// platforms, and by this package's on Linux.
@Suite struct PixelRotationSessionConformanceTests {

    private static func buffer(_ format: OSType, width: Int, height: Int) -> CVPixelBuffer {
        var made: CVPixelBuffer?
        CVPixelBufferCreate(nil, width, height, format, nil, &made)
        return made!
    }

    /// A BGRA picture whose pixels say where they are.
    private static func positions(width: Int, height: Int) -> CVPixelBuffer {
        let buffer = buffer(kCVPixelFormatType_32BGRA, width: width, height: height)
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        let base = CVPixelBufferGetBaseAddress(buffer)!, rows = CVPixelBufferGetBytesPerRow(buffer)
        for y in 0..<height {
            for x in 0..<width {
                base.storeBytes(of: UInt32(x) | UInt32(y) << 8 | 0xFF00_0000, toByteOffset: y * rows + x * 4, as: UInt32.self)
            }
        }
        return buffer
    }

    /// The pixel there, as where it was.
    private static func position(_ buffer: CVPixelBuffer, _ x: Int, _ y: Int) -> [Int] {
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        let pixel = CVPixelBufferGetBaseAddress(buffer)!
            .load(fromByteOffset: y * CVPixelBufferGetBytesPerRow(buffer) + x * 4, as: UInt32.self)
        return [Int(pixel & 0xFF), Int(pixel >> 8 & 0xFF)]
    }

    private static func session() -> VTPixelRotationSession {
        var made: VTPixelRotationSession?
        #expect(VTPixelRotationSessionCreate(nil, &made) == noErr)
        return made!
    }

    private static func copy(_ session: VTPixelRotationSession, _ key: CFString) -> CFTypeRef? {
        var value: CFTypeRef?
        VTSessionCopyProperty(session, key: key, allocator: nil, valueOut: &value)
        return value
    }

    @Test(arguments: [
        ("Rotation0", false, false, [[0, 0], [63, 0], [0, 31], [63, 31]]),
        ("Rotation0", true, false, [[63, 0], [0, 0], [63, 31], [0, 31]]),
        ("Rotation0", false, true, [[0, 31], [63, 31], [0, 0], [63, 0]]),
        ("RotationCW90", false, false, [[0, 31], [0, 0], [63, 31], [63, 0]]),
        ("RotationCW90", true, false, [[0, 0], [0, 31], [63, 0], [63, 31]]),
        ("RotationCW90", false, true, [[63, 31], [63, 0], [0, 31], [0, 0]]),
        ("Rotation180", false, false, [[63, 31], [0, 31], [63, 0], [0, 0]]),
        ("Rotation180", true, false, [[0, 31], [63, 31], [0, 0], [63, 0]]),
        ("RotationCCW90", false, false, [[63, 0], [63, 31], [0, 0], [0, 31]]),
        ("RotationCCW90", true, false, [[63, 31], [63, 0], [0, 31], [0, 0]]),
        ("RotationCCW90", false, true, [[0, 0], [0, 31], [63, 0], [63, 31]]),
    ])
    func turning(rotation: String, horizontally: Bool, vertically: Bool, corners: [[Int]]) {
        let session = Self.session()
        #expect(VTSessionSetProperty(session, key: kVTPixelRotationPropertyKey_Rotation, value: rotation as NSString) == noErr)
        #expect(VTSessionSetProperty(session, key: kVTPixelRotationPropertyKey_FlipHorizontalOrientation, value: NSNumber(value: horizontally)) == noErr)
        #expect(VTSessionSetProperty(session, key: kVTPixelRotationPropertyKey_FlipVerticalOrientation, value: NSNumber(value: vertically)) == noErr)
        let turned = rotation.hasSuffix("90")
        let width = turned ? 32 : 64, height = turned ? 64 : 32
        let result = Self.buffer(kCVPixelFormatType_32BGRA, width: width, height: height)
        #expect(VTPixelRotationSessionRotateImage(session, Self.positions(width: 64, height: 32), result) == noErr)
        #expect([
            Self.position(result, 0, 0), Self.position(result, width - 1, 0), Self.position(result, 0, height - 1),
            Self.position(result, width - 1, height - 1),
        ] == corners)
    }

    @Test func properties() {
        let session = Self.session()
        #expect(Self.copy(session, kVTPixelRotationPropertyKey_Rotation) as? String == "Rotation0")
        #expect((Self.copy(session, kVTPixelRotationPropertyKey_FlipHorizontalOrientation) as? NSNumber)?.boolValue == false)
        #expect(VTSessionSetProperty(session, key: kVTPixelRotationPropertyKey_Rotation, value: "45" as NSString) == kVTParameterErr)
        #expect(VTSessionSetProperty(session, key: kVTPixelRotationPropertyKey_Rotation, value: NSNumber(value: 1)) == kVTParameterErr)
        #expect(VTSessionSetProperty(session, key: "Nothing" as NSString, value: NSNumber(value: 1)) == kVTPropertyNotSupportedErr)
        #expect(VTSessionSetProperty(session, key: kVTPixelRotationPropertyKey_Rotation, value: kVTRotation_180) == noErr)
        #expect(Self.copy(session, kVTPixelRotationPropertyKey_Rotation) as? String == "Rotation180")
        #expect(VTSessionSetProperty(session, key: kVTPixelRotationPropertyKey_Rotation, value: nil) == noErr)
        #expect(Self.copy(session, kVTPixelRotationPropertyKey_Rotation) as? String == "Rotation0")
    }

    @Test(arguments: [
        kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, kCVPixelFormatType_420YpCbCr8Planar, kCVPixelFormatType_OneComponent8,
        kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange,
    ])
    func formats(format: OSType) {
        let session = Self.session()
        VTSessionSetProperty(session, key: kVTPixelRotationPropertyKey_Rotation, value: kVTRotation_CW90)
        #expect(VTPixelRotationSessionRotateImage(session, Self.buffer(format, width: 64, height: 32), Self.buffer(format, width: 32, height: 64)) == noErr)
    }

    /// Luma and chroma go to the same corner.
    @Test func chroma() {
        let source = Self.buffer(kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, width: 64, height: 32)
        CVPixelBufferLockBaseAddress(source, [])
        for plane in 0..<2 {
            let base = CVPixelBufferGetBaseAddressOfPlane(source, plane)!
            memset(base, 128, CVPixelBufferGetBytesPerRowOfPlane(source, plane) * CVPixelBufferGetHeightOfPlane(source, plane))
            // The first corner's.
            base.storeBytes(of: 200, as: UInt8.self)
        }
        CVPixelBufferUnlockBaseAddress(source, [])
        let result = Self.buffer(kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, width: 32, height: 64)
        let session = Self.session()
        VTSessionSetProperty(session, key: kVTPixelRotationPropertyKey_Rotation, value: kVTRotation_CW90)
        #expect(VTPixelRotationSessionRotateImage(session, source, result) == noErr)
        CVPixelBufferLockBaseAddress(result, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(result, .readOnly) }
        #expect(CVPixelBufferGetBaseAddressOfPlane(result, 0)!.load(fromByteOffset: 31, as: UInt8.self) == 200)
        #expect(CVPixelBufferGetBaseAddressOfPlane(result, 1)!.load(fromByteOffset: 30, as: UInt8.self) == 200)
        #expect(CVPixelBufferGetBaseAddressOfPlane(result, 0)!.load(fromByteOffset: 0, as: UInt8.self) == 128)
    }

    @Test func convertingAndScaling() {
        let session = Self.session()
        VTSessionSetProperty(session, key: kVTPixelRotationPropertyKey_Rotation, value: kVTRotation_CW90)
        let source = Self.positions(width: 64, height: 32)
        #expect(VTPixelRotationSessionRotateImage(session, source, Self.buffer(kCVPixelFormatType_32BGRA, width: 64, height: 32)) == noErr)
        #expect(VTPixelRotationSessionRotateImage(
            session, source, Self.buffer(kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, width: 32, height: 64)) == noErr)
    }

    @Test func attachments() {
        let source = Self.positions(width: 64, height: 32)
        CVBufferSetAttachment(source, kCVImageBufferColorPrimariesKey, kCVImageBufferColorPrimaries_P3_D65, .shouldPropagate)
        CVBufferSetAttachment(source, "own" as NSString, NSNumber(value: 1), .shouldNotPropagate)
        let result = Self.buffer(kCVPixelFormatType_32BGRA, width: 64, height: 32)
        #expect(VTPixelRotationSessionRotateImage(Self.session(), source, result) == noErr)
        #expect(CVBufferCopyAttachment(result, kCVImageBufferColorPrimariesKey, nil) as? String == "P3_D65")
        #expect(CVBufferCopyAttachment(result, "own" as NSString, nil) == nil)
    }

    @Test func ended() {
        let session = Self.session()
        VTPixelRotationSessionInvalidate(session)
        let source = Self.positions(width: 64, height: 32)
        #expect(VTPixelRotationSessionRotateImage(session, source, Self.positions(width: 64, height: 32)) == kVTInvalidSessionErr)
    }
}
