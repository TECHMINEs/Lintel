import Foundation
import LintelCore

/// One plan or project, read and ready to be written out in any form.
struct Job {
    var name: String
    var data: Data
    var ext: String
    var takeoff: Takeoff

    /// Where the app keeps its projects. Another folder can be named for a trial.
    static var library: ProjectLibrary {
        let home = ProcessInfo.processInfo.environment["LINTEL_HOME"].map { URL(fileURLWithPath: $0, isDirectory: true) }
        return ProjectLibrary(folder: home ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Lintel", isDirectory: true), store: ProjectStore(app: Lintel.version))
    }

    static func load(_ path: String, _ a: Arguments) throws -> Job {
        let u = URL(fileURLWithPath: path), bytes: Data
        do { bytes = try Data(contentsOf: u) } catch { throw Stop.because("\(u.lastPathComponent) can't be read. \(error.localizedDescription)") }
        var project: Project?, data = bytes, ext = u.pathExtension.lowercased()
        if ext == ProjectFile.fileExtension {
            let p = try ProjectFile.decode(bytes)
            guard let d = p.drawing else { throw Stop.because("\(u.lastPathComponent) doesn't hold its drawing. In Lintel, choose Save a Copy, which does.") }
            project = p; data = d; ext = (p.source.name as NSString).pathExtension.lowercased()
        }
        guard DrawingFile.extensions.contains(ext) else { throw ImportError.unsupported(ext) }
        let pages = ext == "pdf" ? try PDFReader.pages(of: data).count : 1
        guard pages > 0 else { throw ImportError.empty("This PDF has no pages.") }
        let source = Project.Source(name: u.lastPathComponent, data: data, pages: pages)
        var old: [SheetRecord] = []
        if project == nil, !a.has("--fresh") {
            switch library.find(source) {
            case .nothing: break
            case .project(let p, _): project = p; say("Using the decisions saved in Lintel for \(u.lastPathComponent). Add --fresh to ignore them.")
            case .old(let sheets): old = sheets; say("Using the decisions saved in Lintel for \(u.lastPathComponent). Add --fresh to ignore them.")
            case .unusable(let e, _): say("\(u.lastPathComponent): \(e.localizedDescription) It was read afresh.")
            }
        }

        let given = try scale(a), all = a.has("--all") || (project?.wholeSet == true && a.value("--page") == nil)
        let wanted: [Int]
        if let n = try a.page {
            guard n < pages else { throw Stop.because("\(u.lastPathComponent) has \(pages) page\(pages == 1 ? "" : "s"), so there is no page \(n + 1).") }
            wanted = [n]
        } else { wanted = all ? (0..<pages).filter { project?.sheet($0).isLeftOut != true } : [0] }

        var sheets: [Takeoff.Sheet] = []
        for n in wanted {
            let record = project?.sheet(n) ?? old.first { $0.id == n } ?? SheetRecord(id: n)
            do {
                let drawing = a.has("--no-words") && ImageReader.extensions.contains(ext) ? try ImageReaderAccess.read(data) : try DrawingFile.read(data, fileExtension: ext, page: n)
                var (plan, lost) = record.apply(to: Plan.read(drawing, scale: given ?? record.scale))
                if !old.isEmpty { ProjectFile.settle(&plan) }
                sheets.append(.init(id: n, name: record.name ?? SheetTitle.read(drawing) ?? "Sheet \(n + 1)", plan: plan, copies: record.copies, lost: lost))
            } catch {
                // One bad page doesn't spoil the rest. It is named, and it keeps the order from being final.
                guard wanted.count > 1 else { throw error }
                say("Page \(n + 1) of \(u.lastPathComponent) couldn't be read. \(error.localizedDescription)")
                sheets.append(.init(id: n, name: record.name ?? "Sheet \(n + 1)", state: .failed(error.localizedDescription), plan: nil, copies: record.copies))
            }
        }
        guard sheets.contains(where: { $0.plan != nil }) else { throw Stop.because("None of the pages of \(u.lastPathComponent) could be read.") }
        let name = project?.name ?? u.deletingPathExtension().lastPathComponent
        let onePage = try a.page != nil
        return Job(name: name, data: data, ext: ext, takeoff: Takeoff(project: name, sheets: shared(sheets), setup: project?.setup ?? Setup(), issued: project?.issued ?? [],
                                                                  uncovered: all || onePage || project?.coverageIsChosen == true ? [] : (0..<pages).filter { !wanted.contains($0) }.map { "page \($0 + 1)" }))
    }

    /// Sheets of a set are plotted alike, so one sure scale can serve the others of the same size, as in the app.
    private static func shared(_ sheets: [Takeoff.Sheet]) -> [Takeoff.Sheet] {
        var out = sheets
        for i in out.indices { if let p = out[i].plan, !p.scale.isTrusted, let better = ScaleReader.shared(with: p, among: sheets.enumerated().filter { $0.offset != i }.compactMap { s in s.element.plan.map { (s.element.name, $0) } }) {
            var record = SheetRecord(id: out[i].id)
            record.take(p)
            out[i].plan = record.apply(to: Plan.read(p.drawing, scale: better)).plan
        } }
        return out
    }

    /// A scale measured by a person: two points on the drawing, in its own units, and the real distance between them.
    private static func scale(_ a: Arguments) throws -> Scale? {
        guard let text = a.value("--calibrate") else { return nil }
        let v = text.split(separator: ",").compactMap { Double($0) }
        guard v.count == 5, let s = Scale.measured(from: Point(v[0], v[1]), to: Point(v[2], v[3]), millimetres: v[4]) else {
            throw Stop.usage("--calibrate needs two different points and the real distance in millimetres: x1,y1,x2,y2,mm.")
        }
        return s
    }
}
