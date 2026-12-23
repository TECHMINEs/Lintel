import LintelCore
import PDFKit
import QuickLook
import SwiftUI

struct DocumentRow: View {
    var project: ProjectModel
    var e: ProjectModel.Export
    var t: Takeoff
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: e.icon).frame(width: 28).foregroundStyle(Ink.redText).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(e.title).font(.text(16, .semibold)).foregroundStyle(Ink.white)
                Text(e.detail).font(.text(13, .regular, .footnote)).foregroundStyle(Ink.dim)
                Text(t.isFinal(e.output) ? "Ready" : "Draft").font(.text(13, .medium, .footnote)).foregroundStyle(t.isFinal(e.output) ? Ink.good : Ink.redText)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// One document: what still makes it a draft, how it looks, and the ways to send it on.
struct DocumentPage: View {
    var project: ProjectModel
    var e: ProjectModel.Export
    @State private var file: URL?
    @State private var why: String?

    var body: some View {
        let t = project.takeoff, open = t.blocking(e.output)
        VStack(spacing: 0) {
            if !open.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    StatusMark(isFinal: false, text: "A draft, and it says so on every page")
                    Text("\(open.count) thing\(open.count == 1 ? "" : "s") to settle, starting with: \(open[0].title).").font(.text(14, .regular, .footnote)).foregroundStyle(Ink.body)
                }
                .padding(14).frame(maxWidth: .infinity, alignment: .leading).background(Ink.panel)
            }
            if let why { ContentUnavailableView("Nothing to show yet", systemImage: e.icon, description: Text(why)) }
            else if let file { if e.ext == "pdf" { PDFPreview(url: file).accessibilityLabel("\(e.title), \(PDFDocument(url: file)?.pageCount ?? 0) pages").accessibilityIdentifier("preview") } else { Look(url: file).accessibilityIdentifier("preview") } }
            else { ProgressView("Making it").frame(maxWidth: .infinity, maxHeight: .infinity) }
        }
        .background(Ink.floor).navigationTitle(e.title).navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if let file {
                    if e.ext == "pdf", Switches.shared.isOn(.printing), UIPrintInteractionController.isPrintingAvailable { Button { Printing.print(file, project.name) } label: { Label("Print", systemImage: "printer") }.accessibilityIdentifier("print") }
                    ShareLink(item: file) { Label("Share", systemImage: "square.and.arrow.up") }.accessibilityIdentifier("share").simultaneousGesture(TapGesture().onEnded { sent(t) })
                }
            }
        }
        .task(id: t.date) { make(t) }
    }

    /// Written into a folder of its own, under the name it will be sent by.
    private func make(_ t: Takeoff) {
        if let no = project.objection(e, t) { why = no; file = nil; return }
        why = nil
        do {
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("documents/\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let u = folder.appendingPathComponent(project.fileName(e, t))
            try project.contents(of: e, from: t).write(to: u, options: .atomic)
            file = u
        } catch { why = "It couldn't be written. \(error.localizedDescription)" }
    }
    /// A finished quotation that goes out is kept as it went, so that later changes can be seen against it.
    private func sent(_ t: Takeoff) { if e == .quote, t.isFinal(.quotation), let q = t.quotation { project.issue(q) } }
}

struct PDFPreview: UIViewRepresentable {
    var url: URL
    func makeUIView(context: Context) -> PDFView { let v = PDFView(); v.autoScales = true; v.displayMode = .singlePageContinuous; v.backgroundColor = .systemGray5; return v }
    func updateUIView(_ v: PDFView, context: Context) { if v.document?.documentURL != url { v.document = PDFDocument(url: url); v.autoScales = true } }
}

/// Apple's own viewer, for the workbook and the plain rows.
struct Look: UIViewControllerRepresentable {
    var url: URL
    func makeCoordinator() -> Source { Source(url) }
    func makeUIViewController(context: Context) -> QLPreviewController { let c = QLPreviewController(); c.dataSource = context.coordinator; return c }
    func updateUIViewController(_ c: QLPreviewController, context: Context) { if context.coordinator.url != url { context.coordinator.url = url; c.reloadData() } }
    final class Source: NSObject, QLPreviewControllerDataSource {
        var url: URL
        init(_ u: URL) { url = u }
        func numberOfPreviewItems(in controller: QLPreviewController) -> Int { 1 }
        func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> QLPreviewItem { url as NSURL }
    }
}

@MainActor enum Printing {
    static func print(_ u: URL, _ name: String) {
        let c = UIPrintInteractionController.shared, i = UIPrintInfo(dictionary: nil)
        i.jobName = u.deletingPathExtension().lastPathComponent; i.outputType = .general
        c.printInfo = i; c.printingItem = u
        c.present(animated: true)
    }
}
