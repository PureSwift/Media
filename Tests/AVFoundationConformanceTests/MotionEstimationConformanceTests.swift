#if !os(watchOS)
import CoreVideo
import Foundation
import Testing
import VideoToolbox

/// The motion a session finds, by Apple's VideoToolbox on its platforms,
/// and by this package's on Linux.
@Suite struct MotionEstimationConformanceTests {

    /// Squares of three pixels, each of its own gray, moved by so much.
    @available(macOS 26, iOS 26, tvOS 26, visionOS 26, *)
    private static func squares(movedBy dx: Int, _ dy: Int) -> CVReadOnlyPixelBuffer {
        var made: CVPixelBuffer?
        let attributes: NSDictionary = ["IOSurfaceProperties": [:] as [String: Any]]
        CVPixelBufferCreate(nil, 256, 128, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, attributes, &made)
        let buffer = made!
        CVPixelBufferLockBaseAddress(buffer, [])
        let luma = CVPixelBufferGetBaseAddressOfPlane(buffer, 0)!, rows = CVPixelBufferGetBytesPerRowOfPlane(buffer, 0)
        for y in 0..<128 {
            for x in 0..<256 {
                let column = (x - dx) / 3, row = (y - dy) / 3
                var hash = UInt32(truncatingIfNeeded: column &* 374_761_393 &+ row &* 668_265_263)
                hash = (hash ^ (hash >> 13)) &* 1_274_126_177
                luma.storeBytes(of: UInt8(truncatingIfNeeded: hash >> 16), toByteOffset: y * rows + x, as: UInt8.self)
            }
        }
        memset(CVPixelBufferGetBaseAddressOfPlane(buffer, 1)!, 128, CVPixelBufferGetBytesPerRowOfPlane(buffer, 1) * 64)
        CVPixelBufferUnlockBaseAddress(buffer, [])
        nonisolated(unsafe) let given = buffer
        return CVReadOnlyPixelBuffer(unsafeBuffer: given)
    }

    /// Apple's uses the Mac's encoder, and gives an error while others have
    /// all of it, as on a busy machine: tries again for ten seconds.
    private static func onceAvailable<T>(_ body: () async throws -> T) async throws -> T {
        for _ in 0..<50 {
            do {
                return try await body()
            } catch let error as NSError where error.domain == NSOSStatusErrorDomain && error.code == Int(kVTVideoEncoderNotAvailableNowErr) {
                try await Task.sleep(nanoseconds: 200_000_000)
            }
        }
        return try await body()
    }

    @available(macOS 26, iOS 26, tvOS 26, visionOS 26, *)
    @Test(.serialized, arguments: [(0, 0), (-8, 4)]) func motion(dx: Int, dy: Int) async throws {
        for (size, width, height) in [(VTMotionEstimationSession.BlockSize.blockSize16x16, 16, 8), (.blockSize4x4, 64, 32)] {
            let motion = try await Self.onceAvailable {
                let session = try VTMotionEstimationSession(width: 256, height: 128, motionVectorSize: size, useMultiPassSearch: true)
                return try await session.motion(of: Self.squares(movedBy: dx, dy), comparedTo: Self.squares(movedBy: 0, 0))
            }
            motion.motionVector.withUnsafeBuffer { buffer in
                #expect(CVPixelBufferGetWidth(buffer) == width)
                #expect(CVPixelBufferGetHeight(buffer) == height)
                #expect(CVPixelBufferGetPixelFormatType(buffer) == kCVPixelFormatType_TwoComponent16Half)
                CVPixelBufferLockBaseAddress(buffer, .readOnly)
                defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
                let base = CVPixelBufferGetBaseAddress(buffer)!
                let offset = height / 2 * CVPixelBufferGetBytesPerRow(buffer) + width / 2 * 4
                #expect(Float(Float16(bitPattern: base.load(fromByteOffset: offset, as: UInt16.self))) == Float(-dx))
                #expect(Float(Float16(bitPattern: base.load(fromByteOffset: offset + 2, as: UInt16.self))) == Float(-dy))
            }
        }
    }

    @available(macOS 26, iOS 26, tvOS 26, visionOS 26, *)
    @Test func sizes() async {
        await #expect(throws: NSError(domain: NSOSStatusErrorDomain, code: -12902)) {
            try await Self.onceAvailable { _ = try VTMotionEstimationSession(width: 0, height: 0) }
        }
        await #expect(throws: NSError(domain: NSOSStatusErrorDomain, code: -12902)) {
            try await Self.onceAvailable { _ = try VTMotionEstimationSession(width: 20000, height: 100) }
        }
        await #expect(throws: Never.self) {
            try await Self.onceAvailable { _ = try VTMotionEstimationSession(width: 100, height: 50) }
        }
    }
}
#endif
