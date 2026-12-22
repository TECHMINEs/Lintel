import CoreGraphics
import CoreText
import Foundation
import PDFKit

/// Draws a sheet into any graphics context: the window, an image or a new PDF.
public final class PlanRenderer: @unchecked Sendable {
    private let pdf: CGPDFDocument?
    private let page: Int
    private let drawing: Drawing
    private let lock = NSLock()
    private let picture: CGImage?

    public init(drawing: Drawing, pdfData: Data? = nil, page: Int = 0, picture: CGImage? = nil) {
        self.drawing = drawing
        self.page = page
        self.picture = picture
        pdf = pdfData.flatMap { CGDataProvider(data: $0 as CFData) }.flatMap { CGPDFDocument($0) }
    }

    /// Draws the sheet in drawing units. The caller sets the transform first. `hairline` is one device pixel in drawing units.
    public func draw(in ctx: CGContext, hairline: Double, visible: Box? = nil) {
        if let p = pdf?.page(at: page + 1) {
            // One page can't be drawn on two threads at once.
            lock.withLock {
                ctx.saveGState()
                let t = PDFReader.displayTransform(p)
                ctx.concatenate(CGAffineTransform(a: t.a, b: t.b, c: t.c, d: t.d, tx: t.tx, ty: t.ty))
                ctx.interpolationQuality = .high
                ctx.drawPDFPage(p)
                ctx.restoreGState()
            }
            return
        }
        if let picture {
            ctx.saveGState()
            ctx.interpolationQuality = .high
            ctx.draw(picture, in: CGRect(x: 0, y: 0, width: drawing.bounds.width, height: drawing.bounds.height))
            ctx.restoreGState()
            return
        }
        ctx.saveGState()
        ctx.setStrokeColor(gray: 0, alpha: 1)
        ctx.setLineWidth(hairline * 1.1)
        ctx.setLineCap(.butt)
        var pending = 0
        for s in drawing.strokes {
            if let visible, !s.bounds.intersects(visible) { continue }
            Self.trace(s, in: ctx)
            pending += 1
            if pending == 4000 { ctx.strokePath(); pending = 0 }
        }
        ctx.strokePath()
        for t in drawing.texts {
            if let visible, !t.box.intersects(visible) { continue }
            guard t.height > hairline * 3 else { continue }
            Self.words(t.text, center: t.center, height: t.height, angle: t.angle, font: "Helvetica", color: CGColor(gray: 0, alpha: 1), fit: max(t.box.width, t.box.height), in: ctx)
        }
        ctx.restoreGState()
    }

    static func trace(_ s: Stroke, in ctx: CGContext) {
        switch s.shape {
        case .line(let l):
            ctx.move(to: l.a.cg); ctx.addLine(to: l.b.cg)
        case .arc(let a):
            ctx.move(to: a.startPoint.cg)
            ctx.addArc(center: a.center.cg, radius: a.radius, startAngle: a.start, endAngle: a.end, clockwise: a.sweep < 0)
        case .curve(let p):
            ctx.move(to: p[0].cg)
            for q in p.dropFirst() { ctx.addLine(to: q.cg) }
        }
    }

    /// Draws words centred on a point, with capitals `height` tall.
    public static func words(_ s: String, center: Point, height: Double, angle: Double = 0, font: String, color: CGColor, fit: Double? = nil, in ctx: CGContext) {
        let f = CTFontCreateWithName(font as CFString, 100, nil)
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): f, NSAttributedString.Key(kCTForegroundColorAttributeName as String): color,
        ]))
        let wide = CTLineGetTypographicBounds(line, nil, nil, nil), cap = CTFontGetCapHeight(f)
        var k = height / cap
        if let fit, wide * k > fit * 1.15 { k = fit * 1.15 / wide }
        ctx.saveGState()
        ctx.translateBy(x: center.x, y: center.y)
        ctx.rotate(by: angle)
        ctx.scaleBy(x: k, y: k)
        ctx.textMatrix = .identity
        ctx.textPosition = CGPoint(x: -wide / 2, y: -cap / 2)
        CTLineDraw(line, ctx)
        ctx.restoreGState()
    }

    /// The outline a leaf sweeps, from the hinge.
    public static func wedge(_ l: Leaf) -> CGPath {
        let p = CGMutablePath(), open = (l.tip - l.hinge).angle
        let turn = Angle.wrap((l.latch - l.hinge).angle - open)
        p.move(to: l.hinge.cg)
        p.addArc(center: l.hinge.cg, radius: l.width, startAngle: open, endAngle: open + turn, clockwise: turn < 0)
        p.closeSubpath()
        return p
    }

    /// The sheet with every ordered door marked, as a one-page PDF.
    public func markedPDF(openings: [Opening], naming: HandNaming, title: String) -> Data {
        let b = drawing.bounds
        // Keep PDF sheets at their own size. Scale others to fit an A3 page.
        let k = pdf != nil ? 1 : min(1190 / b.width, 842 / b.height)
        var media = CGRect(x: 0, y: 0, width: b.width * k, height: b.height * k)
        let out = NSMutableData()
        guard let consumer = CGDataConsumer(data: out), let ctx = CGContext(consumer: consumer, mediaBox: &media, [kCGPDFContextTitle: title] as CFDictionary) else { return Data() }
        ctx.beginPDFPage(nil)
        ctx.scaleBy(x: k, y: k)
        ctx.translateBy(x: -b.minX, y: -b.minY)
        draw(in: ctx, hairline: 0.4 / k)
        let red = CGColor(srgbRed: 0.9, green: 0.05, blue: 0.08, alpha: 1), line = 1.2 / k
        for o in openings where o.isOrdered {
            let d = o.door
            ctx.setStrokeColor(red); ctx.setLineWidth(line)
            if d.swings {
                for l in d.leaves {
                    ctx.addPath(Self.wedge(l)); ctx.setFillColor(red.copy(alpha: 0.13)!); ctx.fillPath()
                    ctx.move(to: l.hinge.cg); ctx.addLine(to: l.tip.cg); ctx.strokePath()
                }
            }
            ctx.move(to: d.opening.a.cg); ctx.addLine(to: d.opening.b.cg); ctx.strokePath()
            let label = [o.tag ?? "#\(o.id)", String(Int(o.width.rounded())), o.closing.map { String($0.symbol) }].compactMap { $0 }.joined(separator: " · ")
            let at = d.opening.midpoint + (d.opensToward ?? d.opening.direction.perpendicular) * (-d.width * 0.22)
            let size = min(d.width * 0.13, 9 / k)
            let half = Double(label.count) * size * 0.45
            ctx.setFillColor(red)
            ctx.fill(CGRect(x: at.x - half, y: at.y - size, width: half * 2, height: size * 2))
            Self.words(label, center: at, height: size, font: "Helvetica-Bold", color: CGColor(gray: 1, alpha: 1), fit: half * 1.7, in: ctx)
        }
        ctx.endPDFPage()
        ctx.closePDF()
        return out as Data
    }
}

extension Point {
    public var cg: CGPoint { CGPoint(x: x, y: y) }
    public init(_ p: CGPoint) { self.init(Double(p.x), Double(p.y)) }
}
