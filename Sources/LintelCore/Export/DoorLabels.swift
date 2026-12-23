import CoreGraphics
import Foundation

/// A sticker for every door on every floor, so the right leaf reaches the right opening and is hung the right way.
/// Twelve to an A4 page, on standard 99 x 47 mm label sheets.
public enum DoorLabels {
    public static let perPage = 12

    public static func pdf(_ t: Takeoff, fonts: Fonts = Fonts()) -> Data {
        let page = CGSize(width: 595, height: 842), mm = 72 / 25.4
        let w = 99.1 * mm, h = 46.6 * mm, columns = 2, rows = 6
        let left = (page.width - w * 2 - 2.5 * mm) / 2, top = (page.height - h * Double(rows)) / 2
        var media = CGRect(origin: .zero, size: page)
        let out = NSMutableData(), order = t.order, naming = t.setup.hands, draft = !t.isFinal(.labels)
        // One for each opening on each floor.
        let all = t.openings.filter(\.isOrdered).flatMap { o in (1...o.count).map { (o, $0) } }
        guard !all.isEmpty, let to = CGDataConsumer(data: out), let ctx = CGContext(consumer: to, mediaBox: &media, [kCGPDFContextTitle: "Door labels, \(t.project)", kCGPDFContextCreator: "Lintel"] as CFDictionary) else { return Data() }
        let pen = Pen(ctx: ctx, fonts: fonts)

        for (n, (o, floor)) in all.enumerated() {
            let slot = n % perPage
            if slot == 0 { if n > 0 { ctx.endPDFPage() }; ctx.beginPDFPage(nil) }
            let x = left + Double(slot % columns) * (w + 2.5 * mm), y = page.height - top - Double(slot / columns + 1) * h
            let box = CGRect(x: x + 2, y: y + 2, width: w - 4, height: h - 4)
            ctx.setStrokeColor(CGColor(gray: 0.85, alpha: 1)); ctx.setLineWidth(0.4); ctx.stroke(box)
            // Labels are cut apart, so each one carries the mark.
            if draft { ctx.saveGState(); ctx.clip(to: box); pen.watermark("DRAFT", in: box); ctx.restoreGState() }

            // The tag on black, readable across a workshop.
            pen.box(CGRect(x: x + 8, y: y + h - 48, width: 82, height: 38), CGColor(gray: 0, alpha: 1))
            pen.text(o.tag ?? "No tag", x + 49, y + h - 38, o.tag == nil ? 16 : 26, font: fonts.display, color: Pen.white, center: true, width: 76)
            pen.text("Door \(o.id)" + (o.count > 1 ? ", \(floor) of \(o.count)" : ""), x + 98, y + h - 22, 9, font: fonts.strong, width: w - 172)
            pen.text(t.project, x + 98, y + h - 33, 7.5, color: Pen.soft, width: w - 172)
            if t.sheets.count > 1 || o.copies > 1 { pen.text(t.name(ofSheet: o.sheet), x + 98, y + h - 43, 7.5, color: Pen.soft, width: w - 172) }
            if let l = order.line(for: o.id) {
                pen.text(l.sizeText, x + 8, y + 54, 17, font: fonts.display)
                pen.text(l.isBoughtIn ? "Sliding, bought in" : "Leaf " + OrderExport.leafText(l, order.rules), x + 8, y + 41, 8.5, color: Pen.soft, width: w - 84)
            }
            let place = [o.from.map { "From \($0)" }, o.into.map { "opens into \($0)" }].compactMap { $0 }.joined(separator: ", ")
            pen.text(place.isEmpty ? (o.isListed ? "Room not given" : "Room not named on the plan") : place.prefix(1).uppercased() + place.dropFirst(), x + 8, y + 24, 8.5, width: w - 84)
            if let c = o.hand {
                pen.text(o.door.kind == .unequal ? "Wide leaf. \(HandNaming.plain(c))" : HandNaming.plain(c), x + 8, y + 12, 7, color: Pen.soft, width: w - 84)
                pen.swing(c, x + w - 62, y + 38, 38)
                pen.whole(naming.mark(c), x + w - 43, y + 16, naming.mark(c).count == 1 ? 15 : 10, font: fonts.display, color: Pen.red, center: true, width: 74)
            } else {
                pen.text(o.door.kind == .sliding ? "Slides" : o.door.kind == .double ? "Even pair" : o.door.doubleAction ? "Swings both ways" : o.isHungOnSite ? "Hung on site" : "No hand yet", x + w - 43, y + 40, 8.5, font: fonts.strong, center: true)
            }
        }
        ctx.endPDFPage()
        ctx.closePDF()
        return out as Data
    }
}
