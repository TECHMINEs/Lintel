import LintelCore
import SwiftUI

/// AppKit has an old `Point` of its own. In this app the word means a place on a drawing.
typealias Point = LintelCore.Point

@main
enum Start {
    static func main() {
        guard let folder = MainActor.assumeIsolated({ Snapshots.folder }) else { return LintelApp.main() }
        MainActor.assumeIsolated {
            Preferences.testHome = folder.appendingPathComponent("home", isDirectory: true)
            let app = NSApplication.shared
            app.setActivationPolicy(.prohibited)
            Face.register()
            Task { await Snapshots.run(into: folder); exit(0) }
            app.run()
        }
    }
}

struct LintelApp: App {
    @NSApplicationDelegateAdaptor(Delegate.self) private var delegate
    @State private var project = ProjectModel.shared
    @State private var control = CanvasControl()
    @State private var planner = Planner.shared

    init() {
        Face.register()
        Preferences.tellSystem = { NSDocumentController.shared.noteNewRecentDocumentURL($0) }
        Preferences.forgetSystemRecents = { NSDocumentController.shared.clearRecentDocuments(nil) }
    }

    var body: some Scene {
        // The planner opens first. The door list is under Window in the menu.
        Window("Roomwright", id: "planner") {
            PlannerWindow().frame(minWidth: 900, minHeight: 600)
        }
        .defaultSize(width: 1440, height: 900)
        .commands { menus }
        Window("Lintel, door list", id: "main") {
            RootView(project: project, control: control)
                .frame(minWidth: 1080, minHeight: 680)
                .preferredColorScheme(.dark)
                .tint(Ink.red)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1440, height: 900)
    }

    @CommandsBuilder private var menus: some Commands {
        CommandGroup(replacing: .appInfo) { Button("About Lintel") { About.show() } }
        CommandGroup(replacing: .newItem) {
            Button("New from a List…") { project.draft = .init() }.keyboardShortcut("l", modifiers: [.command, .shift])
            Button("Open…") { if planner.isKey { planner.run(.open) } else { project.choose() } }.keyboardShortcut("o")
            Menu("Open Recent") {
                ForEach(project.recents, id: \.self) { u in Button(u.lastPathComponent) { project.open(u) } }
                Divider()
                Button("Clear This List") { project.forgetRecents() }
            }.disabled(project.recents.isEmpty)
            Button("Open the Sample Flat") { project.openSample() }
            Divider()
            Button("Save a Copy…") { project.saveAs() }.keyboardShortcut("s", modifiers: [.command, .shift]).disabled(project.sheet == nil)
            Button("Close Plan") { project.close() }.keyboardShortcut("w", modifiers: [.command, .shift]).disabled(project.sheet == nil)
        }
        CommandGroup(replacing: .saveItem) {
            Button("Save") { if planner.isKey { planner.run(.save) } else { project.flush() } }.keyboardShortcut("s").disabled(!planner.isKey && project.sheet == nil)
            Divider()
            ForEach(ProjectModel.Export.allCases) { e in
                Button("Export \(e.title)…") { project.export(e) }
                    .keyboardShortcut(e == .workbook ? KeyboardShortcut("e") : nil)
                    .disabled(project.sheet?.state != .ready)
            }
            Button("Export Everything…") { project.exportAll() }.keyboardShortcut("e", modifiers: [.command, .shift]).disabled(project.sheet?.state != .ready)
        }
        CommandGroup(replacing: .undoRedo) {
            Button("Undo") { if planner.isKey { planner.run(.undo) } else { project.undo.undo() } }.keyboardShortcut("z")
            Button("Redo") { if planner.isKey { planner.run(.redo) } else { project.undo.redo() } }.keyboardShortcut("z", modifiers: [.command, .shift])
        }
        CommandMenu("Plan") {
            ForEach(Array(ProjectModel.Mode.allCases.enumerated()), id: \.element) { i, m in
                Button(m.title) { project.mode = m }.keyboardShortcut(KeyEquivalent(Character("\(i + 1)")))
            }
            Divider()
            Button("Fit Sheet") { control.send(.fit) }.keyboardShortcut("0")
            Button("Zoom In") { control.send(.zoom(1.4)) }.keyboardShortcut("=")
            Button("Zoom Out") { control.send(.zoom(1 / 1.4)) }.keyboardShortcut("-")
            Button(project.paper ? "Dark Sheet" : "White Sheet") { project.paper.toggle() }.keyboardShortcut("p", modifiers: [.command, .shift])
            Divider()
            Button("Add a Door") { project.mode = .plan; project.tool = .addDoor }.keyboardShortcut("n").disabled(project.isListed)
            Button("Set the Scale") { project.mode = .plan; project.tool = .measure }.keyboardShortcut("m", modifiers: [.command, .shift]).disabled(project.isListed)
        }
        CommandGroup(replacing: .help) {
            Button("Keys and Mouse") { project.showsKeys = true }.keyboardShortcut("/", modifiers: [.command])
            Link("Lintel on GitHub", destination: URL(string: "https://github.com/TECHMINEs/Lintel")!)
        }
    }
}

extension ProjectModel { static let shared = ProjectModel() }

/// The standard About panel, with how this build scores doors, since that decides what it may be used for.
enum About {
    @MainActor static func show() {
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        let words = "\(Lintel.scoring)\n\nFonts: Chakra Petch, IBM Plex Sans and JetBrains Mono, under the SIL Open Font License."
        NSApp.orderFrontStandardAboutPanel(options: [
            .credits: NSAttributedString(string: words, attributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.secondaryLabelColor, .paragraphStyle: style]),
        ])
        NSApp.activate()
    }
}

final class Delegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ n: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ a: NSApplication) -> Bool { true }
    /// Quitting saves first. If that fails, the person decides, and nothing is thrown away without asking.
    func applicationShouldTerminate(_ a: NSApplication) -> NSApplication.TerminateReply {
        MainActor.assumeIsolated {
            guard !ProjectModel.shared.flush() else { return .terminateNow }
            let ask = NSAlert()
            ask.messageText = "Your last changes aren't saved"
            ask.informativeText = "Lintel couldn't write them to the disk. Save a copy somewhere else, or they will be lost."
            ask.addButton(withTitle: "Go back"); ask.addButton(withTitle: "Quit without saving")
            return ask.runModal() == .alertSecondButtonReturn ? .terminateNow : .terminateCancel
        }
    }
    /// Files dropped on the Dock icon, or opened from Finder.
    func application(_ a: NSApplication, open urls: [URL]) { if let u = urls.first { MainActor.assumeIsolated { if u.pathExtension.lowercased() == "roomwright" { Planner.shared.open(u) } else { ProjectModel.shared.open(u) } } } }
}

struct RootView: View {
    @Bindable var project: ProjectModel
    var control: CanvasControl
    @State private var dropping = false

    private var question: (title: String, detail: String) {
        switch project.question {
        case .unusable(let why, let earlier): ("The work saved for this plan can't be used", "\(why) The unreadable file is moved to a folder called Set aside and kept.\(earlier ? " Lintel also has the version saved before it." : "")")
        case .conflict: ("This project was changed somewhere else", "Both versions are kept. Choose which one to go on with, and the other is saved beside it.")
        case nil: ("", "")
        }
    }

    var body: some View {
        ZStack {
            Ink.black.ignoresSafeArea()
            if project.sheets.isEmpty { WelcomeView(project: project, dropping: dropping) }
            else { WorkspaceView(project: project, control: control) }
            if dropping, !project.sheets.isEmpty {
                Chamfer(cut: 22).strokeBorder(Ink.red, lineWidth: 3).padding(14).background(Ink.black.opacity(0.6))
                    .overlay(Text("Drop to open").font(.display(30))).allowsHitTesting(false)
            }
        }
        .ignoresSafeArea()
        .foregroundStyle(Ink.body)
        .font(.text(13))
        .dropDestination(for: URL.self) { urls, _ in
            guard let u = urls.first else { return false }
            project.bring(u)
            return true
        } isTargeted: { dropping = $0 }
        .alert("Lintel couldn't do that", isPresented: Binding(get: { project.problem != nil }, set: { if !$0 { project.problem = nil } })) {
            Button("OK") {}
        } message: { Text(project.problem ?? "") }
        .alert(question.title, isPresented: Binding(get: { project.question != nil }, set: { _ in })) {
            switch project.question {
            case .unusable(_, let earlier):
                if earlier { Button("Use the version before it") { project.answer(useEarlier: true) } }
                Button("Start afresh") { project.answer(useEarlier: false) }
                Button("Close the plan", role: .cancel) { project.question = nil; project.close() }
            case .conflict:
                Button("Keep mine") { project.answer(keepMine: true) }
                Button("Use the other") { project.answer(keepMine: false) }
            case nil: EmptyView()
            }
        } message: { Text(question.detail) }
        .sheet(isPresented: $project.showsKeys) { Keys { project.showsKeys = false } }
        .sheet(item: $project.draft) { d in ListSheet(project: project, text: d.text, name: d.follows ? project.name : nil) }
    }
}

/// Every key, and what the mouse and trackpad do.
struct Keys: View {
    var done: () -> Void
    private static let list: [(String, [(String, String)])] = [
        ("Doors", [("Tab, → ↓", "Next door"), ("Shift Tab, ← ↑", "Previous door"), ("A", "Accept it, or take that back"), ("X", "Leave it out, or take that back"), ("Return", "Zoom to it"), ("Esc", "Let go of it")]),
        ("Sheet", [("F, ⌘0", "Fit the sheet"), ("+ −", "Zoom in, zoom out"), ("P", "White or dark sheet"), ("N, ⌘N", "Add a door"), ("M", "Set the scale by measuring")]),
        ("Work", [("⌘1 ⌘2 ⌘3", "Plan, order, compare"), ("⌘Z", "Undo any change"), ("⌘E", "Export the workbook"), ("⇧⌘E", "Export everything"), ("⇧⌘S", "Save a copy to send or move")]),
        ("Pointer", [("Drag, two fingers", "Move the sheet"), ("Wheel, pinch", "Zoom where you point"), ("Click", "Pick a door"), ("Double-click", "Zoom to a door, or fit the sheet")]),
    ]
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Keys and mouse").font(.display(24)).foregroundStyle(Ink.white)
            LazyVGrid(columns: [GridItem(.fixed(330), alignment: .top), GridItem(.fixed(330), alignment: .top)], alignment: .leading, spacing: 22) {
                ForEach(Self.list, id: \.0) { name, keys in
                    VStack(alignment: .leading, spacing: 5) {
                        SectionTitle(name)
                        ForEach(keys, id: \.0) { k, what in
                            HStack(alignment: .firstTextBaseline, spacing: 12) { Text(k).font(.figure(12, .medium)).foregroundStyle(Ink.white).frame(width: 128, alignment: .leading); Text(what).foregroundStyle(Ink.dim) }.accessibilityElement(children: .combine)
                        }
                    }
                }
            }
            Text("Letters work on the plan. While you type in a field they are only letters.").foregroundStyle(Ink.dim)
            HStack { Spacer(); Button("Close", action: done).buttonStyle(SolidButton()).keyboardShortcut(.defaultAction) }
        }
        .padding(28).background(Ink.panel).font(.text(13)).onExitCommand(perform: done)
    }
}
