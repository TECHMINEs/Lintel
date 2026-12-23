import LintelCore
import SwiftUI

/// A walk through the building with a tape measure: every door of the order, room by room, and what the tape says.
///
/// What is typed here is kept beside the drawn size and never replaces it by itself. Where the two differ, the order waits until
/// somebody has chosen.
struct SitePage: View {
    var project: ProjectModel
    @State private var onlyOpen = false

    var body: some View {
        let t = project.takeoff, doors = t.openings.filter { $0.isOrdered && $0.door.kind != .lift }, done = doors.filter(\.isMeasured), off = done.filter { $0.siteGap(project.rules) != nil }
        let rooms = Dictionary(grouping: doors.filter { !onlyOpen || !$0.isMeasured }) { $0.into ?? $0.from ?? "Room not named" }.sorted { $0.key < $1.key }
        List {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Text("\(done.count) of \(doors.count) openings measured").font(.display(22)).foregroundStyle(Ink.white)
                    ProgressView(value: Double(done.count), total: Double(max(1, doors.count))).tint(Ink.red)
                    Text(off.isEmpty ? (done.isEmpty ? "Measure each opening between the walls, at its narrowest, before anything is cut." : "Everything measured so far fits.") : "\(off.count) \(off.count == 1 ? "doesn't" : "don't") fit what is ordered.").font(.text(14, .regular, .footnote)).foregroundStyle(off.isEmpty ? Ink.dim : Ink.redText)
                    Toggle("Only those left to measure", isOn: $onlyOpen).tint(Ink.red)
                }
            }
            ForEach(rooms, id: \.key) { room, list in Section(room.capitalized) { ForEach(list) { SiteRow(project: project, o: $0) } } }
        }
        .listStyle(.insetGrouped).scrollContentBackground(.hidden).background(Ink.floor).navigationTitle("On site").navigationBarTitleDisplayMode(.inline)
    }
}

private struct SiteRow: View {
    var project: ProjectModel
    var o: Opening

    var body: some View {
        let z = o.size(project.rules), gap = o.siteGap(project.rules)
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                SwingGlyph(kind: o.door.kind, closing: o.hand, share: o.door.share).frame(width: 34, height: 30)
                VStack(alignment: .leading, spacing: 1) {
                    Text(o.tag ?? "Door \(project.takeoff.locate(o.id).door)").font(.text(17, .semibold)).foregroundStyle(Ink.white)
                    Text(verbatim: "Ordered \(Int(z.width)) × \(Int(z.height))").font(.text(14, .regular, .footnote)).foregroundStyle(Ink.dim)
                }
                Spacer(minLength: 0)
                if o.isMeasured { Image(systemName: gap == nil ? "checkmark.square.fill" : "exclamationmark.square.fill").foregroundStyle(gap == nil ? Ink.good : Ink.redText).accessibilityLabel(gap == nil ? "Fits" : "Doesn't fit") }
            }
            HStack(alignment: .top, spacing: 10) { field("Width", o.decision.site?.width, 300...8000) { $0.width = $1 }; field("Height", o.decision.site?.height, 1200...6000) { $0.height = $1 } }
            if let gap {
                Text(gap + ".").font(.text(15, .medium, .subheadline)).foregroundStyle(Ink.redText)
                Flow {
                    Button("Order what was measured") { settle(true) }.buttonStyle(LineButton(active: true))
                    Button("Keep the size") { settle(false) }.buttonStyle(LineButton())
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func field(_ name: String, _ v: Double?, _ r: ClosedRange<Double>, _ put: @escaping (inout SiteSize, Double?) -> Void) -> some View {
        SiteField(name: name, value: v.map { "\(Int($0.rounded()))" } ?? "", fault: { $0.isEmpty || Typed.length($0, r) != nil ? nil : "\(Int(r.lowerBound)) to \(Int(r.upperBound)) mm" }) { s in
            edit("Measure on site") { o in
                var site = o.decision.site ?? SiteSize()
                put(&site, Typed.length(s, r)); site.on = .now; site.isOverruled = false
                o.decision.site = site.width == nil && site.height == nil ? nil : site
            }
        }
    }
    private func settle(_ measured: Bool) { edit(measured ? "Order what was measured" : "Keep the size") { $0.settleSite(measured: measured) }; Touch.done() }
    private func edit(_ name: String, _ body: (inout Opening) -> Void) {
        let at = project.takeoff.locate(o.id)
        project.sheets.first { $0.id == at.sheet }?.edit(at.door, name, body)
    }
}

/// A large figure to type with one thumb.
private struct SiteField: View {
    var name: String, value: String
    var fault: (String) -> String?
    var apply: (String) -> Void
    @State private var text = ""
    @State private var wrong: String?
    @FocusState private var on: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(name).font(.text(13, .regular, .footnote)).foregroundStyle(Ink.dim).accessibilityHidden(true)
            TextField("mm", text: $text).font(.figure(22, .bold)).foregroundStyle(Ink.white).keyboardType(.numbersAndPunctuation).autocorrectionDisabled().focused($on).submitLabel(.done).onSubmit(commit)
                .padding(.horizontal, 10).frame(minHeight: 50).background(Ink.floor).overlay(Rectangle().strokeBorder(wrong != nil ? Ink.redText : on ? Ink.white : Ink.stroke)).accessibilityLabel("\(name) on site, in millimetres")
            if let wrong { Text(wrong).font(.text(12, .regular, .caption)).foregroundStyle(Ink.redText) }
        }
        .onAppear { text = value }.onChange(of: value) { _, v in text = v; wrong = nil }.onChange(of: on) { _, f in if !f { commit() } }
    }
    private func commit() {
        let t = text.trimmingCharacters(in: .whitespaces)
        guard t != value else { wrong = nil; return }
        wrong = fault(t)
        if wrong == nil { apply(t); Touch.pick() } else { Touch.wrong() }
    }
}
