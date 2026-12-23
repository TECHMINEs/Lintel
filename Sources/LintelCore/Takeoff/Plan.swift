import Foundation

/// Everything Lintel read from one sheet.
public struct Plan: Sendable {
    public var drawing: Drawing
    public var scale: Scale
    public var openings: [Opening]
    public var schedule: [ScheduleRow]
    /// Door tags on the plan with no door found beside them when it was read.
    public var looseTags: [DoorTag]
    /// How the written sizes voted on the scale, for anyone who wants to check it.
    public var scaleEvidence: ScaleEvidence?
    /// A person measured the scale, and a second measurement agreed with the first.
    public var scaleIsChecked = false
    /// Lines on the sheet whose real lengths a person gave, and which agree with the scale.
    public var measuredLines: [Segment] = []

    /// Whether anything was measured that runs roughly this way. A line at 45 degrees speaks for both directions.
    public func isMeasured(along angle: Double) -> Bool { measuredLines.contains { Angle.betweenLines($0.angle, angle) < Angle.radians(50) } }

    /// What it means when a second line, across the first, doesn't fit the scale of a photo. Nil when that isn't the case.
    public func squeeze(along line: Segment, millimetres: Double) -> String? {
        let now = line.length * scale.millimetresPerUnit
        guard drawing.isPhoto, scale.source == .manual, !measuredLines.isEmpty, !isMeasured(along: line.angle), now > 0 else { return nil }
        let p = (millimetres / now - 1) * 100
        guard abs(p) >= 1.2, abs(p) < 20 else { return nil }
        return "This way the photo is \(String(format: "%.1f", abs(p)))% \(p > 0 ? "shorter" : "longer") than the other way. No one scale fits both. Take the photo again with its corners exactly on the sheet's, or measure the doors that lie this way on site."
    }

    public init(drawing: Drawing, scale: Scale, openings: [Opening] = [], schedule: [ScheduleRow] = [], orphanTags: [DoorTag] = []) {
        self.drawing = drawing; self.scale = scale; self.openings = openings; self.schedule = schedule; looseTags = orphanTags
        link()
    }

    /// Tags still waiting for a door. One added by hand, or tagged by hand, answers a loose tag of the same name.
    public var orphanTags: [DoorTag] {
        var answers = openings.filter { $0.addedByHand || $0.decision.tag != nil }.compactMap(\.tag)
        return looseTags.filter { t in
            guard let i = answers.firstIndex(of: t.name) else { return true }
            answers.remove(at: i)
            return false
        }
    }

    /// Gives every door its line of the schedule. The sheet's own schedule comes before `others`, from elsewhere in the set.
    public mutating func link(_ others: [ScheduleRow] = []) {
        // A list gives every door its size itself.
        guard drawing.list == nil else { return }
        let rows = Dictionary((schedule + others).map { ($0.tag, $0) }, uniquingKeysWith: { a, _ in a })
        for i in openings.indices {
            openings[i].scheduled = openings[i].tag.flatMap { rows[$0] }
            openings[i].scaleIsSure = scale.isTrusted
        }
    }

    /// Reads a sheet from start to finish. Pass a scale to use it instead of the one worked out from the drawing.
    ///
    /// A sheet that was read but shows no doors and no sizes gives an empty plan with an unknown scale. That is a result,
    /// not a failure: failures are thrown while the file is being opened.
    public static func read(_ drawing: Drawing, scale given: Scale? = nil, detector: DoorDetector = DoorDetector()) -> Plan {
        if let list = drawing.list { return listed(list, in: drawing) }
        let (own, evidence) = ScaleReader.examine(drawing)
        guard let scale = given ?? own else {
            return Plan(drawing: drawing, scale: Scale(millimetresPerUnit: 1, source: .unknown), orphanTags: TagReader.tags(drawing))
        }
        let k = scale.millimetresPerUnit
        let doors = detector.doors(in: drawing, millimetresPerUnit: k)
        let schedule = TagReader.schedule(drawing)

        // Tags inside the schedule table are not doors on the plan.
        let table = scheduleArea(drawing, schedule)
        let tags = TagReader.tags(drawing).filter { !(table?.contains($0.at) ?? false) }
        let (byDoor, unused) = TagReader.assign(tags, to: doors.filter { $0.kind != .lift }, millimetresPerUnit: k, lines: drawing)
        // An enlarged detail or a key plan on the same sheet has dimensions of its own, which agree on a scale of their own.
        let elsewhere = Self.otherScales(evidence, doors, main: k, drawing)

        let finder = RoomFinder(drawing, doors: doors, millimetresPerUnit: k)
        let openings = doors.map { d -> Opening in
            let tag = byDoor[d.id]?.name
            let n = d.opensToward ?? d.opening.direction.perpendicular
            let step = 450 / k, m = d.opening.midpoint
            var o = Opening(
                door: d, tag: tag, drawnWidth: (d.width * k).rounded(),
                into: finder.room(from: m + n * step, leaving: d.opening, toward: n),
                from: finder.room(from: m - n * step, leaving: d.opening, toward: n * -1)
            )
            o.tagSpot = byDoor[d.id]?.at
            o.tagHeight = byDoor[d.id]?.height ?? 0
            o.tagDoubts = byDoor[d.id]?.others ?? []
            o.otherScale = elsewhere[d.id]
            return o
        }
        var plan = Plan(drawing: drawing, scale: scale, openings: openings, schedule: schedule, orphanTags: unused)
        plan.scaleEvidence = evidence
        return plan
    }

    /// Doors that belong to a part of the sheet with another scale, such as a joinery detail, and that scale.
    ///
    /// Dimensions stand beside what they measure. So a door goes with whichever dimensions are nearest to the piece of drawing it
    /// is part of. When that piece is the whole sheet, because lines join everything up, it goes with the sheet.
    static func otherScales(_ e: ScaleEvidence?, _ doors: [Door], main k: Double, _ d: Drawing) -> [Int: String] {
        guard let e, let mine = e.options.first(where: { abs(log($0.millimetresPerUnit / k)) < 0.03 }) else { return [:] }
        let others = (e.options + [e.secondScale].compactMap { $0 }).filter { abs(log($0.millimetresPerUnit / k)) > 0.2 && $0.sightings.count >= 3 }
        guard !others.isEmpty, !doors.isEmpty else { return [:] }
        func gap(_ b: Box, _ o: ScaleEvidence.Option) -> Double {
            o.sightings.map { s in let m = Box([s.from, s.to]); return Point(max(0, m.minX - b.maxX, b.minX - m.maxX), max(0, m.minY - b.maxY, b.minY - m.maxY)).length }.min() ?? .infinity
        }
        let finder = SwingFinder(d, millimetresPerUnit: k)
        var out: [Int: String] = [:], known: [Box] = []
        for door in doors {
            let mid = door.opening.midpoint, area = known.first { $0.contains(mid) } ?? finder.piece(of: door, among: doors, near: 300 / k, most: .infinity, lines: 60_000) ?? d.bounds
            known.append(area)
            let near = gap(area, mine)
            if let o = others.min(by: { gap(area, $0) < gap(area, $1) }), gap(area, o) < near { out[door.id] = Scale(millimetresPerUnit: o.millimetresPerUnit, source: .unknown).ratio(paperUnit: d.paperUnit) ?? "another scale" }
        }
        return out
    }

    private static func scheduleArea(_ d: Drawing, _ rows: [ScheduleRow]) -> Box? {
        guard rows.count >= 2 else { return nil }
        let names = Set(rows.map(\.tag))
        // The table is the column where scheduled tags stack up on one x.
        let hits = d.texts.filter { t in TagReader.name(t.text.split(separator: " ").first.map(String.init) ?? "").map(names.contains) ?? false }
        var best: [TextRun] = []
        for h in hits {
            let column = hits.filter { abs($0.box.minX - h.box.minX) < 1.5 * h.height || abs($0.center.x - h.center.x) < 0.6 * h.height }
            if column.count > best.count { best = column }
        }
        guard best.count >= 2 else { return nil }
        var b = Box.empty
        for t in best { b.add(t.box) }
        return b.insetBy(-0.8 * (best[0].height))
    }
}
