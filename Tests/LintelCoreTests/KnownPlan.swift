import CoreGraphics
import CoreText
import Foundation
@testable import LintelCore

/// A small building whose doors are known exactly, written out in every format Lintel reads.
///
/// Measurements are millimetres from the lower left corner of the outside walls. Nothing in the app knows about it.
struct KnownPlan {
    struct Known: Equatable {
        var tag: String, left: Double, right: Double, wall: Double, hingeOnLeft: Bool
        var middle: Point { Point((left + right) / 2, wall) }
        var width: Double { right - left }
    }

    enum Mark {
        case line(Point, Point)
        case arc(Point, Double, Double)            // centre, radius, start angle in degrees; always a quarter turn
        case text(Point, Double, String)           // centre of the baseline, letter height
    }

    static let size = (width: 12_000.0, height: 7_000.0)
    var doors: [Known]
    /// Windows, furniture and a loose arc, to be told apart from doors.
    var clutter = false
    /// Written dimensions, so the scale can be worked out from the drawing alone.
    var dimensions = false
    /// Anything else on the sheet.
    var extra: [Mark] = []

    static let first = KnownPlan(doors: [
        Known(tag: "D1", left: 1100, right: 2000, wall: 2600, hingeOnLeft: true), Known(tag: "D2", left: 5100, right: 5900, wall: 2600, hingeOnLeft: false),
        Known(tag: "D3", left: 9000, right: 10_000, wall: 2600, hingeOnLeft: true),
    ])
    /// The next issue: D1 wider at the latch, D2 hung on the other side, D3 moved 400 to the right, D4 new.
    static let second = KnownPlan(doors: [
        Known(tag: "D1", left: 1100, right: 2100, wall: 2600, hingeOnLeft: true), Known(tag: "D2", left: 5100, right: 5900, wall: 2600, hingeOnLeft: true),
        Known(tag: "D3", left: 9400, right: 10_400, wall: 2600, hingeOnLeft: true), Known(tag: "D4", left: 6750, right: 7650, wall: 120, hingeOnLeft: false),
    ])
    static let empty = KnownPlan(doors: [], clutter: true)
    var mirrored: KnownPlan {
        var m = self
        m.doors = doors.map { Known(tag: $0.tag, left: 12_000 - $0.right, right: 12_000 - $0.left, wall: $0.wall, hingeOnLeft: !$0.hingeOnLeft) }
        return m
    }

    var marks: [Mark] {
        var out: [Mark] = []
        func box(_ x: Double, _ y: Double, _ u: Double, _ v: Double) {
            let p = [Point(x, y), Point(x, v), Point(u, v), Point(u, y), Point(x, y)]
            for (a, b) in zip(p, p.dropFirst()) { out.append(.line(a, b)) }
        }
        func wall(top y: Double, from: Double, to: Double) {
            var x = from
            for d in doors.filter({ $0.wall == y }).sorted(by: { $0.left < $1.left }) { box(x, y - 120, d.left, y); x = d.right }
            box(x, y - 120, to, y)
        }
        wall(top: 120, from: 0, to: 12_000)
        wall(top: 2600, from: 120, to: 11_880)
        box(0, 120, 120, 6880); box(11_880, 120, 12_000, 6880); box(0, 6880, 12_000, 7000)
        for x in [4000.0, 8000] { box(x - 60, 2600, x + 60, 6880) }
        for (i, name) in ["STUDY", "BATH", "STORE"].enumerated() { out.append(.text(Point(Double(i) * 4000 + 2000, 5050), 205, name)) }
        out.append(.text(Point(6000, 1300), 205, "HALL"))
        for d in doors {
            let hinge = Point(d.hingeOnLeft ? d.left : d.right, d.wall)
            out.append(.line(hinge, hinge + Point(0, d.width)))
            out.append(.arc(hinge, d.width, d.hingeOnLeft ? 0 : 90))
            out.append(.text(Point(d.middle.x, d.wall > 200 ? d.wall - 455 : d.wall + 330), 180, d.tag))
        }
        if clutter {
            out.append(.arc(Point(1900, 3900), 590, 0))
            out.append(.line(Point(1310, 3900), Point(2490, 3900)))
            for j in 0..<5 { out.append(.line(Point(8700, 3800 + Double(j) * 130), Point(9400, 3800 + Double(j) * 130))) }
            for x in [1550.0, 5500, 9500] { for b in [30.0, 60, 90] { out.append(.line(Point(x - 450, 2600 - b), Point(x + 450, 2600 - b))) } }
        }
        if dimensions {
            for (a, b, y) in [(0.0, 4000.0, -700.0), (4000, 8000, -700), (8000, 12_000, -700), (0, 12_000, -1300)] {
                out.append(.line(Point(a, y), Point(b, y)))
                for x in [a, b] { out.append(.line(Point(x, y - 90), Point(x, y + 90))) }
                out.append(.text(Point((a + b) / 2, y + 80), 160, String(Int(b - a))))
            }
        }
        return out + extra
    }

    /// A door by itself with short stubs of wall, `size` times as large as life, its hinge on the left at `p`.
    static func symbol(at p: Point, width: Double = 900, size: Double = 1, stub: Double = 300) -> [Mark] {
        let w = width * size, s = stub * size, t = 120 * size
        func box(_ x: Double, _ u: Double) -> [Mark] {
            let c = [Point(x, p.y - t), Point(x, p.y), Point(u, p.y), Point(u, p.y - t), Point(x, p.y - t)]
            return zip(c, c.dropFirst()).map { .line($0, $1) }
        }
        return box(p.x - s, p.x) + box(p.x + w, p.x + w + s) + [.line(p, p + Point(0, w)), .arc(p, w, 0)]
    }

    /// Dimension lines, each measuring `mm` on paper drawn `size` times as large as life.
    static func measures(_ mm: [Double], from p: Point, size: Double) -> [Mark] {
        mm.enumerated().flatMap { i, m -> [Mark] in
            let y = p.y - Double(i) * 420, b = p.x + m * size
            return [.line(Point(p.x, y), Point(b, y)), .line(Point(p.x, y - 90), Point(p.x, y + 90)), .line(Point(b, y - 90), Point(b, y + 90)), .text(Point((p.x + b) / 2, y + 80), 160, String(Int(m)))]
        }
    }

    // MARK: - The same marks in each format

    var dxf: Data {
        var s = ["0", "SECTION", "2", "HEADER", "9", "$INSUNITS", "70", "4", "0", "ENDSEC", "0", "SECTION", "2", "ENTITIES"]
        func add(_ kind: String, _ pairs: [(Int, Any)]) { s += ["0", kind, "8", "PLAN"] + pairs.flatMap { [String($0.0), "\($0.1)"] } }
        for m in marks {
            switch m {
            case .line(let a, let b): add("LINE", [(10, a.x), (20, a.y), (11, b.x), (21, b.y)])
            case .arc(let c, let r, let from): add("ARC", [(10, c.x), (20, c.y), (40, r), (50, from), (51, from + 90)])
            case .text(let p, let h, let t): add("MTEXT", [(10, p.x), (20, p.y + h / 2), (40, h), (71, 5), (1, t)])
            }
        }
        return Data((s + ["0", "ENDSEC", "0", "EOF"]).joined(separator: "\n").utf8)
    }

    var svg: Data {
        func y(_ v: Double) -> Double { 8750 - v }
        func x(_ v: Double) -> Double { v + 1425 }
        var s = #"<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 14850 10500">"#
        for m in marks {
            switch m {
            case .line(let a, let b): s += #"<line x1="\#(x(a.x))" y1="\#(y(a.y))" x2="\#(x(b.x))" y2="\#(y(b.y))" stroke="black"/>"#
            case .arc(let c, let r, let from):
                let a = c + .polar(r, Angle.radians(from)), b = c + .polar(r, Angle.radians(from + 90))
                s += #"<path d="M \#(x(a.x)) \#(y(a.y)) A \#(r) \#(r) 0 0 0 \#(x(b.x)) \#(y(b.y))" fill="none" stroke="black"/>"#
            case .text(let p, let h, let t): s += #"<text x="\#(x(p.x))" y="\#(y(p.y))" text-anchor="middle" font-size="\#(h / 0.72)">\#(t)</text>"#
            }
        }
        return Data((s + "</svg>").utf8)
    }

    /// Draws into any context whose units are plan millimetres.
    func draw(in c: CGContext, line: Double) {
        c.setStrokeColor(gray: 0, alpha: 1); c.setLineWidth(line)
        for m in marks {
            switch m {
            case .line(let a, let b): c.move(to: a.cg); c.addLine(to: b.cg); c.strokePath()
            case .arc(let p, let r, let from): c.addArc(center: p.cg, radius: r, startAngle: Angle.radians(from), endAngle: Angle.radians(from + 90), clockwise: false); c.strokePath()
            case .text(let p, let h, let t): PlanRenderer.words(t, center: p + Point(0, h / 2), height: h, font: "Helvetica", color: CGColor(gray: 0, alpha: 1), in: c)
            }
        }
    }

    /// An A3 sheet for each scale given.
    func pdf(scales: [Double] = [50]) -> Data {
        let out = NSMutableData()
        var page = CGRect(x: 0, y: 0, width: 1190.55, height: 841.89)
        let c = CGContext(consumer: CGDataConsumer(data: out)!, mediaBox: &page, nil)!
        for s in scales {
            let k = 72 / 25.4 / s
            c.beginPDFPage(nil)
            c.translateBy(x: page.width / 2 - 6000 * k, y: page.height / 2 - 3500 * k); c.scaleBy(x: k, y: k)
            draw(in: c, line: 20)
            c.endPDFPage()
        }
        c.closePDF()
        return out as Data
    }

    func image(pixelsPerMetre: Double) -> CGImage {
        let k = pixelsPerMetre / 1000, w = Int(14_000 * k), h = Int(10_000 * k)
        let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
        c.setFillColor(gray: 1, alpha: 1); c.fill(CGRect(x: 0, y: 0, width: w, height: h))
        c.scaleBy(x: k, y: k); c.translateBy(x: 1000, y: 2000)
        draw(in: c, line: 20)
        return c.makeImage()!
    }

    // MARK: - Checking an answer

    /// What a reading got wrong, in words. Empty when every door is there once, in place, with the right size, hinge, side and tag.
    func problems(with plan: Plan, toPlan: (Point) -> Point, width tolerance: Double = 10, tags: Bool = true) -> [String] {
        var out: [String] = [], left = doors
        for o in plan.openings {
            let at = toPlan(o.door.opening.midpoint)
            guard let i = left.firstIndex(where: { $0.middle.distance(to: at) < 50 }) else { out.append("an extra door at \(Int(at.x)), \(Int(at.y))"); continue }
            let want = left.remove(at: i)
            if abs(o.drawnWidth - want.width) > tolerance { out.append("\(want.tag) measured \(o.drawnWidth), not \(want.width)") }
            if tags, o.tag != want.tag { out.append("\(want.tag) was tagged \(o.tag ?? "nothing")") }
            guard o.door.kind == .single, let l = o.door.leaves.first else { out.append("\(want.tag) is not a single door"); continue }
            if (toPlan(l.hinge).x < toPlan(l.latch).x) != want.hingeOnLeft { out.append("\(want.tag) is hinged on the wrong side") }
            if toPlan(l.tip).y < toPlan(l.hinge).y { out.append("\(want.tag) opens the wrong way") }
        }
        return out + left.map { "\($0.tag) was missed" }
    }
}
