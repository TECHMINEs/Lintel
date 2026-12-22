import Foundation

/// A point or vector in drawing units. The y axis points up, as in CAD and PDF.
public struct Point: Hashable, Codable, Sendable {
    public var x: Double
    public var y: Double

    @inlinable public init(_ x: Double, _ y: Double) {
        self.x = x
        self.y = y
    }

    public static let zero = Point(0, 0)

    @inlinable public static func + (a: Point, b: Point) -> Point { Point(a.x + b.x, a.y + b.y) }
    @inlinable public static func - (a: Point, b: Point) -> Point { Point(a.x - b.x, a.y - b.y) }
    @inlinable public static func * (a: Point, k: Double) -> Point { Point(a.x * k, a.y * k) }

    @inlinable public var length: Double { (x * x + y * y).squareRoot() }
    @inlinable public var angle: Double { atan2(y, x) }
    @inlinable public var perpendicular: Point { Point(-y, x) }

    /// The same direction with length 1, or zero for a zero vector.
    @inlinable public var unit: Point {
        let l = length
        return l > 0 ? Point(x / l, y / l) : .zero
    }

    @inlinable public func distance(to p: Point) -> Double { (self - p).length }
    @inlinable public func dot(_ p: Point) -> Double { x * p.x + y * p.y }
    @inlinable public func cross(_ p: Point) -> Double { x * p.y - y * p.x }

    @inlinable public static func polar(_ radius: Double, _ angle: Double) -> Point {
        Point(radius * cos(angle), radius * sin(angle))
    }

    @inlinable public static func midpoint(_ a: Point, _ b: Point) -> Point {
        Point((a.x + b.x) / 2, (a.y + b.y) / 2)
    }
}

/// Angle helpers. Angles are radians, anticlockwise from the x axis.
public enum Angle {
    /// Wraps an angle into (-π, π].
    @inlinable public static func wrap(_ a: Double) -> Double {
        var r = a.truncatingRemainder(dividingBy: 2 * .pi)
        if r <= -.pi { r += 2 * .pi }
        if r > .pi { r -= 2 * .pi }
        return r
    }

    /// The smallest angle between two undirected lines, from 0 to π/2.
    @inlinable public static func betweenLines(_ a: Double, _ b: Double) -> Double {
        let d = abs(wrap(a - b))
        return min(d, .pi - d)
    }

    @inlinable public static func degrees(_ a: Double) -> Double { a * 180 / .pi }
    @inlinable public static func radians(_ a: Double) -> Double { a * .pi / 180 }
}
