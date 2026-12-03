import CacaoRender
import Foundation
import MediaCore
import PixelBuffers

extension ExternalSurface.PlanarFrame {

    /// A decoder's picture in the GPU's own buffers, as a surface shows it
    /// without copying: its planes, format, modifier, matrix and range.
    /// The frame holds the picture, and with it the decoder's surface,
    /// until the surface releases the frame.
    ///
    /// Nil for a picture in memory, or in a format a surface doesn't take.
    package init?(_ picture: PixelBuffer) {
        guard case .dmaBuffer(let buffer) = picture.backing,
              picture.format == .nv12 || picture.format == .p010,
              let format = picture.format.drmFormat else { return nil }
        let matrix: ExternalSurface.YUVMatrix = switch picture.color.matrix {
        case .bt709: .bt709
        case .bt2020NonConstant: .bt2020
        case .smpte170M, .bt470BG: .bt601
        // As the pixel converter takes a picture that doesn't say.
        default: picture.height >= 720 ? .bt709 : .bt601
        }
        let held = HeldPicture(picture)
        self.init(
            planes: buffer.planes.map {
                Plane(fileDescriptor: $0.fileDescriptor, offset: Int32(clamping: $0.offset), stride: Int32(clamping: $0.bytesPerRow))
            },
            width: Int32(clamping: picture.width),
            height: Int32(clamping: picture.height),
            // DRM's codes are the four characters, first in the low byte.
            fourCC: format.rawValue.byteSwapped,
            modifier: buffer.modifier,
            matrix: matrix,
            isFullRange: picture.color.range == .full,
            rowOrder: .topFirst,
            isOpaque: true,
            identifier: buffer.identifier,
            release: { held.drop() }
        )
    }
}

/// A picture kept until it's dropped, from any thread.
private final class HeldPicture: @unchecked Sendable {

    private let lock = NSLock()

    private var picture: PixelBuffer?

    init(_ picture: PixelBuffer) {
        self.picture = picture
    }

    func drop() {
        lock.lock()
        let picture = picture
        self.picture = nil
        lock.unlock()
        // Freed here, outside the lock.
        _ = picture
    }
}
