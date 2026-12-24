import QuickLook
import UIKit
import UniformTypeIdentifiers
import WebKit

/// The planner on an iPad or iPhone. The editor is the same single page as on every other computer (see `planner/`), and it lies in the app itself, so that
/// nothing here ever needs a network. The page gets a library of projects from this app and a way to pass files on. It can't reach anything else.
final class PlannerController: UIViewController {
    static let scheme = "storey-app"
    let library: Library
    private(set) var web: WKWebView!
    /// What happens with a file that leaves the app. The app's own check answers for itself.
    var pass: ((URL) -> Void)?
    private var corner: CGFloat = -1
    private var seen: NSURL?

    init(library: Library? = nil) {
        let files = FileManager.default
        #if DEBUG
        // The app's own check works in a folder that it is given.
        let trial = ProcessInfo.processInfo.environment["STOREY_PLACE"].map { URL(fileURLWithPath: $0, isDirectory: true) }.map { Library(folder: $0.appendingPathComponent("Projects"), bin: $0.appendingPathComponent("Deleted")) }
        #else
        let trial: Library? = nil
        #endif
        self.library = library ?? trial ?? Library(folder: files.urls(for: .documentDirectory, in: .userDomainMask)[0], bin: files.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Deleted", isDirectory: true))
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { nil }

    override func viewDidLoad() {
        super.viewDidLoad()
        library.sweep()
        let setup = WKWebViewConfiguration()
        setup.setURLSchemeHandler(PageServer(), forURLScheme: Self.scheme)
        setup.userContentController.add(Mailbox(planner: self), name: "storey")
        let kind = UIDevice.current.userInterfaceIdiom == .phone ? "iPhone" : "iPad"
        setup.userContentController.addUserScript(WKUserScript(source: "globalThis.storeyDevice = '\(kind)'", injectionTime: .atDocumentStart, forMainFrameOnly: true))
        setup.allowsInlineMediaPlayback = true
        setup.dataDetectorTypes = []
        web = WKWebView(frame: view.bounds, configuration: setup)
        web.navigationDelegate = self
        web.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        web.isOpaque = false
        web.backgroundColor = .clear
        web.allowsLinkPreview = false
        // The page moves and enlarges the sheet itself, and nothing else on it moves.
        web.scrollView.bounces = false
        web.scrollView.contentInsetAdjustmentBehavior = .never
        web.scrollView.pinchGestureRecognizer?.isEnabled = false
        #if DEBUG
        web.isInspectable = true
        #endif
        view.backgroundColor = UIColor(named: "Ground")
        view.addSubview(web)
        let pencil = UIPencilInteraction()
        pencil.delegate = self
        view.addInteraction(pencil)
        web.load(URLRequest(url: URL(string: "\(Self.scheme)://planner/")!))
    }
    override func viewDidLayoutSubviews() { super.viewDidLayoutSubviews(); keepClear() }
    /// In a window of its own, an iPad puts the buttons of the window into the upper left corner. The head of the page begins beside them.
    private func keepClear() {
        guard #available(iOS 26.0, *) else { return }
        let free = view.layoutGuide(for: .safeArea(cornerAdaptation: .horizontal)).layoutFrame.minX - view.safeAreaInsets.left
        guard abs(free - corner) > 0.5 else { return }
        corner = free
        tellCorner()
    }
    private func tellCorner() { if corner > 0 { run("document.documentElement.style.setProperty('--corner', '\(Int(corner.rounded(.up)) + 6)px')") } else { run("document.documentElement.style.removeProperty('--corner')") } }

    // MARK: Talking to the page

    func run(_ code: String) { web?.evaluateJavaScript("\(code); null") { _, _ in } }
    private func answer(_ name: String, _ values: [String: Any], _ order: [String]) { web.callAsyncJavaScript("storey.device.\(name)(\(order.joined(separator: ", ")))", arguments: values, in: nil, in: .page) { _ in } }
    func ready() async -> Bool {
        for _ in 0..<200 { if (try? await web.evaluateJavaScript("!!window.storey")) as? Bool == true { return true }; try? await Task.sleep(for: .milliseconds(50)) }
        return false
    }
    @objc func newProject() { run("storey.begin()") }
    @objc func projects() { run("storey.device.shelf()") }
    @objc func share() { run("storey.share()") }
    @objc func help() { run("storey.help()") }
    @objc func takeBack() { run("/^(INPUT|TEXTAREA)$/.test(document.activeElement?.tagName) ? document.execCommand('undo') : storey.office.undo()") }
    @objc func doAgain() { run("/^(INPUT|TEXTAREA)$/.test(document.activeElement?.tagName) ? document.execCommand('redo') : storey.office.redo()") }
    override var canBecomeFirstResponder: Bool { true }

    /// The app is about to sleep: a moment for the last change to reach its file.
    func rest() {
        let app = UIApplication.shared, task = app.beginBackgroundTask(expirationHandler: nil)
        Task {
            _ = try? await web.evaluateJavaScript("storey.office.keepNow(); storey.device.flush(); null")
            try? await Task.sleep(for: .milliseconds(600))
            app.endBackgroundTask(task)
        }
    }

    fileprivate func hear(_ m: PageMessage) {
        switch m {
        case .put(let no, let at, let name, let text):
            do { answer("wasPut", ["no": no, "name": try library.put(text, name: name, at: at)], ["no", "name"]) }
            catch { answer("wasPut", ["no": no, "name": name, "why": "This project can’t be saved here. \(error.localizedDescription)"], ["no", "name", "why"]) }
        case .list: answer("list", ["all": library.list().map { ["name": $0.name, "at": $0.at.timeIntervalSince1970 * 1000, "size": $0.size] as [String: Any] }], ["all"])
        case .take(let name, let start): answer("took", ["name": name, "text": library.take(name) as Any? ?? NSNull(), "start": start], ["name", "text", "start"])
        case .drop(let name): library.drop(name); hear(.list)
        case .back(let name): library.back(name); hear(.list)
        case .pass(let name): if let u = library.file(name) { give(u) }
        case .open: choose()
        case .save(let f): save(f)
        case .look(let dark):
            // The line with the time and the keyboard go with the page.
            view.window?.overrideUserInterfaceStyle = dark ? .dark : .light
            tellCorner()
        }
    }

    // MARK: Files that come and go

    private func save(_ f: SavedFile) {
        let place = FileManager.default.temporaryDirectory.appendingPathComponent("Shared", isDirectory: true), file = place.appendingPathComponent(f.name)
        try? FileManager.default.removeItem(at: place)
        do { try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true); try f.data.write(to: file) } catch { say("\(f.name) couldn’t be made. \(error.localizedDescription)"); return }
        give(file)
    }
    private func say(_ words: String) { web.callAsyncJavaScript("storey.office.say(words, true)", arguments: ["words": words], in: nil, in: .page) { _ in } }
    /// Files, AirDrop, Print, WhatsApp, Mail: whatever this device has.
    private func give(_ file: URL) {
        if let pass { pass(file); return }
        // A drawing or a picture is looked at first. The preview has the button to share, print or keep it.
        if ["pdf", "png"].contains(file.pathExtension.lowercased()) {
            seen = file as NSURL
            let look = Look()
            look.dataSource = self
            present(look, animated: true)
            // Once in a while, right after the app was put on a device, the system's preview doesn't come. Then the file can be shared all the same.
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(1.5))
                guard let self, !look.came else { return }
                if presentedViewController === look { dismiss(animated: false) { self.pass(on: file) } } else { pass(on: file) }
            }
            return
        }
        pass(on: file)
    }
    private func pass(on file: URL) {
        let sheet = UIActivityViewController(activityItems: [file], applicationActivities: nil)
        sheet.popoverPresentationController?.sourceView = view
        sheet.popoverPresentationController?.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 0, height: 0)
        sheet.popoverPresentationController?.permittedArrowDirections = []
        (presentedViewController ?? self).present(sheet, animated: true)
    }
    private func choose() {
        let ask = UIDocumentPickerViewController(forOpeningContentTypes: ["storey", "json"].compactMap { UTType(filenameExtension: $0) }, asCopy: true)
        ask.delegate = self
        present(ask, animated: true)
    }
    /// A project out of Files, a message or AirDrop. One from the library is opened, any other is taken in as a copy.
    func receive(_ url: URL) {
        let open = url.startAccessingSecurityScopedResource()
        defer { if open { url.stopAccessingSecurityScopedResource() } }
        let name = url.lastPathComponent
        if let own = library.file(name), own.resolvingSymlinksInPath().path == url.resolvingSymlinksInPath().path {
            Task { if await ready() { answer("took", ["name": name, "text": library.take(name) as Any? ?? NSNull(), "start": false], ["name", "text", "start"]) } }
            return
        }
        guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size < 60_000_000, let text = try? String(contentsOf: url, encoding: .utf8) else { Task { if await ready() { say("\(name) can’t be read.") } }; return }
        Task { if await ready() { web.callAsyncJavaScript("await storey.openText(name, text)", arguments: ["name": name, "text": text], in: nil, in: .page) { _ in } } }
    }
}

extension PlannerController: UIDocumentPickerDelegate, UIPencilInteractionDelegate, WKNavigationDelegate, QLPreviewControllerDataSource {
    func numberOfPreviewItems(in c: QLPreviewController) -> Int { seen == nil ? 0 : 1 }
    func previewController(_ c: QLPreviewController, previewItemAt i: Int) -> any QLPreviewItem { seen ?? NSURL() }
    func documentPicker(_ c: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) { urls.first.map(receive) }
    func pencilInteractionDidTap(_ interaction: UIPencilInteraction) { run("storey.device.pencil()") }
    /// The page never leads anywhere else.
    func webView(_ v: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy { action.request.url?.scheme == Self.scheme ? .allow : .cancel }
    func webView(_ v: WKWebView, didFinish n: WKNavigation!) { tellCorner() }
    /// When the device is short of memory, it takes the page away. It comes back with everything in it.
    func webViewWebContentProcessDidTerminate(_ v: WKWebView) { v.load(URLRequest(url: URL(string: "\(Self.scheme)://planner/")!)) }
}

/// The system's preview, which remembers whether it was ever seen.
private final class Look: QLPreviewController {
    private(set) var came = false
    override func viewDidAppear(_ animated: Bool) { super.viewDidAppear(animated); came = true }
}

/// Hands messages on without keeping the planner alive, and only from the page itself.
private final class Mailbox: NSObject, WKScriptMessageHandler {
    weak var planner: PlannerController?
    init(planner: PlannerController) { self.planner = planner }
    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) {
        guard m.frameInfo.isMainFrame, m.frameInfo.securityOrigin.protocol == PlannerController.scheme, let words = PageMessage(m.body) else { return }
        planner?.hear(words)
    }
}

/// Serves the one page out of the app itself.
private final class PageServer: NSObject, WKURLSchemeHandler {
    func webView(_ v: WKWebView, start task: any WKURLSchemeTask) {
        guard let url = task.request.url, url.host() == "planner", url.path() == "/" || url.path().isEmpty, let file = Bundle.main.url(forResource: "Storey", withExtension: "html"), let data = try? Data(contentsOf: file),
              let answer = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "text/html; charset=utf-8", "Content-Length": String(data.count)]) else { task.didFailWithError(URLError(.fileDoesNotExist)); return }
        task.didReceive(answer)
        task.didReceive(data)
        task.didFinish()
    }
    func webView(_ v: WKWebView, stop task: any WKURLSchemeTask) {}
}
