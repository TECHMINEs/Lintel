import Foundation

/// Which lock a door gets, by the room it serves.
public struct LockRule: Codable, Hashable, Sendable {
    /// Matched against room names, so "Bath" covers "Bathroom 2". Empty means every other room.
    public var room: String
    public var lock: String
    public init(_ room: String, _ lock: String) { self.room = room; self.lock = lock }

    public static let usual = [
        LockRule("Toilet", "Bathroom latch"), LockRule("Bath", "Bathroom latch"), LockRule("Powder", "Bathroom latch"), LockRule("WC", "Bathroom latch"),
        LockRule("Entrance", "Main door lock"), LockRule("Kitchen", "Lever latch"), LockRule("Store", "Lever latch"), LockRule("", "Mortice lock"),
    ]
}

/// One kind of fitting, counted across the order.
public struct Fitting: Identifiable, Hashable, Sendable {
    public var id: String { name }
    public var name: String
    public var quantity: Int
    public var openings: [Int]
}

public enum FittingList {
    /// Used when the drawing names no room on either side, since guessing a lock would be inventing one.
    public static let unknownLock = "Lock, to be chosen"

    /// Hinges, a lock to each opening, a stopper to each leaf, and bolts for the leaf of a pair that normally stays shut.
    public static func list(_ openings: [Opening], order: Order, locks: [LockRule] = LockRule.usual) -> [Fitting] {
        var found: [String: Fitting] = [:], names: [String] = []
        func add(_ name: String, _ n: Int, _ id: Int) {
            guard n > 0, !name.isEmpty else { return }
            if found[name] == nil { found[name] = Fitting(name: name, quantity: 0, openings: []); names.append(name) }
            found[name]!.quantity += n
            found[name]!.openings.append(id)
        }
        let line = Dictionary(order.lines.flatMap { l in l.openings.map { ($0, l) } }, uniquingKeysWith: { a, _ in a })
        for o in openings where o.isOrdered && o.door.swings {
            guard let l = line[o.id] else { continue }
            let both = o.door.doubleAction, n = o.count
            add("Hinge", l.hingesEach(order.rules) * n, o.id)
            if both, o.decision.lock == nil { add("Pull handle", l.leavesEach * n, o.id) } else { add(lock(o, locks), n, o.id) }
            add("Door stopper", l.leavesEach * n, o.id)
            if l.leavesEach == 2, !both { add("Tower bolt", 2 * n, o.id) }
        }
        return names.map { found[$0]! }
    }

    /// A person's choice first. Then the rules, read top to bottom, against the rooms on both sides: a bathroom needs its own
    /// kind of lock whichever way the door swings.
    public static func lock(_ o: Opening, _ rules: [LockRule]) -> String {
        if let said = o.decision.lock { return said }
        let rooms = [o.into, o.from].compactMap { $0 }
        guard !rooms.isEmpty else { return unknownLock }
        for r in rules where !r.room.isEmpty && rooms.contains(where: { $0.localizedCaseInsensitiveContains(r.room) }) { return r.lock }
        return rules.first { $0.room.isEmpty }?.lock ?? unknownLock
    }

    /// Where a lock chosen by hand is not the one the rules would give this room.
    public static func clash(_ o: Opening, _ rules: [LockRule]) -> String? {
        guard let said = o.decision.lock else { return nil }
        var plain = o
        plain.decision.lock = nil
        let rule = lock(plain, rules)
        return rule == unknownLock || rule == said ? nil : rule
    }
}
