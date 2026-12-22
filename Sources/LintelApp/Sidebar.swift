import LintelCore
import SwiftUI

struct Sidebar: View {
    var project: ProjectModel
    @Bindable var sheet: SheetModel
    var control: CanvasControl
    @State private var showing: Pane = .doors

    enum Pane { case doors, issues }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                tab(.doors, "Doors", sheet.openings.filter(\.isOrdered).count)
                tab(.issues, "To settle", sheet.findings.count)
            }
            .frame(height: 42)
            Rule()
            if showing == .doors { doors } else { issues }
        }
        .background(Ink.floor)
        .onAppear { if sheet.findings.contains(where: { $0.weight == .wrong }) { showing = .doors } }
    }

    private func tab(_ p: Pane, _ name: String, _ n: Int) -> some View {
        Button { showing = p } label: {
            HStack(spacing: 7) {
                Text(name).font(.display(14, .semibold))
                Text("\(n)").font(.figure(12, .medium)).foregroundStyle(p == .issues && n > 0 ? Ink.red : Ink.dim)
            }
            .foregroundStyle(showing == p ? Ink.white : Ink.dim)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .bottom) { Rectangle().fill(showing == p ? Ink.red : .clear).frame(height: 2) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityAddTraits(showing == p ? .isSelected : [])
    }

    // MARK: Doors

    private struct Group: Identifiable { var id: String; var tag: String?; var kind: Door.Kind; var doors: [Opening] }

    private var groups: [Group] {
        Dictionary(grouping: sheet.openings) { o in o.isUnsure ? "" : o.tag ?? "~" + o.door.kind.rawValue }.map { k, v in
            Group(id: k, tag: k.isEmpty ? nil : v[0].tag, kind: v[0].door.kind, doors: v.sorted { $0.id < $1.id })
        }.sorted { a, b in
            if a.id.isEmpty != b.id.isEmpty { return a.id.isEmpty }
            if (a.tag == nil) != (b.tag == nil) { return a.tag != nil }
            return a.id.localizedStandardCompare(b.id) == .orderedAscending
        }
    }

    private var doors: some View {
        ScrollViewReader { scroll in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(groups) { g in
                        HStack(spacing: 10) {
                            if let t = g.tag { TagChip(text: t) } else { Text(g.id.isEmpty ? "Is this a door?" : g.kind == .lift ? "Not ordered" : "No tag").font(.text(12, .semibold)).foregroundStyle(g.id.isEmpty ? Ink.white : Ink.dim) }
                            Text(g.id.isEmpty ? "" : g.kind.title).font(.text(12)).foregroundStyle(Ink.dim)
                            Spacer()
                            Text(verbatim: "\(g.id.isEmpty ? g.doors.count : g.doors.filter(\.isOrdered).count)").font(.figure(13, .bold)).foregroundStyle(Ink.white)
                        }
                        .padding(.horizontal, 14).padding(.top, 16).padding(.bottom, 6)
                        ForEach(g.doors) { o in
                            DoorRow(o: o, chosen: sheet.selection == o.id, flagged: sheet.findings.contains { $0.weight == .wrong && $0.openings.contains(o.id) }) { sheet.selection = o.id }
                                .id(o.id)
                        }
                    }
                    Color.clear.frame(height: 24)
                }
            }
            .onChange(of: sheet.selection) { _, s in if let s { withAnimation(.easeOut(duration: 0.2)) { scroll.scrollTo(s) } } }
        }
    }

    private struct DoorRow: View {
        var o: Opening
        var chosen: Bool
        var flagged: Bool
        var action: () -> Void
        @State private var over = false

        var body: some View {
            Button(action: action) {
                HStack(spacing: 10) {
                    SwingGlyph(kind: o.door.kind, closing: o.closing, open: chosen ? 1 : 0.92, color: o.isOrdered || o.isUnsure ? Ink.red : Ink.stroke).frame(width: 30, height: 28)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(verbatim: "\(Int(o.width.rounded()))").font(.figure(13, .medium)).foregroundStyle(o.isOrdered ? Ink.white : Ink.dim).strikethrough(o.review == .rejected)
                        Text(o.into ?? o.from ?? "Door \(o.id)").font(.text(12)).foregroundStyle(Ink.dim).lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    if flagged { Image(systemName: "exclamationmark").font(.system(size: 11, weight: .black)).foregroundStyle(Ink.red).help("Something about this door needs settling") }
                    else if o.review == .accepted { Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(Ink.good).help("Checked") }
                    else if o.isUnsure { Text("?").font(.figure(13, .bold)).foregroundStyle(Ink.dim).help("Lintel isn't sure this is a door") }
                }
                .padding(.horizontal, 14).padding(.vertical, 5)
                .background(chosen ? Ink.raised : over ? Ink.panel : .clear)
                .overlay(alignment: .leading) { Rectangle().fill(chosen ? Ink.red : .clear).frame(width: 3) }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).onHover { over = $0 }
            .accessibilityLabel("Door \(o.id), \(o.tag ?? "no tag"), \(Int(o.width)) millimetres, \(o.door.kind.title)")
        }
    }

    // MARK: Things to settle

    private var issues: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if sheet.findings.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Nothing to settle").font(.display(17, .semibold)).foregroundStyle(Ink.white)
                        Text("Sizes, tags and counts agree with each other.").foregroundStyle(Ink.dim)
                    }.padding(18)
                }
                ForEach([Finding.Weight.wrong, .check, .note], id: \.self) { w in
                    let list = sheet.findings.filter { $0.weight == w }
                    if !list.isEmpty {
                        Text(w == .wrong ? "Would make a wrong door" : "Worth a look").font(.text(12, .semibold)).foregroundStyle(w == .wrong ? Ink.red : Ink.dim)
                            .padding(.horizontal, 16).padding(.top, 18).padding(.bottom, 4)
                        ForEach(list) { f in IssueRow(f: f) { look(f) } }
                    }
                }
                Color.clear.frame(height: 24)
            }
        }
    }

    private func look(_ f: Finding) {
        if let id = f.openings.first { sheet.selection = id; control.send(.show(id)) } else if let p = f.spot { sheet.selection = nil; control.send(.look(p)) }
    }

    private struct IssueRow: View {
        var f: Finding
        var action: () -> Void
        @State private var over = false
        var body: some View {
            Button(action: action) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(f.title).font(.text(13, .semibold)).foregroundStyle(Ink.white).fixedSize(horizontal: false, vertical: true)
                    Text(f.detail).font(.text(12)).foregroundStyle(Ink.dim).fixedSize(horizontal: false, vertical: true)
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16).padding(.vertical, 9).background(over ? Ink.panel : .clear).contentShape(Rectangle())
            }
            .buttonStyle(.plain).onHover { over = $0 }
        }
    }
}
