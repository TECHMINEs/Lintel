import LintelCore
import SwiftUI
import UIKit

/// The plan under a finger.
struct PlanView: UIViewRepresentable {
    var project: ProjectModel
    var sheet: SheetModel
    var control: CanvasControl
    /// Black on white, whatever the rest of the app looks like.
    var paper: Bool
    /// How much of the lower edge a panel covers.
    var covered: CGFloat = 0
    var onMeasure: (Point, Point) -> Void

    func makeUIView(context: Context) -> PlanSurface { PlanSurface() }

    func updateUIView(_ v: PlanSurface, context: Context) {
        let s = v.scene
        // Touch everything the drawing depends on, so SwiftUI calls back when any of it changes.
        s.project = project; s.control = control; s.onMeasure = onMeasure
        s.calm = context.environment.accessibilityReduceMotion || Preferences.isTest
        s.lettering = min(1.9, UIFontMetrics(forTextStyle: .caption1).scaledValue(for: 10) / 10) * (v.bounds.width < 500 ? 1 : 1.15)
        s.changes = project.mode == .compare ? project.comparison?.changes : nil
        s.flagged = Set(project.local.issues.filter { $0.need != nil && $0.finding != nil }.flatMap(\.openings))
        s.pointed = sheet.pointed
        s.openings = sheet.openings
        s.orphans = sheet.plan?.orphanTags ?? []
        s.paper = paper
        s.tool = project.tool
        s.covered = (0, covered)
        s.show(sheet)
        s.selection = sheet.selection
        v.sheet = sheet
        if v.lastSerial != control.serial, let c = control.command { v.lastSerial = control.serial; s.run(c) }
        v.refresh()
    }
}

/// The sheet in one layer, which only moves, and the doors in a clear one above it, which is drawn again as it moves.
final class PlanSurface: UIView, UIGestureRecognizerDelegate {
    let scene = PlanScene()
    weak var sheet: SheetModel?
    var lastSerial = 0

    private final class Doors: UIView {
        weak var scene: PlanScene?
        var loupe: CGPoint?
        override func draw(_ rect: CGRect) {
            guard let scene, let c = UIGraphicsGetCurrentContext() else { return }
            // The canvas counts upwards, as drawings do.
            c.translateBy(x: 0, y: bounds.height); c.scaleBy(x: 1, y: -1)
            scene.draw(in: c)
            if let p = loupe {
                // Above the finger, or below it near the top edge, and never off the side.
                let r = 62.0, up = p.y > 170
                scene.drawLoupe(in: c, at: CGPoint(x: min(max(p.x, r + 8), bounds.width - r - 8), y: bounds.height - (up ? p.y - 108 : p.y + 118)), radius: r)
            }
        }
    }

    private let paperLayer = CALayer()
    private let doors = Doors()
    private var link: CADisplayLink?
    private var pan: UIPanGestureRecognizer!
    private var aim: UILongPressGestureRecognizer!

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = true
        isMultipleTouchEnabled = true
        paperLayer.actions = ["contents": NSNull(), "bounds": NSNull(), "position": NSNull()]
        paperLayer.minificationFilter = .trilinear
        layer.addSublayer(paperLayer)
        doors.isOpaque = false; doors.backgroundColor = .clear; doors.isUserInteractionEnabled = false; doors.contentMode = .redraw; doors.scene = scene
        addSubview(doors)
        scene.sheetIsLayer = true
        scene.redraw = { [weak self] in self?.lay() }
        scene.wake = { [weak self] in self?.run() }
        scene.onDoorPlaced = { Touch.done() }

        let pinch = UIPinchGestureRecognizer(target: self, action: #selector(pinched)); pinch.delegate = self
        pan = UIPanGestureRecognizer(target: self, action: #selector(panned)); pan.delegate = self; pan.allowedScrollTypesMask = .all; pan.maximumNumberOfTouches = 2
        // With a tool in hand one finger aims, from the moment it touches. Two fingers still move the plan.
        aim = UILongPressGestureRecognizer(target: self, action: #selector(aimed)); aim.minimumPressDuration = 0; aim.allowableMovement = .infinity; aim.delegate = self
        let twice = UITapGestureRecognizer(target: self, action: #selector(tappedTwice)); twice.numberOfTapsRequired = 2; twice.delegate = self
        let once = UITapGestureRecognizer(target: self, action: #selector(tapped)); once.require(toFail: twice); once.delegate = self
        let over = UIHoverGestureRecognizer(target: self, action: #selector(hovered))
        for g in [pinch, pan, aim, twice, once, over] as [UIGestureRecognizer] { addGestureRecognizer(g) }
        NotificationCenter.default.addObserver(self, selector: #selector(slim), name: UIApplication.didReceiveMemoryWarningNotification, object: nil)
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    override func layoutSubviews() {
        super.layoutSubviews()
        doors.frame = bounds
        scene.density = traitCollection.displayScale
        scene.bounds = bounds
        lay()
    }
    override func didMoveToWindow() { super.didMoveToWindow(); if window == nil { link?.invalidate(); link = nil } else { scene.render(); run(); becomeFirstResponder() } }
    // Three fingers to the left undo and to the right redo, as everywhere on iPhone and iPad.
    override var canBecomeFirstResponder: Bool { true }
    override var undoManager: UndoManager? { scene.project?.undo }

    func refresh() { backgroundColor = scene.paper ? .white : .black; lay() }

    private func lay() {
        if let p = scene.placed {
            CATransaction.begin(); CATransaction.setDisableActions(true)
            // swiftlint:disable:next force_cast
            if paperLayer.contents == nil || (paperLayer.contents as! CGImage) !== p.image { paperLayer.contents = p.image }
            paperLayer.frame = CGRect(x: p.at.minX, y: bounds.height - p.at.maxY, width: p.at.width, height: p.at.height)
            CATransaction.commit()
        } else { paperLayer.contents = nil }
        doors.setNeedsDisplay()
    }

    private func run() {
        guard link == nil, window != nil else { return }
        let l = CADisplayLink(target: self, selector: #selector(tick))
        l.add(to: .main, forMode: .common); link = l
    }
    /// Something on the plan is still moving.
    var isRunning: Bool { link != nil }
    @objc private func tick() { if !scene.tick() { link?.invalidate(); link = nil; doors.setNeedsDisplay() } }
    @objc private func slim() { scene.slim() }

    // MARK: - Fingers

    private func up(_ g: UIGestureRecognizer) -> CGPoint { let p = g.location(in: self); return CGPoint(x: p.x, y: bounds.height - p.y) }

    @objc private func pinched(_ g: UIPinchGestureRecognizer) {
        scene.isMoving = g.state == .began || g.state == .changed
        if g.state == .changed { scene.scale(by: g.scale, around: up(g)); g.scale = 1 }
    }

    @objc private func panned(_ g: UIPanGestureRecognizer) {
        switch g.state {
        case .began: scene.stop(); scene.isMoving = true
        case .changed: let d = g.translation(in: self); scene.pan(by: CGVector(dx: d.x, dy: -d.y)); g.setTranslation(.zero, in: self)
        default: scene.isMoving = false; let v = g.velocity(in: self); scene.glide(CGVector(dx: v.x, dy: -v.y))
            // The doors have moved under whoever goes by ear.
            UIAccessibility.post(notification: .layoutChanged, argument: nil)
        }
    }

    @objc private func aimed(_ g: UILongPressGestureRecognizer) {
        switch g.state {
        case .began, .changed:
            // A second finger means the plan is to be moved, not measured.
            if g.numberOfTouches > 1 || pan.numberOfTouches > 1 { doors.loupe = nil; scene.leavePointer(); return }
            doors.loupe = Switches.shared.isOn(.magnifier) ? g.location(in: self) : nil
            if scene.point(at: up(g), reach: 22) { Touch.snap() }
        case .ended:
            let aiming = scene.pointer != nil
            doors.loupe = nil
            if aiming { scene.place(); Touch.pick() }
        default: doors.loupe = nil; scene.leavePointer()
        }
        doors.setNeedsDisplay()
    }

    @objc private func tapped(_ g: UITapGestureRecognizer) {
        guard scene.changes == nil else { return }
        let hit = scene.door(at: up(g), slack: 20)
        if hit != nil, hit != sheet?.selection { Touch.pick() }
        sheet?.pointed = []
        sheet?.selection = hit
    }

    @objc private func tappedTwice(_ g: UITapGestureRecognizer) {
        if let hit = scene.changes == nil ? scene.door(at: up(g), slack: 20) : nil { sheet?.selection = hit; scene.run(.show(hit)) }
        else if scene.zoom > scene.fitZoom * 1.6 { scene.run(.fit) }
        else { scene.scale(by: 2.5, around: up(g)) }
    }

    @objc private func hovered(_ g: UIHoverGestureRecognizer) {
        guard scene.tool == .select, scene.changes == nil else { return }
        let now = g.state == .changed || g.state == .began ? scene.door(at: up(g)) : nil
        if now != scene.hover { scene.hover = now; doors.setNeedsDisplay() }
    }

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith o: UIGestureRecognizer) -> Bool { !(g is UITapGestureRecognizer || o is UITapGestureRecognizer) }
    override func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
        let tool = scene.tool != .select
        if g === aim { return tool }
        if g is UITapGestureRecognizer { return !tool }
        if g === pan, tool { return pan.numberOfTouches != 1 }
        return true
    }

    // MARK: - Spoken

    private final class Spoken: UIAccessibilityElement {
        var act: () -> Void = {}
        override func accessibilityActivate() -> Bool { act(); return true }
    }

    /// Whoever asks for the elements doesn't hold on to them, so they are kept here for as long as their doors are.
    private var spoken: [Int: Spoken] = [:]
    override var accessibilityElements: [Any]? {
        get {
            var kept: [Int: Spoken] = [:]
            defer { spoken = kept }
            return scene.openings.map { o in
                let e = spoken[o.id] ?? Spoken(accessibilityContainer: self), b = o.door.bounds, a = scene.toView(Point(b.minX, b.maxY)), z = scene.toView(Point(b.maxX, b.minY))
                e.accessibilityFrameInContainerSpace = CGRect(x: a.x, y: bounds.height - a.y, width: z.x - a.x, height: a.y - z.y).insetBy(dx: -8, dy: -8)
                e.accessibilityLabel = o.spoken
                e.accessibilityIdentifier = "door \(o.id)"
                e.accessibilityTraits = o.id == scene.selection ? [.button, .selected] : .button
                e.act = { [weak self] in self?.sheet?.selection = o.id }
                kept[o.id] = e
                return e
            }
        }
        set {}
    }
}

extension Opening {
    /// Everything about a door in one sentence.
    var spoken: String {
        var s = tag.map { "Door \($0)" } ?? "Door number \(id), no tag"
        s += ", \(door.kind.title.lowercased()), \(Int(width.rounded())) millimetres wide"
        if let h = hand { s += ", turns \(h == .clockwise ? "clockwise" : "anticlockwise") to close" }
        if let why = exclusion { s += ". Not on the order: \(why.text)" } else if isAccepted { s += ". Accepted" }
        return s
    }
}
