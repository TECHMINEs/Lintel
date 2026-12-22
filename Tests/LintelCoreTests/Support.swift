import Foundation
@testable import LintelCore

let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

func sample(_ ext: String) throws -> Drawing {
    try DrawingFile.read(repo.appendingPathComponent("Sources/LintelApp/Resources/Sample flat.\(ext)"))
}

/// A bare wall along the x axis with one door in it, in millimetres.
func doorway(width: Double = 900, hingeLeft: Bool = true, up: Bool = true, turn: Double = 0, move: Point = .zero, asPolyline: Bool = false) -> Drawing {
    var b = DrawingBuilder()
    let t = Transform.rotation(turn).then(.translation(move))
    func line(_ a: Point, _ c: Point) { let id = b.newSource(); b.line(t.apply(a), t.apply(c), source: id) }
    for y in [-57.0, 57.0] {
        line(Point(-2000, y), Point(0, y))
        line(Point(width, y), Point(width + 2000, y))
    }
    line(Point(0, -57), Point(0, 57)); line(Point(width, -57), Point(width, 57))
    let s = up ? 1.0 : -1.0
    let hinge = Point(hingeLeft ? 0 : width, 0), inward = hingeLeft ? 40.0 : -40.0
    let tip = hinge + Point(0, s * width)
    line(hinge, tip); line(tip, tip + Point(inward, 0)); line(tip + Point(inward, 0), hinge + Point(inward, 0))
    let start = hingeLeft ? 0.0 : Double.pi, sweep = (hingeLeft == up ? 1.0 : -1.0) * Double.pi / 2
    let arc = Arc(center: hinge, radius: width, start: start, sweep: sweep)
    if asPolyline {
        let id = b.newSource()
        let p = (0...24).map { t.apply(arc.point(at: Double($0) / 24)) }
        for (a, c) in zip(p, p.dropFirst()) { b.line(a, c, source: id) }
    } else {
        b.arc(Arc(center: t.apply(hinge), radius: width, start: start + turn, sweep: sweep), source: b.newSource())
    }
    return b.finish()
}
