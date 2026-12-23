import CryptoKit
import Foundation

/// One door of a sheet as it was last known: its number, where it is, and what a person decided about it.
///
/// The place is what identifies a door. Tags repeat, and the order in which doors are found can change.
public struct DoorRecord: Codable, Hashable, Sendable {
    public var number: Int
    /// The middle of the opening and its width, in the units of the sheet.
    public var at: Point
    public var span: Double
    public var decision: Decision?
    /// Kept whole when a person drew it, since reading the sheet again won't find it.
    public var added: Door?
}

/// Everything decided about one sheet.
public struct SheetRecord: Codable, Hashable, Sendable, Identifiable {
    /// The page, counted from 0.
    public var id: Int
    /// A name typed by a person.
    public var name: String?
    /// The scale, when a person measured it, and the two points they used.
    public var millimetresPerUnit: Double?
    public var measured: Segment?
    /// A second measurement agreed with it.
    public var scaleIsChecked = false
    /// The second line that was measured.
    public var checked: Segment?
    /// How many floors are built to it.
    public var copies = 1
    public var isLeftOut = false
    public var doors: [DoorRecord] = []

    public init(id: Int) { self.id = id }

    enum CodingKeys: String, CodingKey { case id, name, millimetresPerUnit, measured, scaleIsChecked, checked, copies, isLeftOut, doors }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(Int.self, forKey: .id)
        name = try c.decodeIfPresent(String.self, forKey: .name)
        let mm = try c.decodeIfPresent(Double.self, forKey: .millimetresPerUnit)
        millimetresPerUnit = mm.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
        measured = try c.decodeIfPresent(Segment.self, forKey: .measured)
        scaleIsChecked = try c.decodeIfPresent(Bool.self, forKey: .scaleIsChecked) ?? false
        checked = try c.decodeIfPresent(Segment.self, forKey: .checked)
        copies = min(max(try c.decodeIfPresent(Int.self, forKey: .copies) ?? 1, 1), 500)
        isLeftOut = try c.decodeIfPresent(Bool.self, forKey: .isLeftOut) ?? false
        doors = try c.decodeIfPresent([DoorRecord].self, forKey: .doors) ?? []
    }

    public var scale: Scale? { millimetresPerUnit.map { Scale(millimetresPerUnit: $0, source: .manual) } }
    /// Nothing here goes beyond what Lintel reads by itself.
    public var isUntouched: Bool { name == nil && millimetresPerUnit == nil && copies == 1 && !isLeftOut && doors.allSatisfy { $0.added == nil && $0.decision == nil } }

    /// Takes down where every door is now. `lost` are earlier decisions whose doors weren't found, which are kept as they were.
    public mutating func take(_ plan: Plan, lost: [DoorRecord] = []) {
        doors = plan.openings.map { o in
            DoorRecord(number: o.id, at: o.read.opening.midpoint, span: o.read.width, decision: o.decision.isEmpty ? nil : o.decision, added: o.addedByHand ? o.read : nil)
        } + lost
    }

    /// Lays earlier decisions over a fresh reading. Each goes to the door in the same place, and to no other.
    ///
    /// Numbers stay with their doors, so a label printed last week still points at the same opening. Decisions whose door
    /// isn't there any more come back as `lost`.
    public func apply(to fresh: Plan) -> (plan: Plan, lost: [DoorRecord]) {
        var p = fresh, lost: [DoorRecord] = []
        let kept = doors.filter { $0.added == nil }, mm = p.scale.millimetresPerUnit
        var pairs: [(record: Int, opening: Int, gap: Double)] = []
        for (i, r) in kept.enumerated() {
            for (k, o) in p.openings.enumerated() {
                let gap = o.read.opening.midpoint.distance(to: r.at)
                if gap < 0.3 * max(r.span, o.read.width) { pairs.append((i, k, gap)) }
            }
        }
        var byOpening: [Int: Int] = [:], used = Set<Int>()
        for pair in pairs.sorted(by: { ($0.gap, $0.record, $0.opening) < ($1.gap, $1.record, $1.opening) }) where byOpening[pair.opening] == nil && !used.contains(pair.record) {
            byOpening[pair.opening] = pair.record; used.insert(pair.record)
        }
        for (i, r) in kept.enumerated() where !used.contains(i) && r.decision != nil { lost.append(r) }
        var next = (doors.map(\.number) + [0]).max()! + 1
        for k in p.openings.indices {
            if let r = byOpening[k].map({ kept[$0] }) {
                p.openings[k].read.id = r.number
                p.openings[k].decision = r.decision ?? Decision()
            } else if !doors.isEmpty {
                p.openings[k].read.id = next; next += 1
            }
        }
        for r in doors {
            guard var d = r.added else { continue }
            d.id = r.number
            var o = Opening(door: d, drawnWidth: (d.width * mm).rounded())
            o.decision = r.decision ?? Decision(); o.addedByHand = true
            p.openings.append(o)
        }
        p.link()
        return (p, lost)
    }
}

/// A plan and everything decided about it.
public struct Project: Codable, Hashable, Sendable, Identifiable {
    /// The drawing it is about. The fingerprint tells one drawing from another with the same name.
    public struct Source: Codable, Hashable, Sendable {
        public var name: String
        public var fingerprint: String
        public var pages: Int
        public init(name: String, fingerprint: String, pages: Int) { self.name = name; self.fingerprint = fingerprint; self.pages = pages }
        public init(name: String, data: Data, pages: Int) { self.init(name: name, fingerprint: Project.fingerprint(data), pages: pages) }
    }

    public var id = UUID()
    public var name: String
    public var made = Date.now
    public var saved = Date.now
    public var source: Source
    public var sheets: [SheetRecord] = []
    public var setup = Setup()
    public var issued: [IssuedQuote] = []
    /// The order covers every sheet and not only the one in view.
    public var wholeSet = false
    /// Somebody has said whether the order covers every sheet or only one.
    public var coverageIsChosen = false
    /// The drawing itself, in a file made to be moved or sent. Nil in Lintel's own library.
    public var drawing: Data?

    public init(name: String, source: Source) { self.name = name; self.source = source }

    public static func fingerprint(_ d: Data) -> String { SHA256.hash(data: d).map { String(format: "%02x", $0) }.joined() }

    /// The same work under a new identity. What was quoted stays with the original.
    public func duplicate(named name: String) -> Project {
        var p = self
        p.id = UUID(); p.name = name; p.made = .now; p.saved = .now; p.issued = []; p.setup.terms.number = ""; p.setup.terms.revision = ""
        return p
    }

    public func sheet(_ id: Int) -> SheetRecord { sheets.first { $0.id == id } ?? SheetRecord(id: id) }

    enum CodingKeys: String, CodingKey { case id, name, made, saved, source, sheets, setup, issued, wholeSet, coverageIsChosen, drawing }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        made = try c.decodeIfPresent(Date.self, forKey: .made) ?? .now
        saved = try c.decodeIfPresent(Date.self, forKey: .saved) ?? .now
        source = try c.decode(Source.self, forKey: .source)
        sheets = try c.decodeIfPresent([SheetRecord].self, forKey: .sheets) ?? []
        setup = try c.decodeIfPresent(Setup.self, forKey: .setup) ?? Setup()
        issued = try c.decodeIfPresent([IssuedQuote].self, forKey: .issued) ?? []
        wholeSet = try c.decodeIfPresent(Bool.self, forKey: .wholeSet) ?? false
        coverageIsChosen = try c.decodeIfPresent(Bool.self, forKey: .coverageIsChosen) ?? wholeSet
        drawing = try c.decodeIfPresent(Data.self, forKey: .drawing)
    }
}

// MARK: - The file

public enum ProjectError: LocalizedError, Equatable {
    case newer(by: String)
    case damaged
    case changedElsewhere
    case notSaved(String)

    public var errorDescription: String? {
        switch self {
        case .newer(let by): "This was saved by a newer Lintel\(by.isEmpty ? "" : " (\(by))"). It has been left as it is. Update Lintel to open it."
        case .damaged: "The saved work can't be read. The file has been left as it is."
        case .changedElsewhere: "The project was changed somewhere else since you opened it. Neither version has been lost."
        case .notSaved(let why): "Your work couldn't be saved. \(why) It is still here: save a copy somewhere else."
        }
    }
}

/// How a project is written down: a line saying which version of the format it is, then the project.
public enum ProjectFile {
    public static let version = 2
    public static let fileExtension = "lintel"

    private struct Head: Codable { var lintel: Int; var by: String? }
    private struct Whole: Codable { var lintel: Int; var by: String; var project: Project }

    public static func encode(_ p: Project, by app: String = "") throws -> Data {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        e.dateEncodingStrategy = .iso8601
        return try e.encode(Whole(lintel: version, by: app, project: p))
    }

    public static func decode(_ d: Data) throws -> Project {
        let j = JSONDecoder()
        j.dateDecodingStrategy = .iso8601
        guard let head = try? j.decode(Head.self, from: d) else { throw ProjectError.damaged }
        guard head.lintel <= version else { throw ProjectError.newer(by: head.by ?? "") }
        do { return try j.decode(Whole.self, from: d).project } catch { throw ProjectError.damaged }
    }

    // MARK: Version 1, kept by Lintel 1.0: a mark for every door, filed by page

    private struct OldSheet: Decodable {
        struct Added: Decodable { var door: Door; var tag: String?; var widthOverride: Double?; var height: Double?; var review: Opening.Review }
        struct Mark: Decodable { var at: Point; var review: Opening.Review; var tag: String?; var tagChanged: Bool; var width: Double?; var height: Double?; var hand: Leaf?; var added: Added? }
        var millimetresPerUnit: Double?
        var marks: [Mark]
    }

    /// Reads what version 1 saved. It didn't record which facts a person had changed, so everything it held is treated as
    /// said by a person wherever it differs from a fresh reading. `settle` does that comparison once the sheet is read.
    public static func decodeOld(_ d: Data) throws -> [SheetRecord] {
        guard let old = try? JSONDecoder().decode([Int: OldSheet].self, from: d) else { throw ProjectError.damaged }
        return old.sorted { $0.key < $1.key }.map { page, s in
            var r = SheetRecord(id: page)
            r.millimetresPerUnit = s.millimetresPerUnit
            r.doors = s.marks.enumerated().map { n, m in
                var x = Decision()
                x.review = m.review; x.width = m.width; x.height = m.height; x.tag = m.tag ?? ""; x.leaves = m.hand.map { [$0] }
                if let a = m.added {
                    x.tag = a.tag ?? ""; x.width = a.widthOverride; x.height = a.height; x.review = a.review
                    return DoorRecord(number: n + 1, at: a.door.opening.midpoint, span: a.door.width, decision: x, added: a.door)
                }
                // A mark holds no width, so one is taken from the leaf, or left wide enough for the smallest door.
                return DoorRecord(number: n + 1, at: m.at, span: m.hand?.width ?? 0, decision: x)
            }
            return r
        }
    }

    /// Drops the parts of a version 1 decision that say no more than the drawing does.
    public static func settle(_ p: inout Plan) {
        p.link()
        for i in p.openings.indices {
            let o = p.openings[i]
            if o.decision.tag == (o.readTag ?? "") { p.openings[i].decision.tag = nil }
            if o.decision.leaves == o.read.leaves { p.openings[i].decision.leaves = nil }
        }
        p.link()
        for i in p.openings.indices where p.openings[i].decision.height == p.openings[i].scheduled?.height { p.openings[i].decision.height = nil }
        for i in p.openings.indices where p.openings[i].decision.review == .accepted { p.openings[i].decision.accepted = p.openings[i].facts }
    }
}
