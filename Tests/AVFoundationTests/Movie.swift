import Foundation
import MediaCore
import MediaFiles
import PixelBuffers
import VideoCodec

/// A second of video in a Matroska file of its own: 30 pictures a second,
/// 64 by 32 unless told, each a flat gray whose luma is eight times its
/// number, or only the block at its middle, where told, which leaves the
/// pictures between keyframes coded from the one before. MPEG-4 unless told;
/// it throws for a codec with no encoder here.
///
/// Given colors, every picture is the same instead: an upright stripe of
/// each, side by side, in the matrix and range the movie says it's in.
final class Movie {

    /// A color as video has it: luma, and the two differences from it.
    struct YUV: Hashable, Sendable {
        var y: UInt8
        var u: UInt8
        var v: UInt8
    }

    /// Colors far from gray, which each matrix makes another RGB of, with a
    /// gray and the two ends of video's range.
    static let stripes = [
        YUV(y: 81, u: 90, v: 240), YUV(y: 145, u: 54, v: 34), YUV(y: 41, u: 240, v: 110),
        YUV(y: 126, u: 128, v: 128), YUV(y: 16, u: 128, v: 128), YUV(y: 235, u: 128, v: 128),
    ]

    /// A picture of stripes, as the movie's are before they're encoded.
    static func picture(of stripes: [YUV], width: Int, height: Int, color: ColorInfo) -> PixelBuffer {
        let picture = PixelBuffer(width: width, height: height, format: .i420, color: color)
        for (index, plane) in picture.planes.enumerated() {
            picture.withMutablePlane(index) { bytes in
                for row in 0..<plane.height {
                    for column in 0..<plane.width {
                        let stripe = stripes[min(column * stripes.count / plane.width, stripes.count - 1)]
                        bytes[row * plane.bytesPerRow + column] = [stripe.y, stripe.u, stripe.v][index]
                    }
                }
            }
        }
        return picture
    }

    /// Where a stripe's middle is, across a picture so wide.
    static func middle(ofStripe index: Int, of count: Int, width: Int) -> Int {
        (index * 2 + 1) * width / (count * 2)
    }

    let url: URL

    private let directory: URL

    init(
        codec: CodecType = .mpeg4Video, width: Int = 64, height: Int = 32,
        color: ColorInfo = .bt709, stripes: [YUV]? = nil, onlyTheMiddleChanges: Bool = false
    ) throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("AVFoundationTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        url = directory.appendingPathComponent("movie.mkv")

        let encoder = try VideoEncoder(settings: VideoEncoder.Settings(
            codec: codec, width: width, height: height, timescale: 30, color: color, keyframeInterval: 5
        ))
        var samples: [SampleBuffer] = []
        for index in 0..<30 {
            let picture: PixelBuffer
            if let stripes {
                picture = Movie.picture(of: stripes, width: width, height: height, color: color)
            } else {
                picture = PixelBuffer(width: width, height: height, format: .i420)
                picture.withMutablePlane(0) { luma in
                    guard onlyTheMiddleChanges else {
                        _ = luma.initializeMemory(as: UInt8.self, repeating: UInt8(index * 8))
                        return
                    }
                    // The block right and below of the middle, which holds
                    // the middle pixel: the rest stays, so pictures between
                    // keyframes are coded from the one before.
                    _ = luma.initializeMemory(as: UInt8.self, repeating: 128)
                    let stride = picture.planes[0].bytesPerRow
                    for row in (height / 2)..<min(height / 2 + 16, height) {
                        for column in (width / 2)..<min(width / 2 + 16, width) {
                            luma[row * stride + column] = UInt8(index * 8)
                        }
                    }
                }
            }
            samples += try encoder.encode(picture, presentationTime: MediaTime(value: Int64(index), timescale: 30), keyframe: index % 5 == 0)
        }
        samples += try encoder.finish()

        let writer = try MediaWriter(url: url.path)
        let track = try writer.addTrack(.video(encoder.format), timescale: 30)
        for sample in samples { try writer.write(sample, to: track) }
        try writer.finish()
    }

    deinit {
        try? FileManager.default.removeItem(at: directory)
    }

    /// The gray a picture is shown as: its luma, from video range.
    static func gray(ofFrame index: Int) -> Int {
        min(max((index * 8 - 16) * 255 / 219, 0), 255)
    }
}

/// A value several threads share.
final class Shared<Value>: @unchecked Sendable {

    private let lock = NSLock()

    private var stored: Value

    init(_ value: Value) {
        stored = value
    }

    var value: Value {
        lock.lock()
        defer { lock.unlock() }
        return stored
    }

    func update(_ body: (inout Value) -> Void) {
        lock.lock()
        defer { lock.unlock() }
        body(&stored)
    }
}

/// Waits until `condition` holds, and returns whether it did in time.
func eventually(
    isolation: isolated (any Actor)? = #isolation,
    within seconds: Double = 10,
    _ condition: () -> Bool
) async -> Bool {
    let end = Date(timeIntervalSinceNow: seconds)
    while !condition() {
        guard Date() < end else { return false }
        try? await Task.sleep(nanoseconds: 2_000_000)
    }
    return true
}
