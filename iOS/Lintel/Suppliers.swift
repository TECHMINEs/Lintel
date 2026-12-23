import LintelCore
import SwiftUI

/// Who the order goes to.
struct SupplierPicker: View {
    var project: ProjectModel
    @State private var known = Preferences.suppliers
    var body: some View {
        Picker("Goes to", selection: Binding(get: { project.setup.supplier?.id }, set: choose)) {
            Text("Nobody chosen").tag(UUID?.none)
            ForEach(listed) { Text($0.name).tag(UUID?.some($0.id)) }
        }
        .accessibilityIdentifier("supplier")
        .onAppear { known = Preferences.suppliers }
        if let mine = project.setup.supplier, let now = known.first(where: { $0.id == mine.id }), now != mine, now.fault == nil {
            // The profile was changed after this order took its copy. Nothing changes until somebody says so.
            Button("\(now.name)'s words have changed. Use the new ones") { project.setUp(\.supplier, now, "Change supplier") }
        }
        NavigationLink("Add or change suppliers") { SuppliersPage(project: project) }
    }
    /// Those kept here, and the one this order carries, if it came from another device.
    private var listed: [SupplierProfile] { known.filter { $0.fault == nil } + [project.setup.supplier].compactMap { $0 }.filter { s in !known.contains { $0.id == s.id } } }
    private func choose(_ id: UUID?) { project.setUp(\.supplier, id.flatMap { i in listed.first { $0.id == i } }, "Change supplier") }
}

struct SuppliersPage: View {
    var project: ProjectModel
    @State private var all = Preferences.suppliers
    @State private var editing: SupplierProfile?

    var body: some View {
        List {
            Section {
                ForEach(all) { s in
                    Button { editing = s } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(s.name.isEmpty ? "No name yet" : s.name).font(.text(17, .semibold)).foregroundStyle(Ink.white)
                            Text(s.fault ?? "\(s.word(.clockwise)) and \(s.word(.anticlockwise))").font(.text(14, .regular, .footnote)).foregroundStyle(s.fault == nil ? Ink.dim : Ink.redText)
                        }
                    }
                }
                .onDelete { all.remove(atOffsets: $0); Preferences.suppliers = all }
                Button { editing = SupplierProfile() } label: { Label("Add a supplier", systemImage: "plus") }.accessibilityIdentifier("add supplier")
            } footer: { Text("One maker's left hand is another's right. Lintel never guesses: you are shown the two doors and type what each supplier calls them.") }
        }
        .scrollContentBackground(.hidden).background(Ink.floor).navigationTitle("Suppliers").navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editing) { s in SupplierSheet(s: s) { keep($0) } }
    }

    private func keep(_ s: SupplierProfile) {
        if let i = all.firstIndex(where: { $0.id == s.id }) { all[i] = s } else { all.append(s) }
        Preferences.suppliers = all
    }
}

private struct SupplierSheet: View {
    @State var s: SupplierProfile
    var keep: (SupplierProfile) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("Supplier") { TextField("Name", text: $s.name).accessibilityIdentifier("supplier name"); TextField("Phone or email", text: $s.contact).textInputAutocapitalization(.never) }
                Section { hand(.clockwise, $s.clockwise); hand(.anticlockwise, $s.anticlockwise) } header: { Text("What do they call these two doors?") } footer: { Text(s.fault ?? "On every document: \(s.word(.clockwise)) (5) and \(s.word(.anticlockwise)) (6). The symbols are those of IS 4043.").foregroundStyle(s.fault == nil ? Ink.dim : Ink.redText) }
                Section("Notes") { TextField("Anything to remember", text: $s.note, axis: .vertical) }
            }
            .scrollContentBackground(.hidden).background(Ink.floor).navigationTitle("Supplier").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { keep(s); Touch.done(); dismiss() }.disabled(s.fault != nil).accessibilityIdentifier("save supplier") }
            }
        }
    }

    private func hand(_ c: Closing, _ word: Binding<String>) -> some View {
        HStack(alignment: .center, spacing: 14) {
            SwingGlyph(kind: .single, closing: c, wall: Ink.white).frame(width: 74, height: 68)
            VStack(alignment: .leading, spacing: 8) {
                Text(HandNaming.plain(c)).font(.text(14, .regular, .footnote)).foregroundStyle(Ink.body)
                TextField("Their word for it", text: word).font(.text(17, .semibold)).foregroundStyle(Ink.white).padding(10).background(Ink.floor).overlay(Rectangle().strokeBorder(Ink.stroke)).accessibilityLabel("Their word for a door that closes \(c.rawValue). \(HandNaming.plain(c))").accessibilityIdentifier("word \(c.rawValue)")
            }
        }
        .padding(.vertical, 6)
    }
}
