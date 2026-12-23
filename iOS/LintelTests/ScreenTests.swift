import LintelCore
import SwiftUI
import Testing
import UIKit
@testable import Lintel

/// Draws the app's screens into pictures, without showing them, for a person to look through. Set LINTEL_PICTURES to a folder.
@MainActor @Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["LINTEL_PICTURES"] != nil)) struct ScreenTests {
    enum Size: String, CaseIterable { case phone, small, side, tablet, tall, third
        var points: CGSize { switch self { case .phone: CGSize(width: 402, height: 874); case .small: CGSize(width: 375, height: 667); case .side: CGSize(width: 874, height: 402); case .tablet: CGSize(width: 1210, height: 834); case .tall: CGSize(width: 834, height: 1210); case .third: CGSize(width: 375, height: 834) } }
        var traits: (h: UIUserInterfaceSizeClass, v: UIUserInterfaceSizeClass) { switch self { case .phone, .small, .third: (.compact, .regular); case .side: (.compact, .compact); case .tablet, .tall: (.regular, .regular) } }
    }

    private static let folder = URL(fileURLWithPath: ProcessInfo.processInfo.environment["LINTEL_PICTURES"] ?? NSTemporaryDirectory(), isDirectory: true)

    static func shoot(_ name: String, _ size: Size = .phone, dark: Bool = true, text: DynamicTypeSize = .large, wait: Double = 0.7, _ view: @autoclosure () -> AnyView) async throws {
        Stack.reset()
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene), host = UIHostingController(rootView: view().environment(PlanShelf()).environment(\.dynamicTypeSize, text).font(.text()).foregroundStyle(Ink.body).tint(Ink.redText))
        window.frame = CGRect(origin: CGPoint(x: -4000, y: 0), size: size.points)
        window.overrideUserInterfaceStyle = dark ? .dark : .light
        host.traitOverrides.horizontalSizeClass = size.traits.h; host.traitOverrides.verticalSizeClass = size.traits.v
        host.traitOverrides.userInterfaceIdiom = size.traits.h == .regular ? .pad : .phone
        window.rootViewController = host
        window.isHidden = false
        window.layoutIfNeeded()
        try await Task.sleep(for: .seconds(wait))
        window.layoutIfNeeded()
        let f = UIGraphicsImageRendererFormat(); f.scale = 2
        let image = UIGraphicsImageRenderer(bounds: CGRect(origin: .zero, size: size.points), format: f).image { _ in window.drawHierarchy(in: CGRect(origin: .zero, size: size.points), afterScreenUpdates: true) }
        window.isHidden = true; window.rootViewController = nil
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try #require(image.pngData()).write(to: folder.appendingPathComponent("\(name).png"))
        print("STACK \(name): \(Stack.deepest / 1024) KB")
        // A phone's main thread has 1024 KB, and a release build needs less than half of what this one does.
        #expect(Stack.deepest < 700 * 1024, "\(name) uses \(Stack.deepest / 1024) KB of stack")
    }

    @Test func screens() async throws {
        let p = try await FlowTests.sample(), c = CanvasControl(), s = try #require(p.sheet)
        p.setUp(\.rules.leafRate, Money.parse("420"), "Rate"); p.setUp(\.rules.frameRate, Money.parse("160"), "Rate"); p.setUp(\.rules.hingeRate, Money.parse("85"), "Rate")
        let door = try #require(s.openings.first { $0.isOrdered && $0.hand != nil && $0.tag != nil })
        for dark in [true, false] {
            let t = dark ? "dark" : "light"
            s.selection = nil
            try await Self.shoot("home \(t)", dark: dark, AnyView(HomeView(project: ProjectModel())))
            try await Self.shoot("plan \(t)", dark: dark, wait: 1.2, AnyView(Workspace(project: p, control: c)))
            try await Self.shoot("check \(t)", dark: dark, AnyView(CheckPage(project: p, control: c) {}))
            try await Self.shoot("order \(t)", dark: dark, AnyView(OrderPage(project: p, control: c) {}))
            try await Self.shoot("workshop \(t)", dark: dark, AnyView(NavigationStack { WorkshopPage(project: p) }))
            try await Self.shoot("quotation \(t)", dark: dark, AnyView(NavigationStack { TermsPage(project: p) }))
            try await Self.shoot("cutting \(t)", dark: dark, AnyView(NavigationStack { CutPage(project: p) }))
            try await Self.shoot("settings \(t)", dark: dark, AnyView(SettingsView(project: p)))
            try await Self.shoot("welcome \(t)", dark: dark, wait: 1.3, AnyView(Welcome {}))
            try await Self.shoot("tablet \(t)", .tablet, dark: dark, wait: 1.2, AnyView(Workspace(project: p, control: c)))
            s.selection = door.id
            try await Self.shoot("door \(t)", dark: dark, AnyView(DoorPanel(project: p, sheet: s, control: c, brief: false)))
            try await Self.shoot("tablet door \(t)", .tablet, dark: dark, wait: 1.2, AnyView(Workspace(project: p, control: c)))
        }
        s.selection = nil
        var maker = SupplierProfile(name: "Sharma Doors", clockwise: "Left hand", anticlockwise: "Right hand")
        maker.contact = "for this test only"
        Preferences.suppliers = [maker, SupplierProfile(name: "Second maker", clockwise: "LH")]
        p.setUp(\.supplier, maker, "Supplier")
        s.edit(door.id, "Site") { $0.decision.site = SiteSize(width: 880, height: 2100) }
        s.edit(s.openings[1].id, "Site") { $0.decision.site = SiteSize(width: $0.size(p.rules).width) }
        for dark in [true, false] {
            let t = dark ? "dark" : "light"
            try await Self.shoot("suppliers \(t)", dark: dark, AnyView(NavigationStack { SuppliersPage(project: p) }))
            try await Self.shoot("site \(t)", dark: dark, AnyView(NavigationStack { SitePage(project: p) }))
            try await Self.shoot("measure \(t)", dark: dark, AnyView(MeasureSheet(project: p, m: Measured(line: Segment(Point(100, 100), Point(400, 100))), text: "9000")))
            try await Self.shoot("order supplier \(t)", dark: dark, AnyView(OrderPage(project: p, control: c) {}))
        }
        try await Self.shoot("small plan", .small, wait: 1.2, AnyView(Workspace(project: p, control: c)))
        try await Self.shoot("sideways", .side, wait: 1.2, AnyView(Workspace(project: p, control: c)))
        try await Self.shoot("tablet tall", .tall, wait: 1.2, AnyView(Workspace(project: p, control: c)))
        try await Self.shoot("huge order", text: .accessibility3, AnyView(OrderPage(project: p, control: c) {}))
        try await Self.shoot("huge check", text: .accessibility3, AnyView(CheckPage(project: p, control: c) {}))
        s.selection = door.id
        try await Self.shoot("huge door", text: .accessibility3, AnyView(DoorPanel(project: p, sheet: s, control: c, brief: false)))
        try await Self.shoot("preview", wait: 1.0, AnyView(NavigationStack { DocumentPage(project: p, e: .print) }))
        p.close()
    }
}
