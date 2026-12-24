import AppKit
import StoreyCore
import SwiftUI
import UniformTypeIdentifiers
import WebKit

/// The planner in its window. The editor is the same single page that runs in a browser on any computer (see `planner/`). It gets nothing from
/// this app except a way to open and save files, and it can't reach the network or open any other page.
@MainActor @Observable
final class Planner: NSObject {
    static let shared = Planner()
    static let scheme = "storey-app"
    private(set) var recents: [URL] = NSDocumentController.shared.recentDocumentURLs
    @ObservationIgnored private(set) lazy var view: WKWebView = make()
    /// The file that a project lies in, and the page's number of that project.
    @ObservationIgnored private var home: (url: URL, project: Int)?
    @ObservationIgnored private var titles: NSKeyValueObservation?
    /// Where work is kept between two starts. The app's own check uses a place of its own.
    @ObservationIgnored var store = WKWebsiteDataStore.default()
    /// Asks for a place for a file. The app's own check answers for itself.
    @ObservationIgnored lazy var place: (String) async -> URL? = { [weak self] in await self?.ask(for: $0) }

    static var page: URL? { Bundle.main.url(forResource: "Storey", withExtension: "html") }

    private func make() -> WKWebView {
        let setup = WKWebViewConfiguration()
        setup.websiteDataStore = store
        setup.setURLSchemeHandler(PageServer(), forURLScheme: Self.scheme)
        setup.userContentController.add(Mailbox(planner: self), name: "storey")
        setup.preferences.javaScriptCanOpenWindowsAutomatically = false
        let v = WKWebView(frame: NSRect(x: 0, y: 0, width: 1440, height: 900), configuration: setup)
        v.uiDelegate = self
        v.navigationDelegate = self
        v.allowsBackForwardNavigationGestures = false
        v.underPageBackgroundColor = .windowBackgroundColor
        v.load(URLRequest(url: URL(string: "\(Self.scheme)://planner/")!))
        titles = v.observe(\.title) { v, _ in MainActor.assumeIsolated { if let t = v.title, !t.isEmpty { v.window?.title = t } } }
        return v
    }

    /// The commands of the menu that the page knows, too. Taking back means the words in a field while somebody types there, and the plan otherwise.
    enum Command: String {
        case new = "storey.begin()", save = "storey.save()", saveAs = "storey.save(true)", help = "storey.help()"
        case undo = "/^(INPUT|TEXTAREA)$/.test(document.activeElement?.tagName) ? document.execCommand('undo') : storey.office.undo()"
        case redo = "/^(INPUT|TEXTAREA)$/.test(document.activeElement?.tagName) ? document.execCommand('redo') : storey.office.redo()"
    }
    func run(_ c: Command) { view.window?.makeKeyAndOrderFront(nil); view.evaluateJavaScript("\(c.rawValue); null") { _, _ in } }
    /// Work is kept a moment after each change. Before the app goes, that moment is not waited for.
    func keep() async { _ = try? await view.evaluateJavaScript("storey.office.keepNow(); 1") }
    private func say(_ words: String, bad: Bool) { view.callAsyncJavaScript("storey.office.say(words, bad)", arguments: ["words": words, "bad": bad], in: nil, in: .page) { _ in } }
    func ready() async -> Bool {
        for _ in 0..<200 { if (try? await view.evaluateJavaScript("!!window.storey")) as? Bool == true { return true }; try? await Task.sleep(for: .milliseconds(50)) }
        return false
    }

    // MARK: Opening

    func choose() {
        let ask = NSOpenPanel()
        ask.allowedContentTypes = ["storey", "json"].compactMap { UTType(filenameExtension: $0) }
        ask.canChooseDirectories = false
        let done: (NSApplication.ModalResponse) -> Void = { [weak self] answer in if answer == .OK, let u = ask.url { self?.open(u) } }
        if let window = view.window { ask.beginSheetModal(for: window, completionHandler: done) } else { done(ask.runModal()) }
    }
    func open(_ file: URL) { Task { await take(file) } }
    /// The page looks a project over from end to end before it shows anything of it.
    @discardableResult func take(_ file: URL) async -> Bool {
        guard await ready() else { return false }
        view.window?.makeKeyAndOrderFront(nil)
        guard let size = try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize, size < 60_000_000, let text = try? String(contentsOf: file, encoding: .utf8) else { say("\(file.lastPathComponent) can’t be read.", bad: true); return false }
        let answer = try? await view.callAsyncJavaScript("return await storey.openText(name, text)", arguments: ["text": text, "name": file.lastPathComponent], in: nil, contentWorld: .page)
        guard let no = answer as? Int, no > 0 else { return false }
        home = (file, no)
        remember(file)
        return true
    }
    private func remember(_ file: URL) { NSDocumentController.shared.noteNewRecentDocumentURL(file); recents = NSDocumentController.shared.recentDocumentURLs }
    func forgetRecents() { NSDocumentController.shared.clearRecentDocuments(nil); recents = [] }

    // MARK: Saving

    fileprivate func hear(_ m: PageMessage) {
        switch m {
        case .open: choose()
        case .save(let f): Task { await save(f) }
        // The library belongs to tablets and phones. On a Mac, projects are ordinary files.
        default: break
        }
    }
    /// A project goes back into its own file. Everything else, and a project without a file, asks where to.
    private func save(_ f: SavedFile) async {
        if let no = f.project, !f.anew, let home, home.project == no, FileManager.default.fileExists(atPath: home.url.path) { write(f, to: home.url); return }
        if let to = await place(f.name) { write(f, to: to) }
    }
    private func write(_ f: SavedFile, to: URL) {
        do { try f.data.write(to: to, options: .atomic) } catch { say("\(to.lastPathComponent) couldn’t be saved. \(error.localizedDescription)", bad: true); return }
        if let no = f.project { home = (to, no); remember(to); view.callAsyncJavaScript("storey.wasSaved(no)", arguments: ["no": no], in: nil, in: .page) { _ in } }
        say("\(to.lastPathComponent) is saved.", bad: false)
    }
    private func ask(for name: String) async -> URL? {
        let ask = NSSavePanel()
        ask.nameFieldStringValue = name
        ask.canCreateDirectories = true
        ask.isExtensionHidden = false
        // The ending stays right, whatever name is typed.
        if let kind = UTType(filenameExtension: (name as NSString).pathExtension) { ask.allowedContentTypes = [kind] }
        guard let window = view.window else { return ask.runModal() == .OK ? ask.url : nil }
        return await ask.beginSheetModal(for: window) == .OK ? ask.url : nil
    }
}

/// Hands messages on without keeping the planner alive, and only from the page itself.
private final class Mailbox: NSObject, WKScriptMessageHandler {
    weak var planner: Planner?
    init(planner: Planner) { self.planner = planner }
    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) {
        guard m.frameInfo.isMainFrame, m.frameInfo.securityOrigin.protocol == Planner.scheme, let words = PageMessage(m.body) else { return }
        planner?.hear(words)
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
    /// A plan, a photograph or a block to put under the drawing.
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
