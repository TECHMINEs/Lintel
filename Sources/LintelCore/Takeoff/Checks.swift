import Foundation

/// Something on the sheet that would become a wrong door if nobody noticed.
public struct Finding: Identifiable, Hashable, Codable, Sendable {
    public enum Kind: String, Codable, Sendable, CaseIterable {
        case sizeDiffersFromSchedule, tagHasTwoSizes, tagDiffersAcrossSheets, schedulesDisagree, countDiffersFromSchedule, tagWithoutDoor, doorWithoutTag, tagNotScheduled, tagHardToRead, swingsCollide, narrow, unsure
    }

    public enum Weight: Int, Codable, Sendable, Comparable {
        case note, check, wrong
        public static func < (a: Weight, b: Weight) -> Bool { a.rawValue < b.rawValue }
    }

    public var id: String { "\(sheet.map(String.init) ?? "set")|\(kind.rawValue)|\(subject)|\(openings.map(String.init).joined(separator: ","))" }
    public var kind: Kind
    public var weight: Weight
    /// The tag or door it concerns.
    public var subject: String
    public var title: String
    public var detail: String
    public var openings: [Int]
    /// Where to look when no door is involved.
    public var spot: Point?
    /// The sheet it is on, counted from 0. Nil when it is about several.
    public var sheet: Int? = 0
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

    private static func mm(_ v: Double) -> String { "\(Int(v.rounded())) mm" }
    private static func byName(_ a: String, _ b: String) -> Bool { a.localizedStandardCompare(b) == .orderedAscending }

    public static func findings(_ plan: Plan, rules: [WidthRule] = WidthRule.usual, sheet: Int = 0) -> [Finding] {
        let live = plan.openings.filter(\.isOrdered)
        var out: [Finding] = []
        // With a guessed scale a width that looks wrong may only be measured wrong, so it is a question and not a fault.
        let sure = plan.scale.isTrusted, wrong: Finding.Weight = sure ? .wrong : .check
        let doubt = sure ? "" : " The scale of this sheet isn't certain, so settle that first."

        let byTag = Dictionary(grouping: live.filter { $0.tag != nil }, by: { $0.tag! })
        let rows = Dictionary(plan.schedule.map { ($0.tag, $0) }, uniquingKeysWith: { a, _ in a })

        // Doors that another finding has already spoken of.
        var explained = Set<Int>()
        for (tag, group) in byTag.sorted(by: { byName($0.key, $1.key) }) {
            if let row = group.compactMap(\.scheduled).first ?? rows[tag] {
                // A width set by a person has been decided already.
                let off = group.filter { $0.decision.width == nil && abs($0.drawnWidth - row.width) > tolerance }
                if !off.isEmpty {
                    let drawn = Set(off.map { mm($0.drawnWidth) }).sorted().joined(separator: ", ")
                    out.append(Finding(
                        kind: .sizeDiffersFromSchedule, weight: wrong, subject: tag, title: "\(tag) is drawn at a different size from the schedule",
                        detail: "The schedule says \(mm(row.width)) wide. \(off.count == 1 ? "One is" : "\(off.count) are") drawn \(drawn).\(doubt)", openings: off.map(\.id)))
                }
                let chosen = group.filter { o in o.decision.width.map { abs($0 - row.width) > tolerance } ?? false }
                if !chosen.isEmpty {
                    out.append(Finding(kind: .sizeDiffersFromSchedule, weight: .note, subject: tag, title: "\(tag) was set to a size that isn't in the schedule",
                                       detail: "The schedule says \(mm(row.width)). You set \(Set(chosen.map { mm($0.width) }).sorted().joined(separator: ", ")).", openings: chosen.map(\.id)))
                }
                // A tag without a door is reported by itself, and already explains a door too few.
                if let q = row.quantity, q != group.count, q != group.count + plan.orphanTags.count(where: { $0.name == tag }) {
                    let bare = q > group.count ? live.filter { $0.tag == nil && abs($0.width - row.width) <= tolerance } : [], fits = bare.count == q - group.count
                    if fits { explained.formUnion(bare.map(\.id)) }
                    out.append(Finding(
                        kind: .countDiffersFromSchedule, weight: .check, subject: tag, title: "\(tag): \(group.count) on this sheet, \(q) in the schedule",
                        detail: fits ? "\(bare.count == 1 ? "Door \(bare[0].id) has no tag and is as wide, so it is" : "Doors \(bare.map { String($0.id) }.joined(separator: ", ")) have no tag and are as wide, so they are") probably \(tag)."
                            : "The schedule may cover other floors, or a door may be missing.", openings: fits ? bare.map(\.id) : group.map(\.id)))
                }
            } else {
                let widths = group.map(\.width).sorted()
                if let a = widths.first, let b = widths.last, b - a > tolerance {
                    out.append(Finding(
                        kind: .tagHasTwoSizes, weight: wrong, subject: tag, title: "\(tag) is drawn at more than one size",
                        detail: "Widths run from \(mm(a)) to \(mm(b)). One tag should mean one door.\(doubt)", openings: group.map(\.id)))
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
            for o in live where o.tag == nil && !explained.contains(o.id) {
                out.append(Finding(kind: .doorWithoutTag, weight: .check, subject: "Door \(o.id)", title: "Door \(o.id) has no tag",
                                   detail: "\(o.door.kind.title), \(mm(o.width))\(o.into.map { ", opening into \($0)" } ?? "").", openings: [o.id]))
            }
        }
        for o in live where !o.tagDoubts.isEmpty && o.decision.tag == nil && !o.isAccepted {
            out.append(Finding(kind: .tagHardToRead, weight: .check, subject: name(o), title: "The tag of door \(o.id) was hard to read", detail: "It was taken as \(o.readTag ?? "nothing") and could be \(o.tagDoubts.joined(separator: " or ")).", openings: [o.id]))
        }
        for (i, a) in live.enumerated() {
            for b in live[(i + 1)...] where a.door.bounds.intersects(b.door.bounds) && a.door.swings && b.door.swings {
                if collide(a.door, b.door) {
                    out.append(Finding(kind: .swingsCollide, weight: .check, subject: "Doors \(a.id) and \(b.id)", title: "\(name(a)) and \(name(b)) can hit each other",
                                       detail: "Their swings overlap. Turning one round usually fixes it.", openings: [a.id, b.id]))
                }
            }
        }
        // A door between a bedroom and a space without a name may well be the toilet's, so both sides have to be known.
        var narrow: [String: (rule: WidthRule, doors: [Opening])] = [:]
        for o in live where o.door.kind == .single && (sure || o.decision.width != nil) {
            guard let into = o.into, let from = o.from, let rule = rules.filter({ r in [into, from].contains { $0.localizedCaseInsensitiveContains(r.room) } }).min(by: { $0.least < $1.least }),
                  o.width < rule.least - tolerance / 2 else { continue }
            narrow["\(o.tag ?? "~\(o.id)")|\(rule.room)|\(Int(o.width))", default: (rule, [])].doors.append(o)
        }
        // The same door again and again is one thing to decide, not twenty.
        for (rule, doors) in narrow.sorted(by: { byName($0.key, $1.key) }).map(\.value) {
            let first = doors[0], one = doors.count == 1
            out.append(Finding(kind: .narrow, weight: .check, subject: one ? name(first) : "\(first.tag ?? "") \(Int(first.width))", title: one ? "\(name(first)) is narrow for a \(rule.room.lowercased())" : "\(doors.count) doors marked \(first.tag ?? "") are narrow for a \(rule.room.lowercased())",
                               detail: "\(one ? "It is" : "They are") drawn \(mm(first.width)). Your rule for this room is \(mm(rule.least)).", openings: doors.map(\.id)))
        }
        for o in plan.openings where o.isUnsure {
            out.append(Finding(kind: .unsure, weight: .check, subject: "Door \(o.id)", title: "Is door \(o.id) a door?",
                               detail: "Lintel is only \(Int(o.read.confidence * 100))% sure, so it stays off the order until you accept it.", openings: [o.id]))
        }
        for i in out.indices { out[i].sheet = sheet }
        return out.sorted { $0.weight != $1.weight ? $0.weight > $1.weight : byName($0.id, $1.id) }
    }

    /// Faults that only show when sheets are read side by side.
    ///
    /// The same tag at two sizes is reported with what was measured where. It isn't averaged and nobody is blamed: it may
    /// be the scale of one sheet, a slip in a tag, or two doors that really differ.
    public static func across(_ sheets: [(name: String, plan: Plan)]) -> [Finding] {
        guard sheets.count > 1 else { return [] }
        var out: [Finding] = []
        var seen: [String: [(sheet: String, widths: [Double], ids: [Int])]] = [:], rows: [String: [(sheet: String, row: ScheduleRow)]] = [:]
        for s in sheets {
            for (tag, group) in Dictionary(grouping: s.plan.openings.filter { $0.isOrdered && $0.tag != nil && $0.decision.width == nil && $0.scaleIsSure }, by: { $0.tag! }) {
                seen[tag, default: []].append((s.name, group.map(\.drawnWidth).sorted(), group.map(\.id)))
            }
            for r in s.plan.schedule { rows[r.tag, default: []].append((s.name, r)) }
        }
        for (tag, places) in seen.sorted(by: { byName($0.key, $1.key) }) where places.count > 1 {
            let middles = places.map { ($0.sheet, $0.widths[$0.widths.count / 2], $0.widths.count) }
            guard let low = middles.min(by: { $0.1 < $1.1 }), let high = middles.max(by: { $0.1 < $1.1 }), high.1 - low.1 > tolerance else { continue }
            out.append(Finding(
                kind: .tagDiffersAcrossSheets, weight: .wrong, subject: tag, title: "\(tag) is \(mm(low.1)) on \(low.0) and \(mm(high.1)) on \(high.0)",
                detail: "That is \(mm(high.1 - low.1)) apart, measured on \(middles.map { "\($0.2) door\($0.2 == 1 ? "" : "s") on \($0.0)" }.joined(separator: " and ")). One tag should mean one door.",
                openings: places.flatMap(\.ids), sheet: nil))
        }
        for (tag, said) in rows.sorted(by: { byName($0.key, $1.key) }) where said.count > 1 {
            guard let a = said.first, let b = said.first(where: { abs($0.row.width - a.row.width) > 1 || abs($0.row.height - a.row.height) > 1 }) else { continue }
            func size(_ r: ScheduleRow) -> String { "\(Int(r.width)) x \(Int(r.height))" }
            out.append(Finding(kind: .schedulesDisagree, weight: .wrong, subject: tag, title: "Two schedules give \(tag) different sizes",
                               detail: "\(size(a.row)) on \(a.sheet), \(size(b.row)) on \(b.sheet). Each sheet uses its own.", openings: [], sheet: nil))
        }
        return out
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
