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
                tab(.issues, "To settle", project.local.issues.count)
            }
            .frame(height: 42)
            Rule()
            if showing == .doors { doors } else { issues }
        }
        .background(Ink.floor)
        .onChange(of: showing) { _, _ in sheet.pointed = [] }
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

    /// Doors that something serious is said about. Not being checked yet is true of all of them at first, so it doesn't count.
    private var flagged: Set<Int> { Set(project.local.issues.filter { $0.need != nil && $0.fix != .accept && $0.finding != nil }.flatMap(\.openings)) }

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
                            DoorRow(o: o, chosen: sheet.selection == o.id, flagged: flagged.contains(o.id)) { sheet.selection = o.id }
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
                    SwingGlyph(kind: o.door.kind, closing: o.hand, share: o.door.share, open: chosen ? 1 : 0.92, color: o.isOrdered || o.isUnsure ? Ink.red : Ink.stroke).frame(width: 30, height: 28)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(verbatim: "\(Int(o.width.rounded()))").font(.figure(13, .medium)).foregroundStyle(o.isOrdered ? Ink.white : Ink.dim).strikethrough(o.review == .rejected)
                        Text(o.into ?? o.from ?? "Door \(o.id)").font(.text(12)).foregroundStyle(Ink.dim).lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    if flagged { Image(systemName: "exclamationmark").font(.system(size: 11, weight: .black)).foregroundStyle(Ink.red).help("Something about this door needs settling") }
                    else if o.isAccepted { Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(Ink.good).help("Checked") }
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
            VStack(alignment: .leading, spacing: 0) {
                if project.local.issues.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Nothing to settle").font(.display(17, .semibold)).foregroundStyle(Ink.white)
                        Text("Every door has been checked, and sizes, tags and counts agree.").foregroundStyle(Ink.dim).fixedSize(horizontal: false, vertical: true)
                    }.padding(18)
                }
                IssueList(project: project, takeoff: project.local, control: control)
                Color.clear.frame(height: 24)
            }
        }
    }
}
