import CoreGraphics
import CoreImage
import Foundation

/// Works out how a picture of a plan was turned and tilted, from its own walls, and undoes it.
///
/// Walls run two ways, at right angles. On a sheet that lay crooked they are all turned by the same amount. On one
/// photographed from the side, walls that are parallel on paper run together towards a point, and the two points, one for
/// each way, say exactly how the camera was held.
struct Straightener {
    /// Takes a place in the picture, measured from its middle with y pointing up, to where it would be seen from straight above.
    private var m: [[Double]]
    /// Degrees the sheet was turned, anticlockwise.
    private(set) var turn: Double
    /// How much smaller the far side of the sheet appears than the near side: 0.1 is a tenth.
    private(set) var lean: Double
    /// Degrees by which the walls were out of square.
    private(set) var skew: Double

    /// Not worth touching the picture for less.
    var isNeeded: Bool { abs(turn) > 0.15 || abs(skew) > 0.15 || lean > 0.006 }

    /// `lines` have y pointing up. `focal` is the focal length in pixels, when the camera noted it.
    /// Nil when the lines don't show two clear directions, as on a sheet of details or one with few walls.
    init?(_ lines: [Segment], width: Double, height: Double, focal: Double? = nil) {
        let long = max(width, height), f = focal ?? 0.75 * long, middle = Point(width / 2, height / 2)
        let used = lines.filter { $0.length > max(30, 0.018 * long) }.map { Segment($0.a - middle, $0.b - middle) }
        guard used.count >= 10 else { return nil }
        // The direction most ink runs in, taking a wall and one square to it as the same.
        func off(_ s: Segment, _ from: Double) -> Double { let t = (s.angle - from) / (.pi / 2); return (t - t.rounded()) * .pi / 2 }
        var bins = [Double](repeating: 0, count: 180)
        for s in used { bins[min(179, max(0, Int((off(s, 0) / (.pi / 2) + 0.5) * 180)))] += s.length }
        let smooth = bins.indices.map { i in (-2...2).reduce(0) { $0 + bins[(i + $1 + 180) % 180] } }
        guard let top = smooth.indices.max(by: { smooth[$0] < smooth[$1] }) else { return nil }
        let main = ((Double(top) + 0.5) / 180 - 0.5) * .pi / 2, total = used.reduce(0) { $0 + $1.length }

        /// The point where lines of one family meet, as x, y and a third number that is zero for a point infinitely far away.
        func meeting(_ way: Double) -> (point: [Double], ink: Double, count: Int)? {
            var family = used.filter { Angle.betweenLines($0.angle, way) < Angle.radians(13) }, v = [cos(way), sin(way), 0]
            for limit in [4.0, 1.5, 0.8] {
                guard family.count >= 4 else { return nil }
                var a = [[Double]](repeating: [0, 0, 0], count: 3)
                for s in family {
                    // The line as nx + my + c = 0, in units of the picture's size, so that all three numbers count alike.
                    let n = s.direction.perpendicular, l = [n.x, n.y, -n.dot(s.a) / long], w = s.length
                    for i in 0..<3 { for j in 0..<3 { a[i][j] += w * l[i] * l[j] } }
                }
                v = Self.smallest(a)
                if v[0] * cos(way) + v[1] * sin(way) < 0 { v = v.map { -$0 } }
                // Leave out what doesn't point there: a slanting wall, a stair, a dimension line drawn askew.
                family = used.filter { s in
                    guard Angle.betweenLines(s.angle, way) < Angle.radians(16) else { return false }
                    let at = s.midpoint, to = Point(v[0] - v[2] * at.x / long, v[1] - v[2] * at.y / long)
                    return Angle.betweenLines(s.angle, to.angle) < Angle.radians(limit)
                }
            }
            return family.count >= 4 ? ([v[0], v[1], v[2] / long], family.reduce(0) { $0 + $1.length }, family.count) : nil
        }
        guard let across = meeting(main), let up = meeting(main + .pi / 2), across.ink + up.ink > 0.35 * total, min(across.ink, up.ink) > 0.05 * total else { return nil }

        // Two directions at right angles on the paper, as the camera saw them.
        func unit(_ v: [Double]) -> [Double] { let n = (v[0] * v[0] + v[1] * v[1] + v[2] * v[2]).squareRoot(); return v.map { $0 / max(n, 1e-12) } }
        func dot(_ a: [Double], _ b: [Double]) -> Double { a[0] * b[0] + a[1] * b[1] + a[2] * b[2] }
        var p = across.point, q = up.point
        // Too little leaning to measure is no leaning: a few pixels of error shouldn't bend the sheet.
        if abs(p[2]) * long < 0.004 { p[2] = 0 }
        if abs(q[2]) * long < 0.004 { q[2] = 0 }
        // With both points in sight the picture itself says how long the lens was.
        var lens = f
        if focal == nil, abs(p[2] * q[2]) * long * long > 0.004 { let g = -(p[0] * q[0] + p[1] * q[1]) / (p[2] * q[2]); if g > 0.16 * long * long, g < 6 * long * long { lens = g.squareRoot() } }
        // The two directions go exactly to the page's own two, whatever the lens, so walls end up square to each other. Only how
        // tall the page is for its width rests on the lens, and a photo that was cropped can be a little out there.
        let r = unit([p[0] / lens, p[1] / lens, p[2]]), s = unit([q[0] / lens, q[1] / lens, q[2]])
        guard abs(dot(r, s)) < 0.25 else { return nil }
        // Paper to picture; the way back is the inverse.
        let there = [[lens * r[0], lens * s[0], 0], [lens * r[1], lens * s[1], 0], [r[2], s[2], 1]]
        guard let back = Self.inverse(there) else { return nil }
        // Keep things in the middle the size they were.
        let area = abs(back[0][0] * back[1][1] - back[0][1] * back[1][0]).squareRoot()
        guard area > 0 else { return nil }
        let depth = back[2], depths = [Point(-width / 2, -height / 2), Point(width / 2, -height / 2), Point(-width / 2, height / 2), Point(width / 2, height / 2)].map { depth[0] * $0.x + depth[1] * $0.y + depth[2] }
        guard let near = depths.max(), let far = depths.min(), far > 0.35 * near else { return nil }
        m = [back[0].map { $0 / area }, back[1].map { $0 / area }, depth]
        turn = Angle.degrees(atan2(r[1], r[0]))
        skew = Angle.degrees(Angle.wrap(atan2(s[1], s[0]) - atan2(r[1], r[0]))) - 90
        lean = 1 - far / near
    }

    func place(_ p: Point) -> Point {
        let d = m[2][0] * p.x + m[2][1] * p.y + m[2][2]
        return Point((m[0][0] * p.x + m[0][1] * p.y) / d, (m[1][0] * p.x + m[1][1] * p.y) / d)
    }

    /// The picture as it would look from straight above, on a page large enough for all of it.
    func apply(to image: CGImage) -> CGImage? {
        let w = Double(image.width), h = Double(image.height)
        let corners = [Point(-w / 2, h / 2), Point(w / 2, h / 2), Point(-w / 2, -h / 2), Point(w / 2, -h / 2)].map(place)
        let b = Box(corners)
        guard b.width < 2 * w + h, b.height < 2 * h + w, let f = CIFilter(name: "CIPerspectiveTransform") else { return nil }
        f.setValue(CIImage(cgImage: image), forKey: kCIInputImageKey)
        for (key, c) in zip(["inputTopLeft", "inputTopRight", "inputBottomLeft", "inputBottomRight"], corners) { f.setValue(CIVector(x: c.x - b.minX, y: c.y - b.minY), forKey: key) }
        let page = CGRect(x: 0, y: 0, width: b.width.rounded(), height: b.height.rounded())
        // What lies outside the picture is taken to be paper like that at its edge, so that no false edge appears.
        guard let out = f.outputImage?.composited(over: CIImage(color: Self.edge(image)).cropped(to: page)) else { return nil }
        return CIContext(options: [.workingColorSpace: NSNull(), .cacheIntermediates: false]).createCGImage(out, from: page, format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
    }

    /// The middle tone round the edge of a picture.
    private static func edge(_ image: CGImage) -> CIColor {
        let n = 64
        var grey = [UInt8](repeating: 255, count: n * n)
        grey.withUnsafeMutableBytes { p in
            CGContext(data: p.baseAddress, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)?.draw(image, in: CGRect(x: 0, y: 0, width: n, height: n))
        }
        var rim: [UInt8] = []
        for i in 0..<n {
            let last = n - 1
            rim += [grey[i], grey[last * n + i], grey[i * n], grey[i * n + last]]
        }
        rim.sort()
        let v = CGFloat(rim[rim.count / 2]) / 255
        return CIColor(red: v, green: v, blue: v)
    }

    // MARK: - Three by three

    /// The direction in which a symmetric matrix is smallest (Jacobi's method).
    private static func smallest(_ input: [[Double]]) -> [Double] {
        var a = input, v: [[Double]] = [[1, 0, 0], [0, 1, 0], [0, 0, 1]]
        for _ in 0..<24 {
            guard let (i, j) = [(0, 1), (0, 2), (1, 2)].max(by: { abs(a[$0.0][$0.1]) < abs(a[$1.0][$1.1]) }), abs(a[i][j]) > 1e-14 * (abs(a[0][0]) + abs(a[1][1]) + abs(a[2][2])) else { break }
            let t = 0.5 * atan2(2 * a[i][j], a[i][i] - a[j][j]), c = cos(t), s = sin(t)
            for k in 0..<3 { let x = a[k][i], y = a[k][j]; a[k][i] = c * x + s * y; a[k][j] = c * y - s * x }
            for k in 0..<3 { let x = a[i][k], y = a[j][k]; a[i][k] = c * x + s * y; a[j][k] = c * y - s * x }
            for k in 0..<3 { let x = v[k][i], y = v[k][j]; v[k][i] = c * x + s * y; v[k][j] = c * y - s * x }
        }
        let k = (0..<3).min { a[$0][$0] < a[$1][$1] }!
        return [v[0][k], v[1][k], v[2][k]]
    }

    private static func inverse(_ a: [[Double]]) -> [[Double]]? {
        func minor(_ r: Int, _ c: Int) -> Double {
            let rows = [0, 1, 2].filter { $0 != r }, cols = [0, 1, 2].filter { $0 != c }
            return a[rows[0]][cols[0]] * a[rows[1]][cols[1]] - a[rows[0]][cols[1]] * a[rows[1]][cols[0]]
        }
        let det = a[0][0] * minor(0, 0) - a[0][1] * minor(0, 1) + a[0][2] * minor(0, 2)
        guard abs(det) > 1e-12 else { return nil }
        return (0..<3).map { r in (0..<3).map { c in ((r + c) % 2 == 0 ? 1 : -1) * minor(c, r) / det } }
    }
}
