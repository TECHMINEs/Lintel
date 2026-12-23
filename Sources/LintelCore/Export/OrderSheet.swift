import CoreGraphics
import Foundation

/// The printed order: one A4 page or more, ready to hand to a workshop.
public enum OrderSheet {
    public static func pdf(_ t: Takeoff, fonts: Fonts = Fonts()) -> Data {
        let order = t.order, r = order.rules, priced = order.isPriced, naming = t.setup.hands
        let margin = 40.0, right = 595 - margin
        // Column edges; numbers sit against the right one.
        let cols: [(name: String, x: Double, right: Bool)] = [
            ("Tag", margin, false), ("Type", margin + 44, false), ("Opening", margin + 128, false), ("Leaf", margin + 196, false),
            ("Closes ↻", margin + 356, true), ("Closes ↺", margin + 404, true), ("Quantity", priced ? margin + 450 : right, true),
        ] + (priced ? [("Amount", right, true)] : [])

        func head(_ p: Paper) {
            let grey = CGColor(gray: 0.72, alpha: 1), top = p.page.height
            p.pen.box(CGRect(x: 0, y: top - 92, width: p.page.width, height: 92), CGColor(gray: 0, alpha: 1))
            p.pen.box(CGRect(x: 0, y: top - 95, width: p.page.width, height: 3), CGColor(srgbRed: 1, green: 0.149, blue: 0.149, alpha: 1))
            p.pen.text("Door order", margin, top - 48, 24, font: fonts.display, color: Pen.white)
            p.pen.text(t.project, margin, top - 70, 11, color: grey, width: 330)
            p.pen.text(t.dateText, right, top - 48, 10, color: Pen.white, right: true)
            p.pen.text(t.scope, right, top - 70, 10, color: grey, right: true, width: 170)
            p.y = top - 124
        }
        return Paper.make(title: "Door order, \(t.project)", fonts: fonts, margin: margin, draft: t.draftReason(.order),
                          foot: "Sizes in millimetres. Read from the drawing by Lintel and to be checked on site before cutting.", head: head) { p in
            let pen = p.pen, counts = order.counts
            func heads() {
                if let s = naming.supplier {
                    // The supplier reads down these two columns, so their own words stand at the top of them.
                    for (c, n) in [(Closing.clockwise, 4), (.anticlockwise, 5)] { pen.whole(s.word(c), cols[n].x, p.y, 8.5, font: fonts.display, color: Pen.red, right: true, width: 50) }
                    p.y -= 11
                }
                for c in cols { pen.text(c.name, c.x, p.y, 8.5, font: fonts.strong, color: Pen.soft, right: c.right) }
                p.y -= 7; pen.line(margin, p.y, right, p.y, 1, Pen.ink); p.y -= 17
            }
            // Totals first: the question a workshop asks is "how many, how much?"
            let totals = [("\(counts.openings)", counts.openings == 1 ? "door" : "doors"), ("\(counts.leaves)", counts.leaves == 1 ? "leaf to make" : "leaves to make"), (order.leafSqFt.fixed(0), "sq ft of leaf"),
                          (order.frameFt.fixed(0), "ft of frame"), (String(format: "%.1f", order.frameTimber), "cu ft of timber"), ("\(order.hinges)", "hinges")]
            let step = (right - margin) / Double(totals.count)
            for (i, x) in totals.enumerated() {
                pen.text(x.0, margin + step * Double(i), p.y - 14, 21, font: fonts.display)
                pen.text(x.1, margin + step * Double(i), p.y - 28, 8.5, color: Pen.soft)
            }
            p.y -= 62
            heads()
            for l in order.lines {
                // Doors without a hand are never the reason to leave out those that have one.
                let below = [l.make, l.handed > 0 ? l.withoutHand : nil].compactMap { $0 }.joined(separator: ", ")
                p.need(below.isEmpty ? 21 : 31, again: heads)
                pen.text(l.tag ?? "no tag", cols[0].x, p.y, 10, font: fonts.strong, color: l.tag == nil ? Pen.soft : Pen.ink, width: 42)
                pen.text(l.kind.title, cols[1].x, p.y, 9.5, width: 80)
                pen.text(l.sizeText + (l.heightAssumed ? "*" : ""), cols[2].x, p.y, 9.5)
                pen.text(OrderExport.leafText(l, r), cols[3].x, p.y, 9.5, width: 118)
                if l.unhanded == 0 || l.handed > 0 {
                    pen.text(l.clockwise == 0 ? "–" : "\(l.clockwise)", cols[4].x, p.y, 9.5, right: true)
                    pen.text(l.anticlockwise == 0 ? "–" : "\(l.anticlockwise)", cols[5].x, p.y, 9.5, right: true)
                } else { pen.text(l.withoutHand ?? "no hand", cols[5].x, p.y, 9, color: Pen.soft, right: true) }
                pen.text("\(l.quantity)", cols[6].x, p.y, 10, font: fonts.strong, right: true)
                if priced { pen.text(l.amount?.text() ?? "no price", cols[7].x, p.y, 9.5, color: l.amount == nil ? Pen.soft : Pen.ink, right: true) }
                if !below.isEmpty { p.y -= 11; pen.text(below, cols[1].x, p.y, 8, color: Pen.soft, width: 300) }
                p.y -= 7; pen.line(margin, p.y, right, p.y); p.y -= 14
            }
            if priced {
                p.need(24)
                let all = order.lines.allSatisfy { $0.amount != nil }
                pen.text("\(all ? "Total" : "Priced so far"), before tax  \(order.goods.text())", right, p.y - 2, 12, font: fonts.display, right: true)
                p.y -= 24
            }
            if order.lines.contains(where: { $0.kind == .unequal }) { p.passage("The hand of an unequal pair is the hand of its wide leaf.", margin, 8.5, color: Pen.soft, width: right - margin) }
            if order.lines.contains(where: \.heightAssumed) { p.passage("* The drawing gives no height for these. \(Int(r.usualHeight)) mm is assumed.", margin, 8.5, color: Pen.soft, width: right - margin) }

            p.need(134)
            p.y -= 20
            pen.text("Which way it hangs", margin, p.y, 11, font: fonts.display)
            p.y -= 62
            for (i, c) in [Closing.clockwise, .anticlockwise].enumerated() {
                let x = margin + 22 + Double(i) * 258
                pen.swing(c, x, p.y, 40)
                pen.whole(naming.full(c), x + 74, p.y + 27, 10, font: fonts.strong, width: 180)
                pen.text("Closes \(c.rawValue), seen from above.", x + 74, p.y + 13, 8.5, color: Pen.soft)
                pen.text(HandNaming.plain(c), x + 74, p.y + 1, 8.5, color: Pen.soft, width: 170)
            }
            p.y -= 26
            list(t.blocking(.order), p, fonts, "Settle these before ordering")
        }
    }

    /// What is still open, in full, so nobody has to go back to the app to find out why it is a draft.
    static func list(_ issues: [Issue], _ p: Paper, _ fonts: Fonts, _ title: String) {
        guard !issues.isEmpty else { return }
        p.need(50)
        p.y -= 12
        p.pen.text(title, p.margin, p.y, 11, font: fonts.display, color: Pen.red)
        p.y -= 18
        for i in issues {
            p.need(28)
            p.pen.text("•", p.margin, p.y, 9, color: Pen.red)
            p.passage(i.sentence, p.margin + 10, 9, width: p.right - p.margin - 10)
            p.y -= 2
        }
    }
}
