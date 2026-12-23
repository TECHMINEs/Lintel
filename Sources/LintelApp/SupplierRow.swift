import LintelCore
import SwiftUI

/// Who the order goes to, so that every document uses their own words for the two hands.
struct SupplierRow: View {
    var project: ProjectModel
    @State private var all = Preferences.suppliers
    @State private var editing: SupplierProfile?

    var body: some View {
        HStack {
            Text("Goes to").foregroundStyle(Ink.dim)
            Spacer()
            Menu(project.setup.supplier?.name ?? "Nobody chosen") {
                Button("Nobody chosen") { project.setUp(\.supplier, nil, "Change supplier") }
                ForEach(all.filter { $0.fault == nil }) { s in Button(s.name) { project.setUp(\.supplier, s, "Change supplier") } }
                Divider()
                Button("Add a supplier…") { editing = SupplierProfile() }
                ForEach(all) { s in Button("Change \(s.name.isEmpty ? "the one without a name" : s.name)…") { editing = s } }
            }
            .fixedSize()
        }
        .onAppear { all = Preferences.suppliers }
        .sheet(item: $editing) { s in SupplierCard(s: s) { keep($0) } }
    }

    private func keep(_ s: SupplierProfile) {
        if let i = all.firstIndex(where: { $0.id == s.id }) { all[i] = s } else { all.append(s) }
        Preferences.suppliers = all
        project.setUp(\.supplier, s, "Change supplier")
    }
}

private struct SupplierCard: View {
    @State var s: SupplierProfile
    var keep: (SupplierProfile) -> Void
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("What do they call these two doors?").font(.display(22)).foregroundStyle(Ink.white)
            Text("One maker's left hand is another's right, so Lintel never guesses. Type this supplier's own words.").foregroundStyle(Ink.dim).fixedSize(horizontal: false, vertical: true)
            box("Supplier's name", $s.name)
            HStack(alignment: .top, spacing: 20) { hand(.clockwise, $s.clockwise); hand(.anticlockwise, $s.anticlockwise) }
            Text(s.fault ?? "On every document: \(s.word(.clockwise)) (5) and \(s.word(.anticlockwise)) (6).").font(.text(12)).foregroundStyle(s.fault == nil ? Ink.dim : Ink.red)
            HStack { Spacer(); Button("Cancel") { dismiss() }.buttonStyle(LineButton()).keyboardShortcut(.cancelAction); Button("Save and use") { keep(s); dismiss() }.buttonStyle(SolidButton()).keyboardShortcut(.defaultAction).disabled(s.fault != nil) }
        }
        .padding(26).frame(width: 480).background(Ink.panel).font(.text(13))
    }
    private func hand(_ c: Closing, _ word: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SwingGlyph(kind: .single, closing: c, wall: Ink.white).frame(width: 84, height: 76)
            Text(HandNaming.plain(c)).font(.text(12)).foregroundStyle(Ink.body).fixedSize(horizontal: false, vertical: true)
            box("Their word for it", word)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    private func box(_ name: String, _ t: Binding<String>) -> some View {
        TextField("", text: t, prompt: Text(name).foregroundStyle(Ink.stroke)).textFieldStyle(.plain).font(.text(14, .medium)).foregroundStyle(Ink.white).padding(9).background(Ink.black).overlay(Rectangle().strokeBorder(Ink.line)).accessibilityLabel(name)
    }
}
