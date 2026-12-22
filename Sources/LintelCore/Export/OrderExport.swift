import Foundation

/// Everything an order sheet needs besides the lines themselves.
public struct OrderDetails: Sendable {
    public var project: String
    public var sheet: String
    public var date: Date
    public var naming: HandNaming
    public var warnings: [String]
    public var locks = LockRule.usual

    public init(project: String, sheet: String, date: Date = .now, naming: HandNaming = .indian, warnings: [String] = []) {
        self.project = project; self.sheet = sheet; self.date = date; self.naming = naming; self.warnings = warnings
    }
}

public enum OrderExport {
    static func size(_ s: (width: Double, height: Double)) -> String { "\(Int(s.width.rounded())) x \(Int(s.height.rounded()))" }

    static func leafText(_ l: OrderLine, _ r: ShopRules) -> String {
        let leaves = l.leaves(r)
        guard !l.isBoughtIn else { return "By supplier" }
        return leaves.count == 2 && l.kind == .double ? "2 of \(size(leaves[0]))" : leaves.map(size).joined(separator: " + ")
    }

    public static func csv(_ order: Order, naming: HandNaming) -> String {
        func field(_ s: String) -> String {
            // Quotes for commas; a leading apostrophe so a spreadsheet never runs a tag as a formula.
            let safe = s.first.map { "=+-@".contains($0) } == true ? "'" + s : s
            return safe.contains(where: { ",\"\n".contains($0) }) ? "\"" + safe.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : safe
        }
        var rows = [["Tag", "Type", "Opening W (mm)", "Opening H (mm)", "Leaf (mm)", naming.label(.clockwise), naming.label(.anticlockwise), "No hand", "Quantity", "Leaf area (sq m)", "Frame (m)", "Hinges", "Height assumed"]]
        for l in order.lines {
            rows.append([
                l.tag ?? "", l.kind.title, String(Int(l.width.rounded())), String(Int(l.height.rounded())), leafText(l, order.rules),
                String(l.clockwise), String(l.anticlockwise), String(l.unhanded), String(l.quantity),
                String(format: "%.2f", l.leafArea(order.rules)), String(format: "%.2f", l.frameLength(order.rules)), String(l.hinges()), l.heightAssumed ? "yes" : "no",
            ])
        }
        return rows.map { $0.map(field).joined(separator: ",") }.joined(separator: "\r\n") + "\r\n"
    }

    public static func workbook(_ order: Order, openings: [Opening], details: OrderDetails) -> Workbook {
        let r = order.rules, priced = order.price > 0
        var head = ["Tag", "Type", "Opening W", "Opening H", "Leaf size", details.naming.label(.clockwise), details.naming.label(.anticlockwise), "No hand", "Quantity", "Leaf sq ft", "Frame ft", "Hinges"]
        if priced { head.append("Amount ₹") }
        var rows: [[Workbook.Cell]] = [
            [.text(details.project)], [.text(details.sheet)], [.text("Sizes in millimetres. Leaf sizes allow for a \(Int(r.frameFace)) mm frame, a \(Int(r.rebate)) mm rebate and \(Int(r.gap)) mm gaps.")], [],
            head.map { .heading($0) },
        ]
        for l in order.lines {
            var row: [Workbook.Cell] = [
                .text(l.tag ?? "no tag"), .text(l.kind.title), .number(l.width.rounded()), .number(l.height.rounded()), .text(leafText(l, r)),
                .number(Double(l.clockwise)), .number(Double(l.anticlockwise)), .number(Double(l.unhanded)), .number(Double(l.quantity)),
                .number(l.leafArea(r) * 10.7639, decimals: 2), .number(l.frameLength(r) * 3.28084, decimals: 2), .number(Double(l.hinges())),
            ]
            if priced { row.append(.number(l.price(r), decimals: 2)) }
            rows.append(row)
        }
        var total: [Workbook.Cell] = [.empty, .empty, .empty, .empty, .empty, .empty, .empty, .empty, .total(Double(order.quantity)),
                                      .total(order.leafArea * 10.7639, decimals: 2), .total(order.frameLength * 3.28084, decimals: 2), .total(Double(order.hinges))]
        if priced { total.append(.total(order.price, decimals: 2)) }
        rows.append(total)
        if order.lines.contains(where: \.heightAssumed) { rows += [[], [.text("Some heights are not on the drawing. \(Int(r.usualHeight)) mm was used for them. Confirm before cutting.")]] }

        let list: [[Workbook.Cell]] = [["Door", "Tag", "Type", "Width", "Height", "Hand", "How to check it on site", "From", "Opens into", "Checked", "Certainty"].map { .heading($0) }]
            + openings.filter(\.isOrdered).map { o in
                [.number(Double(o.id)), .text(o.tag ?? ""), .text(o.door.kind.title), .number(o.width.rounded()), o.height.map { .number($0.rounded()) } ?? .text("not given"),
                 .text(o.closing.map(details.naming.label) ?? ""), .text(o.closing.map(HandNaming.plain) ?? ""), .text(o.from ?? ""), .text(o.into ?? ""),
                 .text(o.review == .accepted ? "yes" : "no"), .text("\(Int(o.door.confidence * 100))%")]
            }
        var sheets = [
            Workbook.Sheet(name: "Order", widths: [10, 16, 11, 11, 24, 15, 18, 9, 10, 11, 10, 9, 13], rows: rows, frozen: 5),
            Workbook.Sheet(name: "Every door", widths: [7, 9, 16, 9, 10, 18, 46, 20, 20, 9, 10], rows: list, frozen: 1),
        ]
        let fittings = FittingList.list(openings, order: order, locks: details.locks)
        if !fittings.isEmpty {
            sheets.append(Workbook.Sheet(name: "Fittings", widths: [24, 10, 60], rows: [["Fitting", "Quantity", "For doors"].map { .heading($0) }] + fittings.map { f in
                [.text(f.name), .number(Double(f.quantity)), .text(f.openings.map(String.init).joined(separator: ", "))]
            }, frozen: 1))
        }
        let cut = order.cutList
        if !cut.patterns.isEmpty {
            var plan: [[Workbook.Cell]] = [["Bars", "Stock length", "Cut into", "Offcut"].map { .heading($0) }]
            for p in cut.patterns {
                let parts = p.pieces.reduce(into: [(String, Int)]()) { a, x in
                    let words = "\(Int(x.length.rounded())) (\(x.name))"
                    if a.last?.0 == words { a[a.count - 1].1 += 1 } else { a.append((words, 1)) }
                }.map { $0.1 > 1 ? "\($0.1) x \($0.0)" : $0.0 }.joined(separator: " + ")
                plan.append([.number(Double(p.count)), .number(p.stock), .text(parts), .number(p.offcut.rounded())])
            }
            plan.append([.total(Double(cut.bars)), .total(cut.bought), .text("\(String(format: "%.1f", cut.waste * 100))% of the timber is left over. Each cut loses \(Int(r.kerf)) mm to the saw."), .empty])
            sheets.append(Workbook.Sheet(name: "Frame cutting", widths: [8, 14, 80, 10], rows: plan, frozen: 1))
        }
        if !details.warnings.isEmpty {
            sheets.append(Workbook.Sheet(name: "Check first", widths: [110], rows: [[.heading("Settle these before ordering")]] + details.warnings.map { [.text($0)] }, frozen: 1))
        }
        return Workbook(sheets)
    }
}
