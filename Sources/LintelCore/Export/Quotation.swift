import CoreGraphics
import Foundation

/// The commercial side of an order.
public struct QuoteTerms: Codable, Hashable, Sendable {
    public var firm = ""
    public var address = ""
    public var gstin = ""
    public var client = ""
    public var number = ""
    /// Percent. 18 is where doors usually fall, but the rate is the firm's to confirm.
    public var gst = 18.0
    public var validDays = 30.0
    public var notes = "Fitting, polish and transport are not included unless stated."
    public init() {}
}

public enum Quotation {
    public struct Total: Equatable, Sendable { public var goods: Double, tax: Double, whole: Double }

    /// Rounded once, at the end of each figure, so the page always adds up.
    public static func total(_ order: Order, _ t: QuoteTerms) -> Total {
        let goods = order.price, tax = (goods * t.gst / 100).rounded()
        return Total(goods: goods, tax: tax, whole: goods + tax)
    }

    public static func pdf(_ order: Order, terms: QuoteTerms, details: OrderDetails, fonts: OrderSheet.Fonts = .init()) -> Data {
        let page = CGSize(width: 595, height: 842), margin = 44.0, right = page.width - margin
        var media = CGRect(origin: .zero, size: page)
        let out = NSMutableData()
        guard let consumer = CGDataConsumer(data: out), let ctx = CGContext(consumer: consumer, mediaBox: &media, [kCGPDFContextTitle: "Quotation, \(details.project)"] as CFDictionary) else { return Data() }
        let pen = OrderSheet.Pen(ctx: ctx, fonts: fonts), soft = OrderSheet.soft, ink = OrderSheet.ink
        let day = Date.FormatStyle.dateTime.day().month(.wide).year().locale(Locale(identifier: "en_IN"))
        let cols = [("Door", margin), ("Size", margin + 178), ("Qty", margin + 300), ("Rate", margin + 398), ("Amount", right)]
        var y = 0.0, number = 0

        func open() {
            ctx.beginPDFPage(nil)
            number += 1
            pen.text(terms.firm.isEmpty ? "Your firm's name" : terms.firm, margin, page.height - 62, 20, font: fonts.display, color: terms.firm.isEmpty ? soft : ink, width: 330)
            pen.text([terms.address, terms.gstin.isEmpty ? "" : "GSTIN \(terms.gstin)"].filter { !$0.isEmpty }.joined(separator: "   "), margin, page.height - 78, 8.5, color: soft, width: 380)
            pen.text("Quotation", right, page.height - 62, 20, font: fonts.display, color: OrderSheet.red, right: true)
            pen.text(details.date.formatted(day), right, page.height - 78, 8.5, color: soft, right: true)
            pen.line(margin, page.height - 92, right, page.height - 92, 1.4, ink)
            pen.text("Page \(number)", right, 28, 8, color: soft, right: true)
            y = page.height - 118
        }
        func heads() {
            for (i, c) in cols.enumerated() { pen.text(c.0, c.1, y, 8.5, font: fonts.strong, color: soft, right: i > 1) }
            y -= 7; pen.line(margin, y, right, y, 0.8, ink); y -= 18
        }
        func room(_ h: Double, table: Bool = false) { if y - h < 54 { ctx.endPDFPage(); open(); if table { heads() } } }

        open()
        for (name, v) in [("For", terms.client), ("Project", details.project), ("Quotation no.", terms.number), ("Valid until", details.date.addingTimeInterval(terms.validDays * 86_400).formatted(day))] where !v.isEmpty {
            pen.text(name, margin, y, 9, color: soft); pen.text(v, margin + 76, y, 10, font: fonts.strong, width: 400); y -= 16
        }
        y -= 16
        heads()
        for l in order.lines {
            room(34, table: true)
            let kind = "\(l.kind.title.lowercased()) door"
            pen.text(l.tag.map { "\($0), \(kind)" } ?? kind.prefix(1).uppercased() + kind.dropFirst(), cols[0].1, y, 10, font: fonts.strong, width: 170)
            pen.text("\(Int(l.width.rounded())) x \(Int(l.height.rounded())) mm", cols[1].1, y, 9.5)
            pen.text("\(l.quantity)", cols[2].1, y, 9.5, right: true)
            if l.isBoughtIn { pen.text("quoted separately", cols[4].1, y, 9.5, color: soft, right: true) } else {
                pen.text(Rupees.text(l.rate(order.rules)), cols[3].1, y, 9.5, right: true)
                pen.text(Rupees.text(l.price(order.rules)), cols[4].1, y, 10, font: fonts.strong, right: true)
            }
            y -= 12
            pen.text(l.isBoughtIn ? "From its own supplier, frame included" : "Leaf \(OrderExport.leafText(l, order.rules)), frame \(Int(order.rules.frameDepth)) x \(Int(order.rules.frameFace))", cols[0].1, y, 8, color: soft, width: 290)
            y -= 8; pen.line(margin, y, right, y); y -= 16
        }
        let t = total(order, terms)
        room(120)
        for (name, v, big) in [("Total before tax", t.goods, false), ("GST at \(terms.gst.formatted())%", t.tax, false), ("Total", t.whole, true)] {
            if big { y -= 7; pen.line(cols[2].1 - 30, y + 16, right, y + 16, 0.8, ink) }
            pen.text(name, cols[3].1, y, big ? 12 : 9.5, font: big ? fonts.display : fonts.body, color: big ? ink : soft, right: true)
            pen.text(Rupees.text(v), right, y, big ? 14 : 10, font: big ? fonts.display : fonts.strong, right: true)
            y -= big ? 24 : 17
        }
        pen.text(Rupees.words(t.whole), margin, y, 9, color: soft, width: right - margin)
        y -= 34
        room(70)
        if !terms.notes.isEmpty { pen.text("Notes", margin, y, 10, font: fonts.display); y -= 15; pen.text(terms.notes, margin, y, 9, color: soft, width: right - margin); y -= 15 }
        pen.text("Sizes were read from the drawing and will be confirmed on site before work starts.", margin, y, 9, color: soft)
        pen.line(right - 150, 84, right, 84, 0.6, ink)
        pen.text("For \(terms.firm.isEmpty ? "the firm" : terms.firm)", right, 70, 8.5, color: soft, right: true, width: 220)
        ctx.endPDFPage()
        ctx.closePDF()
        return out as Data
    }
}
