import Foundation
import PDFKit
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

// MARK: - Doors made up for a test

/// A door in millimetres, standing on the x axis.
func door(_ id: Int, _ kind: Door.Kind = .single, width: Double = 900, at p: Point = .zero, left: Bool = true, wide: Double = 2.0 / 3, confidence: Double = 0.95) -> Door {
    let a = p, b = p + Point(width, 0)
    let one = Leaf(hinge: left ? a : b, latch: left ? b : a, tip: (left ? a : b) + Point(0, width))
    let w = kind == .unequal ? width * wide : width / 2, first = left ? w : width - w
    let pair = [Leaf(hinge: a, latch: a + Point(first, 0), tip: a + Point(0, first)), Leaf(hinge: b, latch: b - Point(width - first, 0), tip: b + Point(0, width - first))]
    return Door(id: id, kind: kind, leaves: kind == .single ? [one] : kind == .double || kind == .unequal ? pair : [], opening: Segment(a, b), confidence: confidence, evidence: [], sources: [])
}

func opening(_ id: Int, tag: String? = nil, _ kind: Door.Kind = .single, width: Double = 900, height: Double? = 2100, left: Bool = true, at p: Point? = nil, into: String? = nil, from: String? = nil, confidence: Double = 0.95, accepted: Bool = true) -> Opening {
    var o = Opening(door: door(id, kind, width: width, at: p ?? Point(Double(id) * 5000, 0), left: left, confidence: confidence), tag: tag, drawnWidth: width, height: height, into: into, from: from)
    if accepted { o.review = .accepted }
    return o
}

extension Setup {
    /// A made-up workshop with every question answered. None of these numbers comes from a real one.
    static func ready(_ change: (inout Setup) -> Void = { _ in }) -> Setup {
        var s = Setup()
        s.rules.confirmed = true
        s.terms.firm = "Test Doors"; s.terms.client = "A client"; s.terms.gstConfirmed = true
        change(&s)
        return s
    }
}

func plan(_ o: [Opening], schedule: [ScheduleRow] = [], sure: Bool = true) -> Plan {
    var p = Plan(drawing: Drawing(strokes: [Stroke(.line(Segment(.zero, Point(100, 0))))]), scale: Scale(millimetresPerUnit: 1, source: sure ? .file : .doors(3)), openings: o, schedule: schedule)
    // A person accepts what is on the screen, which has the schedule's sizes in it.
    for i in p.openings.indices where p.openings[i].decision.review == .accepted && o[i].isAccepted { p.openings[i].review = .accepted }
    return p
}

func takeoff(_ sheets: [Opening]..., schedule: [ScheduleRow] = [], copies: [Int] = [], setup: Setup = .ready(), sure: Bool = true) -> Takeoff {
    Takeoff(project: "Test", date: Date(timeIntervalSince1970: 1_800_000_000), sheets: sheets.enumerated().map { i, o in
        .init(id: i, name: "Floor \(i + 1)", plan: plan(o, schedule: i == 0 ? schedule : [], sure: sure), copies: copies.indices.contains(i) ? copies[i] : 1)
    }, setup: setup)
}

func rs(_ s: String) -> Money { Money.parse(s)! }

/// A folder that is gone when the test is.
func inFolder<T>(_ body: (URL) throws -> T) rethrows -> T {
    let u = FileManager.default.temporaryDirectory.appendingPathComponent("lintel-test-\(UUID().uuidString)", isDirectory: true)
    try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: u) }
    return try body(u)
}

/// PDFKit behind a small door, so that its `Point`s and ours don't meet.
struct PDFKitDocument {
    let doc: PDFDocument
    init(_ d: Data) { doc = PDFDocument(data: d)! }
    var page: PDFPage { doc.page(at: 0)! }
    var data: Data { doc.dataRepresentation()! }
}
