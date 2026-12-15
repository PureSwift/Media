import Foundation

/// Where an encoder keeps what one pass over the pictures taught it for the
/// next: files in a directory of its own, gone once it's closed.
public final class VTMultiPassStorage: @unchecked Sendable {

    private let lock = NSLock()

    private let claim: FileClaim

    private let directory: String

    private var isClosed = false

    fileprivate init(claim: FileClaim) {
        self.claim = claim
        directory = NSTemporaryDirectory() + "/VTMultiPassStorage-\(UUID().uuidString)"
    }

    deinit {
        try? FileManager.default.removeItem(atPath: directory)
    }

    /// The file for what a pass learnt of a stream.
    func statisticsPath(pass: Int, stream: Int) -> String {
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        return "\(directory)/\(pass)-\(stream)"
    }

    /// Gives a pass a copy of what the one before it learnt; false if it
    /// learnt nothing.
    func copyStatistics(from before: String, to path: String) -> Bool {
        let files = FileManager.default
        guard files.fileExists(atPath: before) else { return false }
        for suffix in ["", ".mbtree"] where files.fileExists(atPath: before + suffix) {
            try? files.removeItem(atPath: path + suffix)
            try? files.copyItem(atPath: before + suffix, toPath: path + suffix)
        }
        return files.fileExists(atPath: path)
    }

    fileprivate func close() -> OSStatus {
        lock.lock()
        defer { lock.unlock() }
        guard !isClosed else { return kVTMultiPassStorageInvalidErr }
        isClosed = true
        return noErr
    }
}

/// A file that a silo or storage was given the name of: made with it, and
/// removed when it goes. Each needs the name to itself.
final class FileClaim: Sendable {

    private let path: String?

    /// Claims a file, or none for no URL.
    static func make(_ url: CFURL?) -> (status: OSStatus, claim: FileClaim?) {
        guard let url else { return (noErr, FileClaim(path: nil)) }
        let path = (url as URL).path
        let descriptor = open(path, O_CREAT | O_EXCL | O_WRONLY, 0o600)
        guard descriptor >= 0 else { return (errno == EEXIST ? kVTMultiPassStorageInvalidErr : -17913, nil) }
        Foundation.close(descriptor)
        return (noErr, FileClaim(path: path))
    }

    private init(path: String?) {
        self.path = path
    }

    deinit {
        if let path { unlink(path) }
    }
}

// MARK: Functions

/// Storage for the passes of a compression session, whose
/// `MultiPassStorage` property it's set as. `fileURL` must name a file
/// that isn't there yet, or be nil; `timeRange` and `options` are hints.
@discardableResult
public func VTMultiPassStorageCreate(
    allocator: CFAllocator?,
    fileURL: CFURL?,
    timeRange: CMTimeRange,
    options: CFDictionary?,
    multiPassStorageOut: UnsafeMutablePointer<VTMultiPassStorage?>
) -> OSStatus {
    multiPassStorageOut.pointee = nil
    let (status, claim) = FileClaim.make(fileURL)
    guard let claim else { return status }
    multiPassStorageOut.pointee = VTMultiPassStorage(claim: claim)
    return noErr
}

/// Ends the storage's use: `kVTMultiPassStorageInvalidErr` the second time.
@discardableResult
public func VTMultiPassStorageClose(_ multiPassStorage: VTMultiPassStorage) -> OSStatus {
    multiPassStorage.close()
}

@discardableResult
public func VTMultiPassStorageGetTypeID() -> CFTypeID {
    79
}
