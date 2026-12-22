import CoreGraphics
import Foundation
import Testing
@testable import LintelCore

/// One small drawing for each way of drawing a door that has been misread before, read as lines and as a picture.
///
/// Measurements are millimetres. A wall runs from left to right with an opening from 0 to `w`, its upper face at y = 0, and y points down.
@Suite struct ShapeTests {
    struct Shape: CustomTestStringConvertible, Sendable {
        var name: String, marks: String
        /// Kind, width, and which way each door turns, in reading order. Empty for a drawing without doors.
        var doors: [(Door.Kind, Double, Closing?)] = []
        var twoWay = false
        /// Pixels a metre it is also read at as a picture.
        var pictures: [Double] = [160, 240]
        var testDescription: String { name }
    }

    static func rect(_ x: Double, _ y: Double, _ w: Double, _ h: Double) -> String { "M\(x) \(y)h\(w)v\(h)h\(-w)z" }
    static func line(_ a: Point, _ b: Point) -> String { "M\(a.x) \(a.y)L\(b.x) \(b.y)" }
    /// About `c` from one angle to another, in degrees, anticlockwise as seen on the page.
    static func arc(_ c: Point, _ r: Double, _ from: Double, _ to: Double, dash: Double? = nil) -> String {
        func at(_ d: Double) -> Point { Point(c.x + r * cos(Angle.radians(d)), c.y - r * sin(Angle.radians(d))) }
        guard let dash else { return "M\(at(from).x) \(at(from).y)A\(r) \(r) 0 \(abs(to - from) > 180 ? 1 : 0) 0 \(at(to).x) \(at(to).y)" }
        let step = Angle.degrees(dash / r)
        return stride(from: from, to: to, by: 2 * step).map { arc(c, r, $0, min(to, $0 + step)) }.joined()
    }
    static func walls(_ w: Double, thick t: Double = 200) -> String { rect(-1700, 0, 1700, t) + rect(w, 0, 5700 - w, t) }
    static func at(_ r: Double, _ degrees: Double, _ c: Point = .zero) -> Point { Point(c.x + r * cos(Angle.radians(degrees)), c.y - r * sin(Angle.radians(degrees))) }
    /// A thin leaf lying from `x` to `x + w` with its upper edge at `y`.
    static func leaf(_ x: Double, _ y: Double, _ w: Double) -> String { rect(x, y, w, 40) }
    static func arrow(_ x: Double, _ y: Double) -> String { line(Point(x, y), Point(x + 300, y)) + line(Point(x, y), Point(x + 60, y + 45)) + line(Point(x, y), Point(x + 60, y - 45)) }

    static let shapes: [Shape] = [
        Shape(name: "a main door 1200 wide", marks: walls(1200) + line(.zero, Point(0, -1200)) + arc(.zero, 1200, 0, 90), doors: [(.single, 1200, .clockwise)]),
        Shape(name: "half open at 45 degrees", marks: walls(900) + line(.zero, at(900, 45)) + arc(.zero, 900, 0, 45), doors: [(.single, 900, .clockwise)]),
        Shape(name: "half open at 30 degrees", marks: walls(900) + line(.zero, at(900, 30)) + arc(.zero, 900, 0, 30), doors: [(.single, 900, .clockwise)]),
        Shape(name: "half open at 60 degrees, hung on the right", marks: walls(800) + line(Point(800, 0), at(800, 120, Point(800, 0))) + arc(Point(800, 0), 800, 120, 180), doors: [(.single, 800, .anticlockwise)]),
        Shape(name: "a frame in a thin wall", marks: walls(900, thick: 115) + rect(0, 0, 50, 115) + rect(850, 0, 50, 115) + line(Point(50, 0), Point(50, -800)) + arc(Point(50, 0), 800, 0, 90), doors: [(.single, 900, .clockwise)]),
        Shape(name: "a dashed swing", marks: walls(900) + line(.zero, Point(0, -900)) + arc(.zero, 900, 0, 90, dash: 60), doors: [(.single, 900, .clockwise)]),
        Shape(name: "swings both ways, drawn 60 degrees each way", marks: walls(900) + line(Point(0, 100), at(900, 60, Point(0, 100))) + line(Point(0, 100), at(900, -60, Point(0, 100))) + arc(Point(0, 100), 900, -60, 60), doors: [(.single, 900, nil)], twoWay: true, pictures: []),
        Shape(name: "a pair with one narrow leaf", marks: walls(1350) + line(.zero, Point(0, -900)) + arc(.zero, 900, 0, 90) + line(Point(1350, 0), Point(1350, -450)) + arc(Point(1350, 0), 450, 90, 180), doors: [(.unequal, 1350, nil)]),
        Shape(name: "sliding leaves flush with the wall", marks: walls(1800, thick: 90) + leaf(0, 1, 940) + leaf(860, 49, 940), doors: [(.sliding, 1800, nil)]),
        Shape(name: "sliding leaves with an arrow on each", marks: walls(1800) + leaf(0, 55, 940) + leaf(860, 105, 940) + arrow(300, -40) + arrow(1200, 240), doors: [(.sliding, 1800, nil)]),
        Shape(name: "a window beside a sliding door", marks: rect(-1700, 0, 1700, 200) + rect(1600, 0, 200, 200) + rect(3000, 0, 2700, 200) + leaf(0, 55, 840) + leaf(760, 105, 840) + line(Point(1800, 0), Point(3000, 0)) + line(Point(1800, 80), Point(3000, 80)) + line(Point(1800, 120), Point(3000, 120)) + line(Point(1800, 200), Point(3000, 200)), doors: [(.sliding, 1600, nil)]),
        Shape(name: "a window with a bar in the middle", marks: walls(1600, thick: 120) + [30.0, 60, 90].map { line(Point(0, $0), Point(1600, $0)) }.joined() + line(Point(0, 0), Point(1600, 0)) + line(Point(0, 120), Point(1600, 120)) + line(Point(800, 30), Point(800, 90)), pictures: [120, 160, 240]),
        Shape(name: "a wardrobe with sliding fronts", marks: rect(-1500, 0, 5000, 200) + rect(0, 200, 1800, 600) + leaf(0, 760, 940) + leaf(860, 800, 940)),
        // The far doors stand in walls that meet in a corner. Their leaves nearly touch, and they are no pair.
        Shape(name: "two half-open doors in a corner", marks: rect(-1500, 0, 1700, 200) + rect(1100, 0, 900, 200) + rect(1600, 200, 200, 300) + rect(1600, 1400, 200, 1500) + line(Point(200, 200), at(900, -30, Point(200, 200))) + arc(Point(200, 200), 900, -30, 0)
            + line(Point(1600, 1400), at(900, 120, Point(1600, 1400))) + arc(Point(1600, 1400), 900, 90, 120), doors: [(.single, 900, .anticlockwise), (.single, 900, .clockwise)], pictures: []),
        // The door on the left is plainly drawn. The curve near its tip is part of something else.
        Shape(name: "a loose curve near a door", marks: walls(800) + line(.zero, Point(0, -800)) + arc(.zero, 800, 0, 90) + arc(Point(30, -1780), 880, 270, 360), doors: [(.single, 800, .clockwise)]),
    ]

    /// Each stands in the middle of a room, because a symbol with no building round it is taken for part of a key.
    static func svg(_ s: Shape) -> Data {
        let room = rect(-1900, -2900, 7800, 5800) + rect(-1700, -2700, 7400, 5400)
        return Data(#"<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 8000 6000"><path transform="translate(2000 3000)" fill="none" stroke="black" d="\#(room + s.marks)"/></svg>"#.utf8)
    }

    /// As a printer would, with a pen so many millimetres wide on a sheet at 1:50.
    static func picture(_ s: Shape, _ pixelsPerMetre: Double, _ pen: Double) throws -> CGImage {
        let d = try SVGReader.read(svg(s)), k = pixelsPerMetre / 1000, c = ScanLab.grey(Int(8000 * k), Int(6000 * k))
        c.scaleBy(x: k, y: k); c.translateBy(x: -d.bounds.minX, y: -d.bounds.minY)
        PlanRenderer(drawing: d).draw(in: c, hairline: max(1.2 / k, pen * 50))
        return try #require(c.makeImage())
    }

    private func check(_ s: Shape, _ p: Plan, within: Double, _ how: String) {
        let found = p.openings.filter { !$0.isUnsure }
        #expect(found.map(\.door.kind) == s.doors.map(\.0), "\(s.name), \(how): \(p.openings.map { "\($0.door.kind) \(Int($0.drawnWidth)) \($0.read.confidence)" })")
        for (o, want) in zip(found, s.doors) {
            #expect(abs(o.drawnWidth - want.1) < within, "\(s.name), \(how): \(o.drawnWidth) for \(want.1)")
            if want.2 != nil { #expect(o.hand == want.2, "\(s.name), \(how)") }
            #expect(o.read.doubleAction == s.twoWay, "\(s.name), \(how)")
        }
    }

    @Test(arguments: shapes) func asLines(_ s: Shape) throws {
        check(s, Plan.read(try SVGReader.read(Self.svg(s)), scale: Scale(millimetresPerUnit: 1, source: .manual)), within: 6, "lines")
    }

    @Test(arguments: shapes) func asPicture(_ s: Shape) throws {
        for ppm in s.pictures { for pen in [0.25, 0.4] {
            check(s, Plan.read(try ImageReader.read(Self.picture(s, ppm, pen), words: false), scale: Scale(millimetresPerUnit: 1000 / ppm, source: .manual)), within: 26, "\(Int(ppm)) pixels a metre, pen \(pen)")
        } }
    }

    /// The wide leaf of a pair whose other leaf can't be made out would be ordered as a single door of the wrong width.
    @Test func aLeafWithNothingToCloseAgainstWaits() throws {
        let half = Shape(name: "half of a pair", marks: Self.rect(-1700, 0, 1700, 200) + Self.rect(1350, 0, 4350, 200) + Self.line(.zero, Point(0, -900)) + Self.arc(.zero, 900, 0, 90))
        let p = Plan.read(try SVGReader.read(Self.svg(half)), scale: Scale(millimetresPerUnit: 1, source: .manual)), door = try #require(p.openings.first)
        #expect(p.openings.count == 1 && door.isUnsure)
        #expect(door.read.evidence.contains { !$0.supports && $0.text.contains("one leaf of a pair") })
    }

    /// The thinning rules used first ate a slanting line two pixels wide from its ends until nothing was left.
    @Test(arguments: [15.0, 30, 45, 60, 75]) func slantingLinesSurvive(_ degrees: Double) throws {
        for pen in [1.5, 2, 3] {
            let c = ScanLab.grey(2200, 400), a = Point(80, 80), b = a + .polar(200, Angle.radians(degrees))
            c.setStrokeColor(gray: 0, alpha: 1); c.setLineWidth(pen); c.move(to: a.cg); c.addLine(to: b.cg); c.strokePath()
            let image = try #require(c.makeImage()), tracer = try #require(RasterTracer(image)), lines = tracer.trace().lines
            let longest = try #require(lines.max { $0.length < $1.length })
            #expect(abs(longest.length - 200) < 4, "\(degrees) degrees, \(pen) pixels: \(lines.map(\.length))")
        }
    }
}
