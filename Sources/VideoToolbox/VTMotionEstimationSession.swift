import CoreMedia
import Foundation
import PixelBuffers

/// What became of an estimate.
public struct __VTMotionEstimationInfoFlags: OptionSet, Hashable, Sendable {

    public var rawValue: UInt32

    public init(rawValue: UInt32) {
        self.rawValue = rawValue
    }
}

/// Where an estimate goes.
public typealias VTMotionEstimationOutputHandler = (
    _ status: OSStatus,
    _ infoFlags: __VTMotionEstimationInfoFlags,
    _ additionalInfo: CFDictionary?,
    _ motionVectors: CVPixelBuffer?
) -> Void

/// Finds where each block of a picture came from in another.
///
/// As with Apple's, the vectors are a pixel buffer with a pixel for each
/// block, of two half-precision numbers: how many pixels across and down
/// the block's place in the reference is from its place in the picture.
/// It's done in software, by the luma of each: first in the pictures at a
/// quarter of their size, then around the likeliest places at their own.
/// `useMultiPassSearch` tries every place nearby at full size too.
public final class VTMotionEstimationSession: Sendable {

    public enum BlockSize: Int, Sendable {
        case blockSize16x16
        case blockSize4x4
    }

    public struct FrameFlags: OptionSet, Sendable {

        public var rawValue: UInt32

        public init(rawValue: UInt32) {
            self.rawValue = rawValue
        }

        /// The next estimate's reference will be this one's picture, so
        /// what's been worked out of it is kept.
        public static let currentBufferWillBeNextReferenceBuffer = FrameFlags(rawValue: 1 << 0)
    }

    public struct Motion: Sendable {

        public var _motionVector: CVReadOnlyPixelBuffer

        public var motionVector: CVReadOnlyPixelBuffer { _motionVector }
    }

    private let width: Int

    private let height: Int

    private let blockSize: BlockSize

    public let label: String?

    public let useMultiPassSearch: Bool

    /// The last picture's luma, when it's to be the next reference.
    private let kept = Kept()

    private final class Kept: @unchecked Sendable {
        let lock = NSLock()
        var picture: ObjectIdentifier?
        var buffer: CVPixelBuffer?
        var luma: Luma?
    }

    public init(
        width: UInt32,
        height: UInt32,
        motionVectorSize: BlockSize = .blockSize16x16,
        useMultiPassSearch: Bool = false,
        label: String? = nil
    ) throws {
        guard (1...8192).contains(width), (1...8192).contains(height) else { throw statusError(kVTParameterErr) }
        self.width = Int(width)
        self.height = Int(height)
        self.label = label
        self.useMultiPassSearch = useMultiPassSearch
        blockSize = motionVectorSize
    }

    public var motionVectorSize: BlockSize {
        get throws { blockSize }
    }

    /// The pixel buffers it takes best. It converts and scales others.
    public var sourcePixelBufferAttributes: [String: any Sendable] {
        [
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height,
            kCVPixelBufferPixelFormatTypeKey as String: [
                kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, kCVPixelFormatType_420YpCbCr8BiPlanarFullRange,
                kCVPixelFormatType_420YpCbCr8Planar, kCVPixelFormatType_OneComponent8, kCVPixelFormatType_32BGRA,
            ],
            kCVPixelBufferBytesPerRowAlignmentKey as String: 64,
        ]
    }

    /// The motion of `currentImage` from `referenceImage`.
    public func motion(
        of currentImage: CVReadOnlyPixelBuffer,
        comparedTo referenceImage: CVReadOnlyPixelBuffer,
        flags: FrameFlags = .init(rawValue: 0)
    ) async throws -> Motion {
        let reference = try luma(of: referenceImage, isReference: true)
        let current = try luma(of: currentImage, isReference: false)
        if flags.contains(.currentBufferWillBeNextReferenceBuffer) { keep(current, of: currentImage) }

        let side = blockSize == .blockSize16x16 ? 16 : 4
        let across = (width + side - 1) / side, down = (height + side - 1) / side
        var made: CVPixelBuffer?
        CVPixelBufferCreate(nil, across, down, kCVPixelFormatType_TwoComponent16Half,
                            [kCVPixelBufferBytesPerRowAlignmentKey as String: 64] as NSDictionary, &made)
        guard let made else { throw statusError(kVTAllocationFailedErr) }
        let vectors = made.pixelBuffer
        let rows = vectors.planes[0].bytesPerRow
        let search = Search(current: current, reference: reference, side: side, isExhaustive: useMultiPassSearch)
        vectors.withMutablePlane(0) { bytes in
            var above = [(x: Int, y: Int)](repeating: (0, 0), count: across)
            for y in 0..<down {
                var left = (x: 0, y: 0)
                for x in 0..<across {
                    let found = search.motion(x: x * side, y: y * side, near: [left, above[x], above[min(x + 1, across - 1)]])
                    left = found
                    above[x] = found
                    bytes.storeBytes(of: Float16(found.x), toByteOffset: y * rows + x * 4, as: Float16.self)
                    bytes.storeBytes(of: Float16(found.y), toByteOffset: y * rows + x * 4 + 2, as: Float16.self)
                }
            }
        }
        return Motion(_motionVector: CVReadOnlyPixelBuffer(unsafeBuffer: made))
    }

    private func keep(_ luma: Luma, of image: CVReadOnlyPixelBuffer) {
        image.withUnsafeBuffer { buffer in
            kept.lock.lock()
            defer { kept.lock.unlock() }
            kept.picture = ObjectIdentifier(buffer)
            kept.buffer = buffer
            kept.luma = luma
        }
    }

    /// A picture's luma, at the session's size.
    private func luma(of image: CVReadOnlyPixelBuffer, isReference: Bool) throws -> Luma {
        try image.withUnsafeBuffer { buffer in
            if isReference {
                kept.lock.lock()
                defer { kept.lock.unlock() }
                if kept.picture == ObjectIdentifier(buffer), let luma = kept.luma { return luma }
            }
            var source = buffer
            let pixels = buffer.pixelBuffer
            let isLuma = pixels.format.isYUV && pixels.format.bitsPerComponent == 8 && pixels.format.planes[0].bytesPerElement == 1
                && pixels.format.planes[0].horizontalSubsampling == 1 || pixels.format == .gray8
            if !isLuma || !pixels.isInMemory || pixels.width != width || pixels.height != height {
                var session: VTPixelTransferSession?, converted: CVPixelBuffer?
                VTPixelTransferSessionCreate(allocator: nil, pixelTransferSessionOut: &session)
                CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, nil, &converted)
                guard let session, let converted else { throw statusError(kVTAllocationFailedErr) }
                let status = VTPixelTransferSessionTransferImage(session, from: buffer, to: converted)
                guard status == noErr else { throw statusError(status) }
                source = converted
            }
            let plane = source.pixelBuffer
            return plane.withPlane(0) { Luma(width: width, height: height, bytes: $0, bytesPerRow: plane.planes[0].bytesPerRow) }
        }
    }
}

/// A picture's brightness, at its own size and a quarter of it.
private final class Luma: Sendable {

    let width: Int, height: Int
    let full: [UInt8]
    let smallWidth: Int, smallHeight: Int
    let small: [UInt8]

    init(width: Int, height: Int, bytes: UnsafeRawBufferPointer, bytesPerRow: Int) {
        self.width = width
        self.height = height
        let full = [UInt8](unsafeUninitializedCapacity: width * height) { out, count in
            for y in 0..<height {
                UnsafeMutableRawPointer(out.baseAddress! + y * width).copyMemory(from: bytes.baseAddress! + y * bytesPerRow, byteCount: width)
            }
            count = width * height
        }
        let smallWidth = max(width / 4, 1), smallHeight = max(height / 4, 1)
        small = full.withUnsafeBufferPointer { full in
            [UInt8](unsafeUninitializedCapacity: smallWidth * smallHeight) { out, count in
                for y in 0..<smallHeight {
                    for x in 0..<smallWidth {
                        var sum = 0
                        for dy in 0..<4 {
                            for dx in 0..<4 {
                                sum += Int(full[min(y * 4 + dy, height - 1) * width + min(x * 4 + dx, width - 1)])
                            }
                        }
                        out[y * smallWidth + x] = UInt8(sum / 16)
                    }
                }
                count = smallWidth * smallHeight
            }
        }
        self.full = full
        self.smallWidth = smallWidth
        self.smallHeight = smallHeight
    }
}

/// Looks for one picture's blocks in another.
private struct Search {

    let current: Luma
    let reference: Luma
    let side: Int
    let isExhaustive: Bool

    /// The block's place in the reference, from its own, that differs
    /// least from it. `near` are places that blocks beside it were found.
    func motion(x: Int, y: Int, near: [(x: Int, y: Int)]) -> (x: Int, y: Int) {
        current.full.withUnsafeBufferPointer { a in
            reference.full.withUnsafeBufferPointer { b in
                // A small block says little: what's around it helps.
                let window = max(side, 8)
                let left = min(max(x - (window - side) / 2, 0), max(current.width - window, 0))
                let top = min(max(y - (window - side) / 2, 0), max(current.height - window, 0))
                let width = min(window, current.width - left), height = min(window, current.height - top)
                var best = (x: 0, y: 0), least = Int.max

                func consider(_ dx: Int, _ dy: Int) {
                    let rx = left + dx, ry = top + dy
                    guard rx >= 0, ry >= 0, rx + width <= reference.width, ry + height <= reference.height else { return }
                    // Of two as good, the nearer.
                    var sum = abs(dx) + abs(dy)
                    for row in 0..<height {
                        let p = a.baseAddress! + (top + row) * current.width + left, q = b.baseAddress! + (ry + row) * reference.width + rx
                        for column in 0..<width { sum += abs(Int(p[column]) - Int(q[column])) }
                        if sum >= least { return }
                    }
                    least = sum
                    best = (dx, dy)
                }

                consider(0, 0)
                if least == 0 { return (0, 0) }
                for place in near { consider(place.x, place.y) }
                for place in coarse(x: left, y: top, width: width, height: height) {
                    for dy in -3...3 {
                        for dx in -3...3 { consider(place.x + dx, place.y + dy) }
                    }
                }
                if isExhaustive {
                    for dy in -16...16 {
                        for dx in -16...16 { consider(dx, dy) }
                    }
                }
                // And any nearer still, one step at a time.
                for _ in 0..<32 {
                    let from = best
                    for (dx, dy) in [(1, 0), (-1, 0), (0, 1), (0, -1)] { consider(from.x + dx, from.y + dy) }
                    if best == from { break }
                }
                return best
            }
        }
    }

    /// The likeliest places, from the small pictures.
    private func coarse(x: Int, y: Int, width: Int, height: Int) -> [(x: Int, y: Int)] {
        current.small.withUnsafeBufferPointer { a in
            reference.small.withUnsafeBufferPointer { b in
                let window = max((max(width, height) + 3) / 4, 4), range = 12
                let left = min(x / 4, max(current.smallWidth - window, 0)), top = min(y / 4, max(current.smallHeight - window, 0))
                let width = min(window, current.smallWidth), height = min(window, current.smallHeight)
                var found: [(sum: Int, x: Int, y: Int)] = []
                for dy in -range...range {
                    for dx in -range...range {
                        let rx = left + dx, ry = top + dy
                        guard rx >= 0, ry >= 0, rx + width <= reference.smallWidth, ry + height <= reference.smallHeight else { continue }
                        var sum = 0
                        for row in 0..<height {
                            for column in 0..<width {
                                sum += abs(Int(a[(top + row) * current.smallWidth + left + column])
                                           - Int(b[(ry + row) * reference.smallWidth + rx + column]))
                            }
                        }
                        if found.count < 4 || sum < found[found.count - 1].sum {
                            found.insert((sum, dx * 4, dy * 4), at: found.firstIndex { $0.sum > sum } ?? found.count)
                            if found.count > 4 { found.removeLast() }
                        }
                    }
                }
                return found.map { ($0.x, $0.y) }
            }
        }
    }
}
