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

    func panels(ignoring used: Set<Int>) -> [Panel] {
        var out: [Panel] = []
        for i in lines.indices where !used.contains(i) {
            // Point every line the same way first, so "one side only" below means the same side for both edges.
            let raw = lines[i], length = raw.length
            let s = raw.b.x - raw.a.x > 1e-6 * length || (abs(raw.b.x - raw.a.x) <= 1e-6 * length && raw.b.y > raw.a.y) ? raw : raw.reversed()
            guard length > 330 * mm, length < 2600 * mm else { continue }
            let u = s.direction, n = u.perpendicular
            var best: (offset: Double, j: Int)?
            for j in lineIndex.query(around: s.midpoint, radius: 95 * mm) where j != i && !used.contains(j) {
                let t = lines[j]
                guard abs(t.length - length) < max(45 * mm, 0.05 * length), Angle.betweenLines(t.angle, s.angle) < Angle.radians(1.5) else { continue }
                let offset = (t.midpoint - s.midpoint).dot(n), shift = abs((t.midpoint - s.midpoint).dot(u))
                // Look to one side only, so each rectangle is found once.
                guard offset > 8 * mm, offset < 90 * mm, shift < 30 * mm, offset < best?.offset ?? .infinity else { continue }
                best = (offset, j)
            }
            guard let (offset, j) = best else { continue }
            var caps: [Int] = []
            var closed = 0
            for end in [s.a, s.b] {
                let middle = end + n * (offset / 2)
                let cap = lineIndex.query(around: middle, radius: 14 * mm).first { k in
                    let c = lines[k]
                    return c.length > 0.7 * offset && c.length < 1.5 * offset && Angle.betweenLines(c.angle, n.angle) < Angle.radians(12) && c.midpoint.distance(to: middle) < 16 * mm
                }
                if let cap { caps.append(cap); closed += 1 }
            }
            out.append(Panel(axis: Segment(s.a + n * (offset / 2), s.b + n * (offset / 2)), thickness: offset, lines: [i, j] + caps, closed: closed))
        }
        return out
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
                // Side by side but fully overlapping is a cupboard or a double wall, not a run of leaves.
                if gap < 140 * mm, gap > -0.45 * short { parent[root(j)] = root(i) }
            }
        }
        var groups: [Int: [Int]] = [:]
        for i in found.indices { groups[root(i), default: []].append(i) }

        var doors: [Door] = []
        for members in groups.values.sorted(by: { $0[0] < $1[0] }) where members.count >= 2 && members.count <= 8 {
            let first = found[members[0]].axis, u = first.direction, n = u.perpendicular
            var lo = Double.infinity, hi = -Double.infinity, sides: [Double] = []
            for m in members {
                let a = found[m].axis
                for p in [a.a, a.b] { let t = (p - first.a).dot(u); lo = min(lo, t); hi = max(hi, t) }
                sides.append((a.midpoint - first.a).dot(n))
            }
            let mid = (sides.min()! + sides.max()!) / 2
            let opening = Segment(first.a + u * lo + n * mid, first.a + u * hi + n * mid)
            guard opening.length > 700 * mm, opening.length < 8000 * mm else { continue }
            let staggered = sides.max()! - sides.min()! > 12 * mm
            let lengths = members.map { found[$0].axis.length }
            if staggered {
                // Neighbouring leaves must run on different tracks.
                let order = members.indices.sorted { (found[members[$0]].axis.midpoint - first.a).dot(u) < (found[members[$1]].axis.midpoint - first.a).dot(u) }
                let steps = zip(order, order.dropFirst()).filter { abs(sides[$0] - sides[$1]) > 10 * mm }.count
                guard Double(steps) >= Double(members.count - 1) * 0.5, lengths.min()! > 0.6 * lengths.max()! else { continue }
            } else {
                // Panels in one line are lift doors when there are two short equal ones. Longer runs are curtain walling.
                guard members.count == 2, lengths.max()! < 1300 * mm, members.allSatisfy({ found[$0].closed > 0 }), lengths.min()! > 0.95 * lengths.max()! else { continue }
                let gap = opening.length - lengths[0] - lengths[1]
                guard gap > 8 * mm else { continue }
            }

            // Arrows and guide marks drawn along the leaves belong to the symbol.
            var own = Set(members.flatMap { found[$0].lines })
            let reach = (sides.max()! - sides.min()!) / 2 + 110 * mm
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
            let walls = (wall(from: opening.a, along: u * -1, ignoring: own) + wall(from: opening.b, along: u, ignoring: own)) / 2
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
