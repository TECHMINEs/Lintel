import Foundation

/// Finds doors drawn as thin panels that slide past each other, and lift doors, which meet end to end.
extension SwingFinder {
    /// A thin closed rectangle seen from above: one sliding leaf.
    struct Panel {
        var axis: Segment
        var thickness: Double
        var lines: [Int]
        /// How many of the two ends are drawn closed.
        var closed: Int
    }

    /// On a scan, the edge of a leaf that lies flush with the wall becomes one line with it. These are such lines, cut where the end
    /// of a wall or of a leaf stops against them, each with the line that it came from.
    private func pieces(ignoring used: Set<Int>) -> [(Segment, Int)] {
        var out: [(Segment, Int)] = []
        for i in lines.indices where !used.contains(i) && lines[i].length > 500 * mm {
            let l = lines[i], u = l.direction
            var cuts = [0, l.length]
            for j in lineIndex.query(Box([l.a, l.b]).insetBy(-20 * mm)) where j != i && lines[j].length < 420 * mm && lines[j].length > 22 * mm && Angle.betweenLines(lines[j].angle, u.perpendicular.angle) < Angle.radians(18) {
                for end in [lines[j].a, lines[j].b] where l.lineDistance(to: end) < 20 * mm {
                    let t = (end - l.a).dot(u)
                    if t > 40 * mm, t < l.length - 40 * mm { cuts.append(t) }
                }
            }
            guard cuts.count > 2 else { continue }
            cuts.sort()
            for (a, b) in zip(cuts, cuts.dropFirst()) where b - a > 330 * mm && b - a < 2600 * mm { out.append((Segment(l.a + u * a, l.a + u * b), i)) }
        }
        return out
    }

    func panels(ignoring used: Set<Int>) -> [Panel] {
        var out: [Panel] = []
        for (raw, i) in lines.indices.lazy.filter({ !used.contains($0) }).map({ (lines[$0], $0) }) + (traced ? pieces(ignoring: used) : []) {
            // Point every line the same way first, so "one side only" below means the same side for both edges.
            let length = raw.length, whole = length == lines[i].length
            let s = raw.b.x - raw.a.x > 1e-6 * length || (abs(raw.b.x - raw.a.x) <= 1e-6 * length && raw.b.y > raw.a.y) ? raw : raw.reversed()
            guard length > 330 * mm, length < 2600 * mm else { continue }
            let u = s.direction, n = u.perpendicular
            var best: (offset: Double, j: Int)?
            for j in lineIndex.query(around: s.midpoint, radius: 95 * mm) where j != i && !used.contains(j) {
                let t = lines[j]
                // On a scan the inner edges of two leaves, a few millimetres apart, run together into one line as long as the whole
                // opening. Then a leaf is a short line with a longer one along all of it, on whichever side that is.
                if traced, t.length > length + max(45 * mm, 0.05 * length), t.length < 9000 * mm, Angle.betweenLines(t.angle, s.angle) < Angle.radians(2.5) {
                    let offset = (s.midpoint - t.a).cross(t.direction) * (u.dot(t.direction) >= 0 ? 1 : -1), ends = [s.a, s.b].map { ($0 - t.a).dot(t.direction) }
                    guard abs(offset) > 14 * mm, abs(offset) < 75 * mm, ends.min()! > -40 * mm, ends.max()! < t.length + 40 * mm, abs(offset) < abs(best?.offset ?? .infinity) else { continue }
                    best = (offset, j)
                    continue
                }
                guard abs(t.length - length) < max(45 * mm, 0.05 * length), Angle.betweenLines(t.angle, s.angle) < Angle.radians(1.5) else { continue }
                let offset = (t.midpoint - s.midpoint).dot(n), shift = abs((t.midpoint - s.midpoint).dot(u))
                // Look to one side only, so each rectangle is found once.
                guard offset > 8 * mm, offset < 90 * mm, shift < 30 * mm, offset < abs(best?.offset ?? .infinity) else { continue }
                best = (offset, j)
            }
            guard let (offset, j) = best else { continue }
            var caps: [Int] = []
            var closed = 0, wall = 0
            for end in [s.a, s.b] {
                let middle = end + n * (offset / 2), wide = abs(offset)
                let cap = lineIndex.query(around: middle, radius: 14 * mm).first { k in
                    let c = lines[k]
                    return c.length > 0.7 * wide && c.length < 1.5 * wide && Angle.betweenLines(c.angle, n.angle) < Angle.radians(12) && c.midpoint.distance(to: middle) < 16 * mm
                }
                // The end of a leaf is five or six pixels long on a scan, and is often swallowed by the jamb it stands against.
                if let cap { caps.append(cap); closed += 1 } else if traced, jamb(at: middle, ignoring: [i, j]) > 0.5 {
                    closed += 1
                    // The end of a wall is a good deal wider than a leaf is thick.
                    if lineIndex.query(around: middle, radius: 22 * mm).contains(where: { let c = lines[$0]; return c.length > 1.9 * wide && c.length < 500 * mm && Angle.betweenLines(c.angle, n.angle) < Angle.radians(8) && c.distance(to: middle) < 22 * mm }) { wall += 1 }
                }
            }
            // Glass runs from wall to wall. A leaf has an end of its own, away from the wall.
            if wall == 2 { continue }
            // The cut lines come last, and only count where nothing was found without cutting.
            let axis = Segment(s.a + n * (offset / 2), s.b + n * (offset / 2))
            if !whole, out.contains(where: { o in
                Angle.betweenLines(o.axis.angle, axis.angle) < Angle.radians(3) && abs((o.axis.midpoint - axis.midpoint).dot(n)) < 14 * mm
                    && min((o.axis.a - s.a).dot(u), (o.axis.b - s.a).dot(u)) < length - 60 * mm && max((o.axis.a - s.a).dot(u), (o.axis.b - s.a).dot(u)) > 60 * mm
            }) { continue }
            // A line that goes on as a wall doesn't belong to the leaf.
            out.append(Panel(axis: axis, thickness: abs(offset), lines: (whole ? [i, j] : [j]) + caps, closed: closed))
        }
        return out
    }

    /// A line parallel to these panels, about as long, from 350 to 750 mm behind them, joined to them by a side.
    private func isCupboard(_ o: Segment, _ n: Point) -> Bool {
        let u = o.direction
        return lineIndex.query(Box([o.a, o.b]).insetBy(-780 * mm)).contains { i in
            let l = lines[i], away = (l.midpoint - o.midpoint).dot(n)
            guard abs(away) > 350 * mm, abs(away) < 750 * mm, abs(l.length - o.length) < 0.12 * o.length + 60 * mm, Angle.betweenLines(l.angle, u.angle) < Angle.radians(2), abs((l.midpoint - o.midpoint).dot(u)) < 0.08 * o.length + 40 * mm else { return false }
            return [l.a, l.b].contains { end in
                lineIndex.query(around: end, radius: 20 * mm).contains { j in let s = lines[j]; return Angle.betweenLines(s.angle, n.angle) < Angle.radians(3) && s.length > 0.6 * abs(away) && s.length < 1.6 * abs(away) }
            }
        }
    }

    func slidingDoors(ignoring used: Set<Int>, drawing: Drawing) -> [Door] {
        let found = panels(ignoring: used)
        guard found.count > 1 else { return [] }
        let index = SpatialIndex(boxes: found.map { Box([$0.axis.a, $0.axis.b]) })
        var parent = Array(found.indices)
        func root(_ i: Int) -> Int { var i = i; while parent[i] != i { i = parent[i] }; return i }
        for i in found.indices {
            let p = found[i], u = p.axis.direction, n = u.perpendicular
            for j in index.query(Box([p.axis.a, p.axis.b]).insetBy(-150 * mm)) where j > i {
                let q = found[j]
                guard Angle.betweenLines(p.axis.angle, q.axis.angle) < Angle.radians(1.5) else { continue }
                let aside = abs((q.axis.midpoint - p.axis.midpoint).dot(n))
                guard aside < 130 * mm else { continue }
                let t = [q.axis.a, q.axis.b].map { ($0 - p.axis.a).dot(u) }
                let gap = max(t.min()! - p.axis.length, -t.max()!)
                let short = min(p.axis.length, q.axis.length)
                // Side by side but fully overlapping is a cupboard or a double wall, not a run of leaves. An arrow drawn over a leaf can
                // hide the end of it on a scan, so leaves on two tracks may seem to stand a little further apart.
                if gap < (traced && aside > 25 * mm ? max(140 * mm, 0.28 * short) : 140 * mm), gap > -0.45 * short { parent[root(j)] = root(i) }
            }
        }
        var groups: [Int: [Int]] = [:]
        for i in found.indices { groups[root(i), default: []].append(i) }

        var doors: [Door] = []
        for members in groups.values.sorted(by: { $0[0] < $1[0] }) where members.count >= 2 && members.count <= 8 {
            let first = found[members[0]].axis, u = first.direction, n = u.perpendicular
            var lo = Double.infinity, hi = -Double.infinity, tracks: [Double] = []
            for m in members {
                let a = found[m].axis
                for p in [a.a, a.b] { let t = (p - first.a).dot(u); lo = min(lo, t); hi = max(hi, t) }
                tracks.append((a.midpoint - first.a).dot(n))
            }
            // The leaves of a door follow one another. Panes that stand side by side, two and two, are a window with a bar across it.
            let spans = members.map { m in [found[m].axis.a, found[m].axis.b].map { ($0 - first.a).dot(u) }.sorted() }
            if spans.indices.contains(where: { i in spans.indices.contains { j in
                j > i && min(spans[i][1], spans[j][1]) - max(spans[i][0], spans[j][0]) > 0.55 * min(spans[i][1] - spans[i][0], spans[j][1] - spans[j][0])
            } }) { continue }
            let mid = (tracks.min()! + tracks.max()!) / 2
            let opening = Segment(first.a + u * lo + n * mid, first.a + u * hi + n * mid)
            guard opening.length > 700 * mm, opening.length < 8000 * mm else { continue }
            let staggered = tracks.max()! - tracks.min()! > 12 * mm
            let lengths = members.map { found[$0].axis.length }
            if staggered {
                // Neighbouring leaves must run on different tracks.
                let order = members.indices.sorted { (found[members[$0]].axis.midpoint - first.a).dot(u) < (found[members[$1]].axis.midpoint - first.a).dot(u) }
                let steps = zip(order, order.dropFirst()).filter { abs(tracks[$0] - tracks[$1]) > 10 * mm }.count
                guard Double(steps) >= Double(members.count - 1) * 0.5, lengths.min()! > 0.6 * lengths.max()! else { continue }
            } else {
                // Panels in one line are lift doors when there are two short equal ones. Longer runs are curtain walling.
                guard members.count == 2, lengths.max()! < 1300 * mm, members.allSatisfy({ found[$0].closed > 0 }), lengths.min()! > 0.95 * lengths.max()! else { continue }
                let gap = opening.length - lengths[0] - lengths[1]
                guard gap > 8 * mm else { continue }
            }

            // Arrows and guide marks drawn along the leaves belong to the symbol.
            var own = Set(members.flatMap { found[$0].lines })
            let reach = (tracks.max()! - tracks.min()!) / 2 + 110 * mm
            for j in lineIndex.query(Box([opening.a, opening.b]).insetBy(-reach)) where !own.contains(j) && !used.contains(j) {
                let s = lines[j]
                let inside = [s.a, s.b].allSatisfy { p in
                    let t = (p - opening.a).dot(u)
                    return t > 0.02 * opening.length && t < 0.98 * opening.length && abs((p - opening.a).dot(n)) < reach
                }
                if inside, s.length < 0.5 * opening.length, Angle.betweenLines(s.angle, u.angle) < Angle.radians(35) { own.insert(j) }
            }
            own.formUnion(sills(from: opening.a, to: opening.b))

            let jambs = (jamb(at: opening.a, ignoring: own) + jamb(at: opening.b, ignoring: own)) / 2
            let sides = [wall(from: opening.a, along: u * -1, ignoring: own), wall(from: opening.b, along: u, ignoring: own)], walls = (sides[0] + sides[1]) / 2
            // Fronts of a wardrobe slide too. Behind them is a back as long as they are, at the depth of a cupboard, and
            // no wall in line on one side at least.
            if sides.min()! < 0.4, isCupboard(opening, n) { continue }
            // Closed ends make a leaf; open ones may be the lines of a window.
            let closed = Double(members.reduce(0) { $0 + found[$1].closed }) / Double(2 * members.count)
            let extras = own.count - members.reduce(0) { $0 + found[$1].lines.count }
            guard closed >= 0.5 else { continue }
            let confidence = min(0.97, 0.12 + 0.4 * closed + 0.18 * jambs + 0.24 * walls + (extras > 0 ? 0.1 : 0))
            doors.append(Door(
                id: 0, kind: staggered ? .sliding : .lift,
                leaves: members.map { Leaf(hinge: found[$0].axis.a, latch: found[$0].axis.b, tip: found[$0].axis.b) },
                opening: opening, confidence: confidence,
                evidence: [
                    .init(staggered ? "\(members.count) thin panels that slide past each other" : "\(members.count) thin panels that meet end to end", true),
                    jambs > 0.6 ? .init("Jambs on both sides", true) : .init("A jamb is missing", false),
                    walls > 0.5 ? .init("Sits in line with a wall", true) : .init("No wall in line with it", false),
                ],
                sources: DoorDetector.sources(own.map { lineStroke[$0] }, drawing)
            ))
        }
        return doors
    }
}
