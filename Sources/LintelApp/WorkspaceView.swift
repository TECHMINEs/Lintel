import LintelCore
import SwiftUI

struct WorkspaceView: View {
    @Bindable var project: ProjectModel
    var control: CanvasControl
    @State private var measured: Measured?

    struct Measured: Identifiable { let id = UUID(); var line: Segment }

    var body: some View {
        VStack(spacing: 0) {
            TopBar(project: project)
            Rule()
            if let sheet = project.sheet {
                switch sheet.state {
                case .waiting, .reading: ReadingView(name: project.name, isPicture: ImageReader.extensions.contains(project.ext))
                case .failed(let why): Trouble(title: "This sheet can't be read", detail: why, action: ("Open another", project.choose))
                case .ready:
                    switch project.mode {
                    case .plan: plan(sheet)
                    case .order: OrderView(project: project, control: control)
                    case .compare: CompareView(project: project, sheet: sheet, control: control)
                    }
                }
            }
        }
        .sheet(item: $measured) { m in
            ScaleSheet(plan: project.sheet?.plan, line: m.line) { mm in
                if let s = Scale.measured(from: m.line.a, to: m.line.b, millimetres: mm) { project.sheet?.setScale(s, between: m.line) } else { project.problem = "Those two points are too close together to measure by." }
                project.tool = .select; control.send(.fit)
            } agree: { project.sheet?.confirmScale(along: m.line); project.tool = .select } cancel: { project.tool = .select }
        }
    }

    private func plan(_ sheet: SheetModel) -> some View {
        HStack(spacing: 0) {
            Sidebar(project: project, sheet: sheet, control: control).frame(width: 288)
            Rule(vertical: true)
            ZStack(alignment: .bottom) {
                PlanCanvas(project: project, sheet: sheet, control: control) { a, b in measured = Measured(line: Segment(a, b)) }
                if sheet.isDoorless, project.tool == .select { doorless(sheet) }
                VStack(spacing: 10) {
                    if project.tool != .select { hint }
                    CanvasBar(project: project, control: control)
                }
                .padding(.bottom, 18)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            Rule(vertical: true)
            Inspector(project: project, sheet: sheet, control: control).frame(width: 312)
        }
    }

    private var hint: some View {
        Text(project.tool == .addDoor ? "Click the hinge side, then the other jamb, then the side it opens to. Esc cancels." : "Click both ends of something you know the length of. Esc cancels.")
            .font(.text(13, .medium)).foregroundStyle(.black).padding(.horizontal, 14).padding(.vertical, 7)
            .background(Chamfer(cut: 7).fill(Ink.white))
    }

    private func blank(_ s: SheetModel) -> Bool { s.drawing.map { $0.strokes.isEmpty && $0.texts.isEmpty } ?? false }

    private func doorless(_ sheet: SheetModel) -> some View {
        VStack(spacing: 12) {
            Text(blank(sheet) ? "This sheet is blank" : "No doors found on this sheet").font(.display(22)).foregroundStyle(Ink.white)
            Text(blank(sheet) ? "It opened, and there is nothing drawn on it. The plan may be on another page, or on a layer that was switched off when the file was made." : sheet.drawing?.isTraced == true ? "This is a picture, and small or blurred ones hide the door swings. Try a sharper scan, at least 100 pixels to a metre, or add the doors by hand." : "If doors are drawn here, the scale may be wrong. Set it by measuring something you know, or add the doors by hand.")
                .multilineTextAlignment(.center).foregroundStyle(Ink.dim).frame(width: 380).fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Set the scale") { project.tool = .measure }.buttonStyle(LineButton())
                Button("Add a door") { project.tool = .addDoor }.buttonStyle(LineButton())
            }
        }
        .padding(28).background(Chamfer(cut: 16).fill(Ink.black.opacity(0.92))).overlay(Chamfer(cut: 16).strokeBorder(Ink.line))
        .frame(maxHeight: .infinity)
    }
}

struct TopBar: View {
    @Bindable var project: ProjectModel

    var body: some View {
        ZStack {
            HStack(spacing: 12) {
                Color.clear.frame(width: 66)
                Button { project.close() } label: { LintelMark().frame(width: 26) }.buttonStyle(.plain).help("Close this plan").accessibilityLabel("Close this plan")
                VStack(alignment: .leading, spacing: 0) {
                    Text(project.name).font(.display(15, .semibold)).foregroundStyle(Ink.white).lineLimit(1)
                    if let s = project.sheet, s.state == .ready { ScaleLine(project: project, sheet: s) }
                }
                if project.sheets.count > 1 {
                    Picker("Sheet", selection: $project.current) {
                        ForEach(Array(project.sheets.enumerated()), id: \.offset) { i, s in Text(verbatim: "\(i + 1). \(s.name)").tag(i) }
                    }
                    .labelsHidden().fixedSize()
                }
                Spacer()
                SavingMark(project: project)
                ExportMenu(project: project)
                Button("Open") { project.choose() }.buttonStyle(LineButton())
            }
            ModeSwitch(mode: $project.mode, waiting: project.takeoff.blocking(.order).count)
        }
        .padding(.horizontal, 14).frame(height: 54).background(Ink.floor)
        .background(WindowDrag())
    }

    struct ScaleLine: View {
        var project: ProjectModel
        var sheet: SheetModel
        @State private var over = false
        var body: some View {
            if let scale = sheet.plan?.scale {
                Button { project.mode = .plan; project.tool = .measure } label: {
                    HStack(spacing: 5) {
                        Rectangle().fill(scale.isTrusted ? Ink.good : Ink.red).frame(width: 6, height: 6)
                        Text([scale.ratio(paperUnit: sheet.drawing?.paperUnit), scale.explanation].compactMap { $0 }.joined(separator: ". ")).font(.text(11)).foregroundStyle(over ? Ink.white : scale.isTrusted ? Ink.dim : Ink.red).lineLimit(1)
                    }
                }
                .buttonStyle(.plain).onHover { over = $0 }.help("Click to set the scale by measuring something on the plan")
            }
        }
    }
}

/// Says nothing while all is well. When work can't be saved it says so, and stays until it can.
struct SavingMark: View {
    var project: ProjectModel
    var body: some View {
        switch project.saving {
        case .failed(let why):
            HStack(spacing: 8) {
                Rectangle().fill(Ink.red).frame(width: 7, height: 7)
                Text("Not saved").font(.text(12, .semibold)).foregroundStyle(Ink.white)
                Button("Try again") { project.flush() }.buttonStyle(LineButton(size: 12))
                Button("Save a copy…") { project.saveAs() }.buttonStyle(LineButton(size: 12))
            }
            .help(why).accessibilityElement(children: .contain)
        case .conflict: Text("Changed somewhere else").font(.text(12, .semibold)).foregroundStyle(Ink.red)
        case .nothing, .waiting, .saved: EmptyView()
        }
    }
}

/// Lets the bar move the window, as a title bar would.
struct WindowDrag: NSViewRepresentable {
    final class Bar: NSView { override var mouseDownCanMoveWindow: Bool { true } }
    func makeNSView(context: Context) -> Bar { Bar() }
    func updateNSView(_ v: Bar, context: Context) {}
}

struct ModeSwitch: View {
    @Binding var mode: ProjectModel.Mode
    var waiting: Int
    @Namespace private var space

    var body: some View {
        HStack(spacing: 0) {
            ForEach(ProjectModel.Mode.allCases) { m in
                Button { withAnimation(.timingCurve(0.2, 0.7, 0.2, 1, duration: 0.28)) { mode = m } } label: {
                    Text(m.title).font(.display(14, .semibold)).foregroundStyle(mode == m ? .black : Ink.body)
                        .frame(width: 98, height: 30)
                        .background { if mode == m { Chamfer(cut: 7).fill(Ink.red).matchedGeometryEffect(id: "on", in: space) } }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(mode == m ? .isSelected : [])
            }
        }
        .padding(3).overlay(Chamfer(cut: 9).strokeBorder(Ink.line)).fixedSize()
    }
}

struct ExportMenu: View {
    var project: ProjectModel
    @State private var shown = false

    var body: some View {
        Button { shown.toggle() } label: { Label("Export", systemImage: "square.and.arrow.up") }
            .buttonStyle(LineButton(active: shown))
            .disabled(project.sheet?.state != .ready)
            .popover(isPresented: $shown, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(ProjectModel.Export.allCases) { e in Row(e: e, status: e == .marked ? nil : (project.takeoff.isFinal(e.output), project.takeoff.blocking(e.output).count)) { shown = false; project.export(e) } }
                    Rule().padding(.vertical, 6)
                    Button("Export everything to a folder…") { shown = false; project.exportAll() }.buttonStyle(LineButton()).frame(maxWidth: .infinity).padding(.bottom, 4)
                }
                .padding(8).frame(width: 372).background(Ink.panel)
            }
    }

    private struct Row: View {
        var e: ProjectModel.Export
        var status: (final: Bool, open: Int)?
        var action: () -> Void
        @State private var over = false
        var body: some View {
            Button(action: action) {
                HStack(spacing: 12) {
                    Image(systemName: e.icon).font(.system(size: 16)).foregroundStyle(over ? Ink.red : Ink.dim).frame(width: 24)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(e.title).font(.text(13, .semibold)).foregroundStyle(Ink.white)
                        Text(e.detail).font(.text(12)).foregroundStyle(Ink.dim)
                    }
                    Spacer()
                    if let status { Text(status.final ? "Ready" : "Draft, \(status.open)").font(.text(11, .medium)).foregroundStyle(status.final ? Ink.good : Ink.red).help(status.final ? "Nothing left to settle" : "\(status.open) things to settle first. A draft says so on every page.") }
                }
                .padding(9).background(over ? Ink.raised : .clear).contentShape(Rectangle())
            }
            .buttonStyle(.plain).onHover { over = $0 }
        }
    }
}

struct CanvasBar: View {
    @Bindable var project: ProjectModel
    var control: CanvasControl

    var body: some View {
        HStack(spacing: 0) {
            ToolButton(icon: "minus", help: "Zoom out") { control.send(.zoom(1 / 1.4)) }
            Button { control.send(.fit) } label: { Text("\(control.zoomPercent)%").font(.figure(12)).foregroundStyle(Ink.body).frame(width: 54, height: 30).contentShape(Rectangle()) }
                .buttonStyle(.plain).help("Fit the sheet (F)")
            ToolButton(icon: "plus", help: "Zoom in") { control.send(.zoom(1.4)) }
            Rule(vertical: true).frame(height: 18).padding(.horizontal, 6)
            ToolButton(icon: project.paper ? "moon" : "sun.max", help: project.paper ? "Dark sheet (P)" : "White sheet (P)") { project.paper.toggle() }
            if !project.isListed {
                ToolButton(icon: "ruler", help: "Set the scale (M)", active: project.tool == .measure) { project.tool = project.tool == .measure ? .select : .measure }
                ToolButton(icon: "door.left.hand.open", help: "Add a door (N)", active: project.tool == .addDoor) { project.tool = project.tool == .addDoor ? .select : .addDoor }
            }
        }
        .padding(4).background(Chamfer(cut: 9).fill(Ink.panel.opacity(0.96))).overlay(Chamfer(cut: 9).strokeBorder(Ink.line))
    }
}

struct ScaleSheet: View {
    var plan: Plan?
    /// What was measured, in units of the drawing.
    var line: Segment
    private var length: Double { line.length }
    var apply: (Double) -> Void
    var agree: () -> Void
    var cancel: () -> Void
    @State private var text = ""
    @FocusState private var focused: Bool
    @Environment(\.dismiss) private var dismiss

    private var value: Double? { Dimension.parse(text).map { $0.millimetres(assuming: .millimetres) }.flatMap { $0 >= 50 ? $0 : nil } }
    /// What it measures at the present scale, once there is one.
    private var now: Double? { plan.flatMap { $0.scale.source == .unknown ? nil : length * $0.scale.millimetresPerUnit } }

    var body: some View {
        let trial = value.flatMap { v in plan.flatMap { ScaleTrial($0, length: length, millimetres: v) } }, agrees = plan?.scale.isTrusted == true && value.flatMap { v in now.map { abs(v / max($0, 1) - 1) < 0.012 } } == true
        VStack(alignment: .leading, spacing: 14) {
            Text("How long is that?").font(.display(24)).foregroundStyle(Ink.white)
            Text("Type the real length of the line you drew. Millimetres, or feet and inches such as 9'-6\".").foregroundStyle(Ink.dim).fixedSize(horizontal: false, vertical: true)
            TextField("", text: $text, prompt: Text("900 or 3'-0\"").foregroundStyle(Ink.stroke))
                .textFieldStyle(.plain).font(.figure(24)).foregroundStyle(Ink.white).focused($focused)
                .padding(12).background(Ink.black).overlay(Rectangle().strokeBorder(focused ? Ink.red : Ink.line)).accessibilityLabel("Real length")
            VStack(alignment: .leading, spacing: 6) {
                Text(value.map { "That is \(Int($0)) mm, or \(Dimension.feetText($0))." } ?? now.map { "It measures \(Int($0.rounded())) mm at the present scale." } ?? " ").foregroundStyle(Ink.dim)
                if agrees { Text("That agrees with the present scale.").foregroundStyle(Ink.good) }
                else if let v = value, let squeezed = plan?.squeeze(along: line, millimetres: v) { Text(squeezed).foregroundStyle(Ink.red).fixedSize(horizontal: false, vertical: true) }
                else if let trial {
                    if let d = trial.doors { Text("Single doors would be \(Int(d.lowerBound.rounded())) to \(Int(d.upperBound.rounded())) mm wide.").foregroundStyle(Ink.body) }
                    ForEach(trial.doubts, id: \.self) { Text($0).foregroundStyle(Ink.red) }
                }
            }
            .font(.text(12)).fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("Cancel") { cancel(); dismiss() }.buttonStyle(LineButton()).keyboardShortcut(.cancelAction)
                if agrees {
                    Button("Use this instead") { if let value { apply(value); dismiss() } }.buttonStyle(LineButton())
                    Button("Keep the scale") { agree(); dismiss() }.buttonStyle(SolidButton()).keyboardShortcut(.defaultAction)
                } else { Button(trial?.doubts.isEmpty == false ? "Set it all the same" : "Set the scale") { if let value { apply(value); dismiss() } }.buttonStyle(SolidButton()).keyboardShortcut(.defaultAction).disabled(value == nil) }
            }
        }
        .padding(26).frame(width: 470).background(Ink.panel).font(.text(13)).onAppear { focused = true }
    }
}

struct ReadingView: View {
    var name: String
    var isPicture = false
    @State private var on = false
    @State private var slow = false
    @Environment(\.accessibilityReduceMotion) private var calm
    var body: some View {
        VStack(spacing: 18) {
            LintelMark(ajar: on ? 1 : 0).frame(width: 84)
                .onAppear { if !calm { withAnimation(.easeInOut(duration: 0.7).repeatForever(autoreverses: true)) { on = true } } else { on = true } }
            Text("Reading \(name)").font(.display(18, .semibold)).foregroundStyle(Ink.white)
            Text(slow ? "The first picture takes up to half a minute while macOS gets text recognition ready. Later ones take a second or two." : " ")
                .foregroundStyle(Ink.dim).multilineTextAlignment(.center).frame(width: 380, height: 40, alignment: .top)
                .task { if isPicture { try? await Task.sleep(for: .seconds(4)); slow = true } }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct Trouble: View {
    var title: String
    var detail: String
    var action: (String, () -> Void)?
    var body: some View {
        VStack(spacing: 14) {
            Text(title).font(.display(26)).foregroundStyle(Ink.white)
            Text(detail).foregroundStyle(Ink.dim).multilineTextAlignment(.center).frame(maxWidth: 440).fixedSize(horizontal: false, vertical: true)
            if let action { Button(action.0, action: action.1).buttonStyle(SolidButton()).padding(.top, 8) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
