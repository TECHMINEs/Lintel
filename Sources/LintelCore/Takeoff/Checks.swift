import Foundation

/// Something on the sheet that would become a wrong door if nobody noticed.
public struct Finding: Identifiable, Hashable, Codable, Sendable {
    public enum Kind: String, Codable, Sendable, CaseIterable {
        case sizeDiffersFromSchedule, tagHasTwoSizes, countDiffersFromSchedule, tagWithoutDoor, doorWithoutTag, tagNotScheduled, swingsCollide, narrow, unsure
    }

    public enum Weight: Int, Codable, Sendable, Comparable {
        case note, check, wrong
        public static func < (a: Weight, b: Weight) -> Bool { a.rawValue < b.rawValue }
    }

    public var id: String { "\(kind.rawValue)|\(subject)|\(openings.map(String.init).joined(separator: ","))" }
    public var kind: Kind
    public var weight: Weight
    /// The tag or door it concerns.
    public var subject: String
    public var title: String
    public var detail: String
    public var openings: [Int]
    /// Where to look when no door is involved.
    public var spot: Point?
    /// Title and detail as running text.
    public var sentence: String { title + (title.hasSuffix("?") ? " " : ". ") + detail }
}

/// The narrowest opening a firm accepts for a kind of room. These are house rules, not quotations from a building code.
public struct WidthRule: Codable, Hashable, Sendable {
    public var room: String
    public var least: Double
    public init(_ room: String, _ least: Double) { self.room = room; self.least = least }

    public static let usual = [WidthRule("Toilet", 700), WidthRule("Bath", 700), WidthRule("Powder", 700), WidthRule("Kitchen", 800), WidthRule("Bed", 850), WidthRule("Entrance", 1000)]
}

public enum Checker {
    /// Widths closer than this are the same door drawn by a different hand.
    public static let tolerance = 40.0

    public static func findings(_ plan: Plan, rules: [WidthRule] = WidthRule.usual) -> [Finding] {
        let live = plan.openings.filter(\.isOrdered)
        var out: [Finding] = []
        func mm(_ v: Double) -> String { "\(Int(v.rounded())) mm" }

        let byTag = Dictionary(grouping: live.filter { $0.tag != nil }, by: { $0.tag! })
        let rows = Dictionary(plan.schedule.map { ($0.tag, $0) }, uniquingKeysWith: { a, _ in a })

        for (tag, group) in byTag.sorted(by: { $0.key.localizedStandardCompare($1.key) == .orderedAscending }) {
            if let row = rows[tag] {
                let off = group.filter { abs($0.width - row.width) > tolerance }
                if !off.isEmpty {
                    let drawn = Set(off.map { mm($0.width) }).sorted().joined(separator: ", ")
                    out.append(Finding(
                        kind: .sizeDiffersFromSchedule, weight: .wrong, subject: tag, title: "\(tag) is drawn at a different size from the schedule",
                        detail: "The schedule says \(mm(row.width)) wide. \(off.count == 1 ? "One is" : "\(off.count) are") drawn \(drawn).", openings: off.map(\.id)))
                }
                if let q = row.quantity, q != group.count {
                    out.append(Finding(
                        kind: .countDiffersFromSchedule, weight: .check, subject: tag, title: "\(tag): \(group.count) on this sheet, \(q) in the schedule",
                        detail: "The schedule may cover other floors, or a door may be missing.", openings: group.map(\.id)))
                }
            } else {
                let widths = group.map(\.width).sorted()
                if let a = widths.first, let b = widths.last, b - a > tolerance {
                    out.append(Finding(
                        kind: .tagHasTwoSizes, weight: .wrong, subject: tag, title: "\(tag) is drawn at more than one size",
                        detail: "Widths run from \(mm(a)) to \(mm(b)). One tag should mean one door.", openings: group.map(\.id)))
                }
                if !rows.isEmpty {
                    out.append(Finding(kind: .tagNotScheduled, weight: .check, subject: tag, title: "\(tag) isn't in the schedule", detail: "It has no height or quantity to order by.", openings: group.map(\.id)))
                }
            }
        }
        for t in plan.orphanTags {
            out.append(Finding(kind: .tagWithoutDoor, weight: .wrong, subject: t.name, title: "\(t.name) has no door beside it",
                               detail: "The tag is on the plan, but no door symbol was found near it. Add the door by hand if it is there.", openings: [], spot: t.at))
        }
        if !byTag.isEmpty {
            for o in live where o.tag == nil {
                out.append(Finding(kind: .doorWithoutTag, weight: .check, subject: "Door \(o.id)", title: "Door \(o.id) has no tag",
                                   detail: "\(o.door.kind.title), \(mm(o.width))\(o.into.map { ", opening into \($0)" } ?? "").", openings: [o.id]))
            }
        }
        for (i, a) in live.enumerated() {
            for b in live[(i + 1)...] where a.door.bounds.intersects(b.door.bounds) && a.door.swings && b.door.swings {
                if collide(a.door, b.door) {
                    out.append(Finding(kind: .swingsCollide, weight: .check, subject: "Doors \(a.id) and \(b.id)", title: "\(name(a)) and \(name(b)) can hit each other",
                                       detail: "Their swings overlap. Turning one round usually fixes it.", openings: [a.id, b.id]))
                }
            }
        }
        for o in live where o.door.kind == .single {
            let names = [o.into, o.from].compactMap { $0 }
            guard let rule = rules.filter({ r in names.contains { $0.localizedCaseInsensitiveContains(r.room) } }).min(by: { $0.least < $1.least }),
                  o.width < rule.least - tolerance / 2 else { continue }
            out.append(Finding(kind: .narrow, weight: .check, subject: name(o), title: "\(name(o)) is narrow for a \(rule.room.lowercased())",
                               detail: "It is drawn \(mm(o.width)). Your rule for this room is \(mm(rule.least)).", openings: [o.id]))
        }
        for o in plan.openings where o.isUnsure {
            out.append(Finding(kind: .unsure, weight: .check, subject: "Door \(o.id)", title: "Is door \(o.id) a door?",
                               detail: "Lintel is only \(Int(o.door.confidence * 100))% sure, so it stays off the order until you accept it.", openings: [o.id]))
        }
        return out.sorted { $0.weight != $1.weight ? $0.weight > $1.weight : $0.id.localizedStandardCompare($1.id) == .orderedAscending }
    }

    static func name(_ o: Opening) -> String { o.tag.map { "\($0) (door \(o.id))" } ?? "Door \(o.id)" }

    /// True when a point of one leaf's sweep lies well inside the other's.
    static func collide(_ a: Door, _ b: Door) -> Bool {
        func inside(_ p: Point, _ l: Leaf) -> Bool {
            let v = p - l.hinge
            guard v.length < l.width * 0.96, v.length > l.width * 0.08 else { return false }
            let open = (l.tip - l.hinge).angle, turn = Angle.wrap((l.latch - l.hinge).angle - open), at = Angle.wrap(v.angle - open)
            return turn >= 0 ? at > 0.05 && at < turn - 0.05 : at < -0.05 && at > turn + 0.05
        }
        func samples(_ l: Leaf) -> [Point] {
            let open = (l.tip - l.hinge).angle, turn = Angle.wrap((l.latch - l.hinge).angle - open)
            return (1..<8).flatMap { i in [0.55, 0.8, 1.0].map { l.hinge + Point.polar(l.width * $0, open + turn * Double(i) / 8) } }
        }
        for la in a.leaves { for lb in b.leaves where samples(la).contains(where: { inside($0, lb) }) || samples(lb).contains(where: { inside($0, la) }) { return true } }
        return false
    }
}
