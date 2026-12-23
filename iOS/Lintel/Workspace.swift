import LintelCore
import SwiftUI

/// An open plan: the drawing, what is left to settle, and the order.
struct Workspace: View {
    var project: ProjectModel
    var control: CanvasControl
    @Environment(PlanShelf.self) private var shelf
    @State private var tab = Tab.plan

    enum Tab: Hashable { case plan, check, order, compare }

    var body: some View {
        let open = project.takeoff.issues.filter { $0.need != nil }.count
        TabView(selection: $tab) {
            PlanPage(project: project, control: control, close: close).tabItem { Label("Plan", systemImage: "square.split.bottomrightquarter") }.tag(Tab.plan)
            CheckPage(project: project, control: control, close: close).tabItem { Label("Check", systemImage: "checklist") }.badge(open).tag(Tab.check)
            OrderPage(project: project, control: control, close: close).tabItem { Label("Order", systemImage: "list.bullet.rectangle") }.tag(Tab.order)
            if Switches.shared.isOn(.compare) { ComparePage(project: project, control: control, close: close).tabItem { Label("Compare", systemImage: "arrow.left.arrow.right") }.tag(Tab.compare) }
        }
        .onChange(of: tab) { _, t in project.mode = t == .order ? .order : t == .compare ? .compare : .plan; if t == .compare { project.refreshComparison() } }
        // A button somewhere in the model may lead to another page.
        .onChange(of: project.mode) { _, m in if m == .order { tab = .order } else if m == .plan, tab == .order || tab == .compare || project.wantsPlan { tab = .plan } }
        .onChange(of: control.serial) { _, _ in tab = tab == .compare ? .compare : .plan }
        .onChange(of: project.tool) { _, t in if t != .select { tab = .plan } }
    }

    private func close() { project.flush(); shelf.note(project); project.close() }
}

extension ProjectModel {
    /// Something on the plan has just been pointed at.
    var wantsPlan: Bool { sheet?.pointed.isEmpty == false }
}

/// The buttons every page of an open plan has.
struct PlanBar: ToolbarContent {
    var project: ProjectModel
    var close: () -> Void
    var body: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) { Button(action: close) { Label("Plans", systemImage: "chevron.left") }.accessibilityIdentifier("close plan") }
        ToolbarItemGroup(placement: .topBarTrailing) {
            let _ = project.saving      // Undo changes whenever something is saved.
            Button { project.undo.undo(); Touch.pick() } label: { Label(project.undo.canUndo ? "Undo \(project.undo.undoActionName)" : "Undo", systemImage: "arrow.uturn.backward") }.disabled(!project.undo.canUndo).accessibilityIdentifier("undo")
            Button { project.undo.redo(); Touch.pick() } label: { Label(project.undo.canRedo ? "Redo \(project.undo.redoActionName)" : "Redo", systemImage: "arrow.uturn.forward") }.disabled(!project.undo.canRedo).accessibilityIdentifier("redo")
        }
    }
}

/// "Saved", or why it isn't. Failing to save is never quiet.
struct SavedMark: View {
    var project: ProjectModel
    var body: some View {
        switch project.saving {
        case .nothing: EmptyView()
        case .waiting: Text("Saving").font(.text(12, .regular, .caption)).foregroundStyle(Ink.dim)
        case .saved: Text("Saved").font(.text(12, .regular, .caption)).foregroundStyle(Ink.dim)
        case .conflict: Text("Changed in two places").font(.text(12, .semibold, .caption)).foregroundStyle(Ink.redText)
        case .failed(let why): Button("Not saved") { project.problem = "Your last changes aren't saved. \(why)" }.font(.text(12, .semibold, .caption)).foregroundStyle(Ink.redText)
        }
    }
}

// MARK: - The plan

struct PlanPage: View {
    var project: ProjectModel
    var control: CanvasControl
    var close: () -> Void
    @Environment(\.horizontalSizeClass) private var width
    @Environment(\.verticalSizeClass) private var height
    @Environment(\.colorScheme) private var scheme
    @AppStorage("plan always on white") private var alwaysPaper = false
    @State private var measured: Measured?
    /// The panel has been pulled up over the plan.
    @State private var isRaised = false
    @Environment(\.dynamicTypeSize) private var letters
    /// Enough for a door's size, its hand and the two answers.
    private var low: CGFloat { letters.isAccessibilitySize ? 440 : 268 }
    @State private var layout = Layout()
    /// How the page stands at this moment. A panel that closes asks only after the phone has been turned, and by then what it was told before is out of date.
    private final class Layout { var isBeside = false }

    /// Beside the plan where there is room, and over its lower part where there isn't.
    private var beside: Bool { width == .regular || height == .compact }

    var body: some View {
        NavigationStack {
            Group {
                if let s = project.sheet {
                    switch s.state {
                    case .ready: ready(s)
                    case .waiting, .reading: Reading()
                    case .failed(let why): ContentUnavailableView { Label("This sheet can't be read", systemImage: "exclamationmark.triangle") } description: { Text(why) } actions: { Button("Try again") { Task { await project.readAgain(s) } }.buttonStyle(LineButton()); Button("Back to your plans", action: close).buttonStyle(LineButton()) }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity).background(Ink.floor)
            .navigationTitle(project.name).navigationBarTitleDisplayMode(.inline)
            .toolbar { PlanBar(project: project, close: close) }
            .toolbar { ToolbarItem(placement: .principal) { VStack(spacing: 0) { Text(project.name).font(.text(16, .semibold, .headline)).foregroundStyle(Ink.white).lineLimit(1); SavedMark(project: project) } } }
        }
        .sheet(item: $measured) { m in MeasureSheet(project: project, m: m).presentationDetents([.medium, .large]) }
    }

    private func ready(_ s: SheetModel) -> some View {
        layout.isBeside = beside
        return HStack(spacing: 0) {
            ZStack(alignment: .top) {
                PlanView(project: project, sheet: s, control: control, paper: alwaysPaper || scheme == .light, covered: !beside && s.selection != nil ? low - 60 : 0) { a, b in measured = Measured(line: Segment(a, b)) }
                    .ignoresSafeArea(edges: .horizontal).accessibilityLabel("Floor plan").accessibilityIdentifier("plan")
                VStack(spacing: 8) {
                    if project.sheets.count > 1 { SheetPicker(project: project) }
                    if project.tool != .select { ToolHint(project: project) } else if let l = s.drawing?.list { ListNote(project: project, list: l) } else { ScaleNote(project: project, sheet: s) }
                }
                .padding(.horizontal, 12).padding(.top, 8)
                VStack { Spacer(); HStack(alignment: .bottom) { Spacer(); tools } }.padding(12)
                if s.isDoorless { NoDoors(project: project, sheet: s) }
            }
            if beside {
                Rectangle().fill(Ink.line).frame(width: 1)
                SidePanel(project: project, sheet: s, control: control).frame(width: width == .regular ? 380 : 320)
            }
        }
        .onChange(of: s.selection) { was, now in if was == nil, now != nil { isRaised = false } }
        .sheet(isPresented: Binding(get: { !beside && s.selection != nil && project.mode == .plan && measured == nil && project.tool == .select }, set: { if !$0, !layout.isBeside { s.selection = nil } })) {
            NavigationStack { DoorPanel(project: project, sheet: s, control: control, brief: !isRaised).toolbar(.hidden, for: .navigationBar) }
                .presentationDetents([.height(low), .large], selection: Binding(get: { isRaised ? .large : .height(low) }, set: { isRaised = $0 == .large })).presentationBackgroundInteraction(.enabled(upThrough: .height(low))).presentationDragIndicator(.visible).presentationContentInteraction(.scrolls)
                .presentationBackground(Ink.panel)
        }
    }

    private var tools: some View {
        VStack(spacing: 0) {
            tool("plus.square", "Add a door", .addDoor)
            tool("ruler", "Measure, or set the scale", .measure)
            Button { control.send(.fit) } label: { Image(systemName: "arrow.up.left.and.arrow.down.right").frame(width: 48, height: 48) }.accessibilityLabel("Fit the sheet")
            Button { alwaysPaper.toggle() } label: { Image(systemName: alwaysPaper ? "sun.max.fill" : "sun.max").frame(width: 48, height: 48) }.accessibilityLabel(alwaysPaper ? "Plan follows the app's colours" : "Plan always on white").opacity(scheme == .dark ? 1 : 0.35).disabled(scheme == .light)
        }
        .font(.system(size: 18, weight: .medium)).foregroundStyle(Ink.white)
        .background(Chamfer(cut: 8).fill(Ink.panel.opacity(0.94))).overlay(Chamfer(cut: 8).strokeBorder(Ink.stroke.opacity(0.6)))
    }

    private func tool(_ icon: String, _ name: String, _ t: ProjectModel.Tool) -> some View {
        let on = project.tool == t
        return Button { project.tool = on ? .select : t; project.sheet?.selection = nil; Touch.pick() } label: { Image(systemName: on ? "xmark" : icon).frame(width: 48, height: 48).background(on ? Ink.red : .clear).foregroundStyle(on ? .black : Ink.white) }
            .accessibilityLabel(on ? "Stop" : name).accessibilityIdentifier(t == .addDoor ? "add door" : "measure")
    }
}

private struct Reading: View {
    @State private var ajar = 0.0
    @Environment(\.accessibilityReduceMotion) private var calm
    var body: some View {
        VStack(spacing: 18) {
            LintelMark(ajar: ajar, beam: Ink.white).frame(width: 72)
            Text("Reading the plan").font(.text(17, .medium)).foregroundStyle(Ink.white)
        }
        .onAppear { if calm { ajar = 1 } else { withAnimation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true)) { ajar = 1 } } }
    }
}

private struct SheetPicker: View {
    var project: ProjectModel
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Array(project.sheets.enumerated()), id: \.element.id) { n, s in
                    Button(s.name) { project.current = n }.buttonStyle(LineButton(active: n == project.current)).lineLimit(1).accessibilityAddTraits(n == project.current ? .isSelected : [])
                }
            }
        }
    }
}

/// How the scale is known. It stays in sight until it can be relied on, because every size depends on it.
private struct ScaleNote: View {
    var project: ProjectModel
    var sheet: SheetModel
    var body: some View {
        if let s = sheet.plan?.scale, !s.isTrusted {
            Button { project.tool = .measure; sheet.selection = nil } label: {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "ruler").foregroundStyle(Ink.redText)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Sizes aren't certain yet").font(.text(15, .semibold, .subheadline)).foregroundStyle(Ink.white)
                        Text(s.explanation).font(.text(13, .regular, .footnote)).foregroundStyle(Ink.body).multilineTextAlignment(.leading).lineLimit(3)
                    }
                    Spacer(minLength: 0)
                }
                .padding(12).background(Chamfer().fill(Ink.panel)).overlay(Chamfer().strokeBorder(Ink.red))
            }
            .buttonStyle(.plain).accessibilityHint("Measures something you know").accessibilityIdentifier("scale note").frame(maxWidth: 460)
        }
    }
}

/// This plan was drawn from a list, which can still be changed.
private struct ListNote: View {
    var project: ProjectModel
    var list: DoorList
    @Environment(PlanShelf.self) private var shelf
    @State private var editing = false
    var body: some View {
        HStack(spacing: 10) {
            Text("Drawn from your list, so that hands and sizes can be checked by eye").font(.text(14, .medium, .footnote)).foregroundStyle(Ink.white).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            Button("Change it") { editing = true }.buttonStyle(LineButton()).accessibilityIdentifier("change list")
        }
        .padding(12).background(Chamfer().fill(Ink.panel)).overlay(Chamfer().strokeBorder(Ink.stroke)).frame(maxWidth: 520)
        .fullScreenCover(isPresented: $editing) { ListEditor(start: list.text, name: project.name) { made in editing = false; if let made { change(made.text, made.name) } } }
    }
    /// Another list is another plan. What was set about the workshop, the prices and the client goes along with it.
    private func change(_ text: String, _ name: String) {
        guard text != list.text, let old = project.url else { return }
        let setup = project.setup
        do {
            let u = try shelf.take(Data(text.utf8), named: "\(name).\(DoorList.fileExtension)")
            project.flush(); project.open(u); project.change("Change the list") { project.replaceSetup(setup) }
            if u != old, let i = shelf.items.first(where: { $0.url == old }) { shelf.remove(i) }
        } catch { project.problem = error.localizedDescription }
    }
}

private struct ToolHint: View {
    var project: ProjectModel
    var body: some View {
        HStack {
            Text(project.tool == .measure ? "Touch one end of something you know the length of, drag to line it up, and let go. Then the other end." : "Touch the hinge jamb, then the other jamb, then the side the door opens to.")
                .font(.text(14, .medium, .footnote)).foregroundStyle(Ink.white).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Button("Stop") { project.tool = .select }.buttonStyle(LineButton())
        }
        .padding(12).background(Chamfer().fill(Ink.panel)).overlay(Chamfer().strokeBorder(Ink.stroke)).frame(maxWidth: 520)
    }
}

private struct NoDoors: View {
    var project: ProjectModel
    var sheet: SheetModel
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("No doors found").font(.display(20, .title3)).foregroundStyle(Ink.white)
            Text(sheet.plan?.scale.source == .unknown ? "Lintel couldn't tell how large this drawing is. Measure something you know, such as a wall, and it will look again." : "Nothing on this sheet looks like a door. You can add doors by hand.").fixedSize(horizontal: false, vertical: true)
            HStack { Button("Measure") { project.tool = .measure }.buttonStyle(LineButton()); Button("Add a door") { project.tool = .addDoor }.buttonStyle(LineButton()) }
        }
        .padding(18).background(Chamfer().fill(Ink.panel)).overlay(Chamfer().strokeBorder(Ink.stroke)).padding(20).frame(maxWidth: 460).frame(maxHeight: .infinity)
    }
}

struct Measured: Identifiable { let id = UUID(); var line: Segment }

/// What was measured, and what it really is. This is where the scale of a sheet gets set.
struct MeasureSheet: View {
    var project: ProjectModel
    var m: Measured
    @State var text = ""
    @FocusState private var typing: Bool
    @Environment(\.dismiss) private var dismiss
    private var value: Double? { Typed.length(text, 50...200_000) }

    var body: some View {
        let plan = project.sheet?.plan, now = plan.map { m.line.length * $0.scale.millimetresPerUnit } ?? 0, known = plan?.scale.source != .unknown
        let trial = value.flatMap { v in plan.flatMap { ScaleTrial($0, length: m.line.length, millimetres: v) } }, agrees = known && value.map { abs($0 / max(now, 1) - 1) < 0.012 } == true
        NavigationStack {
            Form {
                if known { Section { Fact("At the present scale", "\(Int(now.rounded())) mm"); if let s = plan?.scale { Text(s.explanation).font(.text(14, .regular, .footnote)).foregroundStyle(Ink.dim) } } }
                Section {
                    TextField("3600 or 11'-10\"", text: $text).font(.figure(20, .bold)).keyboardType(.numbersAndPunctuation).autocorrectionDisabled().focused($typing).submitLabel(.done).accessibilityIdentifier("real length")
                    if let v = value, let squeezed = plan?.squeeze(along: m.line, millimetres: v) { Text(squeezed).font(.text(14, .regular, .footnote)).foregroundStyle(Ink.redText) }
                    else if let v = value, known { Text(difference(v, now)).font(.text(14, .regular, .footnote)).foregroundStyle(agrees ? Ink.good : Ink.redText) }
                    else if !text.isEmpty, value == nil { Text("Type millimetres, or feet and inches such as 11'-10\".").font(.text(14, .regular, .footnote)).foregroundStyle(Ink.redText) }
                    if let trial, !agrees { TrialRows(trial: trial) }
                } header: { Text("What it really measures") } footer: { Text("Measure the longest thing you are sure of. A wall fixes the scale better than a door.") }
            }
            .scrollContentBackground(.hidden).background(Ink.floor)
            // Above the keyboard, so that what finishes the job is never hidden by it.
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(spacing: 8) {
                    if agrees, plan?.scale.isTrusted == true { Button("It agrees. Keep the scale") { project.sheet?.confirmScale(along: m.line); finish() }.buttonStyle(SolidButton()).accessibilityIdentifier("keep scale") }
                    Button(trial?.doubts.isEmpty == false && !agrees ? "Set it all the same" : agrees && plan?.scale.isTrusted == true ? "Use this measurement instead" : "Set the scale", action: set)
                        .buttonStyle(LineButton(active: !(agrees && plan?.scale.isTrusted == true) && trial?.doubts.isEmpty != false, wide: true)).disabled(value == nil).accessibilityIdentifier("set scale")
                }
                .padding(.horizontal, 16).padding(.vertical, 10).background(Ink.floor)
            }
            .navigationTitle("Measure").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss(); project.tool = .select } } }
        }
        .onAppear { typing = true }
    }

    private func difference(_ v: Double, _ now: Double) -> String {
        let p = (v / max(now, 1) - 1) * 100
        return abs(p) < 0.5 ? "That agrees with the present scale." : "Every size on this sheet will become \(String(format: "%.1f", abs(p)))% \(p > 0 ? "larger" : "smaller")."
    }

    private func set() {
        guard let v = value else { return }
        if let s = Scale.measured(from: m.line.a, to: m.line.b, millimetres: v) { project.sheet?.setScale(s, between: m.line) } else { project.problem = "Those two points are too close together to measure by." }
        finish()
    }
    private func finish() { Touch.done(); project.tool = .select; dismiss() }
}

/// What the doors would become, before anything is changed.
private struct TrialRows: View {
    var trial: ScaleTrial
    var body: some View {
        if let d = trial.doors { Text(Int(d.lowerBound) == Int(d.upperBound) ? "The door would be \(Int(d.lowerBound.rounded())) mm wide." : "Single doors would be \(Int(d.lowerBound.rounded())) to \(Int(d.upperBound.rounded())) mm wide.").font(.text(14, .regular, .footnote)).foregroundStyle(Ink.body) }
        ForEach(trial.doubts, id: \.self) { Label($0, systemImage: "exclamationmark.triangle").font(.text(15, .medium, .subheadline)).foregroundStyle(Ink.redText) }
    }
}
