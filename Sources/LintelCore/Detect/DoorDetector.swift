import Foundation

/// Finds the doors in a drawing.
public struct DoorDetector: Sendable {
    public var model: SwingModel
    /// Swings scoring below this are not reported.
    public var cutoff: Double

    public init(model: SwingModel = .standard, cutoff: Double = 0.5) {
        self.model = model
        self.cutoff = cutoff
    }

    public func doors(in drawing: Drawing, millimetresPerUnit: Double) -> [Door] {
        let finder = SwingFinder(drawing, millimetresPerUnit: millimetresPerUnit)
        let swings = finder.swings(model: model)
        return assemble(swings, finder: finder, drawing: drawing, mm: 1 / millimetresPerUnit)
    }

    /// Pairs swings that meet in the middle, then numbers everything in reading order.
    func assemble(_ all: [Swing], finder: SwingFinder, drawing: Drawing, mm: Double) -> [Door] {
        // Pairing helps a weak swing: two mirrored arcs meeting at their latches are seldom anything but a door.
        // Each arc can be read two ways, so the pair is free to pick the readings that meet.
        struct Pairing { var a: Int, b: Int, left: Swing, right: Swing, cost: Double }
        var candidates: [Pairing] = []
        let ends = all.map { s in ([s] + s.others).map(\.leaf.latch) }
        let index = SpatialIndex(boxes: ends.map { Box($0).insetBy(-120 * mm) })
        for i in all.indices {
            for j in index.query(Box(ends[i]).insetBy(-120 * mm)) where j > i {
                var best: Pairing?
                let trust = 1 - (1 - all[i].score) * (1 - all[j].score)
                guard trust > cutoff, min(all[i].score, all[j].score) > 0.02 else { continue }
                for a in [all[i]] + all[i].others {
                    for b in [all[j]] + all[j].others {
                        guard let cost = pairCost(a, b, mm: mm, loose: finder.traced), cost < best?.cost ?? .infinity else { continue }
                        best = Pairing(a: i, b: j, left: a, right: b, cost: cost)
                    }
                }
                if let best { candidates.append(best) }
            }
        }
        candidates.sort { $0.cost < $1.cost }
        let lineOf = Dictionary(finder.lineStroke.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
        func ownLines(_ strokes: [Int]) -> Set<Int> { Set(strokes.compactMap { lineOf[$0] }) }
        var used = Set<Int>()
        var usedStrokes = Set<Int>()
        var doors: [Door] = []
        for c in candidates where !used.contains(c.a) && !used.contains(c.b) {
            let a = c.left, b = c.right
            let joint = 1 - (1 - all[c.a].score) * (1 - all[c.b].score)
            used.insert(c.a); used.insert(c.b)
            let sills = finder.sills(from: a.leaf.hinge, to: b.leaf.hinge).map { finder.lineStroke[$0] }
            usedStrokes.formUnion(a.strokes + b.strokes + sills)
            let equal = abs(a.radius - b.radius) < (finder.traced ? 0.14 : 0.06) * max(a.radius, b.radius)
            doors.append(Door(
                id: 0, kind: equal ? .double : .unequal, leaves: [a.leaf, b.leaf],
                opening: finder.opening(from: a.leaf.hinge, to: b.leaf.hinge, ignoring: ownLines(a.strokes + b.strokes)), confidence: joint,
                evidence: [Door.Evidence("Two swings meet in the middle", true)] + Self.explain(a.features),
                sources: Self.sources(a.strokes + b.strokes + sills, drawing),
                doubleAction: a.features.sweep > 150 && b.features.sweep > 150
            ))
        }

        // Singles, best first. Two readings of the same opening are one door.
        for i in all.indices.sorted(by: { all[$0].score > all[$1].score }) where !used.contains(i) && all[i].score > cutoff && all[i].radius > 420 * mm {
            let s = all[i]
            usedStrokes.formUnion(s.strokes)
            let opening = Segment(s.leaf.hinge, s.leaf.latch)
            if let twin = doors.firstIndex(where: { Self.sameOpening($0.opening, opening, within: 0.15 * s.radius + 60 * mm) }) {
                // The mirror image across the wall means the leaf swings both ways.
                let other = doors[twin]
                if other.kind == .single, let l = other.leaves.first, l.hinge.distance(to: s.leaf.hinge) < 0.15 * s.radius {
                    let side = (l.latch - l.hinge).cross(l.tip - l.hinge) * (s.leaf.latch - s.leaf.hinge).cross(s.leaf.tip - s.leaf.hinge)
                    if side < 0 { doors[twin].doubleAction = true }
                }
                doors[twin].sources = Array(Set(other.sources + Self.sources(s.strokes, drawing))).sorted()
                continue
            }
            // A scan can yield two circles for one swing. The better one is already in.
            if finder.traced, doors.contains(where: { d in d.leaves.contains { l in
                l.hinge.distance(to: s.leaf.hinge) < 0.3 * s.radius && l.tip.distance(to: s.leaf.tip) < 0.35 * s.radius && l.latch.distance(to: s.leaf.latch) < 0.35 * s.radius
            } }) { continue }
            doors.append(Door(
                id: 0, kind: .single, leaves: [s.leaf], opening: finder.opening(from: s.leaf.hinge, to: s.leaf.latch, ignoring: ownLines(s.strokes)), confidence: s.score,
                evidence: Self.explain(s.features), sources: Self.sources(s.strokes, drawing),
                doubleAction: s.features.sweep > 150
            ))
        }
        let usedLines = Set(finder.lines.indices.filter { usedStrokes.contains(finder.lineStroke[$0]) })
        doors += finder.slidingDoors(ignoring: usedLines, drawing: drawing).filter { $0.confidence > cutoff }
        return Self.numbered(doors, bounds: drawing.bounds)
    }

    static func sameOpening(_ a: Segment, _ b: Segment, within tol: Double) -> Bool {
        (a.a.distance(to: b.a) < tol && a.b.distance(to: b.b) < tol) || (a.a.distance(to: b.b) < tol && a.b.distance(to: b.a) < tol)
    }

    /// Nil unless the two swings can be one pair of leaves; otherwise lower is better.
    func pairCost(_ a: Swing, _ b: Swing, mm: Double, loose: Bool = false) -> Double? {
        let big = max(a.radius, b.radius), small = min(a.radius, b.radius)
        guard small > 0.25 * big else { return nil }
        let meet = a.leaf.latch.distance(to: b.leaf.latch)
        guard meet < min((loose ? 170 : 120) * mm, 0.3 * small) else { return nil }
        let span = a.leaf.hinge.distance(to: b.leaf.hinge)
        guard abs(span - (a.radius + b.radius)) < (loose ? 0.17 : 0.1) * (a.radius + b.radius) else { return nil }
        // Both leaves open to the same side.
        let u = (b.leaf.hinge - a.leaf.hinge).unit
        guard u.cross(a.leaf.tip - a.leaf.hinge) * u.cross(b.leaf.tip - b.leaf.hinge) > 0 else { return nil }
        return meet / small + abs(span - a.radius - b.radius) / span
    }

    static func sources(_ strokes: [Int], _ d: Drawing) -> [Int32] {
        Array(Set(strokes.flatMap { d.strokes[$0].sources })).sorted()
    }

    static func explain(_ f: SwingFeatures) -> [Door.Evidence] {
        var out: [Door.Evidence] = []
        out.append(.init("\(Int(f.sweep.rounded()))° swing arc", f.offSquare < 20))
        if f.leaf > 0.6 { out.append(.init(f.panel > 0.6 ? "Leaf drawn as a panel" : "Leaf drawn along the open edge", true)) }
        else { out.append(.init("No clear leaf line", false)) }
        out.append(f.hingeJamb > 0.6 && f.latchJamb > 0.6 ? .init("Jambs on both sides", true) : .init("A jamb is missing", false))
        if f.wallAtHinge + f.wallAtLatch > 1 { out.append(.init("Sits in line with a wall", true)) }
        if f.clutter > 1 { out.append(.init("Lines cross the swing", false)) }
        if f.concentric > 0 { out.append(.init("Other arcs share its centre", false)) }
        return out
    }

    /// Top to bottom in bands, then left to right: the order a person counts in.
    static func numbered(_ doors: [Door], bounds: Box) -> [Door] {
        let band = max(bounds.height / 24, 1e-9)
        var sorted = doors.sorted {
            let a = $0.opening.midpoint, b = $1.opening.midpoint
            let ra = ((bounds.maxY - a.y) / band).rounded(.down), rb = ((bounds.maxY - b.y) / band).rounded(.down)
            return ra != rb ? ra < rb : (a.x != b.x ? a.x < b.x : a.y > b.y)
        }
        for i in sorted.indices { sorted[i].id = i + 1 }
        return sorted
    }
}
