import LintelCore
import SwiftUI

/// Everything still to settle, most serious first, each with the buttons that settle it.
struct CheckPage: View {
    var project: ProjectModel
    var control: CanvasControl
    var close: () -> Void
    @State private var checking = false
    @Environment(\.horizontalSizeClass) private var width

    var body: some View {
        let t = project.takeoff, open = t.issues.filter { $0.need != nil }, look = t.issues.filter { $0.need == nil }
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    summary(t)
                    if !open.isEmpty { heading("Before anything is final"); ForEach(open) { IssueCard(project: project, takeoff: t, control: control, i: $0) } }
                    if !look.isEmpty { heading("Worth a look"); ForEach(look) { IssueCard(project: project, takeoff: t, control: control, i: $0) } }
                    if open.isEmpty, look.isEmpty, t.quantity > 0 { Label("Nothing left to settle.", systemImage: "checkmark").font(.text(17, .medium)).foregroundStyle(Ink.good) }
                }
                .padding(18).frame(maxWidth: 760).frame(maxWidth: .infinity)
            }
            .background(Ink.floor).navigationTitle("Check").toolbar { PlanBar(project: project, close: close) }
        }
        .fullScreenCover(isPresented: $checking) { CheckSheet(project: project, roomy: width == .regular) { odd in checking = false; if let first = odd.first { project.look(atDoor: first, control) } } }
    }

    private func summary(_ t: Takeoff) -> some View {
        let live = t.openings.filter(\.isOrdered), left = live.filter { !$0.isAccepted }
        return VStack(alignment: .leading, spacing: 10) {
            Text(t.quantity == 0 ? t.emptiness : "\(live.count - left.count) of \(live.count) doors checked by you").font(.display(22)).foregroundStyle(Ink.white).fixedSize(horizontal: false, vertical: true)
            if t.quantity > 0 { ProgressView(value: Double(live.count - left.count), total: Double(max(1, live.count))).tint(Ink.red) }
            if !left.isEmpty {
                Flow {
                    Button("Check them side by side") { checking = true }.buttonStyle(LineButton(active: true)).accessibilityIdentifier("check side by side")
                    Button("One by one") { next(left) }.buttonStyle(LineButton()).accessibilityIdentifier("check one by one")
                    Button("Accept all \(left.count)") { project.acceptAll() ; Touch.done() }.buttonStyle(LineButton()).accessibilityIdentifier("accept all")
                }
                Text("Accepting them all takes the drawing at its word. Doubtful ones stay out until you look at them.").font(.text(14, .regular, .footnote)).foregroundStyle(Ink.dim)
            }
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading).background(Chamfer().fill(Ink.panel)).overlay(Chamfer().strokeBorder(Ink.line))
    }
    private func next(_ left: [Opening]) {
        guard let o = left.first else { return }
        let at = project.takeoff.locate(o.id)
        project.current = project.sheets.firstIndex { $0.id == at.sheet } ?? project.current
        project.sheet?.selection = at.door
        control.send(.show(at.door))
    }
    private func heading(_ s: String) -> some View { Text(s).font(.display(18, .headline)).foregroundStyle(Ink.white).padding(.top, 10).accessibilityAddTraits(.isHeader) }
}

extension ProjectModel {
    /// Accepts every door on the order that isn't in doubt, on every sheet the order covers, as one change.
    func acceptAll() {
        let left = Dictionary(grouping: takeoff.openings.filter { $0.isOrdered && !$0.isAccepted && !$0.isUnsure }.map { takeoff.locate($0.id) }, by: \.sheet), n = left.values.map(\.count).reduce(0, +)
        guard n > 0 else { return }
        change("Accept \(n) door\(n == 1 ? "" : "s")") { for (id, list) in left { sheets.first { $0.id == id }?.quietly(list.map(\.door)) { $0.review = .accepted } } }
    }
}

struct IssueCard: View {
    var project: ProjectModel
    var takeoff: Takeoff
    var control: CanvasControl
    var i: Issue

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(i.title).font(.text(17, .semibold)).foregroundStyle(Ink.white)
            Text(i.detail).font(.text(15, .regular, .subheadline)).foregroundStyle(Ink.body)
            if i.need != nil, !i.outputs.isEmpty { Text("Holds up: \(i.outputs.map { $0.title.lowercased() }.joined(separator: ", "))").font(.text(13, .regular, .footnote)).foregroundStyle(Ink.dim) }
            Flow { buttons }.padding(.top, 2)
        }
        .fixedSize(horizontal: false, vertical: true).padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .background(Ink.panel).overlay(alignment: .leading) { Rectangle().fill(i.need == nil ? Ink.stroke : Ink.red).frame(width: 4) }.overlay(Rectangle().strokeBorder(Ink.line))
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder private var buttons: some View {
        switch i.fix {
        case .accept:
            show
            small(i.openings.count == 1 ? "Accept it" : "Accept all \(i.openings.count)") { project.accept(i, in: takeoff); Touch.done() }
        case .height:
            small("Use \(Int(project.rules.usualHeight)) mm") { project.useUsualHeight(i, in: takeoff) }
            show
        case .size:
            if i.finding?.kind == .sizeDiffersFromSchedule {
                small("Use the schedule") { project.chooseSize(i, in: takeoff, scheduled: true) }
                small("Keep as drawn") { project.chooseSize(i, in: takeoff, scheduled: false) }
            } else { show; leave }
        case .site:
            small("Order what was measured") { project.chooseSite(i, in: takeoff, measured: true) }
            small("Keep the size") { project.chooseSite(i, in: takeoff, measured: false) }
            small("Show") { project.look(i, in: takeoff, control) }
        case .tag:
            small("Add the door") { project.look(i, in: takeoff, control); project.tool = .addDoor }
            leave
        case .lost:
            if i.spot != nil { small("Add the door") { project.look(i, in: takeoff, control); project.tool = .addDoor } }
            small("Forget \(i.title.hasPrefix("One") ? "it" : "them")") { project.sheets.first { $0.id == i.sheet }?.forgetLost(); Touch.pick() }
        case .setScale: small("Measure something") { project.look(i, in: takeoff, control) }
        case .sheets:
            Button("Order every sheet") { project.coverAll(true) }.buttonStyle(LineButton(active: true)).accessibilityIdentifier("every sheet")
            small("Only this one") { project.coverAll(false) }
        case .readSheet:
            if let s = project.sheets.first(where: { $0.id == i.sheet }) {
                if s.state == .waiting { small("Read it") { Task { await project.readAll() } } }
                else if s.state != .reading { small("Read it again") { Task { await project.readAgain(s) } } }
                if project.sheets.count > 1 { small("Leave it out") { project.change("Leave out sheet") { s.isLeftOut = true } } }
            }
        case .workshop:
            if i.id == "workshop" { small("These are mine") { project.setUp(\.rules.confirmed, true, "Confirm workshop numbers") } }
            NavigationLink("See them") { WorkshopPage(project: project) }.buttonStyle(LineButton())
        case .terms:
            if i.id == "terms|gst" { small("\(project.setup.terms.gst.description)% is right") { project.setUp(\.terms.gstConfirmed, true, "Confirm GST rate") } }
            NavigationLink("Quotation details") { TermsPage(project: project) }.buttonStyle(LineButton())
        case .look:
            if !i.openings.isEmpty || i.spot != nil { show }
            if i.finding != nil, i.need != nil { leave }
        case .timber, .rates: NavigationLink("Workshop and rates") { WorkshopPage(project: project) }.buttonStyle(LineButton())
        case .price(let line): if let l = takeoff.order.lines.first(where: { $0.id == line }) { NavigationLink("Set the price") { PricePage(project: project, l: l) }.buttonStyle(LineButton()) }
        }
    }
    private var show: some View { small("Show") { project.look(i, in: takeoff, control) } }
    @ViewBuilder private var leave: some View { if let f = i.finding { small("Leave as it is") { project.leave(f) } } }
    private func small(_ s: String, _ a: @escaping () -> Void) -> some View { Button(s, action: a).buttonStyle(LineButton()) }
}

/// This issue of a sheet against an earlier one.
struct ComparePage: View {
    var project: ProjectModel
    var control: CanvasControl
    var close: () -> Void
    @Environment(\.colorScheme) private var scheme
    @State private var choosing = false

    var body: some View {
        NavigationStack {
            Group {
                if project.others.isEmpty { empty }
                else if let c = project.changes, let s = project.sheet, s.state == .ready { result(c, s) }
                else { ProgressView("Reading the other issue") }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity).background(Ink.floor).navigationTitle("Compare").navigationBarTitleDisplayMode(.inline).toolbar { PlanBar(project: project, close: close) }
        }
        .fileImporter(isPresented: $choosing, allowedContentTypes: PlanShelf.kinds) { r in
            if case .success(let u) = r { let ok = u.startAccessingSecurityScopedResource(); project.compare(with: u); if ok { u.stopAccessingSecurityScopedResource() } }
        }
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("See what changed between two issues").font(.display(22)).foregroundStyle(Ink.white)
            Text("Choose the earlier issue, one sheet or the whole set. Lintel lines the two up and lists every door that was added, removed, moved, resized or hung the other way, and what that does to the order.").fixedSize(horizontal: false, vertical: true)
            Button("Choose the earlier issue") { choosing = true }.buttonStyle(SolidButton())
            if project.name.hasPrefix("Sample flat"), let u = Bundle.main.url(forResource: "Sample flat, earlier issue", withExtension: "pdf") { Button("Use the sample's earlier issue") { project.compare(with: u) }.buttonStyle(LineButton(wide: true)).accessibilityIdentifier("sample earlier") }
        }
        .padding(22).frame(maxWidth: 520)
    }

    private func result(_ c: SetComparison, _ s: SheetModel) -> some View {
        GeometryReader { g in
            let wide = g.size.width > 700, layout = wide ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
            layout {
                PlanView(project: project, sheet: s, control: control, paper: scheme == .light) { _, _ in }.frame(height: wide ? nil : g.size.height * 0.42)
                List {
                    Section {
                        Text(c.changes == 0 ? "Nothing about the doors has changed." : "\(c.changes) change\(c.changes == 1 ? "" : "s")\(c.sheets.count > 1 ? " on \(c.sheets.count { $0.comparison?.changes.isEmpty == false }) of \(c.sheets.count) sheets" : ""), \(c.unchanged) door\(c.unchanged == 1 ? "" : "s") as before").font(.text(17, .semibold)).foregroundStyle(Ink.white).accessibilityIdentifier("changes")
                        Text("Against \(project.otherName ?? "the other issue"). Dashes show where a door used to be.").font(.text(14, .regular, .footnote)).foregroundStyle(Ink.dim)
                        ShareLink(item: project.changesInWords) { Label("Send this list", systemImage: "square.and.arrow.up") }.accessibilityIdentifier("send changes")
                        Button("Choose another") { choosing = true }
                    }
                    if !project.orderChanges.isEmpty { OrderChanges(project: project) }
                    ForEach(c.sheets) { x in SheetChanges(project: project, x: x, titled: c.sheets.count > 1, control: control) }
                }
                .scrollContentBackground(.hidden).frame(width: wide ? 360 : nil)
            }
        }
    }
}

/// What the new issue does to the numbers a workshop works from.
private struct OrderChanges: View {
    var project: ProjectModel
    var body: some View {
        Section("What it does to the order") {
            ForEach(project.orderChanges) { c in
                HStack(alignment: .top, spacing: 12) {
                    TagChip(text: c.line.tag ?? "No tag")
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(c.line.kind.title) \(c.line.sizeText)").font(.text(16, .semibold)).foregroundStyle(Ink.white)
                        Text(c.words(project.setup.hands)).font(.text(14, .regular, .footnote)).foregroundStyle(Ink.body).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}

private struct SheetChanges: View {
    var project: ProjectModel
    var x: SetComparison.Sheet
    var titled: Bool
    var control: CanvasControl
    var body: some View {
        Section {
            if x.before == nil { Text("A new sheet. Everything on it is new.").foregroundStyle(Ink.redText) }
            else if x.after == nil { Text("No longer in the set.").foregroundStyle(Ink.redText) }
            else if x.comparison?.changes.isEmpty == true { Text("No change").foregroundStyle(Ink.dim) }
            ForEach(x.comparison?.changes ?? []) { c in
                Button { project.look(at: c, on: x, control) } label: {
                    HStack(alignment: .top, spacing: 12) {
                        TagChip(text: c.title)
                        VStack(alignment: .leading, spacing: 2) { Text(c.kind.title).font(.text(16, .semibold)).foregroundStyle(Ink.white); Text(c.detail).font(.text(14, .regular, .footnote)).foregroundStyle(Ink.dim).fixedSize(horizontal: false, vertical: true) }
                    }
                }
            }
        } header: { if titled { Text(x.name) } }
    }
}
