import Foundation

/// Keeps the samples of several passes of an encoder: each pass replaces
/// those of the times it goes over again.
///
/// As with Apple's, samples are added in decode order, within the times of
/// the pass, and read back in order.
public final class VTFrameSilo: @unchecked Sendable {

    private let lock = NSRecursiveLock()

    private let claim: FileClaim

    /// All the time there are samples for, or not a range if that isn't
    /// known.
    private let timeRange: CMTimeRange

    /// The times this pass goes over; nil for the first, over all of them.
    private var ranges: [CMTimeRange]?

    /// The samples, in decode order.
    private var samples: [CMSampleBuffer] = []

    /// The last sample of this pass.
    private var last: CMSampleBuffer?

    fileprivate init(claim: FileClaim, timeRange: CMTimeRange) {
        self.claim = claim
        self.timeRange = timeRange
    }

    /// When a sample is decoded, which is the order they're kept in.
    private func order(_ sample: CMSampleBuffer) -> CMTime {
        let decode = CMSampleBufferGetDecodeTimeStamp(sample)
        return decode.isNumeric ? decode : CMSampleBufferGetPresentationTimeStamp(sample)
    }

    fileprivate func add(_ sample: CMSampleBuffer) -> OSStatus {
        lock.lock()
        defer { lock.unlock() }
        let time = CMSampleBufferGetPresentationTimeStamp(sample)
        guard time.isNumeric else { return kVTFrameSiloInvalidTimeStampErr }
        if let ranges {
            guard ranges.contains(where: { $0.contains(time) }) else { return kVTFrameSiloInvalidTimeStampErr }
        } else if timeRange.isValid, !timeRange.contains(time) {
            return kVTFrameSiloInvalidTimeStampErr
        }
        let when = order(sample)
        if let last, when <= order(last) { return kVTParameterErr }
        // After those decoded before it.
        samples.insert(sample, at: samples.lastIndex { order($0) <= when }.map { $0 + 1 } ?? 0)
        last = sample
        return noErr
    }

    /// Starts a pass over `ranges`, whose samples go.
    fileprivate func setRanges(_ ranges: [CMTimeRange]) -> OSStatus {
        lock.lock()
        defer { lock.unlock() }
        for (range, next) in zip(ranges, ranges.dropFirst()) where range.end > next.start {
            return kVTFrameSiloInvalidTimeRangeErr
        }
        guard ranges.allSatisfy(\.isValid) else { return kVTFrameSiloInvalidTimeRangeErr }
        samples.removeAll { sample in
            let time = CMSampleBufferGetPresentationTimeStamp(sample)
            return ranges.contains { $0.contains(time) }
        }
        self.ranges = ranges
        last = nil
        return noErr
    }

    /// How much of the pass's time is before its last sample.
    fileprivate func progress() -> Float32 {
        lock.lock()
        defer { lock.unlock() }
        guard let last else { return 0 }
        let time = CMSampleBufferGetPresentationTimeStamp(last)
        let ranges = ranges ?? [timeRange]
        guard ranges.allSatisfy({ $0.isValid && $0.duration.isNumeric }) else { return 0 }
        let whole = ranges.reduce(0) { $0 + $1.duration.seconds }
        let done = ranges.reduce(0) { $0 + min(max((time - $1.start).seconds, 0), $1.duration.seconds) }
        return whole > 0 ? Float32(done / whole) : 0
    }

    /// The samples of a range of time, or all for no range.
    fileprivate func samples(in range: CMTimeRange) -> [CMSampleBuffer] {
        lock.lock()
        defer { lock.unlock() }
        guard range.isValid else { return samples }
        return samples.filter { range.contains(CMSampleBufferGetPresentationTimeStamp($0)) }
    }
}

// MARK: Functions

/// A silo for samples of `timeRange`. `fileURL` must name a file that
/// isn't there yet, or be nil; samples are kept in memory here.
@discardableResult
public func VTFrameSiloCreate(
    allocator: CFAllocator?,
    fileURL: CFURL?,
    timeRange: CMTimeRange,
    options: CFDictionary?,
    frameSiloOut: UnsafeMutablePointer<VTFrameSilo?>
) -> OSStatus {
    frameSiloOut.pointee = nil
    let (status, claim) = FileClaim.make(fileURL)
    guard let claim else { return status }
    frameSiloOut.pointee = VTFrameSilo(claim: claim, timeRange: timeRange)
    return noErr
}

@discardableResult
public func VTFrameSiloGetTypeID() -> CFTypeID {
    80
}

/// Adds a sample, decoded after the last: `kVTFrameSiloInvalidTimeStampErr`
/// for a time this pass doesn't go over.
@discardableResult
public func VTFrameSiloAddSampleBuffer(_ silo: VTFrameSilo, sampleBuffer: CMSampleBuffer) -> OSStatus {
    silo.add(sampleBuffer)
}

/// Starts another pass, over these times, in order and apart: the samples
/// there are in them go.
@discardableResult
public func VTFrameSiloSetTimeRangesForNextPass(
    _ silo: VTFrameSilo,
    timeRangeCount: CMItemCount,
    timeRangeArray: UnsafePointer<CMTimeRange>
) -> OSStatus {
    silo.setRanges(Array(UnsafeBufferPointer(start: timeRangeArray, count: timeRangeCount)))
}

/// How far through its times this pass is, from 0 to 1.
@discardableResult
public func VTFrameSiloGetProgressOfCurrentPass(_ silo: VTFrameSilo, progressOut: UnsafeMutablePointer<Float32>) -> OSStatus {
    progressOut.pointee = silo.progress()
    return noErr
}

/// Calls `callback` with each sample of `timeRange`, all of them for
/// `.invalid`, until one returns an error, which is returned.
@discardableResult
public func VTFrameSiloCallFunctionForEachSampleBuffer(
    _ silo: VTFrameSilo,
    in timeRange: CMTimeRange,
    refcon: UnsafeMutableRawPointer?,
    callback: (UnsafeMutableRawPointer?, CMSampleBuffer) -> OSStatus
) -> OSStatus {
    VTFrameSiloCallBlockForEachSampleBuffer(silo, in: timeRange) { callback(refcon, $0) }
}

/// Calls `handler` with each sample of `timeRange`, all of them for
/// `.invalid`, until one returns an error, which is returned.
@discardableResult
public func VTFrameSiloCallBlockForEachSampleBuffer(
    _ silo: VTFrameSilo,
    in timeRange: CMTimeRange,
    handler: (CMSampleBuffer) -> OSStatus
) -> OSStatus {
    for sample in silo.samples(in: timeRange) {
        let status = handler(sample)
        guard status == noErr else { return status }
    }
    return noErr
}
