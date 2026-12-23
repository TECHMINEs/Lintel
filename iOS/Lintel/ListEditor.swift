import LintelCore
import PhotosUI
import SwiftUI

/// An order without a drawing: a list of sizes, typed, pasted from a message or photographed, and beside it what Lintel makes of it.
struct ListEditor: View {
    var start = ""
    var name = "List, \(Date.now.formatted(.dateTime.day().month(.abbreviated)))"
    /// The list with every doubt settled and its name, or nil to give up.
    var done: ((text: String, name: String)?) -> Void

    @State private var text = ""
    @State private var title = ""
    @State private var list = DoorList("")
    @State private var photo: PhotosPickerItem?
    @State private var reading = false
    @State private var trouble: String?
    @FocusState private var typing: Bool
    private static let example = "D1 3'-6\" x 7'-0\" 1 no left teak\nD2 900x2100 4 nos 3L 1R\nD3 2.6 x 7 6 nos bathroom"

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    writing
                    if list.lines.isEmpty && list.unread.isEmpty { help } else { ListReading(list: list) { list = $0; text = $0.text } }
                }
                .padding(16).frame(maxWidth: 720).frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively).background(Ink.floor)
            .safeAreaInset(edge: .bottom, spacing: 0) { finish }
            .navigationTitle("From a list").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { done(nil) }.accessibilityIdentifier("cancel list") } }
        }
        .onAppear { if text.isEmpty { text = start; title = name; list = DoorList(start) } }
        // Read a moment after the last letter, so that a long list never holds up the typing.
        .task(id: text) { try? await Task.sleep(for: .milliseconds(120)); if !Task.isCancelled { list = DoorList(text) } }
        .onChange(of: photo) { _, p in if let p { read(p) } }
        .alert("That didn't work", isPresented: Binding(get: { trouble != nil }, set: { if !$0 { trouble = nil } })) { Button("OK") {} } message: { Text(trouble ?? "") }
    }

    private var writing: some View {
        VStack(alignment: .leading, spacing: 10) {
            Flow(spacing: 10) {
                PasteButton(payloadType: String.self) { s in Task { @MainActor in add(s.joined(separator: "\n")) } }.buttonBorderShape(.roundedRectangle(radius: 0)).controlSize(.large).tint(Ink.red)
                PhotosPicker(selection: $photo, matching: .images) { Label("From a photo", systemImage: "text.viewfinder").lineLimit(1) }.buttonStyle(LineButton())
                if reading { ProgressView().frame(height: 44) }
            }
            TextEditor(text: $text).font(.figure(15, .regular)).foregroundStyle(Ink.white).autocorrectionDisabled().textInputAutocapitalization(.never).focused($typing)
                .scrollContentBackground(.hidden).frame(minHeight: 150, maxHeight: 260).padding(8).background(Ink.panel).overlay(Rectangle().strokeBorder(typing ? Ink.white : Ink.stroke, lineWidth: typing ? 2 : 1))
                .accessibilityLabel("The list, one size to a line").accessibilityIdentifier("list text")
        }
    }

    private var help: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("One size to a line").font(.display(20, .title3)).foregroundStyle(Ink.white)
            Text("Write it as you would in a message: feet and inches or millimetres, how many, and the hand if you know it. Where a line can mean two things, Lintel asks.").fixedSize(horizontal: false, vertical: true)
            Text(Self.example).font(.figure(14, .regular, .footnote)).foregroundStyle(Ink.dim)
            Button("Try these three") { add(Self.example) }.buttonStyle(LineButton()).accessibilityIdentifier("example list")
        }
    }

    private var finish: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !list.lines.isEmpty {
                HStack { Text("Name").foregroundStyle(Ink.dim); TextField("Name", text: $title).font(.text(16, .medium)).foregroundStyle(Ink.white).submitLabel(.done) }
                if let first = list.open.first { Text(list.open.count == 1 ? first : "\(list.open.count) things to settle. \(first)").font(.text(14, .medium, .footnote)).foregroundStyle(Ink.redText).lineLimit(2).accessibilityIdentifier("list open") }
            }
            Button(list.quantity == 0 ? "Make the order" : "Make the order: \(list.quantity) door\(list.quantity == 1 ? "" : "s")") { Touch.done(); done((list.settled, title.trimmingCharacters(in: .whitespaces).isEmpty ? name : title)) }
                .buttonStyle(SolidButton()).disabled(!list.open.isEmpty).accessibilityIdentifier("make order")
        }
        .padding(.horizontal, 16).padding(.vertical, 10).background(Ink.floor)
    }

    private func add(_ s: String) { text = text.isEmpty ? s : text + (text.hasSuffix("\n") ? "" : "\n") + s; list = DoorList(text) }

    private func read(_ p: PhotosPickerItem) {
        reading = true
        Task {
            defer { reading = false; photo = nil }
            do {
                guard let d = try await p.loadTransferable(type: Data.self), let i = ImageReader.image(d) else { throw ImportError.unreadable("That photo couldn't be opened.") }
                let words = try await Task.detached(priority: .userInitiated) { try ListPhoto.text(in: i) }.value
                if words.isEmpty { trouble = "There are no words on that photo." } else { add(words) }
            } catch { trouble = error.localizedDescription }
        }
    }
}
