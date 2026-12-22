import CoreGraphics
import Foundation

/// A sticker for every door, so the right leaf reaches the right opening and is hung the right way.
/// Twelve to an A4 page, on standard 99 x 47 mm label sheets.
public enum DoorLabels {
    public static func pdf(_ openings: [Opening], order: Order, details: OrderDetails, fonts: OrderSheet.Fonts = .init()) -> Data {
        let page = CGSize(width: 595, height: 842), mm = 72 / 25.4
        let w = 99.1 * mm, h = 46.6 * mm, columns = 2, rows = 6
        let left = (page.width - w * 2 - 2.5 * mm) / 2, top = (page.height - h * Double(rows)) / 2
        var media = CGRect(origin: .zero, size: page)
        let out = NSMutableData(), live = openings.filter(\.isOrdered)
        guard !live.isEmpty, let consumer = CGDataConsumer(data: out), let ctx = CGContext(consumer: consumer, mediaBox: &media, [kCGPDFContextTitle: "Door labels, \(details.project)"] as CFDictionary) else { return Data() }
        let pen = OrderSheet.Pen(ctx: ctx, fonts: fonts), black = CGColor(gray: 0, alpha: 1), white = CGColor(gray: 1, alpha: 1)

        for (n, o) in live.enumerated() {
            let slot = n % (columns * rows)
            if slot == 0 { if n > 0 { ctx.endPDFPage() }; ctx.beginPDFPage(nil) }
            let x = left + Double(slot % columns) * (w + 2.5 * mm), y = page.height - top - Double(slot / columns + 1) * h
            let line = order.lines.first { $0.openings.contains(o.id) }
            ctx.setStrokeColor(CGColor(gray: 0.85, alpha: 1)); ctx.setLineWidth(0.4)
            ctx.stroke(CGRect(x: x + 2, y: y + 2, width: w - 4, height: h - 4))

            // The tag on black, readable across a workshop.
            ctx.setFillColor(black); ctx.fill(CGRect(x: x + 8, y: y + h - 48, width: 82, height: 38))
            pen.text(o.tag ?? "No tag", x + 49, y + h - 38, o.tag == nil ? 16 : 26, font: fonts.display, color: white, center: true, width: 76)
            pen.text("Door \(o.id)", x + 98, y + h - 22, 9, font: fonts.strong)
            pen.text(details.project, x + 98, y + h - 34, 7.5, color: OrderSheet.soft, width: w - 172)
            if let l = line {
                pen.text("\(Int(l.width.rounded())) x \(Int(l.height.rounded()))", x + 8, y + 54, 17, font: fonts.display)
                pen.text(l.kind == .sliding ? "Sliding, by supplier" : "Leaf " + OrderExport.leafText(l, order.rules), x + 8, y + 41, 8.5, color: OrderSheet.soft, width: w - 84)
            }
            let place = [o.from.map { "From \($0)" }, o.into.map { "opens into \($0)" }].compactMap { $0 }.joined(separator: ", ")
            pen.text(place.isEmpty ? "Room not named on the plan" : place.prefix(1).uppercased() + place.dropFirst(), x + 8, y + 24, 8.5, width: w - 84)
            if let c = o.closing {
                pen.text(HandNaming.plain(c), x + 8, y + 12, 7, color: OrderSheet.soft, width: w - 84)
                pen.swing(c, x + w - 62, y + 38, 38)
                pen.text(details.naming == .indian ? "\(c.symbol)" : details.naming.label(c), x + w - 43, y + 16, details.naming == .indian ? 15 : 9, font: fonts.display, color: OrderSheet.red, center: true)
            } else {
                pen.text(o.door.kind == .sliding ? "Slides" : o.door.kind == .single ? "Swings both ways" : "Pair of leaves", x + w - 43, y + 40, 8.5, font: fonts.strong, center: true)
            }
        }
        ctx.endPDFPage()
        ctx.closePDF()
        return out as Data
    }
}
