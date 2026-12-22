import Foundation
import LintelCore

/// What `read --json` prints. Sizes are millimetres. Points are in the units of the sheet, with y pointing up.
struct Report: Encodable {
    struct Sheet: Encodable {
        var page: Int, name: String, state: String, floors: Int, why: String? = nil
        var lines: Int?, arcs: Int?, words: Int?, bounds: Box?
        var scale: ScaleReport?
        var doors: [DoorReport] = []
        var schedule: [ScheduleRow] = []
        var tagsWithoutDoors: [String] = []
        var nothing: String?
        /// What was in the file and wasn't read.
        var remarks: [String] = []
    }
    struct ScaleReport: Encodable {
        struct Option: Encodable { var millimetresPerUnit: Double, sizes: Int }
        var millimetresPerUnit: Double, ratio: String?, isTrusted: Bool, because: String
        /// How the written sizes voted, best supported first.
        var options: [Option]
        var sizesRead: Int
    }
    struct DoorReport: Encodable {
        var number: Int, tag: String?, kind: Door.Kind
        var opening: Segment, leaves: [Leaf]
        var measuredWidth: Double, width: Double, widthFrom: SizeSource, height: Double, heightFrom: SizeSource
        var hand: Closing?, from: String?, into: String?, material: String?, floors: Int
        var confidence: Double, evidence: [Door.Evidence], review: Opening.Review
        /// Set when it isn't on the order.
        var leftOut: String?
    }
    struct IssueReport: Encodable { var title: String, detail: String, advice: String, sheet: Int?, doors: [Int], holdsUp: [Output] }

    var lintel = Lintel.version
    var scoring = SwingModel.standard.origin
    var file: String
    var sheets: [Sheet]
    var toSettle: [IssueReport]
    var isFinal: [String: Bool]

    init(_ j: Job, file: String) {
        let t = j.takeoff
        self.file = file
        sheets = t.sheets.map { s in
            var out = Sheet(page: s.id + 1, name: s.name, state: "read", floors: s.copies)
            if case .failed(let why) = s.state { out.state = "failed"; out.why = why }
            out.nothing = s.emptiness
            guard let p = s.plan else { return out }
            let d = p.drawing, e = p.scaleEvidence
            out.remarks = d.remarks
            out.lines = d.lineCount; out.arcs = d.arcCount; out.words = d.texts.count; out.bounds = d.bounds
            out.scale = ScaleReport(millimetresPerUnit: p.scale.millimetresPerUnit, ratio: p.scale.ratio(paperUnit: d.paperUnit), isTrusted: p.scale.isTrusted, because: p.scale.explanation,
                                    options: e?.options.map { .init(millimetresPerUnit: $0.millimetresPerUnit, sizes: $0.sightings.count) } ?? [], sizesRead: e?.read ?? 0)
            out.doors = p.openings.map { o in
                let z = o.size(t.setup.rules)
                return DoorReport(number: o.id, tag: o.tag, kind: o.door.kind, opening: o.door.opening, leaves: o.door.leaves, measuredWidth: o.drawnWidth, width: z.width, widthFrom: z.widthFrom,
                                  height: z.height, heightFrom: z.heightFrom, hand: o.hand, from: o.from, into: o.into, material: o.make, floors: o.count,
                                  confidence: o.read.confidence, evidence: o.read.evidence, review: o.review, leftOut: o.exclusion?.text)
            }
            out.schedule = p.schedule
            out.tagsWithoutDoors = p.orphanTags.map(\.name)
            return out
        }
        toSettle = t.issues.map { IssueReport(title: $0.title, detail: $0.detail, advice: $0.advice, sheet: $0.sheet.map { $0 + 1 }, doors: $0.openings, holdsUp: $0.outputs) }
        isFinal = Dictionary(uniqueKeysWithValues: Output.allCases.filter { $0 != .review }.map { ($0.rawValue, t.isFinal($0)) })
    }

    static func text(_ j: Job) -> String {
        let t = j.takeoff
        var out: [String] = []
        for s in t.sheets {
            guard let p = s.plan else { out.append(s.emptiness ?? s.name); continue }
            if t.sheets.count > 1 { out.append("\(s.name)\(s.copies > 1 ? ", for \(s.copies) floors" : "")") }
            out.append("Scale: \([p.scale.ratio(paperUnit: p.drawing.paperUnit), p.scale.explanation].compactMap { $0 }.joined(separator: ". "))")
            for o in p.openings {
                let hand = o.hand.map(t.setup.naming.label) ?? "no hand", rooms = [o.from, o.into].map { $0 ?? "?" }.joined(separator: " → "), z = o.size(t.setup.rules)
                let drawn = z.widthFrom != .drawing && abs(o.drawnWidth - z.width) > Checker.tolerance ? " (drawn \(Int(o.drawnWidth.rounded())))" : ""
                out.append("\(o.id)\t\(o.tag ?? "-")\t\(o.door.kind.title)\t\(Int(z.width.rounded())) x \(Int(z.height.rounded())) mm\(drawn)\t\(hand)\t\(rooms)\t\(Int(o.read.confidence * 100))%\(o.exclusion.map { "\tleft out: \($0.text)" } ?? "")")
            }
            if let why = s.emptiness { out.append(why) }
        }
        if !t.issues.isEmpty {
            out.append("")
            for i in t.issues { out.append("\(i.need == nil ? "look  " : "settle")  \(i.sentence)") }
        }
        return out.joined(separator: "\n")
    }
}
