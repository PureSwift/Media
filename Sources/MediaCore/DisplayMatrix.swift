/// How a track's pictures are placed to be shown: turned, mirrored, scaled
/// or moved, as MP4 and QuickTime files say it.
///
/// Nine fixed-point numbers, a row after another:
///
/// ```
/// a b u
/// c d v
/// x y w
/// ```
///
/// A point `(p, q)` goes to `(a * p + c * q + x, b * p + d * q + y)`, over
/// `u * p + v * q + w`, which is 1 but for a perspective. `y` grows
/// downward.
public struct DisplayMatrix: Hashable, Sendable {

    /// The nine, in that order: `u`, `v` and `w` with 30 bits after the
    /// point, the others with 16.
    public let values: [Int32]

    /// Nil unless there are nine values.
    public init?(values: [Int32]) {
        guard values.count == 9 else { return nil }
        self.values = values
    }

    /// Without a perspective, each number to the nearest that fits.
    public init(a: Double, b: Double, c: Double, d: Double, x: Double = 0, y: Double = 0) {
        func fixed(_ value: Double) -> Int32 {
            value.isNaN ? 0 : Int32(clamping: Int64((min(max(value, -32768), 32768) * 65536).rounded()))
        }
        values = [fixed(a), fixed(b), 0, fixed(c), fixed(d), 0, fixed(x), fixed(y), 1 << 30]
    }

    /// Pictures as they are.
    public static let identity = DisplayMatrix(a: 1, b: 0, c: 0, d: 1)

    public var a: Double { Double(values[0]) / 65536 }
    public var b: Double { Double(values[1]) / 65536 }
    public var c: Double { Double(values[3]) / 65536 }
    public var d: Double { Double(values[4]) / 65536 }
    public var x: Double { Double(values[6]) / 65536 }
    public var y: Double { Double(values[7]) / 65536 }

    /// The size of the upright box around a picture of `width` by `height`
    /// so placed, to the nearest pixel, whatever its perspective.
    public func size(width: Int, height: Int) -> (width: Int, height: Int) {
        let (width, height) = (Double(width), Double(height))
        return (
            Int((abs(a) * width + abs(c) * height).rounded()),
            Int((abs(b) * width + abs(d) * height).rounded())
        )
    }
}
