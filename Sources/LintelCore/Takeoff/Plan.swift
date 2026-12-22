import Foundation

/// A door with everything the sheet says about it.
public struct Opening: Identifiable, Codable, Sendable {
    public enum Review: String, Codable, Sendable { case pending, accepted, rejected }

    public var id: Int { door.id }
    public var door: Door
    public var tag: String?
    /// Where the tag is written on the plan, and how tall its letters are.
    public var tagSpot: Point?
    public var tagHeight = 0.0
    /// Opening width in millimetres, as drawn.
    public var drawnWidth: Double
    /// Set by a person, and used instead of the drawn width.
    public var widthOverride: Double?
    /// From the schedule, or typed in. Plans show no heights.
    public var height: Double?
    /// The room the leaves open into, and the one behind.
    public var into: String?
    public var from: String?
    public var review: Review = .pending
    public var addedByHand = false

    public var width: Double { widthOverride ?? drawnWidth }
    public var closing: Closing? { door.closing }
    /// Too doubtful to order until a person says yes or no.
    public var isUnsure: Bool { review == .pending && door.confidence < Opening.sureness && door.kind != .lift }
    public static let sureness = 0.75
    /// Rejected finds, doubtful ones and lift doors never reach an order.
    public var isOrdered: Bool { review != .rejected && !isUnsure && door.kind != .lift }

    public init(door: Door, tag: String? = nil, drawnWidth: Double, height: Double? = nil, into: String? = nil, from: String? = nil) {
        self.door = door; self.tag = tag; self.drawnWidth = drawnWidth; self.height = height; self.into = into; self.from = from
    }
}

/// Everything Lintel read from one sheet.
public struct Plan: Sendable {
    public var drawing: Drawing
    public var scale: Scale
    public var openings: [Opening]
    public var schedule: [ScheduleRow]
    /// Door tags on the plan with no door found beside them.
    public var orphanTags: [DoorTag]

    public init(drawing: Drawing, scale: Scale, openings: [Opening] = [], schedule: [ScheduleRow] = [], orphanTags: [DoorTag] = []) {
        self.drawing = drawing; self.scale = scale; self.openings = openings; self.schedule = schedule; self.orphanTags = orphanTags
    }

    /// Reads a sheet from start to finish. Pass a scale to use it instead of the one worked out from the drawing.
    public static func read(_ drawing: Drawing, scale given: Scale? = nil, detector: DoorDetector = DoorDetector()) -> Plan? {
        guard let scale = given ?? ScaleReader.read(drawing) else { return nil }
        let k = scale.millimetresPerUnit
        let doors = detector.doors(in: drawing, millimetresPerUnit: k)
        let schedule = TagReader.schedule(drawing)
        let sizes = Dictionary(schedule.map { ($0.tag, $0) }, uniquingKeysWith: { a, _ in a })

        // Tags inside the schedule table are not doors on the plan.
        let table = scheduleArea(drawing, schedule)
        let tags = TagReader.tags(drawing).filter { !(table?.contains($0.at) ?? false) }
        let (byDoor, unused) = TagReader.assign(tags, to: doors.filter { $0.kind != .lift }, millimetresPerUnit: k)

        let finder = RoomFinder(drawing, doors: doors, millimetresPerUnit: k)
        let openings = doors.map { d -> Opening in
            let tag = byDoor[d.id]?.name
            let n = d.opensToward ?? d.opening.direction.perpendicular
            let step = 450 / k, m = d.opening.midpoint
            var o = Opening(
                door: d, tag: tag, drawnWidth: (d.width * k).rounded(), height: tag.flatMap { sizes[$0]?.height },
                into: finder.room(from: m + n * step, leaving: d.opening, toward: n),
                from: finder.room(from: m - n * step, leaving: d.opening, toward: n * -1)
            )
            o.tagSpot = byDoor[d.id]?.at
            o.tagHeight = byDoor[d.id]?.height ?? 0
            return o
        }
        return Plan(drawing: drawing, scale: scale, openings: openings, schedule: schedule, orphanTags: unused)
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
