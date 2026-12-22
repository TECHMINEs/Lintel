import CoreGraphics
import CoreText
import Foundation
import ImageIO
import LintelCore
import UniformTypeIdentifiers

/// Draws many small crops on one picture, so results can be checked by eye.
/// Labels are green, what Lintel found is red, everything else is grey.
enum ContactSheet {
    static func draw(_ spots: [(file: URL, at: Point)], to out: URL, columns: Int = 6, tile: Int = 300, span: Double = 26, detector: DoorDetector, showLabels: Bool = true, traced ppm: Double? = nil) throws {
        let rows = (spots.count + columns - 1) / columns
        let ctx = CGContext(data: nil, width: columns * tile, height: rows * tile, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(gray: 1, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: columns * tile, height: rows * tile))
        for (n, spot) in spots.enumerated() {
            let l = try LabelledDrawing(spot.file)
            let doors = detector.doors(in: l.drawing, millimetresPerUnit: l.millimetresPerUnit)
            let col = n % columns, row = rows - 1 - n / columns
            let frame = CGRect(x: col * tile, y: row * tile, width: tile, height: tile)
            var traced: Drawing?
            var tracedDoors: [Door] = []
            if let ppm, let picture = Bench.picture(l, pixelsPerMetre: ppm) {
                traced = try? ImageReaderAccess.read(picture)
                tracedDoors = traced.map { DoorDetector().doors(in: $0, millimetresPerUnit: 10 / ppm * l.millimetresPerUnit) } ?? []
            }
            ctx.saveGState()
            ctx.clip(to: frame.insetBy(dx: 2, dy: 2))
            let k = Double(tile) / span
            func at(_ p: Point) -> CGPoint {
                CGPoint(x: Double(frame.midX) + (p.x - spot.at.x) * k, y: Double(frame.midY) + (p.y - spot.at.y) * k)
            }
            func trace(_ s: Stroke) {
                switch s.shape {
                case .line(let g): ctx.move(to: at(g.a)); ctx.addLine(to: at(g.b))
                case .arc(let a):
                    ctx.move(to: at(a.startPoint))
                    for i in 1...24 { ctx.addLine(to: at(a.point(at: Double(i) / 24))) }
                case .curve(let p):
                    ctx.move(to: at(p[0]))
                    for q in p.dropFirst() { ctx.addLine(to: at(q)) }
                }
                ctx.strokePath()
            }
            let found = Set(doors.flatMap(\.sources))
            for s in l.drawing.strokes {
                let kinds = s.sources.compactMap { l.kindOf[$0] }
                let isDoor = kinds.contains { (3...8).contains($0) }, isWall = kinds.contains(1)
                let mine = s.sources.contains { found.contains($0) }
                if mine { ctx.setStrokeColor(red: 1, green: 0, blue: 0, alpha: 0.45); ctx.setLineWidth(6); trace(s) }
                if showLabels, isDoor { ctx.setStrokeColor(red: 0, green: 0.6, blue: 0, alpha: 1) }
                else if isWall { ctx.setStrokeColor(gray: 0.2, alpha: 1) }
                else { ctx.setStrokeColor(gray: 0.62, alpha: 1) }
                ctx.setLineWidth(isDoor && showLabels ? 2 : 1)
                trace(s)
            }
            if let traced, let ppm {
                // What the tracer rebuilt: arcs in red, lines in blue, doors with a thick edge.
                let u = 10 / ppm, b = l.drawing.bounds
                func shift(_ p: Point) -> Point { Point(p.x * u + b.minX, p.y * u + b.minY) }
                let mine = Set(tracedDoors.flatMap(\.sources))
                for s in traced.strokes {
                    let hit = s.sources.contains { mine.contains($0) }
                    ctx.setLineWidth(hit ? 4 : 1.6)
                    switch s.shape {
                    case .line(let g): ctx.setStrokeColor(red: 0.1, green: 0.2, blue: 1, alpha: hit ? 0.6 : 0.9); trace(Stroke(.line(Segment(shift(g.a), shift(g.b)))))
                    case .arc(let a): ctx.setStrokeColor(red: 1, green: 0, blue: 0, alpha: 0.9); trace(Stroke(.arc(Arc(center: shift(a.center), radius: a.radius * u, start: a.start, sweep: a.sweep))))
                    case .curve: break
                    }
                }
            }
            if !showLabels {
                for d in doors {
                    for leaf in d.leaves {
                        ctx.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
                        let h = at(leaf.hinge)
                        ctx.fillEllipse(in: CGRect(x: h.x - 5, y: h.y - 5, width: 10, height: 10))
                    }
                    if let c = d.closing { label("\(c.symbol)", at(d.opening.midpoint), 20, ctx) }
                }
            }
            label("\(n + 1) \(l.name)", CGPoint(x: frame.minX + 6, y: frame.minY + 6), 13, ctx)
            ctx.restoreGState()
            ctx.setStrokeColor(gray: 0, alpha: 1); ctx.setLineWidth(1); ctx.stroke(frame)
        }
        let image = ctx.makeImage()!
        let dest = CGImageDestinationCreateWithURL(out as CFURL, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, image, nil)
        CGImageDestinationFinalize(dest)
    }

    static func trace(_ d: Drawing, at spot: Point, span: Double, to out: URL) throws {
        let px = 1000, k = Double(px) / span
        let c = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.setFillColor(gray: 1, alpha: 1); c.fill(CGRect(x: 0, y: 0, width: px, height: px))
        func at(_ p: Point) -> CGPoint { CGPoint(x: (p.x - spot.x) * k + Double(px) / 2, y: (p.y - spot.y) * k + Double(px) / 2) }
        for s in d.strokes {
            switch s.shape {
            case .line(let l):
                c.setStrokeColor(red: 0.1, green: 0.2, blue: 1, alpha: 1); c.move(to: at(l.a)); c.addLine(to: at(l.b)); c.strokePath()
                for p in [l.a, l.b] { c.setFillColor(gray: 0, alpha: 1); c.fill(CGRect(x: at(p).x - 2, y: at(p).y - 2, width: 4, height: 4)) }
            case .arc(let a):
                c.setStrokeColor(red: 1, green: 0, blue: 0, alpha: 1); c.setLineWidth(2)
                c.addArc(center: at(a.center), radius: a.radius * k, startAngle: a.start, endAngle: a.end, clockwise: a.sweep < 0); c.strokePath(); c.setLineWidth(1)
            case .curve: break
            }
        }
        let dest = CGImageDestinationCreateWithURL(out as CFURL, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, c.makeImage()!, nil)
        CGImageDestinationFinalize(dest)
    }

    private static func label(_ s: String, _ p: CGPoint, _ size: Double, _ ctx: CGContext) {
        let font = CTFontCreateWithName("Menlo-Bold" as CFString, size, nil)
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(red: 0, green: 0, blue: 0.8, alpha: 1),
        ]))
        ctx.textPosition = p
        CTLineDraw(line, ctx)
    }
}
