import LintelCore
import SwiftUI
import UniformTypeIdentifiers

/// An order without a drawing: a list of sizes at the left, typed or pasted from a message, and at the right what Lintel makes of it.
struct ListSheet: View {
    var project: ProjectModel
    @State var text: String
    /// The name of the plan whose list is being changed.
    var name: String?
    @State private var list = DoorList("")
    @State private var reading = false
    @State private var trouble: String?
    @FocusState private var typing: Bool
    private static let example = "D1 3'-6\" x 7'-0\" 1 no left teak\nD2 900x2100 4 nos 3L 1R\nD3 2.6 x 7 6 nos bathroom"

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 12) {
                    Text("From a list of sizes").font(.display(26)).foregroundStyle(Ink.white)
                    Text("One size to a line, as you would write it in a message: feet and inches or millimetres, how many, and the hand if you know it. Where a line can mean two things, Lintel asks.").foregroundStyle(Ink.dim).fixedSize(horizontal: false, vertical: true)
                    TextEditor(text: $text).font(.figure(13, .regular)).foregroundStyle(Ink.white).scrollContentBackground(.hidden).focused($typing)
                        .padding(8).background(Ink.panel).overlay(Rectangle().strokeBorder(typing ? Ink.stroke : Ink.line)).accessibilityLabel("The list, one size to a line")
                    HStack(spacing: 8) {
                        Button("Paste") { if let s = NSPasteboard.general.string(forType: .string) { add(s) } }.buttonStyle(LineButton())
                        Button("From a file or a photo…", action: choose).buttonStyle(LineButton()).help("A text file, a table saved as CSV, or a picture of a written list")
                        if text.isEmpty { Button("Try three lines") { add(Self.example) }.buttonStyle(LineButton()) }
                        if reading { ProgressView().controlSize(.small) }
                    }
                }
                .padding(24).frame(width: 400)
                Rectangle().fill(Ink.line).frame(width: 1)
                ScrollView {
                    if list.lines.isEmpty && list.unread.isEmpty { Text("What Lintel understands stands here, line by line.").foregroundStyle(Ink.stroke).padding(.top, 200).frame(maxWidth: .infinity) }
                    else { ListReading(list: list) { list = $0; text = $0.text }.padding(24) }
                }
                .frame(maxWidth: .infinity)
            }
            Rectangle().fill(Ink.line).frame(height: 1)
            HStack(spacing: 12) {
                if let first = list.open.first, !list.lines.isEmpty { Text(list.open.count == 1 ? first : "\(list.open.count) things to settle. \(first)").foregroundStyle(Ink.red).lineLimit(2) }
                if let trouble { Text(trouble).foregroundStyle(Ink.red).lineLimit(2) }
                Spacer()
                Button("Cancel") { project.draft = nil }.buttonStyle(LineButton()).keyboardShortcut(.cancelAction)
                Button(list.quantity == 0 ? "Make the order" : "Make the order: \(list.quantity) door\(list.quantity == 1 ? "" : "s")", action: make).buttonStyle(SolidButton()).disabled(!list.open.isEmpty)
            }
            .padding(16).background(Ink.panel)
        }
        .frame(width: 960, height: 680).background(Ink.floor)
        .onAppear { list = DoorList(text); typing = true }
        .task(id: text) { try? await Task.sleep(for: .milliseconds(120)); if !Task.isCancelled { list = DoorList(text) } }
    }

    private func add(_ s: String) { text = text.isEmpty ? s : text + (text.hasSuffix("\n") ? "" : "\n") + s; list = DoorList(text) }

    private func choose() {
        let p = NSOpenPanel()
        p.allowedContentTypes = [.plainText, .commaSeparatedText, .tabSeparatedText, .image]
        p.message = "Choose a list as text or CSV, or a picture of one"
        guard p.runModal() == .OK, let u = p.url, let d = try? Data(contentsOf: u) else { return }
        trouble = nil
        guard let i = ImageReader.extensions.contains(u.pathExtension.lowercased()) ? ImageReader.image(d) : nil else { return add(String(decoding: d, as: UTF8.self)) }
        reading = true
        Task {
            defer { reading = false }
            do { let s = try await Task.detached(priority: .userInitiated) { try ListPhoto.text(in: i) }.value; if s.isEmpty { trouble = "There are no words on that picture." } else { add(s) } }
            catch { trouble = error.localizedDescription }
        }
    }

    /// The list is a file like any drawing, so that it can be kept, sent and opened again.
    private func make() {
        let p = NSSavePanel()
        p.nameFieldStringValue = "\(FileName.safe(name ?? "List, \(Date.now.formatted(.dateTime.day().month(.abbreviated)))")).\(DoorList.fileExtension)"
        p.message = "Lintel keeps the list as a file and draws the doors from it."
        guard p.runModal() == .OK, let u = p.url else { return }
        do {
            if name != nil { try project.follow(with: list, at: u) } else { try Data(list.settled.utf8).write(to: u, options: .atomic); project.open(u) }
            project.draft = nil
        } catch { trouble = "The list couldn't be saved there: \(error.localizedDescription)" }
    }
}
