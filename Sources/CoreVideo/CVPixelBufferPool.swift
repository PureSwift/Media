import Synchronization

/// Makes pixel buffers of one size and format, reusing the memory of those
/// that went.
public final class CVPixelBufferPool: @unchecked Sendable {

    let layout: PixelLayout

    /// The attributes the pool was made with.
    let attributes: CFDictionary?

    let pixelBufferAttributes: CFDictionary

    /// How many unused buffers' memory it keeps.
    private let maximumIdleCount: Int

    /// The seconds an unused buffer's memory is kept for; 0 for always.
    private let maximumAge: Double

    private struct State {
        var idle: [(memory: PixelMemory, since: ContinuousClock.Instant)] = []
        var inUse = 0
    }

    private let state = Mutex(State())

    init(layout: PixelLayout, attributes: CFDictionary?, pixelBufferAttributes: CFDictionary) {
        self.layout = layout
        self.attributes = attributes
        self.pixelBufferAttributes = pixelBufferAttributes
        maximumIdleCount = max(attributes.flatMap { integer($0, kCVPixelBufferPoolMinimumBufferCountKey) } ?? 0, 4)
        maximumAge = (attributes?[kCVPixelBufferPoolMaximumBufferAgeKey] as? NSNumber)?.doubleValue ?? 1
    }

    /// A buffer, unless as many as `threshold` are in use.
    func make(threshold: Int?) -> (CVReturn, CVPixelBuffer?) {
        let (memory, isFull) = state.withLock { state -> (PixelMemory?, Bool) in
            if let threshold, state.inUse >= threshold { return (nil, true) }
            state.inUse += 1
            return (state.idle.popLast()?.memory, false)
        }
        if isFull { return (kCVReturnWouldExceedAllocationThreshold, nil) }
        guard let memory = memory ?? PixelMemory(byteCount: layout.byteCount) else {
            state.withLock { $0.inUse -= 1 }
            return (kCVReturnAllocationFailed, nil)
        }
        let buffer = layout.buffer(in: memory, attributes: pixelBufferAttributes, pool: self) { [weak self] memory in self?.recycle(memory) }
        return (kCVReturnSuccess, buffer)
    }

    private func recycle(_ memory: PixelMemory) {
        state.withLock { state in
            state.inUse -= 1
            if state.idle.count < maximumIdleCount { state.idle.append((memory, .now)) }
        }
    }

    /// Frees unused memory: all of it, or what's been unused too long.
    func flush(all: Bool) {
        state.withLock { state in
            state.idle.removeAll { all || maximumAge > 0 && $0.since.duration(to: .now) >= .seconds(maximumAge) }
        }
    }
}

public struct CVPixelBufferPoolFlushFlags: OptionSet, Sendable {

    public var rawValue: CVOptionFlags

    public init(rawValue: CVOptionFlags) {
        self.rawValue = rawValue
    }

    /// Frees all the memory not in use, not only what is past the pool's
    /// limits.
    public static let excessBuffers = CVPixelBufferPoolFlushFlags(rawValue: 1)
}

/// A pool of buffers whose width, height and format the pixel buffer
/// attributes say; `kCVReturnInvalidPixelBufferAttributes` if they don't.
@discardableResult
public func CVPixelBufferPoolCreate(
    _ allocator: CFAllocator?,
    _ poolAttributes: CFDictionary?,
    _ pixelBufferAttributes: CFDictionary?,
    _ poolOut: UnsafeMutablePointer<CVPixelBufferPool?>
) -> CVReturn {
    guard let pixelBufferAttributes,
        let width = integer(pixelBufferAttributes, kCVPixelBufferWidthKey),
        let height = integer(pixelBufferAttributes, kCVPixelBufferHeightKey),
        let type = integer(pixelBufferAttributes, kCVPixelBufferPixelFormatTypeKey),
        width > 0, height > 0
    else { return kCVReturnInvalidPixelBufferAttributes }
    guard let record = PixelFormatRecord.of(OSType(truncatingIfNeeded: type)) else { return kCVReturnInvalidPixelFormat }
    guard let layout = PixelLayout(width: width, height: height, record: record, attributes: pixelBufferAttributes) else {
        return kCVReturnInvalidPixelBufferAttributes
    }
    poolOut.pointee = CVPixelBufferPool(layout: layout, attributes: poolAttributes, pixelBufferAttributes: pixelBufferAttributes)
    return kCVReturnSuccess
}

/// A buffer of the pool's: the memory of one that went, if there is one,
/// with whatever pixels it last held; else new memory, its bytes 0.
@discardableResult
public func CVPixelBufferPoolCreatePixelBuffer(
    _ allocator: CFAllocator?,
    _ pixelBufferPool: CVPixelBufferPool,
    _ pixelBufferOut: UnsafeMutablePointer<CVPixelBuffer?>
) -> CVReturn {
    CVPixelBufferPoolCreatePixelBufferWithAuxAttributes(allocator, pixelBufferPool, nil, pixelBufferOut)
}

/// A buffer of the pool's, or `kCVReturnWouldExceedAllocationThreshold` if
/// as many as the attributes' `kCVPixelBufferPoolAllocationThresholdKey` are
/// in use.
@discardableResult
public func CVPixelBufferPoolCreatePixelBufferWithAuxAttributes(
    _ allocator: CFAllocator?,
    _ pixelBufferPool: CVPixelBufferPool,
    _ auxAttributes: CFDictionary?,
    _ pixelBufferOut: UnsafeMutablePointer<CVPixelBuffer?>
) -> CVReturn {
    let (status, buffer) = pixelBufferPool.make(threshold: auxAttributes.flatMap { integer($0, kCVPixelBufferPoolAllocationThresholdKey) })
    pixelBufferOut.pointee = buffer
    return status
}

/// The number that says an object is a pool.
@discardableResult
public func CVPixelBufferPoolGetTypeID() -> CFTypeID {
    CFTypeID(bitPattern: ObjectIdentifier(CVPixelBufferPool.self).hashValue)
}

/// The attributes the pool was made with, if any.
@discardableResult
public func CVPixelBufferPoolGetAttributes(_ pool: CVPixelBufferPool) -> CFDictionary? {
    pool.attributes
}

/// The attributes the pool's buffers were asked for with.
@discardableResult
public func CVPixelBufferPoolGetPixelBufferAttributes(_ pool: CVPixelBufferPool) -> CFDictionary? {
    pool.pixelBufferAttributes
}

/// Frees the memory of buffers not in use: that unused for longer than the
/// pool keeps it, or all with `.excessBuffers`.
public func CVPixelBufferPoolFlush(_ pool: CVPixelBufferPool, _ options: CVPixelBufferPoolFlushFlags) {
    pool.flush(all: options.contains(.excessBuffers))
}

// MARK: - Attribute keys

public nonisolated(unsafe) let kCVPixelBufferPoolMinimumBufferCountKey: CFString = "MinimumBufferCount"
public nonisolated(unsafe) let kCVPixelBufferPoolMaximumBufferAgeKey: CFString = "MaximumBufferAge"
