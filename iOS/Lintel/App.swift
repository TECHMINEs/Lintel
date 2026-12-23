import LintelCore
import SwiftUI

@main
struct LintelMobile: App {
    @State private var shelf: PlanShelf
    @AppStorage("appearance") private var appearance = Appearance.system

    init() {
        TestRun.prepare()
        Bars.dress()
        _shelf = State(initialValue: PlanShelf())
    }

    var body: some Scene {
        WindowGroup(id: "plan", for: String.self) { name in
            Root(asked: name.wrappedValue).environment(shelf).preferredColorScheme(TestRun.scheme ?? appearance.scheme).font(.text()).foregroundStyle(Ink.body).tint(Ink.redText)
        }
        .commands { PlanCommands() }
    }
}

/// What SwiftUI leaves to UIKit: the lettering of the bars, and the dots under the first pages.
@MainActor enum Bars {
    static func dress() {
        func face(_ name: String, _ size: CGFloat, _ style: UIFont.TextStyle) -> UIFont { UIFontMetrics(forTextStyle: style).scaledFont(for: UIFont(name: name, size: size) ?? .preferredFont(forTextStyle: style)) }
        let bar = UINavigationBar.appearance()
        bar.largeTitleTextAttributes = [.font: face("ChakraPetch-Bold", 33, .largeTitle)]
        bar.titleTextAttributes = [.font: face("IBMPlexSans-SemiBold", 17, .headline)]
        UIPageControl.appearance().currentPageIndicatorTintColor = UIColor(Ink.redText)
        UIPageControl.appearance().pageIndicatorTintColor = UIColor(Ink.stroke)
    }
}

/// A test run gets an empty home of its own, so it can neither see nor touch a person's plans.
@MainActor enum TestRun {
    private static let env = ProcessInfo.processInfo.environment
    static var isOn: Bool { env["LINTEL_TEST"] != nil }
    static var scheme: ColorScheme? { env["LINTEL_SCHEME"].flatMap { $0 == "dark" ? .dark : $0 == "light" ? .light : nil } }
    /// Goes straight to a place: "sample", or "welcome" for the first screens.
    static var start: String? { env["LINTEL_TEST"] }

    /// Opens the drawing a test names, and another issue of it to compare with.
    static func files(_ open: (URL) throws -> Void, against: (URL) -> Void) {
        if let f = env["LINTEL_OPEN"] { try? open(URL(fileURLWithPath: f)) }
        if let f = env["LINTEL_AGAINST"] { against(URL(fileURLWithPath: f)) }
    }

    static func prepare() {
        guard isOn else { return }
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("lintel test", isDirectory: true)
        if env["LINTEL_KEEP"] == nil { try? FileManager.default.removeItem(at: home) }
        try? FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        Preferences.testHome = home
    }
}

struct Root: View {
    /// The plan this window was opened for, on an iPad with several.
    var asked: String?
    @Environment(PlanShelf.self) private var shelf
    @Environment(\.scenePhase) private var phase
    @State private var project = ProjectModel()
    @State private var control = CanvasControl()
    @SceneStorage("plan") private var last = ""
    @AppStorage("welcomed") private var welcomed = false
    @State private var began = false
    @State private var showsWelcome = false

    var body: some View {
        ZStack {
            Ink.floor.ignoresSafeArea()
            if project.project == nil { HomeView(project: project) } else { Workspace(project: project, control: control) }
        }
        .focusedSceneValue(\.project, project).focusedSceneValue(\.canvas, control)
        .onAppear(perform: begin)
        .onOpenURL { bring($0) }
        .onChange(of: phase) { _, now in if now != .active { project.flush(); shelf.note(project) } }
        // The list stays right even if the app is ended without warning.
        .onChange(of: project.saving) { _, now in if now == .saved { shelf.note(project) } }
        .onChange(of: project.sheet?.state == .ready) { _, now in if now { shelf.note(project) } }
        .onChange(of: project.url) { was, now in
            last = now?.lastPathComponent ?? ""
            if now == nil { shelf.refresh() }
        }
        .alert("That didn't work", isPresented: Binding(get: { project.problem != nil }, set: { if !$0 { project.problem = nil } })) { Button("OK") {} } message: { Text(project.problem ?? "") }
        .modifier(Questions(project: project))
        // On an iPad a drawing can be dragged in from the Files app beside it.
        .onDrop(of: PlanShelf.kinds, isTargeted: nil, perform: drop)
        .fullScreenCover(isPresented: $showsWelcome) { Welcome { welcomed = true; showsWelcome = false } }
    }

    private func begin() {
        guard !began else { return }
        began = true
        switch TestRun.start {
        case "sample": open(sample: true)
        case "file": TestRun.files { project.open(try shelf.take($0)) } against: { project.compare(with: $0) }
        case "welcome": showsWelcome = true
        case .some: break
        case nil:
            showsWelcome = !welcomed && asked == nil
            if let asked, let i = shelf.items.first(where: { $0.id == asked }) { return project.open(i.url) }
            // The app may have been closed by the system with a plan open.
            if Switches.shared.isOn(.reopen), !last.isEmpty, let i = shelf.items.first(where: { $0.id == last }) { project.open(i.url) }
        }
    }

    private func open(sample: Bool) { do { project.open(try shelf.takeSample()) } catch { project.problem = error.localizedDescription } }
    private func drop(_ all: [NSItemProvider]) -> Bool {
        guard let p = all.first, let kind = PlanShelf.kinds.first(where: { p.hasItemConformingToTypeIdentifier($0.identifier) }) else { return false }
        let name = p.suggestedName ?? "Dropped plan", ext = kind.preferredFilenameExtension ?? "pdf"
        // The file is only there for as long as this lasts, so it is read here and now.
        p.loadFileRepresentation(forTypeIdentifier: kind.identifier) { u, e in
            let data = u.flatMap { try? Data(contentsOf: $0) }, file = u.map { $0.pathExtension.isEmpty ? "\(name).\(ext)" : "\((name as NSString).deletingPathExtension).\($0.pathExtension)" } ?? name, why = e?.localizedDescription
            Task { @MainActor in
                guard let data else { project.problem = why ?? "That file couldn't be read."; return }
                do { let at = try shelf.take(data, named: file); project.close(); project.open(at) } catch { project.problem = error.localizedDescription }
            }
        }
        return true
    }
    private func bring(_ u: URL) { do { let at = try shelf.take(u); project.close(); project.open(at) } catch { project.problem = error.localizedDescription } }
}

/// What has to be answered before work can go on: a file that can't be read, or one that changed underneath.
private struct Questions: ViewModifier {
    var project: ProjectModel
    func body(content: Content) -> some View {
        content.alert(title, isPresented: Binding(get: { project.question != nil }, set: { _ in })) {
            switch project.question {
            case .unusable(_, let earlier):
                if earlier { Button("Use the version before it") { project.answer(useEarlier: true) } }
                Button("Start again on this plan") { project.answer(useEarlier: false) }
                Button("Close the plan", role: .cancel) { project.question = nil; project.close() }
            case .conflict:
                Button("Keep what is here") { project.answer(keepMine: true) }
                Button("Use the other one") { project.answer(keepMine: false) }
            case nil: EmptyView()
            }
        } message: {
            switch project.question {
            case .unusable(let why, _): Text("\(why) The file is moved aside and kept, whatever you choose.")
            case .conflict: Text("This plan was changed in another window. The version you don't choose is kept beside it.")
            case nil: EmptyView()
            }
        }
    }
    private var title: String { if case .conflict = project.question { "Changed in two places" } else { "The work on this plan can't be read" } }
}

// MARK: - Keyboard, on an iPad

private struct ProjectKey: FocusedValueKey { typealias Value = ProjectModel }
private struct CanvasKey: FocusedValueKey { typealias Value = CanvasControl }
extension FocusedValues {
    var project: ProjectModel? { get { self[ProjectKey.self] } set { self[ProjectKey.self] = newValue } }
    var canvas: CanvasControl? { get { self[CanvasKey.self] } set { self[CanvasKey.self] = newValue } }
}

struct PlanCommands: Commands {
    @FocusedValue(\.project) private var project
    @FocusedValue(\.canvas) private var control
    private var sheet: SheetModel? { project?.sheet }

    var body: some Commands {
        CommandGroup(replacing: .undoRedo) {
            Button("Undo") { project?.undo.undo() }.keyboardShortcut("z").disabled(project?.undo.canUndo != true)
            Button("Redo") { project?.undo.redo() }.keyboardShortcut("z", modifiers: [.command, .shift]).disabled(project?.undo.canRedo != true)
        }
        CommandMenu("Doors") {
            Button("Next Door") { sheet?.step(1) }.keyboardShortcut(.rightArrow, modifiers: .command)
            Button("Previous Door") { sheet?.step(-1) }.keyboardShortcut(.leftArrow, modifiers: .command)
            Button("Accept Door") { if let s = sheet, let d = s.selection { s.review(d, .accepted) } }.keyboardShortcut(.return, modifiers: .command)
            Button("Leave Door Out") { if let s = sheet, let d = s.selection { s.review(d, .rejected) } }.keyboardShortcut(.delete, modifiers: .command)
            Divider()
            Button("Add a Door") { project?.mode = .plan; project?.tool = .addDoor }.keyboardShortcut("n", modifiers: [.command, .shift])
            Button("Measure") { project?.mode = .plan; project?.tool = .measure }.keyboardShortcut("m", modifiers: [.command, .shift])
            Button("Fit the Sheet") { control?.send(.fit) }.keyboardShortcut("0")
            Button("Zoom In") { control?.send(.zoom(1.4)) }.keyboardShortcut("+")
            Button("Zoom Out") { control?.send(.zoom(1 / 1.4)) }.keyboardShortcut("-")
        }
    }
}
