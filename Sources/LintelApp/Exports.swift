import AppKit
import LintelCore
import UniformTypeIdentifiers

extension ProjectModel {
    enum Export: String, CaseIterable, Identifiable {
        case workbook, print, quote, cutting, labels, marked, csv
        var id: String { rawValue }
        var title: String {
            switch self {
            case .workbook: "Excel workbook"
            case .print: "Printable order"
            case .quote: "Quotation"
            case .cutting: "Cutting list"
            case .labels: "Door labels"
            case .csv: "CSV file"
            case .marked: "Marked-up plan"
            }
        }
        var detail: String {
            switch self {
            case .workbook: "Order, every door, fittings, prices and cutting"
            case .print: "PDF for the workshop, with hand diagrams"
            case .quote: "Prices, discount, GST and the amount in words"
            case .cutting: "Every bar drawn to scale, with the doors it is for"
            case .labels: "A sticker for every door, twelve to an A4 sheet"
            case .csv: "Plain rows for any other program"
            case .marked: "The plan as a PDF with its doors in red"
            }
        }
        var icon: String {
            switch self {
            case .workbook: "tablecells"
            case .print: "doc.text"
            case .quote: "indianrupeesign.square"
            case .cutting: "ruler"
            case .labels: "tag"
            case .csv: "list.bullet.rectangle"
            case .marked: "map"
            }
        }
        var ext: String { self == .workbook ? "xlsx" : self == .csv ? "csv" : "pdf" }
        /// What it has to be ready for. A workbook holds everything, but its first use is the order.
        var output: Output {
            switch self {
            case .workbook, .print: .order
            case .quote: .quotation
            case .cutting: .cutting
            case .labels: .labels
            case .csv: .quantities
            case .marked: .review
            }
        }
        var file: String { self == .marked ? "marked" : self == .labels ? "door labels" : self == .quote ? "quotation" : self == .cutting ? "cutting list" : "door order" }
    }

    private static let fonts = Fonts(display: "ChakraPetch-Bold", body: "IBMPlexSans-Regular", strong: "IBMPlexSans-SemiBold")

    func fileName(_ e: Export, _ t: Takeoff) -> String { "\(FileName.safe("\(t.project) \(e.file)\(t.isFinal(e.output) ? "" : " DRAFT")")).\(e.ext)" }

    /// Everything comes from the one snapshot handed in, so files written together agree even if something is edited meanwhile.
    func contents(of e: Export, from t: Takeoff) -> Data {
        switch e {
        case .workbook: return OrderExport.workbook(t).data()
        case .print: return OrderSheet.pdf(t, fonts: Self.fonts)
        case .quote: return Quotation.pdf(t, fonts: Self.fonts)
        case .cutting: return CuttingSheet.pdf(t, fonts: Self.fonts)
        case .labels: return DoorLabels.pdf(t, fonts: Self.fonts)
        case .csv: return Data(OrderExport.csv(t).utf8)
        case .marked:
            let pages = t.sheets.compactMap { s in s.plan.flatMap { p in sheets.first { $0.id == s.id }?.renderer.map { ($0, p.openings) } } }
            return pages.isEmpty ? Data() : PlanRenderer.markedPDF(pages, naming: t.setup.naming, title: "\(t.project), marked")
        }
    }

    /// Why an export has nothing to say yet. A draft is always allowed; an empty page isn't worth writing.
    func objection(_ e: Export, _ t: Takeoff) -> String? {
        if e != .marked, t.order.lines.isEmpty { return "There are no doors on this order. \(t.emptiness)" }
        if e == .quote, !t.order.isPriced { return "A quotation needs prices. Fill in your rates on the right of the Order page, or type a price beside a door." }
        return nil
    }

    func export(_ e: Export) {
        let t = takeoff
        if let why = objection(e, t) { mode = .order; problem = why; return }
        let p = NSSavePanel()
        p.nameFieldStringValue = fileName(e, t)
        p.allowedContentTypes = [UTType(filenameExtension: e.ext) ?? .data]
        let open = t.blocking(e.output)
        if !open.isEmpty { p.message = "This is a draft and says so on every page. \(open.count) thing\(open.count == 1 ? "" : "s") to settle, starting with: \(open[0].title)." }
        guard p.runModal() == .OK, let u = p.url else { return }
        do {
            try contents(of: e, from: t).write(to: u, options: .atomic)
            if e == .quote, t.isFinal(.quotation), let q = t.quotation { issue(q) }
            NSWorkspace.shared.activateFileViewerSelecting([u])
        } catch { problem = "The file couldn't be saved. \(error.localizedDescription)" }
    }

    /// Every document at once, into a folder of its own.
    func exportAll() {
        let t = takeoff
        guard !t.order.lines.isEmpty else { problem = "There are no doors on this order. \(t.emptiness)"; return }
        let p = NSOpenPanel()
        p.canChooseDirectories = true; p.canChooseFiles = false; p.canCreateDirectories = true
        p.prompt = "Export here"
        p.message = "Lintel makes a folder here with every document for \(t.project)."
        guard p.runModal() == .OK, let u = p.url else { return }
        do {
            let r = try writeAll(t, into: u)
            if !r.failed.isEmpty { problem = "These couldn't be written: \(r.failed.joined(separator: ", ")). The others are in \(r.folder.lastPathComponent)." }
            NSWorkspace.shared.activateFileViewerSelecting([r.folder])
        } catch { problem = "The folder couldn't be made. \(error.localizedDescription)" }
    }

    /// Writes into a hidden folder first and shows it only when it is complete, so a half-finished set is never mistaken for a whole one.
    func writeAll(_ t: Takeoff, into place: URL) throws -> (folder: URL, failed: [String]) {
        let f = FileManager.default, base = FileName.safe("\(t.project) doors")
        var folder = place.appendingPathComponent(base, isDirectory: true), n = 1
        while f.fileExists(atPath: folder.path) { n += 1; folder = place.appendingPathComponent("\(base) \(n)", isDirectory: true) }
        let part = place.appendingPathComponent(".\(folder.lastPathComponent).part", isDirectory: true)
        try? f.removeItem(at: part)
        try f.createDirectory(at: part, withIntermediateDirectories: false)
        var failed: [String] = []
        for e in Export.allCases where objection(e, t) == nil {
            do { try contents(of: e, from: t).write(to: part.appendingPathComponent(fileName(e, t))) } catch { failed.append(e.title) }
        }
        try f.moveItem(at: part, to: folder)
        return (folder, failed)
    }
}
