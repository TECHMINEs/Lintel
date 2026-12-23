import Foundation
import LintelCore

let help = """
Lintel \(Lintel.version) finds the doors on a floor plan and writes the order for them.

  lintel read <plan> [--json]            list the doors, and anything to settle before ordering
  lintel order <plan> [--out file]       write the order as .xlsx, .csv or .pdf
  lintel mark <plan> [--out file]        write the plan with its doors marked in red, as .pdf
  lintel compare <earlier> <later>       list the doors that changed

  --page n         one page of a PDF, starting at 1. Without it, the first
  --all            every page
  --as what        for order: order, quotation, cutting, labels or quantities
  --final          for order: write nothing unless it is ready to be used
  --fresh          ignore decisions saved in the app
  --calibrate x1,y1,x2,y2,mm    set the scale from two points on the drawing and the real distance between them

Plans can be PDF, DXF, SVG, PNG, JPEG, HEIC or TIFF, or a project saved from the app. read, order and mark take
several at once, and --out can then name a folder.

The exit status is 0 when everything was done, 1 when something failed, and 2 when an order was written but is still a
draft. A draft says so on every page, with what has to be settled.

\(Lintel.scoring)

For work on Lintel itself, with a folder of FloorPlanCAD drawings, see docs/BENCHMARK.md.
"""

/// Where a file goes. Two plans of the same name in one run don't overwrite each other.
struct Destination {
    let out: String?, many: Bool
    var taken = Set<String>()

    mutating func file(_ name: String, _ ext: String) throws -> URL {
        var isFolder: ObjCBool = false
        let exists = out.map { FileManager.default.fileExists(atPath: $0, isDirectory: &isFolder) } ?? false
        if let out, !(exists && isFolder.boolValue), !many, !out.hasSuffix("/") { return URL(fileURLWithPath: out) }
        if let out, exists, !isFolder.boolValue { throw Stop.because("\(out) is a file. With several plans, --out names a folder.") }
        let folder = URL(fileURLWithPath: out ?? ".", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let base = FileName.safe(name)
        var n = 1, u = folder.appendingPathComponent("\(base).\(ext)")
        while !taken.insert(u.path.lowercased()).inserted { n += 1; u = folder.appendingPathComponent("\(base) \(n).\(ext)") }
        return u
    }
}

/// Runs one step for each plan, and carries on past those that fail.
func forEach(_ files: [String], _ what: String, _ step: (String) throws -> Bool) throws -> Int32 {
    guard !files.isEmpty else { throw Stop.usage("Name a plan to \(what).") }
    var failed: [String] = [], drafts = 0
    for (n, f) in files.enumerated() {
        // Only when somebody is watching. In a log or a script it would be a line for every plan and nothing to act on.
        if files.count > 1, isatty(STDERR_FILENO) == 1 { say("\(n + 1) of \(files.count)  \(URL(fileURLWithPath: f).lastPathComponent)") }
        do { if try !step(f) { drafts += 1 } }
        catch let e as Stop { if case .usage = e { throw e }; failed.append(f); say("\(f): \(e.localizedDescription)") }
        catch { failed.append(f); say("\(f): \(error.localizedDescription)") }
    }
    if files.count > 1 { say("\(files.count - failed.count) of \(files.count) done." + (failed.isEmpty ? "" : " Not done: \(failed.joined(separator: ", "))")) }
    return failed.isEmpty ? (drafts > 0 ? 2 : 0) : 1
}

func run() throws -> Int32 {
    let raw = CommandLine.arguments
    guard raw.count > 1 else { print(help); return 1 }
    if ["help", "--help", "-h"].contains(raw[1]) { print(help); return 0 }
    if ["version", "--version"].contains(raw[1]) { print("Lintel \(Lintel.version)\n\(Lintel.scoring)"); return 0 }
    let a = try Arguments(raw)
    if a.has("--help") { print(help); return 0 }

    switch a.command {
    case "read":
        var reports: [Report] = []
        let code = try forEach(a.files, "read") { f in
            let j = try Job.load(f, a)
            if a.has("--json") { reports.append(Report(j, file: URL(fileURLWithPath: f).lastPathComponent)) } else { print(Report.text(j)) }
            return true
        }
        if a.has("--json"), !reports.isEmpty {
            let e = JSONEncoder()
            e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            print(String(decoding: a.files.count == 1 ? try e.encode(reports[0]) : try e.encode(reports), as: UTF8.self))
        }
        return code
    case "order":
        guard let what = a.value("--as").map({ Output(rawValue: $0) }) ?? .some(.order), what != .review else { throw Stop.usage("--as can be order, quotation, cutting, labels or quantities.") }
        var to = Destination(out: a.value("--out"), many: a.files.count > 1)
        return try forEach(a.files, "order from") { f in
            let j = try Job.load(f, a), t = j.takeoff, usual = what == .order ? "xlsx" : what == .quantities ? "csv" : "pdf"
            let u = try to.file("\(j.name) \(what == .order ? "door order" : what.title.lowercased())", usual), ext = u.pathExtension.lowercased()
            let whole = what == .order && ext == "csv" ? Output.quantities : what
            let missing = t.blocking(whole)
            if a.has("--final"), !missing.isEmpty { throw Stop.because("Not written. \(missing.count) thing\(missing.count == 1 ? "" : "s") to settle first:\n" + missing.map { "  \($0.sentence)" }.joined(separator: "\n")) }
            let data: Data = switch (what, ext) {
            case (.order, "xlsx"): OrderExport.workbook(t).data()
            case (.order, "csv"), (.quantities, "csv"): Data(OrderExport.csv(t).utf8)
            case (.order, "pdf"): OrderSheet.pdf(t)
            case (.quotation, "pdf"): Quotation.pdf(t)
            case (.cutting, "pdf"): CuttingSheet.pdf(t)
            case (.labels, "pdf"): DoorLabels.pdf(t)
            default: throw Stop.usage(what == .order ? "Orders can be saved as .xlsx, .csv or .pdf." : "\(what.title) can be saved as .\(usual).")
            }
            guard !data.isEmpty else { throw Stop.because("There is nothing to write. \(t.emptiness)") }
            try data.write(to: u, options: .atomic)
            print("\(t.quantity) door\(t.quantity == 1 ? "" : "s") written to \(u.path)")
            if !missing.isEmpty { say("It is a draft. To settle:\n" + missing.map { "  \($0.sentence)" }.joined(separator: "\n")) }
            return missing.isEmpty
        }
    case "mark":
        var to = Destination(out: a.value("--out"), many: a.files.count > 1)
        return try forEach(a.files, "mark") { f in
            let j = try Job.load(f, a), u = try to.file("\(j.name) marked", "pdf")
            let pages = j.takeoff.sheets.compactMap { s in s.plan.map { p in
                (PlanRenderer(drawing: p.drawing, pdfData: j.ext == "pdf" ? j.data : nil, page: s.id, picture: ImageReader.extensions.contains(j.ext) ? ImageReader.image(j.data) : nil), p.openings)
            } }
            try PlanRenderer.markedPDF(pages, naming: j.takeoff.setup.hands, title: "\(j.name), marked").write(to: u, options: .atomic)
            print("Marked plan written to \(u.path)")
            return true
        }
    case "compare":
        guard a.files.count == 2 else { throw Stop.usage("Give the earlier issue, then the later one.") }
        let old = try Job.load(a.files[0], a), new = try Job.load(a.files[1], a)
        func plans(_ j: Job) -> [(name: String, plan: Plan)] { j.takeoff.sheets.compactMap { s in s.plan.map { (s.name, $0) } } }
        let p = plans(old), q = plans(new)
        guard !p.isEmpty, !q.isEmpty else { throw Stop.because("One of them couldn't be read.") }
        let c = SetComparison.between(p, q), many = c.sheets.count > 1
        for s in c.sheets {
            if s.before == nil { print("New sheet\t\(s.name)") } else if s.after == nil { print("No longer in the set\t\(s.name)") }
            for x in s.comparison?.changes ?? [] { print("\(x.kind.title)\t\(x.title)\t\(x.detail)\(many ? "\t\(s.name)" : "")") }
        }
        print("\(c.changes) change\(c.changes == 1 ? "" : "s"), \(c.unchanged) door\(c.unchanged == 1 ? "" : "s") the same")
        return 0
    default:
        if try runTool(a.command, a) { return 0 }
        throw Stop.usage("There is no command \(a.command).")
    }
}

do { exit(try run()) } catch { say(error.localizedDescription); exit(1) }
