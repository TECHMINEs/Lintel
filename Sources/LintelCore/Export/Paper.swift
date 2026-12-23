import CoreGraphics
import CoreText
import Foundation

public struct Fonts: Sendable {
    public var display: String, body: String, strong: String
    public init(display: String = "HelveticaNeue-Bold", body: String = "HelveticaNeue", strong: String = "HelveticaNeue-Bold") {
        self.display = display; self.body = body; self.strong = strong
    }
}

/// Ink on a printed page.
struct Pen {
    static let ink = CGColor(gray: 0.07, alpha: 1), soft = CGColor(gray: 0.42, alpha: 1), rule = CGColor(gray: 0.8, alpha: 1)
    static let red = CGColor(srgbRed: 0.85, green: 0, blue: 0.05, alpha: 1), white = CGColor(gray: 1, alpha: 1)

    let ctx: CGContext
    let fonts: Fonts

    private func line(_ s: String, _ size: Double, _ font: String?, _ color: CGColor) -> NSAttributedString {
        let f = CTFontCreateWithName((font ?? fonts.body) as CFString, size, nil)
        return NSAttributedString(string: s, attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): f, NSAttributedString.Key(kCTForegroundColorAttributeName as String): color,
        ])
    }

    /// One line, cut short with a … when it is wider than `width`.
    @discardableResult
    func text(_ s: String, _ x: Double, _ y: Double, _ size: Double, font: String? = nil, color: CGColor = ink, right: Bool = false, center: Bool = false, width: Double? = nil) -> Double {
        let whole = self.line(s.replacingOccurrences(of: "\n", with: ", "), size, font, color)
        var line = CTLineCreateWithAttributedString(whole)
        if let width, CTLineGetTypographicBounds(line, nil, nil, nil) > width, whole.length > 0 {
            let dots = CTLineCreateWithAttributedString(NSAttributedString(string: "…", attributes: whole.attributes(at: 0, effectiveRange: nil)))
            line = CTLineCreateTruncatedLine(line, width, .end, dots) ?? line
        }
        let w = CTLineGetTypographicBounds(line, nil, nil, nil)
        ctx.textPosition = CGPoint(x: right ? x - w : center ? x - w / 2 : x, y: y)
        CTLineDraw(line, ctx)
        return w
    }

    /// Words that must be read whole, such as a supplier's name for a hand. They are made smaller to fit, and never cut short.
    @discardableResult
    func whole(_ s: String, _ x: Double, _ y: Double, _ size: Double, font: String? = nil, color: CGColor = ink, right: Bool = false, center: Bool = false, width: Double) -> Double {
        let natural = CTLineGetTypographicBounds(CTLineCreateWithAttributedString(line(s, size, font, color)), nil, nil, nil)
        return text(s, x, y, natural > width ? size * width / natural : size, font: font, color: color, right: right, center: center)
    }

    /// The lines a passage breaks into at this width. Line breaks in it are kept.
    func wrap(_ s: String, _ size: Double, font: String? = nil, width: Double) -> [String] {
        s.components(separatedBy: .newlines).flatMap { part -> [String] in
            let text = line(part, size, font, Pen.ink), setter = CTTypesetterCreateWithAttributedString(text)
            var out: [String] = [], at = 0
            while at < text.length {
                let n = max(1, CTTypesetterSuggestLineBreak(setter, at, width))
                out.append(text.attributedSubstring(from: NSRange(location: at, length: n)).string.trimmingCharacters(in: .whitespaces))
                at += n
            }
            return out.isEmpty ? [""] : out
        }
    }

    func line(_ x0: Double, _ y0: Double, _ x1: Double, _ y1: Double, _ w: Double = 0.5, _ c: CGColor = rule) {
        ctx.setStrokeColor(c); ctx.setLineWidth(w)
        ctx.move(to: CGPoint(x: x0, y: y0)); ctx.addLine(to: CGPoint(x: x1, y: y1)); ctx.strokePath()
    }

    func box(_ r: CGRect, _ c: CGColor) { ctx.setFillColor(c); ctx.fill(r) }

    /// A small plan of a door, so the hand can be checked by eye whatever it is called.
    func swing(_ c: Closing, _ x: Double, _ y: Double, _ r: Double) {
        // Clockwise closing: hinge on the left, opening away.
        let left = c == .clockwise
        let hinge = Point(left ? x : x + r, y), latch = Point(left ? x + r : x, y), tip = Point(left ? x : x + r, y + r)
        ctx.setFillColor(Pen.red.copy(alpha: 0.12)!); ctx.addPath(PlanRenderer.wedge(Leaf(hinge: hinge, latch: latch, tip: tip))); ctx.fillPath()
        ctx.setStrokeColor(Pen.red); ctx.setLineWidth(0.6)
        ctx.addArc(center: hinge.cg, radius: r, startAngle: left ? 0 : .pi, endAngle: .pi / 2, clockwise: !left); ctx.strokePath()
        line(hinge.x, hinge.y, tip.x, tip.y, 1.6, Pen.red)
        line(x - r * 0.45, y, x, y, 2.4, Pen.ink); line(x + r, y, x + r * 1.45, y, 2.4, Pen.ink)
    }

    /// Large and pale across the page: impossible to miss, and everything under it can still be read.
    func watermark(_ word: String, in r: CGRect) {
        ctx.saveGState()
        ctx.translateBy(x: r.midX, y: r.midY); ctx.rotate(by: atan2(r.height, r.width))
        text(word, 0, -r.width * 0.09, r.width * 0.26, font: fonts.display, color: Pen.red.copy(alpha: 0.1)!, center: true)
        ctx.restoreGState()
    }
}

/// An A4 document that starts new pages as it fills. It is laid out twice, since the first page has to know how many there are.
final class Paper {
    let pen: Pen
    let page = CGSize(width: 595, height: 842)
    let margin: Double
    var right: Double { page.width - margin }
    var y = 0.0
    private(set) var number = 0
    private let total: Int
    private let draft: String?
    private let head: (Paper) -> Void

    private init(_ ctx: CGContext, _ fonts: Fonts, margin: Double, total: Int, draft: String?, head: @escaping (Paper) -> Void) {
        pen = Pen(ctx: ctx, fonts: fonts); self.margin = margin; self.total = total; self.draft = draft; self.head = head
    }

    /// `head` draws the top of every page and leaves `y` where the contents begin. `draft` says why it isn't final.
    static func make(title: String, fonts: Fonts, margin: Double, draft: String?, foot: String, head: @escaping (Paper) -> Void, body: (Paper) -> Void) -> Data {
        var pages = 0, out = Data()
        for _ in 0..<2 {
            let data = NSMutableData()
            var media = CGRect(x: 0, y: 0, width: 595, height: 842)
            guard let to = CGDataConsumer(data: data), let ctx = CGContext(consumer: to, mediaBox: &media, [kCGPDFContextTitle: title, kCGPDFContextCreator: "Lintel"] as CFDictionary) else { return Data() }
            let p = Paper(ctx, fonts, margin: margin, total: pages, draft: draft, head: { p in
                head(p)
                p.pen.text(foot, margin, 26, 8, color: Pen.soft, width: p.right - margin - 90)
                p.pen.text("Page \(p.number) of \(p.total)", p.right, 26, 8, color: Pen.soft, right: true)
            })
            p.open()
            body(p)
            p.close()
            ctx.closePDF()
            pages = p.number; out = data as Data
        }
        return out
    }

    private func open() {
        pen.ctx.beginPDFPage(nil)
        number += 1
        head(self)
        if let draft {
            pen.watermark("DRAFT", in: CGRect(x: 0, y: 60, width: page.width, height: page.height - 160))
            let h = 19.0
            pen.box(CGRect(x: margin, y: y - h + 12, width: right - margin, height: h), Pen.red)
            pen.text("DRAFT", margin + 8, y - 2, 9.5, font: pen.fonts.display, color: Pen.white)
            pen.text(draft, margin + 52, y - 2, 9, color: Pen.white, width: right - margin - 60)
            y -= h + 14
        }
    }

    private func close() { pen.ctx.endPDFPage() }

    /// Starts a new page unless this much room is left. `again` repeats the column names there.
    func need(_ h: Double, again: (() -> Void)? = nil) {
        if y - h < 50 { close(); open(); again?() }
    }

    func passage(_ s: String, _ x: Double, _ size: Double, font: String? = nil, color: CGColor = Pen.ink, width: Double) {
        for l in pen.wrap(s, size, font: font, width: width) { need(size * 1.5); pen.text(l, x, y, size, font: font, color: color); y -= size * 1.42 }
    }
}

extension Takeoff {
    /// The words of a draft mark. Nil for a document that may leave as final.
    func draftReason(_ o: Output) -> String? {
        let all = blocking(o)
        guard let first = all.first else { return nil }
        return all.count == 1 ? "Not to be used yet. \(first.title)." : "Not to be used yet: \(all.count) things to settle. First, \(first.title.prefix(1).lowercased() + first.title.dropFirst())."
    }
    var dateText: String { date.formatted(.dateTime.day().month(.wide).year().locale(Locale(identifier: "en_IN"))) }
}
