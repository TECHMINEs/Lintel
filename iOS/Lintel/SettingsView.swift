import LintelCore
import SwiftUI

struct SettingsView: View {
    var project: ProjectModel
    @AppStorage("appearance") private var appearance = Appearance.system
    @AppStorage("welcomed") private var welcomed = true
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("Appearance") {
                    Picker("Colours", selection: $appearance) { ForEach(Appearance.allCases) { Text($0.title).tag($0) } }.pickerStyle(.segmented).accessibilityIdentifier("appearance")
                }
                Section { NavigationLink("Workshop and rates") { WorkshopPage(project: project) }; NavigationLink("Your firm and GST") { TermsPage(project: project) }; if Switches.shared.isOn(.suppliers) { NavigationLink("Suppliers") { SuppliersPage(project: project) }.accessibilityIdentifier("suppliers") } } header: { Text("Where a new plan starts from") }
                Section { ForEach(Feature.allCases) { f in Toggle(f.title, isOn: Binding(get: { Switches.shared.isOn(f) }, set: { Switches.shared.set(f, $0) })).tint(Ink.red) } } header: { Text("Turn parts on or off") } footer: { Text("Turning something off hides it. Nothing you have made is deleted.") }
                Section { NavigationLink("About Lintel") { AboutPage() }; Button("Show the introduction again") { welcomed = false; dismiss() } }
            }
            .scrollContentBackground(.hidden).background(Ink.floor).navigationTitle("Settings").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}

private struct AboutPage: View {
    var body: some View {
        List {
            Section {
                HStack(spacing: 14) { LintelMark(beam: Ink.white).frame(width: 52); VStack(alignment: .leading) { Text("Lintel").font(.display(26, .title)).foregroundStyle(Ink.white); Text("Version \(Lintel.version)").foregroundStyle(Ink.dim) } }
                Text("Reads the doors off a floor plan and turns them into an order. By Pranav Jangid, TECHMINES.")
            }
            Section("Good to know") {
                Text("Plans are read on this device. Lintel has no account, sends nothing and asks for nothing from the internet.")
                Text(Lintel.scoring)
                Text("Check an order before you place it. Lintel says what it isn't sure of, and it can still be wrong.")
            }
            Section("Typefaces") { ForEach(["OFL-Chakra-Petch", "OFL-IBM-Plex-Sans", "OFL-JetBrains-Mono"], id: \.self) { n in NavigationLink(n.dropFirst(4).replacingOccurrences(of: "-", with: " ")) { ScrollView { Text((Bundle.main.url(forResource: n, withExtension: "txt")).flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? "").font(.footnote.monospaced()).padding() }.background(Ink.floor) } } }
        }
        .scrollContentBackground(.hidden).background(Ink.floor).navigationTitle("About").navigationBarTitleDisplayMode(.inline)
    }
}

/// Three short screens, once.
struct Welcome: View {
    var done: () -> Void
    @State private var page = 0
    @State private var open = 0.0
    @Environment(\.accessibilityReduceMotion) private var calm
    private static let pages = [
        ("From plan to door order", "Bring in a floor plan as a PDF, DXF, SVG or photo. Lintel finds the doors, works out their sizes and which way they hang, and writes the order."),
        ("You have the last word", "Sizes depend on the scale, so measure one thing you know. Then look at each door, correct what's wrong and accept it. Until then every document says it is a draft."),
        ("It stays with you", "Plans are read on this device and never sent anywhere. Your work is saved as you go, and every change can be undone."),
    ]
    var body: some View {
        VStack(spacing: 0) {
            TabView(selection: $page) {
                ForEach(0..<3, id: \.self) { n in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 20) {
                            Group { if n == 0 { LintelMark(ajar: open, beam: Ink.white) } else if n == 1 { SwingGlyph(kind: .single, closing: .clockwise, open: open, wall: Ink.white) } else { Image(systemName: "lock.square").resizable().scaledToFit().foregroundStyle(Ink.red) } }.frame(width: 120, height: 120).accessibilityHidden(true)
                            Text(Self.pages[n].0).font(.display(32, .largeTitle)).foregroundStyle(Ink.white).accessibilityAddTraits(.isHeader)
                            Text(Self.pages[n].1).font(.text(18)).foregroundStyle(Ink.body)
                        }
                        .fixedSize(horizontal: false, vertical: true).padding(28).padding(.top, 40).frame(maxWidth: 560, alignment: .leading).frame(maxWidth: .infinity)
                    }.tag(n)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .always)).indexViewStyle(.page(backgroundDisplayMode: .always))
            VStack(spacing: 10) {
                Button(page < 2 ? "Next" : "Start") { if page < 2 { withAnimation { page += 1 } } else { done() } }.buttonStyle(SolidButton()).accessibilityIdentifier("next")
                Button("Skip", action: done).frame(minHeight: 44).opacity(page < 2 ? 1 : 0).disabled(page == 2)
            }
            .padding(.horizontal, 24).padding(.bottom, 12).frame(maxWidth: 560)
        }
        .background(Ink.floor.ignoresSafeArea())
        .onAppear(perform: swing).onChange(of: page) { _, _ in swing() }
    }
    private func swing() { open = calm ? 1 : 0; if !calm { withAnimation(.easeOut(duration: 0.9).delay(0.15)) { open = 1 } } }
}
