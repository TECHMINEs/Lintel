import LintelCore
import SwiftUI

/// Doors that should look alike, side by side. Whatever doesn't belong is marked, and the rest are accepted together.
struct CheckSheet: View {
    var project: ProjectModel
    /// On an iPad or a Mac more doors fit on a page, and more of them make the odd one easier to see.
    var roomy = false
    /// Called with the doors that were marked, by their numbers across the set.
    var done: ([Int]) -> Void

    @State private var pages: [[Batch]] = []
    @State private var at = 0
    /// Doors somebody wants to look at more closely.
    @State private var odd: Set<Int> = []
    @State private var checked = 0
    /// The last door of the page has been on the screen. Before that nobody can say that all of them are right.
    @State private var seen = false
    @State private var cuts = Cuts()
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var letters

    var body: some View {
        VStack(spacing: 0) {
            if pages.indices.contains(at) { page(pages[at]) } else { finished }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity).background(Ink.floor)
        .onAppear { if pages.isEmpty { pages = project.takeoff.pages(of: roomy ? 20 : 12) } }
        .onDisappear { cuts.stop() }
    }

    private func page(_ p: [Batch]) -> some View {
        let all = p.flatMap(\.openings), wrong = all.filter(odd.contains), right = all.count - wrong.count
        return VStack(spacing: 0) {
            head(p)
            ScrollViewReader { scroll in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 18) {
                    ForEach(p) { b in
                        VStack(alignment: .leading, spacing: 8) {
                            if !b.isDoubtful { title(b) }
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: letters.isAccessibilitySize ? 150 : 106, maximum: 190), spacing: 10)], alignment: .leading, spacing: 10) { ForEach(b.openings, id: \.self) { id in cell(id, b) } }
                        }
                    }
                    Color.clear.frame(height: 1).id("end").onAppear { seen = true }
                }
                .padding(16)
            }
            .id(at)
            VStack(spacing: 8) {
                Button(action: { if seen { accept(all) } else { withAnimation { scroll.scrollTo("end", anchor: .bottom) } } }) { Text(!seen ? "See the rest" : right == 0 ? "None of these" : wrong.isEmpty ? (right == 1 ? "It is right" : "All \(right) are right") : "The other \(right) \(right == 1 ? "is" : "are") right").frame(maxWidth: .infinity) }
                    .buttonStyle(SolidButton()).keyboardShortcut(.defaultAction)
                    .accessibilityIdentifier("all right")
                HStack { Button("Later") { next() }.buttonStyle(LineButton()).accessibilityIdentifier("later"); Spacer(); Button("Finish") { done(odd.sorted()) }.buttonStyle(LineButton()).accessibilityIdentifier("finish check") }
            }
            .padding(.horizontal, 16).padding(.vertical, 12).background(Ink.panel).overlay(alignment: .top) { Rectangle().fill(Ink.line).frame(height: 1) }
            }
        }
        .task(id: "\(at) \(scheme)") { await cuts.make(all, project, dark: scheme == .dark) }
    }

    private func head(_ p: [Batch]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(p[0].isDoubtful ? "Are these doors?" : "Do these look right?").font(.display(24)).foregroundStyle(Ink.white).accessibilityAddTraits(.isHeader)
            Text(p[0].isDoubtful ? "Lintel isn't sure of them. Mark whatever isn't one." : "Mark any door that looks different from the others, or wrong.").font(.text(14)).foregroundStyle(Ink.dim).fixedSize(horizontal: false, vertical: true)
            ProgressView(value: Double(at), total: Double(max(1, pages.count))).tint(Ink.red).accessibilityLabel("Page \(at + 1) of \(pages.count)")
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading).background(Ink.panel).overlay(alignment: .bottom) { Rectangle().fill(Ink.line).frame(height: 1) }
    }

    /// What every door of a group should be.
    private func title(_ b: Batch) -> some View {
        HStack(alignment: .center, spacing: 10) {
            if let h = b.hand { SwingGlyph(kind: b.kind, closing: h, wall: Ink.white).frame(width: 34, height: 31) }
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: "\(b.tag ?? "No tag"), \(b.kind.title.lowercased()) \(Int(b.width)) × \(Int(b.height))").font(.text(16, .semibold)).foregroundStyle(Ink.white).fixedSize(horizontal: false, vertical: true)
                if let h = b.hand { Text(HandNaming.plain(h)).font(.text(13)).foregroundStyle(Ink.dim).fixedSize(horizontal: false, vertical: true) }
            }
        }
        .accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
    }

    private func cell(_ id: Int, _ b: Batch) -> some View {
        let isOdd = odd.contains(id), o = project.takeoff.openings.first { $0.id == id }, place = project.takeoff.locate(id)
        // The size to order may come from the schedule while the door is drawn at another.
        let drawn = o.flatMap { o in o.scheduled != nil && o.decision.width == nil && abs(o.drawnWidth - b.width) > Checker.tolerance ? "drawn \(Int(o.drawnWidth))" : nil }
        return Button { if isOdd { odd.remove(id) } else { odd.insert(id) } } label: {
            VStack(alignment: .leading, spacing: 4) {
                ZStack {
                    (scheme == .dark ? Color.black : Color.white)
                    if let i = cuts.images[id] { Image(decorative: i, scale: 1).resizable().interpolation(.high) }
                }
                .aspectRatio(1, contentMode: .fit).overlay(Rectangle().strokeBorder(isOdd ? Ink.red : Ink.line, lineWidth: isOdd ? 4 : 1))
                .overlay(alignment: .topTrailing) { if isOdd { Image(systemName: "xmark").font(.system(size: 14, weight: .bold)).foregroundStyle(.black).frame(width: 28, height: 28).background(Ink.red) } }
                Text(drawn ?? "Door \(place.door)").font(.text(12, drawn == nil ? .regular : .semibold)).foregroundStyle(drawn == nil ? Ink.dim : Ink.red).lineLimit(1).minimumScaleFactor(0.7)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityIdentifier("cut \(id)").accessibilityLabel("Door \(place.door)\(project.sheets.count > 1 ? " on \(project.sheets.first { $0.id == place.sheet }?.name ?? "")" : "")\(drawn.map { ", \($0)" } ?? "")")
        .accessibilityValue(isOdd ? "To look at" : "").accessibilityHint("Marks it, to look at on the plan")
    }

    private var finished: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(pages.isEmpty ? "There is nothing left to check" : "\(checked) door\(checked == 1 ? "" : "s") checked").font(.display(28)).foregroundStyle(Ink.white)
            Text(odd.isEmpty ? (pages.isEmpty ? "Every door has been looked at." : "None looked out of place.") : "\(odd.count) stayed open for you to look at on the plan.").foregroundStyle(Ink.body)
            Button(odd.isEmpty ? "Back" : "Look at \(odd.count == 1 ? "it" : "them")") { done(odd.sorted()) }.buttonStyle(SolidButton()).accessibilityIdentifier("finish check")
        }
        .padding(28).frame(maxWidth: 460, maxHeight: .infinity, alignment: .center)
    }

    private func accept(_ all: [Int]) {
        let right = all.filter { !odd.contains($0) }
        project.accept(right); checked += right.count; next()
    }
    private func next() { seen = false; at += 1 }
}

/// Pictures of doors, made away from the screen.
@MainActor @Observable final class Cuts {
    private(set) var images: [Int: CGImage] = [:]
    @ObservationIgnored private var isDark: Bool?
    @ObservationIgnored private var isStopped = false

    func stop() { isStopped = true; images = [:] }

    func make(_ ids: [Int], _ p: ProjectModel, dark: Bool) async {
        if isDark != dark { images = [:]; isDark = dark }
        // Only the page in front is kept, so that a building of a thousand doors takes no more memory than one flat.
        images = images.filter { ids.contains($0.key) }
        let t = p.takeoff, work = ids.filter { images[$0] == nil }.compactMap { id -> (Int, Door, PlanRenderer)? in
            let at = t.locate(id)
            guard let s = p.sheets.first(where: { $0.id == at.sheet }), let r = s.renderer, let o = s.openings.first(where: { $0.id == at.door }) else { return nil }
            return (id, o.door, r)
        }
        for (id, d, r) in work {
            if isStopped || Task.isCancelled { return }
            let i = await Task.detached(priority: .userInitiated) { r.picture(of: d, side: 300, dark: dark) }.value
            if isDark == dark { images[id] = i }
        }
    }
}

extension ProjectModel {
    /// Accepts doors a person has looked at, on whichever sheets they are, as one change.
    func accept(_ ids: [Int]) {
        guard !ids.isEmpty else { return }
        let bySheet = Dictionary(grouping: ids.map { takeoff.locate($0) }, by: \.sheet)
        change("Accept \(ids.count) door\(ids.count == 1 ? "" : "s")") { for (id, list) in bySheet { sheets.first { $0.id == id }?.quietly(list.map(\.door)) { $0.review = .accepted } } }
    }

    /// Goes to a door by its number across the set.
    func look(atDoor id: Int, _ control: CanvasControl) {
        let at = takeoff.locate(id)
        current = sheets.firstIndex { $0.id == at.sheet } ?? current
        mode = .plan
        sheet?.selection = at.door
        control.send(.show(at.door))
    }
}
