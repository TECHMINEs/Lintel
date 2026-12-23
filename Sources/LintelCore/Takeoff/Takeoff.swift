import Foundation

/// Everything that isn't on the drawing.
public struct Setup: Codable, Hashable, Sendable {
    public var rules = ShopRules()
    public var widthRules = WidthRule.usual
    public var locks = LockRule.usual
    public var naming = HandNaming.indian
    /// Who this order goes to. A copy, so that an order already made doesn't change when the profile does.
    public var supplier: SupplierProfile?
    public var terms = QuoteTerms()
    public var prices: [LinePrice] = []
    public var settled: [Settled] = []
    public init() {}

    enum CodingKeys: String, CodingKey { case rules, widthRules, locks, naming, supplier, terms, prices, settled }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        rules = try c.decodeIfPresent(ShopRules.self, forKey: .rules) ?? ShopRules()
        widthRules = try c.decodeIfPresent([WidthRule].self, forKey: .widthRules) ?? WidthRule.usual
        locks = try c.decodeIfPresent([LockRule].self, forKey: .locks) ?? LockRule.usual
        naming = try c.decodeIfPresent(HandNaming.self, forKey: .naming) ?? .indian
        supplier = try c.decodeIfPresent(SupplierProfile.self, forKey: .supplier)
        terms = try c.decodeIfPresent(QuoteTerms.self, forKey: .terms) ?? QuoteTerms()
        prices = try c.decodeIfPresent([LinePrice].self, forKey: .prices) ?? []
        settled = try c.decodeIfPresent([Settled].self, forKey: .settled) ?? []
    }
}

/// The doors of a plan, or of several sheets, counted and priced at one moment.
///
/// The app, the command line and every file work from one of these. It never changes once made, so two documents written
/// from the same one can't disagree, whatever is edited meanwhile.
public struct Takeoff: Sendable {
    public struct Sheet: Identifiable, Sendable {
        public enum State: Hashable, Sendable { case read, waiting, failed(String) }
        /// The page, counted from 0.
        public var id: Int
        public var name: String
        public var state: State
        public var plan: Plan?
        /// How many floors are built to this sheet.
        public var copies: Int
        /// Earlier decisions whose doors aren't on it any more.
        public var lost: [DoorRecord]
        public internal(set) var findings: [Finding] = []

        public init(id: Int = 0, name: String, state: State = .read, plan: Plan?, copies: Int = 1, lost: [DoorRecord] = []) {
            self.id = id; self.name = name; self.state = state; self.plan = plan; self.copies = max(1, copies); self.lost = lost
        }

        /// What a sheet without doors is, which is one of several different things.
        public var emptiness: String? {
            if case .failed(let why) = state { return "\(name) couldn't be read. \(why)" }
            guard state == .read, let plan else { return state == .waiting ? "\(name) hasn't been read." : nil }
            let d = plan.drawing
            if d.strokes.isEmpty, d.texts.isEmpty { return "\(name) is blank." }
            if plan.openings.isEmpty { return "\(name) was read (\(d.lineCount) lines, \(d.arcCount) arcs, \(d.texts.count) pieces of text), but nothing on it looks like a door." }
            return plan.openings.contains(where: \.isOrdered) ? nil : "Every door found on \(name) is left out."
        }
    }

    public let project: String
    public let date: Date
    public let sheets: [Sheet]
    public let setup: Setup
    public let issued: [IssuedQuote]

    /// Every door found, with numbers that are unique across the sheets.
    public let openings: [Opening]
    public let order: Order
    /// Faults between one sheet and another.
    public let across: [Finding]
    public let cutting: CutList
    public let fittings: [Fitting]
    public let quote: QuoteSum?
    public private(set) var issues: [Issue] = []
    private let step: Int

    /// Sheets of the same set that this order leaves aside, as long as nobody has said that it should.
    public let uncovered: [String]

    public init(project: String, date: Date = .now, sheets: [Sheet], setup: Setup = Setup(), issued: [IssuedQuote] = [], uncovered: [String] = []) {
        self.uncovered = uncovered; self.project = project; self.date = date; self.setup = setup; self.issued = issued
        let schedules = sheets.flatMap { $0.plan?.schedule ?? [] }
        step = Takeoff.step(sheets.compactMap { $0.plan?.openings.map(\.id).max() }.max() ?? 0)
        var list = sheets, all: [Opening] = []
        for i in list.indices where list[i].plan != nil {
            list[i].plan!.link(schedules)
            for k in list[i].plan!.openings.indices {
                list[i].plan!.openings[k].sheet = list[i].id
                list[i].plan!.openings[k].copies = list[i].copies
                if sheets.count > 1 { list[i].plan!.openings[k].read.id += (list[i].id + 1) * step }
            }
            list[i].findings = Checker.findings(list[i].plan!, rules: setup.widthRules, sheet: list[i].id).filter { f in !setup.settled.contains { $0.covers(f) } }
            all += list[i].plan!.openings
        }
        self.sheets = list
        openings = all
        across = Checker.across(list.compactMap { s in s.plan.map { (s.name, $0) } }).filter { f in !setup.settled.contains { $0.covers(f) } }
        order = Order(all, rules: setup.rules, prices: setup.prices)
        cutting = order.cutList
        fittings = FittingList.list(all, order: order, locks: setup.locks)
        quote = order.quote(setup.terms)
        issues = Readiness.issues(self)
    }

    /// The sheet a door is on, and its number there.
    public func locate(_ id: Int) -> (sheet: Int, door: Int) { sheets.count > 1 ? (id / step - 1, id % step) : (sheets.first?.id ?? 0, id) }

    /// Door 3 of the second sheet is door 2003.
    static func step(_ most: Int) -> Int { most < 1000 ? 1000 : most < 10_000 ? 10_000 : 100_000 }

    // MARK: - What may leave

    /// What stands between this and a final document, most serious first.
    public func blocking(_ o: Output) -> [Issue] { issues.filter { $0.need.map(o.needs.contains) ?? false } }
    public func isFinal(_ o: Output) -> Bool { blocking(o).isEmpty }
    /// "Ready", or "Draft: 3 things to settle".
    public func status(_ o: Output) -> String {
        let n = blocking(o).count
        return n == 0 ? "Ready" : "Draft: \(n) thing\(n == 1 ? "" : "s") to settle"
    }

    /// Doors that were found and aren't on the order, each with its reason.
    public var excluded: [(opening: Opening, why: Exclusion)] { openings.compactMap { o in o.exclusion.map { (o, $0) } } }
    /// Doors across all floors, which is also how many labels there are.
    public var quantity: Int { order.quantity }
    public func name(ofSheet id: Int) -> String { sheets.first { $0.id == id }?.name ?? "Sheet \(id + 1)" }
    /// Which sheets it covers, for the head of a document.
    public var scope: String {
        guard sheets.count > 1 else { return sheets.first.map { s in s.name + (s.copies > 1 ? ", for \(s.copies) floors" : "") } ?? "" }
        let floors = sheets.reduce(0) { $0 + $1.copies }
        return "\(sheets.count) sheets" + (floors > sheets.count ? ", \(floors) floors" : "")
    }
    public var emptiness: String {
        let why = sheets.compactMap(\.emptiness)
        return why.isEmpty ? "No sheets are included." : why.joined(separator: " ")
    }

    /// The quotation as it would go out now. Nil until every line has a price.
    public var quotation: IssuedQuote? {
        guard let q = quote, q.isComplete else { return nil }
        let t = setup.terms
        return IssuedQuote(label: t.label, client: t.client, date: date, lines: order.lines.map { l in
            IssuedQuote.Line(name: l.name, size: l.sizeText, quantity: l.quantity, rate: l.rate.known ?? .zero, amount: l.amount ?? .zero)
        }, goods: q.goods, discount: q.discount, net: q.net, tax: q.tax, payable: q.payable)
    }
}
