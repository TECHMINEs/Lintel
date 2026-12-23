import CoreGraphics
import CoreText
import Foundation
import LintelCore
import QuartzCore

/// The plan as it is shown: where the window stands over it, the picture of the sheet, and the doors drawn on top.
///
/// It knows nothing of AppKit or UIKit. A view hands it its size and its touches or clicks, with y pointing up as on the drawing,
/// and calls `draw` when asked to.
///
/// The sheet is rendered to a picture in the background and only moved while panning or zooming, so a drawing with 100,000 lines
/// moves as smoothly as a small one. The doors are few, so they are drawn fresh every time.
@MainActor
final class PlanScene {
    // What is shown. The view sets these from the project.
    weak var project: ProjectModel?
    weak var control: CanvasControl?
    var openings: [Opening] = []
    var orphans: [DoorTag] = []
    var flagged: Set<Int> = []
    var pointed: Set<Int> = []
    var changes: [Change]?
    var hover: Int?
    var tool: ProjectModel.Tool = .select { didSet { if tool != oldValue { clicks = []; pointer = nil } } }
    var paper = false { didSet { if paper != oldValue { picture = nil; render() } } }
    var selection: Int? {
        didSet {
            guard selection != oldValue else { return }
            chosenAt = CACurrentMediaTime()
            if let s = selection, let o = openings.first(where: { $0.id == s }) { bringIntoView(o) }
            wake()
        }
    }

    // What the view tells it about itself.
    var bounds = CGRect.zero { didSet { if bounds.size != oldValue.size { fitted ? fit() : moved(); keepInSight() } } }
    /// Edges that something else covers, such as a panel. What is being looked at is kept clear of them.
    var covered = (top: 0.0, bottom: 0.0) { didSet { if covered != oldValue { if fitted { fit() }; keepInSight() } } }
    var density = 2.0
    /// Nobody is watching, or the person asked for less movement.
    var calm = false
    /// The view shows the picture of the sheet in a layer of its own, which moves without being drawn again.
    var sheetIsLayer = false
    /// Something is moving, so glows are left out until it rests.
    var isMoving = false { didSet { if isMoving != oldValue { redraw() } } }
    /// How much larger than usual lettering on the plan is to be.
    var lettering = 1.0
    var redraw: () -> Void = {}
    /// Asks the view to call `tick` with every frame until it says that nothing moves any more.
    var wake: () -> Void = {}
    var onMeasure: (Point, Point) -> Void = { _, _ in }
    var onDoorPlaced: () -> Void = {}

    private weak var sheet: SheetModel?
    private var readCount = -1
    private var renderer: PlanRenderer?
    private var page = Box(minX: 0, minY: 0, maxX: 1, maxY: 1)
    private(set) var unitsPerMM = 1.0
    private var snaps: [Point] = []
    private var snapIndex: SpatialIndex?

    /// Points on the screen for one unit of the drawing, and the place on the drawing in the middle of the view.
    private(set) var zoom = 1.0
    private var center = Point.zero
    private(set) var fitted = true
    private var drift: CGVector?

    private struct Picture { var image: CGImage; var area: Box }
    private var picture: Picture?
    private var renderToken = 0
    private let queue = DispatchQueue(label: "lintel.sheet", qos: .userInteractive)

    private(set) var clicks: [Point] = []
    private(set) var pointer: Point?
    private var chosenAt = -10.0
    private var revealAt: Double?
    private var flight: (from: (Point, Double), to: (Point, Double), at: Double)?

    // MARK: - What to show

    func show(_ s: SheetModel) {
        guard s.state == .ready, sheet !== s || readCount != s.readCount, let d = s.drawing else {
            if sheet !== s { sheet = s; renderer = nil; picture = nil; readCount = -1 }
            if s.state == .ready { unitsPerMM = 1 / (s.plan?.scale.millimetresPerUnit ?? 1) }
            return
        }
        sheet = s
        readCount = s.readCount
        renderer = s.renderer
        picture = nil
        page = d.bounds
        unitsPerMM = 1 / (s.plan?.scale.millimetresPerUnit ?? 1)
        snaps = d.strokes.flatMap { st -> [Point] in if case .line(let l) = st.shape { [l.a, l.b] } else { [] } }
        snapIndex = snaps.count < 400_000 ? SpatialIndex(boxes: snaps.map { Box([$0]) }) : nil
        fit()
        if !calm, !openings.isEmpty { revealAt = CACurrentMediaTime() + 0.15; wake() } else { revealAt = nil }
    }

    func run(_ c: CanvasControl.Command) {
        switch c {
        case .fit: if calm { fit() } else { go(to: fitCenter(fitZoom), zoom: fitZoom, thenFitted: true) }
        case .zoom(let k): scale(by: k, around: clear.middle)
        case .show(let id):
            guard let o = openings.first(where: { $0.id == id }) else { return }
            let b = o.door.bounds
            go(to: b.center, zoom: min(clear.width, clear.height) / max(b.width, b.height, 1e-9) * 0.36)
        case .look(let p): go(to: p, zoom: max(zoom, min(clear.width, clear.height) / (6000 * unitsPerMM)))
        }
    }

    // MARK: - Where the window stands

    private var clear: CGRect { CGRect(x: 0, y: covered.bottom, width: bounds.width, height: max(60, bounds.height - covered.bottom - covered.top)) }

    func toView(_ p: Point) -> CGPoint { CGPoint(x: bounds.midX + (p.x - center.x) * zoom, y: bounds.midY + (p.y - center.y) * zoom) }
    func toPlan(_ p: CGPoint) -> Point { Point(center.x + (p.x - bounds.midX) / zoom, center.y + (p.y - bounds.midY) / zoom) }
    private var visible: Box { Box([toPlan(.zero), toPlan(CGPoint(x: bounds.width, y: bounds.height))]) }

    var fitZoom: Double {
        guard bounds.width > 60, bounds.height > 60 else { return zoom }
        let edge = min(48, bounds.width * 0.08)
        return min((clear.width - edge) / max(page.width, 1e-9), (clear.height - edge) / max(page.height, 1e-9))
    }
    /// The middle of the page goes to the middle of what isn't covered.
    private func fitCenter(_ z: Double) -> Point { centered(page.center, z) }
    private func centered(_ p: Point, _ z: Double) -> Point { Point(p.x - (clear.midX - bounds.midX) / z, p.y - (clear.midY - bounds.midY) / z) }

    func fit() {
        zoom = fitZoom
        center = fitCenter(zoom)
        fitted = true; flight = nil; drift = nil
        moved()
    }

    func scale(by k: Double, around p: CGPoint) {
        let still = toPlan(p), floor = fitZoom
        zoom = max(floor * 0.4, min(floor * 160, zoom * k))
        center = Point(still.x - (p.x - bounds.midX) / zoom, still.y - (p.y - bounds.midY) / zoom)
        fitted = false; flight = nil; drift = nil
        moved()
    }

    func pan(by d: CGVector) {
        center = Point(center.x - d.dx / zoom, center.y - d.dy / zoom)
        fitted = false; flight = nil
        moved()
    }
    /// Carries on moving for a moment after the finger has gone.
    func glide(_ v: CGVector) { guard !calm, hypot(v.dx, v.dy) > 60 else { return }; drift = v; wake() }
    func stop() { flight = nil; drift = nil }

    private func go(to p: Point, zoom z: Double, thenFitted: Bool = false) {
        let z = max(fitZoom * 0.4, min(fitZoom * 160, z)), to = thenFitted ? p : centered(p, z)
        fitted = thenFitted; drift = nil
        if calm { center = to; zoom = z; moved(); return }
        flight = ((center, zoom), (to, z), CACurrentMediaTime())
        wake()
    }

    /// What is chosen stays in sight when the room for the plan changes, as it does when a phone is turned.
    private func keepInSight() { if changes == nil, let s = selection, let o = openings.first(where: { $0.id == s }) { bringIntoView(o) } }

    private func bringIntoView(_ o: Opening) {
        let at = toView(o.door.opening.midpoint)
        // On a small screen a door may be too small to recognise as well as out of sight.
        let small = o.door.width * zoom < 34
        if small || !clear.insetBy(dx: min(60, clear.width * 0.12), dy: min(60, clear.height * 0.12)).contains(at) { go(to: o.door.opening.midpoint, zoom: small ? 62 / o.door.width : zoom) }
    }

    private func moved() {
        control?.zoomPercent = Int((zoom / max(fitZoom, 1e-12) * 100).rounded())
        redraw()
        render()
    }

    // MARK: - The sheet picture

    func render() {
        guard let renderer, bounds.width > 10, bounds.height > 10 else { return }
        renderToken += 1
        let token = renderToken, z = zoom, dark = !paper
        // A margin around the view, so short pans have something to show at once.
        let pad = 0.2, seen = visible
        let area = Box(minX: seen.minX - seen.width * pad, minY: seen.minY - seen.height * pad, maxX: seen.maxX + seen.width * pad, maxY: seen.maxY + seen.height * pad)
        // A picture as large as this is sharp enough on any screen, and more would only cost memory.
        let k = min(density, (18_000_000 / max(1, area.width * z * area.height * z)).squareRoot())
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
                ctx.setBlendMode(.multiply); ctx.setFillColor(gray: 0.78, alpha: 1); ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
            }
            guard let image = ctx.makeImage() else { return }
            DispatchQueue.main.async {
                guard let self, self.renderToken == token else { return }
                self.picture = Picture(image: image, area: area)
                self.redraw()
            }
        }
    }

    /// The picture of the sheet and where it goes in the view.
    var placed: (image: CGImage, at: CGRect)? {
        guard let p = picture else { return nil }
        let a = toView(Point(p.area.minX, p.area.minY)), b = toView(Point(p.area.maxX, p.area.maxY))
        return (p.image, CGRect(x: a.x, y: a.y, width: b.x - a.x, height: b.y - a.y))
    }

    /// Lets go of what can be made again, when the system asks for memory back.
    func slim() { picture = nil; render() }

    // MARK: - Pointing

    /// The door under a finger or a pointer. `slack` is how far beside it still counts, in points on the screen.
    func door(at p: CGPoint, slack: Double = 7) -> Int? {
        let q = toPlan(p), reach = slack / zoom
        return openings.filter { $0.door.bounds.insetBy(-reach).contains(q) }.min {
            $0.door.bounds.center.distance(to: q) / $0.door.width < $1.door.bounds.center.distance(to: q) / $1.door.width
        }?.id
    }

    /// The nearest line end within reach, so points put down by hand land exactly on the jambs.
    private func snap(_ p: CGPoint, reach: Double) -> (at: Point, caught: Bool) {
        let q = toPlan(p)
        guard let near = snapIndex?.query(around: q, radius: reach / zoom).map({ snaps[$0] }).min(by: { $0.distance(to: q) < $1.distance(to: q) }) else { return (q, false) }
        return (near, true)
    }

    /// Moves the pointer of a tool. True when it has just caught hold of the end of a line, which is worth a tap in the hand.
    @discardableResult
    func point(at p: CGPoint, reach: Double = 10) -> Bool {
        let was = pointer
        guard !(tool == .addDoor && clicks.count == 2) else { pointer = toPlan(p); redraw(); return false }
        let (at, caught) = snap(p, reach: reach)
        pointer = at
        redraw()
        return caught && was?.distance(to: at) ?? 1 > 0
    }

    /// Puts a point down where the pointer is.
    func place() {
        guard let p = pointer else { return }
        clicks.append(p)
        switch tool {
        case .select: clicks = []
        case .measure:
            if clicks.count == 2 { if clicks[0] != clicks[1] { onMeasure(clicks[0], clicks[1]) }; clicks = [] }
        case .addDoor:
            if clicks.count == 3 {
                if clicks[0].distance(to: clicks[1]) > 200 * unitsPerMM { sheet?.add(hinge: clicks[0], latch: clicks[1], side: clicks[2]); onDoorPlaced() }
                clicks = []; pointer = nil
                project?.tool = .select
            }
        }
        redraw()
    }

    func takeBackPoint() { if !clicks.isEmpty { clicks.removeLast(); redraw() } }
    func leavePointer() { pointer = nil; hover = nil; redraw() }

    // MARK: - Movement

    /// Moves everything on by one frame. False when it has all come to rest.
    func tick() -> Bool {
        let now = CACurrentMediaTime()
        if let f = flight {
            let t = ease((now - f.at) / 0.45)
            center = f.from.0 + (f.to.0 - f.from.0) * t
            zoom = exp(log(f.from.1) + (log(f.to.1) - log(f.from.1)) * t)
            if now - f.at >= 0.45 { flight = nil }
            moved()
        }
        if let v = drift {
            center = Point(center.x - v.dx / 60 / zoom, center.y - v.dy / 60 / zoom)
            let next = CGVector(dx: v.dx * 0.94, dy: v.dy * 0.94)
            drift = hypot(next.dx, next.dy) > 12 ? next : nil
            moved()
        }
        if let r = revealAt, now - r > 2.4 { revealAt = nil }
        redraw()
        return flight != nil || drift != nil || revealAt != nil || now - chosenAt < 1.2
    }

    private func ease(_ t: Double) -> Double { let u = max(0, min(1, t)); return 1 - pow(1 - u, 3) }

    // MARK: - Drawing

    private static func red(_ a: Double) -> CGColor { CGColor(srgbRed: 1, green: 0.149, blue: 0.149, alpha: a) }
    private var ink: CGColor { CGColor(gray: paper ? 0 : 1, alpha: 1) }

    /// Everything, into a context whose origin is the lower left corner of the view.
    func draw(in ctx: CGContext) {
        let now = CACurrentMediaTime()
        if !sheetIsLayer {
            ctx.setFillColor(CGColor(gray: paper ? 1 : 0, alpha: 1))
            ctx.fill(bounds)
            drawSheet(ctx)
            if !paper { edgeGlow(ctx) }
        }

        // The reveal: a red line crosses the sheet, and each door swings open as it passes.
        var front = Double.infinity
        let sweepTime = 1.5
        if let r = revealAt {
            let t = (now - r) / sweepTime
            front = page.minX + page.width * max(0, min(1, t)) * 1.02
            if t < 0 { front = -.infinity }
        }
        if let changes { drawChanges(changes, ctx) } else {
            for t in orphans where t.at.x < front { drawOrphan(t, ctx) }
            let seen = openings.filter { $0.door.opening.midpoint.x < front }
            for o in seen where o.id != selection { draw(o, open: opened(o, now, sweepTime), ctx, label: false) }
            // The chosen door last, so nothing lies over it.
            if let o = seen.first(where: { $0.id == selection }) { draw(o, open: opened(o, now, sweepTime), ctx, label: false) }
            // Then their names, the most important first. One that would cover another is left out until there is room.
            taken = []
            func weight(_ o: Opening) -> Int { o.id == selection ? 0 : flagged.contains(o.id) ? 1 : o.isUnsure ? 2 : o.review == .rejected ? 4 : 3 }
            for o in seen.sorted(by: { weight($0) < weight($1) }) where opened(o, now, sweepTime) > 0.6 { chip(o, shade(o), o.review == .rejected || o.door.kind == .lift, o.id == selection, ctx) }
        }
        if let r = revealAt, front.isFinite, now - r < sweepTime {
            let x = toView(Point(front, 0)).x
            if let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [Self.red(0), Self.red(paper ? 0.16 : 0.34)] as CFArray, locations: [0, 1]) {
                ctx.saveGState(); ctx.clip(to: CGRect(x: x - 130, y: 0, width: 130, height: bounds.height))
                ctx.drawLinearGradient(g, start: CGPoint(x: x - 130, y: 0), end: CGPoint(x: x, y: 0), options: []); ctx.restoreGState()
            }
            ctx.setFillColor(Self.red(1)); ctx.fill(CGRect(x: x - 1, y: 0, width: 2, height: bounds.height))
        }
        if changes == nil, let o = openings.first(where: { $0.id == selection }) { brackets(o, now, ctx) }
        drawTool(ctx)
    }

    private func drawSheet(_ ctx: CGContext) {
        guard let p = picture else { return }
        let a = toView(Point(p.area.minX, p.area.minY)), b = toView(Point(p.area.maxX, p.area.maxY))
        ctx.interpolationQuality = .medium
        ctx.draw(p.image, in: CGRect(x: a.x, y: a.y, width: b.x - a.x, height: b.y - a.y))
    }

    /// What lies under a finger, larger, in a circle above it.
    func drawLoupe(in ctx: CGContext, at middle: CGPoint, radius: Double, times: Double = 2.4) {
        guard let p = pointer else { return }
        ctx.saveGState()
        ctx.addEllipse(in: CGRect(x: middle.x - radius, y: middle.y - radius, width: radius * 2, height: radius * 2)); ctx.clip()
        let was = (center, zoom)
        zoom *= times
        center = Point(p.x - (middle.x - bounds.midX) / zoom, p.y - (middle.y - bounds.midY) / zoom)
        ctx.setFillColor(CGColor(gray: paper ? 1 : 0, alpha: 1)); ctx.fill(bounds)
        drawSheet(ctx)
        for o in openings { draw(o, open: 1, ctx, label: false) }
        drawTool(ctx)
        (center, zoom) = was
        ctx.restoreGState()
        ctx.setStrokeColor(ink); ctx.setLineWidth(2)
        ctx.strokeEllipse(in: CGRect(x: middle.x - radius, y: middle.y - radius, width: radius * 2, height: radius * 2))
    }

    private func opened(_ o: Opening, _ now: Double, _ sweepTime: Double) -> Double {
        var open = 1.0
        if let r = revealAt { open = ease((now - r - (o.door.opening.midpoint.x - page.minX) / max(page.width, 1e-9) * sweepTime) / 0.7) }
        // Picking a door shuts it and opens it again, which shows the hand better than any label.
        if o.id == selection, !calm { let t = (now - chosenAt) / 1.1; if t < 1 { open = min(open, abs(cos(.pi * ease(t)))) } }
        return open
    }

    private func edgeGlow(_ ctx: CGContext) {
        guard let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [Self.red(0.10), Self.red(0)] as CFArray, locations: [0, 1]) else { return }
        ctx.drawRadialGradient(g, startCenter: CGPoint(x: bounds.maxX, y: 0), startRadius: 0, endCenter: CGPoint(x: bounds.maxX, y: 0), endRadius: max(bounds.width, bounds.height) * 0.55, options: [])
    }

    /// Where names stand already in this frame.
    private var taken: [CGRect] = []

    private func shade(_ o: Opening) -> CGColor { o.review == .rejected || o.door.kind == .lift ? CGColor(gray: paper ? 0.45 : 0.6, alpha: 1) : Self.red(1) }

    private func draw(_ o: Opening, open: Double, _ ctx: CGContext, tint: CGColor? = nil, label: Bool = true) {
        let d = o.door, chosen = o.id == selection && changes == nil, over = o.id == hover || (changes == nil && pointed.contains(o.id))
        let muted = o.review == .rejected || d.kind == .lift
        let color = tint ?? shade(o)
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
                if !paper, !muted, !isMoving, flight == nil, drift == nil { ctx.setShadow(offset: .zero, blur: chosen ? 14 : 7, color: color.copy(alpha: chosen ? 0.95 : 0.6)) }
                ctx.setStrokeColor(color); ctx.setLineWidth((chosen ? 3.6 : 2.4) * k)
                ctx.move(to: hinge); ctx.addLine(to: tip); ctx.strokePath()
                ctx.setLineDash(phase: 0, lengths: [])
                ctx.setShadow(offset: .zero, blur: 0, color: nil)
                let dot = 2.4 * k
                ctx.setFillColor(CGColor(gray: paper ? 0 : 1, alpha: muted ? 0.5 : 1))
                ctx.fill(CGRect(x: hinge.x - dot, y: hinge.y - dot, width: dot * 2, height: dot * 2))
            }
        } else {
            let a = toView(d.opening.a), b = toView(d.opening.b)
            if !paper, !muted, !isMoving, flight == nil, drift == nil { ctx.setShadow(offset: .zero, blur: 8, color: color.copy(alpha: 0.7)) }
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
            let at = toView(spot), size = max(8.5 * lettering, min(26, o.tagHeight * zoom * 1.25))
            if chosen {
                ctx.setStrokeColor(color); ctx.setLineWidth(1)
                ctx.move(to: mid); ctx.addLine(to: at); ctx.strokePath()
            }
            let letters = o.tagHeight * zoom
            if letters < 13 * lettering { if width > 11 || chosen || flagged.contains(o.id) { plate(tag, at, size, color, flagged.contains(o.id), ctx) } }
            else {
                // Big enough to read as drawn, so frame it and leave the lettering alone.
                let w = letters * (0.9 * Double(tag.count) + 1.5), h = letters * 2.1
                let frame = CGRect(x: at.x - w / 2, y: at.y - h / 2, width: w, height: h)
                taken.append(frame)
                ctx.addPath(cutBox(frame, letters * 0.5))
                ctx.setFillColor(color.copy(alpha: 0.22)!); ctx.setStrokeColor(color); ctx.setLineWidth(2); ctx.drawPath(using: .fillStroke)
            }
        } else if width > 13 || chosen {
            let words = o.tag ?? (o.isUnsure ? "?" : "#\(o.id)"), size = (roomy ? 11.0 : 9.5) * lettering
            // Leave room for the size label below.
            let at = behind(words, size)
            plate(words, roomy && !muted ? CGPoint(x: at.x + away.x * 22, y: at.y + away.y * 18 * lettering) : at, size, muted ? CGColor(gray: 0.3, alpha: 1) : color, flagged.contains(o.id), ctx, light: muted)
        }
        if roomy, !muted {
            let size = 11.5 * lettering, words = "\(Int(o.width.rounded()))" + (o.hand.map { $0 == .clockwise ? " ↻" : " ↺" } ?? ""), t = Lettering(words, size, ink)
            // Behind the door where nothing is drawn, or else in the swing itself.
            let spots = [behind(words, size), CGPoint(x: mid.x - away.x * width * 0.4, y: mid.y - away.y * width * 0.4)].map { CGRect(x: $0.x - t.width / 2 - 3, y: $0.y - t.height / 2, width: t.width + 6, height: t.height) }
            guard let box = spots.first(where: { b in !taken.contains { $0.intersects(b) } }) else { return }
            taken.append(box)
            ctx.setFillColor(CGColor(gray: paper ? 1 : 0, alpha: 0.85)); ctx.fill(box)
            t.draw(CGPoint(x: box.minX + 3, y: box.minY), ctx)
        }
    }

    private func cutBox(_ r: CGRect, _ c: Double) -> CGPath {
        let p = CGMutablePath()
        p.addLines(between: [CGPoint(x: r.minX + c, y: r.maxY), CGPoint(x: r.maxX, y: r.maxY), CGPoint(x: r.maxX, y: r.minY + c), CGPoint(x: r.maxX - c, y: r.minY), CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.minX, y: r.maxY - c)])
        p.closeSubpath()
        return p
    }

    /// A small filled label with two cut corners. Flagged doors get a white one with a red edge.
    private func plate(_ words: String, _ at: CGPoint, _ size: Double, _ color: CGColor, _ warn: Bool, _ ctx: CGContext, light: Bool = false) {
        let t = Lettering(words, size, CGColor(gray: light ? 1 : 0, alpha: 1)), pad = size * 0.55
        let box = CGRect(x: at.x - t.width / 2 - pad, y: at.y - t.height / 2 - 1, width: t.width + pad * 2, height: t.height + 2), shape = cutBox(box, size * 0.4)
        if taken.contains(where: { $0.intersects(box) }) { return }
        taken.append(box.insetBy(dx: -1, dy: -1))
        ctx.addPath(shape); ctx.setFillColor(warn ? CGColor(gray: 1, alpha: 1) : color); ctx.fillPath()
        if warn { ctx.addPath(shape); ctx.setStrokeColor(Self.red(1)); ctx.setLineWidth(2); ctx.strokePath() }
        t.draw(CGPoint(x: box.minX + pad, y: box.minY + 1), ctx)
    }

    /// A tag with no door: a square around it, asking to be looked at.
    private func drawOrphan(_ t: DoorTag, _ ctx: CGContext) {
        let p = toView(t.at), r = max(11, t.height * zoom * 2)
        ctx.setStrokeColor(ink); ctx.setLineWidth(1.5); ctx.setLineDash(phase: 0, lengths: [4, 3])
        ctx.stroke(CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2))
        ctx.setLineDash(phase: 0, lengths: [])
    }

    /// Four brackets with 45° corners that close in on the chosen door.
    private func brackets(_ o: Opening, _ now: Double, _ ctx: CGContext) {
        let b = o.door.bounds, a = toView(Point(b.minX, b.minY)), z = toView(Point(b.maxX, b.maxY))
        let t = calm ? 1 : ease((now - chosenAt) / 0.35), pad = 13 + 26 * (1 - t)
        let r = CGRect(x: a.x, y: a.y, width: z.x - a.x, height: z.y - a.y).insetBy(dx: -pad, dy: -pad)
        let arm = max(9, min(r.width, r.height) * 0.2), cut = 6.0
        ctx.setStrokeColor(ink.copy(alpha: t)!); ctx.setLineWidth(2); ctx.setLineJoin(.miter)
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
        taken = []
        for o in openings where o.isOrdered { draw(o, open: 1, ctx, tint: touched.contains(o.id) ? nil : CGColor(gray: paper ? 0.6 : 0.42, alpha: 1), label: touched.contains(o.id)) }
        for c in list {
            guard c.kind == .removed || c.kind == .rehung || c.kind == .moved || c.kind == .resized, let b = c.before, let was = old.first(where: { $0.id == b }) else { continue }
            // Where the door used to be, in dashes.
            ctx.setStrokeColor(ink); ctx.setLineWidth(1.6); ctx.setLineDash(phase: 0, lengths: [5, 4])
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
        guard tool != .select else { return }
        for c in clicks { let v = toView(c); ctx.setFillColor(Self.red(1)); ctx.fill(CGRect(x: v.x - 4, y: v.y - 4, width: 8, height: 8)) }
        guard let p = pointer else { return }
        let at = toView(p)
        if let first = clicks.first {
            ctx.setStrokeColor(Self.red(1)); ctx.setLineWidth(2)
            if tool == .measure || clicks.count == 1 {
                ctx.move(to: toView(first)); ctx.addLine(to: at); ctx.strokePath()
                if let mm = sheet?.plan?.scale.millimetresPerUnit, sheet?.plan?.scale.source != .unknown {
                    let v = toView(first), t = Lettering("\(Int((first.distance(to: p) * mm).rounded())) mm", 12 * lettering, ink)
                    let c = CGPoint(x: (v.x + at.x) / 2 - t.width / 2, y: (v.y + at.y) / 2 + 8)
                    ctx.setFillColor(CGColor(gray: paper ? 1 : 0, alpha: 0.85)); ctx.fill(CGRect(x: c.x - 4, y: c.y - 2, width: t.width + 8, height: t.height + 4)); t.draw(c, ctx)
                }
            } else if clicks.count == 2 {
                let across = (clicks[1] - first).unit.perpendicular, s = across.dot(p - first) >= 0 ? 1.0 : -1.0
                let leaf = Leaf(hinge: first, latch: clicks[1], tip: first + across * (s * first.distance(to: clicks[1])))
                let h = toView(first), a0 = (leaf.latch - leaf.hinge).angle, turn = Angle.wrap((leaf.tip - leaf.hinge).angle - a0)
                ctx.addArc(center: h, radius: leaf.width * zoom, startAngle: a0, endAngle: a0 + turn, clockwise: turn < 0)
                ctx.addLine(to: h); ctx.strokePath()
            }
        }
        ctx.setStrokeColor(ink); ctx.setLineWidth(1)
        ctx.move(to: CGPoint(x: at.x - 14, y: at.y)); ctx.addLine(to: CGPoint(x: at.x + 14, y: at.y))
        ctx.move(to: CGPoint(x: at.x, y: at.y - 14)); ctx.addLine(to: CGPoint(x: at.x, y: at.y + 14)); ctx.strokePath()
    }
}

/// One line of the figures' typeface, measured before it is drawn.
private struct Lettering {
    let line: CTLine
    let width: Double, height: Double, down: Double

    init(_ s: String, _ size: Double, _ color: CGColor) {
        let font = CTFontCreateWithName("JetBrainsMono-Bold" as CFString, size, nil)
        line = CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font, NSAttributedString.Key(kCTForegroundColorAttributeName as String): color]))
        var up: CGFloat = 0, down: CGFloat = 0
        width = CTLineGetTypographicBounds(line, &up, &down, nil)
        height = up + down; self.down = down
    }

    /// `corner` is the lower left of the box around it.
    func draw(_ corner: CGPoint, _ ctx: CGContext) { ctx.textMatrix = .identity; ctx.textPosition = CGPoint(x: corner.x, y: corner.y + down); CTLineDraw(line, ctx) }
}

private extension CGRect { var middle: CGPoint { CGPoint(x: midX, y: midY) } }
