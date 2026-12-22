import AppKit
import LintelCore
import UniformTypeIdentifiers

/// Saving documents on a Mac.
extension ProjectModel {
    func export(_ e: Export) {
        let t = takeoff
        if let why = objection(e, t) { mode = .order; problem = why; return }
        let p = NSSavePanel()
        p.nameFieldStringValue = fileName(e, t)
        p.allowedContentTypes = [UTType(filenameExtension: e.ext) ?? .data]
        let open = t.blocking(e.output)
        if !open.isEmpty { p.message = "This is a draft and says so on every page. \(open.count) thing\(open.count == 1 ? "" : "s") to settle, starting with: \(open[0].title)." }
        guard p.runModal() == .OK, let u = p.url else { return }
        do {
            try contents(of: e, from: t).write(to: u, options: .atomic)
            if e == .quote, t.isFinal(.quotation), let q = t.quotation { issue(q) }
            NSWorkspace.shared.activateFileViewerSelecting([u])
        } catch { problem = "The file couldn't be saved. \(error.localizedDescription)" }
    }

    /// Every document at once, into a folder of its own.
    func exportAll() {
        let t = takeoff
        guard !t.order.lines.isEmpty else { problem = "There are no doors on this order. \(t.emptiness)"; return }
        let p = NSOpenPanel()
        p.canChooseDirectories = true; p.canChooseFiles = false; p.canCreateDirectories = true
        p.prompt = "Export here"
        p.message = "Lintel makes a folder here with every document for \(t.project)."
        guard p.runModal() == .OK, let u = p.url else { return }
        do {
            let r = try writeAll(t, into: u)
            if !r.failed.isEmpty { problem = "These couldn't be written: \(r.failed.joined(separator: ", ")). The others are in \(r.folder.lastPathComponent)." }
            NSWorkspace.shared.activateFileViewerSelecting([r.folder])
        } catch { problem = "The folder couldn't be made. \(error.localizedDescription)" }
    }
}
