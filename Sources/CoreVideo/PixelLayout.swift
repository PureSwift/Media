import MediaCore
import PixelBuffers

/// Memory a buffer's pixels are in, all of its own.
final class PixelMemory: @unchecked Sendable {

    let base: UnsafeMutableRawPointer

    init?(byteCount: Int) {
        guard let base = aligned_alloc(4096, (max(byteCount, 1) + 4095) & ~4095) else { return nil }
        memset(base, 0, byteCount)
        self.base = base
    }

    deinit {
        free(base)
    }
}

/// Where a buffer's planes are in its memory, with the pixels kept past its
/// edges.
struct PixelLayout: Sendable {

    var width: Int
    var height: Int
    var record: PixelFormatRecord
    var extended: CVPixelBufferPadding
    /// Where each plane's first pixel is, and its rows' lengths.
    var planes: [(offset: Int, bytesPerRow: Int)]
    var byteCount: Int

    /// Nil for a size that memory can't hold, or attributes that can't be.
    init?(width: Int, height: Int, record: PixelFormatRecord, attributes: CFDictionary?) {
        func asked(_ key: CFString) -> Int { attributes.flatMap { integer($0, key) } ?? 0 }
        let extended = CVPixelBufferPadding(
            left: asked(kCVPixelBufferExtendedPixelsLeftKey), right: asked(kCVPixelBufferExtendedPixelsRightKey),
            top: asked(kCVPixelBufferExtendedPixelsTopKey), bottom: asked(kCVPixelBufferExtendedPixelsBottomKey))
        let rowAlignment = max(asked(kCVPixelBufferBytesPerRowAlignmentKey), 1), planeAlignment = max(asked(kCVPixelBufferPlaneAlignmentKey), 1)
        let limit = 1 << 24
        guard width <= limit, height <= limit, [extended.left, extended.right, extended.top, extended.bottom].allSatisfy({ (0...limit).contains($0) }),
            rowAlignment <= limit, planeAlignment <= limit
        else { return nil }
        func up(_ value: Int, _ multiple: Int) -> Int { (value + multiple - 1) / multiple * multiple }
        let across = up(extended.left + width + extended.right, 16)
        var planes: [(offset: Int, bytesPerRow: Int)] = []
        var end = 0
        for plane in record.planes {
            let blocks = up((across + plane.across - 1) / plane.across, plane.blockAlignment)
            // A row is whole blocks, as well as aligned.
            let block = max(plane.bits / 8, 1)
            let bytesPerRow = up((blocks * plane.bits + 7) / 8, leastCommonMultiple(leastCommonMultiple(64, rowAlignment), block))
            let lines = plane.down
            let top = up(extended.top, lines) / lines
            let rows = top + (height + extended.bottom + lines - 1) / lines
            let start = up(end, leastCommonMultiple(64, planeAlignment))
            let left = (extended.left + plane.across - 1) / plane.across * plane.bits / 8
            let (size, overflow) = rows.multipliedReportingOverflow(by: bytesPerRow)
            guard !overflow, size < 1 << 40 else { return nil }
            planes.append((start + top * bytesPerRow + left, bytesPerRow))
            end = start + size
        }
        self.width = width
        self.height = height
        self.record = record
        self.extended = extended
        self.planes = planes
        byteCount = end
    }

    /// A buffer of pixels in `memory`, which `release` is given back once
    /// the buffer goes.
    func buffer(
        in memory: PixelMemory, attributes: CFDictionary?, pool: CVPixelBufferPool? = nil, release: @escaping @Sendable (PixelMemory) -> Void
    ) -> CVPixelBuffer {
        let pixels = PixelBuffer(
            width: width, height: height, format: record.format, color: ColorInfo(pixelFormatType: record.type),
            planesNoCopy: planes.map { (memory.base + $0.offset, $0.bytesPerRow) }, release: { release(memory) })
        return CVBuffer(
            pixelBuffer: pixels, pixelFormatType: record.type, pool: pool, extendedPixels: extended, creationAttributes: attributes,
            surface: IOSurface.isAsked(by: attributes) ? IOSurface(pixels, layout: self, memory: memory) : nil)
    }
}

func leastCommonMultiple(_ a: Int, _ b: Int) -> Int {
    var (x, y) = (a, b)
    while y != 0 { (x, y) = (y, x % y) }
    return a / x * b
}
