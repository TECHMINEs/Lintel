import AppKit
import LintelCore
import SwiftUI

/// Draws the app's screens to PNG files without opening a window. Used to check the interface and to make the README pictures.
///
///     LINTEL_SNAPSHOTS=/some/folder Lintel.app/Contents/MacOS/Lintel
@MainActor
enum Snapshots {
    static var folder: URL? { ProcessInfo.processInfo.environment["LINTEL_SNAPSHOTS"].map { URL(fileURLWithPath: $0, isDirectory: true) } }

    private static var window: NSWindow!
    private static var project: ProjectModel!
    private static var control: CanvasControl!

    static func run(into folder: URL) async {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        project = ProjectModel.shared
        control = CanvasControl()
        project.paper = false
        let size = NSSize(width: 1440, height: 900)
        window = NSWindow(contentRect: NSRect(x: -20000, y: -20000, width: size.width, height: size.height), styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: .darkAqua)
        let host = NSHostingView(rootView: RootView(project: project, control: control).preferredColorScheme(.dark).tint(Ink.red))
        host.frame = NSRect(origin: .zero, size: size)
        window.contentView = host

        // LINTEL_PART=work leaves out the pictures, and =pictures leaves out everything else, so that both can run at once.
        let part = ProcessInfo.processInfo.environment["LINTEL_PART"]
        if part == "work" {
            CanvasView.still = true
            project.openSample()
            for _ in 0..<100 where project.sheet?.state != .ready { await wait(0.05) }
            await wait(0.3)
            await interactions(project.sheet!); await work(folder); await saving(folder)
            return print("done")
        }
        await wait(2.2); shot("1-welcome", folder)
        project.openSample()
        await wait(1.0); shot("2-reveal", folder)
        await wait(3.0); shot("3-plan", folder)
        CanvasView.still = true
        guard let sheet = project.sheet, sheet.state == .ready else { print("sample not ready: \(String(describing: project.sheet?.state))"); return }
        let d1 = sheet.openings.first { $0.tag == "D1" }!.id
        sheet.selection = d1
        await wait(2.0); shot("4-door", folder)
        control.send(.show(d1))
        await wait(1.6); shot("5-close-up", folder)
        project.paper = true
        control.send(.fit)
        await wait(1.4); shot("6-paper", folder)
        project.paper = false
        if part == nil { await interactions(sheet) }
        project.mode = .order
        await wait(1.0); shot("7-order", folder)
        await work(folder)
        window.setContentSize(NSSize(width: 1440, height: 2100))
        project.mode = .order
        await wait(0.8); shot("8-order-ready", folder)
        window.setContentSize(size)
        project.mode = .plan
        await wait(0.8); shot("9-plan-ready", folder)
        project.mode = .compare
        await wait(0.8); shot("10-compare-empty", folder)
        project.compareWithSample()
        await wait(1.8); shot("11-compare", folder)
        if part == nil { await saving(folder) }
        await lists(folder)
        // A photograph of a plan, or a set of sheets, when one is given.
        if let path = ProcessInfo.processInfo.environment["LINTEL_PICTURE"] {
            CanvasView.still = false
            project.open(URL(fileURLWithPath: path))
            for _ in 0..<120 where project.sheet?.state != .ready { await wait(0.25) }
            print(String(format: "picture read in %.1f s", project.sheet?.readTime ?? 0))
            await wait(3.5); shot("12-picture", folder)
            if project.sheets.count > 1 {
                project.mode = .order
                let began = Date()
                project.coverAll(true)
                await project.readAll()
                print(String(format: "whole set read in %.1f s: %d sheets, %d doors ordered", Date().timeIntervalSince(began), project.sheets.count, project.order.quantity))
                for s in project.sheets { print("  \(s.name): \(s.openings.count) openings, \(s.state == .ready ? s.plan!.scale.explanation : "\(s.state)")") }
                await wait(1); shot("13-whole-set", folder)
                let page = NSWindow(contentRect: NSRect(x: -5000, y: 0, width: 1000, height: 740), styleMask: .borderless, backing: .buffered, defer: false)
                page.isReleasedWhenClosed = false
                page.contentView = NSHostingView(rootView: CheckSheet(project: project, roomy: true) { _ in }.frame(width: 1000, height: 740).font(.text(14)).foregroundStyle(Ink.body).environment(\.colorScheme, .dark))
                page.orderBack(nil); await wait(2.5); shot("14-side-by-side", folder, of: page.contentView); page.close()
            }
        }
        print("done")
    }

    private static var failures = 0
    private static func expect(_ ok: Bool, _ what: String) { if !ok { failures += 1; print("FAILED: \(what)") } }

    /// Works the app the way a hand would, with real mouse and key events, and reports anything that didn't happen.
    private static func interactions(_ sheet: SheetModel) async {
        failures = 0
        guard let canvas = find(CanvasView.self, in: window.contentView!) else { return print("FAILED: no canvas") }
        control.send(.fit)
        await wait(0.3)
        func press(_ p: Point, clicks: Int = 1) {
            let at = canvas.convert(canvas.toView(p), to: nil)
            func event(_ t: NSEvent.EventType) -> NSEvent { NSEvent.mouseEvent(with: t, location: at, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: clicks, pressure: 1)! }
            canvas.mouseMoved(with: event(.mouseMoved)); canvas.mouseDown(with: event(.leftMouseDown)); canvas.mouseUp(with: event(.leftMouseUp))
        }
        func key(_ s: String, _ code: UInt16 = 0, shift: Bool = false) {
            canvas.keyDown(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: shift ? .shift : [], timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: s, charactersIgnoringModifiers: s, isARepeat: false, keyCode: code)!)
        }
        let undo = project.undo

        // Pick a door by clicking inside its swing, accept it, undo that.
        let d3 = sheet.openings.first { $0.into == "Toilet 1" }!
        press(d3.door.bounds.center)
        expect(sheet.selection == d3.id, "clicking a door picks it")
        key("a"); expect(sheet.selected?.isAccepted == true, "A accepts")
        key("a"); expect(sheet.selected?.review == .pending, "A again takes it back")
        key("x"); expect(sheet.selected?.review == .rejected && sheet.selected?.isOrdered == false, "X leaves it out")
        expect(project.takeoff.excluded.contains { $0.opening.id == d3.id }, "and it is listed among those left out")
        await wait(0.1); undo.undo(); expect(sheet.selected?.review != .rejected, "undo brings it back")
        key("", 124); expect(sheet.selection != d3.id && sheet.selection != nil, "right arrow moves on")
        let here = sheet.selection
        key("\t", 48); key("\t", 48, shift: true); expect(sheet.selection == here, "Tab and Shift Tab go there and back")
        key("", 53); expect(sheet.selection == nil, "Escape clears the choice")

        // Tab through every door once.
        var seen = Set<Int>()
        for _ in sheet.openings { key("\t", 48); if let s = sheet.selection { seen.insert(s) } }
        expect(seen.count == sheet.openings.count, "Tab visits every door")

        // Add the missing D5 between two real line ends, then undo it.
        let before = sheet.openings.count, mm = 1 / sheet.plan!.scale.millimetresPerUnit
        let orphan = sheet.plan!.orphanTags.first!
        project.tool = .addDoor
        await wait(0.2)
        press(orphan.at + Point(-300 * mm, 700 * mm)); press(orphan.at + Point(600 * mm, 700 * mm)); press(orphan.at + Point(0, 1500 * mm))
        expect(sheet.openings.count == before + 1, "three clicks add a door")
        expect(sheet.selected?.tag == "D5" && sheet.selected?.addedByHand == true && sheet.selected?.isAccepted == true, "the new door takes the spare tag, and counts as checked")
        expect(sheet.plan!.orphanTags.isEmpty && !project.takeoff.issues.contains { $0.finding?.kind == .tagWithoutDoor }, "and the warning goes away")
        expect(project.tool == .select, "the tool puts itself away")
        await wait(0.1); undo.undo(); expect(sheet.openings.count == before && sheet.plan!.orphanTags.count == 1, "undo removes it")
        undo.redo(); expect(sheet.openings.count == before + 1, "redo puts it back"); undo.undo()

        // Correct a door and see the order follow.
        let d2 = sheet.openings.first { $0.tag == "D2" && $0.width < 850 }!
        sheet.edit(d2.id, "Change width") { $0.decision.width = 900 }
        expect(!project.takeoff.issues.contains { $0.finding?.kind == .sizeDiffersFromSchedule }, "a corrected width settles the clash")
        await wait(0.1); undo.undo()
        expect(project.takeoff.issues.contains { $0.finding?.kind == .sizeDiffersFromSchedule }, "and undoing it brings the clash back")

        // Another scale: decisions stay, and an acceptance lapses only where the size it covered has changed.
        let bare = sheet.openings.first { $0.tag == nil && !$0.isUnsure }!
        sheet.edit([d3.id, bare.id], "Accept 2 doors") { $0.review = .accepted }
        await wait(0.1)
        sheet.setScale(Scale(millimetresPerUnit: sheet.plan!.scale.millimetresPerUnit * 1.1, source: .manual), between: nil)
        let after = sheet.openings.first { $0.id == bare.id }!
        expect(abs(after.drawnWidth - 990) < 3 && !after.isAccepted && !after.lapse.isEmpty && after.isOrdered, "a new scale resizes a door and its acceptance lapses")
        expect(sheet.openings.first { $0.id == d3.id }?.isAccepted == true, "a door sized by the schedule stays accepted")
        await wait(0.1); undo.undo()
        expect(sheet.openings.first { $0.id == bare.id }?.isAccepted == true, "undoing the scale brings the acceptance back")
        await wait(0.1); undo.undo()

        // Turning a door round twice leaves it as it was.
        let turned = sheet.openings.first { $0.tag == "D1" }!
        func flip(_ hinge: Bool) { sheet.edit(turned.id, "Turn") { o in
            let l = o.door.leaves[0]
            o.decision.leaves = hinge ? [Leaf(hinge: l.latch, latch: l.hinge, tip: l.latch + (l.tip - l.hinge))] : [Leaf(hinge: l.hinge, latch: l.latch, tip: l.hinge - (l.tip - l.hinge))]
        } }
        flip(true); expect(sheet.openings.first { $0.id == turned.id }?.hand == turned.hand?.reversed, "swapping the hinge side changes the hand")
        await wait(0.1); undo.undo(); expect(sheet.openings.first { $0.id == turned.id }?.hand == turned.hand, "and undo restores it")

        // Zoom about a point leaves that point where it was.
        let p = d3.door.opening.midpoint, was = canvas.toView(p)
        canvas.scale(by: 2, around: was)
        expect(abs(canvas.toView(p).x - was.x) < 0.01 && abs(canvas.toView(p).y - was.y) < 0.01, "zoom holds the point under the pointer")
        control.send(.fit)
        sheet.selection = nil
        project.tool = .select
        await wait(0.3)
        print(failures == 0 ? "interactions: all passed" : "interactions: \(failures) failed")
    }

    /// Takes the sample from a first reading to an order that is final, only by what the buttons do.
    private static func work(_ folder: URL) async {
        failures = 0
        let sheet = project.sheet!
        func issue(_ kind: Finding.Kind) -> Issue? { project.takeoff.issues.first { $0.finding?.kind == kind && $0.need != nil } }
        func issue(_ start: String) -> Issue? { project.takeoff.issues.first { $0.id.hasPrefix(start) } }
        expect(!project.takeoff.isFinal(.order) && project.fileName(.print, project.takeoff).contains("DRAFT"), "a fresh reading is only a draft, and its file name says so")

        let doubtful = sheet.openings.first(where: \.isUnsure)
        if let doubtful { sheet.review(doubtful.id, .rejected) }
        if let i = issue(.sizeDiffersFromSchedule) { project.chooseSize(i, in: project.takeoff, scheduled: false) }
        expect(issue(.sizeDiffersFromSchedule) == nil && sheet.openings.contains { $0.tag == "D2" && $0.decision.width == 800 }, "keeping the drawn size settles it")
        if let i = issue(.tagWithoutDoor), let f = i.finding { project.leave(f) }
        expect(issue(.tagWithoutDoor) == nil, "a finding can be left as it is")
        if let i = issue("height|") { project.useUsualHeight(i, in: project.takeoff) }
        expect(issue("height|") == nil, "the usual height can be confirmed")
        if let i = issue("unseen|") { project.accept(i, in: project.takeoff) }
        expect(sheet.openings.filter(\.isOrdered).allSatisfy(\.isAccepted), "every door can be accepted together")
        expect(!project.takeoff.isFinal(.order), "it stays a draft until the workshop's numbers are confirmed")
        project.setUp(\.rules.confirmed, true, "Confirm workshop numbers")
        expect(project.takeoff.isFinal(.order), "then the order is final: \(project.takeoff.blocking(.order).map(\.title))")
        expect(!project.takeoff.isFinal(.quotation) && project.objection(.quote, project.takeoff) != nil, "without prices there is no quotation")

        project.setUp(\.rules.leafRate, Money(paise: 42_000), "Rate"); project.setUp(\.rules.frameRate, Money(paise: 13_500), "Rate"); project.setUp(\.rules.hingeRate, Money(paise: 9000), "Rate")
        project.setUp(\.terms.firm, "Example Doors", "Firm"); project.setUp(\.terms.address, "Faridabad, Haryana", "Address"); project.setUp(\.terms.client, "Sample client", "Client"); project.setUp(\.terms.number, "7", "Number")
        project.setUp(\.terms.gstConfirmed, true, "GST")
        expect(project.takeoff.blocking(.quotation).count == 1, "only the slider's price is missing")
        let slider = project.order.lines.first(where: \.isBoughtIn)!
        project.price(slider) { $0.price = Money(paise: 1_265_000); $0.supplier = "Slider supplier" }
        expect(project.takeoff.isFinal(.quotation), "with it the quotation is final")
        let q = project.takeoff.quotation!
        project.issue(q)
        project.setUp(\.rules.leafRate, Money(paise: 50_000), "Rate")
        expect(issue("terms|number") != nil, "a quotation number can't be used again for another amount")
        await wait(0.1); project.undo.undo()
        expect(issue("terms|number") == nil && project.takeoff.quotation?.isSame(as: q) == true, "undoing the rate brings the same quotation back")

        let place = folder.appendingPathComponent("exports", isDirectory: true)
        try? FileManager.default.removeItem(at: place)
        try? FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
        let r = try? project.writeAll(project.takeoff, into: place)
        let names = (try? FileManager.default.contentsOfDirectory(atPath: r?.folder.path ?? "")) ?? []
        expect(r?.failed.isEmpty == true && names.count == ProjectModel.Export.allCases.count && !names.contains { $0.contains("DRAFT") }, "everything exports together, and none of it is a draft")
        print(failures == 0 ? "a whole job: all passed" : "a whole job: \(failures) failed")
    }

    /// Saves, closes and opens again, and gets into the kinds of trouble a disk can cause.
    private static func saving(_ folder: URL) async {
        failures = 0
        let plan = folder.appendingPathComponent("Plan for saving.pdf"), files = FileManager.default
        try? files.removeItem(at: plan)
        try? files.copyItem(at: Bundle.lintel.url(forResource: "Sample flat", withExtension: "pdf")!, to: plan)
        // The sample's work belongs to the drawing's contents, so a renamed copy finds it.
        func state() -> [String] {
            project.takeoff.openings.map { "\($0.id) \($0.tag ?? "-") \($0.width) \($0.height ?? 0) \($0.hand.map { "\($0)" } ?? "-") \($0.isAccepted) \($0.review) \($0.decision.note ?? "")" }.sorted()
        }
        func ready() async { for _ in 0..<80 where project.sheet?.state != .ready { await wait(0.05) } }
        let sheet = project.sheet!, some = sheet.openings.first { $0.tag == "D3" }!
        sheet.edit(some.id, "Note") { $0.decision.note = "Ask about this one"; $0.into = "Store" }
        let was = state(), total = project.takeoff.quotation?.payable
        expect(project.flush() && project.saving == .saved, "the work is saved")
        project.close()
        expect(project.sheets.isEmpty && project.takeoff.openings.isEmpty, "closing clears everything")
        project.open(plan); await ready()
        expect(state() == was, "every decision comes back, under another file name too")
        expect(project.takeoff.quotation?.payable == total && total != nil, "and so does the price")
        expect(project.newer == nil, "nothing is said about rates that haven't changed")

        // Today's rates change while the project is closed.
        project.close()
        var usual = Preferences.usual
        usual.rules.leafRate = Money(paise: 60_000)
        Preferences.usual = usual
        project.open(plan); await ready()
        expect(project.newer != nil && project.takeoff.quotation?.payable == total, "an old project keeps its own rates and says that others exist")
        project.useNewer()
        expect(project.newer == nil && project.rules.leafRate == Money(paise: 60_000), "and takes the new ones only when told")
        await wait(0.1); project.undo.undo(); project.flush()

        // A copy is a project of its own.
        let copy = folder.appendingPathComponent("A copy.lintel")
        try? files.removeItem(at: copy)
        project.saveCopy(to: copy)
        project.sheet!.edit(some.id, "Tag") { $0.tag = "D77" }
        project.flush(); project.close()
        project.open(plan); await ready()
        expect(!project.takeoff.openings.contains { $0.tag == "D77" }, "changing a copy leaves the original alone")
        project.close(); project.open(copy); await ready()
        expect(project.takeoff.openings.contains { $0.tag == "D77" } && project.document == copy, "the copy opens by itself, drawing and all")

        // Something else writes to the file while it is open.
        if let d = try? Data(contentsOf: copy), var p = try? ProjectFile.decode(d) {
            p.name = "Changed elsewhere"
            try? ProjectFile.encode(p).write(to: copy)
        }
        project.sheet!.edit(some.id, "Tag") { $0.tag = "D78" }
        expect(!project.flush() && project.question == .conflict, "a change made elsewhere is noticed")
        project.answer(keepMine: true)
        let beside = (try? files.contentsOfDirectory(atPath: folder.path))?.filter { $0.contains("other version") } ?? []
        expect(project.saving == .saved && beside.count == 1, "both versions are kept")
        for b in beside { try? files.removeItem(at: folder.appendingPathComponent(b)) }
        project.close()

        // The saved file is damaged.
        let print16 = Project.fingerprint((try? Data(contentsOf: plan)) ?? Data()), place = Preferences.library.place(print16)
        try? Data("not a project".utf8).write(to: place)
        project.open(plan); await ready()
        if case .unusable(_, let earlier) = project.question { expect(earlier, "the version before it is offered") } else { expect(false, "a damaged file is noticed") }
        project.sheet!.edit(some.id, "Tag") { $0.tag = "D79" }
        project.flush()
        expect((try? Data(contentsOf: place)) == Data("not a project".utf8), "nothing is written over a file that can't be read")
        project.answer(useEarlier: true); await ready()
        expect(project.question == nil && !project.takeoff.openings.contains { $0.tag == "D79" } && project.takeoff.openings.contains(where: \.isAccepted), "the earlier version comes back")
        project.close()

        // A list, worked on, and then changed: the work stays with its doors, and what belonged to a door that is gone is reported.
        let list = folder.appendingPathComponent("A list.\(DoorList.fileExtension)"), longer = folder.appendingPathComponent("A longer list.\(DoorList.fileExtension)")
        for l in [list, longer] { try? files.removeItem(at: l) }
        try? Data("# left = clockwise\nD1 1050 x 2100 mm, 1 nos, 1 left\nD2 900 x 2100 mm, 4 nos, 3 left, 1 right".utf8).write(to: list)
        project.open(list); await ready()
        expect(project.takeoff.order.quantity == 5 && project.takeoff.openings.allSatisfy(\.isAccepted), "a list opens as a plan with its doors accepted")
        project.tool = .measure
        expect(project.tool == .select, "nothing is measured on a list")
        project.sheet!.edit(3, "Site size") { $0.decision.site = SiteSize(width: 912, height: 2095) }
        project.setUp(\.terms.client, "Client A", "Client")
        do { try project.follow(with: DoorList("# left = clockwise\nD9 1200 x 2100 mm, 1 nos, double\nD1 1050 x 2100 mm, 1 nos, 1 left\nD2 900 x 2100 mm, 5 nos, 3 left, 2 right"), at: longer) } catch { expect(false, "the changed list opens: \(error)") }
        await ready()
        expect(project.takeoff.order.quantity == 7 && project.sheet!.openings.first { $0.id == 3 }?.decision.site?.width == 912, "a changed list keeps what was measured")
        expect(project.setup.terms.client == "Client A" && project.url == longer && project.name == "A longer list", "and the client goes along")
        project.flush(); project.close(); project.open(longer); await ready()
        expect(project.sheet!.openings.first { $0.id == 3 }?.decision.site?.width == 912, "and all of it is saved")
        do { try project.follow(with: DoorList("# left = clockwise\nD1 1050 x 2100 mm, 1 nos, 1 left"), at: longer) } catch { expect(false, "the shorter list opens: \(error)") }
        await ready()
        expect(project.takeoff.issues.contains { $0.fix == .lost } && !project.takeoff.isFinal(.quantities), "work on a door that left the list is reported")
        project.sheet!.forgetLost()
        expect(!project.takeoff.issues.contains { $0.fix == .lost }, "and can be forgotten")
        project.close()
        for l in [list, longer] { try? files.removeItem(at: l) }

        // Opening another plan while one is being read.
        project.open(plan); project.openSample(); await ready(); await wait(0.5)
        expect(project.isSample && project.sheets.count == 1 && project.sheet?.state == .ready, "a plan opened over another replaces it cleanly")
        try? files.removeItem(at: plan); try? files.removeItem(at: copy)
        print(failures == 0 ? "saving: all passed" : "saving: \(failures) failed")
    }

    /// The window for a list of sizes, and the plan that is drawn from one.
    private static func lists(_ folder: URL) async {
        let text = "Site: Lake View, tower B\nD1 3'-6\" x 7'-0\" 1 no left teak\nD2 900x2100 4 nos 3L 1R\nD3 2.6 x 7 6 nos bathroom\nSD1 2400 x 2400 sliding"
        let page = NSWindow(contentRect: NSRect(x: -5000, y: 0, width: 960, height: 680), styleMask: .borderless, backing: .buffered, defer: false)
        page.isReleasedWhenClosed = false
        page.contentView = NSHostingView(rootView: ListSheet(project: project, text: text, name: nil).font(.text(14)).foregroundStyle(Ink.body).environment(\.colorScheme, .dark))
        page.orderBack(nil); await wait(1.5); shot("15-list", folder, of: page.contentView); page.close()
        let u = folder.appendingPathComponent("Lake View.\(DoorList.fileExtension)")
        try? Data(DoorList("# left = clockwise\nD1 1050x2100 1 no left teak\nD2 900x2100 4 nos 3L 1R\nD3 750x2100 6 nos 4L 2R\nSD1 2400x2400 sliding 1").settled.utf8).write(to: u)
        CanvasView.still = true
        project.open(u)
        for _ in 0..<60 where project.sheet?.state != .ready { await wait(0.1) }
        await wait(1); shot("16-from-list", folder)
        project.close()
    }

    private static func find<T: NSView>(_ t: T.Type, in v: NSView) -> T? {
        if let v = v as? T { return v }
        for s in v.subviews { if let f = find(t, in: s) { return f } }
        return nil
    }

    static func wait(_ s: Double) async { try? await Task.sleep(for: .seconds(s)) }

    static func shot(_ name: String, _ folder: URL, of other: NSView? = nil) {
        guard let v = other ?? window.contentView else { return }
        v.layoutSubtreeIfNeeded()
        let k = 2.0, w = Int(v.bounds.width * k), h = Int(v.bounds.height * k)
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
        rep.size = v.bounds.size
        v.cacheDisplay(in: v.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent(name + ".png"))
    }
}
