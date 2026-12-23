import LintelCore
import SwiftUI

/// The doors as an order: lines, money, and the documents that go out.
struct OrderPage: View {
    var project: ProjectModel
    var control: CanvasControl
    var close: () -> Void

    /// Wide enough for the longest word under a figure, whatever size the letters are.
    @ScaledMetric(relativeTo: .footnote) private var cell = 96.0
    var body: some View {
        let t = project.takeoff, o = t.order
        NavigationStack {
            List {
                if let now = project.newer { Outdated(project: project, now: now) }
                Section { totals(o); StatusMark(isFinal: t.isFinal(.order), text: t.status(.order)) }
                if project.sheets.count > 1 { SheetSection(project: project) }
                if o.lines.isEmpty { Section { Text(t.emptiness) } } else {
                    Section("Doors to order") { ForEach(o.lines) { l in NavigationLink { PricePage(project: project, l: l) } label: { LineRow(project: project, l: l) } } }
                }
                if Switches.shared.isOn(.suppliers) { Section { SupplierPicker(project: project) } footer: { Text("Every document then uses this supplier's own words for the two hands.") } }
                Section("Documents") {
                    ForEach(ProjectModel.Export.allCases) { e in NavigationLink { DocumentPage(project: project, e: e) } label: { DocumentRow(project: project, e: e, t: t) } }
                }
                Section("Behind the order") {
                    NavigationLink { SitePage(project: project) } label: { row("On site", "\(o.lines.isEmpty ? 0 : t.openings.filter { $0.isOrdered && $0.isMeasured }.count) of \(t.openings.filter(\.isOrdered).count) measured", "ruler.fill") }.accessibilityIdentifier("on site")
                    NavigationLink { TermsPage(project: project) } label: { row("Quotation and GST", t.quote.map { $0.isComplete ? $0.payable.text(short: true) : "\($0.missing.count) without a price" } ?? "", "indianrupeesign") }.accessibilityIdentifier("quotation")
                    NavigationLink { CutPage(project: project) } label: { row("Cutting the frames", o.lines.isEmpty ? "" : "\(t.cutting.bars) lengths", "ruler") }.accessibilityIdentifier("cutting")
                    NavigationLink { FittingsPage(project: project) } label: { row("Fittings", "\(t.fittings.reduce(0) { $0 + $1.quantity }) pieces", "lock") }.accessibilityIdentifier("fittings")
                    NavigationLink { WorkshopPage(project: project) } label: { row("Workshop and rates", project.rules.confirmed ? "" : "to confirm", "wrench.adjustable") }.accessibilityIdentifier("workshop")
                }
                if !t.excluded.isEmpty { LeftOut(project: project, control: control, t: t) }
            }
            .listStyle(.insetGrouped).scrollContentBackground(.hidden).background(Ink.floor).navigationTitle("Order").toolbar { PlanBar(project: project, close: close) }
        }
    }

    private func row(_ name: String, _ value: String, _ icon: String) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack { Label(name, systemImage: icon).foregroundStyle(Ink.white); Spacer(); Text(value).foregroundStyle(Ink.dim) }.lineLimit(1)
            VStack(alignment: .leading) { Label(name, systemImage: icon).foregroundStyle(Ink.white); Text(value).foregroundStyle(Ink.dim) }
        }
    }

    private func totals(_ o: Order) -> some View {
        let c = o.counts
        return LazyVGrid(columns: [GridItem(.adaptive(minimum: cell), alignment: .leading)], alignment: .leading, spacing: 14) {
            figure("\(c.openings)", c.openings == 1 ? "door" : "doors", true); figure("\(c.leaves)", c.leaves == 1 ? "leaf to make" : "leaves to make")
            figure(o.leafSqFt.formatted(.number.precision(.fractionLength(0))), "sq ft of leaf"); figure(o.frameFt.formatted(.number.precision(.fractionLength(0))), "ft of frame"); figure("\(o.hinges)", "hinges")
        }
    }
    private func figure(_ v: String, _ name: String, _ big: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 0) { Text(v).font(.display(28, .title)).foregroundStyle(big ? Ink.redText : Ink.white); Text(name).font(.text(13, .regular, .footnote)).foregroundStyle(Ink.dim) }.accessibilityElement(children: .combine)
    }
}

private struct LineRow: View {
    var project: ProjectModel
    var l: OrderLine
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            SwingGlyph(kind: l.kind, closing: l.anticlockwise > l.clockwise ? .anticlockwise : .clockwise, share: l.share, wall: Ink.dim).frame(width: 36, height: 32)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) { Text(l.tag ?? "No tag").font(.text(17, .semibold)).foregroundStyle(l.tag == nil ? Ink.dim : Ink.white); Text(l.kind.title).font(.text(14, .regular, .footnote)).foregroundStyle(Ink.dim) }
                Text(verbatim: "\(Int(l.width)) × \(Int(l.height))\(l.heightAssumed ? " *" : "")").font(.figure()).foregroundStyle(Ink.white)
                Text(hands).font(.text(14, .regular, .footnote)).foregroundStyle(l.unhanded > l.hungOnSite && !l.isBoughtIn && l.withoutHand != nil ? Ink.redText : Ink.body)
                if let m = l.make { Text(m).font(.text(14, .regular, .footnote)).foregroundStyle(Ink.dim) }
                if l.heightAssumed { Text("* Your usual height. The drawing gives none.").font(.text(12, .regular, .caption)).foregroundStyle(Ink.dim) }
            }
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: 3) {
                Text("× \(l.quantity)").font(.display(20, .title3)).foregroundStyle(Ink.white)
                Text(l.amount?.text(short: true) ?? "Set price").font(.figure(14, .medium, .footnote)).foregroundStyle(l.amount == nil ? Ink.redText : Ink.body)
            }
        }
        .accessibilityElement(children: .combine)
    }
    private var hands: String {
        if l.clockwise + l.anticlockwise == 0 { return l.isBoughtIn ? "Bought in complete" : l.kind == .double ? "Pair, no hand" : l.withoutHand.map { $0.prefix(1).uppercased() + $0.dropFirst() } ?? "No hand" }
        var out: [String] = []
        if l.clockwise > 0 { out.append(project.naming.count(l.clockwise, .clockwise)) }
        if l.anticlockwise > 0 { out.append(project.naming.count(l.anticlockwise, .anticlockwise)) }
        if let rest = l.withoutHand { out.append(rest) }
        // A number is never left at the end of a line without its word.
        return out.map { $0.replacingOccurrences(of: " ", with: "\u{A0}") }.joined(separator: ", ")
    }
}

private struct Outdated: View {
    var project: ProjectModel
    var now: Setup
    var body: some View {
        Section {
            let old = project.order.goods, new = project.newerGoods ?? .zero
            Text("Your workshop's numbers have changed since this was saved").font(.text(17, .semibold)).foregroundStyle(Ink.white)
            Text(old == new ? "This order still uses the ones it was saved with." : "It comes to \(old.text(short: true)) with the ones it was saved with, and \(new.text(short: true)) with today's.")
            Button("Use today's numbers") { project.useNewer() }
            Button("Keep the ones it was saved with") { project.keepOlder() }
        }
    }
}

/// Which sheets the order covers, and how many floors are built to each.
private struct SheetSection: View {
    var project: ProjectModel
    var body: some View {
        Section("Sheets") {
            Toggle("Order every sheet", isOn: Binding(get: { project.wholeSet }, set: { project.coverAll($0) })).tint(Ink.red)
            ForEach(project.sheets) { s in
                VStack(alignment: .leading, spacing: 6) {
                    Toggle(isOn: Binding(get: { !s.isLeftOut }, set: { on in project.change(on ? "Include sheet" : "Leave out sheet") { s.isLeftOut = !on }; if on { Task { await project.readAll() } } })) {
                        VStack(alignment: .leading) { Text(s.name).foregroundStyle(Ink.white); Text(state(s)).font(.text(13, .regular, .footnote)).foregroundStyle(Ink.dim) }
                    }.tint(Ink.red)
                    if !s.isLeftOut { Count(words: "Built on \(s.copies) floor\(s.copies == 1 ? "" : "s")", value: Binding(get: { s.copies }, set: { v in project.change("Change floors") { s.copies = v } }), range: 1...500) }
                }
            }
        }
    }
    private func state(_ s: SheetModel) -> String {
        if s.isLeftOut { return "Left out" }
        switch s.state { case .waiting, .reading: return "Not read yet"; case .failed: return "Couldn't be read"; case .ready: let n = s.openings.filter(\.isOrdered).count; return "\(n) door\(n == 1 ? "" : "s")" }
    }
}

/// Doors that were found and aren't ordered. Nothing disappears without a reason, or without a way back.
private struct LeftOut: View {
    var project: ProjectModel
    var control: CanvasControl
    var t: Takeoff
    var body: some View {
        Section("Found, and not on the order") {
            ForEach(t.excluded, id: \.opening.id) { o, why in
                let at = t.locate(o.id), s = project.sheets.first { $0.id == at.sheet }
                VStack(alignment: .leading, spacing: 6) {
                    Text(o.tag.map { "\($0), \(Int(o.width.rounded())) mm" } ?? "Door \(at.door), \(Int(o.width.rounded())) mm").font(.text(16, .semibold)).foregroundStyle(Ink.white)
                    Text(why.text).font(.text(14, .regular, .footnote)).foregroundStyle(Ink.dim)
                    Flow {
                        Button("Show") { project.current = project.sheets.firstIndex { $0 === s } ?? 0; s?.selection = at.door; control.send(.show(at.door)) }.buttonStyle(LineButton())
                        switch why {
                        case .rejected: Button("Put it back") { s?.edit(at.door, "Put door back") { $0.review = .pending; $0.decision.reason = nil } }.buttonStyle(LineButton())
                        case .doubtful, .otherScale: Button("Accept it") { s?.review(at.door, .accepted) }.buttonStyle(LineButton())
                        case .noFloors: Button("Put it back") { s?.edit(at.door, "Put door back") { $0.decision.copies = nil } }.buttonStyle(LineButton())
                        case .lift: EmptyView()
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Prices

/// One line of the order: what one door costs, and where that comes from.
struct PricePage: View {
    var project: ProjectModel
    var l: OrderLine
    private var line: OrderLine { project.takeoff.order.lines.first { $0.id == l.id } ?? l }
    private var given: LinePrice { project.setup.prices.first { $0.line == l.id } ?? LinePrice(line: l.id) }

    var body: some View {
        let l = line
        Form {
            Section {
                Fact("Opening", l.sizeText)
                Fact("How many", "\(l.quantity)")
                if !l.isBoughtIn { Fact(l.kind == .single ? "Leaf" : "Leaves", l.leaves(project.rules).map { "\(Int($0.width)) × \(Int($0.height))" }.joined(separator: " + ")) }
            }
            Section {
                MoneyEntry(name: "Each", value: given.price, prompt: l.isBoughtIn ? "ask the supplier" : l.rate.known.map { "\($0.text(short: true)) at your rates" } ?? "at your rates") { v in project.price(l) { $0.price = v; $0.isFree = false } }
                Toggle("Free of charge", isOn: Binding(get: { given.isFree }, set: { on in project.price(l) { $0.isFree = on; if on { $0.price = nil } } })).tint(Ink.red)
                Entry("Supplier", given.supplier, prompt: l.isBoughtIn ? "name" : "optional") { v in project.price(l) { $0.supplier = v } }
                Toggle("Price runs out", isOn: Binding(get: { given.validUntil != nil }, set: { on in project.price(l) { $0.validUntil = on ? Calendar.current.date(byAdding: .day, value: 30, to: .now) : nil } })).tint(Ink.red)
                if let d = given.validUntil { DatePicker("Good until", selection: Binding(get: { d }, set: { v in project.price(l) { $0.validUntil = v } }), displayedComponents: .date) }
            } header: { Text("Price") } footer: { Text(l.isBoughtIn ? "Bought in complete, so it has a price of its own." : "Leave this empty to use your rates.") }
            Section { Fact("Together", l.amount?.text() ?? "no price yet", strong: true, warn: l.amount == nil) } footer: { if case .missing(let why) = l.rate { Text(why) } }
        }
        .scrollContentBackground(.hidden).background(Ink.floor).navigationTitle(l.name).navigationBarTitleDisplayMode(.inline)
    }
}

/// An amount in rupees and paise. Empty means it hasn't been set, which is not the same as nothing to pay.
struct MoneyEntry: View {
    var name: String
    var value: Money?
    var prompt = "not set"
    var unit = "₹"
    var apply: (Money?) -> Void
    var body: some View {
        Entry(name, value.map { $0.paise % 100 == 0 ? "\($0.paise / 100)" : String(format: "%d.%02d", $0.paise / 100, $0.paise % 100) } ?? "", prompt: prompt, unit: unit, numbers: true,
              fault: { $0.isEmpty || Money.parse($0) != nil ? nil : "An amount such as 420 or 420.50" }) { apply($0.isEmpty ? nil : Money.parse($0)) }
    }
}

struct NumberEntry: View {
    var name: String, unit: String, range: ClosedRange<Double>
    @Binding var value: Double
    private static func show(_ v: Double) -> String { v == v.rounded() ? String(Int(v)) : String(v) }
    private func read(_ s: String) -> Double? { Double(s.replacingOccurrences(of: ",", with: "")).flatMap { $0.isFinite && range.contains($0) ? $0 : nil } }
    var body: some View {
        Entry(name, Self.show(value), unit: unit, numbers: true, fault: { read($0) == nil ? "Between \(Self.show(range.lowerBound)) and \(Self.show(range.upperBound))" : nil }) { if let v = read($0) { value = v } }
    }
}

/// Who the quotation is for, what comes off, and the tax.
///
/// Every part is a view of its own. As one description the page needed more stack than a phone has.
struct TermsPage: View {
    var project: ProjectModel
    var body: some View {
        Form {
            Section("What it comes to") { QuoteRows(project: project) }
            Section("Tax and discount") { TaxRows(project: project) }
            Section("For") { ClientRows(project: project) }
            Section("From") { FirmRows(project: project) }
            if !project.takeoff.issued.isEmpty { Section("Sent out") { ForEach(project.takeoff.issued) { IssuedRow(i: $0, now: project.takeoff.quotation) } } }
        }
        .scrollContentBackground(.hidden).background(Ink.floor).navigationTitle("Quotation").navigationBarTitleDisplayMode(.inline)
    }
}

private struct QuoteRows: View {
    var project: ProjectModel
    var body: some View {
        let t = project.takeoff, terms = t.setup.terms
        if let q = t.quote {
            Fact(q.isComplete ? "Before tax" : "Priced so far", q.goods.text())
            if q.discount > .zero { Fact("Discount of \(terms.discount.description)%", (.zero - q.discount).text()); Fact("After discount", q.net.text()) }
            Fact("GST at \(terms.gst.description)%", q.tax.text())
            Fact(q.isComplete ? "Total" : "So far", q.payable.text(), strong: true).accessibilityIdentifier("total")
            if !q.isComplete { Text("\(q.missing.count) line\(q.missing.count == 1 ? " has" : "s have") no price yet").foregroundStyle(Ink.redText) }
        } else { Text(t.order.lines.isEmpty ? t.emptiness : "The discount or tax has to be between 0 and 100%.").foregroundStyle(Ink.redText) }
        StatusMark(isFinal: t.isFinal(.quotation), text: t.isFinal(.quotation) ? "Quotation ready" : t.status(.quotation))
    }
}

private struct TaxRows: View {
    var project: ProjectModel
    var body: some View {
        PercentEntry(project: project, name: "GST", path: \.terms.gst)
        Toggle("This is the right GST rate", isOn: project.bind(\.terms.gstConfirmed, "Confirm GST rate")).tint(Ink.red)
        PercentEntry(project: project, name: "Discount", path: \.terms.discount)
        Picker("Round the tax", selection: project.bind(\.terms.rounding, "Change rounding")) { ForEach(TaxRounding.allCases) { Text($0.title).tag($0) } }
    }
}

private struct ClientRows: View {
    var project: ProjectModel
    var body: some View {
        WordEntry(project: project, name: "Client", prompt: "name", path: \.terms.client)
        WordEntry(project: project, name: "Quotation no.", prompt: "optional", path: \.terms.number)
        WordEntry(project: project, name: "Revision", prompt: "optional", path: \.terms.revision)
        Count(words: "Good for \(project.setup.terms.validDays) days", value: project.bind(\.terms.validDays, "Change days"), range: 1...365)
    }
}

private struct FirmRows: View {
    var project: ProjectModel
    var body: some View {
        WordEntry(project: project, name: "Your firm", prompt: "name", path: \.terms.firm)
        WordEntry(project: project, name: "Address", prompt: "optional", path: \.terms.address)
        WordEntry(project: project, name: "GSTIN", prompt: "optional", path: \.terms.gstin)
        WordEntry(project: project, name: "Notes", prompt: "optional", path: \.terms.notes)
    }
}

private struct IssuedRow: View {
    var i: IssuedQuote
    var now: IssuedQuote?
    var body: some View {
        VStack(alignment: .leading) {
            Text(i.label.isEmpty ? "Quotation" : i.label).foregroundStyle(Ink.white)
            Text("\(i.payable.text(short: true)), \(i.date.formatted(date: .abbreviated, time: .omitted))").font(.text(14, .regular, .footnote)).foregroundStyle(Ink.dim)
            if let now {
                let changes = i.changes(to: now)
                if changes.isEmpty { Text("Nothing has changed since.").font(.text(14, .regular, .footnote)).foregroundStyle(Ink.good) }
                ForEach(changes, id: \.self) { Text($0).font(.text(14, .regular, .footnote)).foregroundStyle(Ink.redText) }
            }
        }
    }
}

private struct WordEntry: View {
    var project: ProjectModel
    var name: String, prompt: String, path: WritableKeyPath<Setup, String>
    var body: some View { Entry(name, project.setup[keyPath: path], prompt: prompt) { project.setUp(path, $0, "Change \(name.lowercased())") } }
}

private struct PercentEntry: View {
    var project: ProjectModel
    var name: String, path: WritableKeyPath<Setup, Decimal>
    private func read(_ s: String) -> Decimal? { s.range(of: #"^\d{1,3}(\.\d{1,2})?$"#, options: .regularExpression) == nil ? nil : Decimal(string: s, locale: Locale(identifier: "en_US_POSIX")).flatMap { $0 >= 0 && $0 <= 100 ? $0 : nil } }
    var body: some View { Entry(name, "\(project.setup[keyPath: path])", unit: "%", numbers: true, fault: { read($0) == nil ? "Between 0 and 100" : nil }) { if let v = read($0) { project.setUp(path, v, "Change \(name)") } } }
}

// MARK: - The workshop

/// Every bar of frame timber drawn to scale, with what to cut from it.
struct CutPage: View {
    var project: ProjectModel
    var body: some View {
        let t = project.takeoff, c = t.cutting, longest = c.patterns.map(\.stock).max() ?? 1
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if c.patterns.isEmpty { Text(t.order.lines.isEmpty ? t.emptiness : "There are no frames to cut.") } else {
                    Text("\(c.bars) lengths, \(c.waste.formatted(.percent.precision(.fractionLength(1)))) left over").font(.display(20, .title3)).foregroundStyle(Ink.white)
                    StatusMark(isFinal: t.isFinal(.cutting), text: t.status(.cutting))
                    ForEach(c.patterns) { p in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(verbatim: "\(p.count) × \(Int(p.stock)) mm\(p.owned ? ", from your rack" : ", \(Int((p.stock / 304.8).rounded())) ft")").font(.text(16, .semibold)).foregroundStyle(Ink.white)
                            GeometryReader { g in
                                HStack(spacing: 2) {
                                    ForEach(Array(p.pieces.enumerated()), id: \.offset) { _, x in
                                        Text(verbatim: "\(Int(x.length.rounded()))").font(.figure(12, .medium, .caption2)).lineLimit(1).minimumScaleFactor(0.5).foregroundStyle(x.name == "head" ? .black : Ink.white)
                                            .frame(width: max(2, x.length / longest * g.size.width - 2), height: 32).background(x.name == "head" ? Ink.red : Ink.raised).overlay(Rectangle().strokeBorder(Ink.stroke.opacity(0.5)))
                                    }
                                }
                                .frame(width: p.stock / longest * g.size.width, alignment: .leading).background(Ink.panel).overlay(Rectangle().strokeBorder(Ink.stroke, style: StrokeStyle(lineWidth: 1, dash: [3, 3])))
                            }
                            .frame(height: 32)
                            Text(p.pieces.map { "\($0.name) \(Int($0.length.rounded()))\($0.tag.map { " for \($0)" } ?? "")" }.joined(separator: ", ") + ". \(Int(p.offcut.rounded())) mm left.").font(.text(13, .regular, .footnote)).foregroundStyle(Ink.dim)
                        }
                        .accessibilityElement(children: .combine)
                    }
                    HStack(spacing: 16) { key(Ink.raised, "Posts"); key(Ink.red, "Heads") }
                }
                if !c.tooLong.isEmpty { Text("\(c.tooLong.count == 1 ? "One piece is" : "\(c.tooLong.count) pieces are") longer than any timber length you keep.").foregroundStyle(Ink.redText) }
                if !c.short.isEmpty { Text("There isn't enough timber for \(c.short.count == 1 ? "one piece" : "\(c.short.count) pieces").").foregroundStyle(Ink.redText) }
            }
            .padding(18).frame(maxWidth: 900, alignment: .leading).frame(maxWidth: .infinity)
        }
        .background(Ink.floor).navigationTitle("Cutting").navigationBarTitleDisplayMode(.inline)
    }
    private func key(_ c: Color, _ s: String) -> some View { HStack(spacing: 6) { Rectangle().fill(c).frame(width: 16, height: 12).overlay(Rectangle().strokeBorder(Ink.stroke)); Text(s).font(.text(14, .regular, .footnote)).foregroundStyle(Ink.dim) } }
}

struct FittingsPage: View {
    var project: ProjectModel
    var body: some View {
        let t = project.takeoff
        List {
            Section("To buy") { ForEach(t.fittings) { f in Fact(f.name, "\(f.quantity)", warn: f.name == FittingList.unknownLock) } }
            Section {
                ForEach(project.setup.locks.indices, id: \.self) { i in
                    let r = project.setup.locks[i]
                    Entry(r.room.isEmpty ? "Any other room" : r.room, r.lock, prompt: "none") { v in project.change("Change lock rule") { var s = project.setup; s.locks[i].lock = v; project.replaceSetup(s) } }
                }
            } header: { Text("Lock by room") } footer: { Text("The first match wins, on either side of the door. A lock you choose for one door is never changed by these.") }
        }
        .scrollContentBackground(.hidden).background(Ink.floor).navigationTitle("Fittings").navigationBarTitleDisplayMode(.inline)
    }
}

struct WorkshopPage: View {
    var project: ProjectModel
    private typealias Number = (name: String, path: WritableKeyPath<Setup, Double>, unit: String, range: ClosedRange<Double>)
    var body: some View {
        Form {
            if !project.rules.confirmed {
                Section { VStack(alignment: .leading, spacing: 12) { Text("These are common sizes to start from. Change what differs, then say they are yours.").foregroundStyle(Ink.white); Button("These are mine") { project.setUp(\.rules.confirmed, true, "Confirm workshop numbers"); Touch.done() }.buttonStyle(SolidButton()).accessibilityIdentifier("these are mine") }.padding(.vertical, 6) }
            }
            ForEach(project.rules.problems, id: \.self) { Text($0).foregroundStyle(Ink.redText) }
            Section { rate("Leaf", "₹/sq ft", \.rules.leafRate); rate("Frame", "₹/ft", \.rules.frameRate); rate("Hinge", "₹ each", \.rules.hingeRate) } header: { Text("Your rates") } footer: { Text("Empty means not set, and then nothing is priced. Type 0 for something you don't charge for.") }
            group("Frame", [("Face", \.rules.frameFace, "mm", 20...200), ("Depth", \.rules.frameDepth, "mm", 40...400), ("Rebate", \.rules.rebate, "mm", 0...40)])
            group("Leaf", [("Gap around", \.rules.gap, "mm", 0...15), ("Gap at the floor", \.rules.floorGap, "mm", 0...40), ("Usual height", \.rules.usualHeight, "mm", 1500...4000), ("Round widths to", \.rules.widthStep, "mm", 1...100)])
            group("Hinges to a leaf", [("Usually", \.rules.hinges, "each", 1...8), ("Taller doors", \.rules.tallHinges, "each", 1...8), ("Taller means over", \.rules.tallFrom, "mm", 1500...4000)])
            group("Cutting", [("Extra on posts", \.rules.postExtra, "mm", 0...500), ("Saw cut", \.rules.kerf, "mm", 0...12), ("Squaring a bar", \.rules.endTrim, "mm", 0...100)])
            Section("Timber lengths you can buy") {
                ForEach(6..<21, id: \.self) { ft in
                    let mm = [6: 1830.0, 7: 2130, 8: 2440, 9: 2740, 10: 3050, 11: 3350, 12: 3660, 13: 3960, 14: 4270, 15: 4570, 16: 4880, 17: 5180, 18: 5490, 19: 5790, 20: 6100][ft]!
                    Toggle(isOn: Binding(get: { project.rules.stock.contains(mm) }, set: { on in project.setUp(\.rules.stock, on ? (project.rules.stock + [mm]).sorted() : project.rules.stock.filter { $0 != mm }, "Change timber lengths") })) { Text(verbatim: "\(ft) ft, \(Int(mm)) mm") }.tint(Ink.red)
                }
            }
            Section { ForEach(project.setup.widthRules.indices, id: \.self) { i in NumberEntry(name: project.setup.widthRules[i].room, unit: "mm", range: 0...3000, value: Binding(get: { project.setup.widthRules[i].least }, set: { v in project.change("Change narrowest door") { var s = project.setup; s.widthRules[i].least = v; project.replaceSetup(s) } })) } } header: { Text("Narrowest door by room") } footer: { Text("Your own limits, not a building code. Lintel points out anything narrower.") }
            Section { Picker("Hands are named by", selection: project.bind(\.naming, "Change hand naming")) { ForEach(HandNaming.allCases) { Text($0.title).tag($0) } } }
        }
        .scrollContentBackground(.hidden).background(Ink.floor).navigationTitle("Workshop").navigationBarTitleDisplayMode(.inline)
    }
    private func group(_ name: String, _ rows: [Number]) -> some View {
        Section(name) { ForEach(rows, id: \.name) { r in NumberEntry(name: r.name, unit: r.unit, range: r.range, value: Binding(get: { project.setup[keyPath: r.path] }, set: { project.setUp(r.path, $0, "Change \(r.name.lowercased())") })) } }
    }
    private func rate(_ name: String, _ unit: String, _ path: WritableKeyPath<Setup, Money?>) -> some View { MoneyEntry(name: name, value: project.setup[keyPath: path], unit: unit) { project.setUp(path, $0, "Change rate") } }
}
