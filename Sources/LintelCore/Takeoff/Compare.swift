import Foundation

/// What happened to the doors between two issues of the same sheet.
public struct Change: Identifiable, Sendable, Hashable {
    public enum Kind: String, Sendable, CaseIterable {
        case removed, added, resized, rehung, retagged, moved

        public var title: String {
            switch self {
            case .removed: "Removed"
            case .added: "Added"
            case .resized: "New size"
            case .rehung: "Hung the other way"
            case .retagged: "New tag"
            case .moved: "Moved"
            }
        }
    }

    public var id: String { "\(kind.rawValue)-\(before ?? 0)-\(after ?? 0)" }
    public var kind: Kind
    public var before: Int?
    public var after: Int?
    public var title: String
    public var detail: String
    /// Where it is, in the units of the new sheet.
    public var spot: Point
}

public struct Comparison: Sendable {
    public var changes: [Change]
    public var unchanged: Int
    /// How far the old sheet had to be shifted to lie on the new one, in the new sheet's units.
    public var shift: Point

    /// Lays the old issue over the new one and lists every difference.
    ///
    /// Sheets get replotted a little off, so the shift is found first: the one that puts the most old doors on new ones.
    public static func between(_ old: Plan, _ new: Plan) -> Comparison {
        let ratio = old.scale.millimetresPerUnit / new.scale.millimetresPerUnit
        let mm = new.scale.millimetresPerUnit
        let a = old.openings.filter(\.isOrdered), b = new.openings.filter(\.isOrdered)
        let from = a.map { $0.door.opening.midpoint * ratio }, to = b.map { $0.door.opening.midpoint }

        let shift = Self.shift(from, to, near: 120 / mm)

        // Same place first, then the same tag not far away, which means it moved.
        var pairs: [(Int, Int, Double)] = []
        for i in a.indices { for j in b.indices {
            let d = (from[i] + shift).distance(to: to[j]) * mm
            if d < 450 { pairs.append((i, j, d)) }
            else if d < 2600, a[i].tag != nil, a[i].tag == b[j].tag, a[i].door.kind == b[j].door.kind { pairs.append((i, j, d + 10_000)) }
        } }
        pairs.sort { $0.2 < $1.2 }
        var usedA = Set<Int>(), usedB = Set<Int>(), chosen: [(i: Int, j: Int, d: Double, still: Double)] = []
        for (i, j, d) in pairs where !usedA.contains(i) && !usedB.contains(j) {
            usedA.insert(i); usedB.insert(j)
            chosen.append((i, j, d, d >= 450 ? d - 10_000 : Self.step(a[i].door.opening, b[j].door.opening, ratio, shift) * mm))
        }
        // How far doors lie apart that nobody has touched, because no two plots are quite alike. A door has moved when it lies clearly further.
        let usual = chosen.map(\.still).sorted(), slack = max(60, 3 * (usual.isEmpty ? 0 : usual[usual.count / 2]) + 40)
        var changes: [Change] = [], same = 0
        for (i, j, _, still) in chosen {
            let x = a[i], y = b[j], who = y.tag ?? "Door \(y.id)"
            var found: [(Change.Kind, String)] = []
            if abs(x.width - y.width) > Checker.tolerance || x.door.kind != y.door.kind {
                found.append((.resized, x.door.kind == y.door.kind ? "\(Int(x.width)) → \(Int(y.width)) mm" : "\(x.door.kind.title) \(Int(x.width)) → \(y.door.kind.title.lowercased()) \(Int(y.width)) mm"))
            }
            if x.door.swings, y.door.swings, x.door.kind == y.door.kind {
                if let c = x.closing, let e = y.closing, c != e { found.append((.rehung, "\(HandNaming.indian.label(c)) → \(HandNaming.indian.label(e))")) }
                else if let n = x.door.opensToward, let m = y.door.opensToward, n.dot(m) < 0 {
                    // Both the hinge side and the opening side changed, so the hand is the same but the door faces the other way.
                    found.append((.rehung, "Same hand, now opens to the other side"))
                }
            }
            if x.tag != y.tag { found.append((.retagged, "\(x.tag ?? "no tag") → \(y.tag ?? "no tag")")) }
            if still > slack { found.append((.moved, "By about \(Int((still / 50).rounded() * 50)) mm")) }
            if found.isEmpty { same += 1 }
            for (kind, detail) in found {
                changes.append(Change(kind: kind, before: x.id, after: y.id, title: who, detail: detail, spot: to[j]))
            }
        }
        func about(_ o: Opening) -> String { "\(o.door.kind.title), \(Int(o.width)) mm" + (o.into.map { ", into \($0)" } ?? "") }
        for i in a.indices where !usedA.contains(i) {
            changes.append(Change(kind: .removed, before: a[i].id, after: nil, title: a[i].tag ?? "Door \(a[i].id)", detail: about(a[i]), spot: from[i] + shift))
        }
        for j in b.indices where !usedB.contains(j) {
            changes.append(Change(kind: .added, before: nil, after: b[j].id, title: b[j].tag ?? "Door \(b[j].id)", detail: about(b[j]), spot: to[j]))
        }
        let rank = Dictionary(uniqueKeysWithValues: Change.Kind.allCases.enumerated().map { ($1, $0) })
        changes.sort { rank[$0.kind]! != rank[$1.kind]! ? rank[$0.kind]! < rank[$1.kind]! : $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        return Comparison(changes: changes, unchanged: same, shift: shift)
    }

    /// How far a door went: the way of the jamb that moved least, since a door that is only made wider keeps one of them.
    private static func step(_ old: Segment, _ new: Segment, _ ratio: Double, _ shift: Point) -> Double {
        let a = old.a * ratio + shift, b = old.b * ratio + shift
        let straight = (a.distance(to: new.a), b.distance(to: new.b)), crossed = (a.distance(to: new.b), b.distance(to: new.a))
        return max(straight.0, straight.1) <= max(crossed.0, crossed.1) ? min(straight.0, straight.1) : min(crossed.0, crossed.1)
    }

    /// The shift that lays the most old doors on new ones.
    ///
    /// Every old door is tried against every new one, and shifts that come out alike are counted together. Only the most frequent are
    /// then looked at closely, so that a sheet with hundreds of doors takes no longer than a moment.
    private static func shift(_ from: [Point], _ to: [Point], near: Double) -> Point {
        guard !from.isEmpty, !to.isEmpty else { return .zero }
        struct Cell: Hashable { var x: Int, y: Int }
        var votes: [Cell: [Point]] = [:]
        for p in from { for q in to { let s = q - p; votes[Cell(x: Int((s.x / near).rounded(.down)), y: Int((s.y / near).rounded(.down))), default: []].append(s) } }
        func around(_ c: Cell) -> Int { (-1...1).reduce(0) { n, dx in n + (-1...1).reduce(0) { $0 + (votes[Cell(x: c.x + dx, y: c.y + $1)]?.count ?? 0) } } }
        let index = SpatialIndex(boxes: to.map { Box([$0]) })
        var best = (count: 0, spread: Double.infinity, shift: Point.zero)
        for c in votes.keys.map({ ($0, around($0)) }).sorted(by: { ($1.1, $0.0.x, $0.0.y) < ($0.1, $1.0.x, $1.0.y) }).prefix(12) {
            for s in votes[c.0]!.prefix(40) {
                var count = 0, spread = 0.0
                for p in from { if let d = index.query(around: p + s, radius: near).map({ to[$0].distance(to: p + s) }).min(), d < near { count += 1; spread += d } }
                if count > best.count || (count == best.count && (spread < best.spread - 1e-9 || (abs(spread - best.spread) <= 1e-9 && s.length < best.shift.length))) { best = (count, spread, s) }
            }
        }
        return best.shift
    }
}

/// Two issues of a whole set of drawings, sheet by sheet.
public struct SetComparison: Sendable {
    public struct Sheet: Sendable, Identifiable {
        public var id: String { "\(before ?? -1)|\(after ?? -1)" }
        /// Which sheet of the old set and which of the new, counted from 0. Nil when there is none.
        public var before: Int?
        public var after: Int?
        public var name: String
        public var comparison: Comparison?
    }
    public var sheets: [Sheet]
    public var changes: Int { sheets.reduce(0) { $0 + ($1.comparison?.changes.count ?? 0) } }
    public var unchanged: Int { sheets.reduce(0) { $0 + ($1.comparison?.unchanged ?? 0) } }
    public func sheet(after n: Int) -> Sheet? { sheets.first { $0.after == n } }

    /// Sheets go together by their titles. One whose title changed goes with the sheet its doors lie on best.
    public static func between(_ old: [(name: String, plan: Plan)], _ new: [(name: String, plan: Plan)]) -> SetComparison {
        var pairs: [Int: Int] = [:], left = Set(old.indices)
        let was = old.map { key($0.name) }, now = new.map { key($0.name) }
        for (n, k) in now.enumerated() where !k.isEmpty && now.filter({ $0 == k }).count == 1 {
            let same = was.indices.filter { was[$0] == k }
            if same.count == 1 { pairs[n] = same[0]; left.remove(same[0]) }
        }
        var likely: [(Double, Int, Int)] = []
        for n in new.indices where pairs[n] == nil { for o in left {
            // Two single sheets are two issues of one thing, whatever they are called.
            if old.count == 1, new.count == 1 { likely.append((1, n, o)); continue }
            let c = Comparison.between(old[o].plan, new[n].plan), most = max(old[o].plan.openings.count, new[n].plan.openings.count)
            likely.append((most == 0 ? 0 : Double(c.unchanged) / Double(most) - 0.001 * Double(abs(o - n)), n, o))
        } }
        for (score, n, o) in likely.sorted(by: { $0.0 > $1.0 }) where score > 0.4 && pairs[n] == nil && left.contains(o) { pairs[n] = o; left.remove(o) }
        var out = new.indices.map { n in Sheet(before: pairs[n], after: n, name: new[n].name, comparison: pairs[n].map { Comparison.between(old[$0].plan, new[n].plan) }) }
        out += left.sorted().map { Sheet(before: $0, after: nil, name: old[$0].name, comparison: nil) }
        return SetComparison(sheets: out)
    }

    /// A title without what changes from one issue to the next.
    static func key(_ s: String) -> String {
        s.uppercased().replacingOccurrences(of: #"\b(REV(ISION)?|ISSUE|R)\b[\s.:_-]*[A-Z0-9]{0,3}\b"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"\b\d{1,2}[./-]\d{1,2}[./-]\d{2,4}\b"#, with: " ", options: .regularExpression)
            .split { !$0.isLetter && !$0.isNumber }.joined(separator: " ")
    }
}

/// What another issue does to one line of the order.
public struct OrderChange: Sendable, Identifiable, Hashable {
    public var id: String
    public var line: OrderLine
    public var before: Hands, after: Hands

    public struct Hands: Sendable, Hashable {
        public var clockwise = 0, anticlockwise = 0, unhanded = 0
        public var quantity: Int { clockwise + anticlockwise + unhanded }
        init(_ l: OrderLine?) { if let l { clockwise = l.clockwise; anticlockwise = l.anticlockwise; unhanded = l.unhanded } }
    }

    /// Every line whose number, or number of either hand, is another one now. Both orders are worked out by the same rules.
    public static func between(_ old: Order, _ new: Order) -> [OrderChange] {
        let was = Dictionary(old.lines.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }), now = Dictionary(new.lines.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let order = new.lines.map(\.id) + old.lines.map(\.id).filter { now[$0] == nil }
        return order.compactMap { id in
            let a = Hands(was[id]), b = Hands(now[id])
            guard a != b, let l = now[id] ?? was[id] else { return nil }
            return OrderChange(id: id, line: l, before: a, after: b)
        }
    }

    /// "62 becomes 56: 4 fewer clockwise (5), 2 fewer anticlockwise (6)".
    public func words(_ hands: HandWords) -> String {
        let n = after.quantity == before.quantity ? "Still \(after.quantity)" : before.quantity == 0 ? "\(after.quantity) new" : after.quantity == 0 ? "None left of \(before.quantity)" : "\(before.quantity) becomes \(after.quantity)"
        func word(_ c: Closing) -> String { String(hands.count(1, c).dropFirst(2)) }
        let by = [(after.clockwise - before.clockwise, word(.clockwise)), (after.anticlockwise - before.anticlockwise, word(.anticlockwise)), (after.unhanded - before.unhanded, "without a hand")]
            .filter { $0.0 != 0 && (line.kind == .single || line.kind == .unequal) }.map { "\(abs($0.0)) \($0.0 > 0 ? "more" : "fewer") \($0.1)" }
        return by.isEmpty ? n : "\(n): \(by.joined(separator: ", "))"
    }
}

extension SetComparison {
    /// The whole report in plain words, to send on or to keep.
    public func text(title: String, against: String, order: [OrderChange], hands: HandWords) -> String {
        var out = ["\(title), against \(against)", "\(changes) change\(changes == 1 ? "" : "s"), \(unchanged) door\(unchanged == 1 ? "" : "s") as before", ""]
        for s in sheets {
            let list = s.comparison?.changes ?? []
            if s.before == nil { out += ["\(s.name): a new sheet", ""]; continue }
            if s.after == nil { out += ["\(s.name): no longer in the set", ""]; continue }
            guard !list.isEmpty else { continue }
            if sheets.count > 1 { out.append(s.name) }
            out += list.map { "- \($0.title): \($0.kind.title.lowercased()). \($0.detail)" } + [""]
        }
        if !order.isEmpty { out += ["What it does to the order"] + order.map { "- \($0.line.tag ?? "No tag"), \($0.line.kind.title.lowercased()) \($0.line.sizeText): \($0.words(hands))" } }
        return out.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
