import CryptoKit
import Foundation
import LintelCore
import Observation
import SwiftUI

/// One page of a drawing set and everything decided about it.
@MainActor @Observable
final class SheetModel: Identifiable {
    enum State: Equatable { case waiting, reading, ready, failed(String) }

    let id: Int
    let label: String
    /// What the sheet calls itself, once it has been read.
    private(set) var title: String?
    var name: String { title ?? "Sheet \(label)" }
    private(set) var state: State = .waiting
    private(set) var drawing: Drawing?
    private(set) var renderer: PlanRenderer?
    private(set) var plan: Plan?
    private(set) var findings: [Finding] = []
    private(set) var readTime: Double = 0
    var selection: Int?
    /// Grows each time a sheet is read, so the canvas knows to play the reveal.
    private(set) var readCount = 0

    @ObservationIgnored var saved: SavedSheet?
    @ObservationIgnored weak var owner: ProjectModel?

    init(id: Int, label: String) {
        self.id = id
        self.label = label
    }

    var openings: [Opening] { plan?.openings ?? [] }
    var selected: Opening? { openings.first { $0.id == selection } }
    var isDoorless: Bool { state == .ready && openings.isEmpty }

    func read(data: Data, ext: String) async {
        guard state == .waiting else { return }
        state = .reading
        let page = id, manual = saved?.millimetresPerUnit.map { Scale(millimetresPerUnit: $0, source: .manual) }
        let result = await Self.onOwnThread { () -> (Drawing, PlanRenderer, Plan?, Double) in
            let began = Date()
            let drawing = try DrawingFile.read(data, fileExtension: ext, page: page)
            let renderer = PlanRenderer(drawing: drawing, pdfData: ext.lowercased() == "pdf" ? data : nil, page: page,
                                        picture: ImageReader.extensions.contains(ext.lowercased()) ? ImageReader.image(data) : nil)
            let plan = Plan.read(drawing, scale: manual)
            return (drawing, renderer, plan, Date().timeIntervalSince(began))
        }
        switch result {
        case .success(let (drawing, renderer, plan, time)):
            self.drawing = drawing
            self.renderer = renderer
            self.plan = plan ?? Plan(drawing: drawing, scale: Scale(millimetresPerUnit: 1, source: .doors(0)), openings: [], schedule: [], orphanTags: [])
            readTime = time
            title = SheetTitle.read(drawing)
            if let saved { restore(saved) }
            check()
            readCount += 1
            state = .ready
        case .failure(let e):
            state = .failed(e.localizedDescription)
        }
    }

    /// Uses the scale of another sheet in the set when this one could only guess.
    func borrow(_ scale: Scale, from sheet: String) {
        guard let drawing, let old = plan, !old.scale.isTrusted, old.scale.source != .manual, let s = ScaleReader.borrow(scale, from: sheet, for: drawing), s != old.scale else { return }
        let keep = SavedSheet(self, scaleToo: false)
        guard var new = Plan.read(drawing, scale: s) else { return }
        if !keep.isUntouched { keep.apply(to: &new) }
        plan = new
        check()
    }

    /// Runs long work on a thread of its own. Swift's shared task threads are few, and reading a scan would hold one for seconds.
    private static func onOwnThread<T: Sendable>(_ work: @escaping @Sendable () throws -> T) async -> Result<T, Error> {
        await withCheckedContinuation { done in
            DispatchQueue.global(qos: .userInitiated).async { done.resume(returning: Result { try work() }) }
        }
    }

    func check() {
        guard let plan else { return }
        findings = plan.openings.isEmpty && plan.orphanTags.isEmpty ? [] : Checker.findings(plan, rules: owner?.widthRules ?? WidthRule.usual)
    }

    // MARK: - Changes. Every one can be undone.

    func change(_ name: String, _ body: (inout Plan) -> Void) {
        guard var p = plan else { return }
        let before = p
        body(&p)
        put(p, undoing: before, name)
    }

    private func put(_ new: Plan, undoing old: Plan, _ name: String) {
        plan = new
        if let s = selection, !new.openings.contains(where: { $0.id == s }) { selection = nil }
        check()
        owner?.undo.registerUndo(withTarget: self) { me in MainActor.assumeIsolated { me.put(old, undoing: new, name) } }
        owner?.undo.setActionName(name)
        owner?.save()
    }

    func edit(_ id: Int, _ name: String, _ body: (inout Opening) -> Void) {
        change(name) { p in
            guard let i = p.openings.firstIndex(where: { $0.id == id }) else { return }
            body(&p.openings[i])
        }
    }

    func review(_ id: Int, _ r: Opening.Review) {
        let now = openings.first { $0.id == id }?.review
        edit(id, r == .accepted ? "Accept door" : "Reject door") { $0.review = now == r ? .pending : r }
    }

    func step(_ by: Int) {
        guard !openings.isEmpty else { return }
        let i = openings.firstIndex { $0.id == selection } ?? (by > 0 ? -1 : 0)
        selection = openings[(i + by + openings.count) % openings.count].id
    }

    /// Adds a door the reader missed.
    func add(hinge: Point, latch: Point, side: Point) {
        guard let plan else { return }
        let across = (latch - hinge).unit.perpendicular, away = across.dot(side - hinge) >= 0 ? 1.0 : -1.0
        let r = hinge.distance(to: latch), id = (openings.map(\.id).max() ?? 0) + 1
        let door = Door(id: id, kind: .single, leaves: [Leaf(hinge: hinge, latch: latch, tip: hinge + across * (away * r))], opening: Segment(hinge, latch),
                        confidence: 1, evidence: [.init("Added by you", true)], sources: [])
        var o = Opening(door: door, drawnWidth: (r * plan.scale.millimetresPerUnit).rounded())
        o.review = .accepted
        o.addedByHand = true
        // Take the nearest tag that had no door.
        let mid = door.opening.midpoint
        let tag = plan.orphanTags.enumerated().min { $0.element.at.distance(to: mid) < $1.element.at.distance(to: mid) }
        change("Add door") { p in
            if let tag, tag.element.at.distance(to: mid) * p.scale.millimetresPerUnit < 2500 {
                o.tag = tag.element.name
                o.height = p.schedule.first { $0.tag == tag.element.name }?.height
                p.orphanTags.remove(at: tag.offset)
            }
            p.openings.append(o)
        }
        selection = id
    }

    /// Reads the sheet again with a scale a person measured, keeping what was already decided.
    func setScale(_ mm: Double) {
        guard let drawing, let old = plan, mm.isFinite, mm > 0 else { return }
        let keep = SavedSheet(self, scaleToo: false)
        guard var new = Plan.read(drawing, scale: Scale(millimetresPerUnit: mm, source: .manual)) else { return }
        keep.apply(to: &new)
        put(new, undoing: old, "Set scale")
    }

    private func restore(_ s: SavedSheet) {
        guard var p = plan else { return }
        s.apply(to: &p)
        plan = p
    }
}

/// What a person decided about a sheet. Kept beside the app's settings, never written into the drawing.
struct SavedSheet: Codable {
    struct Mark: Codable {
        var at: Point
        var review: Opening.Review
        var tag: String?
        var tagChanged: Bool
        var width: Double?
        var height: Double?
        var hand: Leaf?
        var added: Opening?
    }

    var millimetresPerUnit: Double?
    var marks: [Mark] = []
    /// Nothing here differs from what Lintel read by itself.
    var isUntouched: Bool { marks.allSatisfy { $0.review == .pending && $0.width == nil && $0.added == nil } }

    @MainActor init(_ s: SheetModel, scaleToo: Bool = true) {
        if scaleToo, s.plan?.scale.source == .manual { millimetresPerUnit = s.plan?.scale.millimetresPerUnit }
        marks = s.openings.map { o in
            Mark(at: o.door.opening.midpoint, review: o.review, tag: o.tag, tagChanged: true, width: o.widthOverride, height: o.height, hand: o.door.kind == .single ? o.door.leaves.first : nil, added: o.addedByHand ? o : nil)
        }
    }

    func apply(to p: inout Plan) {
        let mm = p.scale.millimetresPerUnit
        for m in marks {
            if var a = m.added {
                a.door.id = (p.openings.map(\.id).max() ?? 0) + 1
                a.drawnWidth = (a.door.width * mm).rounded()
                if let t = a.tag, let i = p.orphanTags.firstIndex(where: { $0.name == t }) { p.orphanTags.remove(at: i) }
                p.openings.append(a)
                continue
            }
            guard let i = p.openings.indices.min(by: { p.openings[$0].door.opening.midpoint.distance(to: m.at) < p.openings[$1].door.opening.midpoint.distance(to: m.at) }),
                  p.openings[i].door.opening.midpoint.distance(to: m.at) < p.openings[i].door.width * 0.3 else { continue }
            p.openings[i].review = m.review
            p.openings[i].widthOverride = m.width
            p.openings[i].height = m.height
            if m.tagChanged { p.openings[i].tag = m.tag }
            if let h = m.hand, p.openings[i].door.kind == .single { p.openings[i].door.leaves = [h] }
        }
    }
}
