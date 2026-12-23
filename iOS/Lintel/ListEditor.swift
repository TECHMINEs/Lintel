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

/// What a list was understood to say, with a question wherever it could mean two things.
struct ListReading: View {
    var list: DoorList
    var change: (DoorList) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("What Lintel understood").font(.display(20, .title3)).foregroundStyle(Ink.white).accessibilityAddTraits(.isHeader)
            if list.usesLeftAndRight { HandQuestion(list: list, change: change) }
            if list.unhanded > 0 { waiting }
            if let t = list.statedTotal, t != list.quantity { note("The list says \(t) doors in all, and its lines come to \(list.quantity). Correct whichever is wrong.") }
            ForEach(list.lines) { l in LineCard(list: list, l: l, change: change) }
            ForEach(list.unread.sorted { $0.key < $1.key }, id: \.key) { n, s in
                VStack(alignment: .leading, spacing: 8) {
                    Text("Not understood").font(.text(16, .semibold)).foregroundStyle(Ink.redText); Text(s).font(.figure(14, .regular, .footnote)).foregroundStyle(Ink.white)
                    Button("Leave this line out") { change(list.replacing(n, with: "")) }.buttonStyle(LineButton())
                }
                .modifier(Framed(open: true))
            }
        }
    }

    private var waiting: some View {
        Toggle(isOn: Binding(get: { list.handsLater }, set: { change(list.leavingHands($0)) })) {
            Text("\(list.unhanded) door\(list.unhanded == 1 ? " has" : "s have") no hand. That is settled on site").foregroundStyle(Ink.white).fixedSize(horizontal: false, vertical: true)
        }
        .tint(Ink.red).modifier(Framed(open: false)).accessibilityIdentifier("hands later")
    }
    private func note(_ s: String) -> some View { Text(s).foregroundStyle(Ink.redText).fixedSize(horizontal: false, vertical: true).modifier(Framed(open: true)) }
}

private struct Framed: ViewModifier {
    var open: Bool
    func body(content: Content) -> some View { content.frame(maxWidth: .infinity, alignment: .leading).padding(14).background(Ink.panel).overlay(alignment: .leading) { if open { Rectangle().fill(Ink.red).frame(width: 3) } }.overlay(Rectangle().strokeBorder(Ink.line)) }
}

/// "Left" means one door here and its mirror image there, so the two are shown and somebody points at one.
private struct HandQuestion: View {
    var list: DoorList
    var change: (DoorList) -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Which door does this list call left?").font(.text(17, .semibold)).foregroundStyle(Ink.white)
            Text("People mean opposite doors by that word. Ask whoever wrote the list if you aren't sure.").font(.text(14, .regular, .footnote)).foregroundStyle(Ink.dim).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                ForEach(Closing.allCases, id: \.self) { c in
                    Button { change(list.calling(left: c)); Touch.pick() } label: {
                        VStack(spacing: 6) { SwingGlyph(kind: .single, closing: c, wall: Ink.white).frame(height: 62); Text(HandNaming.plain(c)).font(.text(13, .medium, .footnote)).multilineTextAlignment(.center).foregroundStyle(Ink.white) }
                            .frame(maxWidth: .infinity).padding(10).background(Ink.raised).overlay(Rectangle().strokeBorder(list.left == c ? Ink.red : Ink.stroke, lineWidth: list.left == c ? 3 : 1))
                            .overlay(alignment: .topTrailing) { if list.left == c { Image(systemName: "checkmark").font(.system(size: 13, weight: .bold)).foregroundStyle(.black).frame(width: 26, height: 26).background(Ink.red) } }
                    }
                    .buttonStyle(.plain).accessibilityIdentifier("left is \(c.rawValue)").accessibilityAddTraits(list.left == c ? .isSelected : [])
                }
            }
        }
        .modifier(Framed(open: list.left == nil))
    }
}

private struct LineCard: View {
    var list: DoorList
    var l: DoorList.Line
    var change: (DoorList) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                SwingGlyph(kind: l.kind, closing: shown ?? .clockwise, open: shown == nil && l.kind == .single ? 0 : 1, color: l.question == nil ? Ink.red : Ink.dim, wall: Ink.dim).frame(width: 40, height: 36)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) { if let t = l.tag { TagChip(text: t) }; Text(verbatim: "\(Int(l.width.rounded())) × \(Int(l.height.rounded()))").font(.figure(17, .bold)).foregroundStyle(Ink.white).lineLimit(1).minimumScaleFactor(0.7) }
                    Text([Dimension.feetText(l.width) + " × " + Dimension.feetText(l.height), l.kind == .single ? nil : l.kind.title.lowercased(), hands, l.make].compactMap { $0 }.joined(separator: ", ")).font(.text(14, .regular, .footnote)).foregroundStyle(Ink.dim).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 4)
                Text("× \(l.quantity)").font(.display(20, .title3)).foregroundStyle(l.quantityIsGiven ? Ink.white : Ink.dim).accessibilityLabel(l.quantityIsGiven ? "\(l.quantity)" : "\(l.quantity), as no number is given")
            }
            if let q = l.question {
                Text(q.text).font(.text(16, .semibold)).foregroundStyle(Ink.redText).fixedSize(horizontal: false, vertical: true)
                Flow(spacing: 8) { ForEach(q.answers, id: \.self) { a in Button(a.title) { change(list.replacing(l.id, with: a.line)); Touch.pick() }.buttonStyle(LineButton()) } }
            }
        }
        .modifier(Framed(open: l.question != nil)).accessibilityElement(children: l.question == nil ? .combine : .contain)
        .contextMenu { Button("Leave this line out", role: .destructive) { change(list.replacing(l.id, with: "")) } }
    }

    private var hands: String? {
        let out = [(l.left, "left"), (l.right, "right"), (l.clockwise, "clockwise"), (l.anticlockwise, "anticlockwise")].filter { $0.0 > 0 }.map { "\($0.0)\u{A0}\($0.1)" }
        return out.isEmpty ? nil : out.joined(separator: " ")
    }
    /// The hand most of them have, once it is known what the words mean.
    private var shown: Closing? {
        let cw = l.clockwise + (list.left == .clockwise ? l.left : list.left == .anticlockwise ? l.right : 0), acw = l.anticlockwise + (list.left == .clockwise ? l.right : list.left == .anticlockwise ? l.left : 0)
        return cw + acw == 0 ? nil : cw >= acw ? .clockwise : .anticlockwise
    }
}
