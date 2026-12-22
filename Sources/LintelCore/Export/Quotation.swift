import CoreGraphics
import Foundation

/// The quotation a client receives. It shows figures the order worked out and does no sums of its own.
/// Suppliers, exclusions and file names are the firm's business and stay out of it.
public enum Quotation {
    public static func pdf(_ t: Takeoff, fonts: Fonts = Fonts()) -> Data {
        let terms = t.setup.terms, r = t.order.rules, margin = 44.0, right = 595 - margin
        let cols = [("Door", margin), ("Size", margin + 190), ("Qty", margin + 296), ("Rate", margin + 396), ("Amount", right)]
        let day = Date.FormatStyle.dateTime.day().month(.wide).year().locale(Locale(identifier: "en_IN"))
        let until = Calendar.current.date(byAdding: .day, value: terms.validDays, to: t.date) ?? t.date

        func head(_ p: Paper) {
            let top = p.page.height, named = !terms.firm.trimmingCharacters(in: .whitespaces).isEmpty
            p.pen.text(named ? terms.firm : "Your firm's name", margin, top - 62, 20, font: fonts.display, color: named ? Pen.ink : Pen.soft, width: 350)
            var y = top - 78
            for l in p.pen.wrap(terms.address, 8.5, width: 380).prefix(4) where !l.isEmpty { p.pen.text(l, margin, y, 8.5, color: Pen.soft); y -= 11 }
            if !terms.gstin.isEmpty { p.pen.text("GSTIN \(terms.gstin)", margin, y, 8.5, color: Pen.soft, width: 380); y -= 11 }
            p.pen.text("Quotation", right, top - 62, 20, font: fonts.display, color: Pen.red, right: true)
            p.pen.text(terms.label.isEmpty ? t.dateText : "No. \(terms.label)", right, top - 78, 8.5, color: Pen.soft, right: true, width: 160)
            if !terms.label.isEmpty { p.pen.text(t.dateText, right, top - 89, 8.5, color: Pen.soft, right: true) }
            y = min(y, top - 89) - 1
            p.pen.line(margin, y, right, y, 1.4, Pen.ink)
            p.y = y - 26
        }
        return Paper.make(title: "Quotation, \(t.project)", fonts: fonts, margin: margin, draft: t.draftReason(.quotation), foot: terms.label.isEmpty ? "" : "Quotation \(terms.label)", head: head) { p in
            let pen = p.pen
            for (name, v) in [("For", terms.client), ("Project", t.project), ("Valid until", until.formatted(day))] where !v.isEmpty {
                pen.text(name, margin, p.y, 9, color: Pen.soft)
                p.passage(v, margin + 76, 10, font: fonts.strong, width: right - margin - 76)
                p.y -= 2
            }
            p.y -= 14
            func heads() {
                for (i, c) in cols.enumerated() { pen.text(c.0, c.1, p.y, 8.5, font: fonts.strong, color: Pen.soft, right: i > 1) }
                p.y -= 7; pen.line(margin, p.y, right, p.y, 0.8, Pen.ink); p.y -= 18
            }
            heads()
            for (n, l) in t.order.lines.enumerated() {
                let about = [l.make, l.isBoughtIn ? "Frame included" : "Leaf \(OrderExport.leafText(l, r)), frame \(Int(r.frameDepth)) x \(Int(r.frameFace))"].compactMap { $0 }.joined(separator: ". ")
                let small = pen.wrap(about, 8, width: 280)
                // The last line takes the totals with it, so they never stand alone on a page.
                p.need(26 + 10 * Double(small.count) + (n == t.order.lines.count - 1 ? 130 : 0), again: heads)
                pen.text(l.name, cols[0].1, p.y, 10, font: fonts.strong, width: 182)
                pen.text("\(l.sizeText) mm", cols[1].1, p.y, 9.5)
                pen.text("\(l.quantity)", cols[2].1, p.y, 9.5, right: true)
                pen.text(l.rate.text, cols[3].1, p.y, 9.5, color: l.rate.known == nil ? Pen.soft : Pen.ink, right: true)
                if let a = l.amount { pen.text(a.text(), cols[4].1, p.y, 10, font: fonts.strong, right: true) } else { pen.text("to follow", cols[4].1, p.y, 9.5, color: Pen.soft, right: true) }
                p.y -= 12
                for s in small { pen.text(s, cols[0].1, p.y, 8, color: Pen.soft); p.y -= 10 }
                p.y += 2; pen.line(margin, p.y, right, p.y); p.y -= 16
            }
            p.need(120)
            if let q = t.quote, q.lines.contains(where: { $0.amount != nil }) {
                var rows: [(String, Money)] = [(q.isComplete ? "Total before tax" : "Lines priced so far", q.goods)]
                if q.discount > .zero { rows += [("Less \(terms.discount.fixedShort)%", Money.zero - q.discount), ("After discount", q.net)] }
                rows.append(("GST at \(terms.gst.fixedShort)%", q.tax))
                for (name, v) in rows {
                    pen.text(name, cols[3].1, p.y, 9.5, color: Pen.soft, right: true); pen.text(v.text(), right, p.y, 10, font: fonts.strong, right: true); p.y -= 17
                }
                p.y -= 7; pen.line(cols[2].1 - 30, p.y + 16, right, p.y + 16, 0.8, Pen.ink)
                pen.text(q.isComplete ? "Total" : "So far", cols[3].1, p.y, 12, font: fonts.display, right: true)
                pen.text(q.payable.text(), right, p.y, 14, font: fonts.display, right: true)
                p.y -= 24
                if q.isComplete { p.passage(q.payable.words, margin, 9, color: Pen.soft, width: right - margin) }
                else { p.passage("\(q.missing.count == 1 ? "One line has" : "\(q.missing.count) lines have") no price yet, so this is not the full amount.", margin, 9, color: Pen.red, width: right - margin) }
            } else { p.passage("Nothing is priced yet.", margin, 9, color: Pen.red, width: right - margin) }
            p.y -= 18
            p.need(110)
            if !terms.notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                pen.text("Notes", margin, p.y, 10, font: fonts.display); p.y -= 15
                p.passage(terms.notes, margin, 9, color: Pen.soft, width: right - margin)
            }
            p.passage("Sizes were read from the drawing and will be confirmed on site before work starts.", margin, 9, color: Pen.soft, width: right - margin)
            p.need(48)
            pen.line(right - 150, 84, right, 84, 0.6, Pen.ink)
            pen.text("For \(terms.firm.isEmpty ? "the firm" : terms.firm)", right, 70, 8.5, color: Pen.soft, right: true, width: 220)
            if !t.isFinal(.quotation) { OrderSheet.list(t.blocking(.quotation), p, fonts, "Settle these before sending") }
        }
    }
}
