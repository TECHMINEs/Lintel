import AppKit
import LintelCore
import UniformTypeIdentifiers

/// Choosing files and places on a Mac.
extension ProjectModel {
    func choose() {
        let p = NSOpenPanel()
        p.allowedContentTypes = Self.types
        p.message = "Choose a floor plan (PDF, DXF, SVG or a picture), a list of sizes, or a Lintel project"
        if p.runModal() == .OK, let u = p.url { bring(u) }
    }

    /// Opens a drawing or a project. Plain words are taken for a list of sizes, to be gone through first.
    func bring(_ u: URL) {
        if ["txt", "csv", "tsv"].contains(u.pathExtension.lowercased()), let d = try? Data(contentsOf: u) { draft = .init(text: String(decoding: d, as: UTF8.self)) } else { open(u) }
    }

    /// Writes a file that holds the drawing and all the work on it. From then on, that file is the project.
    func saveAs() {
        guard let p = whole else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "\(FileName.safe(p.name)).\(ProjectFile.fileExtension)"
        panel.allowedContentTypes = [Self.projectType]
        panel.message = "The file holds the drawing and everything you decided, so it can be moved or sent."
        guard panel.runModal() == .OK, let u = panel.url else { return }
        saveCopy(to: u)
    }

    func chooseOther() {
        let p = NSOpenPanel()
        p.allowedContentTypes = Self.types
        p.message = "Choose the earlier issue of this sheet"
        if p.runModal() == .OK, let u = p.url { compare(with: u) }
    }
}
