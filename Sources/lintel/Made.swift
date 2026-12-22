import CoreGraphics
import CoreText
import Foundation
import ImageIO
import LintelCore
import os

/// Draws made-up flats whose doors are known exactly, in many drafting styles, with the things that get mistaken for doors.
///
/// They are written like the drawings of FloorPlanCAD, one unit to 100 mm with a label on every line of a door, so the same
/// commands measure and fit on both. Beside each is a file of plain facts for a checker that shares no code with Lintel.
///
/// They are good for noticing that something changed, and for trying `lintel train`. They say little about real drawings, whose
/// draughtsmen are more inventive than any generator.
struct Made {
    struct Fact: Encodable {
        var id: Int, kind: String, a: Point, b: Point, width: Double, hinge: Point?, latch: Point?, tip: Point?, closing: String?, bothWays: Bool, tag: String, sweep: Double
    }
    struct Facts: Encodable { var building: Int, style: String, doors: [Fact], plot: Plot? = nil }
    /// A sheet as it comes out of a plotter, and what is written on it about its size.
    struct Plot: Encodable {
        var scale: Double
        /// 0.707 when an A1 sheet was printed on A2. The note on it is then wrong, and the sizes are still right.
        var shrunk: Double
        var note: String?, sizes: String, metres: Bool
        /// The truth, and where the corner of the plan came to lie, in points.
        var millimetresPerPoint = 0.0, corner = Point.zero
    }

    // A small generator of its own, so that one seed gives the same flats on every Mac and in every version of Swift.
    private var seed: UInt64
    private mutating func next() -> Double { seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407; return Double((seed >> 33) ^ (seed >> 57)) / Double(UInt64(1) << 31) }
    private mutating func pick<T>(_ a: [T]) -> T { a[min(a.count - 1, Int(next() * Double(a.count)))] }
    private mutating func among(_ r: ClosedRange<Double>, step: Double = 1) -> Double { ((r.lowerBound + next() * (r.upperBound - r.lowerBound)) / step).rounded() * step }
    private mutating func chance(_ p: Double) -> Bool { next() < p }

    /// How one office draws. Every sheet of a building is by the same hand.
    private struct Style {
        var leaf = "line", arc = "arc", sweep = 90.0, frame = 0.0, drawsFrame = false, sill = false, hatch = false, code = true, thick = 40.0
        var name: String { "\(leaf) \(arc) \(Int(sweep)) frame \(Int(frame))\(sill ? " sill" : "")\(hatch ? " hatch" : "")" }
    }

    private struct Room { var x0: Double, y0: Double, x1: Double, y1: Double; var w: Double { x1 - x0 }; var h: Double { y1 - y0 }; var middle: Point { Point((x0 + x1) / 2, (y0 + y1) / 2) } }
    /// A wall along x or y with holes in it.
    private struct Wall { var upright: Bool, at: Double, from: Double, to: Double, thick: Double, outer: Bool; var holes: [(from: Double, to: Double)] = [] }

    private var style = Style()
    private var out = "", facts: [Fact] = [], instance = 0, label: (kind: Int, id: Int)?
    /// The rooms as they were laid out, for writing sizes beside them.
    private var outline: [Room] = []

    private init(seed: UInt64) { self.seed = seed &* 2_654_435_761 &+ 12_345; for _ in 0..<8 { _ = next() } }

    /// With `pixelsPerMetre`, a picture of each sheet is written too, as a scanner would give it, drawn with a pen of that many millimetres.
    /// With `plotted`, a PDF of each is written too, at some round scale, with or without sizes and a note of the scale on it, and
    /// with `dotsPerInch` a scan of that.
    static func write(to folder: String, count: Int, seed: Int, pixelsPerMetre: Double? = nil, pen: Double = 0.25, plotted: Bool = false, dotsPerInch: Double? = nil) throws {
        let place = URL(fileURLWithPath: folder, isDirectory: true)
        try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
        // Every sheet starts from its own number, so they can be made at the same time and still come out the same.
        let failed = OSAllocatedUnfairLock<Error?>(initialState: nil)
        DispatchQueue.concurrentPerform(iterations: count) { n in
            guard failed.withLock({ $0 }) == nil else { return }
            do { try sheet(n, of: seed, pixelsPerMetre, pen, plotted, dotsPerInch, in: place) } catch { failed.withLock { $0 = error } }
        }
        if let error = failed.withLock({ $0 }) { throw error }
    }

    /// Three sheets to a building.
    private static func sheet(_ n: Int, of seed: Int, _ pixelsPerMetre: Double?, _ pen: Double, _ plotted: Bool, _ dotsPerInch: Double?, in place: URL) throws {
        var m = Made(seed: UInt64(seed * 100_003 + n / 3))
        m.settle()
        m.seed ^= UInt64(n % 3 + 1) &* 0x9E37_79B9_7F4A_7C15
        let svg = m.sheet(), name = String(format: "%04d-%d", n / 3, n % 3 + 1), e = JSONEncoder()
        e.outputFormatting = [.sortedKeys]
        try svg.write(to: place.appendingPathComponent(name + ".svg"), atomically: true, encoding: .utf8)
        if let ppm = pixelsPerMetre { try picture(try SVGReader.read(Data(svg.utf8)), ppm, pen, place.appendingPathComponent(name + ".png")) }
        var plot: Plot?
        if plotted { plot = try m.plot(name, in: place) }
        if plotted, let dpi = dotsPerInch { try scan(place.appendingPathComponent(name + ".pdf"), dpi, place.appendingPathComponent(name + ".png")) }
        try e.encode(Facts(building: n / 3, style: m.style.name, doors: m.facts, plot: plot)).write(to: place.appendingPathComponent(name + ".json"))
    }

    private static func scan(_ pdf: URL, _ dpi: Double, _ to: URL) throws {
        guard let page = CGPDFDocument(pdf as CFURL)?.page(at: 1) else { throw Stop.because("\(pdf.lastPathComponent) can't be opened again.") }
        let b = page.getBoxRect(.mediaBox), k = dpi / 72, w = Int(b.width * k), h = Int(b.height * k)
        guard let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return }
        c.setFillColor(gray: 1, alpha: 1); c.fill(CGRect(x: 0, y: 0, width: w, height: h))
        c.scaleBy(x: k, y: k); c.drawPDFPage(page)
        guard let i = c.makeImage(), let out = CGImageDestinationCreateWithURL(to as CFURL, "public.png" as CFString, 1, nil) else { return }
        // A scanner writes down how finely it scanned.
        CGImageDestinationAddImage(out, i, [kCGImagePropertyDPIWidth: dpi, kCGImagePropertyDPIHeight: dpi] as CFDictionary); CGImageDestinationFinalize(out)
    }

    // MARK: - On paper

    private mutating func plot(_ name: String, in place: URL) throws -> Plot {
        var p = Plot(scale: pick([50, 50, 100, 100, 100, 75, 200]), shrunk: 1, note: nil, sizes: pick(["none", "overall", "rooms", "rooms", "rooms"]), metres: chance(0.25))
        if chance(0.6) {
            let r = "1:\(Int(p.scale))"
            p.note = pick(["SCALE \(r)", "SCALE - \(r) @ A1", "Scale: \(r)", "SCALE 1/\(Int(p.scale))"])
            if chance(0.15) { p.shrunk = pick([0.5, 0.7071]) }
        }
        // Lettering is 2.5 mm high on the paper whatever the scale.
        let h = 2.5 * p.scale
        if p.sizes != "none" { sizes(along: p, h) }
        words("GROUND FLOOR PLAN", Point(7000, -h * 9), h * 1.6)
        if let note = p.note { words(note, Point(7000, -h * 12), h) }
        let d = try SVGReader.read(Data("<svg xmlns=\"http://www.w3.org/2000/svg\"><g>\(out)</g></svg>".utf8))
        // One unit of the drawing is 100 mm of the building.
        let point = 25.4 / 72, k = 100 / p.scale * p.shrunk / point, margin = 40.0
        let b = Box((d.strokes.map(\.bounds) + d.texts.map(\.box)).flatMap { [Point($0.minX, $0.minY), Point($0.maxX, $0.maxY)] })
        p.millimetresPerPoint = 100 / k
        // The generator's own zero is 140 units below the top of its sheet.
        p.corner = Point(margin - b.minX * k, margin - (b.minY + 140) * k)
        var page = CGRect(x: 0, y: 0, width: b.width * k + 2 * margin, height: b.height * k + 2 * margin)
        guard let c = CGContext(place.appendingPathComponent(name + ".pdf") as CFURL, mediaBox: &page, nil) else { throw Stop.because("The PDF of \(name) can't be written.") }
        c.beginPDFPage(nil)
        c.setLineWidth(0.5)
        func at(_ q: Point) -> CGPoint { CGPoint(x: margin + (q.x - b.minX) * k, y: margin + (q.y - b.minY) * k) }
        for s in d.strokes {
            switch s.shape {
            case .line(let l): c.move(to: at(l.a)); c.addLine(to: at(l.b))
            case .arc(let a): c.move(to: at(a.startPoint)); c.addArc(center: at(a.center), radius: a.radius * k, startAngle: a.start, endAngle: a.start + a.sweep, clockwise: a.sweep < 0)
            case .curve(let q): c.move(to: at(q[0])); c.addCurve(to: at(q[3]), control1: at(q[1]), control2: at(q[2]))
            }
            c.strokePath()
        }
        for t in d.texts {
            let font = CTFontCreateWithName("Helvetica" as CFString, t.height * k / 0.72, nil), l = CTLineCreateWithAttributedString(NSAttributedString(string: t.text, attributes: [.init(kCTFontAttributeName as String): font]))
            let w = CTLineGetTypographicBounds(l, nil, nil, nil)
            c.saveGState(); c.translateBy(x: at(t.center).x, y: at(t.center).y); c.rotate(by: t.angle)
            c.textPosition = CGPoint(x: -w / 2, y: -t.height * k / 2); CTLineDraw(l, c); c.restoreGState()
        }
        c.endPDFPage(); c.closePDF()
        return p
    }

    /// Dimension lines below the plan and to its left: the whole length, and the rooms along it.
    private mutating func sizes(along p: Plot, _ h: Double) {
        func say(_ mm: Double) -> String { p.metres ? String(format: "%.2f", mm / 1000) : String(Int(mm.rounded())) }
        func one(_ a: Point, _ b: Point) {
            let u = (b - a).unit, n = u.perpendicular, m = Point.midpoint(a, b) + n * (h * 0.95)
            line(a - u * h * 0.5, b + u * h * 0.5)
            for q in [a, b] { line(q - (u + n) * (h * 0.4), q + (u + n) * (h * 0.4)); line(q - n * h, q + n * (h * 1.5)) }
            let s = say(a.distance(to: b)), up = abs(u.y) > 0.5
            out += "<text transform=\"translate(\(self.n(m.x)) \(self.n(14_000 - m.y)))\(up ? " rotate(-90)" : "")\" x=\"\(self.n(-Double(s.count) * h * 0.38))\" y=\"\(self.n(h / 2))\" font-size=\"\(self.n(h / 0.8))\">\(s)</text>\n"
        }
        let xs = Array(Set(outline.flatMap { [$0.x0, $0.x1] })).sorted(), ys = Array(Set(outline.flatMap { [$0.y0, $0.y1] })).sorted()
        let below = ys[0] - 3 * h, left = xs[0] - 3 * h
        one(Point(xs[0], below - 3 * h), Point(xs.last!, below - 3 * h)); one(Point(left - 3 * h, ys[0]), Point(left - 3 * h, ys.last!))
        guard p.sizes == "rooms" else { return }
        // Rooms that are too close together for the lettering are left out, as a draughtsman would.
        func chainOf(_ v: [Double]) -> [Double] { v.reduce(into: []) { if $1 - ($0.last ?? -1e9) > 5 * h || $1 == v.last { $0.append($1) } } }
        for (a, b) in zip(chainOf(xs), chainOf(xs).dropFirst()) { one(Point(a, below), Point(b, below)) }
        for (a, b) in zip(chainOf(ys), chainOf(ys).dropFirst()) { one(Point(left, a), Point(left, b)) }
    }

    private static func picture(_ d: Drawing, _ ppm: Double, _ pen: Double, _ to: URL) throws {
        let side = Int(14 * ppm), k = ppm / 10
        guard let c = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return }
        c.setFillColor(gray: 1, alpha: 1); c.fill(CGRect(x: 0, y: 0, width: side, height: side))
        c.scaleBy(x: k, y: k); c.translateBy(x: -d.bounds.minX, y: -d.bounds.minY)
        // The pen is in millimetres, on a sheet at 1:50.
        PlanRenderer(drawing: d).draw(in: c, hairline: max(1.2, pen * 0.05 * ppm) / k)
        guard let i = c.makeImage(), let out = CGImageDestinationCreateWithURL(to as CFURL, "public.png" as CFString, 1, nil) else { return }
        CGImageDestinationAddImage(out, i, nil); CGImageDestinationFinalize(out)
    }

    private mutating func settle() {
        style.leaf = pick(["line", "line", "panel", "panel", "panel"])
        style.arc = pick(["arc", "arc", "curves", "chords", "dashes"])
        style.sweep = pick([90, 90, 90, 90, 90, 90, 60, 45, 30])
        style.frame = pick([0, 0, 40, 50])
        style.drawsFrame = style.frame > 0 && chance(0.6)
        style.sill = chance(0.2); style.hatch = chance(0.2); style.code = chance(0.5); style.thick = pick([35, 40, 45, 50])
    }

    // MARK: - Marks, given in millimetres with y up

    private func n(_ v: Double) -> String { String(format: "%.4f", v / 100) }
    private mutating func path(_ d: String, _ layer: String = "WALL") {
        let l = label.map { " semantic-id=\"\($0.kind)\" instance-id=\"\($0.id)\"" } ?? ""
        out += "<path d=\"\(d)\" fill=\"none\" stroke=\"rgb(0,0,0)\" stroke-width=\"0.1\"\(l)/>\n"
    }
    private mutating func line(_ a: Point, _ b: Point) { path("M \(n(a.x)),\(n(14_000 - a.y)) L \(n(b.x)),\(n(14_000 - b.y))") }
    private mutating func chain(_ p: [Point]) { for (a, b) in zip(p, p.dropFirst()) { line(a, b) } }
    private mutating func box(_ a: Point, _ b: Point) { chain([a, Point(b.x, a.y), b, Point(a.x, b.y), a]) }
    private mutating func circle(_ c: Point, _ r: Double) { out += "<circle cx=\"\(n(c.x))\" cy=\"\(n(14_000 - c.y))\" r=\"\(n(r))\" fill=\"none\" stroke=\"rgb(0,0,0)\" stroke-width=\"0.1\"/>\n" }
    private mutating func words(_ s: String, _ p: Point, _ h: Double) { out += "<text x=\"\(n(p.x - Double(s.count) * h * 0.38))\" y=\"\(n(14_000 - p.y + h / 2))\" font-size=\"\(n(h / 0.8))\" stroke=\"none\" fill=\"rgb(0,0,0)\">\(s)</text>\n" }

    /// An arc in the way this office's files hold one.
    private mutating func arc(_ c: Point, _ r: Double, _ from: Double, _ sweep: Double, _ how: String) {
        func at(_ t: Double) -> Point { c + .polar(r, from + sweep * t) }
        func curve(_ t0: Double, _ t1: Double) {
            let a = from + sweep * t0, b = from + sweep * t1, k = 4 / 3 * tan((b - a) / 4) * r, p = c + .polar(r, a), q = c + .polar(r, b)
            let u = p + Point(-sin(a), cos(a)) * k, v = q - Point(-sin(b), cos(b)) * k
            path("M \(n(p.x)),\(n(14_000 - p.y)) C \(n(u.x)),\(n(14_000 - u.y)) \(n(v.x)),\(n(14_000 - v.y)) \(n(q.x)),\(n(14_000 - q.y))")
        }
        switch how {
        case "curves": curve(0, 0.5); curve(0.5, 1)
        case "chords": let k = max(8, Int(abs(Angle.degrees(sweep)) / 5)); chain((0...k).map { at(Double($0) / Double(k)) })
        case "dashes": let k = max(4, Int(abs(Angle.degrees(sweep)) / 9)); for i in 0..<k { curve(Double(i) / Double(k), (Double(i) + 0.62) / Double(k)) }
        default: let p = at(0), q = at(1); path("M \(n(p.x)),\(n(14_000 - p.y)) A \(n(r)) \(n(r)) 0 \(abs(sweep) > .pi ? 1 : 0) \(sweep > 0 ? 0 : 1) \(n(q.x)),\(n(14_000 - q.y))")
        }
    }

    // MARK: - Doors

    /// One leaf: hinged at `h`, shut towards `u`, opening to the side of `v`.
    private mutating func leaf(_ h: Point, _ u: Point, _ v: Point, _ r: Double, bothWays: Bool = false) -> Leaf {
        let open = Angle.radians(style.sweep), side = u.cross(v) > 0 ? 1.0 : -1.0, way = u.angle + side * open, tip = h + .polar(r, way), w = Point.polar(1, way)
        if style.leaf == "panel" {
            let t = w.perpendicular * (-side * min(style.thick, r * 0.09))
            chain([h, tip, tip + t, h + t, h])
        } else { line(h, tip) }
        arc(h, r, u.angle, side * open, style.arc)
        if bothWays { arc(h, r, u.angle, -side * open, style.arc) }
        return Leaf(hinge: h, latch: h + u * r, tip: tip)
    }

    /// Puts a door of some kind into a hole of a wall and notes the truth about it. `v` is the side it opens to.
    private mutating func door(_ kind: String, _ a: Point, _ b: Point, _ v: Point, wall t: Double, tag: String) {
        instance += 1
        label = (kind == "single" ? 3 : kind == "double" || kind == "unequal" ? 4 : 5, instance)
        let u = (b - a).unit, w = a.distance(to: b), f = style.frame, face = v * (chance(0.7) ? t / 2 : 0)
        var fact = Fact(id: instance, kind: kind, a: a, b: b, width: w, hinge: nil, latch: nil, tip: nil, closing: nil, bothWays: false, tag: tag, sweep: style.sweep)
        switch kind {
        case "single":
            let left = chance(0.5), both = chance(0.03), h = (left ? a + u * f : b - u * f) + face
            let l = leaf(h, left ? u : u * -1, v, w - 2 * f, bothWays: both)
            (fact.hinge, fact.latch, fact.tip, fact.bothWays) = (l.hinge, l.latch, l.tip, both)
            fact.closing = both ? nil : l.closing.rawValue
        case "double", "unequal":
            let free = w - 2 * f, first = kind == "double" ? free / 2 : free * (chance(0.5) ? 0.7 : 0.3)
            let p = leaf(a + u * f + face, u, v, first), q = leaf(b - u * f + face, u * -1, v, free - first)
            let wide = p.width > q.width ? p : q
            if kind == "unequal" { (fact.hinge, fact.latch, fact.tip, fact.closing) = (wide.hinge, wide.latch, wide.tip, wide.closing.rawValue) }
        case "sliding":
            let k = w > 2600 ? 4 : w > 2100 && chance(0.4) ? 3 : 2, each = w / Double(k) + 40, n = u.perpendicular, d = 25.0
            for i in 0..<k {
                let s = min(w - each, Double(i) * w / Double(k)), o = n * (i % 2 == 0 ? d : -d), p = a + u * max(0, s) + o
                chain([p - n * 20, p + u * each - n * 20, p + u * each + n * 20, p + n * 20, p - n * 20])
            }
            if chance(0.5) { let m = a + u * (w * 0.2); line(m, m + u * 300); line(m + u * 300, m + u * 220 + n * 50) }
        default:
            // A lift: two short panels that meet in the middle.
            let each = w / 2 - 15, n = u.perpendicular
            for p in [a, b - u * each] { chain([p - n * 20, p + u * each - n * 20, p + u * each + n * 20, p + n * 20, p - n * 20]) }
        }
        if style.sill, kind != "sliding", kind != "lift" { line(a - v * (t / 2), b - v * (t / 2)) }
        label = nil
        if style.drawsFrame, kind != "sliding", kind != "lift" { for p in [a, b - u * f] { let q = p - v * (t / 2 - 10); chain([q, q + u * f, q + u * f + v * (t - 20), q + v * (t - 20), q]) } }
        facts.append(fact)
    }

    // MARK: - A sheet

    private mutating func sheet() -> String {
        let W = among(9200...12_600, step: 100), H = among(8200...12_400, step: 100), x0 = (14_000 - W) / 2, y0 = (14_000 - H) / 2, outer = pick([200.0, 230, 250]), inner = pick([100.0, 115, 150])
        var rooms = [Room(x0: x0, y0: y0, x1: x0 + W, y1: y0 + H)], walls: [Wall] = []
        for (up, at, from, to) in [(false, y0, x0, x0 + W), (false, y0 + H, x0, x0 + W), (true, x0, y0, y0 + H), (true, x0 + W, y0, y0 + H)] { walls.append(Wall(upright: up, at: at, from: from, to: to, thick: outer, outer: true)) }
        // Cut the plan in two again and again, the largest room first.
        let want = Int(among(5...9))
        while rooms.count < want, let i = rooms.indices.filter({ max(rooms[$0].w, rooms[$0].h) > 4400 }).max(by: { rooms[$0].w * rooms[$0].h < rooms[$1].w * rooms[$1].h }) {
            var a = rooms[i], b = a
            let up = a.w > 4400 && (a.h <= 4400 || (a.w > a.h ? chance(0.85) : chance(0.15))), long = up ? a.w : a.h, cut = (up ? a.x0 : a.y0) + among(max(1900, long * 0.32)...min(long - 1900, long * 0.68), step: 50)
            if up { a.x1 = cut; b.x0 = cut } else { a.y1 = cut; b.y0 = cut }
            walls.append(Wall(upright: up, at: cut, from: up ? a.y0 : a.x0, to: up ? a.y1 : a.x1, thick: inner, outer: false))
            rooms[i] = a; rooms.append(b)
        }

        /// A stretch of wall free of junctions and other openings.
        func space(_ w: Wall, _ width: Double, _ within: (Double, Double), _ roll: () -> Double) -> Double? {
            let joints = walls.filter { $0.upright != w.upright && $0.from <= w.at + 1 && $0.to >= w.at - 1 }.map { ($0.at - $0.thick / 2 - 60, $0.at + $0.thick / 2 + 60) }
            for _ in 0..<14 {
                let s = max(w.from, within.0) + 180 + roll() * max(0, min(w.to, within.1) - max(w.from, within.0) - width - 360), e = s + width
                if s > w.from + 100, e < w.to - 100, e <= within.1 - 90, !(joints + w.holes.map { ($0.from - 160, $0.to + 160) }).contains(where: { $0.0 < e && $0.1 > s }) { return (s / 5).rounded() * 5 }
            }
            return nil
        }
        func at(_ w: Wall, _ s: Double) -> Point { w.upright ? Point(w.at, s) : Point(s, w.at) }

        var doors: [(kind: String, wall: Int, from: Double, width: Double, side: Double)] = []
        // One way in, then a door between most rooms that touch.
        for (i, w) in walls.enumerated() where w.outer && !doors.contains(where: { walls[$0.wall].outer }) && (chance(0.5) || i == 3) {
            let kind = pick(["single", "single", "double", "unequal"]), width = kind == "single" ? pick([1000.0, 1050, 1100]) : pick([1200.0, 1300, 1500])
            if let s = space(w, width, (w.from, w.to), { next() }) { walls[i].holes.append((s, s + width)); doors.append((kind, i, s, width, i == 0 || i == 2 ? 1 : -1)) }
        }
        for i in walls.indices where !walls[i].outer {
            let w = walls[i]
            for (j, r) in rooms.enumerated() { for q in rooms.dropFirst(j + 1) {
                // Two rooms with this wall between them.
                let meet = w.upright ? (r.x1 == w.at && q.x0 == w.at) || (q.x1 == w.at && r.x0 == w.at) : (r.y1 == w.at && q.y0 == w.at) || (q.y1 == w.at && r.y0 == w.at)
                let lo = w.upright ? max(r.y0, q.y0) : max(r.x0, q.x0), hi = w.upright ? min(r.y1, q.y1) : min(r.x1, q.x1)
                guard meet, hi - lo > 1500, chance(0.72) else { continue }
                let kind = pick(["single", "single", "single", "single", "single", "single", "double", "unequal", "sliding"]), width = kind == "single" ? pick([650.0, 700, 750, 800, 800, 900, 900, 900, 1000]) : kind == "sliding" ? pick([1600.0, 1800]) : pick([1200.0, 1500])
                if let s = space(walls[i], width, (lo, hi), { next() }) { walls[i].holes.append((s, s + width)); doors.append((kind, i, s, width, chance(0.5) ? 1 : -1)) }
            } }
        }
        var windows: [(wall: Int, from: Double, width: Double)] = []
        for i in walls.indices where walls[i].outer { for _ in 0..<3 {
            let slides = chance(0.25), width = slides ? pick([1800.0, 2100, 2400, 3000]) : pick([900.0, 1200, 1500, 1800])
            guard let s = space(walls[i], width, (walls[i].from, walls[i].to), { next() }) else { continue }
            walls[i].holes.append((s, s + width))
            if slides { doors.append(("sliding", i, s, width, 1)) } else { windows.append((i, s, width)) }
        } }

        // A lift in a shaft of its own, sometimes, in the corner of the largest room.
        var shaft: Room?
        if chance(0.25), let r = rooms.max(by: { $0.w * $0.h < $1.w * $1.h }), r.w > 4200, r.h > 4200 { shaft = Room(x0: r.x0 + 300, y0: r.y0 + 300, x1: r.x0 + 2100, y1: r.y0 + 2100) }

        // Draw the walls around their holes.
        for w in walls {
            var s = w.from - w.thick / 2
            for h in w.holes.sorted(by: { $0.from < $1.from }) + [(w.to + w.thick / 2, w.to + w.thick / 2)] {
                let a = w.upright ? Point(w.at - w.thick / 2, s) : Point(s, w.at - w.thick / 2), b = w.upright ? Point(w.at + w.thick / 2, h.from) : Point(h.from, w.at + w.thick / 2)
                if h.from > s { box(a, b); if style.hatch { hatch(a, b) } }
                s = h.to
            }
        }
        for w in windows {
            let k = walls[w.wall]
            for o in [-k.thick / 2, -k.thick * 0.12, k.thick * 0.12, k.thick / 2] { let p = at(k, w.from), q = at(k, w.from + w.width), d = k.upright ? Point(o, 0) : Point(0, o); line(p + d, q + d) }
        }
        for (i, d) in doors.enumerated() {
            let k = walls[d.wall], a = at(k, d.from), b = at(k, d.from + d.width), v = (k.upright ? Point(1, 0) : Point(0, 1)) * d.side
            let tag = style.code ? String(format: "M%02d21", Int(d.width / 100)) : "D\(i + 1)"
            door(d.kind, a, b, v, wall: k.thick, tag: tag)
            words(tag, Point.midpoint(a, b) - v * (k.thick / 2 + 260), 150)
        }
        if let r = shaft {
            let t = 100.0, w = 900.0, m = (r.x0 + r.x1) / 2
            for (a, b) in [(Point(r.x0, r.y0), Point(r.x1, r.y0 + t)), (Point(r.x0, r.y0 + t), Point(r.x0 + t, r.y1)), (Point(r.x1 - t, r.y0 + t), Point(r.x1, r.y1)), (Point(r.x0 + t, r.y1 - t), Point(m - w / 2, r.y1)), (Point(m + w / 2, r.y1 - t), Point(r.x1 - t, r.y1))] { box(a, b) }
            line(Point(r.x0 + 250, r.y0 + 250), Point(r.x1 - 250, r.y1 - 300)); line(Point(r.x0 + 250, r.y1 - 300), Point(r.x1 - 250, r.y0 + 250))
            door("lift", Point(m - w / 2, r.y1 - t / 2), Point(m + w / 2, r.y1 - t / 2), Point(0, 1), wall: t, tag: "")
        }
        for (i, r) in rooms.enumerated() { furnish(r, i, shaft) }
        outline = rooms
        return "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 140 140\"><g id=\"0\">\n\(out)</g></svg>\n"
    }

    private mutating func hatch(_ a: Point, _ b: Point) {
        let w = b.x - a.x, h = b.y - a.y
        for k in stride(from: 60.0, to: w + h, by: 90) { line(Point(a.x + max(0, k - h), a.y + min(k, h)), Point(a.x + min(k, w), a.y + max(0, k - w))) }
    }

    /// What stands in a room, chosen for how easily it is taken for a door.
    private mutating func furnish(_ r: Room, _ i: Int, _ shaft: Room?) {
        let c = r.middle, small = r.w * r.h < 9e6
        words(pick(small ? ["TOILET", "BATH", "STORE"] : ["BEDROOM", "LIVING", "KITCHEN", "STUDY", "DINING"]), c + Point(0, 300), 200)
        if shaft != nil, abs(shaft!.x0 - r.x0 - 300) < 1, abs(shaft!.y0 - r.y0 - 300) < 1 { return }
        let free = Room(x0: r.x0 + 1150, y0: r.y0 + 1150, x1: r.x1 - 1150, y1: r.y1 - 1150)
        guard free.w > 300, free.h > 300 else { return }
        let p = Point(among(free.x0...free.x1), among(free.y0...free.y1)) - Point(0, 250)
        switch Int(among(0...8)) {
        case 0: circle(p, 450); for k in 0..<4 { arc(p + .polar(620, Double(k) * .pi / 2), 190, Double(k) * .pi / 2 - .pi / 2, .pi, "arc") }                  // a table and chairs
        case 1: box(p - Point(250, 180), p + Point(250, 180)); circle(p, 140)                                                                                 // a basin
        case 2: arc(p - Point(400, 400), 900, 0, .pi / 2, "arc"); line(p - Point(400, 400), p - Point(400, 400) + Point(200, 0))                               // a curved shower screen
        case 3: for k in 0..<9 { line(p + Point(Double(k) * 260 - 1000, -500), p + Point(Double(k) * 260 - 1000, 500)) }                                      // stairs
        case 4: box(p - Point(900, 300), p + Point(900, 300)); for o in [-22.0, 22] { box(p + Point(o < 0 ? -880 : -40, 260 + o), p + Point(o < 0 ? 40 : 880, 300 + o)) }  // a wardrobe with sliding fronts
        case 5: box(p - Point(1000, 750), p + Point(1000, 750)); box(p + Point(500, -650), p + Point(900, -50)); box(p + Point(500, 50), p + Point(900, 650)) // a bed
        case 6: circle(p, 750)                                                                                                                                 // a turning circle
        case 7: arc(p, 600, among(0...6), 1.9, "chords"); line(p - Point(650, 0), p + Point(650, 0))                                                          // a loose curve with a line through it
        default: break
        }
    }
}
