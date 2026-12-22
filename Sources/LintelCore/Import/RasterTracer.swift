import CoreGraphics
import Foundation

/// Turns a scanned plan back into lines and arcs, so the same door finder can read it.
///
/// Four steps: decide which pixels are ink, thin every stroke to one pixel, follow the strokes from junction
/// to junction, then replace each path with the straight lines and circles it was drawn from.
public struct RasterTracer {
    let width: Int
    let height: Int
    private var ink: [UInt8]

    /// The longest side worth tracing. Larger scans are reduced first.
    static let longest = 4200

    public init?(_ image: CGImage) {
        let k = min(1, Double(Self.longest) / Double(max(image.width, image.height)))
        let w = Int(Double(image.width) * k), h = Int(Double(image.height) * k)
        guard w > 40, h > 40 else { return nil }
        var grey = [UInt8](repeating: 255, count: w * h)
        let drawn = grey.withUnsafeMutableBytes { p -> Bool in
            guard let c = CGContext(data: p.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            c.setFillColor(gray: 1, alpha: 1)
            c.fill(CGRect(x: 0, y: 0, width: w, height: h))
            c.interpolationQuality = .high
            c.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard drawn else { return nil }
        width = w
        height = h
        ink = Self.threshold(grey, w, h)
    }

    // MARK: - Ink or paper

    /// Compares each pixel with the average around it, which copes with shadows and yellowed paper.
    private static func threshold(_ g: [UInt8], _ w: Int, _ h: Int) -> [UInt8] {
        // White lines on black read just as well once inverted.
        let mean = g.reduce(0) { $0 + Int($1) } / g.count
        let flip = mean < 110
        // Running totals. They wrap round on big scans, which is harmless: differences between them still come out right.
        var sum = [UInt32](repeating: 0, count: (w + 1) * (h + 1))
        for y in 0..<h {
            var row: UInt32 = 0
            for x in 0..<w {
                row &+= UInt32(flip ? 255 - g[y * w + x] : g[y * w + x])
                sum[(y + 1) * (w + 1) + x + 1] = sum[y * (w + 1) + x + 1] &+ row
            }
        }
        let r = max(12, max(w, h) / 90)
        var out = [UInt8](repeating: 0, count: w * h)
        out.withUnsafeMutableBufferPointer { out in
            sum.withUnsafeBufferPointer { sum in
                for y in 1..<(h - 1) {
                    let y0 = max(0, y - r), y1 = min(h, y + r + 1)
                    for x in 1..<(w - 1) {
                        let x0 = max(0, x - r), x1 = min(w, x + r + 1)
                        let total = Int(sum[y1 * (w + 1) + x1] &- sum[y0 * (w + 1) + x1] &- sum[y1 * (w + 1) + x0] &+ sum[y0 * (w + 1) + x0])
                        let area = (y1 - y0) * (x1 - x0), v = Int(flip ? 255 - g[y * w + x] : g[y * w + x])
                        // At least a tenth darker than its surroundings, and not nearly white.
                        if v * area * 100 < total * 88, v < 215 { out[y * w + x] = 1 }
                    }
                }
            }
        }
        return out
    }

    // MARK: - Thinning (Zhang and Suen, 1984)

    private static func thin(_ ink: inout [UInt8], _ w: Int, _ h: Int) {
        var live = ink.indices.filter { ink[$0] == 1 }
        var drop: [Int] = []
        let ring = [-w, -w + 1, 1, w + 1, w, w - 1, -1, -w - 1]      // clockwise from north
        ink.withUnsafeMutableBufferPointer { p in
            var changed = true
            while changed {
                changed = false
                for pass in 0..<2 {
                    drop.removeAll(keepingCapacity: true)
                    for i in live {
                        var n = 0, turns = 0
                        var last = p[i + ring[7]]
                        for k in 0..<8 {
                            let v = p[i + ring[k]]
                            n += Int(v)
                            if last == 0, v == 1 { turns += 1 }
                            last = v
                        }
                        guard n >= 2, n <= 6, turns == 1 else { continue }
                        let north = p[i - w], east = p[i + 1], south = p[i + w], west = p[i - 1]
                        if pass == 0 ? (north & east & south == 0 && east & south & west == 0) : (north & east & west == 0 && north & south & west == 0) { drop.append(i) }
                    }
                    for i in drop { p[i] = 0 }
                    if !drop.isEmpty {
                        changed = true
                        live.removeAll { p[$0] == 0 }
                    }
                }
            }
        }
    }

    // MARK: - Following strokes

    /// Paths between junctions and ends, as pixel positions with y pointing up.
    private static func paths(_ s: [UInt8], _ w: Int, _ h: Int) -> [[Point]] {
        let around = [1, -1, w, -w, w + 1, w - 1, -w + 1, -w - 1]       // straight neighbours first
        func neighbours(_ i: Int) -> [Int] { around.compactMap { s[i + $0] == 1 ? i + $0 : nil } }
        var degree = [UInt8](repeating: 0, count: s.count)
        let on = s.indices.filter { s[$0] == 1 }
        for i in on {
            // Count separate branches, not touching pixels, so a stair-step isn't mistaken for a junction.
            let ring = [-w, -w + 1, 1, w + 1, w, w - 1, -1, -w - 1].map { s[i + $0] }
            var turns = 0
            for k in 0..<8 where ring[k] == 0 && ring[(k + 1) % 8] == 1 { turns += 1 }
            degree[i] = UInt8(turns)
        }
        func place(_ i: Int) -> Point { Point(Double(i % w), Double(h - 1 - i / w)) }
        var seen = [Bool](repeating: false, count: s.count)
        var out: [[Point]] = []
        func follow(_ start: Int, _ first: Int) {
            var path = [start, first], prev = start, cur = first
            while degree[cur] == 2, !seen[cur] {
                seen[cur] = true
                guard let next = neighbours(cur).first(where: { n in n != prev && !seen[n] && !path.suffix(3).contains(n) }) else { break }
                path.append(next)
                prev = cur
                cur = next
            }
            if path.count >= 4 { out.append(path.map(place)) }
        }
        for i in on where degree[i] != 2 { for n in neighbours(i) where !seen[n] && (degree[n] == 2 || n > i) { follow(i, n) } }
        // Closed loops have no ends to start from.
        for i in on where degree[i] == 2 && !seen[i] { seen[i] = true; if let n = neighbours(i).first(where: { !seen[$0] }) { follow(i, n) } }
        return out
    }

    // MARK: - Lines and arcs

    /// Splits a path into straight pieces, keeping each within `slack` pixels of the ink.
    private static func corners(_ p: [Point], slack: Double) -> [Int] {
        var keep = [0, p.count - 1], stack = [(0, p.count - 1)]
        while let (a, b) = stack.popLast() {
            guard b - a > 1 else { continue }
            let s = Segment(p[a], p[b])
            var worst = slack, at = -1
            for i in (a + 1)..<b {
                let d = s.length > 0 ? s.distance(to: p[i]) : p[i].distance(to: p[a])
                if d > worst { worst = d; at = i }
            }
            if at > 0 { keep.append(at); stack.append((a, at)); stack.append((at, b)) }
        }
        return keep.sorted()
    }

    public struct Traced { public var lines: [Segment]; public var arcs: [Arc] }

    public func trace() -> Traced {
        var s = ink
        Self.thin(&s, width, height)
        let paths = Self.paths(s, width, height)

        var straight: [Segment] = []
        var seeds: [[Point]] = []
        for p in paths {
            let c = Self.corners(p, slack: 1.6)
            for (a, b) in zip(c, c.dropFirst()) { straight.append(Segment(p[a], p[b])) }
            // Runs of short pieces that keep turning the same way are where an arc may be.
            if c.count >= 3 {
                var i = 0
                while i < c.count - 2 {
                    var j = i + 1, way = 0.0
                    while j < c.count - 1 {
                        let t = Angle.wrap((p[c[j + 1]] - p[c[j]]).angle - (p[c[j]] - p[c[j - 1]]).angle)
                        if abs(t) > Angle.radians(48) || t == 0 || (way != 0 && (t > 0) != (way > 0)) { break }
                        way = t
                        j += 1
                    }
                    if j > i + 1, c[j] - c[i] >= 14 { seeds.append(Array(p[c[i]...c[j]])) }
                    i = max(j, i + 1)
                }
            }
        }
        let arcs = Self.arcs(from: seeds, leaves: Self.mend(straight), skeleton: s, width, height)

        // Drop the straight pieces that an arc already explains, and mend lines cut by crossings.
        let index = SpatialIndex(boxes: arcs.map { Stroke(.arc($0)).bounds.insetBy(-3) })
        let rest = straight.filter { l in
            !index.query(around: l.midpoint, radius: 1).contains { k in
                let a = arcs[k]
                return l.length < a.radius * 0.75 && [l.a, l.midpoint, l.b].allSatisfy { q in
                    guard abs(q.distance(to: a.center) - a.radius) < 2.6 else { return false }
                    let t = Angle.wrap((q - a.center).angle - a.start)
                    return (t >= 0 ? t : t + 2 * .pi) < a.sweep + 0.12
                }
            }
        }
        let lines = Self.mend(rest)
        return Traced(lines: lines, arcs: Self.settle(arcs, on: lines))
    }

    /// Finds arcs two ways: by trying every straight line as a door leaf, then by growing each curved piece round its circle.
    private static func arcs(from seeds: [[Point]], leaves: [Segment], skeleton s: [UInt8], _ w: Int, _ h: Int) -> [Arc] {
        func isInk(_ q: Point, _ reach: Int = 1) -> Bool {
            let x = Int(q.x.rounded()), y = h - 1 - Int(q.y.rounded())
            guard x > reach, y > reach, x < w - reach - 1, y < h - reach - 1 else { return false }
            for dy in -reach...reach { for dx in -reach...reach where s[(y + dy) * w + x + dx] == 1 { return true } }
            return false
        }
        var out: [Arc] = []

        // A leaf's tip sweeps a circle round its hinge. If ink follows that circle, this is a swing, however many
        // lines cross it on the way.
        for l in leaves where l.length > 22 && l.length < Double(max(w, h)) / 5 {
            for (end, tip) in [(l.a, l.b), (l.b, l.a)] {
                let at = (tip - end).angle
                // The line may stop at the face of the wall, short of the hinge, or run on through the wall behind it.
                let radii = stride(from: l.length * 0.88 - 1, through: l.length * 1.15 + 3, by: 1)
                for way in [1.0, -1.0] {
                    var best: (sweep: Double, radius: Double)?
                    for r in radii {
                        let hinge = tip - .polar(r, at), step = 0.9 / r, gap = max(3 / r, Angle.radians(2.5))
                        // Three quick looks rule out nearly every line.
                        let quick = [0.2, 0.32, 0.44].reduce(0) { $0 + (isInk(hinge + .polar(r, at + way * $1)) ? 1 : 0) }
                        guard quick >= 2 else { continue }
                        // Skip the first few degrees, where the end of the panel would count as arc.
                        var a = Angle.radians(6), last = a, hits = 0.0, tried = 0.0
                        while a < Angle.radians(100), a - last <= gap {
                            tried += 1
                            // Where two leaves meet, their arcs run together and the thinned ink sits a little off both circles.
                            if isInk(hinge + .polar(r, at + way * a), a > 0.7 ? 2 : 1) { last = a; hits += 1 }
                            a += step
                        }
                        // Equal sweeps go to the radius nearest the line's own length.
                        if last > (best?.sweep ?? 0) + 0.02, hits > 0.9 * tried { best = (last, r) }
                    }
                    guard var best, best.sweep > Angle.radians(30) else { continue }
                    let hinge = tip - .polar(best.radius, at)
                    // A smudge or a crossing can stop the trail early. If the rest of the quarter turn is mostly there too, take it.
                    if best.sweep < Angle.radians(84) {
                        var hits = 0.0, tried = 0.0
                        for a in stride(from: best.sweep, through: .pi / 2, by: 1 / best.radius) { tried += 1; if isInk(hinge + .polar(best.radius, at + way * a), 2) { hits += 1 } }
                        if hits > 0.7 * tried { best.sweep = .pi / 2 }
                    }
                    // Ink on the circle but not beside it. In dense hatching there is ink everywhere, which proves nothing.
                    var beside = 0.0, tried = 0.0
                    for a in stride(from: 0.12, through: best.sweep, by: 2.5 / best.radius) {
                        for d in [-5.0, 5] { tried += 1; if isInk(hinge + .polar(best.radius + d, at + way * a)) { beside += 1 } }
                    }
                    guard beside < 0.42 * tried else { continue }
                    let arc = Arc(center: hinge, radius: best.radius, start: way > 0 ? at : at - best.sweep, sweep: best.sweep)
                    // Measure the circle itself, since the drawn leaf may stop a little short.
                    var pts: [Point] = []
                    for t in stride(from: 0.08, through: 0.96, by: 1 / (best.radius * best.sweep)) {
                        let q = arc.point(at: t), x = Int(q.x.rounded()), y = h - 1 - Int(q.y.rounded())
                        var near: (Double, Point)?
                        for dy in -2...2 { for dx in -2...2 where x + dx > 0 && y + dy > 0 && x + dx < w && y + dy < h && s[(y + dy) * w + x + dx] == 1 {
                            let p = Point(Double(x + dx), Double(h - 1 - y - dy)), e = p.distance(to: q)
                            if e < near?.0 ?? 2.3 { near = (e, p) }
                        } }
                        if let near { pts.append(near.1) }
                    }
                    guard let fit = steadyCircle(pts), fit.center.distance(to: hinge) < 0.1 * best.radius + 2, abs(fit.radius - best.radius) < 0.08 * best.radius + 2, fit.worst < 2.6 else { continue }
                    // Now that the circle is known exactly, follow it again to see how far the swing really goes.
                    let from = (tip - fit.center).angle
                    var a = Angle.radians(5), last = a
                    while a < Angle.radians(97), a - last <= max(4 / fit.radius, Angle.radians(3)) {
                        if isInk(fit.center + .polar(fit.radius, from + way * a), a > 0.7 ? 2 : 1) { last = a }
                        a += 0.9 / fit.radius
                    }
                    let turn = max(last, best.sweep)
                    let found = Arc(center: fit.center, radius: fit.radius, start: way > 0 ? from : from - turn, sweep: turn)
                    if !out.contains(where: { same($0, found) }) { out.append(found) }
                }
            }
        }
        func same(_ o: Arc, _ arc: Arc) -> Bool {
            o.center.distance(to: arc.center) < max(3, 0.08 * arc.radius) && abs(o.radius - arc.radius) < max(2.5, 0.07 * arc.radius) && abs(Angle.wrap(o.start + o.sweep / 2 - arc.start - arc.sweep / 2)) < (o.sweep + arc.sweep) / 2
        }
        func covered(_ p: Point) -> Bool {
            out.contains { o in
                guard abs(p.distance(to: o.center) - o.radius) < 2.6 else { return false }
                let t = Angle.wrap((p - o.center).angle - o.start)
                return (t >= -0.08 ? t : t + 2 * .pi) < o.sweep + 0.08
            }
        }

        for seed in seeds.sorted(by: { $0.count > $1.count }) {
            if covered(seed[seed.count / 4]), covered(seed[seed.count / 2]), covered(seed[seed.count * 3 / 4]) { continue }
            guard var fit = Arc.fitCircle(seed), fit.radius > 9, fit.radius < Double(max(w, h)) / 3, fit.worst < max(1.7, 0.02 * fit.radius) else { continue }
            var arc = Arc.through(seed[0], seed[seed.count / 2], seed[seed.count - 1], center: fit.center, radius: fit.radius)
            guard abs(arc.sweep) > Angle.radians(13) else { continue }
            // A short piece gives a rough circle, so grow a little at a time and refit after each step.
            for _ in 0..<6 {
                let before = abs(arc.sweep)
                let r = fit.radius, step = 0.8 / r, gap = max(3.5 / r, Angle.radians(3))
                func reach(_ from: Double, _ way: Double) -> Double {
                    var a = from, last = from
                    while abs(a - from) < min(2 * .pi, before * 0.95 + 0.1), abs(a - last) <= gap {
                        a += way * step
                        if isInk(fit.center + .polar(r, a)) { last = a }
                    }
                    return last
                }
                let mid = arc.start + arc.sweep / 2
                let hi = reach(mid, 1), lo = reach(mid, -1)
                var pts: [Point] = []
                for a in stride(from: lo, through: hi, by: 1 / r) {
                    // The nearest ink to the circle at this angle.
                    for d in [0.0, -0.7, 0.7, -1.4, 1.4] {
                        let q = fit.center + .polar(r + d, a), x = Int(q.x.rounded()), y = h - 1 - Int(q.y.rounded())
                        if x > 0, y > 0, x < w - 1, y < h - 1, s[y * w + x] == 1 { pts.append(Point(Double(x), Double(h - 1 - y))); break }
                    }
                }
                guard pts.count > 8, let better = Arc.fitCircle(pts), abs(better.radius - r) < 0.2 * r else { break }
                fit = better
                arc = Arc(center: fit.center, radius: fit.radius, start: lo, sweep: min(hi - lo, 2 * .pi))
                if arc.sweep < before * 1.03 { break }
            }
            if arc.sweep < 0 { arc = Arc(center: arc.center, radius: arc.radius, start: arc.end, sweep: -arc.sweep) }
            if !out.contains(where: { same($0, arc) }), arc.sweep > Angle.radians(13) { out.append(arc) }
        }
        return out
    }

    /// A circle through most of the points, leaving out the few that belong to something else.
    private static func steadyCircle(_ pts: [Point]) -> (center: Point, radius: Double, worst: Double)? {
        guard var fit = Arc.fitCircle(pts) else { return nil }
        var kept = pts
        for limit in [2.4, 1.6] where fit.worst > limit {
            kept = kept.filter { abs($0.distance(to: fit.center) - fit.radius) < limit }
            guard Double(kept.count) > 0.75 * Double(pts.count), let next = Arc.fitCircle(kept) else { return nil }
            fit = next
        }
        return fit
    }

    /// Puts the ends of each arc back where they belong.
    ///
    /// An arc that meets a wall runs on along it for a few degrees before the ink visibly leaves the circle. A line from
    /// the centre that stops on the circle is almost certainly the leaf, so the arc is ended there. What is left is
    /// then squared up if it is nearly a quarter turn, which is as finely as a scan can be read.
    private static func settle(_ arcs: [Arc], on lines: [Segment]) -> [Arc] {
        let index = SpatialIndex(boxes: lines.map { Box([$0.a, $0.b]) })
        let quarter = Double.pi / 2, reach = Angle.radians(15)
        return arcs.map { arc in
            guard arc.sweep > Angle.radians(22), arc.sweep < Angle.radians(125) else { return arc }
            var start = arc.start, end = arc.start + arc.sweep, fixed = [false, false]
            for (n, a) in [start, end].enumerated() {
                let tip = arc.center + .polar(arc.radius, a)
                var best = reach
                for i in index.query(around: tip, radius: arc.radius * 0.28 + 4) {
                    let l = lines[i]
                    guard l.length > 0.55 * arc.radius, l.lineDistance(to: arc.center) < 0.07 * arc.radius + 2 else { continue }
                    for (far, near) in [(l.a, l.b), (l.b, l.a)] where abs(far.distance(to: arc.center) - arc.radius) < 0.05 * arc.radius + 3 && near.distance(to: arc.center) < 0.5 * arc.radius {
                        let off = Angle.wrap((far - arc.center).angle - a)
                        if abs(off) < abs(best) { best = off; fixed[n] = true; if n == 0 { start = a + off } else { end = a + off } }
                    }
                }
            }
            let sweep = end - start
            if abs(sweep - quarter) < Angle.radians(13) {
                if fixed[0], !fixed[1] { end = start + quarter } else if fixed[1], !fixed[0] { start = end - quarter }
                else if !fixed[0] { let mid = (start + end) / 2; start = mid - quarter / 2; end = mid + quarter / 2 }
            }
            return Arc(center: arc.center, radius: arc.radius, start: start, sweep: max(0.05, end - start))
        }
    }

    /// Joins pieces of one straight line that were cut where something crossed it.
    private static func mend(_ input: [Segment]) -> [Segment] {
        var lines = input.filter { $0.length >= 2.5 }.sorted { $0.length > $1.length }
        let index = SpatialIndex(boxes: lines.map { Box([$0.a, $0.b]).insetBy(-4) })
        var gone = [Bool](repeating: false, count: lines.count)
        for i in lines.indices where !gone[i] && lines[i].length > 7 {
            var grew = true
            while grew {
                grew = false
                let l = lines[i], u = l.direction
                for end in [l.a, l.b] {
                    for j in index.query(around: end, radius: 5) where j != i && !gone[j] {
                        let m = lines[j]
                        // Short stubs have no reliable angle, so ask only that they stay on the line.
                        guard l.lineDistance(to: m.a) < 1.8, l.lineDistance(to: m.b) < 1.8, m.length < 7 || Angle.betweenLines(m.angle, l.angle) < Angle.radians(4) else { continue }
                        let t = [l.a, l.b, m.a, m.b].map { ($0 - l.a).dot(u) }
                        let gap = max(min(t[2], t[3]) - l.length, -max(t[2], t[3]))
                        guard gap < 5 else { continue }
                        lines[i] = Segment(l.a + u * t.min()!, l.a + u * t.max()!)
                        gone[j] = true
                        grew = true
                        break
                    }
                    if grew { break }
                }
            }
        }
        return lines.indices.filter { !gone[$0] }.map { lines[$0] }
    }
}
