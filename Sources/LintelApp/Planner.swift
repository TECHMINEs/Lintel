import AppKit
import LintelCore
import SwiftUI
import WebKit

/// Roomwright, the planner for rooms and floors, in a window of its own. The editor is the same single page that runs in a browser on any computer
/// (see `planner/`). It gets nothing from this app except a way to save files, and it can't reach the network or open any other page.
@MainActor @Observable
final class Planner: NSObject {
    static let shared = Planner()
    static let scheme = "roomwright-app"
    /// Whether the planner's window is the one that keys go to, so that Save, Open and Undo in the menu mean the right thing.
    private(set) var isKey = false
    private(set) var problem: String?
    @ObservationIgnored private(set) lazy var view: WKWebView = make()
    @ObservationIgnored private var watch: [NSObjectProtocol] = []

    static var page: URL? { Bundle.lintel.url(forResource: "Roomwright", withExtension: "html") }

    private func make() -> WKWebView {
        let setup = WKWebViewConfiguration()
        setup.setURLSchemeHandler(PageServer(), forURLScheme: Self.scheme)
        setup.userContentController.add(Mailbox(planner: self), name: "roomwright")
        setup.preferences.javaScriptCanOpenWindowsAutomatically = false
        let v = WKWebView(frame: .zero, configuration: setup)
        v.uiDelegate = self
        v.navigationDelegate = self
        v.allowsBackForwardNavigationGestures = false
        v.underPageBackgroundColor = .windowBackgroundColor
        if Self.page == nil { problem = "This copy of the app was built without the planner. Run planner/build.ts and build it again." }
        v.load(URLRequest(url: URL(string: "\(Self.scheme)://planner/")!))
        for (name, on) in [(NSWindow.didBecomeKeyNotification, true), (NSWindow.didResignKeyNotification, false)] {
            watch.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] n in
                let window = n.object as? NSWindow
                MainActor.assumeIsolated { if let self, let window, window === self.view.window { self.isKey = on } }
            })
        }
        return v
    }

    /// The commands of the menu that the page knows, too.
    enum Command: String { case open = "desk.ask('project')", save = "save()", undo = "office.undo()", redo = "office.redo()", keep = "office.keepNow()" }
    func run(_ c: Command) { view.evaluateJavaScript("roomwright.\(c.rawValue); null") { _, _ in } }
    private func say(_ words: String, bad: Bool) { view.callAsyncJavaScript("roomwright.office.say(words, bad)", arguments: ["words": words, "bad": bad], in: nil, in: .page) { _ in } }

    /// Opens a project that somebody double-clicked in Finder. The page looks it over from end to end before it shows anything of it.
    func open(_ file: URL) {
        guard let size = try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize, size < 60_000_000, let text = try? String(contentsOf: file, encoding: .utf8) else { say("\(file.lastPathComponent) can’t be read.", bad: true); return }
        Task { @MainActor in
            for _ in 0..<100 { if (try? await view.evaluateJavaScript("!!window.roomwright")) as? Bool == true { break }; try? await Task.sleep(for: .milliseconds(50)) }
            view.callAsyncJavaScript("await roomwright.take(new File([text], name), 'project')", arguments: ["text": text, "name": file.lastPathComponent], in: nil, in: .page) { _ in }
            view.window?.makeKeyAndOrderFront(nil)
        }
    }

    /// A file that the page wants to hand over. The name is only a suggestion, and the person chooses where it goes.
    fileprivate func save(_ message: SavedFile) {
        let ask = NSSavePanel()
        ask.nameFieldStringValue = message.name
        ask.canCreateDirectories = true
        ask.isExtensionHidden = false
        let done: (NSApplication.ModalResponse) -> Void = { [weak self] answer in
            guard answer == .OK, let to = ask.url else { return }
            do { try message.data.write(to: to, options: .atomic); self?.say("\(to.lastPathComponent) is saved.", bad: false) } catch { self?.say("\(to.lastPathComponent) couldn’t be saved. \(error.localizedDescription)", bad: true) }
        }
        if let window = view.window { ask.beginSheetModal(for: window, completionHandler: done) } else { done(ask.runModal()) }
    }
}

/// Hands messages on without keeping the planner alive, and only from the page itself.
private final class Mailbox: NSObject, WKScriptMessageHandler {
    weak var planner: Planner?
    init(planner: Planner) { self.planner = planner }
    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) {
        guard m.frameInfo.isMainFrame, m.frameInfo.securityOrigin.protocol == Planner.scheme, let file = SavedFile(m.body) else { return }
        planner?.save(file)
    }
}

/// Serves the one page out of the app itself.
private final class PageServer: NSObject, WKURLSchemeHandler {
    func webView(_ v: WKWebView, start task: any WKURLSchemeTask) {
        guard let url = task.request.url, url.host() == "planner", url.path() == "/" || url.path().isEmpty, let file = Planner.page, let data = try? Data(contentsOf: file),
              let answer = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "text/html; charset=utf-8", "Content-Length": String(data.count)]) else { task.didFailWithError(URLError(.fileDoesNotExist)); return }
        task.didReceive(answer)
        task.didReceive(data)
        task.didFinish()
    }
    func webView(_ v: WKWebView, stop task: any WKURLSchemeTask) {}
}

extension Planner: WKNavigationDelegate, WKUIDelegate {
    /// The page never leads anywhere else.
    func webView(_ v: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy { action.request.url?.scheme == Self.scheme ? .allow : .cancel }
    func webViewWebContentProcessDidTerminate(_ v: WKWebView) { v.reload() }
    func webView(_ v: WKWebView, runOpenPanelWith p: WKOpenPanelParameters, initiatedByFrame f: WKFrameInfo) async -> [URL]? {
        let ask = NSOpenPanel()
        ask.allowsMultipleSelection = p.allowsMultipleSelection
        ask.canChooseDirectories = false
        guard let window = v.window else { return ask.runModal() == .OK ? ask.urls : nil }
        return await ask.beginSheetModal(for: window) == .OK ? ask.urls : nil
    }
}

struct PlannerView: NSViewRepresentable {
    func makeNSView(context: Context) -> WKWebView { Planner.shared.view }
    func updateNSView(_ v: WKWebView, context: Context) {}
}

struct PlannerWindow: View {
    var body: some View {
        if let words = Planner.shared.problem { ContentUnavailableView("Roomwright isn’t in this copy", systemImage: "square.split.bottomrightquarter", description: Text(words)) } else { PlannerView() }
    }
}
