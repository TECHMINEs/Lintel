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
        let clockwise = live.filter { $0.hand == .clockwise }.count, anti = live.filter { $0.hand == .anticlockwise }.count
        let checked = live.filter(\.isAccepted).count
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
                .foregroundStyle(Ink.dim).padding(.top, -4).fixedSize(horizontal: false, vertical: true)
            ForEach(sheet.drawing?.remarks ?? [], id: \.self) { Text($0).font(.text(12)).foregroundStyle(Ink.body).padding(.top, 8).fixedSize(horizontal: false, vertical: true) }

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
                Flow(spacing: 8) {
                    Button("Check the next door") { sheet.selection = live.first { !$0.isAccepted }?.id }.buttonStyle(LineButton())
                    Button("Accept all \(live.count - checked)") { sheet.edit(live.filter { !$0.isAccepted }.map(\.id), "Accept \(live.count - checked) doors") { $0.review = .accepted } }.buttonStyle(LineButton())
                        .help("Accepts every door marked in red. Doubtful ones stay out until you look at them.")
                }.padding(.top, 12)
            }
            if !sheet.lost.isEmpty {
                SectionTitle("Work without a door").padding(.top, 30).padding(.bottom, 6)
                Text("\(sheet.lost.count == 1 ? "One earlier decision belongs" : "\(sheet.lost.count) earlier decisions belong") to a door that wasn't found this time: \(sheet.lost.map { "door \($0.number)\($0.decision?.tag.map { $0.isEmpty ? "" : " (\($0))" } ?? "")" }.joined(separator: ", ")). \(sheet.lost.count == 1 ? "It is" : "They are") kept, and come\(sheet.lost.count == 1 ? "s" : "") back if the door does.")
                    .foregroundStyle(Ink.dim).fixedSize(horizontal: false, vertical: true)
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
        let size = o.size(project.rules)
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center) {
                if let t = o.tag { TagChip(text: t, filled: true, size: 15) }
                Text(verbatim: "Door \(o.id)").font(.display(18, .semibold)).foregroundStyle(Ink.white)
                Spacer()
                ToolButton(icon: "chevron.left", help: "Previous door") { sheet.step(-1) }
                ToolButton(icon: "chevron.right", help: "Next door") { sheet.step(1) }
            }
            ZStack {
                PlanGrid().clipped()
                SwingGlyph(kind: o.door.kind, closing: o.hand, doubleAction: o.door.doubleAction, share: o.door.share, open: open, wall: Ink.white).frame(width: 168, height: 156)
            }
            .frame(height: 188).overlay(Rectangle().strokeBorder(Ink.line)).padding(.top, 14)
            .onTapGesture { swing() }.help("Click to swing it")

            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(verbatim: "\(Int(size.width.rounded()))").font(.display(40)).foregroundStyle(size.widthFrom.isSure ? Ink.white : Ink.red)
                Text("mm").font(.text(14)).foregroundStyle(Ink.dim)
                Spacer()
                Text(Dimension.feetText(size.width)).font(.figure(15)).foregroundStyle(Ink.dim)
            }
            .padding(.top, 12)
            Text(source(size)).font(.text(12)).foregroundStyle(size.widthFrom.isSure ? Ink.dim : Ink.red).fixedSize(horizontal: false, vertical: true)

            hand.padding(.top, 10)
            decide.padding(.top, 14)

            Rule().padding(.vertical, 16)
            facts(size)
            Rule().padding(.vertical, 16)
            HStack {
                SectionTitle("Why it's a door")
                Spacer()
                Text(verbatim: o.addedByHand ? "added by you" : "\(Int(o.read.confidence * 100))% sure").font(.figure(12, .medium)).foregroundStyle(o.isUnsure ? Ink.red : Ink.dim)
            }
            VStack(alignment: .leading, spacing: 6) {
                ForEach(o.read.evidence, id: \.self) { e in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Image(systemName: e.supports ? "plus" : "minus").font(.system(size: 9, weight: .bold)).foregroundStyle(e.supports ? Ink.white : Ink.red).accessibilityLabel(e.supports ? "For" : "Against")
                        Text(e.text).foregroundStyle(Ink.dim)
                    }
                }
            }
            .padding(.top, 10)
            let issues = project.local.issues.filter { $0.openings.contains(o.id) && $0.fix != .accept }
            if !issues.isEmpty {
                Rule().padding(.top, 16)
                SectionTitle("To settle").padding(.top, 16).padding(.bottom, 2)
                ForEach(issues) { IssueRow(project: project, takeoff: project.local, control: control, i: $0).padding(.horizontal, -16) }
            }
        }
        .padding(20)
        .onAppear { if calm { open = 1 } else { withAnimation(.timingCurve(0.2, 0.7, 0.2, 1, duration: 0.8).delay(0.08)) { open = 1 } } }
    }

    /// Where the width comes from, and what else was seen.
    private func source(_ s: OrderedSize) -> String {
        var out = s.widthFrom.text
        if s.widthFrom != .drawing, abs(o.drawnWidth - s.width) >= 1 { out += s.widthFrom == .guess ? "" : ". Drawn at \(Int(o.drawnWidth.rounded()))" }
        else if s.widthFrom == .drawing, abs(o.drawnWidth - s.width) >= 1 { out += " at \(Int(o.drawnWidth.rounded())), rounded" }
        return out + "."
    }

    @ViewBuilder private var hand: some View {
        if let c = o.hand {
            VStack(alignment: .leading, spacing: 10) {
                Text(o.door.kind == .unequal ? "Wide leaf. \(HandNaming.plain(c))" : HandNaming.plain(c)).font(.text(13, .medium)).foregroundStyle(Ink.body)
                HStack(spacing: 6) {
                    ForEach(HandNaming.allCases) { n in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(n.title).font(.text(10)).foregroundStyle(Ink.dim)
                            Text(n == .indian ? "\(c.symbol)" : n.label(c)).font(.figure(13, .bold)).foregroundStyle(project.naming == n ? Ink.red : Ink.white)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading).padding(8).background(Ink.panel).overlay(Rectangle().strokeBorder(project.naming == n ? Ink.red : Ink.line)).accessibilityElement(children: .combine)
                    }
                }
            }
        } else {
            Text(o.door.kind == .lift ? "Lift doors come with the lift, so this one stays off the order." : o.door.doubleAction ? "It swings both ways, so it has no hand." : "This kind of door has no hand.").foregroundStyle(Ink.dim).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var decide: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !o.lapse.isEmpty { Text("Changed since you accepted it: \(o.lapse.joined(separator: ", ")).").font(.text(12)).foregroundStyle(Ink.red).fixedSize(horizontal: false, vertical: true) }
            HStack(spacing: 8) {
                Button { sheet.review(o.id, .accepted) } label: { Label(o.isAccepted ? "Accepted" : o.lapse.isEmpty ? "Accept" : "Accept again", systemImage: "checkmark").frame(maxWidth: .infinity) }.buttonStyle(LineButton(active: o.isAccepted, tint: Ink.white)).help("Accept (A)")
                if o.addedByHand { Button { sheet.remove(o.id) } label: { Label("Delete", systemImage: "trash").frame(maxWidth: .infinity) }.buttonStyle(LineButton(tint: Ink.red)) }
                else { Button { sheet.review(o.id, .rejected) } label: { Label(o.review == .rejected ? "Left out" : "Leave out", systemImage: "xmark").frame(maxWidth: .infinity) }.buttonStyle(LineButton(active: o.review == .rejected, tint: Ink.red)).help("Leave out (X)") }
            }
            if o.review == .rejected {
                HStack {
                    Text("Because").foregroundStyle(Ink.dim)
                    Spacer()
                    Picker("", selection: Binding(get: { o.decision.reason ?? Exclusion.reasons[0] }, set: { v in sheet.edit(o.id, "Change reason") { $0.decision.reason = v } })) { ForEach(Exclusion.reasons, id: \.self) { Text($0).tag($0) } }.labelsHidden().fixedSize()
                }
            }
        }
    }

    private func facts(_ s: OrderedSize) -> some View {
        VStack(spacing: 5) {
            HStack {
                Text("Type").foregroundStyle(Ink.dim)
                Spacer()
                Picker("", selection: Binding(get: { o.door.kind }, set: setKind)) { ForEach(Door.Kind.allCases, id: \.self) { Text($0.title).tag($0) } }.labelsHidden().fixedSize()
            }
            Field(name: "Tag", value: o.tag ?? "", prompt: "none") { v in sheet.edit(o.id, "Change tag") { $0.tag = v.isEmpty ? nil : TagReader.name(v) ?? v } }
            Field(name: "Width", value: o.decision.width.map(whole) ?? "", prompt: "\(whole(s.width)), \(s.widthFrom == .schedule ? "schedule" : "drawn")", fault: { v in fault(v, 300...8000) }) { v in sheet.edit(o.id, "Change width") { $0.decision.width = number(v, 300...8000) } }
            Field(name: "Height", value: o.decision.height.map(whole) ?? "", prompt: "\(whole(s.height)), \(s.heightFrom == .schedule ? "schedule" : "usual")", fault: { v in fault(v, 1200...6000) }) { v in sheet.edit(o.id, "Change height") { $0.decision.height = number(v, 1200...6000) } }
            Field(name: "Opens into", value: o.into ?? "", prompt: "not named", numbers: false) { v in sheet.edit(o.id, "Change room") { $0.into = v.isEmpty ? nil : v } }
            Field(name: "From", value: o.from ?? "", prompt: "not named", numbers: false) { v in sheet.edit(o.id, "Change room") { $0.from = v.isEmpty ? nil : v } }
            Field(name: "Made of", value: o.make ?? "", prompt: "material, finish", numbers: false) { v in sheet.edit(o.id, "Change material") { $0.make = v.isEmpty ? nil : v } }
            if o.door.swings {
                let rule = FittingList.lock({ var p = o; p.decision.lock = nil; return p }(), project.setup.locks)
                Field(name: "Lock", value: o.decision.lock ?? "", prompt: rule, numbers: false) { v in sheet.edit(o.id, "Change lock") { $0.decision.lock = v.isEmpty ? nil : v } }
                if let clash = FittingList.clash(o, project.setup.locks) { Text("Your rule for this room is \(clash).").font(.text(11)).foregroundStyle(Ink.dim).frame(maxWidth: .infinity, alignment: .trailing) }
            }
            if sheet.copies > 1 { Field(name: "On how many floors", value: o.decision.copies.map(String.init) ?? "", prompt: "all \(sheet.copies)", width: 90, fault: { $0.isEmpty || Int($0).map { (0...500).contains($0) } == true ? nil : "A number from 0 to 500" }) { v in sheet.edit(o.id, "Change floors") { $0.decision.copies = Int(v) } } }
            Field(name: "Note", value: o.decision.note ?? "", prompt: "for yourself", numbers: false) { v in sheet.edit(o.id, "Change note") { $0.decision.note = v.isEmpty ? nil : v } }
            if o.door.kind == .single || o.door.kind == .unequal {
                HStack(spacing: 8) {
                    Button("Swap hinge side") { flip(hinge: true) }.buttonStyle(LineButton())
                    Button("Open other way") { flip(hinge: false) }.buttonStyle(LineButton())
                }.padding(.top, 9)
            }
            if !o.addedByHand, o.decision != Decision() {
                Button("Back to how it was read") { sheet.edit(o.id, "Undo corrections") { $0.decision = Decision() } }.buttonStyle(LineButton(size: 12)).padding(.top, 6).help("Drops every correction to this door, and your acceptance of it")
            }
        }
    }

    private func whole(_ v: Double) -> String { "\(Int(v.rounded()))" }
    private func number(_ s: String, _ range: ClosedRange<Double>) -> Double? {
        Dimension.parse(s).map { $0.millimetres(assuming: .millimetres) }.flatMap { range.contains($0) ? $0 : nil }
    }
    private func fault(_ s: String, _ r: ClosedRange<Double>) -> String? { s.isEmpty || number(s, r) != nil ? nil : "Between \(Int(r.lowerBound)) and \(Int(r.upperBound)) mm, or feet such as 3'-0\"" }

    private func swing() {
        guard !calm else { return }
        withAnimation(.easeInOut(duration: 0.45)) { open = 0 } completion: { withAnimation(.timingCurve(0.2, 0.7, 0.2, 1, duration: 0.7)) { open = 1 } }
    }

    private func setKind(_ k: Door.Kind) {
        guard k != o.door.kind else { return }
        let leaves = o.door.leaves(as: k)
        sheet.edit(o.id, "Change type") { o in
            o.decision.kind = k == o.read.kind ? nil : k
            o.decision.leaves = k == o.read.kind ? nil : leaves
            o.decision.bothWays = nil
        }
        swing()
    }

    private func flip(hinge: Bool) {
        sheet.edit(o.id, hinge ? "Swap hinge side" : "Open other way") { o in
            let d = o.door, u = d.opening.direction, a = d.opening.a
            func turned(_ p: Point) -> Point {
                // End for end along the opening, or across it to the other side of the wall.
                let along = (p - a).dot(u), over = (p - a).cross(u) * -1
                return hinge ? a + u * (d.opening.length - along) + u.perpendicular * over : a + u * along - u.perpendicular * over
            }
            o.decision.leaves = d.leaves.map { Leaf(hinge: turned($0.hinge), latch: turned($0.latch), tip: turned($0.tip)) }
            if o.decision.leaves == o.read.leaves, o.decision.kind == nil { o.decision.leaves = nil }
            if !hinge { let was = (o.into, o.from); o.into = was.1; o.from = was.0 }
        }
        swing()
    }
}
