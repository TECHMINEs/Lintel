import LintelCore
import PhotosUI
import SwiftUI

/// Where a plan is brought in, and where the ones already here are found again.
struct HomeView: View {
    var project: ProjectModel
    @Environment(PlanShelf.self) private var shelf
    @State private var choosing = false
    @State private var photo: PhotosPickerItem?
    @State private var scanning = false
    @State private var straightening: Snap?
    @State private var settings = false
    @State private var listing: Listing?
    @State private var fetching = false
    @State private var going: PlanShelf.Item?
    @Environment(\.openWindow) private var newWindow
    @Environment(\.supportsMultipleWindows) private var many

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    head
                    start
                    if !shelf.items.isEmpty { plans }
                }
                .padding(20).frame(maxWidth: 900, alignment: .leading).frame(maxWidth: .infinity)
            }
            .background(Ink.floor).toolbar(.hidden, for: .navigationBar)
        }
        .fileImporter(isPresented: $choosing, allowedContentTypes: PlanShelf.kinds) { r in
            switch r { case .success(let u): if Listing.isText(u) { listing = Listing(file: u) } else { bring { try shelf.take(u) } }; case .failure(let e): project.problem = e.localizedDescription }
        }
        .onChange(of: photo) { _, p in if let p { fetch(p) } }
        .fullScreenCover(isPresented: $scanning) { CameraScan { pages in scanning = false; if let pages { bring { try shelf.take(pages.data, named: pages.name) } } }.ignoresSafeArea() }
        .fullScreenCover(item: $straightening) { s in StraightenView(picture: s.image, film: s.film) { done in straightening = nil; if let done { bring { try shelf.take(done, named: s.name) } } } }
        .sheet(isPresented: $settings) { SettingsView(project: project) }
        .fullScreenCover(item: $listing) { l in ListEditor(start: l.text, name: l.name) { made in listing = nil; if let made { bring { try shelf.take(Data(made.text.utf8), named: "\(made.name).\(DoorList.fileExtension)") } } } }
        .confirmationDialog("Remove \(going?.name ?? "this plan")?", isPresented: Binding(get: { going != nil }, set: { if !$0 { going = nil } }), titleVisibility: .visible, presenting: going) { i in
            Button("Remove", role: .destructive) { shelf.remove(i) }
        } message: { _ in Text("The drawing is deleted from this device. Your work on it is kept, and comes back if you bring the same drawing in again.") }
    }

    private var head: some View {
        HStack(spacing: 14) {
            LintelMark(beam: Ink.white).frame(width: 46)
            Text("Lintel").font(.display(34, .largeTitle)).foregroundStyle(Ink.white).lineLimit(1).minimumScaleFactor(0.7).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            Button { settings = true } label: { Image(systemName: "gearshape").font(.system(size: 20, weight: .medium)) }.buttonStyle(LineButton()).accessibilityLabel("Settings").accessibilityIdentifier("settings")
        }
    }

    private var start: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("From a floor plan or a list of sizes to a door order.").font(.display(26, .title)).foregroundStyle(Ink.white).fixedSize(horizontal: false, vertical: true)
            Button { choosing = true } label: { Label("Choose a file", systemImage: "folder") }.buttonStyle(SolidButton()).accessibilityIdentifier("choose file")
            ViewThatFits {
                HStack(spacing: 12) { others }
                VStack(spacing: 12) { others }
            }
            Button { listing = Listing(text: "") } label: { Label("Type or paste a list of sizes", systemImage: "list.bullet.rectangle").lineLimit(1).minimumScaleFactor(0.8) }.buttonStyle(LineButton(wide: true)).accessibilityIdentifier("from a list")
            Text("PDF, DXF, SVG, or a picture. Everything is read on this device and never sent anywhere.").font(.text(14, .regular, .footnote)).foregroundStyle(Ink.dim).fixedSize(horizontal: false, vertical: true)
            if fetching { ProgressView("Fetching the photo") }
        }
    }

    @ViewBuilder private var others: some View {
        if Switches.shared.isOn(.camera), CameraScan.isPossible {
            Button { scanning = true } label: { Label("Scan", systemImage: "doc.viewfinder").lineLimit(1) }.buttonStyle(LineButton(wide: true))
        }
        PhotosPicker(selection: $photo, matching: .images) { Label("Photos", systemImage: "photo").lineLimit(1) }.buttonStyle(LineButton(wide: true))
        Button { bring { try shelf.takeSample() } } label: { Label("Sample", systemImage: "square.dashed").lineLimit(1) }.buttonStyle(LineButton(wide: true)).accessibilityIdentifier("sample")
    }

    private var plans: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Your plans").font(.display(20, .title3)).foregroundStyle(Ink.white).accessibilityAddTraits(.isHeader)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 320), spacing: 12)], spacing: 12) {
                ForEach(shelf.items) { i in
                    Button { project.open(i.url) } label: { PlanRow(item: i, picture: shelf.picture(of: i)) }.buttonStyle(.plain)
                        .contextMenu { if many { Button { newWindow(id: "plan", value: i.id) } label: { Label("Open in a new window", systemImage: "macwindow.badge.plus") } }; ShareLink(item: i.url) { Label("Share the drawing", systemImage: "square.and.arrow.up") }; Button(role: .destructive) { going = i } label: { Label("Remove", systemImage: "trash") } }
                        .accessibilityAction(named: "Remove") { going = i }
                }
            }
        }
    }

    private func bring(_ take: () throws -> URL) { do { project.open(try take()) } catch { Touch.wrong(); project.problem = error.localizedDescription } }

    private func fetch(_ p: PhotosPickerItem) {
        fetching = true
        Task {
            defer { fetching = false; photo = nil }
            do {
                guard let d = try await p.loadTransferable(type: Data.self) else { throw ImportError.unreadable("That photo couldn't be fetched.") }
                let name = "Photo \(Date.now.formatted(.iso8601.year().month().day())).\(p.supportedContentTypes.first?.preferredFilenameExtension ?? "jpg")"
                if Switches.shared.isOn(.straighten), let i = ImageReader.image(d) { straightening = Snap(image: i, film: PhotoShape.film(d), name: (name as NSString).deletingPathExtension + ".png") }
                else { bring { try shelf.take(d, named: name) } }
            } catch { project.problem = error.localizedDescription }
        }
    }
}

/// A list waiting to be gone through.
struct Listing: Identifiable {
    let id = UUID()
    var text: String, name = "List, \(Date.now.formatted(.dateTime.day().month(.abbreviated)))"

    static func isText(_ u: URL) -> Bool { ["txt", "csv", "tsv"].contains(u.pathExtension.lowercased()) }
}
extension Listing {
    init(file u: URL) {
        let mayRead = u.startAccessingSecurityScopedResource()
        defer { if mayRead { u.stopAccessingSecurityScopedResource() } }
        self.init(text: (try? Data(contentsOf: u)).map { String(decoding: $0, as: UTF8.self) } ?? "", name: u.deletingPathExtension().lastPathComponent)
    }
}

/// A photo waiting to be straightened.
struct Snap: Identifiable { let id = UUID(); var image: CGImage; var film: Double?; var name: String }

private struct PlanRow: View {
    var item: PlanShelf.Item
    var picture: UIImage?
    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                Color.white
                if let picture { Image(uiImage: picture).resizable().scaledToFit() } else { Image(systemName: "square.split.bottomrightquarter").font(.title2).foregroundStyle(.gray) }
            }
            .frame(width: 84, height: 64).clipped().overlay(Rectangle().strokeBorder(Ink.line)).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.name).font(.text(17, .semibold)).foregroundStyle(Ink.white).lineLimit(2)
                Text(about).font(.text(14, .regular, .footnote)).foregroundStyle(Ink.dim).lineLimit(2)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.footnote).foregroundStyle(Ink.dim).accessibilityHidden(true)
        }
        .padding(12).background(Chamfer().fill(Ink.panel)).overlay(Chamfer().strokeBorder(Ink.line)).contentShape(Rectangle()).accessibilityElement(children: .combine)
    }
    private var about: String {
        guard let n = item.note else { return "Not opened yet" }
        let doors = "\(n.doors) door\(n.doors == 1 ? "" : "s")"
        return doors + (n.isFinal ? ", ready to order" : ", \(n.toSettle) to settle") + " · " + n.opened.formatted(.relative(presentation: .named))
    }
}
