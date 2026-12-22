import LintelCore
import SwiftUI

/// AppKit has an old `Point` of its own. In this app the word means a place on a drawing.
typealias Point = LintelCore.Point

@main
enum Start {
    static func main() {
        guard let folder = MainActor.assumeIsolated({ Snapshots.folder }) else { return LintelApp.main() }
        MainActor.assumeIsolated {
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

    init() { Face.register() }

    var body: some Scene {
        Window("Lintel", id: "main") {
            RootView(project: project, control: control)
                .frame(minWidth: 1080, minHeight: 680)
                .preferredColorScheme(.dark)
                .tint(Ink.red)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1440, height: 900)
        .commands { menus }
    }

    @CommandsBuilder private var menus: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("Open Plan…") { project.choose() }.keyboardShortcut("o")
            Menu("Open Recent") {
                ForEach(project.recents, id: \.self) { u in Button(u.lastPathComponent) { project.open(u) } }
            }.disabled(project.recents.isEmpty)
            Button("Open the Sample Flat") { project.openSample() }
            Divider()
            Button("Close Plan") { project.close() }.keyboardShortcut("w", modifiers: [.command, .shift]).disabled(project.sheet == nil)
        }
        CommandGroup(replacing: .saveItem) {
            ForEach(ProjectModel.Export.allCases) { e in
                Button("Export \(e.title)…") { project.export(e) }
                    .keyboardShortcut(e == .workbook ? KeyboardShortcut("e") : nil)
                    .disabled(project.sheet?.state != .ready)
            }
        }
        CommandGroup(replacing: .undoRedo) {
            Button("Undo") { project.undo.undo() }.keyboardShortcut("z")
            Button("Redo") { project.undo.redo() }.keyboardShortcut("z", modifiers: [.command, .shift])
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
            Button("Add a Door") { project.mode = .plan; project.tool = .addDoor }.keyboardShortcut("n")
            Button("Set the Scale") { project.mode = .plan; project.tool = .measure }.keyboardShortcut("m", modifiers: [.command, .shift])
        }
        CommandGroup(replacing: .help) {
            Link("TECHMINES on GitHub", destination: URL(string: "https://github.com/TECHMINEs")!)
        }
    }
}

extension ProjectModel { static let shared = ProjectModel() }

final class Delegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ n: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ a: NSApplication) -> Bool { true }
    func applicationWillTerminate(_ n: Notification) { MainActor.assumeIsolated { ProjectModel.shared.flush() } }
    /// Files dropped on the Dock icon, or opened from Finder.
    func application(_ a: NSApplication, open urls: [URL]) { if let u = urls.first { MainActor.assumeIsolated { ProjectModel.shared.open(u) } } }
}

struct RootView: View {
    @Bindable var project: ProjectModel
    var control: CanvasControl
    @State private var dropping = false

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
            project.open(u)
            return true
        } isTargeted: { dropping = $0 }
        .alert("Lintel couldn't do that", isPresented: Binding(get: { project.problem != nil }, set: { if !$0 { project.problem = nil } })) {
            Button("OK") {}
        } message: { Text(project.problem ?? "") }
    }
}
