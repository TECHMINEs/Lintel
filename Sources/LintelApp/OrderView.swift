import LintelCore
import SwiftUI

struct OrderView: View {
    @Bindable var project: ProjectModel
    @State private var reading = false

    var body: some View {
        let order = project.order
        HStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .center) {
                        Text("Door order").font(.display(32)).foregroundStyle(Ink.white)
                        Spacer()
                        if project.sheets.count > 1 {
                            Picker("Covers", selection: $project.wholeSet) { Text("This sheet").tag(false); Text("All \(project.sheets.count) sheets").tag(true) }.pickerStyle(.segmented).labelsHidden().fixedSize()
                        }
                    }
                    if reading { Text("Reading the other sheets…").foregroundStyle(Ink.dim).padding(.top, 6) }
                    totals(order).padding(.top, 22)
                    if order.lines.isEmpty {
                        Text("There are no doors to order on this sheet.").foregroundStyle(Ink.dim).padding(.vertical, 50)
                    } else {
                        table(order).padding(.top, 28)
                    }
                    if !order.lines.isEmpty { fittings.padding(.top, 38) }
                    let cut = order.cutList
                    if !cut.patterns.isEmpty { CutPlan(cut: cut, naming: project.rules).padding(.top, 38) }
                    if !project.warnings.isEmpty {
                        SectionTitle("Settle these before ordering").padding(.top, 34).padding(.bottom, 10)
                        ForEach(project.warnings, id: \.self) { w in
                            HStack(alignment: .firstTextBaseline, spacing: 10) {
                                Rectangle().fill(Ink.red).frame(width: 6, height: 6)
                                Text(w).fixedSize(horizontal: false, vertical: true)
                            }.padding(.vertical, 4)
                        }
                    }
                }
                .padding(32).frame(maxWidth: 1040, alignment: .leading).frame(maxWidth: .infinity)
            }
            Rule(vertical: true)
            RulesPanel(project: project).frame(width: 312)
        }
        .onChange(of: project.wholeSet) { _, all in
            guard all else { return }
            Task { reading = true; await project.readAll(); reading = false }
        }
    }

    private var fittings: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle("Fittings")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 10, alignment: .leading)], alignment: .leading, spacing: 10) {
                ForEach(project.fittings) { f in
                    HStack(spacing: 10) {
                        Text(verbatim: "\(f.quantity)").font(.display(22)).foregroundStyle(Ink.white)
                        Text(f.name).foregroundStyle(Ink.dim)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 12).padding(.vertical, 8).background(Ink.panel).overlay(Rectangle().strokeBorder(Ink.line))
                    .help("For doors " + f.openings.map(String.init).joined(separator: ", ")).accessibilityElement(children: .combine)
                }
            }
        }
    }

    private func totals(_ o: Order) -> some View {
        HStack(alignment: .top, spacing: 0) {
            figure("\(o.quantity)", o.quantity == 1 ? "door" : "doors", big: true)
            figure((o.leafArea * 10.7639).formatted(.number.precision(.fractionLength(0))), "sq ft of leaf")
            figure((o.frameLength * 3.28084).formatted(.number.precision(.fractionLength(0))), "ft of frame")
            figure(o.frameTimber.formatted(.number.precision(.fractionLength(1))), "cu ft of frame timber")
            figure("\(o.hinges)", "hinges")
            if o.price > 0 { figure(o.price.formatted(.currency(code: "INR").precision(.fractionLength(0)).locale(Locale(identifier: "en_IN"))), "at your rates") }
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
        Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 0) {
            GridRow {
                ForEach(["", "Tag", "Type", "Opening", "Leaf"], id: \.self) { Text($0) }
                Text(project.naming.label(.clockwise)).gridColumnAlignment(.trailing)
                Text(project.naming.label(.anticlockwise)).gridColumnAlignment(.trailing)
                Text("Quantity").gridColumnAlignment(.trailing)
                if o.price > 0 { Text("Amount").gridColumnAlignment(.trailing) }
            }
            .font(.text(12, .semibold)).foregroundStyle(Ink.dim).padding(.bottom, 10)
            ForEach(o.lines) { l in
                Rule().gridCellUnsizedAxes(.horizontal)
                GridRow {
                    SwingGlyph(kind: l.kind, closing: l.anticlockwise > l.clockwise ? .anticlockwise : .clockwise, wall: Ink.dim).frame(width: 40, height: 36)
                    if let t = l.tag { TagChip(text: t) } else { Text("no tag").foregroundStyle(Ink.dim) }
                    Text(l.kind.title)
                    HStack(spacing: 2) {
                        Text(verbatim: "\(Int(l.width.rounded())) × \(Int(l.height.rounded()))").font(.figure(13, .medium)).foregroundStyle(Ink.white)
                        if l.heightAssumed { Text("*").foregroundStyle(Ink.red).help("The drawing gives no height, so your usual height is used") }
                    }
                    Text(leaf(l, o.rules)).font(.figure(12)).foregroundStyle(Ink.dim).frame(maxWidth: .infinity, alignment: .leading)
                    if l.unhanded == 0 {
                        count(l.clockwise); count(l.anticlockwise)
                    } else { Text("no hand").foregroundStyle(Ink.dim).gridCellColumns(2) }
                    Text("\(l.quantity)").font(.display(20)).foregroundStyle(Ink.white)
                    if o.price > 0 { l.isBoughtIn ? Text("separate").foregroundStyle(Ink.dim) : Text(l.price(o.rules).formatted(.currency(code: "INR").precision(.fractionLength(0)).locale(Locale(identifier: "en_IN")))).font(.figure(13)) }
                }
                .frame(minHeight: 52)
            }
            Rule().gridCellUnsizedAxes(.horizontal)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func count(_ n: Int) -> some View { Text(n == 0 ? "–" : "\(n)").font(.figure(14, .medium)).foregroundStyle(n == 0 ? Ink.stroke : Ink.white) }

    private func leaf(_ l: OrderLine, _ r: ShopRules) -> String {
        guard !l.isBoughtIn else { return "by supplier" }
        let v = l.leaves(r).map { "\(Int($0.width.rounded())) × \(Int($0.height.rounded()))" }
        return v.count == 2 && l.kind == .double ? "2 of \(v[0])" : v.joined(separator: " + ")
    }
}

/// Each bar of frame timber drawn to scale, with what to cut from it.
struct CutPlan: View {
    var cut: CutList
    var naming: ShopRules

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
                    Text(verbatim: "\(Int((p.stock / 304.8).rounded())) ft").font(.figure(12)).foregroundStyle(Ink.dim).frame(width: 40, alignment: .leading)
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
            if !cut.tooLong.isEmpty { Text("\(cut.tooLong.count) pieces are longer than any timber length you ticked.").foregroundStyle(Ink.red).padding(.top, 8) }
        }
    }
}

/// The workshop's numbers. They are kept between plans.
struct RulesPanel: View {
    @Bindable var project: ProjectModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                SectionTitle("Your workshop")
                Text("These stay the same from plan to plan. Set them once to match how you build.").font(.text(12)).foregroundStyle(Ink.dim).padding(.top, 4).padding(.bottom, 14).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Text("Hand naming").foregroundStyle(Ink.dim)
                    Spacer()
                    Picker("", selection: $project.naming) { ForEach(HandNaming.allCases) { Text($0.title).tag($0) } }.labelsHidden().fixedSize()
                }
                .padding(.bottom, 14)
                group("Frame", [("Face", \.frameFace, "mm", 20...200), ("Depth", \.frameDepth, "mm", 40...400), ("Rebate", \.rebate, "mm", 0...40)])
                group("Leaf", [("Gap around", \.gap, "mm", 0...15), ("Gap at floor", \.floorGap, "mm", 0...40), ("Usual height", \.usualHeight, "mm", 1500...4000), ("Round widths to", \.widthStep, "mm", 1...100)])
                group("Cutting", [("Extra on posts", \.postExtra, "mm", 0...500), ("Saw cut", \.kerf, "mm", 0...12)])
                HStack(alignment: .firstTextBaseline) {
                    Text("Timber").foregroundStyle(Ink.dim)
                    Spacer()
                    ForEach([8, 10, 12, 14, 16], id: \.self) { ft in
                        let mm = (Double(ft) * 304.8 / 10).rounded() * 10, on = project.rules.stock.contains(mm)
                        Button("\(ft)") {
                            if on { project.rules.stock.removeAll { $0 == mm } } else { project.rules.stock = (project.rules.stock + [mm]).sorted() }
                        }
                        .buttonStyle(.plain).font(.figure(12, .medium)).foregroundStyle(on ? .black : Ink.dim)
                        .frame(width: 27, height: 24).background(on ? Ink.red : Ink.black).overlay(Rectangle().strokeBorder(on ? Ink.red : Ink.line))
                        .accessibilityLabel("\(ft) foot lengths").accessibilityAddTraits(on ? .isSelected : [])
                    }
                    Text("ft").font(.text(11)).foregroundStyle(Ink.dim)
                }
                .padding(.top, -8).padding(.bottom, 18)
                group("Rates", [("Leaf", \.leafRate, "₹ / sq ft", 0...100_000), ("Frame", \.frameRate, "₹ / ft", 0...100_000), ("Hinge", \.hingeRate, "₹ each", 0...100_000)])
                Text("Leave rates at 0 to keep prices off the order.").font(.text(12)).foregroundStyle(Ink.dim)

                SectionTitle("Quotation").padding(.top, 28).padding(.bottom, 8)
                WordRow(name: "Your firm", prompt: "name", text: $project.terms.firm)
                WordRow(name: "Address", prompt: "one line", text: $project.terms.address)
                WordRow(name: "GSTIN", prompt: "optional", text: $project.terms.gstin)
                WordRow(name: "For", prompt: "client", text: $project.terms.client)
                WordRow(name: "Number", prompt: "optional", text: $project.terms.number)
                WordRow(name: "Notes", prompt: "optional", text: $project.terms.notes)
                NumberRow(name: "GST", unit: "%", range: 0...40, value: $project.terms.gst)
                NumberRow(name: "Valid for", unit: "days", range: 1...365, value: $project.terms.validDays)

                SectionTitle("Lock by room").padding(.top, 28).padding(.bottom, 4)
                Text("The first match wins, on either side of the door.").font(.text(12)).foregroundStyle(Ink.dim).padding(.bottom, 8)
                ForEach(project.locks.indices, id: \.self) { i in
                    WordRow(name: project.locks[i].room.isEmpty ? "Others" : project.locks[i].room, prompt: "none", text: $project.locks[i].lock)
                }

                SectionTitle("Narrowest door by room").padding(.top, 28).padding(.bottom, 4)
                Text("Your own limits, not a building code. Lintel points out anything narrower.").font(.text(12)).foregroundStyle(Ink.dim).padding(.bottom, 10).fixedSize(horizontal: false, vertical: true)
                ForEach(project.widthRules.indices, id: \.self) { i in
                    NumberRow(name: project.widthRules[i].room, unit: "mm", range: 0...3000, value: $project.widthRules[i].least)
                }
                Button("Restore the starting values") { project.rules = ShopRules(); project.widthRules = WidthRule.usual; project.locks = LockRule.usual }.buttonStyle(LineButton()).padding(.top, 20)
            }
            .padding(20)
        }
        .background(Ink.floor)
    }

    private func group(_ title: String, _ rows: [(String, WritableKeyPath<ShopRules, Double>, String, ClosedRange<Double>)]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.text(12, .semibold)).foregroundStyle(Ink.body).padding(.bottom, 5)
            ForEach(rows, id: \.0) { name, path, unit, range in
                NumberRow(name: name, unit: unit, range: range, value: Binding(get: { project.rules[keyPath: path] }, set: { project.rules[keyPath: path] = $0 }))
            }
        }
        .padding(.bottom, 16)
    }
}

struct WordRow: View {
    var name: String
    var prompt: String
    @Binding var text: String
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 8) {
            Text(name).foregroundStyle(Ink.dim)
            Spacer()
            TextField("", text: $text, prompt: Text(prompt).foregroundStyle(Ink.stroke)).textFieldStyle(.plain).foregroundStyle(Ink.white)
                .padding(.horizontal, 8).frame(width: 168, height: 26).background(Ink.black).overlay(Rectangle().strokeBorder(focused ? Ink.white : Ink.line))
                .focused($focused).accessibilityLabel(name)
        }
        .padding(.vertical, 3)
    }
}

struct NumberRow: View {
    var name: String
    var unit: String
    var range: ClosedRange<Double>
    @Binding var value: Double
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 8) {
            Text(name).foregroundStyle(Ink.dim)
            Spacer()
            TextField("", text: $text).textFieldStyle(.plain).multilineTextAlignment(.trailing).font(.figure(13)).foregroundStyle(Ink.white)
                .padding(.horizontal, 7).frame(width: 72, height: 26).background(Ink.black).overlay(Rectangle().strokeBorder(focused ? Ink.white : Ink.line))
                .focused($focused).onSubmit(commit).accessibilityLabel("\(name), \(unit)")
            Text(unit).font(.text(11)).foregroundStyle(Ink.dim).frame(width: 50, alignment: .leading)
        }
        .padding(.vertical, 3)
        .onAppear { text = show(value) }
        .onChange(of: value) { _, v in text = show(v) }
        .onChange(of: focused) { _, f in if !f { commit() } }
    }

    private func show(_ v: Double) -> String { v == v.rounded() ? String(Int(v)) : String(v) }
    private func commit() {
        if let v = Double(text.replacingOccurrences(of: ",", with: "")), v.isFinite { value = min(max(v, range.lowerBound), range.upperBound) }
        text = show(value)
    }
}
