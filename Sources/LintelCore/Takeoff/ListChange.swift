import Foundation

extension SheetRecord {
    /// What was decided about the doors of a list, laid out for the doors of the list that follows it.
    ///
    /// A door that is still on the list goes along with its number, its site size and its notes. Where the list now gives it another size or
    /// hand, the new one stands, and what was measured and noted in the building goes along, because the opening there is the same one.
    /// What belonged to a door that is no longer on the list comes back as lost when it is laid over the new plan, so that somebody is told.
    public func carried(from old: Plan, to new: Plan) -> SheetRecord {
        let was = old.openings.filter { !$0.addedByHand }
        var free = Set(was.indices), partner: [Int: (old: Int, same: Bool)] = [:]
        func pair(same: Bool, _ key: (Opening) -> [String]?) {
            let theirs = Dictionary(grouping: new.openings.indices.filter { partner[$0] == nil && key(new.openings[$0]) != nil }) { key(new.openings[$0])! }
            let ours = Dictionary(grouping: free.filter { key(was[$0]) != nil }) { key(was[$0])! }
            for (k, places) in theirs {
                // When fewer are left than there were, the ones that were rejected go first, and one that was measured in the building goes last.
                let stay = (ours[k] ?? []).sorted { (was[$0].standing, $0) < (was[$1].standing, $1) }.prefix(places.count).sorted()
                for (place, mine) in zip(places, stay) { partner[place] = (mine, same); free.remove(mine) }
            }
        }
        func size(_ o: Opening) -> String { "\(Int(o.drawnWidth)) \(Int(o.scheduled?.height ?? 0))" }
        pair(same: true) { [$0.readTag ?? "", $0.read.kind.rawValue, size($0), $0.read.hand?.rawValue ?? ""] }
        pair(same: false) { [$0.readTag ?? "", $0.read.kind.rawValue, size($0)] }
        pair(same: false) { o in o.readTag.map { [$0, o.read.kind.rawValue] } }

        var r = self, next = ((doors + old.openings.map { DoorRecord(number: $0.id, at: .init(0, 0), span: 0) }).map(\.number).max() ?? 0) + 1
        r.millimetresPerUnit = nil; r.measured = nil; r.scaleIsChecked = false; r.checked = nil
        r.doors = new.openings.indices.map { k in
            let o = new.openings[k]
            guard let p = partner[k] else { defer { next += 1 }; return DoorRecord(number: next, at: o.read.opening.midpoint, span: o.read.width, decision: o.decision) }
            let before = was[p.old], move = o.read.opening.a - before.read.opening.a
            var d = p.same ? before.decision : o.decision
            if p.same { d.leaves = d.leaves?.map { Leaf(hinge: $0.hinge + move, latch: $0.latch + move, tip: $0.tip + move) } }
            else {
                let b = before.decision
                d.site = b.site; d.note = b.note; d.lock = b.lock; d.into = b.into; d.from = b.from; d.copies = b.copies; d.reason = b.reason
                if b.review == .rejected { d.review = .rejected; d.accepted = nil }
            }
            return DoorRecord(number: before.id, at: o.read.opening.midpoint, span: o.read.width, decision: d)
        }
        r.doors += doors.filter { $0.added != nil }
        // Too far off for any door to be taken for it.
        r.doors += free.sorted().filter { was[$0].saysMore }.map { DoorRecord(number: was[$0].id, at: Point(-1e7, 0), span: 1, decision: was[$0].decision) }
        return r
    }
}

private extension Opening {
    /// Somebody did more with it than read it off the list.
    var saysMore: Bool {
        var d = decision
        d.review = .pending; d.accepted = nil; d.reason = nil
        return review != .rejected && !d.isEmpty
    }
    /// How soon it goes when there are fewer of its kind: a rejected one before a plain one, and one with work on it last.
    var standing: Int { review == .rejected ? 2 : saysMore ? 0 : 1 }
}

extension DoorRecord {
    /// What would be missing if it were forgotten, in words.
    public var inWords: String {
        guard let d = decision else { return "" }
        func n(_ v: Double) -> String { "\(Int(v.rounded()))" }
        let site: String? = d.site.flatMap { s in
            switch (s.width, s.height) {
            case (let w?, let h?): "measured \(n(w)) x \(n(h)) mm in the building"
            case (let w?, nil): "measured \(n(w)) mm wide in the building"
            case (nil, let h?): "measured \(n(h)) mm high in the building"
            default: nil
            }
        }
        return [site, d.accepted.map { "accepted as \([$0.tag, $0.height.map { h in "\(n(d.accepted!.width)) x \(n(h)) mm" } ?? "\(n($0.width)) mm wide"].compactMap { $0 }.joined(separator: ", "))" }, d.note.map { "with the note “\($0)”" }].compactMap { $0 }.joined(separator: ", ")
    }
}
