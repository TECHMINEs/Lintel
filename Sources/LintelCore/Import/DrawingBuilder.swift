import Foundation

/// Collects raw marks from a file reader, then rebuilds the arcs that plotting broke up.
///
/// CAD programs draw a door swing as one arc. By the time it reaches a PDF that arc is usually one or two
/// Bézier curves, and often forty tiny straight lines. Door detection depends on getting the arc back.
public struct DrawingBuilder {
    typealias ArcPiece = (arc: Arc, layer: Int32, source: Int32)
    typealias LooseLine = (segment: Segment, layer: Int32, source: Int32)

    private struct Run {
        var points: [Point]
        var layer: Int32
        var sources: [Int32]   // one per segment
    }

    private var strokes: [Stroke] = []
    private var runs: [Run] = []
    private var bezierArcs: [ArcPiece] = []
    public var texts: [TextRun] = []
    public private(set) var layers: [String] = ["0"]
    private var layerIndex: [String: Int32] = ["0": 0]
    private var nextSource: Int32 = 0

    public init() {}

    public mutating func layer(_ name: String) -> Int32 {
        if let i = layerIndex[name] { return i }
        let i = Int32(layers.count)
        layers.append(name)
        layerIndex[name] = i
        return i
    }

    /// A fresh id for one element of the file.
    public mutating func newSource() -> Int32 {
        defer { nextSource += 1 }
        return nextSource
    }

    public mutating func line(_ a: Point, _ b: Point, layer: Int32 = 0, source: Int32) {
        guard a != b, Self.isReal(a), Self.isReal(b) else { return }
        if var last = runs.last, last.layer == layer, last.points.last == a {
            last.points.append(b)
            last.sources.append(source)
            runs[runs.count - 1] = last
        } else {
            runs.append(Run(points: [a, b], layer: layer, sources: [source]))
        }
    }

    static func isReal(_ p: Point) -> Bool { p.x.isFinite && p.y.isFinite && abs(p.x) < 1e15 && abs(p.y) < 1e15 }

    public mutating func arc(_ arc: Arc, layer: Int32 = 0, source: Int32) {
        guard arc.radius > 0, abs(arc.sweep) > 1e-6, arc.radius.isFinite, arc.start.isFinite, arc.sweep.isFinite, Self.isReal(arc.center) else { return }
        bezierArcs.append((arc, layer, source))
    }

    public mutating func curve(_ points: [Point], layer: Int32 = 0, source: Int32) {
        guard points.count > 1, points.allSatisfy(Self.isReal) else { return }
        strokes.append(Stroke(.curve(points), layer: layer, sources: [source]))
    }

    public mutating func bezier(_ p0: Point, _ p1: Point, _ p2: Point, _ p3: Point, layer: Int32 = 0, source: Int32) {
        func at(_ t: Double) -> Point {
            let u = 1 - t
            return p0 * (u * u * u) + p1 * (3 * u * u * t) + p2 * (3 * u * t * t) + p3 * (t * t * t)
        }
        let size = max(p0.distance(to: p3), p0.distance(to: p1), p2.distance(to: p3))
        guard size > 0 else { return }

        // A straight Bézier is just a line.
        let chord = Segment(p0, p3)
        if chord.length > 0, max(chord.distance(to: p1), chord.distance(to: p2)) < 1e-4 * size {
            line(p0, p3, layer: layer, source: source)
            return
        }
        let mid = at(0.5)
        if let (c, r) = Arc.circle(p0, mid, p3) {
            let off = [0.15, 0.3, 0.7, 0.85].map { abs(at($0).distance(to: c) - r) }.max()!
            if off < 0.004 * r {
                arc(.through(p0, mid, p3, center: c, radius: r), layer: layer, source: source)
                return
            }
        }
        curve((0...12).map { at(Double($0) / 12) }, layer: layer, source: source)
    }

    /// Runs the arc recovery and returns the finished drawing.
    public mutating func finish(bounds: Box? = nil, millimetresPerUnit: Double? = nil) -> Drawing {
        var arcs = bezierArcs
        var loose: [LooseLine] = []
        for run in runs { Self.split(run, arcs: &arcs, lines: &loose) }
        var lines: [LooseLine] = []
        for run in Self.chain(loose) { Self.split(run, arcs: &arcs, lines: &lines) }
        for l in lines { strokes.append(Stroke(.line(l.segment), layer: l.layer, sources: [l.source])) }

        strokes.append(contentsOf: Self.mergeArcs(arcs))
        let drawing = Drawing(strokes: strokes, texts: texts, layers: layers, bounds: bounds, millimetresPerUnit: millimetresPerUnit)
        strokes = []; runs = []; bezierArcs = []
        return drawing
    }

    // MARK: - Arcs from short lines

    /// Separates a run into the arcs it traces and the straight lines left over.
    private static func split(_ run: Run, arcs: inout [ArcPiece], lines: inout [LooseLine]) {
        func straight(_ range: Range<Int>) {
            for i in range { lines.append((Segment(run.points[i], run.points[i + 1]), run.layer, run.sources[i])) }
        }
        var i = 0
        for span in arcSpans(run.points) {
            straight(i..<span.range.lowerBound)
            // The first id carries the arc. The others follow as empty pieces, so no id is lost.
            for (k, id) in Set(run.sources[span.range]).sorted().enumerated() {
                var piece = span.arc
                if k > 0 { piece.sweep = 0 }
                arcs.append((piece, run.layer, id))
            }
            i = span.range.upperBound
        }
        straight(i..<(run.points.count - 1))
    }

    /// Finds stretches of a polyline that follow a circle. Ranges count segments, not points.
    static func arcSpans(_ p: [Point]) -> [(range: Range<Int>, arc: Arc)] {
        let n = p.count - 1
        guard n >= 4 else { return [] }
        var turn = [Double](repeating: 0, count: n)       // turn[i]: between segment i-1 and i
        var len = [Double](repeating: 0, count: n)
        for i in 0..<n { len[i] = p[i].distance(to: p[i + 1]) }
        for i in 1..<n { turn[i] = Angle.wrap((p[i + 1] - p[i]).angle - (p[i] - p[i - 1]).angle) }

        let least = Angle.radians(0.4), most = Angle.radians(24)
        var out: [(Range<Int>, Arc)] = []
        var i = 0
        while i < n - 3 {
            // Extend while the line keeps bending the same way by a small amount.
            var j = i + 1
            while j < n {
                let t = turn[j]
                guard abs(t) >= least, abs(t) <= most else { break }
                if j > i + 1, (t > 0) != (turn[i + 1] > 0) { break }
                let ratio = len[j] / max(len[j - 1], 1e-12)
                let edge = j == i + 1 || j == n - 1
                if !edge, ratio > 2.6 || ratio < 0.38 { break }
                j += 1
            }
            // Segments i..<j. Trim until a single circle fits.
            var end = j
            var best: (Range<Int>, Arc)?
            while end - i >= 4 {
                let pts = Array(p[i...end])
                if let fit = Arc.fitCircle(pts), fit.worst < 0.012 * fit.radius {
                    let arc = Arc.through(pts[0], pts[pts.count / 2], pts[pts.count - 1], center: fit.center, radius: fit.radius)
                    let closed = pts[0].distance(to: pts[pts.count - 1]) < 0.02 * fit.radius
                    let sweep = closed ? (turn[i + 1] > 0 ? 2 * Double.pi : -2 * .pi) : arc.sweep
                    if abs(sweep) > Angle.radians(18) {
                        best = (i..<end, Arc(center: fit.center, radius: fit.radius, start: arc.start, sweep: sweep))
                    }
                    break
                }
                end -= max(1, (end - i) / 8)
            }
            if let best {
                out.append(best)
                i = best.0.upperBound
            } else {
                i = max(i + 1, j - 1)
            }
        }
        return out
    }

    /// Joins loose lines end to end wherever exactly two meet, so arcs drawn as separate strokes can be found too.
    private static func chain(_ lines: [LooseLine]) -> [Run] {
        guard !lines.isEmpty else { return [] }
        var box = Box.empty
        for l in lines { box.add(l.segment.a); box.add(l.segment.b) }
        let tol = max(box.diagonal * 2e-6, 1e-9)
        struct Key: Hashable { var x: Int; var y: Int; var layer: Int32 }
        func key(_ p: Point, _ layer: Int32) -> Key {
            Key(x: Int(((p.x - box.minX) / tol / 4).rounded()), y: Int(((p.y - box.minY) / tol / 4).rounded()), layer: layer)
        }
        var ends: [Key: [Int32]] = [:]
        ends.reserveCapacity(lines.count * 2)
        for (i, l) in lines.enumerated() {
            ends[key(l.segment.a, l.layer), default: []].append(Int32(i))
            ends[key(l.segment.b, l.layer), default: []].append(Int32(i))
        }
        var used = [Bool](repeating: false, count: lines.count)
        func next(from p: Point, _ i: Int) -> (Int, Point)? {
            guard let here = ends[key(p, lines[i].layer)], here.count == 2 else { return nil }
            let j = Int(here[0]) == i ? Int(here[1]) : Int(here[0])
            guard j != i, !used[j] else { return nil }
            let s = lines[j].segment
            return (j, s.a.distance(to: p) <= s.b.distance(to: p) ? s.b : s.a)
        }
        var out: [Run] = []
        for i in lines.indices where !used[i] {
            used[i] = true
            var pts = [lines[i].segment.a, lines[i].segment.b]
            var ids = [lines[i].source]
            var cur = i
            while let (j, p) = next(from: pts[pts.count - 1], cur) {
                used[j] = true
                pts.append(p); ids.append(lines[j].source); cur = j
            }
            cur = i
            var headPts: [Point] = [], headIds: [Int32] = []
            while let (j, p) = next(from: headPts.last ?? pts[0], cur) {
                used[j] = true
                headPts.append(p); headIds.append(lines[j].source); cur = j
            }
            out.append(Run(points: headPts.reversed() + pts, layer: lines[i].layer, sources: headIds.reversed() + ids))
        }
        return out
    }

    // MARK: - Joining arc pieces

    /// Merges pieces of the same circle: the two halves of a Bézier swing, or the dashes of a dashed one.
    static func mergeArcs(_ input: [ArcPiece]) -> [Stroke] {
        struct Key: Hashable { var x: Int; var y: Int; var r: Int }
        var groups: [Key: [Int]] = [:]
        // Bucket by circle. The bucket scales with the radius, so check the neighbours too.
        func key(_ a: Arc) -> Key {
            let q = pow(2, (log2(a.radius) - 5).rounded())
            return Key(x: Int((a.center.x / q).rounded()), y: Int((a.center.y / q).rounded()), r: Int((log2(a.radius) * 12).rounded()))
        }
        var used = [Bool](repeating: false, count: input.count)
        for (i, item) in input.enumerated() { groups[key(item.arc), default: []].append(i) }

        var out: [Stroke] = []
        for i in input.indices where !used[i] {
            let seed = input[i].arc
            guard seed.sweep != 0 else { continue }
            let k = key(seed)
            var family: [Int] = []
            for dx in -1...1 { for dy in -1...1 { for dr in -1...1 {
                for j in groups[Key(x: k.x + dx, y: k.y + dy, r: k.r + dr)] ?? [] where !used[j] && input[j].layer == input[i].layer {
                    let a = input[j].arc
                    if a.center.distance(to: seed.center) < 0.02 * seed.radius, abs(a.radius - seed.radius) < 0.02 * seed.radius {
                        family.append(j)
                    }
                }
            } } }
            for j in family { used[j] = true }

            // Lay every piece on the circle, then join those with small gaps.
            var pieces: [(from: Double, to: Double, id: Int32)] = []
            for j in family {
                let a = input[j].arc
                let from = a.sweep >= 0 ? a.start : a.end
                let base = Angle.wrap(from) + .pi
                pieces.append((base, base + abs(a.sweep), input[j].source))
            }
            pieces.sort { $0.from < $1.from }
            let gap = Angle.radians(9)
            var joined: [(from: Double, to: Double, ink: Double, ids: [Int32])] = []
            for p in pieces {
                if var last = joined.last, p.from - last.to <= gap {
                    last.ink += max(0, p.to - max(last.to, p.from))
                    last.to = max(last.to, p.to)
                    last.ids.append(p.id)
                    joined[joined.count - 1] = last
                } else {
                    joined.append((p.from, p.to, p.to - p.from, [p.id]))
                }
            }
            // The last piece may run on into the first across ±180°.
            if joined.count > 1, let last = joined.last, joined[0].from + 2 * .pi - last.to <= gap {
                let first = joined.removeFirst()
                joined[joined.count - 1].to = max(last.to, first.to + 2 * .pi)
                joined[joined.count - 1].ink += first.ink
                joined[joined.count - 1].ids += first.ids
            }
            for j in joined where j.to > j.from {
                let sweep = min(j.to - j.from, 2 * .pi)
                let ids = Array(Set(j.ids)).sorted()
                out.append(Stroke(.arc(Arc(center: seed.center, radius: seed.radius, start: j.from - .pi, sweep: sweep)), layer: input[i].layer, sources: ids))
            }
        }
        return joinDashes(out)
    }

    /// Joins dashes that are too short to agree on a circle.
    ///
    /// A dash of four degrees is nearly straight, so its own centre is only roughly known, and the dashes of one swing can seem
    /// to belong to different circles. What is still in short pieces after the rule above is followed from dash to dash, and kept
    /// as one arc when a single circle runs through every end and middle.
    private static func joinDashes(_ all: [Stroke]) -> [Stroke] {
        var dashes: [(at: Int, arc: Arc)] = []
        for (i, s) in all.enumerated() { if case .arc(let a) = s.shape, abs(a.sweep) < Angle.radians(11) { dashes.append((i, a)) } }
        guard dashes.count >= 3, dashes.count < 20_000 else { return all }
        let index = SpatialIndex(boxes: dashes.map { Box([$0.arc.startPoint, $0.arc.endPoint]) })
        var spent = Set<Int>(), gone = Set<Int>(), whole: [Stroke] = []
        for n in dashes.indices where !spent.contains(n) {
            let first = dashes[n].arc, long = first.length, layer = all[dashes[n].at].layer
            var chain = [n]
            /// Follows the curve onwards from one end, turning the same way as it goes.
            func follow(from start: Point, heading: Point) -> [(dash: Int, near: Point, far: Point)] {
                var end = start, way = heading, out: [(dash: Int, near: Point, far: Point)] = []
                while out.count < 60 {
                    var best: (cost: Double, dash: Int, near: Point, far: Point)?
                    for m in index.query(around: end, radius: 1.6 * long) where !spent.contains(m) && m != n && !out.contains(where: { $0.dash == m }) {
                        let a = dashes[m].arc
                        guard all[dashes[m].at].layer == layer, a.length < 1.7 * long, a.length > 0.4 * long else { continue }
                        for (p, q) in [(a.startPoint, a.endPoint), (a.endPoint, a.startPoint)] {
                            let gap = p.distance(to: end)
                            guard gap < 1.6 * long, gap > 0, (p - end).unit.dot(way) > 0.97, (q - p).unit.dot((p - end).unit) > 0.97 else { continue }
                            if gap < best?.cost ?? .infinity { best = (gap, m, p, q) }
                        }
                    }
                    guard let best else { return out }
                    out.append((best.dash, best.near, best.far))
                    way = (best.far - best.near).unit; end = best.far
                }
                return out
            }
            let on = follow(from: first.endPoint, heading: (first.endPoint - first.startPoint).unit), back = follow(from: first.startPoint, heading: (first.startPoint - first.endPoint).unit)
            chain += on.map(\.dash) + back.map(\.dash)
            guard chain.count >= 3, Set(chain).count == chain.count else { continue }
            let points = chain.flatMap { m in [0, 0.5, 1].map { dashes[m].arc.point(at: $0) } }
            guard let fit = Arc.fitCircle(points), fit.worst < 0.003 * fit.radius, fit.radius < 60 * long else { continue }
            let arc = Arc.through(back.last?.far ?? first.startPoint, first.point(at: 0.5), on.last?.far ?? first.endPoint, center: fit.center, radius: fit.radius)
            guard abs(arc.sweep) > Angle.radians(16), abs(arc.sweep) < Angle.radians(200) else { continue }
            spent.formUnion(chain); gone.formUnion(chain.map { dashes[$0].at })
            whole.append(Stroke(.arc(arc.sweep < 0 ? Arc(center: arc.center, radius: arc.radius, start: arc.end, sweep: -arc.sweep) : arc), layer: layer, sources: Array(Set(chain.flatMap { all[dashes[$0].at].sources })).sorted()))
        }
        return gone.isEmpty ? all : all.enumerated().filter { !gone.contains($0.offset) }.map(\.element) + whole
    }
}
