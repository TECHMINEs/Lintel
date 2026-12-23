import Foundation
import LintelCore
import Observation

/// One page of a drawing set and everything decided about it.
@MainActor @Observable
final class SheetModel: Identifiable {
    enum State: Equatable { case waiting, reading, ready, failed(String) }

    let id: Int
    let label: String
    /// What the sheet calls itself, once it has been read.
    private(set) var title: String?
    var typedName: String?
    var name: String { typedName ?? title ?? "Sheet \(label)" }
    private(set) var state: State = .waiting
    private(set) var drawing: Drawing?
    private(set) var renderer: PlanRenderer?
    /// The sheet as read, with nothing a person said.
    private(set) var fresh: Plan?
    /// The same with every decision laid over it.
    private(set) var plan: Plan?
    /// How many floors are built to it.
    var copies = 1
    var isLeftOut = false
    /// The two points a person measured the scale between.
    private(set) var measured: Segment?
    /// The second line, which agreed with the first.
    private(set) var checked: Segment?
    /// Decisions whose doors weren't found this time.
    private(set) var lost: [DoorRecord] = []
    private(set) var readTime: Double = 0
    var selection: Int?
    /// Doors an issue points at, drawn brighter while it is being looked at.
    var pointed: Set<Int> = []
    /// Grows each time a sheet is read, so the canvas knows to play the reveal.
    private(set) var readCount = 0

    /// What was known before the sheet is read.
    @ObservationIgnored private var known: SheetRecord
    @ObservationIgnored private var isOld: Bool
    @ObservationIgnored private let stopper = Stopper()
    @ObservationIgnored weak var owner: ProjectModel?

    init(id: Int, label: String, known: SheetRecord? = nil, isOld: Bool = false) {
        self.id = id
        self.label = label
        self.known = known ?? SheetRecord(id: id)
        self.isOld = isOld
        typedName = known?.name; copies = known?.copies ?? 1; isLeftOut = known?.isLeftOut ?? false; measured = known?.measured; checked = known?.checked
    }

    var openings: [Opening] { plan?.openings ?? [] }
    var selected: Opening? { openings.first { $0.id == selection } }
    var isDoorless: Bool { state == .ready && openings.isEmpty }

    /// Everything decided, ready to be saved.
    var record: SheetRecord {
        var r = known
        r.name = typedName; r.copies = copies; r.isLeftOut = isLeftOut
        if let plan {
            r.millimetresPerUnit = plan.scale.source == .manual ? plan.scale.millimetresPerUnit : nil
            r.measured = plan.scale.source == .manual ? measured : nil
            r.scaleIsChecked = plan.scale.source == .manual && plan.scaleIsChecked
            r.checked = plan.scale.source == .manual ? checked : nil
            r.take(plan, lost: lost)
        }
        return r
    }

    func asSheet() -> Takeoff.Sheet {
        let s: Takeoff.Sheet.State = switch state {
        case .ready: .read
        case .failed(let why): .failed(why)
        case .waiting, .reading: .waiting
        }
        return .init(id: id, name: name, state: s, plan: plan, copies: copies, lost: lost)
    }

    // MARK: - Reading

    func read(data: Data, ext: String) async {
        guard state == .waiting else { return }
        state = .reading
        let page = id, manual = known.scale, stopper = stopper
        let result = await Self.onOwnThread { () -> (Drawing, PlanRenderer, Plan, Double) in
            let began = Date()
            let drawing = try DrawingFile.read(data, fileExtension: ext, page: page, stop: stopper)
            let renderer = PlanRenderer(drawing: drawing, pdfData: ext.lowercased() == "pdf" ? data : nil, page: page,
                                        picture: ImageReader.extensions.contains(ext.lowercased()) ? ImageReader.image(data) : nil)
            return (drawing, renderer, Plan.read(drawing, scale: manual), Date().timeIntervalSince(began))
        }
        switch result {
        case .success(let (drawing, renderer, plan, time)):
            self.drawing = drawing
            self.renderer = renderer
            readTime = time
            title = SheetTitle.read(drawing)
            lay(known, over: plan)
            if isOld, var p = self.plan { ProjectFile.settle(&p); self.plan = p; isOld = false }
            readCount += 1
            state = .ready
        case .failure(let e):
            state = e is CancellationError ? .waiting : .failed(e.localizedDescription)
        }
    }

    /// Reads the sheet from the beginning. Everything decided about it stays.
    func readAgain(data: Data, ext: String) async {
        guard state != .reading else { return }
        known = record; state = .waiting
        await read(data: data, ext: ext)
    }

    /// Ends reading early, because the plan has been closed.
    func stop() { stopper.stop() }

    /// Runs long work on a thread of its own. Swift's shared task threads are few, and reading a scan would hold one for seconds.
    private static func onOwnThread<T: Sendable>(_ work: @escaping @Sendable () throws -> T) async -> Result<T, Error> {
        await withCheckedContinuation { done in
            DispatchQueue.global(qos: .userInitiated).async { done.resume(returning: Result { try work() }) }
        }
    }

    private func lay(_ r: SheetRecord, over p: Plan) {
        fresh = p
        (plan, lost) = r.apply(to: p)
        plan?.scaleIsChecked = p.scale.source == .manual && r.scaleIsChecked
        plan?.measuredLines = p.scale.source == .manual ? [r.measured, r.checked].compactMap { $0 } : []
        plan?.link(owner?.otherSchedules(than: self) ?? [])
        if let s = selection, !openings.contains(where: { $0.id == s }) { selection = nil }
    }

    /// Takes the scale of another sheet in the set when this one could only guess.
    func borrow(_ s: Scale) {
        guard let drawing, let old = plan, old.scale.source != .manual, s != old.scale else { return }
        lay(record, over: Plan.read(drawing, scale: s))
    }

    /// Reads the sheet again with a scale a person measured. Decisions stay, and any acceptance the new sizes contradict lapses.
    func setScale(_ s: Scale, between ends: Segment?) {
        guard let drawing else { return }
        var r = record
        // A new scale has to be checked anew.
        r.scaleIsChecked = false; r.checked = nil; r.measured = ends
        owner?.change("Set scale") {
            measured = ends; checked = nil
            lay(r, over: Plan.read(drawing, scale: s))
        }
    }

    /// A second measurement came out right, so the scale no longer rests on one.
    func confirmScale(along line: Segment) { owner?.change("Check scale") { checked = line; plan?.scaleIsChecked = true; plan?.measuredLines.append(line) } }

    /// Goes back to the scale Lintel worked out.
    func forgetScale() {
        guard let drawing else { return }
        let r = record
        owner?.change("Forget scale") {
            measured = nil; checked = nil
            lay(r, over: Plan.read(drawing))
        }
    }

    // MARK: - Changes. Every one can be undone.

    /// The parts of a sheet an undo has to put back.
    struct Memory {
        var fresh: Plan?
        var plan: Plan?
        var lost: [DoorRecord]
        var measured: Segment?
        var checked: Segment?
        var name: String?
        var copies: Int
        var isLeftOut: Bool
    }
    var memory: Memory {
        get { Memory(fresh: fresh, plan: plan, lost: lost, measured: measured, checked: checked, name: typedName, copies: copies, isLeftOut: isLeftOut) }
        set {
            fresh = newValue.fresh; plan = newValue.plan; lost = newValue.lost; measured = newValue.measured; checked = newValue.checked; typedName = newValue.name; copies = newValue.copies; isLeftOut = newValue.isLeftOut
            if let s = selection, !openings.contains(where: { $0.id == s }) { selection = nil }
        }
    }

    func edit(_ ids: [Int], _ name: String, _ body: (inout Opening) -> Void) {
        guard var p = plan else { return }
        let mine = Set(ids)
        for i in p.openings.indices where mine.contains(p.openings[i].id) { body(&p.openings[i]) }
        p.link(owner?.otherSchedules(than: self) ?? [])
        owner?.change(name) { plan = p }
    }
    func edit(_ id: Int, _ name: String, _ body: (inout Opening) -> Void) { edit([id], name, body) }

    /// Accepts or rejects, or takes back a decision that is already made.
    func review(_ id: Int, _ r: Opening.Review) {
        guard let o = openings.first(where: { $0.id == id }) else { return }
        let again = r == .accepted ? o.isAccepted : o.review == r
        edit(id, again ? "Take back" : r == .accepted ? "Accept door" : "Reject door") { $0.review = again ? .pending : r; if again { $0.decision.reason = nil } }
    }

    func step(_ by: Int) {
        guard !openings.isEmpty else { return }
        let i = openings.firstIndex { $0.id == selection } ?? (by > 0 ? -1 : 0)
        selection = openings[(i + by + openings.count) % openings.count].id
    }

    /// Adds a door the reader missed.
    func add(hinge: Point, latch: Point, side: Point) {
        guard var p = plan else { return }
        let across = (latch - hinge).unit.perpendicular, away = across.dot(side - hinge) >= 0 ? 1.0 : -1.0
        let r = hinge.distance(to: latch), id = ((openings.map(\.id) + lost.map(\.number)).max() ?? 0) + 1
        let door = Door(id: id, kind: .single, leaves: [Leaf(hinge: hinge, latch: latch, tip: hinge + across * (away * r))], opening: Segment(hinge, latch),
                        confidence: 1, evidence: [.init("Added by you", true)], sources: [])
        var o = Opening(door: door, drawnWidth: (r * p.scale.millimetresPerUnit).rounded())
        o.addedByHand = true
        // Take the nearest tag that had no door.
        let mid = door.opening.midpoint
        // Where an earlier decision has lost its door, this is that door.
        let found = lost.firstIndex { $0.at.distance(to: mid) < 0.5 * max($0.span, r) }
        if let found, var d = lost[found].decision { d.leaves = nil; d.kind = nil; d.accepted = nil; o.decision = d; o.read.id = lost[found].number }
        if o.tag == nil, let t = p.orphanTags.min(by: { $0.at.distance(to: mid) < $1.at.distance(to: mid) }), t.at.distance(to: mid) * p.scale.millimetresPerUnit < 2500 { o.tag = t.name }
        p.openings.append(o)
        p.link(owner?.otherSchedules(than: self) ?? [])
        if let i = p.openings.indices.last { p.openings[i].review = .accepted }
        owner?.change("Add door") { plan = p; if let found { lost.remove(at: found) } }
        selection = p.openings.last?.id
    }

    /// Lets go of decisions whose doors are gone.
    func forgetLost() { owner?.change(lost.count == 1 ? "Forget the lost door" : "Forget the lost doors") { lost = [] } }

    /// Takes away a door that was added by hand. One that was read can only be rejected, so that it stays on record.
    func remove(_ id: Int) {
        guard var p = plan, let i = p.openings.firstIndex(where: { $0.id == id && $0.addedByHand }) else { return }
        p.openings.remove(at: i)
        owner?.change("Delete door") { plan = p; selection = nil }
    }
}
