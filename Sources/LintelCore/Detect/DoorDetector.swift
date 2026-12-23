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
        let first = look(at: drawing, millimetresPerUnit)
        guard !drawing.bold.isEmpty else { return first }
        var again = drawing
        again.strokes = drawing.bold; again.bold = []
        return Self.numbered(Self.adding(look(at: again, millimetresPerUnit), to: first), bounds: drawing.bounds)
    }

    /// Hinged doors that only show when lines that nearly touch are taken as one. Whatever the first look was sure of stands.
    static func adding(_ second: [Door], to first: [Door]) -> [Door] {
        var out = first
        for s in second where s.swings && s.confidence >= Opening.sureness {
            let there = out.indices.filter { i in
                let d = out[i], near = d.opening.midpoint.distance(to: s.opening.midpoint)
                return near < 0.6 * max(d.width, s.width) || d.leaves.contains { a in s.leaves.contains { a.hinge.distance(to: $0.hinge) < 0.25 * s.width && a.tip.distance(to: $0.tip) < 0.35 * s.width } }
            }
            guard there.allSatisfy({ out[$0].confidence < Opening.sureness && out[$0].confidence < s.confidence }) else { continue }
            var new = s
            // Its lines aren't those that are shown, so none of them can be pointed at.
            new.sources = []
            for i in there.reversed() { out.remove(at: i) }
            out.append(new)
        }
        return out
    }

    private func look(at drawing: Drawing, _ millimetresPerUnit: Double) -> [Door] {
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
                        // A leaf that is plainly drawn isn't passed over so that its swing can pair up with a curve that happens to be near.
                        guard !overlooks(a, all[i]), !overlooks(b, all[j]) else { continue }
                        guard let cost = pairCost(a, b, mm: mm, loose: finder.traced), cost < best?.cost ?? .infinity else { continue }
                        best = Pairing(a: i, b: j, left: a, right: b, cost: cost)
                    }
                }
                if let best { candidates.append(best) }
            }
        }
        candidates.sort { $0.cost < $1.cost }
        func overlooks(_ read: Swing, _ s: Swing) -> Bool { read.features.leaf < 0.5 && s.features.leaf > 0.9 && s.features.meetsTip == 1 && s.score > 0.8 }
        let lineOf = Dictionary(finder.lineStroke.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
        func ownLines(_ strokes: [Int]) -> Set<Int> { Set(strokes.compactMap { lineOf[$0] }) }
        var used = Set<Int>()
        var usedStrokes = Set<Int>()
        var doors: [Door] = []
        for c in candidates where !used.contains(c.a) && !used.contains(c.b) {
            let a = c.left, b = c.right
            // On a scan a second pair of circles can be laid through one pair of leaves.
            let mid = Point.midpoint(a.leaf.hinge, b.leaf.hinge), wide = a.leaf.hinge.distance(to: b.leaf.hinge)
            if finder.traced, doors.contains(where: { $0.leaves.count == 2 && $0.opening.midpoint.distance(to: mid) < 0.25 * wide }) { used.insert(c.a); used.insert(c.b); continue }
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
                doubleAction: a.bothWays && b.bothWays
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
            // A scan can yield two circles for one swing. The better one is already in. Their latches may differ, when one of them was
            // followed only part of the way, but a leaf has one hinge and one tip, and belongs to one door.
            if finder.traced, doors.contains(where: { d in d.leaves.contains { l in
                l.hinge.distance(to: s.leaf.hinge) < 0.3 * s.radius && l.tip.distance(to: s.leaf.tip) < 0.35 * s.radius
                    && (l.latch.distance(to: s.leaf.latch) < 0.35 * s.radius || (l.closing == s.leaf.closing && l.tip.distance(to: s.leaf.tip) < 0.15 * s.radius))
            } }) { continue }
            doors.append(Door(
                id: 0, kind: .single, leaves: [s.leaf], opening: finder.opening(from: s.leaf.hinge, to: s.leaf.latch, ignoring: ownLines(s.strokes)), confidence: s.couldTurn ? min(0.7, Self.believed(s.score, s.features)) : Self.believed(s.score, s.features),
                evidence: Self.explain(s.features) + (s.couldTurn ? [.init("It could also shut the other way round, along the line drawn as its open leaf", false)] : []), sources: Self.sources(s.strokes, drawing),
                doubleAction: s.bothWays
            ))
        }
        let usedLines = Set(finder.lines.indices.filter { usedStrokes.contains(finder.lineStroke[$0]) })
        doors += finder.slidingDoors(ignoring: usedLines, drawing: drawing).filter { $0.confidence > cutoff }
        // A door in a building has the rest of the building joined on to it. One by itself, or in a small table under a heading
        // such as LEGEND, explains a symbol. Both are shown, and neither is ordered until a person says so.
        let headings = drawing.texts.filter { Self.isKeyHeading($0.text) }.map(\.center)
        for i in doors.indices where doors[i].confidence > 0.7 {
            let d = doors[i], under = headings.contains { h in h.y > d.bounds.minY && h.y - d.bounds.maxY < 14 * d.width && abs(h.x - d.bounds.center.x) < 6 * d.width }
            // Hatched walls are made of hundreds of short lines, and a key to the symbols never is.
            guard finder.piece(of: d, among: doors, near: 0.35 * d.width, most: (under ? 9 : 3) * d.width) != nil else { continue }
            doors[i].confidence = 0.7
            doors[i].evidence.append(.init(under ? "In a key to the symbols" : "No building round it", false))
        }
        return Self.numbered(doors, bounds: drawing.bounds)
    }

    static func isKeyHeading(_ s: String) -> Bool {
        s.count < 34 && s.uppercased().range(of: #"^\W*(LEGENDS?|SYMBOLS?|KEY( TO SYMBOLS)?|(DOOR|OPENING)S? (TYPES?|LEGEND|SYMBOLS?|DETAILS?)|TYPICAL DOORS?( DETAILS?)?|STANDARD SYMBOLS?)\W*$"#, options: .regularExpression) != nil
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
        // And both shut in one straight line. Two half-open doors in a corner nearly touch at their tips and shut at right angles.
        guard Angle.betweenLines((a.leaf.latch - a.leaf.hinge).angle, u.angle) < Angle.radians(13), Angle.betweenLines((b.leaf.latch - b.leaf.hinge).angle, u.angle) < Angle.radians(13) else { return nil }
        return meet / small + abs(span - a.radius - b.radius) / span
    }

    /// A swing that stands in no wall, with nothing at its latch, may be drawn perfectly and still be a symbol in a key, a loose
    /// detail or a piece of furniture. It is shown, and kept off the order until a person says that it is a door.
    ///
    /// The same goes for a leaf with nothing to close against. It is often the wide leaf of a pair whose other leaf couldn't be made
    /// out, and a single door of that width would be the wrong one to order.
    static func believed(_ score: Double, _ f: SwingFeatures) -> Double { isLoose(f) || isOpenEnded(f) ? min(score, 0.7) : score }
    static func isLoose(_ f: SwingFeatures) -> Bool { f.wallAtHinge + f.wallAtLatch < 0.15 && f.latchJamb < 0.5 }
    static func isOpenEnded(_ f: SwingFeatures) -> Bool { f.wallAtLatch < 0.1 && f.latchJamb < 0.3 }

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
        else if isLoose(f) { out.append(.init("Stands in no wall", false)) }
        if isOpenEnded(f), !isLoose(f) { out.append(.init("Nothing to close against. It may be one leaf of a pair", false)) }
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
