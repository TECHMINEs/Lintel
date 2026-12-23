import Foundation

/// A kind of fact that an order rests on, the most serious first.
public enum Need: Int, Codable, Sendable, CaseIterable, Comparable {
    /// Which doors there are, and that a person has looked at them.
    case count
    case width, height, hand
    /// The numbers leaves and frames are worked out from.
    case workshop
    case timber, price, terms

    public static func < (a: Need, b: Need) -> Bool { a.rawValue < b.rawValue }
}

/// Something Lintel can write. Each needs only the facts its reader will act on.
public enum Output: String, Codable, Sendable, CaseIterable, Identifiable {
    /// The plan with its doors marked, for checking. It never claims to be final, so it needs nothing.
    case review
    case quantities, quotation, cutting, labels, order

    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .review: "Marked plan"
        case .quantities: "Quantities"
        case .quotation: "Quotation"
        case .cutting: "Cutting list"
        case .labels: "Door labels"
        case .order: "Workshop order"
        }
    }
    public var needs: Set<Need> {
        switch self {
        case .review: []
        case .quantities: [.count, .width, .height]
        case .quotation: [.count, .width, .height, .workshop, .price, .terms]
        case .cutting: [.count, .width, .height, .workshop, .timber]
        case .labels, .order: [.count, .width, .height, .hand, .workshop]
        }
    }
}

/// Something to settle, and what it holds up.
public struct Issue: Identifiable, Hashable, Sendable {
    /// The kind of action that settles it, so that a button can offer it.
    public enum Fix: Hashable, Sendable {
        case sheets, readSheet, setScale, look, accept, height, size, site, tag, workshop, timber, price(line: String), rates, terms
        /// Decisions without a door. The door is added again, or they are forgotten.
        case lost
    }

    public var id: String
    /// Nil when it is only worth a look, and holds nothing up.
    public var need: Need?
    /// The sheet it is on, counted from 0. Nil when it concerns the whole order.
    public var sheet: Int?
    public var title: String
    public var detail: String
    /// What to do, as an instruction.
    public var advice: String
    public var fix: Fix
    public var openings: [Int] = []
    public var spot: Point?
    /// The finding behind it, when it is one that can be accepted as it is.
    public var finding: Finding?

    public var outputs: [Output] { need.map { n in Output.allCases.filter { $0.needs.contains(n) } } ?? [] }
    public var sentence: String { title + (title.hasSuffix("?") ? " " : ". ") + detail }
}

/// A finding someone has looked at and decided to leave as it is. It covers what they saw: if the detail changes, it is open again.
public struct Settled: Codable, Hashable, Sendable {
    public var finding: String
    public var detail: String
    public var on: Date
    public init(_ f: Finding, on: Date = .now) { finding = f.id; detail = f.detail; self.on = on }
    public func covers(_ f: Finding) -> Bool { finding == f.id && detail == f.detail }
}

enum Readiness {
    /// Everything still open, most serious first. This is the only place that decides, for the app, the command line and every file.
    static func issues(_ t: Takeoff) -> [Issue] {
        var out: [Issue] = []
        let many = t.sheets.count > 1
        func at(_ s: Takeoff.Sheet) -> String { many ? " on \(s.name)" : "" }
        func n(_ c: Int, _ one: String, _ more: String) -> String { c == 1 ? "One \(one)" : "\(c) \(more)" }

        // Nothing on one sheet shows that five more floors belong to the same building.
        if !t.uncovered.isEmpty {
            let names = t.uncovered.prefix(4).joined(separator: ", ") + (t.uncovered.count > 4 ? " and \(t.uncovered.count - 4) more" : "")
            out.append(Issue(id: "sheets", need: .count, sheet: nil, title: t.uncovered.count == 1 ? "Another sheet isn't on this order" : "\(t.uncovered.count) other sheets aren't on this order", detail: "Left aside so far: \(names).",
                             advice: "Order every sheet, or say that this one is all.", fix: .sheets))
        }

        for s in t.sheets {
            switch s.state {
            case .failed(let why):
                out.append(Issue(id: "failed|\(s.id)", need: .count, sheet: s.id, title: "\(s.name) couldn't be read", detail: "\(why) Its doors are missing from this order.", advice: "Leave the sheet out, or open a better copy.", fix: .readSheet))
                continue
            case .waiting:
                out.append(Issue(id: "waiting|\(s.id)", need: .count, sheet: s.id, title: "\(s.name) hasn't been read", detail: "Its doors are missing from this order.", advice: "Read it, or leave it out.", fix: .readSheet))
                continue
            case .read: break
            }
            guard let plan = s.plan else { continue }
            let mine = t.openings.filter { $0.sheet == s.id }, live = mine.filter(\.isOrdered)
            let sizes = live.map { ($0, $0.size(t.setup.rules)) }

            let guessed = sizes.filter { $0.1.widthFrom == .guess }.map(\.0.id)
            if !guessed.isEmpty {
                out.append(Issue(id: "scale|\(s.id)", need: .width, sheet: s.id, title: "The scale\(at(s)) isn't certain", detail: "\(plan.scale.explanation) \(n(guessed.count, "width depends", "widths depend")) on it.",
                                 advice: "Measure something whose length you know.", fix: .setScale, openings: guessed))
            } else if !plan.scale.isTrusted, !live.isEmpty {
                out.append(Issue(id: "scale|\(s.id)", need: nil, sheet: s.id, title: "The scale\(at(s)) isn't certain", detail: "Every width on it is set by you or the schedule, so nothing depends on it.", advice: "Measure something to check the drawn sizes too.", fix: .setScale))
            }
            // A camera can squeeze a sheet one way, and nothing in the picture shows it.
            let supported = plan.scaleEvidence?.supports(plan.scale.millimetresPerUnit) == true
            let otherWay = plan.drawing.isPhoto && plan.scale.source == .manual && !supported ? sizes.filter { $0.1.widthFrom == .drawing && $0.0.decision.site == nil && !plan.isMeasured(along: $0.0.door.opening.angle) }.map(\.0.id) : []
            if !otherWay.isEmpty {
                out.append(Issue(id: "one way|\(s.id)", need: .width, sheet: s.id, title: "The photo\(at(s)) has only been measured one way", detail: "\(n(otherWay.count, "door lies", "doors lie")) the other way, and a camera can squeeze a sheet in one direction.",
                                 advice: "Measure something that runs across the first.", fix: .setScale, openings: otherWay))
            } else if plan.scale.source == .manual, !plan.scaleIsChecked, !live.isEmpty, !supported {
                out.append(Issue(id: "one measure|\(s.id)", need: nil, sheet: s.id, title: "The scale\(at(s)) rests on one measurement", detail: "If its length was mistyped, every width is wrong by as much.", advice: "Measure a second thing you know.", fix: .setScale))
            }
            for o in live {
                guard let gap = o.siteGap(t.setup.rules) else { continue }
                out.append(Issue(id: "site|\(o.id)", need: .width, sheet: s.id, title: "\(o.tag ?? "Door \(t.locate(o.id).door)") doesn't fit its opening\(at(s))", detail: gap + ".", advice: "Order what was measured, or keep the size and note why.", fix: .site, openings: [o.id]))
            }
            let unsure = mine.filter(\.isUnsure)
            if !unsure.isEmpty {
                out.append(Issue(id: "unsure|\(s.id)", need: .count, sheet: s.id, title: "\(n(unsure.count, "find might not be a door", "finds might not be doors"))\(at(s))", detail: unsure.count == 1 ? "It is left out until you say." : "They are left out until you say.",
                                 advice: "Accept or reject each one.", fix: .look, openings: unsure.map(\.id)))
            }
            let changed = live.filter { !$0.lapse.isEmpty }
            if !changed.isEmpty {
                let what = changed.prefix(3).map { "\(Checker.name($0)): \($0.lapse.joined(separator: ", "))" }.joined(separator: ". ")
                out.append(Issue(id: "lapsed|\(s.id)", need: .count, sheet: s.id, title: "\(n(changed.count, "door has changed", "doors have changed")) since you accepted \(changed.count == 1 ? "it" : "them")\(at(s))",
                                 detail: what + (changed.count > 3 ? ", and \(changed.count - 3) more." : "."), advice: "Look again and accept what is right.", fix: .accept, openings: changed.map(\.id)))
            }
            let unseen = live.filter { $0.review == .pending }
            if !unseen.isEmpty {
                out.append(Issue(id: "unseen|\(s.id)", need: .count, sheet: s.id, title: "\(n(unseen.count, "door hasn't", "doors haven't")) been checked by a person\(at(s))", detail: "Lintel found \(unseen.count == 1 ? "it" : "them") by itself.",
                                 advice: "Look over the plan, then accept them together.", fix: .accept, openings: unseen.map(\.id)))
            }
            // A door that a person had settled and that isn't there this time would go missing from the order without a word.
            let gone = s.lost.filter { $0.decision.map { $0.review != .rejected } ?? false }
            if let first = gone.first {
                let isList = plan.drawing.list != nil, names = gone.prefix(4).map { g in "door \(g.number)\((g.decision?.accepted?.tag ?? g.decision?.tag).flatMap { $0.isEmpty ? nil : " (\($0))" } ?? "")" }
                out.append(Issue(id: "lost|\(s.id)", need: .count, sheet: s.id, title: "\(n(gone.count, "door", "doors")) you had settled \(gone.count == 1 ? "isn't" : "aren't") \(isList ? "on the list any more" : "found this time")\(isList ? "" : at(s))",
                                 detail: gone.count == 1 ? "\(names[0].prefix(1).uppercased() + names[0].dropFirst()) was \(first.inWords)." : names.joined(separator: ", ").prefix(1).uppercased() + names.joined(separator: ", ").dropFirst() + (gone.count > 4 ? " and \(gone.count - 4) more." : "."),
                                 advice: isList ? "Put it back on the list, or forget it." : "Add it by hand if it is there, or forget it.", fix: .lost, spot: isList ? nil : first.at))
            }
            let short = sizes.filter { $0.1.heightFrom == .usual }.map(\.0.id)
            if !short.isEmpty {
                out.append(Issue(id: "height|\(s.id)", need: .height, sheet: s.id, title: "\(n(short.count, "door has", "doors have")) no height\(at(s))", detail: "The drawing gives none, so your usual \(Int(t.setup.rules.usualHeight)) mm is filled in.",
                                 advice: "Confirm that height, or type the right one.", fix: .height, openings: short))
            }
            let handless = live.filter { ($0.door.kind == .single || $0.door.kind == .unequal) && !$0.door.doubleAction && $0.hand == nil && !$0.isHungOnSite }
            if !handless.isEmpty {
                out.append(Issue(id: "hand|\(s.id)", need: .hand, sheet: s.id, title: "\(n(handless.count, "door has", "doors have")) no hinge side\(at(s))", detail: "It can't be told from the drawing.", advice: "Set which side the hinges are on.", fix: .look, openings: handless.map(\.id)))
            }
            let apart = Dictionary(grouping: mine.filter { if case .otherScale = $0.exclusion { true } else { false } }, by: { $0.otherScale ?? "" })
            for (scale, list) in apart.sorted(by: { $0.key < $1.key }) {
                out.append(Issue(id: "detail|\(s.id)|\(scale)", need: nil, sheet: s.id, title: "Part of \(many ? s.name : "the sheet") is drawn at \(scale)", detail: "\(n(list.count, "door in it was", "doors in it were")) left out, because \(list.count == 1 ? "its size" : "their sizes") can't be read at the scale of the sheet.",
                                 advice: "Usually these are details of doors already counted. If not, accept them and type their sizes.", fix: .look, openings: list.map(\.id)))
            }
            for f in s.findings where f.kind != .unsure { out.append(issue(f, t, at(s))) }
            if s.plan?.drawing.wordsAreMissing == true {
                out.append(Issue(id: "words|\(s.id)", need: .count, sheet: s.id, title: "The words on \(many ? s.name : "this picture") couldn't be read", detail: "Door tags, written sizes and the schedule are missing. The device's text recognition didn't answer, which can happen for some minutes after an update or when storage is nearly full.",
                                 advice: "Read the sheet again.", fix: .readSheet))
            }
            for (n, r) in plan.drawing.remarks.enumerated() {
                out.append(Issue(id: "remark|\(s.id)|\(n)", need: nil, sheet: s.id, title: "Part of \(many ? s.name : "this file") wasn't read", detail: r, advice: "If there are doors on it, switch it on in the program that made the file and save it again.", fix: .look))
            }
        }
        for f in t.across { out.append(issue(f, t, "")) }

        if t.order.lines.isEmpty { out.append(Issue(id: "empty", need: .count, title: "There are no doors on this order", detail: t.emptiness, advice: "Add a door by hand, or bring one back.", fix: .look)) }
        out += workshop(t) + money(t)
        return out.enumerated().sorted { a, b in
            let x = a.element.need?.rawValue ?? 99, y = b.element.need?.rawValue ?? 99
            return x != y ? x < y : a.offset < b.offset
        }.map(\.element)
    }

    private static func issue(_ f: Finding, _ t: Takeoff, _ place: String) -> Issue {
        let (need, advice, fix): (Need, String, Issue.Fix) = switch f.kind {
        case .tagWithoutDoor: (.count, "Add the door, or leave the tag as it is.", .tag)
        case .sizeDiffersFromSchedule, .tagHasTwoSizes, .tagDiffersAcrossSheets: (.width, "Choose which size is right, or give one of them another tag.", .size)
        case .schedulesDisagree: (.width, "Find out which schedule is current.", .size)
        case .countDiffersFromSchedule, .doorWithoutTag, .tagNotScheduled, .tagHardToRead: (.count, "Look at the plan.", .look)
        case .swingsCollide: (.hand, "Turn one of them round if they really meet.", .look)
        case .narrow, .unsure: (.width, "Look at the plan.", .look)
        }
        return Issue(id: f.id, need: f.weight == .wrong ? need : nil, sheet: f.sheet, title: f.title + place, detail: f.detail, advice: advice, fix: fix,
                     openings: f.openings, spot: f.spot, finding: f)
    }

    private static func workshop(_ t: Takeoff) -> [Issue] {
        let made = t.order.lines.filter { !$0.isBoughtIn }, r = t.setup.rules
        guard !made.isEmpty else { return [] }
        var out = r.problems.enumerated().map { i, p in Issue(id: "rule|\(i)", need: .workshop, title: "One of your workshop's numbers can't be right", detail: p, advice: "Change it on the right of the Order page.", fix: .workshop) }
        for l in made {
            if let bad = l.leaves(r).first(where: { $0.width < 200 || $0.height < 1000 }) {
                out.append(Issue(id: "leaf|\(l.id)", need: .workshop, title: "\(l.name) would have a leaf \(Int(bad.width)) x \(Int(bad.height)) mm", detail: "The opening is \(l.sizeText) mm and the frame takes \(Int(r.frameFace)) mm on each side.",
                                 advice: "Check the size of the opening and the frame face.", fix: .workshop, openings: l.openings))
            }
        }
        if !r.confirmed {
            out.append(Issue(id: "workshop", need: .workshop, title: "Your workshop's numbers haven't been confirmed", detail: "Frame \(Int(r.frameDepth)) x \(Int(r.frameFace)) mm, rebate \(Int(r.rebate)), gaps \(Int(r.gap)) and \(Int(r.floorGap)), saw cut \(Int(r.kerf)). They are only starting values until you say they are yours.",
                             advice: "Check them on the right of the Order page, then confirm.", fix: .workshop))
        }
        if let long = t.cutting.tooLong.first {
            out.append(Issue(id: "long", need: .timber, title: "\(t.cutting.tooLong.count == 1 ? "One piece is" : "\(t.cutting.tooLong.count) pieces are") longer than any timber you have ticked", detail: "The longest is \(Int(long.length.rounded())) mm.",
                             advice: "Tick a longer length.", fix: .timber, openings: Array(Set(t.cutting.tooLong.compactMap(\.door))).sorted()))
        }
        if !t.cutting.short.isEmpty {
            out.append(Issue(id: "short", need: .timber, title: "There isn't enough timber for \(t.cutting.short.count == 1 ? "one piece" : "\(t.cutting.short.count) pieces")", detail: "They come to \(Int(t.cutting.short.reduce(0) { $0 + $1.length }.rounded())) mm.",
                             advice: "Add bars, or tick a length to buy.", fix: .timber, openings: Array(Set(t.cutting.short.compactMap(\.door))).sorted()))
        }
        return out
    }

    private static func money(_ t: Takeoff) -> [Issue] {
        let order = t.order, r = t.setup.rules, terms = t.setup.terms
        guard !order.lines.isEmpty else { return [] }
        var out: [Issue] = []
        let missing = order.lines.filter { $0.rate.known == nil }, none = r.leafRate == nil && r.frameRate == nil && r.hingeRate == nil
        let made = missing.filter { !$0.isBoughtIn }
        if none, !made.isEmpty {
            out.append(Issue(id: "rates", need: .price, title: "No rates are set", detail: "\(made.count == 1 ? "One line has" : "\(made.count) lines have") no price.", advice: "Fill in your rates, or type a price for each line.", fix: .rates, openings: made.flatMap(\.openings)))
        }
        for l in missing where l.isBoughtIn || !none {
            if case .missing(let why) = l.rate {
                out.append(Issue(id: "price|\(l.id)", need: .price, title: "\(l.name), \(l.sizeText), has no price", detail: "\(why).", advice: "Type the price, or mark it as free.", fix: .price(line: l.id), openings: l.openings))
            }
        }
        for p in t.setup.prices {
            let line = order.lines.first { $0.id == p.line }
            if line == nil, p.price != nil || p.isFree {
                let bits = p.line.split(separator: "|", omittingEmptySubsequences: false)
                out.append(Issue(id: "stale|\(p.line)", need: nil, title: "A price no longer matches any door", detail: "It was for \(bits[0] == "~" ? "a door without a tag" : String(bits[0])) at \(bits.count > 3 ? "\(bits[2]) x \(bits[3])" : "another size").",
                                 advice: "Give the new size its own price.", fix: .rates))
            } else if let line, let end = p.validUntil, end < Calendar.current.startOfDay(for: t.date) {
                out.append(Issue(id: "expired|\(p.line)", need: .price, title: "The price for \(line.name) has run out", detail: "It was good until \(end.formatted(date: .abbreviated, time: .omitted)).", advice: "Ask again, then type the new price or date.", fix: .price(line: p.line), openings: line.openings))
            }
        }
        // Nothing about terms until someone starts on a quotation.
        guard !none || !t.setup.prices.isEmpty else { return out }
        func add(_ id: String, _ title: String, _ detail: String, _ advice: String) { out.append(Issue(id: "terms|\(id)", need: .terms, title: title, detail: detail, advice: advice, fix: .terms)) }
        if terms.firm.trimmingCharacters(in: .whitespaces).isEmpty { add("firm", "The quotation doesn't say who it is from", "Your firm's name is empty.", "Type it under Quotation.") }
        if t.quote == nil { add("percent", "The discount or the tax can't be right", "Both have to be between 0 and 100 per cent.", "Change them under Quotation.") }
        else if !terms.gstConfirmed { add("gst", "The GST rate hasn't been confirmed", "\(terms.gst.fixedShort)% is only a starting value.", "Check which rate applies to you, then confirm it.") }
        if !terms.number.isEmpty, let q = t.quotation, let old = t.issued.last(where: { $0.label == terms.label }), !old.isSame(as: q) {
            add("number", "Quotation \(terms.label) has already gone out", "It was for \(old.payable.text()) on \(old.date.formatted(date: .abbreviated, time: .omitted)). This one comes to \(q.payable.text()).", "Give this one a new number or revision.")
        }
        return out
    }
}

extension Decimal {
    /// "18" or "12.5".
    var fixedShort: String { "\(Trade.round(self, 2))" }
}
