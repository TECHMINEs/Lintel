import AppKit
import LintelCore
import SwiftUI

/// Commands the toolbar sends to the canvas.
@MainActor @Observable
final class CanvasControl {
    enum Command: Equatable { case fit, zoom(Double), show(Int), look(Point) }
    private(set) var command: Command?
    private(set) var serial = 0
    var zoomPercent = 100

    func send(_ c: Command) { command = c; serial += 1 }
}

struct PlanCanvas: NSViewRepresentable {
    var project: ProjectModel
    var sheet: SheetModel
    var control: CanvasControl
    var onMeasure: (Point, Point) -> Void

    func makeNSView(context: Context) -> CanvasView {
        let v = CanvasView()
        v.control = control
        return v
    }

    func updateNSView(_ v: CanvasView, context: Context) {
        // Touch everything the drawing depends on, so SwiftUI calls back when any of it changes.
        v.project = project
        v.onMeasure = onMeasure
        v.changes = project.mode == .compare ? project.comparison?.changes : nil
        v.flagged = Set(project.local.issues.filter { $0.need != nil && $0.finding != nil }.flatMap(\.openings))
        v.pointed = sheet.pointed
        v.openings = sheet.openings
        v.orphans = sheet.plan?.orphanTags ?? []
        v.paper = project.paper
        v.tool = project.tool
        v.show(sheet)
        v.selection = sheet.selection
        if v.lastSerial != control.serial, let c = control.command { v.lastSerial = control.serial; v.run(c) }
        v.refresh()
    }
}

/// Draws the sheet, then the doors over it.
///
/// The sheet is rendered to a picture on a background queue and only moved while panning or zooming, so a drawing
/// with 100,000 lines scrolls as smoothly as a small one. The doors are few, so they are drawn fresh every time.
final class CanvasView: NSView {
    weak var control: CanvasControl?
    weak var project: ProjectModel?
    var onMeasure: (Point, Point) -> Void = { _, _ in }
    var lastSerial = 0
    var openings: [Opening] = []
    var orphans: [DoorTag] = []
    var flagged: Set<Int> = []
    var pointed: Set<Int> = []
    var changes: [Change]?
    var tool: ProjectModel.Tool = .select { didSet { if tool != oldValue { clicks = []; window?.invalidateCursorRects(for: self) } } }
    var paper = false { didSet { if paper != oldValue { picture = nil; render() } } }
    var selection: Int? {
        didSet {
            guard selection != oldValue else { return }
            chosenAt = CACurrentMediaTime()
            if let s = selection, let o = openings.first(where: { $0.id == s }) { bringIntoView(o) }
            animate()
        }
    }

    private weak var sheet: SheetModel?
    private var readCount = -1
    private var renderer: PlanRenderer?
    private var bounds2D = Box(minX: 0, minY: 0, maxX: 1, maxY: 1)
    private var unitsPerMM = 1.0
    private var snaps: [Point] = []
    private var snapIndex: SpatialIndex?

    // Viewport: screen points per drawing unit, and the drawing point at the view's centre.
    private var zoom = 1.0
    private var center = Point.zero
    private var fitted = true

    private struct Picture { var image: CGImage; var area: Box }
    private var picture: Picture?
    private var renderToken = 0
    private let queue = DispatchQueue(label: "lintel.sheet", qos: .userInteractive)

    private var hover: Int?
    private var clicks: [Point] = []
    private var pointer: Point?
    private var chosenAt = -10.0
    private var revealAt: Double?
    private var link: CADisplayLink?
    /// Skips movement when nobody is watching, as when making pictures.
    static var still = false
    private var calm: Bool { Self.still || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    override var isFlipped: Bool { false }
    override var acceptsFirstResponder: Bool { true }
    override var isOpaque: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        clipsToBounds = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityLabel("Floor plan")
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func refresh() {
        setAccessibilityValue("\(openings.filter { $0.review != .rejected }.count) doors marked")
        needsDisplay = true
    }

    func show(_ s: SheetModel) {
        guard s.state == .ready, sheet !== s || readCount != s.readCount, let d = s.drawing else {
            if sheet !== s { sheet = s; renderer = nil; picture = nil }
            return
        }
        sheet = s
        readCount = s.readCount
        renderer = s.renderer
        picture = nil
        bounds2D = d.bounds
        // CAD files often hold stray marks far away. Frame the doors' surroundings if the sheet is mostly empty.
        unitsPerMM = 1 / (s.plan?.scale.millimetresPerUnit ?? 1)
        snaps = d.strokes.flatMap { st -> [Point] in if case .line(let l) = st.shape { [l.a, l.b] } else { [] } }
        snapIndex = snaps.count < 400_000 ? SpatialIndex(boxes: snaps.map { Box([$0]) }) : nil
        fit()
        if !calm, !openings.isEmpty { revealAt = CACurrentMediaTime() + 0.15; animate() } else { revealAt = nil }
    }

    func run(_ c: CanvasControl.Command) {
        switch c {
        case .fit: fit()
        case .zoom(let k): scale(by: k, around: CGPoint(x: bounds.midX, y: bounds.midY))
        case .show(let id):
            guard let o = openings.first(where: { $0.id == id }) else { return }
            let b = o.door.bounds
            go(to: b.center, zoom: min(bounds.width, bounds.height) / max(b.width, b.height, 1e-9) * 0.3)
        case .look(let p): go(to: p, zoom: max(zoom, min(bounds.width, bounds.height) / (6000 * unitsPerMM)))
        }
    }

    // MARK: - Viewport

    func toView(_ p: Point) -> CGPoint { CGPoint(x: bounds.midX + (p.x - center.x) * zoom, y: bounds.midY + (p.y - center.y) * zoom) }
    private func toPlan(_ p: CGPoint) -> Point { Point(center.x + (p.x - bounds.midX) / zoom, center.y + (p.y - bounds.midY) / zoom) }
    private var visible: Box { Box([toPlan(.zero), toPlan(CGPoint(x: bounds.width, y: bounds.height))]) }

    private var fitZoom: Double {
        guard bounds.width > 60, bounds.height > 60 else { return zoom }
        return min((bounds.width - 48) / max(bounds2D.width, 1e-9), (bounds.height - 48) / max(bounds2D.height, 1e-9))
    }

    private func fit() {
        zoom = fitZoom
        center = bounds2D.center
        fitted = true
        moved()
    }

    func scale(by k: Double, around p: CGPoint) {
        let still = toPlan(p), floor = fitZoom
        zoom = max(floor * 0.4, min(floor * 160, zoom * k))
        center = Point(still.x - (p.x - bounds.midX) / zoom, still.y - (p.y - bounds.midY) / zoom)
        fitted = false
        moved()
    }

    private var flight: (from: (Point, Double), to: (Point, Double), at: Double)?

    private func go(to p: Point, zoom z: Double) {
        fitted = false
        let z = max(fitZoom * 0.4, min(fitZoom * 160, z))
        if calm { center = p; zoom = z; moved(); return }
        flight = ((center, zoom), (p, z), CACurrentMediaTime())
        animate()
    }

    private func bringIntoView(_ o: Opening) {
        let at = toView(o.door.opening.midpoint), safe = bounds.insetBy(dx: 60, dy: 60)
        if !safe.contains(at) { go(to: o.door.opening.midpoint, zoom: zoom) }
    }

    private func moved() {
        control?.zoomPercent = Int((zoom / max(fitZoom, 1e-12) * 100).rounded())
        needsDisplay = true
        render()
    }

    override func setFrameSize(_ s: NSSize) {
        super.setFrameSize(s)
        if fitted { fit() } else { moved() }
    }

    // MARK: - The sheet picture

    private func render() {
        guard let renderer, bounds.width > 10, bounds.height > 10 else { return }
        renderToken += 1
        let token = renderToken, k = window?.backingScaleFactor ?? 2, z = zoom, dark = !paper
        // A margin around the view, so short pans have something to show at once.
        let pad = 0.2
        let seen = visible
        let area = Box(minX: seen.minX - seen.width * pad, minY: seen.minY - seen.height * pad, maxX: seen.maxX + seen.width * pad, maxY: seen.maxY + seen.height * pad)
        let w = Int(area.width * z * k), h = Int(area.height * z * k)
        guard w > 0, h > 0, w < 16_000, h < 16_000 else { return }
        queue.async { [weak self] in
            // Skip work that a newer request has already replaced.
            var stale = false
            DispatchQueue.main.sync { stale = self?.renderToken != token }
            guard !stale, let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return }
            ctx.setFillColor(gray: 1, alpha: 1)
            ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
            ctx.saveGState()
            ctx.scaleBy(x: z * k, y: z * k)
            ctx.translateBy(x: -area.minX, y: -area.minY)
            renderer.draw(in: ctx, hairline: 1 / (z * k), visible: area)
            ctx.restoreGState()
            if dark {
                // White paper with black lines becomes black paper with soft grey lines.
                ctx.setBlendMode(.difference); ctx.setFillColor(gray: 1, alpha: 1); ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
                ctx.setBlendMode(.multiply); ctx.setFillColor(gray: 0.72, alpha: 1); ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
            }
            guard let image = ctx.makeImage() else { return }
            DispatchQueue.main.async {
                guard let self, self.renderToken == token else { return }
                self.picture = Picture(image: image, area: area)
                self.needsDisplay = true
            }
        }
    }

    // MARK: - Drawing

    private func ease(_ t: Double) -> Double { let u = max(0, min(1, t)); return 1 - pow(1 - u, 3) }

    override func draw(_ dirty: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let now = CACurrentMediaTime()
        ctx.setFillColor(paper ? CGColor(gray: 1, alpha: 1) : CGColor(gray: 0, alpha: 1))
        ctx.fill(bounds)
        if let p = picture {
            let a = toView(Point(p.area.minX, p.area.minY)), b = toView(Point(p.area.maxX, p.area.maxY))
            ctx.interpolationQuality = .medium
            ctx.draw(p.image, in: CGRect(x: a.x, y: a.y, width: b.x - a.x, height: b.y - a.y))
        }
        if !paper { edgeGlow(ctx) }

        // The reveal: a red line crosses the sheet, and each door swings open as it passes.
        var front = Double.infinity
        let sweepTime = 1.5
        if let r = revealAt {
            let t = (now - r) / sweepTime
            front = bounds2D.minX + bounds2D.width * max(0, min(1, t)) * 1.02
            if t < 0 { front = -.infinity }
        }
        if let changes { drawChanges(changes, ctx) } else {
            for t in orphans where t.at.x < front { drawOrphan(t, ctx) }
            for o in openings where o.door.opening.midpoint.x < front {
                var open = 1.0
                if let r = revealAt {
                    let passed = r + (o.door.opening.midpoint.x - bounds2D.minX) / max(bounds2D.width, 1e-9) * sweepTime
                    open = ease((now - passed) / 0.7)
                }
                if o.id == selection, !calm {
                    // Picking a door shuts it and opens it again, which shows the hand better than any label.
                    let t = (now - chosenAt) / 1.1
                    if t < 1 { open = min(open, abs(cos(.pi * ease(t)))) }
                }
                draw(o, open: open, ctx)
            }
        }
        if let r = revealAt, front.isFinite, now - r < sweepTime {
            let x = toView(Point(front, 0)).x
            let colors = [CGColor(srgbRed: 1, green: 0.149, blue: 0.149, alpha: 0), CGColor(srgbRed: 1, green: 0.149, blue: 0.149, alpha: paper ? 0.16 : 0.34)] as CFArray
            if let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors, locations: [0, 1]) {
                ctx.saveGState(); ctx.clip(to: CGRect(x: x - 130, y: 0, width: 130, height: bounds.height))
                ctx.drawLinearGradient(g, start: CGPoint(x: x - 130, y: 0), end: CGPoint(x: x, y: 0), options: []); ctx.restoreGState()
            }
            ctx.setFillColor(Ink.cgRed); ctx.fill(CGRect(x: x - 1, y: 0, width: 2, height: bounds.height))
        }
        if changes == nil, let s = selection, let o = openings.first(where: { $0.id == s }) { brackets(o, now, ctx) }
        drawTool(ctx)
    }

    private func edgeGlow(_ ctx: CGContext) {
        let c = [CGColor(srgbRed: 1, green: 0.149, blue: 0.149, alpha: 0.10), CGColor(srgbRed: 1, green: 0.149, blue: 0.149, alpha: 0)] as CFArray
        guard let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: c, locations: [0, 1]) else { return }
        let r = max(bounds.width, bounds.height) * 0.55
        ctx.drawRadialGradient(g, startCenter: CGPoint(x: bounds.maxX, y: 0), startRadius: 0, endCenter: CGPoint(x: bounds.maxX, y: 0), endRadius: r, options: [])
    }

    private func draw(_ o: Opening, open: Double, _ ctx: CGContext, tint: CGColor? = nil, label: Bool = true) {
        let d = o.door, chosen = o.id == selection && changes == nil, over = o.id == hover || (changes == nil && pointed.contains(o.id))
        let muted = o.review == .rejected || d.kind == .lift
        let color = tint ?? (muted ? CGColor(gray: paper ? 0.55 : 0.5, alpha: 1) : Ink.cgRed)
        let unsure = o.isUnsure
        let k = max(1, min(2.2, zoom / max(fitZoom, 1e-12) * 0.5))
        ctx.saveGState()
        ctx.setLineCap(.butt)
        let fill = muted ? 0 : chosen ? 0.38 : over ? 0.3 : o.isAccepted ? 0.24 : 0.14

        if d.swings {
            for l in d.leaves {
                let hinge = toView(l.hinge), r = l.width * zoom
                let shut = (l.latch - l.hinge).angle, turn = Angle.wrap((l.tip - l.hinge).angle - shut) * open
                let tip = CGPoint(x: hinge.x + r * cos(shut + turn), y: hinge.y + r * sin(shut + turn))
                let wedge = CGMutablePath()
                wedge.move(to: hinge)
                wedge.addArc(center: hinge, radius: r, startAngle: shut, endAngle: shut + turn, clockwise: turn < 0)
                wedge.closeSubpath()
                ctx.addPath(wedge); ctx.setFillColor(color.copy(alpha: fill)!); ctx.fillPath()
                ctx.setStrokeColor(color.copy(alpha: 0.8)!); ctx.setLineWidth(1 * k)
                if unsure || muted { ctx.setLineDash(phase: 0, lengths: [4, 3]) }
                ctx.addArc(center: hinge, radius: r, startAngle: shut, endAngle: shut + turn, clockwise: turn < 0); ctx.strokePath()
                if !paper, !muted { ctx.setShadow(offset: .zero, blur: chosen ? 14 : 7, color: color.copy(alpha: chosen ? 0.95 : 0.6)) }
                ctx.setStrokeColor(color); ctx.setLineWidth((chosen ? 3.6 : 2.4) * k)
                ctx.move(to: hinge); ctx.addLine(to: tip); ctx.strokePath()
                ctx.setLineDash(phase: 0, lengths: [])
                ctx.setShadow(offset: .zero, blur: 0, color: nil)
                let dot = 2.4 * k
                ctx.setFillColor(paper ? CGColor(gray: 0, alpha: 1) : CGColor(gray: 1, alpha: muted ? 0.5 : 1))
                ctx.fill(CGRect(x: hinge.x - dot, y: hinge.y - dot, width: dot * 2, height: dot * 2))
            }
        } else {
            let a = toView(d.opening.a), b = toView(d.opening.b)
            if !paper, !muted { ctx.setShadow(offset: .zero, blur: 8, color: color.copy(alpha: 0.7)) }
            ctx.setStrokeColor(color); ctx.setLineWidth((chosen ? 6 : 4) * k)
            if muted { ctx.setLineDash(phase: 0, lengths: [5, 4]) }
            let u = Point(b.x - a.x, b.y - a.y), half = 0.5 + 0.03 * open, n = u.unit.perpendicular * (2.2 * k)
            ctx.move(to: CGPoint(x: a.x + n.x, y: a.y + n.y)); ctx.addLine(to: CGPoint(x: a.x + u.x * half + n.x, y: a.y + u.y * half + n.y))
            ctx.move(to: CGPoint(x: b.x - n.x, y: b.y - n.y)); ctx.addLine(to: CGPoint(x: b.x - u.x * half - n.x, y: b.y - u.y * half - n.y))
            ctx.strokePath()
        }
        ctx.restoreGState()
        if label, open > 0.6 { chip(o, color, muted, chosen, ctx) }
    }

    /// The tag written on the plan turns red where it stands, which shows what Lintel paired it with.
    /// Doors without one get a number behind the wall, on the side the leaf doesn't use.
    private func chip(_ o: Opening, _ color: CGColor, _ muted: Bool, _ chosen: Bool, _ ctx: CGContext) {
        let width = o.door.width * zoom, roomy = width > 70
        var away = (o.door.opensToward ?? o.door.opening.direction.perpendicular) * -1
        let mid = toView(o.door.opening.midpoint)
        // Sliders use neither side, so keep clear of their tag instead.
        if !o.door.swings, let spot = o.tagSpot, away.dot(spot - o.door.opening.midpoint) > 0 { away = away * -1 }
        func behind(_ words: String, _ size: Double) -> CGPoint {
            let reach = 9.0 + size
            return CGPoint(x: mid.x + away.x * (reach + abs(away.x) * Double(words.count) * size * 0.3), y: mid.y + away.y * reach)
        }
        if let spot = o.tagSpot, let tag = o.tag, !muted {
            let at = toView(spot), size = max(8.5, min(26, o.tagHeight * zoom * 1.25))
            if chosen {
                ctx.setStrokeColor(color); ctx.setLineWidth(1)
                ctx.move(to: mid); ctx.addLine(to: at); ctx.strokePath()
            }
            let letters = o.tagHeight * zoom
            if letters < 13 { plate(tag, at, size, color, flagged.contains(o.id), ctx) }
            else {
                // Big enough to read as drawn, so frame it and leave the lettering alone.
                let w = letters * (0.9 * Double(tag.count) + 1.5), h = letters * 2.1
                ctx.addPath(cutBox(CGRect(x: at.x - w / 2, y: at.y - h / 2, width: w, height: h), letters * 0.5))
                ctx.setFillColor(color.copy(alpha: 0.22)!); ctx.setStrokeColor(color); ctx.setLineWidth(2); ctx.drawPath(using: .fillStroke)
            }
        } else if width > 13 || chosen {
            let words = o.tag ?? (o.isUnsure ? "?" : "#\(o.id)"), size = roomy ? 11.0 : 9.5
            // Leave room for the size label below.
            let at = behind(words, size)
            plate(words, roomy && !muted ? CGPoint(x: at.x + away.x * 22, y: at.y + away.y * 18) : at, size, muted ? CGColor(gray: 0.3, alpha: 1) : color, flagged.contains(o.id), ctx, light: muted)
        }
        if roomy, !muted {
            let words = "\(Int(o.width.rounded()))" + (o.hand.map { $0 == .clockwise ? " ↻" : " ↺" } ?? ""), at = behind(words, 11)
            let text = NSAttributedString(string: words, attributes: [.font: mono(11.5), .foregroundColor: paper ? NSColor.black : NSColor.white]), s = text.size()
            let box = CGRect(x: at.x - s.width / 2 - 3, y: at.y - s.height / 2, width: s.width + 6, height: s.height)
            ctx.setFillColor(CGColor(gray: paper ? 1 : 0, alpha: 0.85)); ctx.fill(box)
            text.draw(at: CGPoint(x: box.minX + 3, y: box.minY))
        }
    }

    private func cutBox(_ r: CGRect, _ c: Double) -> CGPath {
        let p = CGMutablePath()
        p.addLines(between: [CGPoint(x: r.minX + c, y: r.maxY), CGPoint(x: r.maxX, y: r.maxY), CGPoint(x: r.maxX, y: r.minY + c), CGPoint(x: r.maxX - c, y: r.minY), CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.minX, y: r.maxY - c)])
        p.closeSubpath()
        return p
    }

    private func mono(_ size: Double) -> NSFont { NSFont(name: "JetBrainsMono-Bold", size: size) ?? .monospacedSystemFont(ofSize: size, weight: .bold) }

    /// A small filled label with two cut corners. Flagged doors get a white one with a red edge.
    private func plate(_ words: String, _ at: CGPoint, _ size: Double, _ color: CGColor, _ warn: Bool, _ ctx: CGContext, light: Bool = false) {
        let text = NSAttributedString(string: words, attributes: [.font: mono(size), .foregroundColor: light ? NSColor.white : NSColor.black]), s = text.size()
        let pad = size * 0.55, box = CGRect(x: at.x - s.width / 2 - pad, y: at.y - s.height / 2 - 1, width: s.width + pad * 2, height: s.height + 2), shape = cutBox(box, size * 0.4)
        ctx.addPath(shape); ctx.setFillColor(warn ? CGColor(gray: 1, alpha: 1) : color); ctx.fillPath()
        if warn { ctx.addPath(shape); ctx.setStrokeColor(Ink.cgRed); ctx.setLineWidth(2); ctx.strokePath() }
        text.draw(at: CGPoint(x: box.minX + pad, y: box.minY + 1))
    }

    /// A tag with no door: a white square around it, asking to be looked at.
    private func drawOrphan(_ t: DoorTag, _ ctx: CGContext) {
        let p = toView(t.at), r = max(11, t.height * zoom * 2)
        ctx.setStrokeColor(paper ? CGColor(gray: 0, alpha: 1) : CGColor(gray: 1, alpha: 1)); ctx.setLineWidth(1.5); ctx.setLineDash(phase: 0, lengths: [4, 3])
        ctx.stroke(CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2))
        ctx.setLineDash(phase: 0, lengths: [])
    }

    /// Four brackets with 45° corners that close in on the chosen door.
    private func brackets(_ o: Opening, _ now: Double, _ ctx: CGContext) {
        let b = o.door.bounds, a = toView(Point(b.minX, b.minY)), z = toView(Point(b.maxX, b.maxY))
        let t = calm ? 1 : ease((now - chosenAt) / 0.35), pad = 13 + 26 * (1 - t)
        let r = CGRect(x: a.x, y: a.y, width: z.x - a.x, height: z.y - a.y).insetBy(dx: -pad, dy: -pad)
        let arm = max(9, min(r.width, r.height) * 0.2), cut = 6.0
        ctx.setStrokeColor(paper ? CGColor(gray: 0, alpha: t) : CGColor(gray: 1, alpha: t)); ctx.setLineWidth(2); ctx.setLineJoin(.miter)
        for (x, y, sx, sy) in [(r.minX, r.minY, 1.0, 1.0), (r.maxX, r.minY, -1.0, 1.0), (r.minX, r.maxY, 1.0, -1.0), (r.maxX, r.maxY, -1.0, -1.0)] {
            ctx.move(to: CGPoint(x: x, y: y + sy * arm)); ctx.addLine(to: CGPoint(x: x, y: y + sy * cut))
            ctx.addLine(to: CGPoint(x: x + sx * cut, y: y)); ctx.addLine(to: CGPoint(x: x + sx * arm, y: y))
        }
        ctx.strokePath()
    }

    private func drawChanges(_ list: [Change], _ ctx: CGContext) {
        let old = project?.other?.openings ?? [], shift = project?.comparison?.shift ?? .zero
        let ratio = (project?.other?.plan?.scale.millimetresPerUnit ?? 1) * unitsPerMM
        let touched = Set(list.compactMap(\.after))
        for o in openings where o.isOrdered { draw(o, open: 1, ctx, tint: touched.contains(o.id) ? nil : CGColor(gray: paper ? 0.6 : 0.42, alpha: 1), label: touched.contains(o.id)) }
        for c in list {
            guard c.kind == .removed || c.kind == .rehung || c.kind == .moved || c.kind == .resized, let b = c.before, let was = old.first(where: { $0.id == b }) else { continue }
            // Where the door used to be, in white dashes.
            ctx.setStrokeColor(paper ? CGColor(gray: 0, alpha: 1) : CGColor(gray: 1, alpha: 1)); ctx.setLineWidth(1.6); ctx.setLineDash(phase: 0, lengths: [5, 4])
            for l in was.door.leaves where was.door.swings {
                let moved = Leaf(hinge: l.hinge * ratio + shift, latch: l.latch * ratio + shift, tip: l.tip * ratio + shift)
                let h = toView(moved.hinge), a0 = (moved.latch - moved.hinge).angle, turn = Angle.wrap((moved.tip - moved.hinge).angle - a0)
                ctx.addArc(center: h, radius: moved.width * zoom, startAngle: a0, endAngle: a0 + turn, clockwise: turn < 0)
                ctx.addLine(to: h); ctx.strokePath()
            }
            ctx.setLineDash(phase: 0, lengths: [])
        }
    }

    private func drawTool(_ ctx: CGContext) {
        guard tool != .select, let p = pointer else { return }
        let ink = paper ? CGColor(gray: 0, alpha: 1) : CGColor(gray: 1, alpha: 1), at = toView(p)
        ctx.setStrokeColor(ink); ctx.setLineWidth(1)
        ctx.move(to: CGPoint(x: at.x - 12, y: at.y)); ctx.addLine(to: CGPoint(x: at.x + 12, y: at.y))
        ctx.move(to: CGPoint(x: at.x, y: at.y - 12)); ctx.addLine(to: CGPoint(x: at.x, y: at.y + 12)); ctx.strokePath()
        for c in clicks { let v = toView(c); ctx.setFillColor(Ink.cgRed); ctx.fill(CGRect(x: v.x - 4, y: v.y - 4, width: 8, height: 8)) }
        guard let first = clicks.first else { return }
        ctx.setStrokeColor(Ink.cgRed); ctx.setLineWidth(2)
        if tool == .measure || clicks.count == 1 {
            ctx.move(to: toView(first)); ctx.addLine(to: at); ctx.strokePath()
        } else if clicks.count == 2 {
            let across = (clicks[1] - first).unit.perpendicular, s = across.dot(p - first) >= 0 ? 1.0 : -1.0
            let leaf = Leaf(hinge: first, latch: clicks[1], tip: first + across * (s * first.distance(to: clicks[1])))
            let h = toView(first), a0 = (leaf.latch - leaf.hinge).angle, turn = Angle.wrap((leaf.tip - leaf.hinge).angle - a0)
            ctx.addArc(center: h, radius: leaf.width * zoom, startAngle: a0, endAngle: a0 + turn, clockwise: turn < 0)
            ctx.addLine(to: h); ctx.strokePath()
        }
    }

    // MARK: - Animation

    private func animate() {
        guard link == nil else { return }
        let l = displayLink(target: self, selector: #selector(tick))
        l.add(to: .main, forMode: .common)
        link = l
    }

    @objc private func tick() {
        let now = CACurrentMediaTime()
        if let f = flight {
            let t = ease((now - f.at) / 0.45)
            center = f.from.0 + (f.to.0 - f.from.0) * t
            zoom = exp(log(f.from.1) + (log(f.to.1) - log(f.from.1)) * t)
            if now - f.at >= 0.45 { flight = nil }
            moved()
        }
        if let r = revealAt, now - r > 2.4 { revealAt = nil }
        needsDisplay = true
        if flight == nil, revealAt == nil, now - chosenAt > 1.2 { link?.invalidate(); link = nil }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { link?.invalidate(); link = nil } else { window?.makeFirstResponder(self); render() }
    }

    // MARK: - Mouse and keys

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow], owner: self))
    }

    override func resetCursorRects() { addCursorRect(bounds, cursor: tool == .select ? .arrow : .crosshair) }

    private func door(at p: CGPoint) -> Int? {
        let q = toPlan(p), slack = 7 / zoom
        return openings.filter { $0.door.bounds.insetBy(-slack).contains(q) }.min {
            $0.door.bounds.center.distance(to: q) / $0.door.width < $1.door.bounds.center.distance(to: q) / $1.door.width
        }?.id
    }

    /// The nearest line end within reach, so hand-placed doors land exactly on the jambs.
    private func snap(_ p: CGPoint) -> Point {
        let q = toPlan(p), reach = 10 / zoom
        guard let index = snapIndex else { return q }
        return index.query(around: q, radius: reach).map { snaps[$0] }.min { $0.distance(to: q) < $1.distance(to: q) } ?? q
    }

    override func mouseMoved(with e: NSEvent) {
        let p = convert(e.locationInWindow, from: nil)
        if tool == .select {
            let h = changes == nil ? door(at: p) : nil
            if h != hover { hover = h; needsDisplay = true }
        } else {
            pointer = clicks.count == 2 ? toPlan(p) : snap(p)
            needsDisplay = true
        }
    }

    override func mouseExited(with e: NSEvent) { hover = nil; pointer = nil; needsDisplay = true }

    private var dragFrom: CGPoint?
    private var dragged = false

    override func mouseDown(with e: NSEvent) {
        window?.makeFirstResponder(self)
        dragFrom = convert(e.locationInWindow, from: nil)
        dragged = false
    }

    override func mouseDragged(with e: NSEvent) {
        let p = convert(e.locationInWindow, from: nil)
        guard let from = dragFrom else { return }
        if !dragged, hypot(p.x - from.x, p.y - from.y) < 4 { return }
        dragged = true
        flight = nil
        center = Point(center.x - (p.x - from.x) / zoom, center.y - (p.y - from.y) / zoom)
        fitted = false
        dragFrom = p
        moved()
    }

    override func mouseUp(with e: NSEvent) {
        defer { dragFrom = nil }
        guard !dragged else { return }
        let p = convert(e.locationInWindow, from: nil)
        switch tool {
        case .select:
            guard changes == nil else { return }
            let hit = door(at: p)
            sheet?.selection = hit
            if e.clickCount == 2 { if let hit { run(.show(hit)) } else { fit() } }
        case .addDoor:
            clicks.append(clicks.count == 2 ? toPlan(p) : snap(p))
            if clicks.count == 3 {
                if clicks[0].distance(to: clicks[1]) > 200 * unitsPerMM { sheet?.add(hinge: clicks[0], latch: clicks[1], side: clicks[2]) }
                clicks = []
                project?.tool = .select
            }
            needsDisplay = true
        case .measure:
            clicks.append(snap(p))
            if clicks.count == 2 {
                if clicks[0] != clicks[1] { onMeasure(clicks[0], clicks[1]) }
                clicks = []
            }
            needsDisplay = true
        }
    }

    override func scrollWheel(with e: NSEvent) {
        flight = nil
        let p = convert(e.locationInWindow, from: nil)
        if e.modifierFlags.contains(.command) || !e.hasPreciseScrollingDeltas {
            // A mouse wheel zooms. Two fingers on a trackpad move the sheet.
            scale(by: exp(e.scrollingDeltaY * (e.hasPreciseScrollingDeltas ? 0.01 : 0.12)), around: p)
        } else {
            center = Point(center.x - e.scrollingDeltaX / zoom, center.y + e.scrollingDeltaY / zoom)
            fitted = false
            moved()
        }
    }

    override func magnify(with e: NSEvent) { flight = nil; scale(by: 1 + e.magnification, around: convert(e.locationInWindow, from: nil)) }
    override func smartMagnify(with e: NSEvent) { fitted ? scale(by: 3, around: convert(e.locationInWindow, from: nil)) : fit() }

    override func keyDown(with e: NSEvent) {
        guard let sheet, changes == nil else { return super.keyDown(with: e) }
        switch e.keyCode {
        case 53: if tool != .select { clicks = []; project?.tool = .select } else { sheet.selection = nil }   // Escape
        case 124, 125: sheet.step(1)                                                                         // right, down
        case 48: sheet.step(e.modifierFlags.contains(.shift) ? -1 : 1)                                        // Tab
        case 123, 126: sheet.step(-1)
        case 36: if let s = sheet.selection { run(.show(s)) }                                                // Return
        default:
            switch e.charactersIgnoringModifiers?.lowercased() {
            case "a": if let s = sheet.selection { sheet.review(s, .accepted) }
            case "x": if let s = sheet.selection { sheet.review(s, .rejected) }
            case "f": fit()
            case "n": project?.tool = .addDoor
            case "m": project?.tool = .measure
            case "p": project?.paper.toggle()
            case "=", "+": run(.zoom(1.4))
            case "-": run(.zoom(1 / 1.4))
            default: super.keyDown(with: e)
            }
        }
    }
}
