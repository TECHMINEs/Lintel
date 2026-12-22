import AppKit
import CryptoKit
import Foundation
import LintelCore
import Observation
import UniformTypeIdentifiers

/// The open drawing set, and the settings that apply to all of them.
@MainActor @Observable
final class ProjectModel {
    enum Mode: String, CaseIterable, Identifiable {
        case plan, order, compare
        var id: String { rawValue }
        var title: String { rawValue.prefix(1).uppercased() + rawValue.dropFirst() }
    }

    enum Tool: Equatable { case select, addDoor, measure }

    private(set) var url: URL?
    private(set) var sheets: [SheetModel] = []
    var current = 0 { didSet { if oldValue != current { tool = .select; readCurrent() } } }
    var mode: Mode = .plan
    var tool: Tool = .select
    var paper = UserDefaults.standard.bool(forKey: "paper") { didSet { Self.settings?.set(paper, forKey: "paper") } }
    var naming = HandNaming(rawValue: UserDefaults.standard.string(forKey: "naming") ?? "") ?? .indian { didSet { Self.settings?.set(naming.rawValue, forKey: "naming") } }
    var rules: ShopRules = ProjectModel.load("rules") ?? ShopRules() { didSet { Self.store(rules, "rules") } }
    var widthRules: [WidthRule] = ProjectModel.load("widthRules") ?? WidthRule.usual { didSet { Self.store(widthRules, "widthRules"); sheets.forEach { $0.check() } } }
    var locks: [LockRule] = ProjectModel.load("locks") ?? LockRule.usual { didSet { Self.store(locks, "locks") } }
    var terms: QuoteTerms = ProjectModel.load("terms") ?? QuoteTerms() { didSet { Self.store(terms, "terms") } }
    var wholeSet = false
    var problem: String?
    private(set) var recents: [URL] = ProjectModel.loadRecents()

    // The second issue, for Compare.
    private(set) var other: SheetModel?
    private(set) var otherName: String?
    private(set) var comparison: Comparison?

    @ObservationIgnored let undo = UndoManager()
    @ObservationIgnored private var data = Data()
    @ObservationIgnored private var fingerprint = ""
    @ObservationIgnored private var saving: Task<Void, Never>?

    var sheet: SheetModel? { sheets.indices.contains(current) ? sheets[current] : nil }
    var name: String { url?.deletingPathExtension().lastPathComponent ?? "" }
    var isSample: Bool { url.map { $0.path.hasPrefix(Bundle.lintel.bundlePath) } ?? false }

    // MARK: - Opening

    static let types: [UTType] = [.pdf, .svg, .png, .jpeg, .heic, .tiff, UTType(filenameExtension: "dxf") ?? .data]

    func choose() {
        let p = NSOpenPanel()
        p.allowedContentTypes = Self.types
        p.message = "Choose a floor plan: PDF, DXF, SVG or a picture"
        if p.runModal() == .OK, let u = p.url { open(u) }
    }

    func open(_ u: URL) {
        do {
            let ext = u.pathExtension.lowercased()
            guard DrawingFile.extensions.contains(ext) else { throw ImportError.unsupported(u.pathExtension) }
            let bytes = try Data(contentsOf: u)
            let pages: [(Int, String)] = ext == "pdf" ? try PDFReader.pages(of: bytes).map { ($0.index, String($0.index + 1)) } : [(0, "1")]
            guard !pages.isEmpty else { throw ImportError.empty("This PDF has no pages.") }
            flush()
            data = bytes
            fingerprint = SHA256.hash(data: bytes).prefix(16).map { String(format: "%02x", $0) }.joined()
            let saved = Self.loadSaved(fingerprint)
            undo.removeAllActions()
            url = u
            sheets = pages.map { i, label in
                let s = SheetModel(id: i, label: label)
                s.owner = self
                s.saved = saved?[i]
                return s
            }
            other = nil; otherName = nil; comparison = nil
            mode = .plan; tool = .select; wholeSet = false
            // The firm's details carry over from plan to plan. The client's must not.
            terms.client = ""; terms.number = ""
            current = 0
            readCurrent()
            if !isSample { remember(u) }
        } catch {
            problem = error.localizedDescription
        }
    }

    func openSample() {
        if let u = Bundle.lintel.url(forResource: "Sample flat", withExtension: "pdf") { open(u) }
    }

    func close() {
        flush()
        url = nil; sheets = []; data = Data(); other = nil; comparison = nil; mode = .plan
        undo.removeAllActions()
    }

    private func readCurrent() {
        guard let s = sheet, let ext = url?.pathExtension else { return }
        Task {
            await s.read(data: data, ext: ext)
            shareScale()
            // Most sets have one sheet with dimensions. Go and find it rather than guess.
            if s.plan?.scale.isTrusted == false, sheets.count > 1, sheets.count <= 12 { await readAll() }
        }
    }

    /// Sheets of a set are plotted alike, so one sure scale can serve the others of the same paper size.
    private func shareScale() {
        for s in sheets where s.state == .ready && s.plan?.scale.isTrusted == false {
            let donor = sheets.first { o in
                guard o !== s, o.state == .ready, let p = o.plan, p.scale.isTrusted, let a = o.drawing?.bounds, let b = s.drawing?.bounds else { return false }
                if case .sibling = p.scale.source { return false }
                return abs(a.width - b.width) < 0.02 * a.width && abs(a.height - b.height) < 0.02 * a.height
            }
            if let donor { s.borrow(donor.plan!.scale, from: donor.name) }
        }
    }

    /// Reads every page, for an order that covers the whole set.
    func readAll() async {
        guard let ext = url?.pathExtension else { return }
        for s in sheets where s.state == .waiting { await s.read(data: data, ext: ext) }
        shareScale()
    }

    // MARK: - The order

    /// Doors that count towards the order. Across a set, ids are made unique by sheet.
    var ordered: [Opening] {
        guard wholeSet, sheets.count > 1 else { return sheet?.openings ?? [] }
        return sheets.flatMap { s in s.openings.map { o in var c = o; c.door.id = (s.id + 1) * 1000 + o.id; return c } }
    }

    var schedule: [ScheduleRow] {
        guard wholeSet, sheets.count > 1 else { return sheet?.plan?.schedule ?? [] }
        var seen = Set<String>()
        return sheets.flatMap { $0.plan?.schedule ?? [] }.filter { seen.insert($0.tag).inserted }
    }

    var order: Order { Order(ordered, schedule: schedule, rules: rules) }

    var warnings: [String] {
        let list = wholeSet ? sheets : [sheet].compactMap { $0 }
        var out = list.flatMap { s in s.findings.filter { $0.weight == .wrong }.map { (list.count > 1 ? "\(s.name): " : "") + $0.sentence } }
        let doubtful = ordered.filter(\.isUnsure).count
        if doubtful > 0 { out.insert(doubtful == 1 ? "One possible door is left out until you accept or reject it." : "\(doubtful) possible doors are left out until you accept or reject them.", at: 0) }
        if list.contains(where: { $0.plan?.scale.isTrusted == false }) { out.insert("The scale was not confirmed, so every width may be off.", at: 0) }
        return out
    }

    var details: OrderDetails {
        var d = OrderDetails(project: name, sheet: wholeSet ? "All \(sheets.count) sheets" : sheets.count > 1 ? sheet?.name ?? "" : "One sheet", naming: naming, warnings: warnings)
        d.locks = locks
        return d
    }

    var fittings: [Fitting] { FittingList.list(ordered, order: order, locks: locks) }

    enum Export: String, CaseIterable, Identifiable {
        case workbook, print, quote, labels, marked, csv
        var id: String { rawValue }
        var title: String {
            switch self {
            case .workbook: "Excel workbook"
            case .print: "Printable order"
            case .quote: "Quotation"
            case .labels: "Door labels"
            case .csv: "CSV file"
            case .marked: "Marked-up plan"
            }
        }
        var detail: String {
            switch self {
            case .workbook: "Order, every door, fittings and cutting list"
            case .print: "PDF for the workshop, with hand diagrams"
            case .quote: "Prices, GST and the amount in words"
            case .labels: "A sticker for every door, twelve to an A4 sheet"
            case .csv: "Plain rows for any other program"
            case .marked: "This sheet as a PDF with doors in red"
            }
        }
        var icon: String {
            switch self {
            case .workbook: "tablecells"
            case .print: "doc.text"
            case .quote: "indianrupeesign.square"
            case .labels: "tag"
            case .csv: "list.bullet.rectangle"
            case .marked: "map"
            }
        }
        var ext: String { self == .workbook ? "xlsx" : self == .csv ? "csv" : "pdf" }
    }

    private static let fonts = OrderSheet.Fonts(display: "ChakraPetch-Bold", body: "IBMPlexSans-Regular", strong: "IBMPlexSans-SemiBold")

    func contents(of e: Export) -> Data {
        switch e {
        case .workbook: OrderExport.workbook(order, openings: ordered, details: details).data()
        case .print: OrderSheet.pdf(order, details: details, fonts: Self.fonts)
        case .quote: Quotation.pdf(order, terms: terms, details: details, fonts: Self.fonts)
        case .labels: DoorLabels.pdf(ordered, order: order, details: details, fonts: Self.fonts)
        case .csv: Data(OrderExport.csv(order, naming: naming).utf8)
        case .marked: sheet?.renderer?.markedPDF(openings: sheet?.openings ?? [], naming: naming, title: name) ?? Data()
        }
    }

    func export(_ e: Export) {
        if e == .quote, order.price == 0 {
            mode = .order
            problem = "A quotation needs prices. Fill in your rates on the right of the Order page first."
            return
        }
        let p = NSSavePanel()
        p.nameFieldStringValue = "\(name) \(e == .marked ? "marked" : e == .labels ? "door labels" : e == .quote ? "quotation" : "door order").\(e.ext)"
        p.allowedContentTypes = [UTType(filenameExtension: e.ext) ?? .data]
        guard p.runModal() == .OK, let u = p.url else { return }
        do { try contents(of: e).write(to: u, options: .atomic); NSWorkspace.shared.activateFileViewerSelecting([u]) }
        catch { problem = "The file couldn't be saved. \(error.localizedDescription)" }
    }

    // MARK: - Compare

    func chooseOther() {
        let p = NSOpenPanel()
        p.allowedContentTypes = Self.types
        p.message = "Choose the earlier issue of this sheet"
        if p.runModal() == .OK, let u = p.url { compare(with: u) }
    }

    func compare(with u: URL) {
        do {
            guard DrawingFile.extensions.contains(u.pathExtension.lowercased()) else { throw ImportError.unsupported(u.pathExtension) }
            let bytes = try Data(contentsOf: u)
            // The same page of the earlier set, or its first page when the set was shorter.
            let count = u.pathExtension.lowercased() == "pdf" ? try PDFReader.pages(of: bytes).count : 1
            let s = SheetModel(id: min(current, max(0, count - 1)), label: "1")
            other = s
            otherName = u.deletingPathExtension().lastPathComponent
            comparison = nil
            Task {
                await s.read(data: bytes, ext: u.pathExtension)
                if case .failed(let why) = s.state { problem = why; other = nil; return }
                refreshComparison()
            }
        } catch { problem = error.localizedDescription }
    }

    func compareWithSample() {
        if let u = Bundle.lintel.url(forResource: "Sample flat, earlier issue", withExtension: "pdf") { compare(with: u) }
    }

    func refreshComparison() {
        guard let old = other?.plan, let new = sheet?.plan else { comparison = nil; return }
        comparison = Comparison.between(old, new)
    }

    // MARK: - Memory

    private static var folder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Lintel", isDirectory: true)
    }

    /// Saves shortly after the last change, so typing doesn't write a file per key.
    func save() {
        saving?.cancel()
        saving = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            self?.flush()
        }
        if mode == .compare { refreshComparison() }
    }

    func flush() {
        // Picture and test runs leave nothing behind.
        guard Snapshots.folder == nil, !fingerprint.isEmpty, sheets.contains(where: { $0.state == .ready }), undo.canUndo || undo.canRedo else { return }
        let all = Dictionary(uniqueKeysWithValues: sheets.compactMap { s -> (Int, SavedSheet)? in
            s.state == .ready ? (s.id, SavedSheet(s)) : s.saved.map { (s.id, $0) }
        })
        try? FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        if let d = try? JSONEncoder().encode(all) { try? d.write(to: Self.folder.appendingPathComponent(fingerprint + ".json"), options: .atomic) }
    }

    private static func loadSaved(_ print: String) -> [Int: SavedSheet]? {
        Snapshots.folder != nil ? nil : (try? Data(contentsOf: folder.appendingPathComponent(print + ".json"))).flatMap { try? JSONDecoder().decode([Int: SavedSheet].self, from: $0) }
    }

    private static var settings: UserDefaults? { Snapshots.folder == nil ? .standard : nil }

    private static func load<T: Decodable>(_ key: String) -> T? {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }

    private static func store<T: Encodable>(_ v: T, _ key: String) {
        settings?.set(try? JSONEncoder().encode(v), forKey: key)
    }

    private func remember(_ u: URL) {
        recents = ([u] + recents.filter { $0 != u }).prefix(6).map { $0 }
        UserDefaults.standard.set(recents.map(\.path), forKey: "recents")
        NSDocumentController.shared.noteNewRecentDocumentURL(u)
    }

    private static func loadRecents() -> [URL] {
        (UserDefaults.standard.stringArray(forKey: "recents") ?? []).map { URL(fileURLWithPath: $0) }.filter { FileManager.default.fileExists(atPath: $0.path) }
    }
}
