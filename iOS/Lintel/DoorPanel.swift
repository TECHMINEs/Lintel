import LintelCore
import SwiftUI

/// Beside the plan on an iPad: every door in a list, or the chosen one.
struct SidePanel: View {
    var project: ProjectModel
    var sheet: SheetModel
    var control: CanvasControl
    var body: some View {
        if let o = sheet.selected {
            VStack(spacing: 0) {
                Button { sheet.selection = nil } label: { Label("All doors", systemImage: "chevron.left").frame(maxWidth: .infinity, minHeight: 44, alignment: .leading) }.padding(.horizontal, 16)
                Rectangle().fill(Ink.line).frame(height: 1)
                DoorPanel(project: project, sheet: sheet, control: control, brief: false).id(o.id)
            }.background(Ink.panel)
        } else { DoorRows(project: project, sheet: sheet) }
    }
}

struct DoorRows: View {
    var project: ProjectModel
    var sheet: SheetModel
    var body: some View {
        let live = sheet.openings.filter(\.isOrdered), rest = sheet.openings.filter { !$0.isOrdered }, open = live.filter { !$0.isAccepted }
        List {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) { Text("\(live.count)").font(.display(44, .largeTitle)).foregroundStyle(Ink.white); Text(live.count == 1 ? "door" : "doors").font(.display(20, .title3)).foregroundStyle(Ink.dim) }
                    ProgressView(value: Double(live.count - open.count), total: Double(max(1, live.count))).tint(Ink.red)
                    Text(open.isEmpty && !live.isEmpty ? "You have checked them all." : "\(live.count - open.count) of \(live.count) checked by you").font(.text(14, .regular, .footnote)).foregroundStyle(Ink.dim)
                    if let next = open.first { Button("Check the next door") { sheet.selection = next.id }.buttonStyle(LineButton()).padding(.top, 4) }
                }
                ForEach(sheet.drawing?.remarks ?? [], id: \.self) { Text($0).font(.text(14, .regular, .footnote)).foregroundStyle(Ink.body) }
            }
            Section("On the order") { ForEach(live) { row($0) } }
            if !rest.isEmpty { Section("Left out") { ForEach(rest) { row($0) } } }
        }
        .listStyle(.insetGrouped).scrollContentBackground(.hidden).background(Ink.floor)
    }

    private func row(_ o: Opening) -> some View {
        Button { sheet.selection = o.id } label: {
            HStack(spacing: 12) {
                SwingGlyph(kind: o.door.kind, closing: o.hand, share: o.door.share, color: o.isOrdered ? Ink.red : Ink.dim).frame(width: 34, height: 30)
                VStack(alignment: .leading, spacing: 1) {
                    Text(o.tag ?? "Door \(o.id)").font(.text(16, .semibold)).foregroundStyle(Ink.white)
                    Text(o.exclusion?.text ?? "\(Int(o.size(project.rules).width)) × \(Int(o.size(project.rules).height))" + (o.into.map { ", into \($0)" } ?? "")).font(.text(13, .regular, .footnote)).foregroundStyle(Ink.dim).lineLimit(2)
                }
                Spacer(minLength: 0)
                if o.isAccepted { Image(systemName: "checkmark").foregroundStyle(Ink.good).accessibilityLabel("Accepted") } else if !o.lapse.isEmpty { Image(systemName: "exclamationmark").foregroundStyle(Ink.redText).accessibilityLabel("Changed since you accepted it") }
            }
        }
    }
}

/// One door: what was read, why, and everything a person may correct.
struct DoorPanel: View {
    var project: ProjectModel
    var sheet: SheetModel
    var control: CanvasControl
    /// Only the top of it shows, so what matters most comes first.
    var brief: Bool
    @Environment(\.dynamicTypeSize) private var letters
    /// With very large letters, things stand under each other and not side by side, so that no word is cut.
    private var isLarge: Bool { letters.isAccessibilitySize }

    var body: some View {
        if let o = sheet.selected {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    top(o)
                    decide(o)
                    if !o.lapse.isEmpty { notice("Changed since you accepted it: \(o.lapse.joined(separator: ", ")).") }
                    if o.review == .rejected { reason(o) }
                    if o.door.kind == .single || o.door.kind == .unequal { hanging(o) }
                    sizes(o)
                    details(o)
                    why(o)
                }
                .padding(.horizontal, 18).padding(.top, 20).padding(.bottom, 40)
            }
            .scrollDisabled(false).background(Ink.panel).accessibilityIdentifier("door panel")
        }
    }

    private func top(_ o: Opening) -> some View {
        let s = o.size(project.rules)
        let row = isLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(alignment: .center, spacing: 14)), steps = isLarge ? AnyLayout(HStackLayout(spacing: 10)) : AnyLayout(VStackLayout(spacing: 6))
        return row {
            if !isLarge { DoorPicture(o: o).frame(width: 78, height: 72) }
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) { if let t = o.tag { TagChip(text: t, filled: true) }; Text(o.tag == nil ? "Door \(o.id)" : o.door.kind.title).font(.text(15, .medium)).foregroundStyle(Ink.dim).lineLimit(1) }
                Text(verbatim: "\(Int(s.width)) × \(Int(s.height))").font(.display(28, .title)).foregroundStyle(s.widthFrom.isSure ? Ink.white : Ink.redText).lineLimit(1).minimumScaleFactor(0.6).accessibilityLabel("\(Int(s.width)) by \(Int(s.height)) millimetres")
                Text(o.hand.map { HandNaming.plain($0) } ?? (o.door.doubleAction ? "Swings both ways" : o.isHungOnSite ? "Which way it hangs is settled on site" : "Has no hand")).font(.text(13, .regular, .footnote)).foregroundStyle(Ink.dim).lineLimit(isLarge ? nil : 2)
            }
            if !isLarge { Spacer(minLength: 0) }
            steps {
                step("chevron.up", "Previous door", -1); step("chevron.down", "Next door", 1)
            }
        }
    }
    private func step(_ icon: String, _ name: String, _ by: Int) -> some View {
        Button { sheet.step(by); Touch.pick() } label: { Image(systemName: icon).font(.system(size: 16, weight: .semibold)).frame(width: 48, height: 44).background(Ink.raised).contentShape(Rectangle()) }.buttonStyle(.plain).foregroundStyle(Ink.white).accessibilityLabel(name)
    }

    private func decide(_ o: Opening) -> some View {
        (isLarge ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))) {
            Button { let was = o.isAccepted; sheet.review(o.id, .accepted); if !was { Touch.done(); nextOpen(after: o.id) } } label: { Label(o.isAccepted ? "Accepted" : o.lapse.isEmpty ? "Accept" : "Accept again", systemImage: "checkmark").lineLimit(1).minimumScaleFactor(0.8) }
                .buttonStyle(LineButton(active: o.isAccepted, wide: true)).accessibilityIdentifier("accept").accessibilityAddTraits(o.isAccepted ? .isSelected : [])
            if o.addedByHand { Button { sheet.remove(o.id) } label: { Label("Delete", systemImage: "trash").lineLimit(1) }.buttonStyle(LineButton(wide: true)) }
            else { Button { sheet.review(o.id, .rejected); Touch.pick() } label: { Label(o.review == .rejected ? "Left out" : "Leave out", systemImage: "xmark").lineLimit(1).minimumScaleFactor(0.8) }.buttonStyle(LineButton(active: o.review == .rejected, wide: true)).accessibilityIdentifier("leave out") }
        }
    }
    /// In the small panel, accepting one door goes on to the next that hasn't been looked at.
    private func nextOpen(after id: Int) {
        guard brief, let i = sheet.openings.firstIndex(where: { $0.id == id }) else { return }
        let order = sheet.openings[(i + 1)...] + sheet.openings[..<i]
        if let n = order.first(where: { $0.isOrdered && !$0.isAccepted }) { sheet.selection = n.id }
    }

    private func reason(_ o: Opening) -> some View {
        Picker("Because", selection: Binding(get: { o.decision.reason ?? Exclusion.reasons[0] }, set: { v in sheet.edit(o.id, "Change reason") { $0.decision.reason = v } })) { ForEach(Exclusion.reasons, id: \.self) { Text($0) } }.pickerStyle(.menu)
    }

    /// The four ways a door can hang in its opening, drawn as they would stand on the plan.
    private func hanging(_ o: Opening) -> some View {
        section("How it hangs") {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible())], spacing: 10) {
                Button { sheet.swapHinge(o.id); Touch.snap() } label: { choice(o, "Swap hinge side", swap: true) }.accessibilityIdentifier("swap hinge")
                Button { sheet.openOtherWay(o.id); Touch.snap() } label: { choice(o, "Open the other way", swap: false) }.accessibilityIdentifier("open other way")
            }
            .buttonStyle(.plain)
            if let c = o.hand {
                if let sup = project.naming.supplier {
                    VStack(alignment: .leading, spacing: 2) { Text("\(sup.name) calls this").font(.text(13, .regular, .footnote)).foregroundStyle(Ink.dim); Text(sup.word(c)).font(.display(22)).foregroundStyle(Ink.white) }
                        .frame(maxWidth: .infinity, alignment: .leading).padding(10).background(Ink.raised).overlay(Rectangle().strokeBorder(Ink.red, lineWidth: 1.5)).accessibilityElement(children: .combine)
                }
                HStack(alignment: .top, spacing: 8) {
                    ForEach(HandNaming.allCases) { n in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(n.title).font(.text(12, .regular, .caption)).foregroundStyle(Ink.dim).lineLimit(1).minimumScaleFactor(0.7)
                            Text(n == .indian ? "\(c.symbol)" : n.label(c)).font(.figure(15, .bold)).foregroundStyle(Ink.white).lineLimit(1).minimumScaleFactor(0.7)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading).padding(8).background(Ink.raised).overlay(Rectangle().strokeBorder(project.setup.naming == n && project.naming.supplier == nil ? Ink.red : .clear, lineWidth: 1.5)).accessibilityElement(children: .combine)
                    }
                }
            }
        }
    }
    private func choice(_ o: Opening, _ name: String, swap: Bool) -> some View {
        VStack(spacing: 6) {
            DoorPicture(o: o, preview: swap ? .swapped : .otherWay).frame(height: 64)
            Text(name).font(.text(14, .medium, .footnote)).foregroundStyle(Ink.white).multilineTextAlignment(.center)
        }
        .padding(10).frame(maxWidth: .infinity).background(Chamfer(cut: 8).fill(Ink.raised)).overlay(Chamfer(cut: 8).strokeBorder(Ink.stroke.opacity(0.6))).contentShape(Rectangle())
    }

    private func sizes(_ o: Opening) -> some View {
        let s = o.size(project.rules)
        return section("Size of the opening") {
            Entry("Width", o.decision.width.map(whole) ?? "", prompt: whole(s.width), unit: "mm", numbers: true, fault: { check($0, 300...8000) }) { v in sheet.edit(o.id, "Change width") { $0.decision.width = Typed.length(v, 300...8000) } }
            Text(s.widthStory(drawn: o.drawnWidth)).font(.text(13, .regular, .footnote)).foregroundStyle(s.widthFrom.isSure ? Ink.dim : Ink.redText)
            Entry("Height", o.decision.height.map(whole) ?? "", prompt: whole(s.height), unit: "mm", numbers: true, fault: { check($0, 1200...6000) }) { v in sheet.edit(o.id, "Change height") { $0.decision.height = Typed.length(v, 1200...6000) } }
            if let gap = o.siteGap(project.rules) { Text(gap + ".").font(.text(14, .medium, .footnote)).foregroundStyle(Ink.redText) } else if let m = o.decision.site?.width { Text("\(Int(m)) mm wide on site.").font(.text(13, .regular, .footnote)).foregroundStyle(Ink.good) }
            if s.heightFrom != .schedule, o.decision.height == nil { Text("Your usual height. The drawing doesn't give one.").font(.text(13, .regular, .footnote)).foregroundStyle(Ink.dim) }
        }
    }

    private func details(_ o: Opening) -> some View {
        section("Details") {
            HStack { Text("Type").foregroundStyle(Ink.dim); Spacer(); Picker("Type", selection: Binding(get: { o.door.kind }, set: { sheet.setKind(o.id, $0) })) { ForEach(Door.Kind.allCases, id: \.self) { Text($0.title).tag($0) } }.labelsHidden() }
            Entry("Tag", o.tag ?? "", prompt: "none") { v in sheet.edit(o.id, "Change tag") { $0.tag = v.isEmpty ? nil : TagReader.name(v) ?? v } }
            Entry("Opens into", o.into ?? "", prompt: "not named") { v in sheet.edit(o.id, "Change room") { $0.into = v.isEmpty ? nil : v } }
            Entry("From", o.from ?? "", prompt: "not named") { v in sheet.edit(o.id, "Change room") { $0.from = v.isEmpty ? nil : v } }
            Entry("Made of", o.make ?? "", prompt: "material, finish") { v in sheet.edit(o.id, "Change material") { $0.make = v.isEmpty ? nil : v } }
            if o.door.swings {
                Entry("Lock", o.decision.lock ?? "", prompt: FittingList.lock({ var p = o; p.decision.lock = nil; return p }(), project.setup.locks)) { v in sheet.edit(o.id, "Change lock") { $0.decision.lock = v.isEmpty ? nil : v } }
                if let c = FittingList.clash(o, project.setup.locks) { Text("Your rule for this room is \(c).").font(.text(13, .regular, .footnote)).foregroundStyle(Ink.redText) }
            }
            if sheet.copies > 1 { Entry("On how many floors", o.decision.copies.map(String.init) ?? "", prompt: "all \(sheet.copies)", numbers: true, fault: { $0.isEmpty || Int($0).map { (0...500).contains($0) } == true ? nil : "Between 0 and 500" }) { v in sheet.edit(o.id, "Change floors") { $0.decision.copies = Int(v) } } }
            Entry("Note", o.decision.note ?? "", prompt: "for yourself") { v in sheet.edit(o.id, "Change note") { $0.decision.note = v.isEmpty ? nil : v } }
            if !o.addedByHand, !o.decision.isEmpty { Button("Back to how it was read") { sheet.forgetCorrections(o.id) }.buttonStyle(LineButton()) }
        }
    }

    private func why(_ o: Opening) -> some View {
        section(o.addedByHand ? "Added by you" : "Why it's a door: \(Int(o.read.confidence * 100))% sure") {
            ForEach(o.read.evidence, id: \.self) { e in Label { Text(e.text) } icon: { Image(systemName: e.supports ? "plus" : "minus").foregroundStyle(e.supports ? Ink.white : Ink.redText).accessibilityLabel(e.supports ? "For" : "Against") } }
            let issues = project.local.issues.filter { $0.openings.contains(o.id) && $0.fix != .accept }
            ForEach(issues) { IssueCard(project: project, takeoff: project.local, control: control, i: $0) }
        }
    }

    private func notice(_ s: String) -> some View { Text(s).font(.text(15, .medium)).foregroundStyle(Ink.redText).fixedSize(horizontal: false, vertical: true) }
    private func section<V: View>(_ name: String, @ViewBuilder _ v: () -> V) -> some View {
        VStack(alignment: .leading, spacing: 10) { Text(name).font(.display(18, .headline)).foregroundStyle(Ink.white).accessibilityAddTraits(.isHeader); v() }.frame(maxWidth: .infinity, alignment: .leading)
    }
    private func whole(_ v: Double) -> String { "\(Int(v.rounded()))" }
    private func check(_ s: String, _ r: ClosedRange<Double>) -> String? { s.isEmpty || Typed.length(s, r) != nil ? nil : "Between \(Int(r.lowerBound)) and \(Int(r.upperBound)) mm, or feet such as 3'-0\"" }
}

/// The door as it stands on the plan, turned so that its wall lies level. Changing it here shows what would change there.
struct DoorPicture: View {
    enum Preview { case asItIs, swapped, otherWay }
    var o: Opening
    var preview = Preview.asItIs
    var body: some View {
        // The glyph draws a door opening upwards. Seen from the other side of its wall, left and right change places.
        let c = o.hand, shown: Closing? = preview == .asItIs ? c : c?.reversed
        SwingGlyph(kind: o.door.kind, closing: preview == .otherWay ? c : shown, doubleAction: o.door.doubleAction, share: o.door.share, wall: Ink.white)
            .scaleEffect(y: preview == .otherWay ? -1 : 1).animation(.easeInOut(duration: 0.25), value: c)
    }
}

/// A value to type over. It is taken when the keyboard's Done is pressed or another field is touched.
///
/// Something that can't be right stays in the field with the reason under it, so it can be corrected and not typed again.
struct Entry: View {
    var name: String, value: String, prompt: String, unit: String?, numbers: Bool
    var fault: (String) -> String?
    var apply: (String) -> Void
    @State private var text = ""
    @State private var wrong: String?
    @FocusState private var focused: Bool

    init(_ name: String, _ value: String, prompt: String = "", unit: String? = nil, numbers: Bool = false, fault: @escaping (String) -> String? = { _ in nil }, apply: @escaping (String) -> Void) {
        self.name = name; self.value = value; self.prompt = prompt; self.unit = unit; self.numbers = numbers; self.fault = fault; self.apply = apply
    }

    var body: some View {
        let _ = Stack.note()
        VStack(alignment: .leading, spacing: 4) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) { label; Spacer(minLength: 8); field.frame(width: 190) }.frame(minWidth: 320)
                VStack(alignment: .leading, spacing: 4) { label; field }
            }
            if let wrong { Text(wrong).font(.text(13, .regular, .footnote)).foregroundStyle(Ink.redText) }
        }
        .onAppear { text = value }
        .onChange(of: value) { _, v in text = v; wrong = nil }
        .onChange(of: text) { _, _ in if wrong != nil { wrong = fault(trimmed) } }
        .onChange(of: focused) { _, f in if !f { commit() } }
        .onDisappear { if focused { commit() } }
    }
    private var label: some View { Text(name).foregroundStyle(Ink.dim).accessibilityHidden(true) }
    private var field: some View {
        HStack(spacing: 6) {
            TextField(prompt, text: $text, prompt: Text(prompt).foregroundStyle(Ink.stroke)).font(numbers ? .figure() : .text()).foregroundStyle(Ink.white).keyboardType(numbers ? .numbersAndPunctuation : .default)
                .autocorrectionDisabled().focused($focused).submitLabel(.done).onSubmit { commit() }.accessibilityLabel(unit == nil ? name : "\(name), in millimetres").accessibilityIdentifier(name.lowercased())
            if let unit { Text(unit).font(.text(13, .regular, .footnote)).foregroundStyle(Ink.dim) }
        }
        .padding(.horizontal, 10).frame(minHeight: 44).background(Ink.floor).overlay(Rectangle().strokeBorder(wrong != nil ? Ink.redText : focused ? Ink.white : Ink.stroke.opacity(0.7)))
    }
    private var trimmed: String { text.trimmingCharacters(in: .whitespaces) }
    private func commit() {
        guard trimmed != value else { wrong = nil; return }
        wrong = fault(trimmed)
        if wrong == nil { apply(trimmed) } else { Touch.wrong() }
    }
}
