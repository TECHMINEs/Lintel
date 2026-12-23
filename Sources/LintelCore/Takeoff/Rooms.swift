import Foundation

/// Names of spaces, read from the words on the plan.
public struct RoomLabel: Hashable, Sendable {
    public var name: String
    public var at: Point
}

public enum RoomReader {
    private static let words: Set<String> = [
        "ROOM", "BED", "BEDROOM", "TOILET", "BATH", "BATHROOM", "WC", "W.C", "W.C.", "KITCHEN", "LIVING", "DINING", "LOBBY", "HALL", "STORE", "DRESS",
        "DRESSER", "DRAWING", "LAWN", "PORCH", "BALCONY", "TERRACE", "OFFICE", "CABIN", "PANTRY", "UTILITY", "WASH", "PUJA", "POOJA", "TEMPLE", "STUDY",
        "SERVANT", "GUARD", "GARAGE", "PARKING", "DRIVEWAY", "PASSAGE", "CORRIDOR", "FOYER", "LOUNGE", "LIFT", "STAIR", "STAIRCASE", "SHAFT", "DUCT", "ELECTRICAL",
        "MEETING", "CONFERENCE", "RECEPTION", "WAITING", "SERVER", "SHOP", "WARD", "CLASS", "CLASSROOM", "LAB", "LABORATORY", "GYM", "FAMILY", "GUEST", "MASTER",
        "POWDER", "VERANDAH", "COURTYARD", "DECK", "LAUNDRY", "CLOSET", "PLANT", "ENTRANCE", "ENTRY", "PANEL", "CHANGING", "LOCKER", "SECURITY", "SITOUT", "LIBRARY",
    ]

    /// Words that mark a title or a note, even when a room word is in it too.
    private static let titles: Set<String> = ["FLAT", "PLAN", "FLOOR", "SCHEDULE", "SCALE", "HOUSE", "RESIDENCE", "APARTMENT", "ELEVATION", "SECTION", "DETAIL", "SHEET", "PROJECT", "DOOR", "WINDOW"]

    public static func rooms(_ d: Drawing) -> [RoomLabel] {
        d.texts.compactMap { t in
            guard t.text.count >= 2, t.text.count <= 40, TagReader.name(t.text) == nil else { return nil }
            let upper = t.text.uppercased()
            let bits = upper.split(whereSeparator: { !$0.isLetter && $0 != "." }).map(String.init)
            guard bits.contains(where: { words.contains($0) }), bits.count <= 5, !bits.contains(where: { titles.contains($0) }) else { return nil }
            return RoomLabel(name: tidy(t.text), at: t.center)
        }
    }

    /// The name of a room, when a few words are one.
    static func room(_ s: String) -> String? {
        let bits = s.uppercased().split(whereSeparator: { !$0.isLetter && $0 != "." }).map(String.init)
        guard bits.count <= 4, bits.contains(where: { words.contains($0) }), !bits.contains(where: { titles.contains($0) }) else { return nil }
        return tidy(s.uppercased())
    }

    static func tidy(_ s: String) -> String {
        let one = s.split(separator: " ").joined(separator: " ")
        // Drawings shout. Orders needn't.
        return one == one.uppercased() ? one.lowercased().split(separator: " ").map { w in
            ["wc", "w.c.", "w.c"].contains(String(w)) ? w.uppercased() : w.prefix(1).uppercased() + w.dropFirst()
        }.joined(separator: " ") : one
    }
}

/// Answers "which room is on this side of the door?" by looking for the nearest name with the fewest walls between.
struct RoomFinder {
    let rooms: [RoomLabel]
    let lines: [Segment]
    let index: SpatialIndex
    let mm: Double
    /// Lines that are one face of a wall. A bed or a table has no second line a wall's thickness away.
    private let faces: [Bool]

    /// Open leaves are left out of the walls: you can see round a door.
    init(_ d: Drawing, doors: [Door], millimetresPerUnit: Double) {
        let leaves = doors.flatMap(\.leaves).map { Segment($0.hinge, $0.tip) }, near = 110 / millimetresPerUnit
        let leafIndex = SpatialIndex(boxes: leaves.map { Box([$0.a, $0.b]) })
        func isLeaf(_ s: Segment) -> Bool {
            leafIndex.query(around: s.midpoint, radius: near).contains { leaves[$0].distance(to: s.a) < near && leaves[$0].distance(to: s.b) < near }
        }
        rooms = RoomReader.rooms(d)
        mm = 1 / millimetresPerUnit
        var l: [Segment] = []
        for stroke in d.strokes {
            if case .line(let s) = stroke.shape, s.length > 500 / millimetresPerUnit, !isLeaf(s) { l.append(s) }
        }
        lines = l
        let all = SpatialIndex(boxes: l.map { Box([$0.a, $0.b]) }), k = millimetresPerUnit
        index = all
        faces = l.map { s in
            let u = s.direction, n = u.perpendicular
            return all.query(Box([s.a, s.b]).insetBy(-330 / k)).contains { i in
                let t = l[i], apart = abs((t.midpoint - s.a).dot(n)) * k
                guard apart > 60, apart < 330, Angle.betweenLines(t.angle, s.angle) < 0.03 else { return false }
                let a = (t.a - s.a).dot(u), b = (t.b - s.a).dot(u)
                return min(max(a, b), s.length) - max(min(a, b), 0) > 0.5 * min(s.length, t.length)
            }
        }
    }

    func room(from p: Point, leaving wall: Segment, toward n: Point) -> String? {
        var best: (cost: Double, name: String, behind: Bool)?
        for r in rooms {
            let far = r.at.distance(to: p)
            guard far < 9000 * mm, (r.at - wall.midpoint).dot(n) > 0 else { continue }
            let sight = Segment(p, r.at)
            let hit = index.query(Box([p, r.at])).filter { SwingFinder.cross(lines[$0], sight) }
            let cost = far * (1 + 0.9 * Double(min(hit.count, 8)))
            // Both faces of a wall lie between: that name belongs to the room next door.
            if cost < best?.cost ?? .infinity { best = (cost, r.name, hit.count { faces[$0] } >= 2) }
        }
        // A room without a name is left without one. A wrong name on a label sends a door to the wrong place.
        return best.flatMap { $0.behind ? nil : $0.name }
    }
}
