import LintelCore
import SwiftUI

struct OrderView: View {
    @Bindable var project: ProjectModel
    var control: CanvasControl

    var body: some View {
        let t = project.takeoff, order = t.order
        HStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .center) {
                        Text("Door order").font(.display(32)).foregroundStyle(Ink.white)
                        StatusMark(isFinal: t.isFinal(.order), text: t.status(.order)).padding(.leading, 10)
                        Spacer()
                        if project.sheets.count > 1 {
                            Picker("Covers", selection: Binding(get: { project.wholeSet }, set: { project.coverAll($0) })) { Text("This sheet").tag(false); Text("All \(project.sheets.count) sheets").tag(true) }.pickerStyle(.segmented).labelsHidden().fixedSize()
                        }
                    }
                    if let n = project.newer { Outdated(project: project, now: n).padding(.top, 18) }
                    if project.wholeSet { SheetTable(project: project).padding(.top, 22) }
                    if !t.blocking(.order).isEmpty {
                        VStack(alignment: .leading, spacing: 0) {
                            Text("Settle these before ordering").font(.display(15, .semibold)).foregroundStyle(Ink.white).padding(.horizontal, 16).padding(.top, 14).accessibilityAddTraits(.isHeader)
                            IssueList(project: project, takeoff: t, control: control, output: .order, limit: 4)
                        }
                        .padding(.bottom, 8).frame(maxWidth: .infinity, alignment: .leading).background(Ink.floor).overlay(Rectangle().strokeBorder(Ink.line)).padding(.top, 22)
                    }
                    totals(order).padding(.top, 22)
                    if order.lines.isEmpty {
                        Text("There are no doors on this order. \(t.emptiness)").foregroundStyle(Ink.dim).padding(.vertical, 50).fixedSize(horizontal: false, vertical: true)
                    } else {
                        table(order).padding(.top, 28)
                        if order.isPriced { QuoteTotals(project: project, takeoff: t).padding(.top, 26) }
                        fittings(t).padding(.top, 38)
                    }
                    if !t.cutting.patterns.isEmpty || !t.cutting.isComplete { CutPlan(cut: t.cutting).padding(.top, 38) }
                    if !t.excluded.isEmpty { LeftOut(project: project, takeoff: t, control: control).padding(.top, 38) }
                }
                .padding(32).frame(maxWidth: 1040, alignment: .leading).frame(maxWidth: .infinity)
            }
            Rule(vertical: true)
            RulesPanel(project: project).frame(width: 332)
        }
    }

    private func fittings(_ t: Takeoff) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle("Fittings")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 10, alignment: .leading)], alignment: .leading, spacing: 10) {
                ForEach(t.fittings) { f in
                    HStack(spacing: 10) {
                        Text(verbatim: "\(f.quantity)").font(.display(22)).foregroundStyle(Ink.white)
                        Text(f.name).foregroundStyle(f.name == FittingList.unknownLock ? Ink.red : Ink.dim)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 12).padding(.vertical, 8).background(Ink.panel).overlay(Rectangle().strokeBorder(Ink.line))
                    .help("For doors " + f.openings.map(String.init).joined(separator: ", ")).accessibilityElement(children: .combine)
                }
            }
        }
    }

    private func totals(_ o: Order) -> some View {
        let c = o.counts
        return HStack(alignment: .top, spacing: 0) {
            figure("\(c.openings)", c.openings == 1 ? "door" : "doors", big: true)
            figure("\(c.leaves)", c.leaves == 1 ? "leaf to make" : "leaves to make")
            figure(o.leafSqFt.formatted(.number.precision(.fractionLength(0))), "sq ft of leaf")
            figure(o.frameFt.formatted(.number.precision(.fractionLength(0))), "ft of frame")
            figure(o.frameTimber.formatted(.number.precision(.fractionLength(1))), "cu ft of timber")
            figure("\(o.hinges)", "hinges")
        }
        .padding(.vertical, 20).overlay(alignment: .top) { Rule() }.overlay(alignment: .bottom) { Rule() }
    }

    private func figure(_ v: String, _ name: String, big: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(v).font(.display(34)).foregroundStyle(big ? Ink.red : Ink.white).lineLimit(1).minimumScaleFactor(0.6).contentTransition(.numericText())
            Text(name).font(.text(12)).foregroundStyle(Ink.dim).lineLimit(2)
        }
        .frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
    }

    private func table(_ o: Order) -> some View {
        VStack(spacing: 0) {
            OrderRow(glyph: Text(""), tag: Text("Tag"), type: Text("Type"), opening: Text("Opening"), leaf: Text("Leaf"),
                     hands: HStack(spacing: 0) { Text(project.naming.label(.clockwise)).frame(width: 92, alignment: .trailing); Text(project.naming.label(.anticlockwise)).frame(width: 112, alignment: .trailing) },
                     quantity: Text("Quantity"), each: Text("Each"), amount: Text("Amount"))
                .font(.text(12, .semibold)).foregroundStyle(Ink.dim).padding(.bottom, 8)
            ForEach(o.lines) { l in
                Rule()
                OrderRow(
                    glyph: SwingGlyph(kind: l.kind, closing: l.anticlockwise > l.clockwise ? .anticlockwise : .clockwise, share: l.share, wall: Ink.dim).frame(width: 40, height: 36),
                    tag: Group { if let t = l.tag { TagChip(text: t) } else { Text("no tag").foregroundStyle(Ink.dim) } },
                    type: VStack(alignment: .leading, spacing: 1) {
                        Text(l.kind.title)
                        if let m = l.make { Text(m).font(.text(11)).foregroundStyle(Ink.dim).lineLimit(2) }
                    },
                    opening: HStack(spacing: 2) {
                        Text(verbatim: "\(Int(l.width.rounded())) × \(Int(l.height.rounded()))").font(.figure(13, .medium)).foregroundStyle(Ink.white)
                        if l.heightAssumed { Text("*").foregroundStyle(Ink.red).help("The drawing gives no height, so your usual height is used") }
                    },
                    leaf: Text(leaf(l, o.rules)).font(.figure(12)).foregroundStyle(Ink.dim),
                    hands: HStack(spacing: 0) {
                        if l.unhanded == 0 || l.handed > 0 { count(l.clockwise).frame(width: 92, alignment: .trailing); count(l.anticlockwise).frame(width: 112, alignment: .trailing) }
                        else { Text(l.withoutHand ?? "no hand").foregroundStyle(Ink.dim).frame(width: 204, alignment: .trailing) }
                    },
                    quantity: Text("\(l.quantity)").font(.display(20)).foregroundStyle(Ink.white),
                    each: PriceButton(project: project, l: l),
                    amount: Text(l.amount?.text(short: true) ?? "–").font(.figure(13)).foregroundStyle(l.amount == nil ? Ink.stroke : Ink.white)
                )
                .frame(minHeight: 52).accessibilityElement(children: .contain)
            }
            Rule()
        }
    }

    private func count(_ n: Int) -> some View { Text(n == 0 ? "–" : "\(n)").font(.figure(14, .medium)).foregroundStyle(n == 0 ? Ink.stroke : Ink.white) }

    private func leaf(_ l: OrderLine, _ r: ShopRules) -> String {
        guard !l.isBoughtIn else { return "by supplier" }
        let v = l.leaves(r).map { "\(Int($0.width)) × \(Int($0.height))" }
        return v.count == 2 && l.kind == .double ? "2 of \(v[0])" : v.joined(separator: " + ")
    }
}

/// One row of the order. The headings use the same columns.
private struct OrderRow<G: View, T: View, K: View, O: View, L: View, H: View, Q: View, E: View, A: View>: View {
    var glyph: G, tag: T, type: K, opening: O, leaf: L, hands: H, quantity: Q, each: E, amount: A
    var body: some View {
        HStack(spacing: 12) {
            glyph.frame(width: 40, alignment: .leading)
            tag.frame(width: 62, alignment: .leading)
            type.frame(minWidth: 90, maxWidth: .infinity, alignment: .leading)
            opening.frame(width: 108, alignment: .leading)
            leaf.frame(minWidth: 96, maxWidth: .infinity, alignment: .leading)
            hands
            quantity.frame(width: 60, alignment: .trailing)
            each.frame(width: 84, alignment: .trailing)
            amount.frame(width: 96, alignment: .trailing)
        }
        .lineLimit(2).multilineTextAlignment(.leading)
    }
}

/// "Ready" on green, or how much a draft still needs.
struct StatusMark: View {
    var isFinal: Bool
    var text: String
    var body: some View {
        HStack(spacing: 7) {
            Rectangle().fill(isFinal ? Ink.good : Ink.red).frame(width: 7, height: 7)
            Text(text).font(.text(12, .medium)).foregroundStyle(isFinal ? Ink.body : Ink.white)
        }
        .padding(.horizontal, 10).padding(.vertical, 5).overlay(Chamfer(cut: 6).strokeBorder(isFinal ? Ink.line : Ink.red)).accessibilityElement(children: .combine)
    }
}

/// Shown when a project was saved with other rates or measures. Nothing is repriced until the person says so.
private struct Outdated: View {
    var project: ProjectModel
    var now: Setup
    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Your workshop's numbers have changed since this was saved").font(.text(13, .semibold)).foregroundStyle(Ink.white)
                Text(money).font(.text(12)).foregroundStyle(Ink.dim)
            }
            Spacer()
            Button("Keep these") { project.keepOlder() }.buttonStyle(LineButton())
            Button("Use today's") { project.useNewer() }.buttonStyle(LineButton())
        }
        .padding(14).background(Ink.panel).overlay(Rectangle().strokeBorder(Ink.stroke))
    }
    private var money: String {
        let old = project.order.goods, new = project.newerGoods ?? .zero
        return old == new ? "This order still uses the ones it was saved with." : "It comes to \(old.text(short: true)) with the ones it was saved with, and \(new.text(short: true)) with today's."
    }
}

/// Which sheets the order covers, and how many floors are built to each.
private struct SheetTable: View {
    var project: ProjectModel
    var body: some View {
        VStack(spacing: 0) {
            ForEach(project.sheets) { s in
                HStack(spacing: 14) {
                    Tick(text: s.name, on: !s.isLeftOut) { project.change(s.isLeftOut ? "Include sheet" : "Leave out sheet") { s.isLeftOut.toggle() }; if !s.isLeftOut { Task { await project.readAll() } } }
                    Spacer()
                    switch s.state {
                    case .waiting, .reading: Text(s.isLeftOut ? "left out" : "reading…").foregroundStyle(Ink.dim)
                    case .failed: Text("couldn't be read").foregroundStyle(Ink.red)
                    case .ready: Text("\(s.openings.filter(\.isOrdered).count) doors").foregroundStyle(Ink.dim)
                    }
                    HStack(spacing: 0) {
                        ToolButton(icon: "minus", help: "One floor fewer") { if s.copies > 1 { project.change("Change floors") { s.copies -= 1 } } }
                        Text(verbatim: "\(s.copies)").font(.figure(13, .medium)).foregroundStyle(Ink.white).frame(width: 30)
                        ToolButton(icon: "plus", help: "One floor more") { if s.copies < 500 { project.change("Change floors") { s.copies += 1 } } }
                    }
                    .overlay(Rectangle().strokeBorder(Ink.line)).disabled(s.isLeftOut).opacity(s.isLeftOut ? 0.35 : 1)
                    Text(s.copies == 1 ? "floor" : "floors").foregroundStyle(Ink.dim).frame(width: 42, alignment: .leading)
                }
                .frame(minHeight: 40).overlay(alignment: .bottom) { Rule() }
            }
        }
        .overlay(alignment: .top) { Rule() }
    }
}

/// The price of one door. A click opens the place to type one, for sliders above all.
private struct PriceButton: View {
    var project: ProjectModel
    var l: OrderLine
    @State private var shown = false
    var body: some View {
        Button { shown = true } label: {
            Text(l.rate.known == nil ? "Set price" : l.rate.text.replacingOccurrences(of: ".00", with: "")).font(.figure(13)).foregroundStyle(l.rate.known == nil ? Ink.red : Ink.body).underline(l.rate.known == nil)
        }
        .buttonStyle(.plain).help(help).popover(isPresented: $shown, arrowEdge: .leading) { PriceCard(project: project, l: l) }
    }
    private var help: String {
        if case .missing(let why) = l.rate { return why }
        if let p = l.parts { return "\(p.leafSqFt) sq ft of leaf, \(p.frameFt) ft of frame and \(p.hinges) hinges at your rates" }
        return l.supplier.map { "Price from \($0)" } ?? "A price you typed"
    }
}

private struct PriceCard: View {
    var project: ProjectModel
    var l: OrderLine
    private var given: LinePrice { project.setup.prices.first { $0.line == l.id } ?? LinePrice(line: l.id) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("\(l.name), \(l.sizeText)").font(.display(16, .semibold)).foregroundStyle(Ink.white)
            Text(l.isBoughtIn ? "Bought in complete, so it has a price of its own." : "Leave this empty to use your rates.").font(.text(12)).foregroundStyle(Ink.dim)
            MoneyRow(name: "Each", unit: "₹", prompt: l.isBoughtIn ? "ask" : "at rates", value: Binding(get: { given.price }, set: { v in project.price(l) { $0.price = v; $0.isFree = false } }))
            WordRow(name: "Supplier", prompt: l.isBoughtIn ? "name" : "optional", text: Binding(get: { given.supplier }, set: { v in project.price(l) { $0.supplier = v } }))
            HStack {
                Tick(text: "Price runs out", on: given.validUntil != nil) { project.price(l) { $0.validUntil = $0.validUntil == nil ? Calendar.current.date(byAdding: .day, value: 30, to: .now) : nil } }
                Spacer()
                if let d = given.validUntil { DatePicker("", selection: Binding(get: { d }, set: { v in project.price(l) { $0.validUntil = v } }), displayedComponents: .date).labelsHidden() }
            }
            Tick(text: "Free of charge", on: given.isFree) { project.price(l) { $0.isFree.toggle(); if $0.isFree { $0.price = nil } } }
        }
        .padding(18).frame(width: 330).background(Ink.panel).font(.text(13))
    }
}

/// The quotation's sums as they will be printed.
private struct QuoteTotals: View {
    var project: ProjectModel
    var takeoff: Takeoff
    var body: some View {
        let t = takeoff.setup.terms
        HStack(alignment: .top) {
            StatusMark(isFinal: takeoff.isFinal(.quotation), text: takeoff.isFinal(.quotation) ? "Quotation ready" : "Quotation: " + takeoff.status(.quotation).lowercased())
            Spacer()
            if let q = takeoff.quote {
                Grid(alignment: .trailing, horizontalSpacing: 26, verticalSpacing: 6) {
                    row(q.isComplete ? "Before tax" : "Priced so far", q.goods)
                    if q.discount > .zero { row("Less \(t.discount.description)%", .zero - q.discount); row("After discount", q.net) }
                    row("GST at \(t.gst.description)%", q.tax)
                    Rule().gridCellUnsizedAxes(.horizontal)
                    GridRow {
                        Text(q.isComplete ? "Total" : "So far").font(.display(16, .semibold)).foregroundStyle(Ink.white)
                        Text(q.payable.text()).font(.display(22)).foregroundStyle(q.isComplete ? Ink.white : Ink.dim)
                    }
                    if !q.isComplete { GridRow { Text("\(q.missing.count) line\(q.missing.count == 1 ? " has" : "s have") no price yet").font(.text(12)).foregroundStyle(Ink.red).gridCellColumns(2) } }
                }
            } else { Text("The discount or tax has to be between 0 and 100%.").foregroundStyle(Ink.red) }
        }
    }
    private func row(_ name: String, _ m: Money) -> some View { GridRow { Text(name).foregroundStyle(Ink.dim); Text(m.text()).font(.figure(13)) } }
}

/// Doors that were found and aren't ordered. Nothing disappears without a reason, or without a way back.
private struct LeftOut: View {
    var project: ProjectModel
    var takeoff: Takeoff
    var control: CanvasControl
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionTitle("Left out").padding(.bottom, 8)
            ForEach(takeoff.excluded, id: \.opening.id) { o, why in
                let at = takeoff.locate(o.id), s = project.sheets.first { $0.id == at.sheet }
                HStack(spacing: 14) {
                    if let t = o.tag { TagChip(text: t) }
                    Text("Door \(o.id), \(o.door.kind.title.lowercased()), \(Int(o.width.rounded())) mm").foregroundStyle(Ink.white)
                    Text(why.text).foregroundStyle(Ink.dim).lineLimit(1)
                    Spacer()
                    Button("Show") { if let s { project.current = project.sheets.firstIndex { $0 === s } ?? 0; project.mode = .plan; s.selection = at.door; control.send(.show(at.door)) } }.buttonStyle(LineButton(size: 12))
                    switch why {
                    case .rejected: Button("Put it back") { s?.edit(at.door, "Put door back") { $0.review = .pending; $0.decision.reason = nil } }.buttonStyle(LineButton(size: 12))
                    case .doubtful, .otherScale: Button("Accept it") { s?.review(at.door, .accepted) }.buttonStyle(LineButton(size: 12))
                    case .noFloors: Button("Put it back") { s?.edit(at.door, "Put door back") { $0.decision.copies = nil } }.buttonStyle(LineButton(size: 12))
                    case .lift: EmptyView()
                    }
                }
                .frame(minHeight: 38).overlay(alignment: .bottom) { Rule() }
            }
        }
    }
}

/// Each bar of frame timber drawn to scale, with what to cut from it.
struct CutPlan: View {
    var cut: CutList

    var body: some View {
        let longest = cut.patterns.map(\.stock).max() ?? 1
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                SectionTitle("Cutting the frames")
                Spacer()
                Text("\(cut.bars) lengths, \(cut.waste.formatted(.percent.precision(.fractionLength(1)))) left over").foregroundStyle(Ink.dim)
            }
            .padding(.bottom, 14)
            ForEach(cut.patterns) { p in
                HStack(spacing: 14) {
                    Text(verbatim: "\(p.count) ×").font(.display(17)).foregroundStyle(Ink.white).frame(width: 44, alignment: .trailing)
                    Text(verbatim: p.owned ? "own" : "\(Int((p.stock / 304.8).rounded())) ft").font(.figure(12)).foregroundStyle(Ink.dim).frame(width: 40, alignment: .leading).help("\(Int(p.stock)) mm\(p.owned ? ", already in the workshop" : "")")
                    GeometryReader { g in
                        let k = g.size.width / longest
                        HStack(spacing: 2) {
                            ForEach(Array(p.pieces.enumerated()), id: \.offset) { _, x in
                                let head = x.name == "head"
                                Text(verbatim: "\(Int(x.length.rounded()))").font(.figure(11, .medium)).lineLimit(1).minimumScaleFactor(0.7)
                                    .foregroundStyle(head ? Color.black : Ink.white).padding(.horizontal, 4)
                                    .frame(width: max(2, x.length * k - 2), height: 26).background(head ? Ink.red : Ink.line)
                                    .help("\(x.name), \(Int(x.length.rounded())) mm")
                            }
                        }
                        .frame(width: p.stock * k, height: 30, alignment: .leading).overlay(Rectangle().strokeBorder(Ink.stroke, style: StrokeStyle(lineWidth: 1, dash: [3, 3])))
                    }
                    .frame(height: 30)
                    Text(verbatim: "\(Int(p.offcut.rounded()))").font(.figure(12)).foregroundStyle(p.offcut > 600 ? Ink.red : Ink.dim).frame(width: 44, alignment: .trailing).help("Left over, in millimetres")
                }
                .padding(.vertical, 5)
                .accessibilityElement(children: .combine)
            }
            HStack(spacing: 18) {
                HStack(spacing: 6) { Rectangle().fill(Ink.line).frame(width: 14, height: 10); Text("Posts") }
                HStack(spacing: 6) { Rectangle().fill(Ink.red).frame(width: 14, height: 10); Text("Heads") }
                Spacer()
                Text("Last column: millimetres left over")
            }
            .font(.text(12)).foregroundStyle(Ink.dim).padding(.top, 10)
            if !cut.tooLong.isEmpty { Text("\(cut.tooLong.count == 1 ? "One piece is" : "\(cut.tooLong.count) pieces are") longer than any timber length you ticked.").foregroundStyle(Ink.red).padding(.top, 8) }
            if !cut.short.isEmpty { Text("There isn't enough timber for \(cut.short.count == 1 ? "one piece" : "\(cut.short.count) pieces").").foregroundStyle(Ink.red).padding(.top, 8) }
        }
    }
}

/// The workshop's numbers. A project keeps its own copy, and the last ones used start the next.
struct RulesPanel: View {
    var project: ProjectModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                SectionTitle("Your workshop")
                if project.rules.confirmed { Text("Leaves, frames and cutting are worked out from these.").font(.text(12)).foregroundStyle(Ink.dim).padding(.top, 4).padding(.bottom, 14).fixedSize(horizontal: false, vertical: true) }
                else {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("These are common sizes to start from. Change what differs, then say they are yours.").font(.text(12)).foregroundStyle(Ink.body).fixedSize(horizontal: false, vertical: true)
                        Button("These are mine") { project.setUp(\.rules.confirmed, true, "Confirm workshop numbers") }.buttonStyle(LineButton(size: 12))
                    }
                    .padding(12).frame(maxWidth: .infinity, alignment: .leading).background(Ink.panel).overlay(Rectangle().strokeBorder(Ink.red)).padding(.vertical, 12)
                }
                HStack {
                    Text("Hand naming").foregroundStyle(Ink.dim)
                    Spacer()
                    Picker("", selection: project.bind(\.naming, "Change hand naming")) { ForEach(HandNaming.allCases) { Text($0.title).tag($0) } }.labelsHidden().fixedSize()
                }
                SupplierRow(project: project).padding(.top, 8).padding(.bottom, 14)
                group("Frame", [("Face", \.frameFace, "mm", 20...200), ("Depth", \.frameDepth, "mm", 40...400), ("Rebate", \.rebate, "mm", 0...40)])
                group("Leaf", [("Gap around", \.gap, "mm", 0...15), ("Gap at floor", \.floorGap, "mm", 0...40), ("Usual height", \.usualHeight, "mm", 1500...4000), ("Round widths to", \.widthStep, "mm", 1...100)])
                group("Hinges to a leaf", [("Usually", \.hinges, "each", 1...8), ("Taller doors", \.tallHinges, "each", 1...8), ("Taller means over", \.tallFrom, "mm", 1500...4000)])
                group("Cutting", [("Extra on posts", \.postExtra, "mm", 0...500), ("Saw cut", \.kerf, "mm", 0...12), ("Squaring a bar", \.endTrim, "mm", 0...100)])
                timber
                rates
                quotation.padding(.top, 28)
                SectionTitle("Lock by room").padding(.top, 28).padding(.bottom, 4)
                Text("The first match wins, on either side of the door.").font(.text(12)).foregroundStyle(Ink.dim).padding(.bottom, 8)
                ForEach(project.setup.locks.indices, id: \.self) { i in
                    WordRow(name: project.setup.locks[i].room.isEmpty ? "Others" : project.setup.locks[i].room, prompt: "none", text: Binding(get: { project.setup.locks.indices.contains(i) ? project.setup.locks[i].lock : "" }, set: { project.setUp(\.locks[i].lock, $0, "Change lock") }))
                }
                SectionTitle("Narrowest door by room").padding(.top, 28).padding(.bottom, 4)
                Text("Your own limits, not a building code. Lintel points out anything narrower.").font(.text(12)).foregroundStyle(Ink.dim).padding(.bottom, 10).fixedSize(horizontal: false, vertical: true)
                ForEach(project.setup.widthRules.indices, id: \.self) { i in
                    NumberRow(name: project.setup.widthRules[i].room, unit: "mm", range: 0...3000, value: Binding(get: { project.setup.widthRules.indices.contains(i) ? project.setup.widthRules[i].least : 0 }, set: { project.setUp(\.widthRules[i].least, $0, "Change narrowest door") }))
                }
                Button("Restore the starting values") {
                    project.change("Restore starting values") {
                        var s = project.setup
                        let r = s.rules
                        s.rules = ShopRules(); s.rules.leafRate = r.leafRate; s.rules.frameRate = r.frameRate; s.rules.hingeRate = r.hingeRate
                        s.widthRules = WidthRule.usual; s.locks = LockRule.usual
                        project.replaceSetup(s)
                    }
                }.buttonStyle(LineButton()).padding(.top, 20).help("Puts back every measure, lock and limit. Your rates stay.")
            }
            .padding(20)
        }
        .background(Ink.floor)
    }

    private var timber: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text("Timber").foregroundStyle(Ink.dim)
                Spacer()
                ForEach([8, 10, 12, 14, 16], id: \.self) { ft in
                    let mm = (Double(ft) * 304.8 / 10).rounded() * 10, on = project.rules.stock.contains(mm)
                    Button("\(ft)") { project.setUp(\.rules.stock, on ? project.rules.stock.filter { $0 != mm } : (project.rules.stock + [mm]).sorted(), "Change timber lengths") }
                        .buttonStyle(.plain).font(.figure(12, .medium)).foregroundStyle(on ? .black : Ink.dim)
                        .frame(width: 27, height: 24).background(on ? Ink.red : Ink.black).overlay(Rectangle().strokeBorder(on ? Ink.red : Ink.line))
                        .accessibilityLabel("\(ft) foot lengths").accessibilityAddTraits(on ? .isSelected : [])
                }
                Text("ft").font(.text(11)).foregroundStyle(Ink.dim)
            }
            Field(name: "In stock already", value: Rack.text(project.rules.rack), prompt: "3 x 3050, 1 x 2440", width: 172, numbers: false, fault: { Rack.read($0) == nil ? "Write how many and how long: 3 x 3050" : nil }) { project.setUp(\.rules.rack, Rack.read($0) ?? [], "Change timber in stock") }
        }
        .padding(.top, -8).padding(.bottom, 18)
    }

    private var rates: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Rates").font(.text(12, .semibold)).foregroundStyle(Ink.body).padding(.bottom, 5)
            MoneyRow(name: "Leaf", unit: "₹ / sq ft", value: project.bind(\.rules.leafRate, "Change leaf rate"))
            MoneyRow(name: "Frame", unit: "₹ / ft", value: project.bind(\.rules.frameRate, "Change frame rate"))
            MoneyRow(name: "Hinge", unit: "₹ each", value: project.bind(\.rules.hingeRate, "Change hinge rate"))
            HStack {
                Text("Round each door to").foregroundStyle(Ink.dim)
                Spacer()
                Picker("", selection: project.bind(\.rules.rateStep, "Change rounding")) { Text("1 paisa").tag(Money(paise: 1)); Text("₹1").tag(Money(paise: 100)); Text("₹10").tag(Money(paise: 1000)); Text("₹100").tag(Money(paise: 10_000)) }.labelsHidden().fixedSize()
            }.padding(.top, 4)
            Text("Empty means not decided. Type 0 where another rate already covers it.").font(.text(12)).foregroundStyle(Ink.dim).padding(.top, 6).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var quotation: some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionTitle("Quotation").padding(.bottom, 8)
            WordRow(name: "Your firm", prompt: "name", text: project.bind(\.terms.firm, "Change firm"))
            WordRow(name: "Address", prompt: "optional", text: project.bind(\.terms.address, "Change address"))
            WordRow(name: "GSTIN", prompt: "optional", text: project.bind(\.terms.gstin, "Change GSTIN"))
            WordRow(name: "For", prompt: "client", text: project.bind(\.terms.client, "Change client"))
            WordRow(name: "Number", prompt: "optional", text: project.bind(\.terms.number, "Change quotation number"))
            WordRow(name: "Revision", prompt: "optional", text: project.bind(\.terms.revision, "Change revision"))
            WordRow(name: "Notes", prompt: "optional", text: project.bind(\.terms.notes, "Change notes"))
            PercentRow(name: "Discount", value: project.bind(\.terms.discount, "Change discount"))
            PercentRow(name: "GST", value: Binding(get: { project.setup.terms.gst }, set: { v in project.change("Change GST") { var s = project.setup; s.terms.gst = v; s.terms.gstConfirmed = true; project.replaceSetup(s) } }))
            if !project.setup.terms.gstConfirmed {
                HStack { Text("Is that your rate?").font(.text(12)).foregroundStyle(Ink.red); Spacer(); Button("\(project.setup.terms.gst.description)% is right") { project.setUp(\.terms.gstConfirmed, true, "Confirm GST rate") }.buttonStyle(LineButton(size: 12)) }.padding(.vertical, 4)
            }
            HStack {
                Text("Round tax").foregroundStyle(Ink.dim)
                Spacer()
                Picker("", selection: project.bind(\.terms.rounding, "Change tax rounding")) { ForEach(TaxRounding.allCases) { Text($0.title).tag($0) } }.labelsHidden().fixedSize()
            }.padding(.vertical, 3).help("To the paisa. The two can differ by a few paise when there are many lines.")
            NumberRow(name: "Valid for", unit: "days", range: 1...3650, value: Binding(get: { Double(project.setup.terms.validDays) }, set: { project.setUp(\.terms.validDays, Int($0), "Change validity") }))
            if let q = project.project?.issued.last { Text("Last sent\(q.label.isEmpty ? "" : ", No. \(q.label)"): \(q.payable.text()) on \(q.date.formatted(date: .abbreviated, time: .omitted)).").font(.text(12)).foregroundStyle(Ink.dim).padding(.top, 6).fixedSize(horizontal: false, vertical: true) }
        }
    }

    private static let base: WritableKeyPath<Setup, ShopRules> = \.rules

    private func group(_ title: String, _ rows: [(String, WritableKeyPath<ShopRules, Double>, String, ClosedRange<Double>)]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.text(12, .semibold)).foregroundStyle(Ink.body).padding(.bottom, 5)
            ForEach(rows, id: \.0) { name, path, unit, range in
                NumberRow(name: name, unit: unit, range: range, value: Binding(get: { project.rules[keyPath: path] }, set: { v in project.setUp(Self.base.appending(path: path), v, "Change \(name.lowercased())") }))
            }
        }
        .padding(.bottom, 16)
    }
}

/// Timber in the workshop, typed as "3 x 3050, 1 x 2440".
enum Rack {
    static func text(_ b: [CutList.Bar]) -> String { b.map { "\($0.available ?? 1) x \(Int($0.length))" }.joined(separator: ", ") }
    static func read(_ s: String) -> [CutList.Bar]? {
        var out: [CutList.Bar] = []
        for part in s.split(separator: ",") {
            let bits = part.lowercased().split(whereSeparator: { "x×*".contains($0) }).map { $0.trimmingCharacters(in: .whitespaces) }
            guard bits.count == 2, let n = Int(bits[0]), (1...999).contains(n), let l = Double(bits[1]), (300...12_000).contains(l) else { return nil }
            out.append(CutList.Bar(length: l, available: n))
        }
        return out
    }
}
