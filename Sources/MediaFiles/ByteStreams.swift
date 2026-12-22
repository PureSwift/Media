import CFFmpegFormat
import MediaCore

// libavformat's own reads and writes, on a `ByteSource` and into memory.

/// Where a seek counts from: C's `SEEK_SET` and `SEEK_CUR`; any other is the
/// end.
let fromStart: Int32 = 0, fromHere: Int32 = 1

/// How much libavformat reads or writes at once.
private let bufferSize = 64 * 1024

/// A `ByteSource` as libavformat reads it: from a place that moves.
final class SourceStream {

    /// What libavformat reads through, which holds this stream unretained:
    /// it lives as long as this does.
    private(set) var io: UnsafeMutablePointer<AVIOContext>?

    /// What the source threw. libavformat has only an error code for it,
    /// or takes it for the end.
    private(set) var failure: (any Error)?

    private let source: any ByteSource

    private var position: Int64 = 0

    init(_ source: any ByteSource) throws {
        self.source = source
        let buffer = av_malloc(bufferSize)?.assumingMemoryBound(to: UInt8.self)
        io = avio_alloc_context(
            buffer, Int32(bufferSize), 0, Unmanaged.passUnretained(self).toOpaque(),
            { opaque, buffer, count in
                guard let opaque, let buffer else { return cffmpeg_format_error_io() }
                return Unmanaged<SourceStream>.fromOpaque(opaque).takeUnretainedValue().read(into: buffer, count: count)
            },
            nil,
            { opaque, offset, whence in
                guard let opaque else { return Int64(cffmpeg_format_error_io()) }
                return Unmanaged<SourceStream>.fromOpaque(opaque).takeUnretainedValue().seek(to: offset, whence: whence)
            }
        )
        guard io != nil else {
            av_free(buffer)
            throw MediaFilesError.ffmpeg(cffmpeg_format_error_no_memory())
        }
    }

    deinit {
        // libavformat may have made the buffer another.
        av_free(io?.pointee.buffer)
        avio_context_free(&io)
    }

    private func read(into buffer: UnsafeMutablePointer<UInt8>, count: Int32) -> Int32 {
        do {
            let read = try source.read(into: UnsafeMutableRawBufferPointer(start: buffer, count: Int(count)), at: position)
            guard read > 0 else { return cffmpeg_format_error_eof() }
            position += Int64(read)
            return Int32(clamping: read)
        } catch {
            failure = error
            return cffmpeg_format_error_io()
        }
    }

    private func seek(to offset: Int64, whence: Int32) -> Int64 {
        if cffmpeg_format_seek_wants_size(whence) != 0 { return source.count ?? Int64(cffmpeg_format_error_io()) }
        let base: Int64
        switch cffmpeg_format_seek_whence(whence) {
        case fromStart: base = 0
        case fromHere: base = position
        default:
            guard let count = source.count else { return Int64(cffmpeg_format_error_io()) }
            base = count
        }
        let (target, overflow) = base.addingReportingOverflow(offset)
        guard !overflow, target >= 0 else { return Int64(cffmpeg_format_error_io()) }
        position = target
        return target
    }
}

/// Memory libavformat writes a file into.
final class MemoryStream {

    private(set) var io: UnsafeMutablePointer<AVIOContext>?

    private(set) var bytes: [UInt8] = []

    private var position = 0

    init() throws {
        let buffer = av_malloc(bufferSize)?.assumingMemoryBound(to: UInt8.self)
        io = avio_alloc_context(
            buffer, Int32(bufferSize), 1, Unmanaged.passUnretained(self).toOpaque(),
            nil,
            { opaque, buffer, count in
                guard let opaque, let buffer else { return cffmpeg_format_error_io() }
                Unmanaged<MemoryStream>.fromOpaque(opaque).takeUnretainedValue()
                    .write(UnsafeBufferPointer(start: UnsafePointer(buffer), count: Int(count)))
                return count
            },
            { opaque, offset, whence in
                guard let opaque else { return Int64(cffmpeg_format_error_io()) }
                return Unmanaged<MemoryStream>.fromOpaque(opaque).takeUnretainedValue().seek(to: offset, whence: whence)
            }
        )
        guard io != nil else {
            av_free(buffer)
            throw MediaFilesError.ffmpeg(cffmpeg_format_error_no_memory())
        }
    }

    deinit {
        av_free(io?.pointee.buffer)
        avio_context_free(&io)
    }

    /// Lets go of the bytes, once they're taken.
    func clear() {
        bytes = []
        position = 0
    }

    private func write(_ written: UnsafeBufferPointer<UInt8>) {
        // After a seek past the end, zeros up to there.
        if position > bytes.count { bytes.append(contentsOf: repeatElement(0, count: position - bytes.count)) }
        let over = min(bytes.count - position, written.count)
        for index in 0..<over { bytes[position + index] = written[index] }
        bytes.append(contentsOf: written[over...])
        position += written.count
    }

    private func seek(to offset: Int64, whence: Int32) -> Int64 {
        if cffmpeg_format_seek_wants_size(whence) != 0 { return Int64(bytes.count) }
        let base = switch cffmpeg_format_seek_whence(whence) {
        case fromStart: 0
        case fromHere: position
        default: bytes.count
        }
        let (target, overflow) = Int64(base).addingReportingOverflow(offset)
        guard !overflow, target >= 0 else { return Int64(cffmpeg_format_error_io()) }
        position = Int(target)
        return target
    }
}
