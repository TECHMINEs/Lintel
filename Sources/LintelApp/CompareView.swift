import LintelCore
import SwiftUI

/// Two issues of a drawing or a whole set, and what happened to the doors in between.
struct CompareView: View {
    var project: ProjectModel
    var sheet: SheetModel
    var control: CanvasControl

    var body: some View {
        if let c = project.changes {
            HStack(spacing: 0) {
                list(c).frame(width: 340)
                Rule(vertical: true)
                ZStack(alignment: .bottom) {
                    PlanCanvas(project: project, sheet: sheet, control: control) { _, _ in }
                    HStack(spacing: 18) {
                        key(Ink.red, false, "Changed or added")
                        key(project.paper ? Ink.dim : .white, true, "Where a door used to be")
                        key(Ink.stroke, false, "Same as before")
                    }
                    .font(.text(12)).padding(.horizontal, 14).padding(.vertical, 9)
                    .background(Chamfer(cut: 8).fill(Ink.panel)).overlay(Chamfer(cut: 8).strokeBorder(Ink.line)).padding(.bottom, 18)
                }
            }
        } else if !project.others.isEmpty {
            ReadingView(name: project.otherName ?? "")
        } else {
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 16) {
                    Text("What changed since the last issue?").font(.display(34)).foregroundStyle(Ink.white).fixedSize(horizontal: false, vertical: true)
                    Text("Architects reissue sheets, and a door that moved or swapped sides is easy to miss. Give Lintel the earlier issue, one sheet or the whole set, and it lists every door that was added, removed, resized, moved or hung the other way, and what that does to the order.")
                        .font(.text(15)).foregroundStyle(Ink.dim).lineSpacing(4).fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 12) {
                        Button("Choose the earlier issue") { project.chooseOther() }.buttonStyle(SolidButton())
                        if project.isSample { Button("Use the sample's earlier issue") { project.compareWithSample() }.buttonStyle(LineButton()) }
                    }
                    .padding(.top, 10)
                }
                .frame(width: 470)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity).background(PlanGrid())
        }
    }

    private func key(_ c: Color, _ dashed: Bool, _ name: String) -> some View {
        HStack(spacing: 7) {
            Path { $0.move(to: CGPoint(x: 0, y: 5)); $0.addLine(to: CGPoint(x: 20, y: 5)) }.stroke(c, style: StrokeStyle(lineWidth: 2.4, dash: dashed ? [4, 3] : [])).frame(width: 20, height: 10)
            Text(name)
        }
    }

    private func list(_ c: SetComparison) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text("\(c.changes)").font(.display(64)).foregroundStyle(c.changes == 0 ? Ink.white : Ink.red)
                    Text(c.changes == 1 ? "change" : "changes").font(.display(20, .semibold)).foregroundStyle(Ink.dim)
                }
                Text("Against \(project.otherName ?? "the earlier issue"). \(c.unchanged) doors stayed the same.").foregroundStyle(Ink.dim).fixedSize(horizontal: false, vertical: true)
                if !project.orderChanges.isEmpty {
                    SectionTitle("What it does to the order").padding(.top, 22).padding(.bottom, 4)
                    ForEach(project.orderChanges) { o in
                        HStack(alignment: .top, spacing: 10) {
                            TagChip(text: o.line.tag ?? "No tag")
                            VStack(alignment: .leading, spacing: 1) { Text(o.line.sizeText).font(.figure(12, .medium)).foregroundStyle(Ink.white); Text(o.words(project.setup.hands)).font(.text(12)).foregroundStyle(Ink.dim).fixedSize(horizontal: false, vertical: true) }
                        }
                        .padding(.vertical, 5)
                    }
                }
                ForEach(c.sheets) { s in sheet(s, titled: c.sheets.count > 1) }
                HStack(spacing: 10) {
                    Button("Copy this list") { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(project.changesInWords, forType: .string) }.buttonStyle(LineButton())
                    Button("Choose another issue") { project.chooseOther() }.buttonStyle(LineButton())
                }
                .padding(.top, 26)
            }
            .padding(20)
        }
        .background(Ink.floor)
    }

    @ViewBuilder private func sheet(_ s: SetComparison.Sheet, titled: Bool) -> some View {
        let all = s.comparison?.changes ?? []
        if titled { SectionTitle(s.name).padding(.top, 24).padding(.bottom, 2) }
        if s.before == nil { Text("A new sheet. Everything on it is new.").font(.text(12)).foregroundStyle(Ink.red) }
        else if s.after == nil { Text("No longer in the set.").font(.text(12)).foregroundStyle(Ink.red) }
        else if all.isEmpty, titled { Text("No change").font(.text(12)).foregroundStyle(Ink.stroke) }
        ForEach(Change.Kind.allCases, id: \.self) { k in
            let some = all.filter { $0.kind == k }
            if !some.isEmpty {
                Text(k.title).font(.text(13, .semibold)).foregroundStyle(Ink.white).padding(.top, titled ? 10 : 20).padding(.bottom, 2)
                ForEach(some) { ch in Row(c: ch) { project.look(at: ch, on: s, control) } }
            }
        }
    }

    private struct Row: View {
        var c: Change
        var action: () -> Void
        @State private var over = false
        var body: some View {
            Button(action: action) {
                HStack(spacing: 10) {
                    TagChip(text: c.title)
                    Text(c.detail).font(.text(12)).foregroundStyle(over ? Ink.white : Ink.dim).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 6).contentShape(Rectangle())
            }
            .buttonStyle(.plain).onHover { over = $0 }
        }
    }
}
