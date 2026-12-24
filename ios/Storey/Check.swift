#if DEBUG
import QuickLook
import UIKit
import WebKit

/// Goes through a whole job on the device and writes what it saw into its Documents folder. Only builds for trying out have it.
///
///     STOREY_CHECK=1      the whole path, in a library of its own        STOREY_CHECK=2      started a second time: is the work still there?
@MainActor
enum Check {
    private static var failed = 0, lines: [String] = [], given: [URL] = []
    private static func say(_ ok: Bool, _ what: String) { lines.append(ok ? "  ok  \(what)" : "  FAILED  \(what)"); print(lines.last!); if !ok { failed += 1 } }
    static func start(_ p: PlannerController) {
        guard let part = ProcessInfo.processInfo.environment["STOREY_CHECK"] else { return }
        p.pass = { given.append($0) }
        Task {
            await run(p, second: part == "2")
            lines.append(failed == 0 ? "all passed" : "\(failed) failed")
            try? lines.joined(separator: "\n").write(to: p.library.folder.appendingPathComponent("check-\(part).txt"), atomically: true, encoding: .utf8)
            print(lines.last!)
            if ProcessInfo.processInfo.environment["STOREY_STAY"] == nil { exit(failed == 0 ? 0 : 1) }
        }
    }
    private static func run(_ p: PlannerController, second: Bool) async {
        @discardableResult func js(_ code: String) async -> Any? { (try? await p.web.callAsyncJavaScript(code, arguments: [:], in: nil, contentWorld: .page)) ?? nil }
        func wait(_ until: () async -> Bool) async -> Bool { for _ in 0..<160 { if await until() { return true }; try? await Task.sleep(for: .milliseconds(50)) }; return false }
        func names() -> [String] { p.library.list().map(\.name).sorted() }
        func shot(_ n: String) async { try? await Task.sleep(for: .milliseconds(500)); if let i = try? await p.web.takeSnapshot(configuration: nil), let d = i.pngData() { try? d.write(to: p.library.folder.appendingPathComponent("\(n).png")) } }
        say(await p.ready(), "the page is there")
        if second {
            say(await wait { await js("return storey.office.project.title") as? String == "Lake house" }, "the project is still there after a new start")
            say(await wait { (await js("return storey.office.plan.walls.length") as? Int ?? 0) > 8 }, "with its walls")
            await js("storey.office.change('Rename', (p) => ({ ...p, title: 'Lake house again' }))")
            say(await wait { names().contains("Lake house again.storey") && !names().contains("Lake house.storey") }, "and goes on in the same file")
            return
        }
        for n in names() { p.library.drop(n) }
        await js("document.querySelector('.way')?.click()")
        await js("const t = document.querySelector('textarea'); t.value = '2 BHK, kitchen, common bathroom, balcony'; for (const e of ['input', 'change']) t.dispatchEvent(new Event(e, { bubbles: true })); await storey.makeLayouts(); [...document.querySelectorAll('button')].find((b) => b.textContent === 'Work on this one')?.click()")
        say(await wait { (await js("return storey.office.plan.walls.length") as? Int ?? 0) > 8 }, "a brief becomes a plan")
        await js("storey.office.change('Rename', (p) => ({ ...p, title: 'Villa' }))")
        say(await wait { names() == ["Villa.storey"] }, "it is saved by itself, under its name")
        await js("storey.office.change('Rename', (p) => ({ ...p, title: 'Lake house' }))")
        say(await wait { names() == ["Lake house.storey"] }, "a new name is a new name for the same file")
        await shot("plan")
        await js("storey.begin(); document.querySelector('.way')")
        await js("storey.office.change('Rename', (p) => ({ ...p, title: 'Villa', brief: 'Two rooms' }))")
        say(await wait { names() == ["Lake house.storey", "Villa.storey"] }, "a second project lies beside it")
        await js("storey.device.shelf()")
        say(await wait { (await js("return document.querySelectorAll('.book').length") as? Int) == 2 }, "both are on the shelf")
        await shot("shelf")
        await js("document.querySelector('[aria-label=\"Delete Villa\"]').click()")
        say(await wait { names() == ["Lake house.storey"] }, "one is deleted")
        say(await wait { await js("const b = [...document.querySelectorAll('dialog button')].find((x) => x.textContent === 'Bring it back'); b?.click(); return !!b") as? Bool == true }, "and can be brought back")
        say(await wait { names() == ["Lake house.storey", "Villa.storey"] }, "it is there again")
        _ = await wait { await js("const b = document.querySelector('[aria-label=\"Open Lake house\"]'); b?.click(); return !!b") as? Bool == true }
        say(await wait { await js("return storey.office.project.title") as? String == "Lake house" }, "the first one opens again")
        await js("storey.office.tab = 'sheet'; storey.office.tell(); await new Promise((r) => setTimeout(r, 300)); [...document.querySelectorAll('button')].find((b) => b.textContent.trim() === 'Save as PDF')?.click()")
        say(await wait { given.last.flatMap { try? Data(contentsOf: $0) }?.starts(with: Data("%PDF-".utf8)) == true }, "a drawing sheet becomes a PDF to share: \(given.last?.lastPathComponent ?? "none")")
        // Without the check in between, a drawing is shown first, with the button to share it.
        let hand = p.pass
        p.pass = nil
        await js("[...document.querySelectorAll('button')].find((b) => b.textContent.trim() === 'Save as PDF')?.click()")
        say(await wait { p.presentedViewController is QLPreviewController || p.presentedViewController is UIActivityViewController }, "a drawing is looked at before it is shared")
        p.dismiss(animated: false)
        _ = await wait { p.presentedViewController == nil }
        p.pass = hand
        // The PDF that was just made is a plan like any other. It goes under the drawing, and its walls are found.
        if let pdf = given.last.flatMap({ try? Data(contentsOf: $0) }) {
            _ = try? await p.web.callAsyncJavaScript("const b = Uint8Array.from(atob(data), (c) => c.charCodeAt(0)); storey.begin(); await storey.take(new File([b], 'Plan.pdf', { type: 'application/pdf' }), 'below')", arguments: ["data": pdf.base64EncodedString()], in: nil, contentWorld: .page)
            say(await wait { await js("return !!storey.office.project.underlay") as? Bool == true }, "a PDF goes under a new drawing")
            await js("await new Promise((r) => setTimeout(r, 300)); [...document.querySelectorAll('button')].find((b) => b.textContent.trim() === 'Find the walls')?.click()")
            say(await wait { await js("return /were found/.test(document.body.textContent)") as? Bool == true }, "and its walls are found")
            await shot("trace")
            await js("storey.device.flush(); await new Promise((r) => setTimeout(r, 1200)); storey.device.shelf()")
            _ = await wait { await js("const b = document.querySelector('[aria-label=\"Open Lake house\"]'); b?.click(); return !!b") as? Bool == true }
            say(await wait { await js("return storey.office.project.title") as? String == "Lake house" }, "and back to the first project")
        }
        await js("storey.share(); [...document.querySelectorAll('dialog button')].find((b) => b.textContent.startsWith('The project'))?.click()")
        say(await wait { given.last?.lastPathComponent == "Lake house.storey" }, "and the project can be passed on")
        say(await js("try { await fetch('https://example.invalid/'); return 'went' } catch { return 'stopped' }") as? String == "stopped", "nothing goes to the network")
        await js("await new Promise((r) => setTimeout(r, 1500))")
    }
}
#endif
