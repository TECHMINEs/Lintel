import Foundation

/// What was measured around one possible door swing. Every number here can be explained to a person.
public struct SwingFeatures: Sendable, Codable {
    /// Swing angle in degrees.
    public var sweep = 0.0
    /// Leaf width in millimetres.
    public var width = 0.0
    /// How much of the open leaf is drawn, 0 to 1.
    public var leaf = 0.0
    /// The leaf is drawn as a panel with thickness, 0 to 1.
    public var panel = 0.0
    /// How much of the closed position has a line along it, 0 to 1.
    public var threshold = 0.0
    /// Something solid meets the hinge and the latch, 0 to 1 each.
    public var hingeJamb = 0.0
    public var latchJamb = 0.0
    /// The wall carries on past the hinge and the latch, 0 to 1 each.
    public var wallAtHinge = 0.0
    public var wallAtLatch = 0.0
    /// Other arcs around the same centre, which point to taps, basins and chairs instead.
    public var concentric = 0.0
    /// Lines that cut across the swing area. Doors sweep clear floor.
    public var clutter = 0.0
    /// How far the swing is from a quarter turn, in degrees.
    public var offSquare = 0.0
    /// A leaf line stops exactly where the arc begins.
    public var meetsTip = 0.0
    /// The arc is not centred on the hinge, so the hinge was read from the leaf instead.
    public var offCentre = 0.0
    /// A line spans the opening from jamb to jamb, as a sill or threshold does.
    public var sill = 0.0

    /// The measurements as the model sees them. They are rounded first, because a model given
    /// 90.0000° and 89.9998° will happily learn which CAD program saved the file instead of what a door is.
    public var vector: [Double] {
        func r(_ v: Double, _ step: Double) -> Double { (v / step).rounded() * step }
        return [r(sweep, 5) / 90, r(min(width, 2000), 25) / 1000, r(leaf, 0.05), r(panel, 0.1), r(threshold, 0.1), r(hingeJamb, 0.25), r(latchJamb, 0.25),
                r(wallAtHinge, 0.1), r(wallAtLatch, 0.1), min(concentric, 3) / 3, min(clutter, 6) / 6, r(min(offSquare, 60), 5) / 45, meetsTip, sill, offCentre]
    }

    /// Which way each measurement may push the score: +1 only up, -1 only down, 0 either way.
    /// Drawing more of a leaf can never make something look less like a door.
    public static let directions = [0, 0, 1, 1, 0, 1, 1, 1, 1, -1, -1, 0, 1, 1, -1]

    public static let names = ["sweep", "width", "leaf", "panel", "threshold", "hingeJamb", "latchJamb",
                               "wallAtHinge", "wallAtLatch", "concentric", "clutter", "offSquare", "meetsTip", "sill", "offCentre"]
}

/// One arc read as a door swing.
public struct Swing: Sendable {
    public var leaf: Leaf
    public var radius: Double
    public var features: SwingFeatures
    public var score: Double
    public var arc: Int
    /// Strokes that belong to the symbol.
    public var strokes: [Int]
    /// The same arc read the other way round. Pairs of leaves sometimes need it.
    public var others: [Swing] = []
    /// It shuts in the middle of its arc, so it swings to both sides.
    public var bothWays = false
    /// The drawing fits nearly as well with the shut and the open position exchanged.
    public var couldTurn = false
}

/// Finds door swings in a drawing: an arc about a hinge, with a leaf along one end and a gap in the wall along the other.
public struct SwingFinder: Sendable {
    let lines: [Segment]
    let lineStroke: [Int]
    let lineIndex: SpatialIndex
    let arcs: [Arc]
    let arcStroke: [Int]
    let arcIndex: SpatialIndex
    /// Drawing units in one millimetre.
    let mm: Double
    /// The drawing was rebuilt from a picture, so lines may be broken.
    let traced: Bool

    public init(_ drawing: Drawing, millimetresPerUnit: Double) {
        mm = 1 / millimetresPerUnit
        traced = drawing.isTraced
        var lines: [Segment] = [], lineStroke: [Int] = [], arcs: [Arc] = [], arcStroke: [Int] = []
        for (i, s) in drawing.strokes.enumerated() {
            switch s.shape {
            case .line(let l): lines.append(l); lineStroke.append(i)
            case .arc(let a): arcs.append(a); arcStroke.append(i)
            case .curve: break
            }
        }
        self.lines = lines; self.lineStroke = lineStroke; self.arcs = arcs; self.arcStroke = arcStroke
        lineIndex = SpatialIndex(boxes: lines.map { Box([$0.a, $0.b]) })
        arcIndex = SpatialIndex(boxes: arcs.map { Stroke(.arc($0)).bounds })
    }

    /// How much of the line from `a` to `b` is covered by drawn lines running along it.
    struct Coverage { var share = 0.0; var reach = 0.0; var lines: [Int] = []; var offsets: [Double] = [] }

    func coverage(from a: Point, to b: Point, offset: ClosedRange<Double>, angle: Double = 5) -> Coverage {
        let length = a.distance(to: b)
        guard length > 0 else { return Coverage() }
        let u = (b - a).unit, n = u.perpendicular
        let pad = max(abs(offset.lowerBound), abs(offset.upperBound))
        var spans: [(Double, Double)] = []
        var out = Coverage()
        for i in lineIndex.query(Box([a, b]).insetBy(-pad)) {
            let s = lines[i]
            guard s.length > 12 * mm, Angle.betweenLines(s.angle, u.angle) < Angle.radians(angle) else { continue }
            let o1 = (s.a - a).dot(n), o2 = (s.b - a).dot(n)
            guard offset.contains(o1), offset.contains(o2) else { continue }
            let t1 = (s.a - a).dot(u) / length, t2 = (s.b - a).dot(u) / length
            let lo = max(0, min(t1, t2)), hi = min(1, max(t1, t2))
            guard hi - lo > 0.01 else { continue }
            spans.append((lo, hi))
            out.lines.append(i)
            out.offsets.append((o1 + o2) / 2)
            out.reach = max(out.reach, max(t1, t2))
        }
        spans.sort { $0.0 < $1.0 }
        var end = 0.0
        for (lo, hi) in spans where hi > end {
            out.share += hi - max(lo, end)
            end = hi
        }
        return out
    }

    /// Something ends at, or passes through, this spot apart from the door itself.
    func jamb(at p: Point, ignoring own: Set<Int>) -> Double {
        let near = 45 * mm, far = 160 * mm
        var best = Double.infinity
        for i in lineIndex.query(around: p, radius: far) where !own.contains(i) {
            guard lines[i].length > 25 * mm else { continue }
            best = min(best, lines[i].distance(to: p))
        }
        if best <= near { return 1 }
        if best >= far { return 0 }
        return 1 - (best - near) / (far - near)
    }

    /// The wall continues from `p` in direction `u`: lines parallel to the opening, just beyond it.
    func wall(from p: Point, along u: Point, ignoring own: Set<Int>) -> Double {
        let run = 320 * mm
        let n = u.perpendicular
        var spans: [(Double, Double)] = []
        for i in lineIndex.query(Box([p, p + u * run]).insetBy(-320 * mm)) where !own.contains(i) {
            let s = lines[i]
            guard s.length > 60 * mm, Angle.betweenLines(s.angle, u.angle) < Angle.radians(5) else { continue }
            guard abs((s.midpoint - p).dot(n)) < 320 * mm else { continue }
            let t1 = (s.a - p).dot(u) / run, t2 = (s.b - p).dot(u) / run
            let lo = max(0, min(t1, t2)), hi = min(1, max(t1, t2))
            if hi > lo { spans.append((lo, hi)) }
        }
        spans.sort { $0.0 < $1.0 }
        var end = 0.0, total = 0.0
        for (lo, hi) in spans where hi > end { total += hi - max(lo, end); end = hi }
        return total
    }

    /// Every arc that could be a swing, read both ways round, keeping the better reading.
    public func swings(model: SwingModel = .standard) -> [Swing] {
        var out: [Swing] = []
        for i in arcs.indices {
            if let s = read(arc: i, model: model) { out.append(s) }
        }
        return out
    }

    /// The arc, carried on to the leaf where it stops just short of it. A dashed swing ends with a gap, and the leaf says where
    /// the swing really stops.
    private func upToLeaf(_ arc: Arc) -> Arc {
        let r = arc.radius, way = arc.sweep >= 0 ? 1.0 : -1.0
        guard r > 220 * mm, r < 2300 * mm, abs(arc.sweep) < 3 else { return arc }
        func more(_ end: Point, _ out: Double) -> Double {
            var best = 0.0
            let from = (end - arc.center).angle
            for j in lineIndex.query(around: end, radius: 0.14 * r) {
                let l = lines[j]
                guard l.length > 0.6 * r, l.length < 1.3 * r, l.lineDistance(to: arc.center) < 0.05 * r else { continue }
                for p in [l.a, l.b] where abs(p.distance(to: arc.center) - r) < 0.04 * r {
                    let t = Angle.wrap((p - arc.center).angle - from) * out
                    if t > Angle.radians(0.7), t < Angle.radians(7), best == 0 || t < best { best = t }
                }
            }
            return best
        }
        let after = more(arc.endPoint, way), before = more(arc.startPoint, -way)
        return after + before == 0 ? arc : Arc(center: arc.center, radius: r, start: arc.start - way * before, sweep: arc.sweep + way * (after + before))
    }

    func read(arc i: Int, model: SwingModel) -> Swing? {
        let arc = upToLeaf(arcs[i])
        let sweep = Angle.degrees(abs(arc.sweep))
        let r = arc.radius
        guard sweep > 14, sweep < 185, r > 220 * mm, r < 2300 * mm else { return nil }

        var readings: [Swing] = []
        // A half turn is a leaf that swings both ways: it shuts at the middle of the arc.
        if sweep > 150 {
            for tip in [arc.startPoint, arc.endPoint] {
                readings.append(measure(i, arc, hinge: arc.center, tip: tip, latch: arc.point(at: 0.5), sweep: sweep))
                readings[readings.count - 1].bothWays = true
            }
        } else {
            readings.append(measure(i, arc, hinge: arc.center, tip: arc.startPoint, latch: arc.endPoint, sweep: sweep))
            readings.append(measure(i, arc, hinge: arc.center, tip: arc.endPoint, latch: arc.startPoint, sweep: sweep))
            // Doors that swing both ways are sometimes drawn half open each way: two swings of 45 or 60 degrees in one arc. Then
            // the wall runs through the middle of it, and there is nothing at the far end.
            if sweep > 50, !readings.contains(where: { $0.features.meetsTip == 1 && $0.features.latchJamb >= 0.5 && $0.features.wallAtLatch > 0.3 }) {
                for tip in [arc.startPoint, arc.endPoint] {
                    var s = measure(i, arc, hinge: arc.center, tip: tip, latch: arc.point(at: 0.5), sweep: sweep / 2)
                    s.bothWays = true
                    if s.features.meetsTip == 1, s.features.latchJamb >= 0.75, s.features.wallAtLatch > 0.3, s.features.wallAtHinge > 0.3 { readings.append(s) }
                }
            }
        }
        // Some draughtsmen centre the arc anywhere. When no leaf leaves its centre, look for one that ends on the arc.
        if readings.allSatisfy({ $0.features.leaf < 0.6 || $0.features.meetsTip == 0 }) {
            for (tip, latch) in [(arc.startPoint, arc.endPoint), (arc.endPoint, arc.startPoint)] {
                if let hinge = hinge(forLeafEndingAt: tip, latch: latch, arc: arc) {
                    let turn = abs(Angle.wrap((latch - hinge).angle - (tip - hinge).angle))
                    guard turn > Angle.radians(14) else { continue }
                    readings.append(measure(i, arc, hinge: hinge, tip: tip, latch: latch, sweep: Angle.degrees(turn), offCentre: true))
                }
            }
        }
        for k in readings.indices { readings[k].score = Self.score(readings[k].features, model) }
        // A tie on score goes to the reading whose wall lines up better.
        func rank(_ s: Swing) -> Double {
            let f = s.features
            return f.leaf * 1.6 + f.meetsTip * 0.5 + f.panel * 0.5 + (f.wallAtHinge + f.wallAtLatch) * 0.7 + f.latchJamb * 0.6 - f.threshold * 0.15
        }
        guard let k = readings.indices.max(by: { rank(readings[$0]) < rank(readings[$1]) }) else { return nil }
        var best = readings.remove(at: k)
        // With a line on the floor across the opening and wall in both directions, a door can look shut along its own open leaf.
        let mine = rank(best)
        best.couldTurn = !best.bothWays && readings.contains { r in
            let f = r.features
            return !r.bothWays && r.leaf.hinge.distance(to: best.leaf.hinge) < 0.1 * best.radius && f.leaf > 0.9 && f.meetsTip == 1 && f.latchJamb > 0.5 && f.wallAtHinge > 0.5 && f.wallAtLatch > 0.5 && mine - rank(r) < 0.3
        }
        best.others = readings
        return best
    }

    /// The model learnt from homes where a single door is seldom over a metre wide, and it doubts any that is. Main doors here are
    /// often 1050 to 1250. So one with everything else in place, a whole leaf, both jambs and wall on both sides, isn't marked
    /// down for its width.
    static func score(_ f: SwingFeatures, _ model: SwingModel) -> Double {
        let plain = model.probability(f)
        guard f.width > 1000, f.width <= 1300, f.leaf > 0.9, f.meetsTip == 1, f.hingeJamb > 0.6, f.latchJamb > 0.6, f.wallAtHinge > 0.4, f.wallAtLatch > 0.4, f.offSquare < 15, f.clutter < 2 else { return plain }
        var usual = f
        usual.width = 1000
        return max(plain, model.probability(usual))
    }

    /// The far end of a leaf-like line that starts at `tip` and would also reach `latch` when turned.
    private func hinge(forLeafEndingAt tip: Point, latch: Point, arc: Arc) -> Point? {
        let gap = tip.distance(to: latch)
        guard gap > 120 * mm else { return nil }
        var best: (Double, Point)?
        for j in lineIndex.query(around: tip, radius: 60 * mm) {
            let s = lines[j]
            for (near, far) in [(s.a, s.b), (s.b, s.a)] {
                let r = far.distance(to: tip)
                guard near.distance(to: tip) < 60 * mm, r > 400 * mm, r < 1500 * mm else { continue }
                let error = abs(far.distance(to: latch) - r) / r
                // The arc must bulge away from the hinge, and a leaf never opens past a right angle by much.
                let bulge = (arc.point(at: 0.5) - far).length
                guard error < 0.12, bulge > 0.85 * r, bulge < 1.2 * r, gap < 1.6 * r else { continue }
                if error < best?.0 ?? 1 { best = (error, far) }
            }
        }
        return best?.1
    }

    private func measure(_ i: Int, _ arc: Arc, hinge: Point, tip: Point, latch: Point, sweep: Double, offCentre: Bool = false) -> Swing {
        let r = offCentre ? hinge.distance(to: tip) : arc.radius
        var f = SwingFeatures()
        f.offCentre = offCentre ? 1 : 0
        f.sweep = sweep
        f.width = r / mm
        f.offSquare = sweep > 150 ? abs(sweep - 180) : abs(sweep - 90)

        // The leaf: lines along hinge → tip, on either side of it by up to a panel's thickness.
        let thick = min(85 * mm, 0.16 * r)
        let u = (tip - hinge).unit, n = u.perpendicular
        let leaf = coverage(from: hinge, to: tip, offset: -thick...thick)
        f.leaf = leaf.share
        func along(_ p: Point) -> Double { (p - hinge).dot(u) / r }
        // Only lines that stay within the leaf can be part of it. A wall that happens to line up runs past.
        let slack = 0.09
        let inside = leaf.lines.indices.filter { k in
            let s = lines[leaf.lines[k]]
            // Nor can one that is all at the hinge: that is the end of the wall, which is as short as a thin wall is thick.
            return min(along(s.a), along(s.b)) > -slack && max(along(s.a), along(s.b)) < 1 + slack && max(along(s.a), along(s.b)) > 0.2
        }
        for k in inside {
            let s = lines[leaf.lines[k]]
            if s.length > 0.4 * r, abs(max(along(s.a), along(s.b)) - 1) < 0.05 { f.meetsTip = 1 }
        }
        // A leaf cut into pieces by crossing lines still counts, as long as nothing carries on past the arc.
        if traced, f.meetsTip == 0, leaf.share > 0.9, coverage(from: hinge + u * (1.07 * r), to: hinge + u * (1.3 * r), offset: -thick...thick).share < 0.35 { f.meetsTip = 1 }
        if let lo = inside.map({ leaf.offsets[$0] }).min(), let hi = inside.map({ leaf.offsets[$0] }).max(), hi - lo > 12 * mm {
            let a = inside.filter { leaf.offsets[$0] < lo + 8 * mm }.map { lines[leaf.lines[$0]].length }.max() ?? 0
            let b = inside.filter { leaf.offsets[$0] > hi - 8 * mm }.map { lines[leaf.lines[$0]].length }.max() ?? 0
            f.panel = min(1, min(a, b) / r)
        }

        var own = Set(inside.map { leaf.lines[$0] })
        // Short caps that close the ends of the panel belong to it too.
        for end in [hinge, tip] {
            for j in lineIndex.query(around: end, radius: thick * 1.3) where !own.contains(j) {
                let s = lines[j]
                guard s.length < thick * 1.3, Angle.betweenLines(s.angle, n.angle) < Angle.radians(8) else { continue }
                if abs((s.a - end).dot(n)) < thick * 1.2, abs((s.b - end).dot(n)) < thick * 1.2, abs((s.midpoint - end).dot(u)) < 40 * mm {
                    own.insert(j)
                }
            }
        }

        for j in sills(from: hinge, to: latch) where !own.contains(j) {
            own.insert(j)
            f.sill = 1
        }

        f.threshold = coverage(from: hinge, to: latch, offset: -60 * mm...60 * mm, angle: 3).share
        f.hingeJamb = jamb(at: hinge, ignoring: own)
        f.latchJamb = jamb(at: latch, ignoring: own)
        let line = (latch - hinge).unit
        f.wallAtLatch = wall(from: latch, along: line, ignoring: own)
        f.wallAtHinge = wall(from: hinge, along: line * -1, ignoring: own)

        for j in arcIndex.query(around: hinge, radius: r) where j != i {
            let other = arcs[j]
            if other.center.distance(to: hinge) < 0.05 * r, other.radius > 0.1 * r, abs(other.radius - r) > 0.03 * r { f.concentric += 1 }
        }

        // Lines through the middle of the swing area.
        let mid = (arc.point(at: 0.5) - hinge).angle
        let probe = [0.35, 0.6, 0.85].map { hinge + Point.polar(r * $0, mid) }
        let probes = zip(probe, probe.dropFirst()).map { Segment($0, $1) }
        var cut = Set<Int>()
        for p in probes {
            for j in lineIndex.query(Box([p.a, p.b])) where !own.contains(j) && !cut.contains(j) {
                if Self.cross(lines[j], p) { cut.insert(j) }
            }
        }
        f.clutter = Double(cut.count)

        let strokes = [arcStroke[i]] + own.sorted().map { lineStroke[$0] }
        return Swing(leaf: Leaf(hinge: hinge, latch: latch, tip: tip), radius: r, features: f, score: 0, arc: i, strokes: strokes)
    }

    /// The opening between the walls, which is what a frame has to fit.
    ///
    /// The leaf is drawn a little narrower than the hole it hangs in. Starting from each end of it, this looks for the
    /// face of the wall: a line square to the opening, crossing its axis, just outside the leaf.
    func opening(from a: Point, to b: Point, ignoring own: Set<Int>) -> Segment {
        let axis = (b - a).unit
        func face(_ p: Point, _ out: Point) -> Point {
            var faces: [Double] = []
            for i in lineIndex.query(Box([p + out * (-15 * mm), p + out * (175 * mm)]).insetBy(-260 * mm)) where !own.contains(i) {
                let s = lines[i]
                // The end of a thin wall is under twenty pixels long on a scan, too short for its angle to be known closely.
                guard s.length > 45 * mm, Angle.betweenLines(s.angle, axis.perpendicular.angle) < Angle.radians(traced && s.length < 350 * mm ? 10 : 4) else { continue }
                let t = (s.midpoint - p).dot(out), sides = [(s.a - p).cross(out), (s.b - p).cross(out)]
                // The face starts at the leaf's own line or within a wall's depth of it.
                guard t > -12 * mm, t < (traced ? 175 : 125) * mm, sides.min()! < 240 * mm, sides.max()! > -240 * mm, abs(s.midpoint.x - p.x) + abs(s.midpoint.y - p.y) < 420 * mm else { continue }
                faces.append(t)
            }
            guard let near = faces.min() else {
                // The end of a wall isn't always drawn, or traced. Its two sides still stop there, both at the same place.
                var starts: [Double] = []
                for i in lineIndex.query(Box([p + out * (-15 * mm), p + out * (125 * mm)]).insetBy(-260 * mm)) where !own.contains(i) {
                    let s = lines[i]
                    guard s.length > 180 * mm, Angle.betweenLines(s.angle, axis.angle) < Angle.radians(3), abs((s.midpoint - p).cross(out)) < 260 * mm else { continue }
                    let t = [(s.a - p).dot(out), (s.b - p).dot(out)].sorted()
                    if t[0] > -12 * mm, t[0] < 125 * mm { starts.append(t[0]) }
                }
                starts.sort()
                // Tracing rounds off a corner now and then, which stops one side short, so the nearer of the two is the face.
                for (a, b) in zip(starts, starts.dropFirst()) where b - a < 15 * mm { return p + out * a }
                return p
            }
            // Some plans draw the frame too: a small box between the leaf and the wall. The wall is its far side.
            let behind = faces.filter { $0 > near + 24 * mm && $0 < near + 95 * mm }.sorted()
            for t in behind {
                let from = p + out * near, to = p + out * t, depth = t - near
                let isFrame = lineIndex.query(Box([from, to]).insetBy(-260 * mm)).contains { i in
                    let s = lines[i]
                    // The short side of a frame is about six pixels on a scan, so nothing about it is known closely.
                    guard abs(s.length - depth) < (traced ? 16 : 8) * mm, Angle.betweenLines(s.angle, axis.angle) < Angle.radians(traced ? 18 : 4) else { return false }
                    return abs((s.midpoint - from).dot(out) - depth / 2) < (traced ? 13 : 6) * mm
                }
                if isFrame || (traced && isFlushFrame(p, out, near, t)) { return p + out * t }
            }
            return p + out * near
        }
        return Segment(face(a, axis * -1), face(b, axis))
    }

    /// A frame as deep as its wall has no sides of its own on a scan, because they lie on the faces of the wall. What shows is a line
    /// across the wall a frame's width back from its end, with both faces of the wall running on past it to the opening.
    private func isFlushFrame(_ p: Point, _ out: Point, _ near: Double, _ back: Double) -> Bool {
        let u = out.perpendicular
        return lineIndex.query(Box([p + out * back]).insetBy(-260 * mm)).contains { i in
            let s = lines[i]
            guard s.length > 60 * mm, s.length < 420 * mm, Angle.betweenLines(s.angle, u.angle) < Angle.radians(8), abs((s.midpoint - p).dot(out) - back) < 5 * mm else { return false }
            return [s.a, s.b].allSatisfy { end in
                lineIndex.query(around: end, radius: 16 * mm).contains { j in
                    let f = lines[j], t = [(f.a - p).dot(out), (f.b - p).dot(out)].sorted()
                    return j != i && Angle.betweenLines(f.angle, out.angle) < Angle.radians(3) && f.distance(to: end) < 16 * mm && t[0] < near + 14 * mm && t[1] > back + 60 * mm
                }
            }
        }
    }

    /// Lines parallel to an opening that reach from jamb to jamb, within the depth of a wall.
    func sills(from a: Point, to b: Point) -> [Int] {
        let gap = a.distance(to: b)
        guard gap > 0 else { return [] }
        let w = (b - a).unit, across = w.perpendicular, depth = 420 * mm
        let found = lineIndex.query(Box([a, b]).insetBy(-depth)).filter { j in
            let s = lines[j]
            guard s.length > 0.8 * gap, s.length < 1.25 * gap, Angle.betweenLines(s.angle, w.angle) < Angle.radians(3) else { return false }
            guard abs((s.midpoint - a).dot(across)) < depth else { return false }
            let t1 = (s.a - a).dot(w), t2 = (s.b - a).dot(w)
            return abs(min(t1, t2)) < 0.13 * gap && abs(max(t1, t2) - gap) < 0.13 * gap
        }
        // Three or more are stair treads or a window behind the door, not its sill.
        return found.count > 2 ? [] : found
    }

    /// The piece of drawing that this door belongs to: its own lines, whatever lies close to them, what lies close to that, and
    /// so on. Other doors count as wall, or a corridor would fall apart at every opening. Nil once it is larger than `most`.
    func piece(of d: Door, among doors: [Door], near: Double, most: Double, lines limit: Int = 400) -> Box? {
        var area = d.bounds, seen = Set<Int>(), passed = Set<Int>(), grew = true
        while grew {
            grew = false
            let reach = area.insetBy(-near)
            for i in lineIndex.query(reach) where !seen.contains(i) {
                let b = Box([lines[i].a, lines[i].b])
                guard b.intersects(reach) else { continue }
                seen.insert(i); area.add(b); grew = true
                if max(area.width, area.height) > most || seen.count > limit { return nil }
            }
            for (n, o) in doors.enumerated() where !passed.contains(n) && o.bounds.intersects(reach) { passed.insert(n); area.add(o.bounds); grew = true }
        }
        return max(area.width, area.height) > most ? nil : area
    }

    static func cross(_ s: Segment, _ t: Segment) -> Bool {
        let d1 = (s.b - s.a).cross(t.a - s.a), d2 = (s.b - s.a).cross(t.b - s.a)
        let d3 = (t.b - t.a).cross(s.a - t.a), d4 = (t.b - t.a).cross(s.b - t.a)
        return d1 * d2 < 0 && d3 * d4 < 0
    }
}
