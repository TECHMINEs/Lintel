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
        await interactions(sheet)
        project.mode = .order
        await wait(1.0); shot("7-order", folder)
        project.rules.leafRate = 420; project.rules.frameRate = 135; project.rules.hingeRate = 90
        project.terms.firm = "Example Doors"; project.terms.address = "Faridabad, Haryana"; project.terms.client = "Sample client"
        window.setContentSize(NSSize(width: 1440, height: 2100))
        await wait(0.8); shot("7-order-tall", folder)
        project.mode = .compare
        window.setContentSize(size)
        await wait(0.8); shot("8-compare-empty", folder)
        project.compareWithSample()
        await wait(1.8); shot("9-compare", folder)
        for e in ProjectModel.Export.allCases { try? project.contents(of: e).write(to: folder.appendingPathComponent("export-\(e.rawValue).\(e.ext)")) }
        // A photograph of a plan, when one is given.
        if let path = ProcessInfo.processInfo.environment["LINTEL_PICTURE"] {
            CanvasView.still = false
            project.open(URL(fileURLWithPath: path))
            for _ in 0..<60 where project.sheet?.state != .ready { await wait(0.25) }
            print(String(format: "picture read in %.1f s", project.sheet?.readTime ?? 0))
            await wait(3.5); shot("10-picture", folder)
            if project.sheets.count > 1 {
                project.wholeSet = true
                project.mode = .order
                let began = Date()
                await project.readAll()
                print(String(format: "whole set read in %.1f s: %d sheets, %d doors ordered", Date().timeIntervalSince(began), project.sheets.count, project.order.quantity))
                for s in project.sheets { print("  \(s.name): \(s.openings.count) openings, \(s.state == .ready ? s.plan!.scale.explanation : "\(s.state)")") }
                await wait(1); shot("11-whole-set", folder)
            }
        }
        print("done")
    }

    /// Works the app the way a hand would, with real mouse and key events, and reports anything that didn't happen.
    private static func interactions(_ sheet: SheetModel) async {
        var failures = 0
        func expect(_ ok: Bool, _ what: String) { if !ok { failures += 1; print("FAILED: \(what)") } }
        guard let canvas = find(CanvasView.self, in: window.contentView!) else { return print("FAILED: no canvas") }
        control.send(.fit)
        await wait(0.3)
        func press(_ p: Point, clicks: Int = 1) {
            let at = canvas.convert(canvas.toView(p), to: nil)
            func event(_ t: NSEvent.EventType) -> NSEvent { NSEvent.mouseEvent(with: t, location: at, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: clicks, pressure: 1)! }
            canvas.mouseMoved(with: event(.mouseMoved)); canvas.mouseDown(with: event(.leftMouseDown)); canvas.mouseUp(with: event(.leftMouseUp))
        }
        func key(_ s: String, _ code: UInt16 = 0) {
            canvas.keyDown(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: s, charactersIgnoringModifiers: s, isARepeat: false, keyCode: code)!)
        }
        let undo = project.undo

        // Pick a door by clicking inside its swing, accept it, undo that.
        let d3 = sheet.openings.first { $0.into == "Toilet 1" }!
        press(d3.door.bounds.center)
        expect(sheet.selection == d3.id, "clicking a door picks it")
        key("a"); expect(sheet.selected?.review == .accepted, "A accepts")
        key("a"); expect(sheet.selected?.review == .pending, "A again takes it back")
        key("x"); expect(sheet.selected?.review == .rejected && !(sheet.selected?.isOrdered ?? true), "X rejects")
        await wait(0.1); undo.undo(); expect(sheet.selected?.review != .rejected, "undo brings it back")
        key("", 124); expect(sheet.selection != d3.id && sheet.selection != nil, "right arrow moves on")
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
        expect(sheet.selected?.tag == "D5" && sheet.selected?.addedByHand == true, "the new door takes the spare tag")
        expect(sheet.plan!.orphanTags.isEmpty && !sheet.findings.contains { $0.kind == .tagWithoutDoor }, "and the warning goes away")
        expect(project.tool == .select, "the tool puts itself away")
        await wait(0.1); undo.undo(); expect(sheet.openings.count == before && sheet.plan!.orphanTags.count == 1, "undo removes it")
        undo.redo(); expect(sheet.openings.count == before + 1, "redo puts it back"); undo.undo()

        // Correct a door and see the order follow.
        let d2 = sheet.openings.first { $0.tag == "D2" && $0.width < 850 }!
        sheet.edit(d2.id, "Change width") { $0.widthOverride = 900 }
        expect(!sheet.findings.contains { $0.kind == .sizeDiffersFromSchedule }, "a corrected width settles the clash")
        await wait(0.1); undo.undo()

        // Halve the scale and put it back: everything a person decided must survive.
        sheet.review(d3.id, .accepted)
        await wait(0.1)
        sheet.setScale(sheet.plan!.scale.millimetresPerUnit * 1.1)
        expect(sheet.openings.first { $0.into == "Toilet 1" }.map { abs($0.width - 825) < 3 && $0.review == .accepted } ?? false, "a new scale resizes doors and keeps decisions")
        await wait(0.1); undo.undo(); await wait(0.1); undo.undo()

        // Save, forget and reload: every decision must come back, on a freshly read plan.
        sheet.review(d3.id, .rejected)
        sheet.edit(d2.id, "Change width") { $0.widthOverride = 915; $0.tag = "D9" }
        sheet.add(hinge: orphan.at + Point(-300 * mm, 700 * mm), latch: orphan.at + Point(600 * mm, 700 * mm), side: orphan.at + Point(0, 1500 * mm))
        if let data = try? JSONEncoder().encode([0: SavedSheet(sheet)]), let back = try? JSONDecoder().decode([Int: SavedSheet].self, from: data)[0], var fresh = Plan.read(sheet.drawing!) {
            back.apply(to: &fresh)
            func key(_ p: Plan) -> [String] { p.openings.map { "\($0.tag ?? "-") \(Int($0.width)) \($0.review) \($0.closing.map { "\($0)" } ?? "-") \(Int($0.height ?? 0))" }.sorted() }
            expect(key(fresh) == key(sheet.plan!), "decisions survive being saved and reloaded")
            expect(fresh.orphanTags.isEmpty, "a tag taken by an added door stays taken")
        } else { expect(false, "decisions can be saved") }
        for _ in 0..<3 { await wait(0.05); undo.undo() }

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

    private static func find<T: NSView>(_ t: T.Type, in v: NSView) -> T? {
        if let v = v as? T { return v }
        for s in v.subviews { if let f = find(t, in: s) { return f } }
        return nil
    }

    static func wait(_ s: Double) async { try? await Task.sleep(for: .seconds(s)) }

    static func shot(_ name: String, _ folder: URL) {
        guard let v = window.contentView else { return }
        v.layoutSubtreeIfNeeded()
        let k = 2.0, w = Int(v.bounds.width * k), h = Int(v.bounds.height * k)
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
        rep.size = v.bounds.size
        v.cacheDisplay(in: v.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent(name + ".png"))
    }
}
