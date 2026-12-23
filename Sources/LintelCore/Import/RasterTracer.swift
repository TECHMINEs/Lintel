import CoreGraphics
import Foundation

/// Turns a scanned plan back into lines and arcs, so the same door finder can read it.
///
/// Four steps: decide which pixels are ink, thin every stroke to one pixel, follow the strokes from junction
/// to junction, then replace each path with the straight lines and circles it was drawn from.
public struct RasterTracer {
    let width: Int
    let height: Int
    /// 1 where there is ink, row by row from the top.
    private(set) var ink: [UInt8]
    /// The widest gap that is narrower than the pen, in pixels.
    private let slit: Int

    /// The longest side that is traced, and the most pixels. Larger scans are reduced first.
    ///
    /// A long building on one sheet needs the size: at 4,200 pixels a door in it is 70 wide, and one in ten was missed.
    static let longest = 9000
    static let most = 36_000_000.0

    public init?(_ image: CGImage) {
        guard image.width > 40, image.height > 40 else { return nil }
        let long = Double(max(image.width, image.height)), most = min(Double(Self.longest) / long, (Self.most / (Double(image.width) * Double(image.height))).squareRoot())
        guard var read = Self.look(at: image, min(1, most)) else { return nil }
        // Everything after this works in pixels, and works when a thin line is two to five of them wide. A finer one is doubled:
        // that adds nothing that wasn't there, but a curve of thirty pixels then has room to be a curve. A bolder one is reduced.
        let pen = Self.pen(read.ink, read.w, read.h) ?? (long < 2100 ? 1 : 3), k = pen < 1.9 || (pen < 2.5 && long < 1500) ? 2 : pen > 5.5 ? 4 / pen : 1
        if k != 1, let again = Self.look(at: image, min(min(1, most) * k, most)) { read = again }
        (width, height, ink) = (read.w, read.h, read.ink)
        slit = Int((pen * k * 0.9).rounded(.down))
    }

    /// The same picture with lines that nearly touch taken as one, or nil when there are next to none.
    func bolder() -> RasterTracer? {
        var b = self
        let filled = Self.closeSlits(&b.ink, width, height, slit)
        return filled * 400 > ink.reduce(0) { $0 + Int($1) } ? b : nil
    }

    /// Fills gaps in the ink that are narrower than the pen itself.
    ///
    /// A leaf drawn as two lines lies three pixels apart on an ordinary scan. Grain bridges the gap here and there, and thinning then makes a
    /// chain of beads out of it, in which no leaf can be recognised. Filled, it is one bold line. Faces of a wall lie much further apart.
    /// Gives the number of pixels that were filled.
    static func closeSlits(_ s: inout [UInt8], _ w: Int, _ h: Int, _ most: Int) -> Int {
        guard most > 0 else { return 0 }
        var fill: [Int] = []
        s.withUnsafeBufferPointer { p in
            func scan(_ lanes: Int, _ length: Int, _ lane: Int, _ step: Int) {
                for y in 0..<lanes {
                    var last = -1
                    for x in 0..<length where p[y * lane + x * step] == 1 {
                        if last >= 0, x - last > 1, x - last - 1 <= most { for g in (last + 1)..<x { fill.append(y * lane + g * step) } }
                        last = x
                    }
                }
            }
            scan(h, w, w, 1)
            scan(w, h, 1, w)
        }
        for i in fill { s[i] = 1 }
        return fill.count
    }

    /// The picture at `k` times its size, as ink or paper.
    static func look(at image: CGImage, _ k: Double) -> (ink: [UInt8], w: Int, h: Int)? {
        let w = max(1, Int(Double(image.width) * k)), h = max(1, Int(Double(image.height) * k))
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
        var ink = threshold(grey, w, h)
        // Grain leaves specks everywhere, which join up into lines that aren't there. Averaging neighbours takes it out, and
        // costs a little sharpness, so it is done only when there are many specks.
        for _ in 0..<2 where speckle(ink, w, h) > 0.03 {
            grey = smoothed(grey, w, h)
            ink = threshold(grey, w, h)
        }
        return (ink, w, h)
    }

    /// How many pixels wide the thinner lines are, or nil when too few lines run along or up the page to tell.
    ///
    /// Every fourth row and column is searched for places where a line crosses it, and each crossing is as wide as the pen.
    static func pen(_ s: [UInt8], _ w: Int, _ h: Int) -> Double? {
        var widths = [Int](repeating: 0, count: 41)
        s.withUnsafeBufferPointer { p in
            func scan(_ lanes: Int, _ length: Int, _ lane: Int, _ step: Int) {
                for y in stride(from: 2, to: lanes - 2, by: 4) {
                    var x = 0
                    while x < length {
                        guard p[y * lane + x * step] == 1 else { x += 1; continue }
                        let from = x
                        while x < length, p[y * lane + x * step] == 1 { x += 1 }
                        let wide = x - from
                        guard wide <= 40 else { continue }
                        // It is a line if the ink goes on up and down from here for much further than it is wide.
                        let mid = (from + x) / 2, need = max(14, 4 * wide)
                        var on = 1, up = y - 1, down = y + 1
                        while up >= 0, on < need, p[up * lane + mid * step] == 1 { on += 1; up -= 1 }
                        while down < lanes, on < need, p[down * lane + mid * step] == 1 { on += 1; down += 1 }
                        if on >= need { widths[wide] += 1 }
                    }
                }
            }
            scan(h, w, w, 1)
            scan(w, h, 1, w)
        }
        let all = widths.reduce(0, +)
        guard all > 60 else { return nil }
        // Walls are often drawn with a heavier pen than doors, so go by the thinner half.
        var left = Double(all) / 2, total = 0.0
        for (wide, n) in widths.enumerated() where left > 0 { let take = min(left, Double(n)); total += take * Double(wide); left -= take }
        return total / (Double(all) / 2)
    }

    /// The share of ink that stands alone: pixels with no more than one neighbour of their own kind.
    private static func speckle(_ s: [UInt8], _ w: Int, _ h: Int) -> Double {
        var alone = 0, all = 0
        s.withUnsafeBufferPointer { p in
            for y in stride(from: 1, to: h - 1, by: 2) { for x in 1..<(w - 1) where p[y * w + x] == 1 {
                let i = y * w + x
                all += 1
                let n = Int(p[i - 1]) + Int(p[i + 1]) + Int(p[i - w]) + Int(p[i + w]) + Int(p[i - w - 1]) + Int(p[i - w + 1]) + Int(p[i + w - 1]) + Int(p[i + w + 1])
                if n <= 1 { alone += 1 }
            } }
        }
        return all > 200 ? Double(alone) / Double(all) : 0
    }

    /// Each pixel becomes the average of itself and those around it, the near ones counting more.
    private static func smoothed(_ g: [UInt8], _ w: Int, _ h: Int) -> [UInt8] {
        var out = g
        out.withUnsafeMutableBufferPointer { o in g.withUnsafeBufferPointer { p in
            for y in 1..<(h - 1) { for x in 1..<(w - 1) {
                let i = y * w + x
                let near = Int(p[i - 1]) + Int(p[i + 1]) + Int(p[i - w]) + Int(p[i + w]), corner = Int(p[i - w - 1]) + Int(p[i - w + 1]) + Int(p[i + w - 1]) + Int(p[i + w + 1])
                o[i] = UInt8((4 * Int(p[i]) + 2 * near + corner + 8) / 16)
            } }
        } }
        return out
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

    // MARK: - Thinning (Zhang and Suen, 1984, as corrected by Lü and Wang, 1986)

    /// Whether a pixel may go, for each of the two alternating passes and each of the 256 ways its neighbours can be inked.
    ///
    /// The first rules eat a slanting line two pixels wide away from its ends until nothing is left, and a door drawn half open at
    /// 45 degrees is exactly that. An end there has two neighbours, so a pixel must have three before it may go.
    private static let mayGo: [[Bool]] = [0, 1].map { pass in
        (0..<256).map { ring in
            // Clockwise from north.
            let q = (0..<8).map { ring >> $0 & 1 == 1 }, (n, e, s, w) = (q[0], q[2], q[4], q[6])
            let inked = q.filter { $0 }.count, turns = (0..<8).filter { !q[$0] && q[($0 + 1) % 8] }.count
            guard inked >= 3, inked <= 6, turns == 1 else { return false }
            return pass == 0 ? !(n && e && s) && !(e && s && w) : !(n && e && w) && !(n && s && w)
        }
    }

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
                    mayGo[pass].withUnsafeBufferPointer { go in
                        for i in live {
                            var around = 0
                            for k in 0..<8 { around |= Int(p[i + ring[k]]) << k }
                            if go[around] { drop.append(i) }
                        }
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
        // How wide the pen is, in pixels. Where two lines cross, both are lost for about as far as the pen is wide.
        let pen = min(12, Double(ink.reduce(0) { $0 + Int($1) }) / Double(max(1, s.reduce(0) { $0 + Int($1) })))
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
                    // The pieces of an arc are much alike. One long piece with a short one at its end is a line with a bent end.
                    let longest = (i..<j).map { c[$0 + 1] - c[$0] }.max()!
                    if j > i + 1, c[j] - c[i] >= 14, Double(longest) < 0.72 * Double(c[j] - c[i]) { seeds.append(Array(p[c[i]...c[j]])) }
                    i = max(j, i + 1)
                }
            }
        }
        // An arc runs on along the wall it meets for a few degrees. It is ended at its leaf before anything is dropped because of it,
        // or the end of the wall would go too, and that is what the opening is measured to.
        let whole = mend(straight, pen), arcs = Self.settle(Self.arcs(from: seeds, leaves: whole, skeleton: s, ink: ink, pen: pen, width, height), on: whole)

        // Drop the straight pieces that an arc already explains, and mend lines cut by crossings.
        let index = SpatialIndex(boxes: arcs.map { Stroke(.arc($0)).bounds.insetBy(-3) })
        let rest = straight.filter { l in
            !index.query(around: l.midpoint, radius: 1).contains { k in
                let a = arcs[k]
                // An arc is cut into pieces that stay within 1.6 pixels of it, so a piece longer than that allows is a straight line.
                return l.length < a.radius * 0.75 && l.length * l.length < 8 * a.radius * 2.4 && [l.a, l.midpoint, l.b].allSatisfy { q in
                    guard abs(q.distance(to: a.center) - a.radius) < 2.6 else { return false }
                    let t = Angle.wrap((q - a.center).angle - a.start)
                    return (t >= -0.03 ? t : t + 2 * .pi) < a.sweep + 0.03
                }
            }
        }
        // A pixel is known by its corner and its ink is in its middle.
        let half = Point(0.5, 0.5)
        return Traced(lines: mend(rest, pen).map { Segment($0.a + half, $0.b + half) }, arcs: arcs.map { Arc(center: $0.center + half, radius: $0.radius, start: $0.start, sweep: $0.sweep) })
    }

    /// Finds arcs two ways: by trying every straight line as a door leaf, then by growing each curved piece round its circle.
    private static func arcs(from seeds: [[Point]], leaves: [Segment], skeleton s: [UInt8], ink: [UInt8], pen: Double, _ w: Int, _ h: Int) -> [Arc] {
        func isInk(_ q: Point, _ reach: Int = 1) -> Bool {
            let x = Int(q.x.rounded()), y = h - 1 - Int(q.y.rounded())
            guard x > reach, y > reach, x < w - reach - 1, y < h - reach - 1 else { return false }
            for dy in -reach...reach { for dx in -reach...reach where s[(y + dy) * w + x + dx] == 1 { return true } }
            return false
        }
        var out: [Arc] = [], odds: [Double] = []

        // A leaf's tip sweeps a circle round its hinge. If ink follows that circle, this is a swing, however many
        // lines cross it on the way.
        for l in leaves where l.length > 22 && l.length < Double(max(w, h)) / 5 {
            // Thinning takes about half the width of the pen off every loose end, so the leaf may really be a little longer. At a
            // corner the thinned line bends away before it gets there, while the ink itself goes straight on to it.
            let shorts = [0, max(1.5, pen / 2), max(3, pen)]
            func toCorner(_ p: Point, _ u: Point) -> [Double] {
                let most = max(6, 0.16 * l.length)
                var on = 0.0
                while on < most { let q = p + u * (on + 1), x = Int(q.x.rounded()), y = h - 1 - Int(q.y.rounded()); guard x > 0, y > 0, x < w, y < h, ink[y * w + x] == 1 else { break }; on += 1 }
                // The arc may be joined on to the leaf there, or be a stroke of its own that starts exactly where the leaf stops.
                return on < most && on - pen / 2 > shorts[2] + 1 ? [on - pen / 2, on] : []
            }
            let tips = (shorts + toCorner(l.b, l.direction)).map { (l.a, l.b + l.direction * $0) } + (shorts + toCorner(l.a, l.direction * -1)).map { (l.b, l.a - l.direction * $0) }
            for (end, tip) in tips {
                let at = (tip - end).angle
                // The line may stop at the face of the wall, short of the hinge, or run on through the wall behind it: a scan
                // joins the leaf of a 700 mm door to the end of a 230 mm wall, and only three quarters of that line is leaf.
                let radii = stride(from: l.length * 0.72 - 1, through: l.length * 1.15 + 3, by: 1)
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
                    guard var best, best.sweep > Angle.radians(24) else { continue }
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
                    // A short swing says little about where its centre is: thirty degrees fit circles of very different sizes. The leaf
                    // does say, because the hinge is on it, and most likely at its end.
                    let fit: (center: Point, radius: Double)
                    if best.sweep < Angle.radians(80) {
                        let u = (tip - end).unit
                        // Follow the leaf's own ink to where it stops. If the swing turns about that point, that is the hinge.
                        var on = 0.0
                        while on < 9, isInk(end - u * (on + 1), 0) || isInk(end - u * (on + 2), 0) { on += 1 }
                        // A few points near the latch are pulled aside by the end of the wall, so the middle one speaks for them all.
                        let at = on < 9 ? end - u * on : end, away = pts.map { $0.distance(to: at) }.sorted(), mean = away.isEmpty ? 0 : away[away.count / 2]
                        let off = away.map { abs($0 - mean) }.sorted()
                        if mean > 0.9 * l.length, mean < 1.2 * l.length + 3, off[off.count * 9 / 10] < 1.6, off.last! < 4 { fit = (at, mean) } else {
                        func off(_ r: Double) -> Double { let c = tip - u * r; return pts.isEmpty ? .infinity : (pts.reduce(0) { let e = $1.distance(to: c) - r; return $0 + e * e } / Double(pts.count)).squareRoot() }
                        let sizes = Array(stride(from: l.length * 0.72, through: l.length * 1.15 + 3, by: 1)) + [l.length], least = sizes.map(off).min()!
                        guard least < 0.75, let r = sizes.filter({ off($0) < least + 0.3 }).min(by: { abs($0 - l.length) < abs($1 - l.length) }) else { continue }
                        guard pts.allSatisfy({ abs($0.distance(to: tip - u * r) - r) < 2.2 }) else { continue }
                        fit = (tip - u * r, r)
                        }
                    } else {
                        guard let free = steadyCircle(pts), free.center.distance(to: hinge) < 0.1 * best.radius + 2, abs(free.radius - best.radius) < 0.08 * best.radius + 2, free.worst < 2.6 else { continue }
                        fit = (free.center, free.radius)
                    }
                    // Now that the circle is known exactly, follow it again to see how far the swing really goes.
                    let from = (tip - fit.center).angle
                    var a = Angle.radians(5), last = a
                    while a < Angle.radians(97), a - last <= max(4 / fit.radius, Angle.radians(3)) {
                        if isInk(fit.center + .polar(fit.radius, from + way * a), a > 0.7 ? 2 : 1) { last = a }
                        a += 0.9 / fit.radius
                    }
                    let turn = max(last, best.sweep)
                    let found = Arc(center: fit.center, radius: fit.radius, start: way > 0 ? from : from - turn, sweep: turn)
                    // Both edges of a thick leaf give a circle through the same ink, and it is one swing. The hinge is at the end of the
                    // edge it was drawn from, so that edge is as long as the circle is wide.
                    let odd = abs(log(found.radius / l.length))
                    if out.contains(where: { same($0, found) }) { continue }
                    if let k = out.firstIndex(where: { sharesInk($0, found) }) { if odd < odds[k] - 0.01 { out[k] = found; odds[k] = odd } } else { out.append(found); odds.append(odd) }
                }
            }
        }
        func same(_ o: Arc, _ arc: Arc) -> Bool {
            o.center.distance(to: arc.center) < max(3, 0.08 * arc.radius) && abs(o.radius - arc.radius) < max(2.5, 0.07 * arc.radius) && abs(Angle.wrap(o.start + o.sweep / 2 - arc.start - arc.sweep / 2)) < (o.sweep + arc.sweep) / 2
        }
        func sharesInk(_ a: Arc, _ b: Arc) -> Bool {
            guard abs(log(a.radius / b.radius)) < 0.3, a.center.distance(to: b.center) < 0.3 * a.radius else { return false }
            let short = a.sweep < b.sweep ? a : b, long = a.sweep < b.sweep ? b : a
            return [0.2, 0.4, 0.6, 0.8].allSatisfy { t in
                let p = short.point(at: t), at = Angle.wrap((p - long.center).angle - long.start)
                return abs(p.distance(to: long.center) - long.radius) < 3 && (at >= -0.1 ? at : at + 2 * .pi) < long.sweep + 0.1
            }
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
                    for (far, near) in [(l.a, l.b), (l.b, l.a)] where near.distance(to: arc.center) < 0.5 * arc.radius {
                        let off = Angle.wrap((far - arc.center).angle - a), short = arc.radius - far.distance(to: arc.center)
                        // A leaf is sometimes cut a little short of its tip, but then it still points straight at it.
                        guard abs(short) < 0.05 * arc.radius + 3 || (short > 0 && short < 0.14 * arc.radius && abs(off) < Angle.radians(3)) else { continue }
                        if abs(off) < abs(best) { best = off; fixed[n] = true; if n == 0 { start = a + off } else { end = a + off } }
                    }
                }
            }
            // The other end is where the door shuts, and there the arc runs on for eight or ten degrees along the end of the wall. A shut
            // door lies along the wall, so a wall that points the same way at the hinge and at the latch says where that is.
            for n in 0..<2 where !fixed[n] && fixed[1 - n] {
                let a = n == 0 ? start : end, tip = arc.center + .polar(arc.radius, a), near = 0.2 * arc.radius + 8
                func turn(_ l: Segment) -> Double { let t = Angle.wrap(l.angle - a); return t > quarter ? t - .pi : t < -quarter ? t + .pi : t }
                let sides = { (p: Point) in index.query(around: p, radius: near).map { lines[$0] }.filter { $0.length > 9 && $0.distance(to: p) < near && abs(turn($0)) < Angle.radians(18) } }
                let atHinge = sides(arc.center)
                let wall = sides(tip).filter { l in
                    let t = turn(l) * (n == 0 ? 1 : -1)
                    return t > Angle.radians(1.5) && t < Angle.radians(17) && atHinge.contains { abs(turn($0) - turn(l)) < Angle.radians(3) }
                }.max { $0.length < $1.length }
                guard let wall else { continue }
                let to = a + turn(wall)
                if n == 0 ? end - to > Angle.radians(22) : to - start > Angle.radians(22) { if n == 0 { start = to } else { end = to }; fixed[n] = true }
            }
            // Where the arcs of two leaves meet, their ink runs together and the larger one is lost early. The end of the other is on it.
            for n in 0..<2 where !fixed[n] && fixed[1 - n] {
                let a = n == 0 ? start : end, way = n == 0 ? -1.0 : 1.0
                for o in arcs where o.radius < 1.05 * arc.radius && o.sweep > Angle.radians(22) && o.center.distance(to: arc.center) > 1.2 * arc.radius && abs(o.center.distance(to: arc.center) - o.radius - arc.radius) < 0.04 * arc.radius + 2 {
                    let meet = Angle.wrap((o.center - arc.center).angle - a) * way
                    guard meet > Angle.radians(2), meet < Angle.radians(24), [o.start, o.start + o.sweep].contains(where: { abs(Angle.wrap((arc.center - o.center).angle - $0)) < Angle.radians(12) }) else { continue }
                    if n == 0 { start -= meet } else { end += meet }
                    fixed[n] = true
                    break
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
    private func mend(_ input: [Segment], _ pen: Double) -> [Segment] {
        // Where a line crosses at a slant, both are lost for several times the width of the pen. There the ink itself goes on without
        // a break, which it doesn't between the two leaves of a sliding door.
        let most = max(5, 5 * pen), aside = 1.8
        func unbroken(_ a: Point, _ b: Point) -> Bool {
            stride(from: 0, through: 1, by: 0.5 / max(1, a.distance(to: b))).allSatisfy { t in
                let q = a + (b - a) * t, x = Int(q.x.rounded()), y = height - 1 - Int(q.y.rounded())
                return x >= 0 && y >= 0 && x < width && y < height && ink[y * width + x] == 1
            }
        }
        var lines = input.filter { $0.length >= 2.5 }.sorted { $0.length > $1.length }
        let index = SpatialIndex(boxes: lines.map { Box([$0.a, $0.b]).insetBy(1 - most) })
        var gone = [Bool](repeating: false, count: lines.count)
        for i in lines.indices where !gone[i] && lines[i].length > 7 {
            var grew = true
            while grew {
                grew = false
                let l = lines[i], u = l.direction
                for end in [l.a, l.b] {
                    for j in index.query(around: end, radius: most) where j != i && !gone[j] {
                        let m = lines[j]
                        // Short stubs have no reliable angle, so ask only that they stay on the line.
                        guard l.lineDistance(to: m.a) < aside, l.lineDistance(to: m.b) < aside, m.length < 7 || Angle.betweenLines(m.angle, l.angle) < Angle.radians(4) else { continue }
                        let t = [l.a, l.b, m.a, m.b].map { ($0 - l.a).dot(u) }
                        let gap = max(min(t[2], t[3]) - l.length, -max(t[2], t[3]))
                        guard gap < 5 || (gap < most && m.length > gap && l.length > gap && unbroken(end, m.a.distance(to: end) < m.b.distance(to: end) ? m.a : m.b)) else { continue }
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
