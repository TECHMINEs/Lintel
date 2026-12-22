import CoreGraphics
import CoreText
import Foundation

/// The printed order: one A4 page or more, ready to hand to a workshop.
public enum OrderSheet {
    private static let page = CGSize(width: 595, height: 842)
    private static let margin = 40.0
    private static let ink = CGColor(gray: 0.07, alpha: 1), soft = CGColor(gray: 0.42, alpha: 1), rule = CGColor(gray: 0.8, alpha: 1)
    private static let red = CGColor(srgbRed: 0.85, green: 0, blue: 0.05, alpha: 1)

    public struct Fonts: Sendable {
        public var display: String, body: String, strong: String
        public init(display: String = "HelveticaNeue-Bold", body: String = "HelveticaNeue", strong: String = "HelveticaNeue-Bold") {
            self.display = display; self.body = body; self.strong = strong
        }
    }

    private struct Pen {
        let ctx: CGContext
        let fonts: Fonts

        @discardableResult
        func text(_ s: String, _ x: Double, _ y: Double, _ size: Double, font: String? = nil, color: CGColor = ink, right: Bool = false, center: Bool = false, width: Double? = nil) -> Double {
            let f = CTFontCreateWithName((font ?? fonts.body) as CFString, size, nil)
            let whole = NSAttributedString(string: s, attributes: [
                NSAttributedString.Key(kCTFontAttributeName as String): f, NSAttributedString.Key(kCTForegroundColorAttributeName as String): color,
            ])
            var line = CTLineCreateWithAttributedString(whole)
            if let width, CTLineGetTypographicBounds(line, nil, nil, nil) > width {
                let dots = CTLineCreateWithAttributedString(NSAttributedString(string: "…", attributes: whole.attributes(at: 0, effectiveRange: nil)))
                line = CTLineCreateTruncatedLine(line, width, .end, dots) ?? line
            }
            let w = CTLineGetTypographicBounds(line, nil, nil, nil)
            ctx.textPosition = CGPoint(x: right ? x - w : center ? x - w / 2 : x, y: y)
            CTLineDraw(line, ctx)
            return w
        }

        func line(_ x0: Double, _ y0: Double, _ x1: Double, _ y1: Double, _ w: Double = 0.5, _ c: CGColor = rule) {
            ctx.setStrokeColor(c); ctx.setLineWidth(w)
            ctx.move(to: CGPoint(x: x0, y: y0)); ctx.addLine(to: CGPoint(x: x1, y: y1)); ctx.strokePath()
        }

        /// A small plan of a door, so the hand can be checked by eye whatever it is called.
        func swing(_ c: Closing, _ x: Double, _ y: Double, _ r: Double) {
            // Clockwise closing: hinge on the left, opening away.
            let left = c == .clockwise
            let hinge = Point(left ? x : x + r, y), latch = Point(left ? x + r : x, y), tip = Point(left ? x : x + r, y + r)
            ctx.setFillColor(red.copy(alpha: 0.12)!); ctx.addPath(PlanRenderer.wedge(Leaf(hinge: hinge, latch: latch, tip: tip))); ctx.fillPath()
            ctx.setStrokeColor(red); ctx.setLineWidth(0.6)
            ctx.addArc(center: hinge.cg, radius: r, startAngle: left ? 0 : .pi, endAngle: .pi / 2, clockwise: !left); ctx.strokePath()
            line(hinge.x, hinge.y, tip.x, tip.y, 1.6, red)
            line(x - r * 0.45, y, x, y, 2.4, ink); line(x + r, y, x + r * 1.45, y, 2.4, ink)
        }
    }

    public static func pdf(_ order: Order, details: OrderDetails, fonts: Fonts = Fonts()) -> Data {
        var media = CGRect(origin: .zero, size: page)
        let out = NSMutableData()
        guard let consumer = CGDataConsumer(data: out),
              let ctx = CGContext(consumer: consumer, mediaBox: &media, [kCGPDFContextTitle: "Door order, \(details.project)"] as CFDictionary) else { return Data() }
        let pen = Pen(ctx: ctx, fonts: fonts), r = order.rules, right = page.width - margin
        let priced = order.price > 0
        // Column edges; numbers sit against the right one.
        let cols: [(name: String, x: Double, right: Bool)] = [
            ("Tag", margin, false), ("Type", margin + 44, false), ("Opening", margin + 128, false), ("Leaf", margin + 196, false),
            ("Closes ↻", margin + 356, true), ("Closes ↺", margin + 404, true), ("Quantity", priced ? margin + 450 : right, true),
        ] + (priced ? [("Amount", right, true)] : [])

        var number = 0, y = 0.0
        func open() {
            ctx.beginPDFPage(nil)
            number += 1
            ctx.setFillColor(CGColor(gray: 0, alpha: 1)); ctx.fill(CGRect(x: 0, y: page.height - 92, width: page.width, height: 92))
            ctx.setFillColor(CGColor(srgbRed: 1, green: 0.149, blue: 0.149, alpha: 1)); ctx.fill(CGRect(x: 0, y: page.height - 95, width: page.width, height: 3))
            let white = CGColor(gray: 1, alpha: 1), grey = CGColor(gray: 0.72, alpha: 1)
            pen.text("Door order", margin, page.height - 48, 24, font: fonts.display, color: white)
            pen.text(details.project, margin, page.height - 70, 11, color: grey, width: 330)
            pen.text(details.date.formatted(.dateTime.day().month(.wide).year().locale(Locale(identifier: "en_IN"))), right, page.height - 48, 10, color: white, right: true)
            pen.text(details.sheet, right, page.height - 70, 10, color: grey, right: true, width: 170)
            pen.text("Page \(number)", right, 26, 8, color: soft, right: true)
            pen.text("Sizes in millimetres. Read from the drawing by Lintel and to be checked on site before cutting.", margin, 26, 8, color: soft)
            y = page.height - 128
        }
        func heads() {
            for c in cols { pen.text(c.name, c.x, y, 8.5, font: fonts.strong, color: soft, right: c.right) }
            y -= 7
            pen.line(margin, y, right, y, 1, ink)
            y -= 17
        }
        func room(_ h: Double, table: Bool = false) {
            if y - h < 54 { ctx.endPDFPage(); open(); if table { heads() } }
        }

        open()
        // Totals first: the question a workshop asks is "how many, how much?"
        let totals = [("\(order.quantity)", order.quantity == 1 ? "door" : "doors"), (String(format: "%.0f", order.leafArea * 10.7639), "sq ft of leaf"),
                      (String(format: "%.0f", order.frameLength * 3.28084), "ft of frame"), (String(format: "%.1f", order.frameTimber), "cu ft of frame timber"), ("\(order.hinges)", "hinges")]
        let step = (right - margin) / Double(totals.count)
        for (i, t) in totals.enumerated() {
            pen.text(t.0, margin + step * Double(i), y - 14, 22, font: fonts.display)
            pen.text(t.1, margin + step * Double(i), y - 28, 8.5, color: soft)
        }
        y -= 62
        heads()
        for l in order.lines {
            room(20, table: true)
            pen.text(l.tag ?? "no tag", cols[0].x, y, 10, font: fonts.strong, color: l.tag == nil ? soft : ink)
            pen.text(l.kind.title, cols[1].x, y, 9.5, width: 80)
            pen.text("\(Int(l.width.rounded())) x \(Int(l.height.rounded()))" + (l.heightAssumed ? "*" : ""), cols[2].x, y, 9.5)
            pen.text(OrderExport.leafText(l, r), cols[3].x, y, 9.5, width: 118)
            if l.unhanded == 0 {
                pen.text(l.clockwise == 0 ? "–" : "\(l.clockwise)", cols[4].x, y, 9.5, right: true)
                pen.text(l.anticlockwise == 0 ? "–" : "\(l.anticlockwise)", cols[5].x, y, 9.5, right: true)
            } else { pen.text("no hand", cols[5].x, y, 9, color: soft, right: true) }
            pen.text("\(l.quantity)", cols[6].x, y, 10, font: fonts.strong, right: true)
            if priced { pen.text(l.price(r).formatted(.currency(code: "INR").precision(.fractionLength(0)).locale(Locale(identifier: "en_IN"))), cols[7].x, y, 9.5, right: true) }
            y -= 7
            pen.line(margin, y, right, y)
            y -= 14
        }
        if priced {
            room(24)
            pen.text("Total " + order.price.formatted(.currency(code: "INR").precision(.fractionLength(0)).locale(Locale(identifier: "en_IN"))), right, y - 2, 12, font: fonts.display, right: true)
            y -= 24
        }
        if order.lines.contains(where: \.heightAssumed) {
            pen.text("* The drawing gives no height for these. \(Int(r.usualHeight)) mm is assumed.", margin, y - 2, 8.5, color: soft)
            y -= 20
        }

        room(120)
        y -= 14
        pen.text("Which way it hangs", margin, y, 11, font: fonts.display)
        y -= 62
        for (i, c) in [Closing.clockwise, .anticlockwise].enumerated() {
            let x = margin + 22 + Double(i) * 258
            pen.swing(c, x, y, 40)
            pen.text(details.naming == .indian ? details.naming.label(c) : "\(details.naming.label(c)), IS 4043 symbol \(c.symbol)", x + 74, y + 27, 10, font: fonts.strong)
            pen.text("Closes \(c.rawValue), seen from above.", x + 74, y + 13, 8.5, color: soft)
            pen.text(HandNaming.plain(c), x + 74, y + 1, 8.5, color: soft, width: 170)
        }
        y -= 26
        if !details.warnings.isEmpty {
            room(50)
            y -= 12
            pen.text("Settle these before ordering", margin, y, 11, font: fonts.display, color: red)
            y -= 18
            for w in details.warnings {
                room(14)
                pen.text("•", margin, y, 9, color: red)
                pen.text(w, margin + 10, y, 9, width: right - margin - 10)
                y -= 14
            }
        }
        ctx.endPDFPage()
        ctx.closePDF()
        return out as Data
    }
}
