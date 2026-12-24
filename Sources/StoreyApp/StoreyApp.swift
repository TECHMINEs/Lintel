import AppKit
import SwiftUI

@main
enum Start {
    static func main() {
        guard let folder = MainActor.assumeIsolated({ Check.folder }) else { return StoreyApp.main() }
        MainActor.assumeIsolated {
            let app = NSApplication.shared
            app.setActivationPolicy(.prohibited)
            Task { exit(await Check.run(in: folder) ? 0 : 1) }
            app.run()
        }
    }
}

struct StoreyApp: App {
    @NSApplicationDelegateAdaptor(Delegate.self) private var delegate
    @State private var planner = Planner.shared

    var body: some Scene {
        Window("Storey", id: "planner") {
            Group {
                if Planner.page == nil { ContentUnavailableView("The planner isn’t in this copy", systemImage: "square.split.bottomrightquarter", description: Text("Build it again with Scripts/storey.sh.")) } else { PlannerView() }
            }
            .frame(minWidth: 900, minHeight: 600)
        }
        .defaultSize(width: 1440, height: 900)
        .commands { menus }
    }

    @CommandsBuilder private var menus: some Commands {
        CommandGroup(replacing: .appInfo) { Button("About Storey") { About.show() } }
        CommandGroup(replacing: .newItem) {
            Button("New Project") { planner.run(.new) }.keyboardShortcut("n")
            Button("Open…") { planner.choose() }.keyboardShortcut("o")
            Menu("Open Recent") {
                ForEach(planner.recents, id: \.self) { u in Button(u.lastPathComponent) { planner.open(u) } }
                Divider()
                Button("Clear This List") { planner.forgetRecents() }
            }.disabled(planner.recents.isEmpty)
        }
        CommandGroup(replacing: .saveItem) {
            Button("Save") { planner.run(.save) }.keyboardShortcut("s")
            Button("Save As…") { planner.run(.saveAs) }.keyboardShortcut("s", modifiers: [.command, .shift])
        }
        CommandGroup(replacing: .undoRedo) {
            Button("Undo") { planner.run(.undo) }.keyboardShortcut("z")
            Button("Redo") { planner.run(.redo) }.keyboardShortcut("z", modifiers: [.command, .shift])
        }
        CommandGroup(replacing: .help) { Button("Help and Keys") { planner.run(.help) }.keyboardShortcut("/", modifiers: .command) }
    }
}

enum About {
    @MainActor static func show() {
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        let words = "Plans rooms and floors. Its sizes are planning habits, not a building code, and nothing it says is an approval.\n\nReads PDF files with PDF.js by Mozilla, under the Apache License 2.0."
        NSApp.orderFrontStandardAboutPanel(options: [
            .credits: NSAttributedString(string: words, attributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.secondaryLabelColor, .paragraphStyle: style]),
        ])
        NSApp.activate()
    }
}

final class Delegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ n: Notification) { MainActor.assumeIsolated { NSWindow.allowsAutomaticWindowTabbing = false } }
    func applicationDidFinishLaunching(_ n: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ a: NSApplication) -> Bool { true }
    /// The last change is kept before the app goes, but a page that doesn't answer can't hold it up.
    func applicationShouldTerminate(_ a: NSApplication) -> NSApplication.TerminateReply {
        MainActor.assumeIsolated {
            var gone = false
            let go = { if !gone { gone = true; NSApp.reply(toApplicationShouldTerminate: true) } }
            Task { @MainActor in await Planner.shared.keep(); go() }
            Task { @MainActor in try? await Task.sleep(for: .seconds(2)); go() }
        }
        return .terminateLater
    }
    /// Files dropped on the Dock icon, or opened from Finder.
    func application(_ a: NSApplication, open urls: [URL]) { if let u = urls.first { MainActor.assumeIsolated { Planner.shared.open(u) } } }
}
