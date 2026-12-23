import LintelCore
import SwiftUI

/// Everything still to settle, most serious first, each with what it holds up and the buttons that settle it.
struct IssueList: View {
    var project: ProjectModel
    var takeoff: Takeoff
    var control: CanvasControl
    /// Shows only what matters to one document.
    var output: Output?
    var limit: Int?
    @State private var all = false

    var body: some View {
        let open = output.map { takeoff.blocking($0) } ?? takeoff.issues.filter { $0.need != nil }, look = output == nil ? takeoff.issues.filter { $0.need == nil } : []
        let shown = limit.map { all ? open : Array(open.prefix($0)) } ?? open
        VStack(alignment: .leading, spacing: 0) {
            if !shown.isEmpty, output == nil { heading("Before anything is final", Ink.red) }
            ForEach(shown) { IssueRow(project: project, takeoff: takeoff, control: control, i: $0) }
            if shown.count < open.count { Button("Show \(open.count - shown.count) more") { all = true }.buttonStyle(LineButton()).padding(.horizontal, 16).padding(.vertical, 8) }
            if !look.isEmpty {
                heading("Worth a look", Ink.dim)
                ForEach(look) { IssueRow(project: project, takeoff: takeoff, control: control, i: $0) }
            }
        }
    }

    private func heading(_ s: String, _ c: Color) -> some View {
        Text(s).font(.text(12, .semibold)).foregroundStyle(c).padding(.horizontal, 16).padding(.top, 18).padding(.bottom, 4).accessibilityAddTraits(.isHeader)
    }
}

struct IssueRow: View {
    var project: ProjectModel
    var takeoff: Takeoff
    var control: CanvasControl
    var i: Issue
    @State private var over = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button { project.look(i, in: takeoff, control) } label: {
                VStack(alignment: .leading, spacing: 3) {
                    Text(i.title).font(.text(13, .semibold)).foregroundStyle(Ink.white)
                    Text(i.detail).font(.text(12)).foregroundStyle(Ink.dim)
                }
                .fixedSize(horizontal: false, vertical: true).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityHint(i.advice)
            .help(i.need == nil ? i.advice : "\(i.advice) Holds up: \(i.outputs.map(\.title).joined(separator: ", ").lowercased()).")
            Flow(spacing: 6) { buttons }.padding(.top, 3)
        }
        .padding(.horizontal, 16).padding(.vertical, 9)
        .background(over ? Ink.panel : .clear).onHover { over = $0 }
        .overlay(alignment: .leading) { Rectangle().fill(i.need == nil ? .clear : Ink.red).frame(width: 2).padding(.vertical, 11) }
    }

    @ViewBuilder private var buttons: some View {
        switch i.fix {
        case .accept:
            small("Show") { project.look(i, in: takeoff, control) }
            small(i.openings.count == 1 ? "Accept it" : "Accept all \(i.openings.count)") { project.accept(i, in: takeoff) }
        case .height:
            small("Use \(Int(project.rules.usualHeight)) mm") { project.useUsualHeight(i, in: takeoff) }
            small("Show") { project.look(i, in: takeoff, control) }
        case .size:
            if i.finding?.kind == .sizeDiffersFromSchedule {
                small("Use the schedule") { project.chooseSize(i, in: takeoff, scheduled: true) }
                small("Keep as drawn") { project.chooseSize(i, in: takeoff, scheduled: false) }
            } else {
                small("Show") { project.look(i, in: takeoff, control) }
                leave
            }
        case .site:
            small("Order what was measured") { project.chooseSite(i, in: takeoff, measured: true) }
            small("Keep the size") { project.chooseSite(i, in: takeoff, measured: false) }
            small("Show") { project.look(i, in: takeoff, control) }
        case .tag:
            small("Add the door") { project.look(i, in: takeoff, control); project.tool = .addDoor }
            leave
        case .lost:
            if i.spot != nil { small("Add the door") { project.look(i, in: takeoff, control); project.tool = .addDoor } }
            else if let l = project.sheet?.drawing?.list { small("Change the list…") { project.draft = .init(text: l.text, follows: true) } }
            small("Forget \(i.title.hasPrefix("One") ? "it" : "them")") { project.sheets.first { $0.id == i.sheet }?.forgetLost() }
        case .setScale: small("Measure something") { project.look(i, in: takeoff, control) }
        case .sheets:
            small("Order every sheet") { project.coverAll(true) }
            small("Only this one") { project.coverAll(false) }
        case .readSheet:
            if let s = project.sheets.first(where: { $0.id == i.sheet }) {
                if s.state == .waiting { small("Read it") { Task { await project.readAll() } } }
                else if s.state != .reading { small("Read it again") { Task { await project.readAgain(s) } } }
                if project.sheets.count > 1 { small("Leave it out") { project.change("Leave out sheet") { s.isLeftOut = true } } }
            }
        case .workshop:
            if i.id == "workshop" { small("These are mine") { project.setUp(\.rules.confirmed, true, "Confirm workshop numbers") } }
            if project.mode != .order { small("See them") { project.mode = .order } }
        case .terms:
            if i.id == "terms|gst" { small("\(project.setup.terms.gst.description)% is right") { project.setUp(\.terms.gstConfirmed, true, "Confirm GST rate") } }
        case .look:
            if !i.openings.isEmpty || i.spot != nil { small("Show") { project.look(i, in: takeoff, control) } }
            if i.finding != nil, i.need != nil { leave }
        case .timber, .price, .rates: if project.mode != .order { small("Go there") { project.mode = .order } }
        }
    }

    @ViewBuilder private var leave: some View { if let f = i.finding { small("Leave as it is") { project.leave(f) } } }

    private func small(_ s: String, _ a: @escaping () -> Void) -> some View { Button(s, action: a).buttonStyle(LineButton(size: 12)).fixedSize() }
}

/// Lays things out in a row and carries on below when the row is full.
struct Flow: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let r = place(subviews, proposal.width ?? .infinity)
        return CGSize(width: proposal.width.map { min($0, r.width) } ?? r.width, height: r.height)
    }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (s, p) in zip(subviews, place(subviews, b.width).at) { s.place(at: CGPoint(x: b.minX + p.x, y: b.minY + p.y), proposal: .unspecified) }
    }
    private func place(_ all: Subviews, _ width: CGFloat) -> (at: [CGPoint], width: CGFloat, height: CGFloat) {
        var out: [CGPoint] = [], x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0, wide: CGFloat = 0
        for s in all {
            let z = s.sizeThatFits(.unspecified)
            if x > 0, x + z.width > width { x = 0; y += row + spacing; row = 0 }
            out.append(CGPoint(x: x, y: y))
            x += z.width + spacing; row = max(row, z.height); wide = max(wide, x - spacing)
        }
        return (out, wide, y + row)
    }
}
