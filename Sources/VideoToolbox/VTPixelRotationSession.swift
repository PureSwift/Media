import Foundation
import PixelBuffers

/// Turns and mirrors pictures from one pixel buffer to another, converting
/// and scaling them too if the buffers differ.
///
/// As with Apple's: the picture is turned by `Rotation` first, and then
/// mirrored as the destination is seen.
public final class VTPixelRotationSession: @unchecked Sendable {

    private let lock = NSRecursiveLock()

    private var isInvalid = false

    private var rotation = kVTRotation_0 as String

    private var flipsHorizontally = false

    private var flipsVertically = false

    /// What converts and scales, where it must.
    private var transfer: VTPixelTransferSession?

    /// Pictures between one step and the next.
    private var between: [String: CVPixelBuffer] = [:]

    fileprivate init() {
        VTPixelTransferSessionCreate(allocator: nil, pixelTransferSessionOut: &transfer)
    }

    fileprivate func rotate(_ source: CVPixelBuffer, into destination: CVPixelBuffer) -> OSStatus {
        lock.lock()
        defer { lock.unlock() }
        guard !isInvalid, let transfer else { return kVTInvalidSessionErr }
        guard source.pixelBuffer.isInMemory, destination.pixelBuffer.isInMemory else { return kVTPixelRotationNotSupportedErr }
        let isTurned = rotation == kVTRotation_CW90 as String || rotation == kVTRotation_CCW90 as String
        let width = CVPixelBufferGetWidth(source), height = CVPixelBufferGetHeight(source)
        let turned = isTurned ? (width: height, height: width) : (width: width, height: height)

        // Formats whose samples each cover as much across as down turn as
        // they are; others do through BGRA.
        var picture = source
        if !canTurn(source) {
            guard let converted = buffer("from", width, height, kCVPixelFormatType_32BGRA) else { return kVTAllocationFailedErr }
            guard VTPixelTransferSessionTransferImage(transfer, from: source, to: converted) == noErr else { return kVTPixelRotationNotSupportedErr }
            picture = converted
        }
        let format = CVPixelBufferGetPixelFormatType(picture)
        if format == CVPixelBufferGetPixelFormatType(destination),
           turned == (CVPixelBufferGetWidth(destination), CVPixelBufferGetHeight(destination)) {
            turn(picture, into: destination)
            CVBufferPropagateAttachments(source, destination)
            return noErr
        }
        guard let result = buffer("to", turned.width, turned.height, format) else { return kVTAllocationFailedErr }
        turn(picture, into: result)
        CVBufferRemoveAllAttachments(result)
        CVBufferPropagateAttachments(picture, result)
        guard VTPixelTransferSessionTransferImage(transfer, from: result, to: destination) == noErr else { return kVTPixelRotationNotSupportedErr }
        return noErr
    }

    /// Whether a buffer's samples can be moved one by one.
    private func canTurn(_ buffer: CVPixelBuffer) -> Bool {
        let planes = buffer.pixelBuffer.format.planes
        return planes.first?.horizontalSubsampling == 1 && planes.allSatisfy { $0.horizontalSubsampling == $0.verticalSubsampling }
    }

    /// A buffer for a step, kept for the next picture.
    private func buffer(_ step: String, _ width: Int, _ height: Int, _ format: OSType) -> CVPixelBuffer? {
        if let kept = between[step], CVPixelBufferGetWidth(kept) == width, CVPixelBufferGetHeight(kept) == height,
           CVPixelBufferGetPixelFormatType(kept) == format { return kept }
        var made: CVPixelBuffer?
        CVPixelBufferCreate(nil, width, height, format, nil, &made)
        between[step] = made
        return made
    }

    /// Moves each sample of each plane to where it goes.
    private func turn(_ source: CVPixelBuffer, into destination: CVPixelBuffer) {
        let from = source.pixelBuffer, to = destination.pixelBuffer
        for (index, plane) in from.format.planes.enumerated() {
            let size = plane.size(width: from.width, height: from.height)
            // Where the destination's first sample is in the source, and the
            // steps from one to the next, across and down.
            var start = (x: 0, y: 0), across = (x: 1, y: 0), down = (x: 0, y: 1)
            var width = size.width, height = size.height
            switch rotation as CFString {
            case kVTRotation_CW90:
                (start, across, down) = ((0, size.height - 1), (0, -1), (1, 0))
                (width, height) = (height, width)
            case kVTRotation_180:
                (start, across, down) = ((size.width - 1, size.height - 1), (-1, 0), (0, -1))
            case kVTRotation_CCW90:
                (start, across, down) = ((size.width - 1, 0), (0, 1), (-1, 0))
                (width, height) = (height, width)
            default: break
            }
            if flipsHorizontally {
                start = (start.x + across.x * (width - 1), start.y + across.y * (width - 1))
                across = (-across.x, -across.y)
            }
            if flipsVertically {
                start = (start.x + down.x * (height - 1), start.y + down.y * (height - 1))
                down = (-down.x, -down.y)
            }
            let bytes = plane.bytesPerElement, stride = from.planes[index].bytesPerRow, rows = to.planes[index].bytesPerRow
            let offset = start.y * stride + start.x * bytes
            let step = across.y * stride + across.x * bytes, line = down.y * stride + down.x * bytes
            from.withPlane(index) { input in
                to.withMutablePlane(index) { output in
                    for y in 0..<height {
                        let first = input.baseAddress! + offset + y * line, row = output.baseAddress! + y * rows
                        move(first, step, row, bytes, width)
                    }
                }
            }
        }
    }

    /// Copies a row of samples, each `step` bytes after the last.
    private func move(_ first: UnsafeRawPointer, _ step: Int, _ row: UnsafeMutableRawPointer, _ bytes: Int, _ count: Int) {
        func each<T: BitwiseCopyable>(_: T.Type) {
            for x in 0..<count {
                row.storeBytes(of: first.loadUnaligned(fromByteOffset: x * step, as: T.self), toByteOffset: x * bytes, as: T.self)
            }
        }
        switch bytes {
        case _ where step == bytes: row.copyMemory(from: first, byteCount: count * bytes)
        case 1: each(UInt8.self)
        case 2: each(UInt16.self)
        case 4: each(UInt32.self)
        case 8: each(UInt64.self)
        default: for x in 0..<count { (row + x * bytes).copyMemory(from: first + x * step, byteCount: bytes) }
        }
    }

    fileprivate func invalidate() {
        lock.lock()
        defer { lock.unlock() }
        isInvalid = true
        transfer = nil
        between.removeAll()
    }
}

extension VTPixelRotationSession: VTPropertySession {

    private static let rotations = [kVTRotation_0, kVTRotation_CW90, kVTRotation_180, kVTRotation_CCW90].map { $0 as String }

    func copySupportedProperties() -> (status: OSStatus, properties: [String: Any]?) {
        lock.lock()
        defer { lock.unlock() }
        guard !isInvalid else { return (kVTInvalidSessionErr, nil) }
        return (noErr, [
            kVTPixelRotationPropertyKey_Rotation as String: describeProperty(type: kVTPropertyType_Enumeration, values: Self.rotations),
            kVTPixelRotationPropertyKey_FlipHorizontalOrientation as String: describeProperty(type: kVTPropertyType_Boolean),
            kVTPixelRotationPropertyKey_FlipVerticalOrientation as String: describeProperty(type: kVTPropertyType_Boolean),
        ])
    }

    func copyProperty(_ key: String) -> (status: OSStatus, value: CFTypeRef?) {
        lock.lock()
        defer { lock.unlock() }
        guard !isInvalid else { return (kVTInvalidSessionErr, nil) }
        switch key as CFString {
        case kVTPixelRotationPropertyKey_Rotation: return (noErr, rotation as NSString)
        case kVTPixelRotationPropertyKey_FlipHorizontalOrientation:
            return (noErr, flipsHorizontally ? kCFBooleanTrue : kCFBooleanFalse)
        case kVTPixelRotationPropertyKey_FlipVerticalOrientation:
            return (noErr, flipsVertically ? kCFBooleanTrue : kCFBooleanFalse)
        default: return (kVTPropertyNotSupportedErr, nil)
        }
    }

    /// Sets a property, or puts it back as it was with nil.
    func setProperty(_ key: String, _ value: CFTypeRef?) -> OSStatus {
        lock.lock()
        defer { lock.unlock() }
        guard !isInvalid else { return kVTInvalidSessionErr }
        switch key as CFString {
        case kVTPixelRotationPropertyKey_Rotation:
            guard let name = value == nil ? kVTRotation_0 as String : value as? String, Self.rotations.contains(name) else { return kVTParameterErr }
            rotation = name
        case kVTPixelRotationPropertyKey_FlipHorizontalOrientation, kVTPixelRotationPropertyKey_FlipVerticalOrientation:
            guard let flips = value == nil ? false : boolean(value) else { return kVTParameterErr }
            if key == kVTPixelRotationPropertyKey_FlipHorizontalOrientation as String { flipsHorizontally = flips } else { flipsVertically = flips }
        default: return kVTPropertyNotSupportedErr
        }
        return noErr
    }
}

// MARK: Functions

/// A session that turns pictures, by its `Rotation` and `Flip…` properties.
@discardableResult
public func VTPixelRotationSessionCreate(
    _ allocator: CFAllocator?,
    _ pixelRotationSessionOut: UnsafeMutablePointer<VTPixelRotationSession?>
) -> OSStatus {
    pixelRotationSessionOut.pointee = VTPixelRotationSession()
    return noErr
}

/// Turns `sourceBuffer`'s picture into `destinationBuffer`, in its format
/// and at its size.
@discardableResult
public func VTPixelRotationSessionRotateImage(
    _ session: VTPixelRotationSession,
    _ sourceBuffer: CVPixelBuffer,
    _ destinationBuffer: CVPixelBuffer
) -> OSStatus {
    session.rotate(sourceBuffer, into: destinationBuffer)
}

/// Ends a session: it turns no more.
public func VTPixelRotationSessionInvalidate(_ session: VTPixelRotationSession) {
    session.invalidate()
}

@discardableResult
public func VTPixelRotationSessionGetTypeID() -> CFTypeID {
    78
}
