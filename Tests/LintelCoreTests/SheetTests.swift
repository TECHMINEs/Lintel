import Foundation
import Testing
@testable import LintelCore

/// What else is on a sheet besides the plan, and how it is kept from being mistaken for part of it.
@Suite struct SheetTests {
    static func read(_ k: KnownPlan, detector: DoorDetector = DoorDetector()) throws -> Plan { Plan.read(try DXFReader.read(k.dxf), detector: detector) }
    static var plain: KnownPlan { KnownPlan.first }

    /// With no size written anywhere the scale can only be guessed. The guess is a scale that sheets are really plotted at.
    @Test func guessesAreRoundScalesAndStillGuesses() throws {
        for scale in [50.0, 100, 75, 20] {
            for known in [KnownPlan.first, .second, .first.mirrored] {
                let p = Plan.read(try PDFReader.read(known.pdf(scales: [scale])))
                if scale <= 100 && scale >= 50 { #expect(p.scale.ratio(paperUnit: ScaleReader.paperPoint) == "1:\(Int(scale))", "\(scale)") }
                #expect(!p.scale.isTrusted && p.openings.allSatisfy { !$0.scaleIsSure })
            }
        }
        for known in [KnownPlan.first, .second] { #expect(known.problems(with: Plan.read(try SVGReader.read(known.svg)), toPlan: { Point($0.x - 1425, $0.y + 8750) }).isEmpty) }
        // One door is enough for a guess. It used to be reported as a sheet without doors.
        let one = KnownPlan(doors: [.init(tag: "D1", left: 1100, right: 2000, wall: 2600, hingeOnLeft: true)]), p = Plan.read(try PDFReader.read(one.pdf()))
        #expect(p.openings.count == 1 && p.openings[0].drawnWidth == 900 && !p.scale.isTrusted)
    }

    /// A key to the symbols is drawn as carefully as the plan. None of its doors may be ordered.
    @Test func aLegendIsNotAFloor() throws {
        var k = Self.plain
        for (i, name) in ["SINGLE DOOR", "FIRE DOOR", "TOILET DOOR"].enumerated() {
            let p = Point(16_000, 5500 - Double(i) * 2200)
            k.extra += KnownPlan.symbol(at: p) + [.text(p + Point(2600, 300), 180, name)]
        }
        k.extra.append(.text(Point(17_000, 7000), 250, "LEGEND"))
        let p = try Self.read(k)
        #expect(k.problems(with: Plan(drawing: p.drawing, scale: p.scale, openings: p.openings.filter(\.isOrdered)), toPlan: { $0 }).isEmpty)
        let key = p.openings.filter { $0.read.opening.midpoint.x > 12_000 }
        #expect(key.count == 3 && key.allSatisfy { $0.isUnsure && $0.read.evidence.contains { !$0.supports } }, "shown, and left for a person to say")
        // The same key drawn as a table, whose lines join everything in it.
        var table = k
        for x in [15_400.0, 17_600, 20_400] { table.extra.append(.line(Point(x, 200), Point(x, 6700))) }
        for y in [200.0, 2400, 4600, 6700] { table.extra.append(.line(Point(15_400, y), Point(20_400, y))) }
        let q = try Self.read(table)
        #expect(q.openings.filter(\.isOrdered).count == 3 && q.openings.contains { $0.read.evidence.contains { $0.text == "In a key to the symbols" } })
    }

    /// A joinery detail at ten times the size, or a key plan at half, has its own dimensions. Its doors aren't more doors.
    @Test func aDetailAtAnotherScaleIsLeftOut() throws {
        for size in [2.0, 0.5] {
            var k = Self.plain
            // The plan has more dimensions than the detail, as plans do. As many on each side would be a question for a person.
            k.dimensions = true
            k.extra = KnownPlan.measures([1100, 3100, 1880, 2400, 3300, 2760], from: Point(200, 9800), size: 1)
            // Large enough or small enough to be another scale, and still the size of some door.
            let width = size == 2 ? 450.0 : 1800
            k.extra += KnownPlan.symbol(at: Point(16_000, 3000), width: width, size: size, stub: 2600 / size) + KnownPlan.measures([1500, 1100, 700, 900], from: Point(15_500, 2300), size: size)
            // Drawn on paper, because a DXF says what its units are and that settles the scale of all of it.
            let d = try DXFReader.read(k.dxf), paper = Drawing(strokes: d.strokes, texts: d.texts, layers: d.layers), p = Plan.read(paper)
            #expect(p.scale.isTrusted && abs(p.scale.millimetresPerUnit - 1) < 0.01, "\(size): \(p.scale)")
            #expect(p.openings.filter(\.isOrdered).count == 3, "\(size)")
            if let extra = p.openings.first(where: { $0.read.opening.midpoint.x > 13_000 }) {
                if case .otherScale = extra.exclusion {} else { Issue.record("\(size): \(String(describing: extra.exclusion))") }
                let t = Takeoff(project: "", sheets: [.init(name: "Ground", plan: p)])
                #expect(t.issues.contains { $0.id.hasPrefix("detail|") && $0.need == nil && $0.openings == [extra.id] })
            } else { Issue.record("\(size): the door in the detail wasn't seen at all") }
        }
    }

    /// A tag written in clear space with a line to its door, straight or with a bend.
    @Test func tagsAreFollowedAlongTheirLine() throws {
        for bend in [false, true] {
            var k = Self.plain
            // D2's own tag goes, and comes back three metres away.
            k.doors[1].tag = ""
            let door = Point(5500, 2480), tag = Point(6900, 400)
            k.extra = bend ? [.line(door, Point(5900, 700)), .line(Point(5900, 700), Point(6500, 700)), .text(tag + Point(0, 210), 180, "D7")] : [.line(door, Point(6650, 720)), .text(tag + Point(0, 300), 180, "D7")]
            let p = try Self.read(k)
            #expect(p.openings.first { abs($0.read.opening.midpoint.x - 5500) < 60 }?.tag == "D7", "bend \(bend)")
            #expect(p.orphanTags.isEmpty)
        }
    }

    /// A window mark nearer than the door's own tag is no door tag, and neither are grid letters, levels and sizes.
    @Test func otherMarksAreNotTags() throws {
        var k = Self.plain
        k.extra = [("W1", 5500.0, 2750.0), ("V2", 5300, 2300), ("A", 1550, 2400), ("+3.15", 9500, 2400), ("1200", 1500, 2700), ("DN", 9300, 2300), ("M1021", 9700, 2750)].map { .text(Point($0.1, $0.2), 120, $0.0) }
        #expect(k.problems(with: try Self.read(k), toPlan: { $0 }).isEmpty)
    }

    /// Ten doors of one type are ten doors with one tag, and each keeps a number of its own.
    @Test func oneTagOnManyDoors() throws {
        let doors = (0..<8).map { (i: Int) -> KnownPlan.Known in
            let from = 600 + Double(i) * 1400
            return KnownPlan.Known(tag: "D1", left: from, right: from + 900, wall: 2600, hingeOnLeft: i % 2 == 0)
        }
        var k = KnownPlan(doors: doors)
        k.extra = []
        let p = try Self.read(k)
        #expect(k.problems(with: p, toPlan: { $0 }).isEmpty && Set(p.openings.map(\.id)).count == 8 && p.openings.allSatisfy { $0.tag == "D1" })
        let line = Takeoff(project: "", sheets: [.init(name: "", plan: p)]).order.lines
        #expect(line.count == 1 && line[0].quantity == 8 && line[0].clockwise == 4)
    }

    /// Between two doors, a tag goes to the nearer, and the other is left without one rather than sharing it.
    @Test func aMissingTagIsNotBorrowed() throws {
        var k = KnownPlan(doors: [.init(tag: "D1", left: 1100, right: 2000, wall: 2600, hingeOnLeft: true), .init(tag: "", left: 2300, right: 3200, wall: 2600, hingeOnLeft: false)])
        k.extra = []
        let p = try Self.read(k)
        #expect(p.openings.count == 2 && p.openings.compactMap(\.tag) == ["D1"] && p.openings.first { $0.tag == nil }.map { $0.read.opening.midpoint.x > 2300 } == true)
        #expect(Checker.findings(p).contains { $0.kind == .doorWithoutTag })
    }

    /// Turned or mirrored, a room is still the same room.
    @Test func roomsStayWithTheirDoors() throws {
        let words = ["STUDY", "BATH", "STORE"]
        for turn in [0.0, 90, 180, 37] { for flip in [false, true] {
            var b = DrawingBuilder()
            let t = (flip ? Transform.scale(-1, 1) : .identity).then(.rotation(Angle.radians(turn))).then(.translation(Point(50_000, -20_000)))
            for m in KnownPlan.first.marks {
                switch m {
                case .line(let p, let q): b.line(t.apply(p), t.apply(q), source: b.newSource())
                case .arc(let c, let r, let a): b.arc(.through(t.apply(c + .polar(r, Angle.radians(a))), t.apply(c + .polar(r, Angle.radians(a + 45))), t.apply(c + .polar(r, Angle.radians(a + 90))), center: t.apply(c), radius: r), source: b.newSource())
                case .text(let p, let h, let s): let c = t.apply(p + Point(0, h / 2)); b.texts.append(TextRun(s, box: Box([c - Point(h * 1.5, h / 2), c + Point(h * 1.5, h / 2)]), height: h))
                }
            }
            let p = Plan.read(b.finish(millimetresPerUnit: 1)), by = Dictionary(uniqueKeysWithValues: p.openings.map { ($0.tag ?? "?", $0) })
            for (i, w) in words.enumerated() { #expect(by["D\(i + 1)"]?.into == w.capitalized && by["D\(i + 1)"]?.from == "Hall", "turned \(turn), mirrored \(flip): D\(i + 1) is \(by["D\(i + 1)"]?.into ?? "?") from \(by["D\(i + 1)"]?.from ?? "?")") }
            #expect(by["D1"]?.closing == (flip ? .anticlockwise : .clockwise) && by["D1"]?.drawnWidth == 900)
        } }
    }

    /// The order things were drawn in, and which end of a line comes first, mean nothing.
    @Test func drawingOrderMeansNothing() throws {
        let d = try DXFReader.read(KnownPlan.second.dxf), base = Plan.read(d)
        func key(_ p: Plan) -> [String] { p.openings.map { "\($0.id) \($0.tag ?? "-") \($0.drawnWidth) \($0.closing.map { "\($0)" } ?? "-") \($0.into ?? "")" } }
        var seed: UInt64 = 3
        func next() -> UInt64 { seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407; return seed >> 30 }
        for _ in 0..<5 {
            var s = d.strokes.map { ($0, next()) }.sorted { $0.1 < $1.1 }.map(\.0)
            for i in s.indices where next() % 2 == 0 {
                if case .line(let l) = s[i].shape { s[i].shape = .line(l.reversed()) }
                if case .arc(let a) = s[i].shape { s[i].shape = .arc(Arc(center: a.center, radius: a.radius, start: a.end, sweep: -a.sweep)) }
            }
            // Drawn twice over, as copied layers often are.
            s += s.prefix(40)
            var other = d
            other.strokes = s; other.texts = d.texts.reversed()
            #expect(key(Plan.read(other)) == key(base))
        }
    }

    /// Survey drawings sit millions of millimetres from zero.
    @Test func farFromTheOriginIsNoDifferent() throws {
        let d = try DXFReader.read(KnownPlan.first.dxf)
        for far in [Point(4_500_000, 2_800_000), Point(-750_000_000, 3_100_000_000)] {
            var moved = d
            moved.strokes = d.strokes.map { s in
                var s = s
                switch s.shape {
                case .line(let l): s.shape = .line(Segment(l.a + far, l.b + far))
                case .arc(let a): s.shape = .arc(Arc(center: a.center + far, radius: a.radius, start: a.start, sweep: a.sweep))
                case .curve(let p): s.shape = .curve(p.map { $0 + far })
                }
                return s
            }
            moved.texts = d.texts.map { var t = $0; t.box = Box(minX: t.box.minX + far.x, minY: t.box.minY + far.y, maxX: t.box.maxX + far.x, maxY: t.box.maxY + far.y); return t }
            moved.bounds = Box(minX: d.bounds.minX + far.x, minY: d.bounds.minY + far.y, maxX: d.bounds.maxX + far.x, maxY: d.bounds.maxY + far.y)
            #expect(KnownPlan.first.problems(with: Plan.read(moved), toPlan: { $0 - far }).isEmpty, "\(far)")
        }
    }
}
