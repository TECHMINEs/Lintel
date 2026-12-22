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

        var best = (count: 0, spread: Double.infinity, shift: Point.zero)
        let near = 120 / mm
        for p in from {
            for q in to {
                let shift = q - p
                var count = 0, spread = 0.0
                for r in from {
                    let d = to.map { $0.distance(to: r + shift) }.min() ?? .infinity
                    if d < near { count += 1; spread += d }
                }
                if count > best.count || (count == best.count && (spread < best.spread - 1e-9 || (abs(spread - best.spread) <= 1e-9 && shift.length < best.shift.length))) {
                    best = (count, spread, shift)
                }
            }
        }

        // Same place first, then the same tag not far away, which means it moved.
        var pairs: [(Int, Int, Double)] = []
        for i in a.indices { for j in b.indices {
            let d = (from[i] + best.shift).distance(to: to[j]) * mm
            if d < 450 { pairs.append((i, j, d)) }
            else if d < 2600, a[i].tag != nil, a[i].tag == b[j].tag, a[i].door.kind == b[j].door.kind { pairs.append((i, j, d + 10_000)) }
        } }
        pairs.sort { $0.2 < $1.2 }
        var usedA = Set<Int>(), usedB = Set<Int>(), changes: [Change] = [], same = 0
        for (i, j, d) in pairs where !usedA.contains(i) && !usedB.contains(j) {
            usedA.insert(i); usedB.insert(j)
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
            if d >= 450 { found.append((.moved, "By about \(Int(((d - 10_000) / 50).rounded() * 50)) mm")) }
            if found.isEmpty { same += 1 }
            for (kind, detail) in found {
                changes.append(Change(kind: kind, before: x.id, after: y.id, title: who, detail: detail, spot: to[j]))
            }
        }
        func about(_ o: Opening) -> String { "\(o.door.kind.title), \(Int(o.width)) mm" + (o.into.map { ", into \($0)" } ?? "") }
        for i in a.indices where !usedA.contains(i) {
            changes.append(Change(kind: .removed, before: a[i].id, after: nil, title: a[i].tag ?? "Door \(a[i].id)", detail: about(a[i]), spot: from[i] + best.shift))
        }
        for j in b.indices where !usedB.contains(j) {
            changes.append(Change(kind: .added, before: nil, after: b[j].id, title: b[j].tag ?? "Door \(b[j].id)", detail: about(b[j]), spot: to[j]))
        }
        let rank = Dictionary(uniqueKeysWithValues: Change.Kind.allCases.enumerated().map { ($1, $0) })
        changes.sort { rank[$0.kind]! != rank[$1.kind]! ? rank[$0.kind]! < rank[$1.kind]! : $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        return Comparison(changes: changes, unchanged: same, shift: best.shift)
    }
}
