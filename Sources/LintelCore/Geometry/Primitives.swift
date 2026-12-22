import Foundation

/// A straight line between two points.
public struct Segment: Hashable, Codable, Sendable {
    public var a: Point
    public var b: Point

    @inlinable public init(_ a: Point, _ b: Point) {
        self.a = a
        self.b = b
    }

    @inlinable public var length: Double { a.distance(to: b) }
    @inlinable public var direction: Point { (b - a).unit }
    @inlinable public var angle: Double { (b - a).angle }
    @inlinable public var midpoint: Point { .midpoint(a, b) }

    /// Distance from `p` to the nearest point of the segment.
    @inlinable public func distance(to p: Point) -> Double {
        let d = b - a
        let l2 = d.dot(d)
        guard l2 > 0 else { return a.distance(to: p) }
        let t = max(0, min(1, (p - a).dot(d) / l2))
        return p.distance(to: a + d * t)
    }

    /// Distance from `p` to the endless line through the segment.
    @inlinable public func lineDistance(to p: Point) -> Double {
        abs((p - a).cross(direction))
    }

    public func reversed() -> Segment { Segment(b, a) }
}

/// Part of a circle. `sweep` is signed: positive runs anticlockwise from `start`.
public struct Arc: Hashable, Codable, Sendable {
    public var center: Point
    public var radius: Double
    public var start: Double
    public var sweep: Double

    public init(center: Point, radius: Double, start: Double, sweep: Double) {
        self.center = center
        self.radius = radius
        self.start = start
        self.sweep = sweep
    }

    @inlinable public var end: Double { start + sweep }
    @inlinable public var startPoint: Point { point(at: 0) }
    @inlinable public var endPoint: Point { point(at: 1) }
    @inlinable public var length: Double { abs(sweep) * radius }

    @inlinable public func point(at t: Double) -> Point {
        center + Point.polar(radius, start + sweep * t)
    }

    /// The circle through three points, or nil when they are in line.
    public static func circle(_ p: Point, _ q: Point, _ r: Point) -> (center: Point, radius: Double)? {
        let b = q - p
        let c = r - p
        let d = 2 * b.cross(c)
        let scale = max(b.length, c.length)
        guard scale > 0, abs(d) > 1e-9 * scale * scale else { return nil }
        let bb = b.dot(b)
        let cc = c.dot(c)
        let u = Point((c.y * bb - b.y * cc) / d, (b.x * cc - c.x * bb) / d)
        return (p + u, u.length)
    }

    /// The least-squares circle through many points (Kåsa's method, centred for accuracy).
    public static func fitCircle(_ pts: [Point]) -> (center: Point, radius: Double, worst: Double)? {
        guard pts.count >= 3 else { return nil }
        let n = Double(pts.count)
        var mean = Point.zero
        for p in pts { mean = mean + p }
        mean = mean * (1 / n)
        var suu = 0.0, svv = 0.0, suv = 0.0, suuu = 0.0, svvv = 0.0, suvv = 0.0, svuu = 0.0
        for p in pts {
            let u = p.x - mean.x, v = p.y - mean.y
            suu += u * u; svv += v * v; suv += u * v
            suuu += u * u * u; svvv += v * v * v
            suvv += u * v * v; svuu += v * u * u
        }
        let det = suu * svv - suv * suv
        guard abs(det) > 1e-12 * max(suu, svv) * max(suu, svv) else { return nil }
        let r1 = (suuu + suvv) / 2, r2 = (svvv + svuu) / 2
        let uc = (r1 * svv - r2 * suv) / det
        let vc = (r2 * suu - r1 * suv) / det
        let center = Point(mean.x + uc, mean.y + vc)
        let radius = (uc * uc + vc * vc + (suu + svv) / n).squareRoot()
        var worst = 0.0
        for p in pts { worst = max(worst, abs(p.distance(to: center) - radius)) }
        return (center, radius, worst)
    }

    /// The arc from `from` to `to` that passes through `via`, on a known circle.
    public static func through(_ from: Point, _ via: Point, _ to: Point, center: Point, radius: Double) -> Arc {
        let a0 = (from - center).angle
        let toVia = Angle.wrap((via - center).angle - a0)
        var sweep = Angle.wrap((to - center).angle - a0)
        if toVia > 0, sweep < 0 { sweep += 2 * .pi }
        if toVia < 0, sweep > 0 { sweep -= 2 * .pi }
        return Arc(center: center, radius: radius, start: a0, sweep: sweep)
    }
}

/// An upright rectangle.
public struct Box: Hashable, Codable, Sendable {
    public var minX: Double
    public var minY: Double
    public var maxX: Double
    public var maxY: Double

    public init(minX: Double, minY: Double, maxX: Double, maxY: Double) {
        self.minX = minX
        self.minY = minY
        self.maxX = maxX
        self.maxY = maxY
    }

    /// An inside-out box that any point will grow.
    public static let empty = Box(minX: .infinity, minY: .infinity, maxX: -.infinity, maxY: -.infinity)

    public init(_ points: some Sequence<Point>) {
        self = .empty
        for p in points { add(p) }
    }

    public var isEmpty: Bool { minX > maxX || minY > maxY }
    public var width: Double { isEmpty ? 0 : maxX - minX }
    public var height: Double { isEmpty ? 0 : maxY - minY }
    public var center: Point { Point((minX + maxX) / 2, (minY + maxY) / 2) }
    public var diagonal: Double { Point(width, height).length }

    @inlinable public mutating func add(_ p: Point) {
        minX = min(minX, p.x); minY = min(minY, p.y)
        maxX = max(maxX, p.x); maxY = max(maxY, p.y)
    }

    public mutating func add(_ b: Box) {
        guard !b.isEmpty else { return }
        add(Point(b.minX, b.minY))
        add(Point(b.maxX, b.maxY))
    }

    public func insetBy(_ d: Double) -> Box {
        Box(minX: minX + d, minY: minY + d, maxX: maxX - d, maxY: maxY - d)
    }

    public func contains(_ p: Point) -> Bool {
        p.x >= minX && p.x <= maxX && p.y >= minY && p.y <= maxY
    }

    public func intersects(_ b: Box) -> Bool {
        !(b.minX > maxX || b.maxX < minX || b.minY > maxY || b.maxY < minY)
    }

    /// Shared area divided by joint area.
    public func overlap(_ b: Box) -> Double {
        let w = min(maxX, b.maxX) - max(minX, b.minX)
        let h = min(maxY, b.maxY) - max(minY, b.minY)
        guard w > 0, h > 0 else { return 0 }
        let shared = w * h
        return shared / (width * height + b.width * b.height - shared)
    }
}

/// A plain 2D affine transform: x' = a·x + c·y + tx, y' = b·x + d·y + ty.
public struct Transform: Hashable, Sendable {
    public var a, b, c, d, tx, ty: Double

    public init(a: Double, b: Double, c: Double, d: Double, tx: Double, ty: Double) {
        self.a = a; self.b = b; self.c = c; self.d = d; self.tx = tx; self.ty = ty
    }

    public static let identity = Transform(a: 1, b: 0, c: 0, d: 1, tx: 0, ty: 0)

    public static func translation(_ p: Point) -> Transform { Transform(a: 1, b: 0, c: 0, d: 1, tx: p.x, ty: p.y) }
    public static func scale(_ x: Double, _ y: Double) -> Transform { Transform(a: x, b: 0, c: 0, d: y, tx: 0, ty: 0) }
    public static func rotation(_ r: Double) -> Transform {
        Transform(a: cos(r), b: sin(r), c: -sin(r), d: cos(r), tx: 0, ty: 0)
    }

    @inlinable public func apply(_ p: Point) -> Point {
        Point(a * p.x + c * p.y + tx, b * p.x + d * p.y + ty)
    }

    /// Does `self` first, then `next`.
    public func then(_ n: Transform) -> Transform {
        Transform(
            a: a * n.a + b * n.c, b: a * n.b + b * n.d,
            c: c * n.a + d * n.c, d: c * n.b + d * n.d,
            tx: tx * n.a + ty * n.c + n.tx, ty: tx * n.b + ty * n.d + n.ty
        )
    }

    public var determinant: Double { a * d - b * c }
    public var meanScale: Double { abs(determinant).squareRoot() }

    /// True when circles stay circles.
    public var keepsCircles: Bool {
        let sx = Point(a, b).length, sy = Point(c, d).length
        guard sx > 0, sy > 0 else { return false }
        return abs(sx - sy) < 1e-3 * max(sx, sy) && abs(a * c + b * d) < 1e-3 * sx * sy
    }
}
