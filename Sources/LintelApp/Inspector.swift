import LintelCore
import SwiftUI

struct Inspector: View {
    var project: ProjectModel
    var sheet: SheetModel
    var control: CanvasControl

    var body: some View {
        ScrollView {
            if let o = sheet.selected { DoorCard(project: project, sheet: sheet, o: o, control: control).id(o.id) }
            else { SheetSummary(project: project, sheet: sheet) }
        }
        .background(Ink.floor)
    }
}

/// Shown when no door is picked: the sheet in numbers.
struct SheetSummary: View {
    var project: ProjectModel
    var sheet: SheetModel

    private var live: [Opening] { sheet.openings.filter(\.isOrdered) }

    var body: some View {
        let clockwise = live.filter { $0.closing == .clockwise }.count, anti = live.filter { $0.closing == .anticlockwise }.count
        let checked = live.filter { $0.review == .accepted }.count
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("\(live.count)").font(.display(74)).foregroundStyle(Ink.white).contentTransition(.numericText())
                Text(live.count == 1 ? "door" : "doors").font(.display(22, .semibold)).foregroundStyle(Ink.dim)
            }
            let doubtful = sheet.openings.filter(\.isUnsure)
            if !doubtful.isEmpty {
                Button("\(doubtful.count) more might be a door") { sheet.selection = doubtful.first?.id }.buttonStyle(LineButton(tint: Ink.red)).padding(.bottom, 10)
            }
            Text("Read in \(sheet.readTime < 1 ? "\(Int((sheet.readTime * 1000).rounded())) ms" : String(format: "%.1f s", sheet.readTime)) from \((sheet.drawing?.strokes.count ?? 0).formatted()) lines and arcs.")
                .foregroundStyle(Ink.dim).padding(.top, -4)

            if clockwise + anti > 0 {
                SectionTitle("Which way they hang").padding(.top, 30).padding(.bottom, 12)
                HStack(spacing: 0) {
                    hand(.clockwise, clockwise)
                    Rule(vertical: true).frame(height: 84)
                    hand(.anticlockwise, anti)
                }
            }
            SectionTitle("Widths").padding(.top, 30).padding(.bottom, 10)
            WidthBars(openings: live)

            SectionTitle("Checked by you").padding(.top, 30).padding(.bottom, 10)
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Rectangle().fill(Ink.raised)
                    Rectangle().fill(checked == live.count && checked > 0 ? Ink.good : Ink.red).frame(width: live.isEmpty ? 0 : g.size.width * Double(checked) / Double(live.count))
                }
            }.frame(height: 6)
            Text(checked == live.count && checked > 0 ? "All \(checked) doors checked" : "\(checked) of \(live.count). Pick a door, then press A to accept it or X to reject it.")
                .foregroundStyle(Ink.dim).padding(.top, 8).fixedSize(horizontal: false, vertical: true)
            if checked < live.count {
                Button("Check the next door") { sheet.selection = live.first { $0.review == .pending }?.id }.buttonStyle(LineButton()).padding(.top, 12)
            }
        }
        .padding(20).frame(maxWidth: .infinity, alignment: .leading)
    }

    private func hand(_ c: Closing, _ n: Int) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .bottom, spacing: 10) {
                SwingGlyph(kind: .single, closing: c).frame(width: 50, height: 46)
                Text(verbatim: "\(n)").font(.display(32)).foregroundStyle(Ink.white)
            }
            Text(project.naming.label(c)).font(.text(12)).foregroundStyle(Ink.dim).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(.leading, c == .anticlockwise ? 12 : 0)
        .help(HandNaming.plain(c))
    }
}

struct WidthBars: View {
    var openings: [Opening]
    var body: some View {
        let sizes = Dictionary(grouping: openings) { Int(($0.width / 25).rounded()) * 25 }.map { ($0.key, $0.value.count) }.sorted { $0.0 < $1.0 }
        let most = Double(sizes.map(\.1).max() ?? 1)
        VStack(spacing: 7) {
            ForEach(sizes.prefix(9), id: \.0) { w, n in
                HStack(spacing: 10) {
                    Text(verbatim: "\(w)").font(.figure(12)).foregroundStyle(Ink.body).frame(width: 40, alignment: .trailing)
                    GeometryReader { g in Rectangle().fill(Ink.red).frame(width: max(3, g.size.width * Double(n) / most)) }.frame(height: 10)
                    Text("\(n)").font(.figure(12, .medium)).foregroundStyle(Ink.white).frame(width: 22, alignment: .leading)
                }
                .accessibilityElement().accessibilityLabel("\(n) doors \(w) millimetres wide")
            }
        }
    }
}

struct DoorCard: View {
    var project: ProjectModel
    var sheet: SheetModel
    var o: Opening
    var control: CanvasControl
    @State private var open = 0.0
    @Environment(\.accessibilityReduceMotion) private var calm

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center) {
                if let t = o.tag { TagChip(text: t, filled: true, size: 15) }
                Text(o.door.kind.title).font(.display(18, .semibold)).foregroundStyle(Ink.white)
                Spacer()
                ToolButton(icon: "chevron.left", help: "Previous door") { sheet.step(-1) }
                ToolButton(icon: "chevron.right", help: "Next door") { sheet.step(1) }
            }
            ZStack {
                PlanGrid().clipped()
                SwingGlyph(kind: o.door.kind, closing: o.closing, doubleAction: o.door.doubleAction, open: open, wall: Ink.white).frame(width: 168, height: 156)
            }
            .frame(height: 188).overlay(Rectangle().strokeBorder(Ink.line)).padding(.top, 14)
            .onTapGesture { swing() }.help("Click to swing it")

            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(verbatim: "\(Int(o.width.rounded()))").font(.display(40)).foregroundStyle(Ink.white)
                Text("mm").font(.text(14)).foregroundStyle(Ink.dim)
                Spacer()
                Text(Dimension.feetText(o.width)).font(.figure(15)).foregroundStyle(Ink.dim)
            }
            .padding(.top, 12)

            if let c = o.closing {
                Text(HandNaming.plain(c)).font(.text(13, .medium)).foregroundStyle(Ink.body).padding(.top, 2)
                HStack(spacing: 6) {
                    ForEach(HandNaming.allCases) { n in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(n.title).font(.text(10)).foregroundStyle(Ink.dim)
                            Text(n == .indian ? "\(c.symbol)" : n.label(c)).font(.figure(13, .bold)).foregroundStyle(project.naming == n ? Ink.red : Ink.white)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading).padding(8).background(Ink.panel).overlay(Rectangle().strokeBorder(project.naming == n ? Ink.red : Ink.line))
                    }
                }
                .padding(.top, 10)
            } else {
                Text(o.door.kind == .lift ? "Lift doors come with the lift, so this one stays off the order." : o.door.doubleAction ? "It swings both ways, so it has no hand." : "This kind of door has no hand.").foregroundStyle(Ink.dim).padding(.top, 2).fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 8) {
                Button { sheet.review(o.id, .accepted) } label: { Label(o.review == .accepted ? "Accepted" : "Accept", systemImage: "checkmark").frame(maxWidth: .infinity) }.buttonStyle(LineButton(active: o.review == .accepted, tint: Ink.white))
                Button { sheet.review(o.id, .rejected) } label: { Label(o.review == .rejected ? "Rejected" : "Not a door", systemImage: "xmark").frame(maxWidth: .infinity) }.buttonStyle(LineButton(active: o.review == .rejected, tint: Ink.red))
            }
            .padding(.top, 14)

            Rule().padding(.vertical, 18)
            VStack(spacing: 9) {
                Field(name: "Tag", value: o.tag ?? "", prompt: "none") { v in sheet.edit(o.id, "Change tag") { $0.tag = v.isEmpty ? nil : TagReader.name(v) ?? v.uppercased() } }
                Field(name: "Width", value: "\(Int(o.width.rounded()))", prompt: "mm", bad: { number($0, 300...8000) == nil }) { v in
                    let n = number(v, 300...8000)
                    sheet.edit(o.id, "Change width") { $0.widthOverride = n.flatMap { abs($0 - o.drawnWidth) < 0.5 ? nil : $0 } }
                }
                if o.widthOverride != nil { Text("Drawn at \(Int(o.drawnWidth)) mm").font(.text(11)).foregroundStyle(Ink.dim).frame(maxWidth: .infinity, alignment: .trailing) }
                Field(name: "Height", value: o.height.map { "\(Int($0.rounded()))" } ?? "", prompt: "usual, \(Int(project.rules.usualHeight))", bad: { !$0.isEmpty && number($0, 1200...6000) == nil }) { v in
                    sheet.edit(o.id, "Change height") { $0.height = number(v, 1200...6000) }
                }
                Line(name: "Opens into", value: o.into ?? "not named")
                Line(name: "From", value: o.from ?? "not named")
            }
            if o.door.kind == .single {
                HStack(spacing: 8) {
                    Button("Swap hinge side") { flip(hinge: true) }.buttonStyle(LineButton())
                    Button("Open other way") { flip(hinge: false) }.buttonStyle(LineButton())
                }.padding(.top, 14)
            }

            Rule().padding(.vertical, 18)
            HStack {
                SectionTitle("Why it's a door")
                Spacer()
                Text(verbatim: "\(Int(o.door.confidence * 100))% sure").font(.figure(12, .medium)).foregroundStyle(o.isUnsure ? Ink.red : Ink.dim)
            }
            VStack(alignment: .leading, spacing: 6) {
                ForEach(o.door.evidence, id: \.self) { e in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Image(systemName: e.supports ? "plus" : "minus").font(.system(size: 9, weight: .bold)).foregroundStyle(e.supports ? Ink.white : Ink.red).accessibilityLabel(e.supports ? "For" : "Against")
                        Text(e.text).foregroundStyle(Ink.dim)
                    }
                }
            }
            .padding(.top, 10)
            let issues = sheet.findings.filter { $0.openings.contains(o.id) && $0.kind != .unsure }
            if !issues.isEmpty {
                Rule().padding(.vertical, 18)
                SectionTitle("To settle").padding(.bottom, 8)
                ForEach(issues) { f in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(f.title).font(.text(13, .semibold)).foregroundStyle(f.weight == .wrong ? Ink.red : Ink.white)
                        Text(f.detail).font(.text(12)).foregroundStyle(Ink.dim)
                    }.fixedSize(horizontal: false, vertical: true).padding(.bottom, 9)
                }
            }
        }
        .padding(20)
        .onAppear { if calm { open = 1 } else { withAnimation(.timingCurve(0.2, 0.7, 0.2, 1, duration: 0.8).delay(0.08)) { open = 1 } } }
    }

    private func swing() {
        guard !calm else { return }
        withAnimation(.easeInOut(duration: 0.45)) { open = 0 } completion: { withAnimation(.timingCurve(0.2, 0.7, 0.2, 1, duration: 0.7)) { open = 1 } }
    }

    private func number(_ s: String, _ range: ClosedRange<Double>) -> Double? {
        Dimension.parse(s).map { $0.millimetres(assuming: .millimetres) }.flatMap { range.contains($0) ? $0 : nil }
    }

    private func flip(hinge: Bool) {
        sheet.edit(o.id, hinge ? "Swap hinge side" : "Open other way") { o in
            guard let l = o.door.leaves.first else { return }
            if hinge { o.door.leaves = [Leaf(hinge: l.latch, latch: l.hinge, tip: l.latch + (l.tip - l.hinge))] }
            else {
                // Mirror the open leaf across the line of the opening.
                let u = (l.latch - l.hinge).unit, v = l.tip - l.hinge
                o.door.leaves = [Leaf(hinge: l.hinge, latch: l.latch, tip: l.hinge + u * (2 * v.dot(u)) - v)]
                swap(&o.into, &o.from)
            }
        }
        swing()
    }
}

struct Line: View {
    var name: String
    var value: String
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(name).foregroundStyle(Ink.dim)
            Spacer()
            Text(value).foregroundStyle(Ink.white).multilineTextAlignment(.trailing)
        }
        .frame(minHeight: 28).accessibilityElement(children: .combine)
    }
}

/// A value that can be typed over. It is applied on Return or when the field loses focus.
struct Field: View {
    var name: String
    var value: String
    var prompt: String
    var bad: (String) -> Bool = { _ in false }
    var apply: (String) -> Void
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        HStack {
            Text(name).foregroundStyle(Ink.dim)
            Spacer()
            TextField("", text: $text, prompt: Text(prompt).foregroundStyle(Ink.stroke))
                .textFieldStyle(.plain).multilineTextAlignment(.trailing).font(.figure(13, .medium)).foregroundStyle(Ink.white)
                .padding(.horizontal, 9).frame(width: 150, height: 28).background(Ink.black)
                .overlay(Rectangle().strokeBorder(focused && bad(text) ? Ink.red : focused ? Ink.white : Ink.line))
                .focused($focused).onSubmit { commit() }.accessibilityLabel(name)
        }
        .onAppear { text = value }
        .onChange(of: value) { _, v in text = v }
        .onChange(of: focused) { _, f in if !f { commit() } }
    }

    private func commit() {
        guard text != value else { return }
        if bad(text) { text = value } else { apply(text.trimmingCharacters(in: .whitespaces)) }
    }
}
