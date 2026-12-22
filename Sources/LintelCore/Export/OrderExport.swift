import Foundation

/// The order as a spreadsheet and as plain rows.
public enum OrderExport {
    static func plain(_ v: Double) -> String { v == v.rounded() ? String(Int(v)) : String(format: "%.1f", v) }
    static func size(_ s: (width: Double, height: Double)) -> String { "\(plain(s.width)) x \(plain(s.height))" }

    static func leafText(_ l: OrderLine, _ r: ShopRules) -> String {
        guard !l.isBoughtIn else { return "By supplier" }
        let leaves = l.leaves(r)
        return leaves.count == 2 && l.kind == .double ? "2 of \(size(leaves[0]))" : leaves.map(size).joined(separator: " + ")
    }

    /// What is still open for these doors, for the row they are on.
    private static func open(_ t: Takeoff, _ o: Output, _ ids: [Int]) -> String {
        let mine = Set(ids)
        return t.blocking(o).filter { $0.openings.isEmpty ? $0.openings.count == mine.count : !mine.isDisjoint(with: $0.openings) }.map(\.title).joined(separator: "; ")
    }

    public static func csv(_ t: Takeoff) -> String {
        func field(_ s: String) -> String {
            // Quotes for commas; a leading apostrophe so a spreadsheet never runs a tag as a formula.
            let safe = s.first.map { "=+-@\t\r".contains($0) } == true ? "'" + s : s
            return safe.contains(where: { ",\"\n\r".contains($0) }) ? "\"" + safe.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : safe
        }
        let naming = t.setup.naming, r = t.order.rules, state = t.isFinal(.quantities) ? "ready" : "draft"
        var rows = [["Tag", "Type", "Opening W (mm)", "Opening H (mm)", "Leaf (mm)", naming.label(.clockwise), naming.label(.anticlockwise), "No hand", "Quantity", "Leaf (sq ft)", "Frame (ft)", "Hinges", "Height assumed", "Material and finish", "Doors", "Status", "To settle"]]
        for l in t.order.lines {
            rows.append([
                l.tag ?? "", l.kind.title, String(Int(l.width.rounded())), String(Int(l.height.rounded())), leafText(l, r),
                String(l.clockwise), String(l.anticlockwise), String(l.unhanded), String(l.quantity),
                l.leafSqFt(r).fixed(2), l.frameFt(r).fixed(2), String(l.hinges(r)), l.heightAssumed ? "yes" : "no", l.make ?? "",
                l.openings.map(String.init).joined(separator: " "), state, open(t, .quantities, l.openings),
            ])
        }
        // The mark at the start tells Excel the text is UTF-8, without which Hindi and ₹ come out as nonsense.
        return "\u{FEFF}" + rows.map { $0.map(field).joined(separator: ",") }.joined(separator: "\r\n") + "\r\n"
    }

    // MARK: - Workbook

    public static func workbook(_ t: Takeoff) -> Workbook {
        let reason = [Output.order, .cutting, .quotation].lazy.compactMap { t.blocking($0).isEmpty || ($0 == .quotation && !t.order.isPriced) ? nil : t.draftReason($0) }.first
        var sheets = [order(t, reason), doors(t)]
        if !t.fittings.isEmpty {
            sheets.append(Workbook.Sheet(name: "Fittings", widths: [26, 10, 70], rows: banner(t.draftReason(.order)) + [["Fitting", "Quantity", "For doors"].map { .heading($0) }] + t.fittings.map { f in
                [.text(f.name), .number(Double(f.quantity)), .text(f.openings.map(String.init).joined(separator: ", "))]
            }, frozen: t.draftReason(.order) == nil ? 1 : 2))
        }
        if t.order.isPriced { sheets.append(prices(t)) }
        if !t.cutting.patterns.isEmpty || !t.cutting.isComplete { sheets.append(cutting(t)) }
        let out = t.excluded
        if !out.isEmpty {
            sheets.append(Workbook.Sheet(name: "Left out", widths: [8, 22, 10, 16, 10, 48, 40], rows: [["Door", "Sheet", "Tag", "Type", "Width", "Why", "Note"].map { .heading($0) }] + out.map { o, why in
                [.size(Double(o.id)), .text(t.name(ofSheet: o.sheet)), .text(o.tag ?? ""), .text(o.door.kind.title), .size(o.width), .text(why.text), .text(o.decision.note ?? "")]
            }, frozen: 1, filter: true))
        }
        if !t.issues.isEmpty {
            sheets.append(Workbook.Sheet(name: "Settle first", widths: [54, 80, 48, 44, 24], rows: [["What", "Detail", "What to do", "Holds up", "Doors"].map { .heading($0) }] + t.issues.map { i in
                [.wrapped(i.title), .wrapped(i.detail), .wrapped(i.advice), .wrapped(i.need == nil ? "Nothing. Worth a look" : i.outputs.map(\.title).joined(separator: ", ")), .wrapped(i.openings.map(String.init).joined(separator: ", "))]
            }, frozen: 1))
        }
        return Workbook(sheets, title: "Door order, \(t.project)", date: t.date)
    }

    private static func banner(_ why: String?) -> [[Workbook.Cell]] { why.map { [[.draft("DRAFT. \($0) See the sheet “Settle first”.")]] } ?? [] }

    private static func order(_ t: Takeoff, _ why: String?) -> Workbook.Sheet {
        let o = t.order, r = o.rules, priced = o.isPriced, n = t.setup.naming
        var head = ["Tag", "Type", "Opening W", "Opening H", "Leaf size", n.label(.clockwise), n.label(.anticlockwise), "No hand", "Quantity", "Leaf sq ft", "Frame ft", "Hinges", "Material and finish", "Doors"]
        if priced { head += ["Rate", "Amount"] }
        var rows: [[Workbook.Cell]] = banner(why) + [
            [.title(t.project)], [.text("\(t.scope), \(t.dateText)")],
            [.text("Sizes in millimetres. Leaf sizes allow for a \(plain(r.frameFace)) mm frame, a \(plain(r.rebate)) mm rebate, \(plain(r.gap)) mm gaps and \(plain(r.floorGap)) mm at the floor.")], [], head.map { .heading($0) },
        ]
        let top = rows.count, first = top + 1
        for l in o.lines {
            let at = rows.count + 1
            var row: [Workbook.Cell] = [
                .text(l.tag ?? "no tag"), .text(l.kind.title), .size(l.width), .size(l.height), .text(leafText(l, r)),
                .number(Double(l.clockwise)), .number(Double(l.anticlockwise)), .number(Double(l.unhanded)), .number(Double(l.quantity)),
                .decimal(l.leafSqFt(r)), .decimal(l.frameFt(r)), .number(Double(l.hinges(r))), .text(l.make ?? ""), .text(l.openings.map(String.init).joined(separator: ", ")),
            ]
            if priced {
                if let rate = l.rate.known, let a = l.amount { row += [.money(rate), .formula("I\(at)*O\(at)", .money(a))] }
                else { row += [.text("no price yet"), .text("")] }
            }
            rows.append(row)
        }
        let last = rows.count
        if last >= first {
            func sum(_ c: String, _ v: Workbook.Cell) -> Workbook.Cell { .formula("SUM(\(c)\(first):\(c)\(last))", v) }
            var total: [Workbook.Cell] = Array(repeating: .empty, count: 8) + [sum("I", .total(Double(o.quantity))), sum("J", .total(o.leafSqFt.double, decimals: 2)), sum("K", .total(o.frameFt.double, decimals: 2)), sum("L", .total(Double(o.hinges)))]
            if priced { total += [.empty, .empty, .empty, sum("P", .moneyTotal(o.goods))] }
            rows.append(total)
        }
        if o.lines.contains(where: \.heightAssumed) { rows += [[], [.text("Some heights are not on the drawing. \(Int(r.usualHeight)) mm was used for them. Confirm before cutting.")]] }
        if o.lines.contains(where: { $0.kind == .unequal }) { rows += [[], [.text("The hand of an unequal pair is the hand of its wide leaf, which is the first size given.")]] }
        return Workbook.Sheet(name: "Order", widths: [10, 16, 11, 11, 26, 15, 18, 9, 10, 11, 10, 9, 30, 18, 14, 16], rows: rows, frozen: top)
    }

    /// One row to a door and the names of the columns on row 1, so it can be sorted and filtered without disturbing anything.
    private static func doors(_ t: Takeoff) -> Workbook.Sheet {
        let n = t.setup.naming, state = t.isFinal(.order) ? "ready" : "DRAFT"
        let head = ["Door", "Sheet", "Tag", "Type", "Width", "Width from", "Height", "Height from", "Hand", "How to check it on site", "From", "Opens into", "Material and finish", "Lock", "Floors", "Checked", "Certainty", "Status", "To settle", "Note"]
        let rows: [[Workbook.Cell]] = t.openings.filter(\.isOrdered).map { o in
            let s = o.size(t.order.rules)
            return [
                .size(Double(o.id)), .text(t.name(ofSheet: o.sheet)), .text(o.tag ?? ""), .text(o.door.kind.title), .size(s.width), .text(s.widthFrom.text), .size(s.height), .text(s.heightFrom.text),
                .text(o.hand.map(n.label) ?? ""), .text(o.hand.map(HandNaming.plain) ?? ""), .text(o.from ?? ""), .text(o.into ?? ""), .text(o.make ?? ""),
                .text(o.door.swings && !(o.door.doubleAction && o.decision.lock == nil) ? FittingList.lock(o, t.setup.locks) : ""), .number(Double(o.count)),
                .text(o.isAccepted ? "yes" : "no"), .text(o.addedByHand ? "added by hand" : "\(Int(o.read.confidence * 100))%"), .text(state), .text(open(t, .order, [o.id])), .text(o.decision.note ?? ""),
            ]
        }
        return Workbook.Sheet(name: "Every door", widths: [8, 20, 9, 16, 9, 26, 9, 26, 18, 44, 20, 20, 30, 18, 8, 9, 14, 9, 60, 40], rows: [head.map { .heading($0) }] + rows, frozen: 1, filter: true)
    }

    /// Every figure of the quotation, worked out in the open. Changing a rate here carries through to the total.
    private static func prices(_ t: Takeoff) -> Workbook.Sheet {
        let o = t.order, r = o.rules, terms = t.setup.terms
        var rows = banner(t.draftReason(.quotation))
        rows.append(["Door", "Size", "Supplier", "Leaf sq ft each", "x leaf rate", "Frame ft each", "x frame rate", "Hinges each", "x hinge rate", "Rate", "Quantity", "Amount"].map { .heading($0) })
        let top = rows.count, first = top + 1
        for l in o.lines {
            let at = rows.count + 1
            var row: [Workbook.Cell] = [.text(l.name), .text(l.sizeText), .text(l.supplier ?? (l.isBoughtIn ? "" : "Own workshop"))]
            if let p = l.parts, let a = r.leafRate, let b = r.frameRate, let c = r.hingeRate {
                row += [.decimal(p.leafSqFt), .money(a), .decimal(p.frameFt), .money(b), .number(Double(p.hinges)), .money(c)]
                // MROUND would do, but not every spreadsheet has it.
                let step = r.rateStep.rupees, sum = "D\(at)*E\(at)+F\(at)*G\(at)+H\(at)*I\(at)"
                row.append(.formula("ROUND((\(sum))/\(step),0)*\(step)", .money(l.rate.known ?? .zero)))
            } else {
                row += Array(repeating: .empty, count: 6)
                row.append(l.rate.known.map { .money($0) } ?? .text("no price yet"))
            }
            row.append(.number(Double(l.quantity)))
            row.append(l.amount.map { .formula("J\(at)*K\(at)", .money($0)) } ?? .text(""))
            rows.append(row)
        }
        let last = rows.count
        if let q = t.quote {
            func line(_ name: String, _ f: String, _ m: Money, strong: Bool = false) { rows.append(Array(repeating: Workbook.Cell.empty, count: 10) + [.text(name), .formula(f, strong ? .moneyTotal(m) : .money(m))]) }
            line(q.isComplete ? "Total before tax" : "Priced so far", "SUM(L\(first):L\(last))", q.goods, strong: true)
            let goods = rows.count
            line("Less \(terms.discount.fixedShort)%", "ROUND(L\(goods)*\(terms.discount.fixedShort)/100,2)", q.discount)
            line("After discount", "L\(goods)-L\(goods + 1)", q.net)
            if terms.rounding == .invoice { line("GST at \(terms.gst.fixedShort)%", "ROUND(L\(goods + 2)*\(terms.gst.fixedShort)/100,2)", q.tax) }
            else { rows.append(Array(repeating: Workbook.Cell.empty, count: 10) + [.text("GST at \(terms.gst.fixedShort)%, on each line"), .money(q.tax)]) }
            line(q.isComplete ? "Total" : "So far", "L\(goods + 2)+L\(goods + 3)", q.payable, strong: true)
            if !q.isComplete { rows.append([.draft("\(q.missing.count) line\(q.missing.count == 1 ? " has" : "s have") no price yet, so this is not the full amount.")]) }
        }
        let by = Dictionary(grouping: o.lines.filter { $0.amount != nil }, by: { $0.supplier ?? ($0.isBoughtIn ? "Supplier not named" : "Own workshop") })
        if by.count > 1 {
            rows += [[], [.heading("Who supplies what"), .heading("Doors"), .heading("Amount before tax")]]
            for (who, l) in by.sorted(by: { $0.key < $1.key }) { rows.append([.text(who), .number(Double(l.reduce(0) { $0 + $1.quantity })), .money(l.compactMap(\.amount).reduce(.zero, +))]) }
        }
        return Workbook.Sheet(name: "Prices", widths: [24, 14, 22, 14, 13, 13, 13, 11, 13, 14, 20, 16], rows: rows, frozen: top)
    }

    /// One row to a physical bar. The last column proves the bar: it is zero when nothing is lost or invented.
    private static func cutting(_ t: Takeoff) -> Workbook.Sheet {
        let c = t.cutting, why = t.draftReason(.cutting)
        var rows = banner(why)
        rows.append(["Bar", "Like bars", "Length", "From", "Cut into", "Pieces", "Pieces mm", "Saw mm", "Squared mm", "Left over", "Check"].map { .heading($0) })
        let top = rows.count
        var n = 0
        for p in c.patterns {
            for cut in p.cuts {
                n += 1
                let at = rows.count + 1, words = cut.pieces.map { "\(plain($0.length)) \($0.name) \($0.tag ?? "no tag")/\($0.door.map(String.init) ?? "")" }.joined(separator: " + ")
                rows.append([.number(Double(n)), .text("\(p.id)"), .size(cut.stock), .text(cut.owned ? "in stock" : "to buy"), .text(words), .number(Double(cut.pieces.count)), .size(cut.pieces.reduce(0) { $0 + $1.length }),
                             .size(cut.sawn), .size(cut.trim), .size(cut.offcut), .formula("C\(at)-G\(at)-H\(at)-I\(at)-J\(at)", .size(cut.stock - cut.pieces.reduce(0) { $0 + $1.length } - cut.sawn - cut.trim - cut.offcut))])
            }
        }
        rows.append([.total(Double(c.bars)), .empty, .total(c.total), .text("\(String(format: "%.1f", c.waste * 100))% of the timber is not in a piece."), .empty])
        for (name, list) in [("Too long for any timber ticked", c.tooLong), ("Not enough timber for", c.short)] where !list.isEmpty {
            rows.append([.draft("\(name): " + list.map { "\(plain($0.length)) \($0.name) \($0.tag ?? "no tag")/\($0.door.map(String.init) ?? "")" }.joined(separator: ", "))])
        }
        return Workbook.Sheet(name: "Frame cutting", widths: [8, 10, 10, 11, 90, 8, 11, 9, 11, 10, 8], rows: rows, frozen: top)
    }
}
