import CoreImage
import LintelCore
import PDFKit
import SwiftUI
import Vision
import VisionKit

#if targetEnvironment(macCatalyst)
/// A Mac has no document camera. This is only here so that the tests can run on one.
struct CameraScan: View {
    struct Pages { var data: Data, name: String }
    static var isPossible: Bool { false }
    var done: (Pages?) -> Void
    var body: some View { Color.clear }
}
#else
/// Apple's document camera. It finds the sheet, takes it straight on and lets several pages be scanned in one go.
struct CameraScan: UIViewControllerRepresentable {
    struct Pages { var data: Data, name: String }
    static var isPossible: Bool { VNDocumentCameraViewController.isSupported }
    /// Nil when nothing was scanned.
    var done: (Pages?) -> Void

    func makeCoordinator() -> Keeper { Keeper(done) }
    func makeUIViewController(context: Context) -> VNDocumentCameraViewController { let c = VNDocumentCameraViewController(); c.delegate = context.coordinator; return c }
    func updateUIViewController(_ c: VNDocumentCameraViewController, context: Context) {}

    final class Keeper: NSObject, VNDocumentCameraViewControllerDelegate {
        let done: (Pages?) -> Void
        init(_ d: @escaping (Pages?) -> Void) { done = d }
        /// PNG has no note for which way up it goes, so a turned page is turned back first.
        private static func upright(_ i: UIImage) -> CGImage? {
            if i.imageOrientation == .up { return i.cgImage }
            return UIGraphicsImageRenderer(size: i.size, format: { $0.scale = i.scale; return $0 }(UIGraphicsImageRendererFormat())).image { _ in i.draw(at: .zero) }.cgImage
        }
        func documentCameraViewControllerDidCancel(_ c: VNDocumentCameraViewController) { done(nil) }
        func documentCameraViewController(_ c: VNDocumentCameraViewController, didFailWithError error: Error) { done(nil) }
        func documentCameraViewController(_ c: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            let name = "Scan \(Date.now.formatted(.iso8601.year().month().day()))"
            if scan.pageCount == 1, let i = Self.upright(scan.imageOfPage(at: 0)), let png = PhotoShape.png(i) { return done(Pages(data: png, name: "\(name).png")) }
            // Several pages become one set of sheets.
            let pdf = PDFDocument()
            for n in 0..<scan.pageCount { if let p = PDFPage(image: scan.imageOfPage(at: n)) { pdf.insert(p, at: pdf.pageCount) } }
            pdf.documentAttributes = [PDFDocumentAttribute.creatorAttribute: PhotoShape.maker]
            done(pdf.dataRepresentation().map { Pages(data: $0, name: "\(name).pdf") })
        }
    }
}
#endif

/// Four corners to drag onto the corners of the sheet, for a photograph taken at an angle.
struct StraightenView: View {
    var picture: CGImage
    /// The lens as the camera noted it, in millimetres on 35 mm film.
    var film: Double?
    /// The straightened picture, the picture as it was, or nil to give up.
    var done: (Data?) -> Void
    /// Upper left, upper right, lower right, lower left, from 0 to 1 with y pointing down.
    @State private var corners = [CGPoint(x: 0.04, y: 0.04), CGPoint(x: 0.96, y: 0.04), CGPoint(x: 0.96, y: 0.96), CGPoint(x: 0.04, y: 0.96)]
    @State private var held: Int?
    @State private var found = false
    @State private var busy = false
    private static let names = ["Upper left corner", "Upper right corner", "Lower right corner", "Lower left corner"]

    var body: some View {
        NavigationStack {
            GeometryReader { g in
                let r = fit(g.size)
                ZStack(alignment: .topLeading) {
                    Image(decorative: picture, scale: 1).resizable().frame(width: r.width, height: r.height).offset(x: r.minX, y: r.minY)
                    outline(r).stroke(Ink.red, lineWidth: 2)
                    ForEach(0..<4, id: \.self) { n in handle(n, r) }
                    if let h = held { loupe(h, r, g.size) }
                }
                .coordinateSpace(name: "picture")
            }
            .background(Color.black)
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 10) {
                    Text(found ? "Lintel found the sheet. Drag a corner if it is off." : "Drag the corners onto the corners of the sheet.").font(.text(15, .medium)).foregroundStyle(Ink.white)
                    HStack(spacing: 10) {
                        Button("Use as it is") { finish(straight: false) }.buttonStyle(LineButton(wide: true))
                        Button(busy ? "Working" : "Straighten") { finish(straight: true) }.buttonStyle(SolidButton()).disabled(busy || !isSound)
                    }
                    if !isSound { Text("The four corners cross over. Put them round the sheet in order.").font(.text(13, .regular, .footnote)).foregroundStyle(Ink.redText) }
                }
                .padding(16).background(Ink.panel)
            }
            .navigationTitle("Straighten").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { done(nil) } } }
        }
        .task { if let c = await Self.sheet(in: picture) { corners = c; found = true } }
    }

    private func fit(_ s: CGSize) -> CGRect {
        let k = min((s.width - 32) / CGFloat(picture.width), (s.height - 32) / CGFloat(picture.height)), w = CGFloat(picture.width) * k, h = CGFloat(picture.height) * k
        return CGRect(x: (s.width - w) / 2, y: (s.height - h) / 2, width: w, height: h)
    }
    private func at(_ n: Int, _ r: CGRect) -> CGPoint { CGPoint(x: r.minX + corners[n].x * r.width, y: r.minY + corners[n].y * r.height) }
    private func outline(_ r: CGRect) -> Path { Path { p in p.addLines((0..<4).map { at($0, r) }); p.closeSubpath() } }

    private func handle(_ n: Int, _ r: CGRect) -> some View {
        Rectangle().fill(.black.opacity(0.001)).frame(width: 56, height: 56).overlay(Rectangle().strokeBorder(Ink.red, lineWidth: 3).background(Color.black.opacity(0.35)).frame(width: 26, height: 26))
            .position(at(n, r))
            .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("picture")).onChanged { d in held = n; corners[n] = CGPoint(x: min(1, max(0, (d.location.x - r.minX) / r.width)), y: min(1, max(0, (d.location.y - r.minY) / r.height))) }.onEnded { _ in held = nil; Touch.snap() })
            .accessibilityElement().accessibilityLabel(Self.names[n]).accessibilityValue("\(Int(corners[n].x * 100))% across, \(Int(corners[n].y * 100))% down")
            // Without dragging, a corner can be nudged along the diagonal.
            .accessibilityAdjustableAction { d in let s = d == .increment ? 0.01 : -0.01; corners[n].x = min(1, max(0, corners[n].x + (n == 0 || n == 3 ? -s : s))); corners[n].y = min(1, max(0, corners[n].y + (n < 2 ? -s : s))) }
    }

    private func loupe(_ n: Int, _ r: CGRect, _ s: CGSize) -> some View {
        let p = at(n, r), k: CGFloat = 3, side: CGFloat = 120
        return Image(decorative: picture, scale: 1).resizable().frame(width: r.width * k, height: r.height * k)
            .offset(x: side / 2 - corners[n].x * r.width * k, y: side / 2 - corners[n].y * r.height * k).frame(width: side, height: side, alignment: .topLeading).clipped()
            .overlay { Path { q in q.move(to: CGPoint(x: side / 2, y: side / 2 - 12)); q.addLine(to: CGPoint(x: side / 2, y: side / 2 + 12)); q.move(to: CGPoint(x: side / 2 - 12, y: side / 2)); q.addLine(to: CGPoint(x: side / 2 + 12, y: side / 2)) }.stroke(Ink.red, lineWidth: 1.5) }
            .overlay(Rectangle().strokeBorder(.white, lineWidth: 2)).position(x: min(max(p.x, 70), s.width - 70), y: p.y > 160 ? p.y - 110 : p.y + 110).allowsHitTesting(false)
    }

    /// The corners go round without crossing, and hold a real part of the picture.
    private var isSound: Bool {
        let turns = (0..<4).map { n -> CGFloat in let a = corners[n], b = corners[(n + 1) % 4], c = corners[(n + 2) % 4]; return (b.x - a.x) * (c.y - b.y) - (b.y - a.y) * (c.x - b.x) }
        return turns.allSatisfy { $0 > 0.02 }
    }

    private func finish(straight: Bool) {
        busy = true
        let p = picture, c = corners, f = film
        Task.detached(priority: .userInitiated) {
            // Left as it is, the picture still says which lens it was taken with, and Lintel straightens it by its lines.
            let out = straight ? PhotoShape.straighten(p, corners: c.map { Point($0.x, $0.y) }, film: f) : nil
            let png = out.map { PhotoShape.png($0) } ?? PhotoShape.png(p, film: f)
            await MainActor.run { busy = false; done(png) }
        }
    }

    /// Where Vision thinks the sheet is.
    nonisolated static func sheet(in picture: CGImage) async -> [CGPoint]? {
        await withCheckedContinuation { go in
            DispatchQueue.global(qos: .userInitiated).async {
                let r = VNDetectDocumentSegmentationRequest()
                try? VNImageRequestHandler(cgImage: picture).perform([r])
                guard let o = r.results?.first, o.confidence > 0.6 else { return go.resume(returning: nil) }
                go.resume(returning: [o.topLeft, o.topRight, o.bottomRight, o.bottomLeft].map { CGPoint(x: $0.x, y: 1 - $0.y) })
            }
        }
    }
}
