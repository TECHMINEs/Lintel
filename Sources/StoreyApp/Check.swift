import AppKit
import WebKit

/// Goes through the whole path from a brief to a saved file without showing a window, and writes what it saw into a folder.
///
///     STOREY_CHECK=/some/folder Storey.app/Contents/MacOS/Storey          the whole path
///     STOREY_CHECK_AGAIN=1 STOREY_CHECK=/the/same/folder …                started a second time: is the work still there?
///     STOREY_CHECK_CLEAR=1 STOREY_CHECK=/the/same/folder …                takes away what the check kept in the Library
@MainActor
enum Check {
    private static let env = ProcessInfo.processInfo.environment
    static var folder: URL? { env["STOREY_CHECK"].map { URL(fileURLWithPath: $0, isDirectory: true) } }
    private static var failed = 0, asked: [String] = []
    private static let planner = Planner.shared

    private static func say(_ ok: Bool, _ what: String) { print(ok ? "  ok  \(what)" : "  FAILED  \(what)"); if !ok { failed += 1 } }
    @discardableResult private static func js(_ code: String) async -> Any? { (try? await planner.view.callAsyncJavaScript(code, arguments: [:], in: nil, contentWorld: .page)) ?? nil }
    private static func wait(_ until: () async -> Bool) async -> Bool { for _ in 0..<120 { if await until() { return true }; try? await Task.sleep(for: .milliseconds(50)) }; return false }
    private static func text(_ u: URL) -> String { (try? String(contentsOf: u, encoding: .utf8)) ?? "" }

    static func run(in folder: URL) async -> Bool {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // Work is kept apart from the person's own, under a name that belongs to this folder.
        let mark = folder.appendingPathComponent("store.txt"), id = UUID(uuidString: text(mark)) ?? UUID()
        try? id.uuidString.write(to: mark, atomically: true, encoding: .utf8)
        // A store can only be taken away by a start that hasn't used it, and only once WebKit is awake.
        if env["STOREY_CHECK_CLEAR"] != nil { _ = WKWebView(); do { try await WKWebsiteDataStore.remove(forIdentifier: id); return true } catch { print("FAILED: \(error.localizedDescription)"); return false } }
        planner.store = WKWebsiteDataStore(forIdentifier: id)
        planner.place = { name in asked.append(name); return folder.appendingPathComponent(name) }
        let window = NSWindow(contentRect: NSRect(x: -20000, y: -20000, width: 1440, height: 900), styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = planner.view
        say(await planner.ready(), "the page is there")
        if env["STOREY_CHECK_AGAIN"] != nil {
            say(await js("return storey.office.project.title") as? String == "Second" , "the work is still there after a new start")
            say((await js("return storey.office.plan.walls.length") as? Int ?? 0) > 8, "with its walls")
            await shot(folder, "after-a-new-start")
            return finish()
        }
        say(await wait { planner.view.title?.hasSuffix("Storey") == true }, "it is called Storey")

        // From a brief to a plan.
        await js("storey.office.project = { ...storey.office.project, title: 'First' }; storey.desk.stage; document.querySelector('.way')?.click()")
        await js("const t = [...document.querySelectorAll('textarea')][0]; t.value = '2 BHK, kitchen, common bathroom, balcony'; t.dispatchEvent(new Event('input', { bubbles: true })); t.dispatchEvent(new Event('change', { bubbles: true })); await storey.makeLayouts()")
        say(await wait { (await js("return storey.office.plan.walls.length") as? Int ?? 0) > 8 }, "a brief becomes a plan")
        await js("[...document.querySelectorAll('button')].find((b) => b.textContent === 'Work on this one')?.click()")
        await shot(folder, "plan")

        // Saved once with a question, and from then on into the same file.
        let first = folder.appendingPathComponent("First.storey"), copy = folder.appendingPathComponent("Second.storey")
        await js("storey.save()")
        say(await wait { FileManager.default.fileExists(atPath: first.path) } && asked == ["First.storey"], "Save asks for a place and writes the file")
        say(await wait { await js("return storey.office.filed === storey.office.project") as? Bool == true }, "the page knows that it is saved")
        let was = text(first)
        await js("storey.office.change('Rename', (p) => ({ ...p, title: 'Second' })); storey.save()")
        say(await wait { text(first) != was && text(first).contains("Second") } && asked.count == 1, "Save again goes into the same file without a question")
        await js("storey.save(true)")
        say(await wait { FileManager.default.fileExists(atPath: copy.path) } && asked.count == 2, "Save As asks again")

        // Opened from Finder, also under the name that projects had before.
        let old = folder.appendingPathComponent("Older.roomwright")
        try? was.write(to: old, atomically: true, encoding: .utf8)
        let opened = await planner.take(old), title = await js("return storey.office.project.title") as? String
        say(opened && title == "First", "a file with the old ending opens")
        await js("storey.office.change('Rename', (p) => ({ ...p, title: 'Changed' })); storey.save()")
        say(await wait { text(old).contains("Changed") } && asked.count == 2, "and is saved where it was")
        let broken = folder.appendingPathComponent("Broken.storey")
        try? "nonsense".write(to: broken, atomically: true, encoding: .utf8)
        let refused = await planner.take(broken) == false
        await js("storey.office.change('Rename', (p) => ({ ...p, title: 'Still here' })); storey.save()")
        say(await wait { text(old).contains("Still here") } && refused && text(broken) == "nonsense", "a damaged file is refused, and never written over")

        // Papers, and nothing beyond this computer.
        let before = asked.count
        await js("storey.office.tab = 'sheet'; storey.office.tell(); await new Promise((r) => setTimeout(r, 300)); [...document.querySelectorAll('button')].find((b) => b.textContent.trim() === 'Save as PDF')?.click()")
        say(await wait { asked.count == before + 1 && asked.last?.hasSuffix(".pdf") == true }, "a drawing sheet becomes a PDF")
        if let name = asked.last { say(await wait { (try? Data(contentsOf: folder.appendingPathComponent(name)))?.starts(with: Data("%PDF-".utf8)) == true }, "and lies on the disk: \(name)") }
        await shot(folder, "sheet")
        say(await js("try { await fetch('https://example.invalid/'); return 'went' } catch { return 'stopped' }") as? String == "stopped", "it can't reach the network")
        await js("location.href = 'https://example.invalid/'")
        try? await Task.sleep(for: .milliseconds(300))
        say(planner.view.url?.scheme == Planner.scheme, "it can't lead to another page")

        await planner.take(copy)
        await planner.keep()
        try? await Task.sleep(for: .milliseconds(800))
        return finish()
    }
    private static func shot(_ folder: URL, _ name: String) async {
        try? await Task.sleep(for: .milliseconds(400))
        guard let i = try? await planner.view.takeSnapshot(configuration: nil), let t = i.tiffRepresentation, let png = NSBitmapImageRep(data: t)?.representation(using: .png, properties: [:]) else { return say(false, "a picture of the \(name)") }
        try? png.write(to: folder.appendingPathComponent("\(name).png"))
    }
    private static func finish() -> Bool {
        print(failed == 0 ? "all passed" : "\(failed) failed")
        return failed == 0
    }
}
