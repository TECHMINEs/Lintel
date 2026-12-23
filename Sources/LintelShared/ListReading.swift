import LintelCore
import SwiftUI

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
                    Text("Not understood").font(.text(16, .semibold)).foregroundStyle(Ink.alarm); Text(s).font(.figure(14, .regular, .footnote)).foregroundStyle(Ink.white)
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
    private func note(_ s: String) -> some View { Text(s).foregroundStyle(Ink.alarm).fixedSize(horizontal: false, vertical: true).modifier(Framed(open: true)) }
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
                Text(q.text).font(.text(16, .semibold)).foregroundStyle(Ink.alarm).fixedSize(horizontal: false, vertical: true)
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
