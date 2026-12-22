import AppKit
import LintelCore
import UniformTypeIdentifiers

/// Choosing files and places on a Mac.
extension ProjectModel {
    func choose() {
        let p = NSOpenPanel()
        p.allowedContentTypes = Self.types
        p.message = "Choose a floor plan (PDF, DXF, SVG or a picture) or a Lintel project"
        if p.runModal() == .OK, let u = p.url { open(u) }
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
