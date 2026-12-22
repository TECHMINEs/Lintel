import AppKit
import LintelCore
import Observation
import SwiftUI
import UniformTypeIdentifiers

/// The open drawing set, everything decided about it, and the order that follows.
@MainActor @Observable
final class ProjectModel {
    enum Mode: String, CaseIterable, Identifiable {
        case plan, order, compare
        var id: String { rawValue }
        var title: String { rawValue.prefix(1).uppercased() + rawValue.dropFirst() }
    }

    enum Tool: Equatable { case select, addDoor, measure }

    /// Whether what a person decided is safely on the disk.
    enum Saving: Equatable { case nothing, waiting, saved, failed(String), conflict }

    /// A question that has to be answered before the work can go on.
    enum Question: Identifiable, Equatable {
        case unusable(String, hasEarlier: Bool)
        case conflict
        var id: String { "\(self)" }
    }

    private(set) var url: URL?
    /// A project file the person chose, saved to in place of Lintel's own library.
    private(set) var document: URL?
    private(set) var project: Project?
    private(set) var sheets: [SheetModel] = []
    var current = 0 { didSet { if oldValue != current { tool = .select; refresh(); readCurrent() } } }
    var mode: Mode = .plan
    var tool: Tool = .select
    var paper = Preferences.object("paper") as? Bool ?? false { didSet { Preferences.set(paper, "paper") } }
    /// Workshop, prices, terms and settled questions. Changed only through `change`, so that every change can be undone.
    private(set) var setup = Preferences.usual
    /// The order covers every sheet and not only the one in view.
    private(set) var wholeSet = false
    /// Today's workshop numbers, when the project was saved with others.
    private(set) var newer: Setup?
    private(set) var saving: Saving = .nothing
    var question: Question?
    var problem: String?
    var showsKeys = false
    private(set) var recents = Preferences.recents

    /// What the order covers, and the sheet in view by itself. They are the same thing unless the whole set is ordered.
    private(set) var takeoff = Takeoff(project: "", sheets: [])
    private(set) var local = Takeoff(project: "", sheets: [])

    // The second issue, for Compare.
    private(set) var other: SheetModel?
    private(set) var otherName: String?
    private(set) var comparison: Comparison?

    /// Each change is a step of its own. Left to itself, UndoManager joins changes that come close together into one.
    @ObservationIgnored let undo: UndoManager = { let u = UndoManager(); u.groupsByEvent = false; return u }()
    @ObservationIgnored private var data = Data()
    @ObservationIgnored private var stamp: ProjectStore.Stamp?
    @ObservationIgnored private var timer: Task<Void, Never>?
    @ObservationIgnored private var isDirty = false
    @ObservationIgnored private var earlier: Project?
    /// Counts the plans opened, so that a slow page of one can't write into the next.
    @ObservationIgnored private var opened = 0

    var sheet: SheetModel? { sheets.indices.contains(current) ? sheets[current] : nil }
    var name: String { project?.name ?? "" }
    var isSample: Bool { url.map { $0.path.hasPrefix(Bundle.lintel.bundlePath) } ?? false }
    var ext: String { project.map { ($0.source.name as NSString).pathExtension.lowercased() } ?? "" }
    var rules: ShopRules { setup.rules }
    var naming: HandNaming { setup.naming }
    var order: Order { takeoff.order }

    // MARK: - Opening

    static let projectType = UTType(filenameExtension: ProjectFile.fileExtension) ?? .data
    static let types: [UTType] = [.pdf, .svg, .png, .jpeg, .heic, .tiff, UTType(filenameExtension: "dxf") ?? .data, projectType]

    func choose() {
        let p = NSOpenPanel()
        p.allowedContentTypes = Self.types
        p.message = "Choose a floor plan (PDF, DXF, SVG or a picture) or a Lintel project"
        if p.runModal() == .OK, let u = p.url { open(u) }
    }

    func open(_ u: URL) {
        do {
            let kind = u.pathExtension.lowercased(), bytes = try Data(contentsOf: u)
            if kind == ProjectFile.fileExtension {
                let (p, s) = try Preferences.library.store.load(u)
                guard let drawing = p.drawing else { throw ImportError.unreadable("This project doesn't hold its drawing, so it can't be opened by itself. Open the drawing, and Lintel will find the work you did on it.") }
                try start(p, drawing: drawing, at: u, document: u, stamp: s)
            } else {
                guard DrawingFile.extensions.contains(kind) else { throw ImportError.unsupported(u.pathExtension) }
                try start(nil, drawing: bytes, at: u, document: nil, stamp: nil)
            }
            if !isSample { remember(u) }
        } catch {
            problem = error.localizedDescription
        }
    }

    private func start(_ given: Project?, drawing: Data, at u: URL, document: URL?, stamp: ProjectStore.Stamp?) throws {
        let file = given?.source.name ?? u.lastPathComponent, kind = (file as NSString).pathExtension.lowercased()
        let pages: [(Int, String)] = kind == "pdf" ? try PDFReader.pages(of: drawing).map { ($0.index, String($0.index + 1)) } : [(0, "1")]
        guard !pages.isEmpty else { throw ImportError.empty("This PDF has no pages.") }
        flush()

        let source = Project.Source(name: file, data: drawing, pages: pages.count), usual = Preferences.usual
        var p = given ?? Project(name: (file as NSString).deletingPathExtension, source: source), s = stamp, old: [SheetRecord] = [], ask: Question?
        earlier = nil
        if given == nil {
            p.setup = usual
            switch Preferences.library.find(source) {
            case .nothing: break
            case .project(let saved, let at): p = saved; s = at
            case .old(let marks): old = marks; p.sheets = marks
            case .unusable(let why, let before): earlier = before; ask = .unusable(why.localizedDescription, hasEarlier: before != nil)
            }
        }
        p.drawing = nil
        opened += 1
        sheets.forEach { $0.stop() }
        undo.removeAllActions()
        data = drawing
        project = p; self.document = document; self.stamp = s
        url = u; setup = p.setup; wholeSet = p.wholeSet && pages.count > 1
        newer = s != nil && !p.setup.isLike(usual) ? usual : nil
        isDirty = false; saving = s == nil ? .nothing : .saved; question = ask
        sheets = pages.map { i, label in
            let m = SheetModel(id: i, label: label, known: p.sheets.first { $0.id == i }, isOld: !old.isEmpty)
            m.owner = self
            return m
        }
        other = nil; otherName = nil; comparison = nil
        mode = .plan; tool = .select
        current = 0
        refresh()
        readCurrent()
        if wholeSet { Task { await readAll() } }
    }

    func openSample() {
        if let u = Bundle.lintel.url(forResource: "Sample flat", withExtension: "pdf") { open(u) }
    }

    func close() {
        flush()
        opened += 1
        sheets.forEach { $0.stop() }
        url = nil; document = nil; project = nil; stamp = nil; earlier = nil; sheets = []; data = Data(); other = nil; comparison = nil; mode = .plan; question = nil; newer = nil
        saving = .nothing; isDirty = false
        setup = Preferences.usual
        undo.removeAllActions()
        refresh()
    }

    private func readCurrent() {
        guard let s = sheet else { return }
        let mine = opened
        Task {
            await s.read(data: data, ext: ext)
            guard mine == opened else { return }
            arrived()
            // Most sets have one sheet with dimensions. Go and find it rather than guess.
            if s.plan?.scale.isTrusted == false, sheets.count > 1, sheets.count <= 12 { await readAll() }
        }
    }

    /// Reads every page, for an order that covers the whole set.
    func readAll() async {
        let mine = opened
        for s in sheets where s.state == .waiting && !s.isLeftOut {
            await s.read(data: data, ext: ext)
            guard mine == opened else { return }
            arrived()
        }
    }

    /// A sheet has been read. Sheets of a set are plotted alike, so one sure scale can serve the others of the same paper size.
    private func arrived() {
        let ready = sheets.filter { $0.state == .ready }
        for s in ready {
            guard let p = s.plan, !p.scale.isTrusted, let better = ScaleReader.shared(with: p, among: ready.filter { $0 !== s }.compactMap { o in o.plan.map { (o.name, $0) } }) else { continue }
            s.borrow(better)
        }
        refresh()
    }

    func otherSchedules(than s: SheetModel) -> [ScheduleRow] { sheets.filter { $0 !== s }.flatMap { $0.plan?.schedule ?? [] } }

    /// Works everything out again. Every view and every export reads the result.
    func refresh() {
        let covered = wholeSet ? sheets.filter { !$0.isLeftOut } : [sheet].compactMap { $0 }
        takeoff = Takeoff(project: name, sheets: covered.map { $0.asSheet() }, setup: setup, issued: project?.issued ?? [])
        local = wholeSet ? Takeoff(project: name, sheets: [sheet].compactMap { $0?.asSheet() }, setup: setup) : takeoff
        if mode == .compare { refreshComparison() }
    }

    // MARK: - Changes

    private struct Memory {
        var setup: Setup
        var wholeSet: Bool
        var sheets: [SheetModel.Memory]
    }
    private var memory: Memory { Memory(setup: setup, wholeSet: wholeSet, sheets: sheets.map(\.memory)) }
    @ObservationIgnored private var last: (name: String, at: Date)?

    /// One thing a person did. Whatever it touched is undone together. Typing in one field is one change, not one for each key.
    func change(_ name: String, typing: Bool = false, _ body: () -> Void) {
        let before = memory
        body()
        if !(typing && last?.name == name && Date.now.timeIntervalSince(last!.at) < 2.5) { register(before, name) }
        last = typing ? (name, .now) : nil
        settle()
    }

    private func register(_ m: Memory, _ name: String) {
        undo.beginUndoGrouping()
        defer { undo.setActionName(name); undo.endUndoGrouping() }
        undo.registerUndo(withTarget: self) { me in MainActor.assumeIsolated {
            let now = me.memory
            me.setup = m.setup; me.wholeSet = m.wholeSet
            for (s, was) in zip(me.sheets, m.sheets) { s.memory = was }
            me.register(now, name)
            me.last = nil
            me.settle()
        } }
    }

    /// After any change: count again, remember the workshop for next time, and save.
    private func settle() {
        refresh()
        Preferences.usual = setup
        guard project != nil else { return }
        isDirty = true
        save()
    }

    func setUp<T: Equatable>(_ path: WritableKeyPath<Setup, T>, _ v: T, _ name: String, typing: Bool = false) {
        guard setup[keyPath: path] != v else { return }
        change(name, typing: typing) { setup[keyPath: path] = v }
    }
    /// Several settings at once, inside a change.
    func replaceSetup(_ s: Setup) { setup = s }
    func bind<T: Equatable>(_ path: WritableKeyPath<Setup, T>, _ name: String) -> Binding<T> {
        Binding(get: { self.setup[keyPath: path] }, set: { self.setUp(path, $0, name, typing: true) })
    }

    func coverAll(_ all: Bool) {
        guard all != wholeSet else { return }
        change(all ? "Order every sheet" : "Order this sheet") { wholeSet = all }
        if all { Task { await readAll() } }
    }

    /// Brings a project saved with other rates or measures up to today's.
    func useNewer() {
        guard let n = newer else { return }
        change("Use today's numbers") { setup.rules = n.rules; setup.widthRules = n.widthRules; setup.locks = n.locks }
        newer = nil
    }
    func keepOlder() { newer = nil }
    /// What the priced lines come to with today's numbers.
    var newerGoods: Money? { newer.map { n in Order(takeoff.openings, rules: n.rules, prices: setup.prices).goods } }

    // MARK: - Saving

    private var whole: Project? {
        guard var p = project else { return nil }
        p.setup = setup; p.wholeSet = wholeSet
        // Pages that haven't been read keep what was known about them.
        p.sheets = sheets.map(\.record).filter { !$0.isUntouched || !$0.doors.isEmpty }
        return p
    }

    /// Saves shortly after the last change, so typing doesn't write a file per key.
    private func save() {
        guard question == nil else { return }
        saving = .waiting
        timer?.cancel()
        timer = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            self?.flush()
        }
    }

    /// Writes now if anything has changed. False when it couldn't be written.
    @discardableResult
    func flush() -> Bool {
        timer?.cancel()
        guard isDirty, question == nil, let p = whole else { return true }
        do {
            if let document {
                var p = p
                p.drawing = data
                stamp = try Preferences.library.store.save(p, to: document, over: stamp, backup: Preferences.library.folder.appendingPathComponent("Earlier versions/\(p.id.uuidString).lintel"))
            } else { stamp = try Preferences.library.save(p, over: stamp) }
            isDirty = false; saving = .saved
            return true
        } catch ProjectError.changedElsewhere { saving = .conflict; question = .conflict }
        catch { saving = .failed(error.localizedDescription) }
        return false
    }

    /// Writes a file that holds the drawing and all the work on it. From then on, that file is the project.
    func saveAs() {
        guard let p = whole else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "\(FileName.safe(p.name)).\(ProjectFile.fileExtension)"
        panel.allowedContentTypes = [Self.projectType]
        panel.message = "The file holds the drawing and everything you decided, so it can be moved or sent."
        guard panel.runModal() == .OK, let u = panel.url else { return }
        saveCopy(to: u)
    }

    func saveCopy(to u: URL) {
        guard let p = whole else { return }
        var copy = p.duplicate(named: u.deletingPathExtension().lastPathComponent)
        copy.drawing = data
        do {
            let s = try Preferences.library.store.save(copy, to: u)
            copy.drawing = nil
            project = copy; document = u; url = u; stamp = s; isDirty = false; saving = .saved
            setup = copy.setup
            refresh(); remember(u)
        } catch { problem = error.localizedDescription }
    }

    /// The person's answer to work that can't be read. The unreadable file is moved aside and never written over.
    func answer(useEarlier: Bool) {
        guard case .unusable = question, let p = project else { return }
        do {
            try Preferences.library.setAside(p.source.fingerprint)
            question = nil; stamp = nil
            if useEarlier, let e = earlier {
                let keep = url
                isDirty = false
                try Preferences.library.save(e, over: nil)
                if let keep { open(keep) }
            }
        } catch { problem = "The unreadable file couldn't be moved aside, so nothing will be saved. \(error.localizedDescription)" }
    }

    /// The person's answer when the file changed while it was open. The version not chosen is kept beside it.
    func answer(keepMine: Bool) {
        guard question == .conflict, let p = whole, let place = document ?? Optional(Preferences.library.place(p.source.fingerprint)) else { return }
        do {
            let aside = place.deletingLastPathComponent().appendingPathComponent("\(place.deletingPathExtension().lastPathComponent), other version \(Int(Date.now.timeIntervalSince1970)).lintel")
            question = nil
            if keepMine {
                try Preferences.library.store.files.copy(place, to: aside)
                stamp = nil; isDirty = true
                flush()
            } else {
                var mine = p
                mine.drawing = document == nil ? nil : data
                try Preferences.library.store.save(mine, to: aside)
                isDirty = false
                if let u = url { open(u) }
            }
        } catch { problem = error.localizedDescription }
    }

    func forgetRecents() {
        recents = []
        Preferences.recents = []
        if Snapshots.folder == nil { NSDocumentController.shared.clearRecentDocuments(nil) }
    }

    private func remember(_ u: URL) {
        guard Snapshots.folder == nil else { return }
        recents = ([u] + recents.filter { $0 != u }).prefix(8).map { $0 }
        Preferences.recents = recents
        NSDocumentController.shared.noteNewRecentDocumentURL(u)
    }

    // MARK: - Settling

    /// Where an issue's doors are: the sheet and the numbers used on it.
    private func place(_ i: Issue, in t: Takeoff) -> (sheet: SheetModel?, doors: [Int]) {
        let at = i.openings.map { t.locate($0) }
        let id = i.sheet ?? at.first?.sheet
        return (sheets.first { $0.id == id }, at.filter { $0.sheet == id }.map(\.door))
    }

    /// Shows what an issue is about, wherever that is.
    func look(_ i: Issue, in t: Takeoff, _ control: CanvasControl) {
        let (s, doors) = place(i, in: t)
        switch i.fix {
        case .workshop, .timber, .price, .rates, .terms: mode = .order
        case .readSheet: if let s { current = sheets.firstIndex { $0 === s } ?? current }
        default:
            guard let s else { return }
            current = sheets.firstIndex { $0 === s } ?? current
            mode = .plan
            s.pointed = Set(doors)
            if i.fix == .setScale { tool = .measure; return }
            if let d = doors.first { s.selection = d; control.send(doors.count == 1 ? .show(d) : .fit) }
            else if let p = i.spot { s.selection = nil; control.send(.look(p)) }
        }
    }

    /// Accepts doors a person has looked at. Doubtful ones are never swept along.
    func accept(_ i: Issue, in t: Takeoff) {
        let (s, doors) = place(i, in: t)
        s?.edit(doors, "Accept \(doors.count == 1 ? "door" : "\(doors.count) doors")") { if !$0.isUnsure { $0.review = .accepted } }
    }

    func useUsualHeight(_ i: Issue, in t: Takeoff) {
        let (s, doors) = place(i, in: t), h = rules.usualHeight
        s?.edit(doors, "Set height") { $0.decision.height = h }
    }

    /// Settles a size by taking the schedule's figure, or the one that was drawn.
    func chooseSize(_ i: Issue, in t: Takeoff, scheduled: Bool) {
        let all = Dictionary(grouping: i.openings.map { t.locate($0) }, by: \.sheet)
        change(scheduled ? "Use the schedule's size" : "Use the drawn size") {
            for (id, list) in all { sheets.first { $0.id == id }?.quietly(list.map(\.door)) { o in o.decision.width = scheduled ? o.scheduled?.width : o.drawnWidth } }
        }
    }

    /// Leaves a finding as it is. If what it says changes, it comes back.
    func leave(_ f: Finding) { change("Leave as it is") { setup.settled.append(Settled(f)) } }

    func price(_ line: OrderLine, _ body: (inout LinePrice) -> Void) {
        var p = setup.prices.first { $0.line == line.id } ?? LinePrice(line: line.id)
        body(&p)
        change("Change price") {
            setup.prices.removeAll { $0.line == line.id }
            if p.price != nil || p.isFree || !p.supplier.isEmpty { setup.prices.append(p) }
        }
    }

    func rename(_ s: String) {
        let name = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name != project?.name else { return }
        project?.name = name
        isDirty = true
        refresh(); save()
    }

    /// Keeps a quotation as it went out, so that later changes can be seen against it.
    func issue(_ q: IssuedQuote) {
        guard let p = project, !p.issued.contains(where: { $0.label == q.label && $0.isSame(as: q) }) else { return }
        project?.issued.append(q)
        isDirty = true
        refresh(); save()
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
            var kind = u.pathExtension.lowercased(), bytes = try Data(contentsOf: u), known: [SheetRecord] = []
            if kind == ProjectFile.fileExtension {
                let p = try ProjectFile.decode(bytes)
                guard let d = p.drawing else { throw ImportError.unreadable("This project doesn't hold its drawing.") }
                bytes = d; known = p.sheets; kind = (p.source.name as NSString).pathExtension.lowercased()
            } else if DrawingFile.extensions.contains(kind), case .project(let p, _) = Preferences.library.find(.init(name: u.lastPathComponent, data: bytes, pages: 1)) { known = p.sheets }
            guard DrawingFile.extensions.contains(kind) else { throw ImportError.unsupported(u.pathExtension) }
            // The same page of the earlier set, or its last page when the set was shorter.
            let count = kind == "pdf" ? try PDFReader.pages(of: bytes).count : 1, page = min(sheet?.id ?? 0, max(0, count - 1)), mine = opened
            let s = SheetModel(id: page, label: "\(page + 1)", known: known.first { $0.id == page })
            other = s
            otherName = u.deletingPathExtension().lastPathComponent
            comparison = nil
            Task {
                await s.read(data: bytes, ext: kind)
                guard mine == opened, other === s else { return }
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
}

extension SheetModel {
    /// Changes doors inside a larger change, which takes care of undo.
    func quietly(_ ids: [Int], _ body: (inout Opening) -> Void) {
        var m = memory
        guard var p = m.plan else { return }
        for i in p.openings.indices where ids.contains(p.openings[i].id) { body(&p.openings[i]) }
        p.link(owner?.otherSchedules(than: self) ?? [])
        m.plan = p
        memory = m
    }
}

extension Setup {
    /// The same workshop. Whether the numbers were confirmed makes no difference to an order.
    func isLike(_ o: Setup) -> Bool {
        var a = rules, b = o.rules
        a.confirmed = true; b.confirmed = true
        return a == b && widthRules == o.widthRules && locks == o.locks
    }
}
