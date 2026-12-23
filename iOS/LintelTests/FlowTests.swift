import LintelCore
import PDFKit
import SwiftUI
import Testing
@testable import Lintel

/// The whole of a job on the phone's own model: a plan comes in, is corrected, saved, opened again and sent out.
@MainActor @Suite(.serialized) struct FlowTests {
    /// Opens the sample as a tap on "Sample" does, and waits until it has been read.
    static func sample(_ shelf: PlanShelf = PlanShelf()) async throws -> ProjectModel {
        let p = ProjectModel()
        try #require(Preferences.isTest, "Run these with LINTEL_TEST set, so they can't touch a person's plans.")
        p.open(try shelf.takeSample())
        try await ready(p)
        return p
    }
    static func ready(_ p: ProjectModel) async throws {
        for _ in 0..<600 where p.sheet?.state != .ready { try await Task.sleep(for: .milliseconds(20)) }
        try #require(p.sheet?.state == .ready, "\(String(describing: p.sheet?.state)) \(p.problem ?? "")")
    }

    @Test func aPlanBecomesAnOrder() async throws {
        let p = try await Self.sample(), s = try #require(p.sheet)
        p.sheet?.openings.forEach { s.edit($0.id, "Clean") { $0.decision = Decision() } }
        #expect(p.problem == nil && s.openings.count > 8 && s.plan?.scale.isTrusted == true)
        #expect(p.takeoff.quantity > 0 && !p.takeoff.isFinal(.order), "nobody has looked at it yet, so it is a draft")

        // Hang one door on the other jamb. The order follows, and undoing puts it back.
        let door = try #require(s.openings.first { $0.isOrdered && $0.door.kind == .single && $0.hand != nil }), hand = door.hand
        s.swapHinge(door.id)
        #expect(s.openings.first { $0.id == door.id }?.hand == hand?.reversed)
        p.undo.undo()
        #expect(s.openings.first { $0.id == door.id }?.hand == hand && p.undo.canRedo)
        p.undo.redo()
        #expect(s.openings.first { $0.id == door.id }?.hand == hand?.reversed)
        // Opening to the other side turns the hand over too, and the rooms change places.
        s.openOtherWay(door.id)
        #expect(s.openings.first { $0.id == door.id }?.hand == hand)
        s.edit(door.id, "Change width") { $0.decision.width = 925 }
        #expect(p.takeoff.order.lines.contains { $0.width == 925 })

        // Settle everything that stands in the way of a final order.
        p.acceptAll()
        p.setUp(\.rules.confirmed, true, "Confirm")
        for _ in 0..<40 {
            guard let i = p.takeoff.blocking(.order).first else { break }
            switch i.fix {
            case .accept: p.accept(i, in: p.takeoff)
            case .height: p.useUsualHeight(i, in: p.takeoff)
            case .size: p.chooseSize(i, in: p.takeoff, scheduled: true)
            case .look where !i.openings.isEmpty: for d in i.openings.map({ p.takeoff.locate($0).door }) { s.review(d, .accepted) }      // looked at, one by one
            default: if let f = i.finding { p.leave(f) } else { Issue.record("Nothing settles \(i.title)"); return }
            }
        }
        #expect(p.takeoff.blocking(.order).isEmpty, "\(p.takeoff.blocking(.order).map(\.title))")

        // Save, close, open again. Everything decided is still there.
        #expect(p.flush() && p.saving == .saved)
        let before = p.takeoff, u = try #require(p.url)
        p.close()
        #expect(p.project == nil)
        let q = ProjectModel()
        q.open(u)
        try await Self.ready(q)
        #expect(q.takeoff.order.lines == before.order.lines && q.takeoff.isFinal(.order))
        q.close()
    }

    @Test func everyDocumentIsWrittenAndCanBeRead() async throws {
        let p = try await Self.sample()
        p.setUp(\.rules.leafRate, Money.parse("420"), "Rate"); p.setUp(\.rules.frameRate, Money.parse("160"), "Rate"); p.setUp(\.rules.hingeRate, Money.parse("85"), "Rate")
        let t = p.takeoff
        for e in ProjectModel.Export.allCases {
            #expect(p.objection(e, t) == nil, "\(e.title)")
            let d = p.contents(of: e, from: t)
            switch e.ext {
            case "pdf":
                let pdf = try #require(PDFDocument(data: d), "\(e.title)"), words = pdf.string ?? ""
                #expect(pdf.pageCount > 0 && (e == .marked || words.uppercased().contains("DRAFT") == !t.isFinal(e.output)), "\(e.title)")
            case "xlsx": #expect(d.prefix(2) == Data("PK".utf8) && d.count > 4000)
            default: #expect(String(decoding: d, as: UTF8.self).contains("Tag") || d.count > 100)
            }
            #expect(p.fileName(e, t).contains("DRAFT") == !t.isFinal(e.output), "\(e.title)")
        }
        p.close()
    }

    @Test func measuringChangesEverySizeAndCanBeUndone() async throws {
        let p = try await Self.sample(), s = try #require(p.sheet), was = try #require(s.plan?.scale.millimetresPerUnit), o = try #require(s.openings.first { $0.door.kind == .single })
        let line = Segment(Point(100, 100), Point(300, 100))
        let measured = try #require(Scale.measured(from: line.a, to: line.b, millimetres: 200 * was * 1.1))
        s.setScale(measured, between: line)
        #expect(abs((s.openings.first { $0.id == o.id }?.drawnWidth ?? 0) / o.drawnWidth - 1.1) < 0.01)
        p.undo.undo()
        #expect(s.plan?.scale.millimetresPerUnit == was)
        #expect(Scale.measured(from: line.a, to: line.a, millimetres: 900) == nil && Typed.length("abc", 50...200_000) == nil && Typed.length("3'-0\"", 50...200_000).map { abs($0 - 914.4) < 0.1 } == true)
        p.close()
    }

    @Test func theSameDrawingIsOnePlan() throws {
        let shelf = PlanShelf(), a = try shelf.takeSample(), n = shelf.items.count
        #expect(try shelf.takeSample() == a && shelf.items.count == n)
        #expect(throws: (any Error).self) { try shelf.take(Data("hello".utf8), named: "") == a }
        #expect(throws: (any Error).self) { try shelf.take(Data(), named: "empty.pdf") }
    }

    @Test func aDamagedFileIsExplained() async throws {
        let shelf = PlanShelf(), p = ProjectModel(), u = try shelf.take(Data("%PDF-1.7 nonsense".utf8), named: "Damaged.pdf")
        p.open(u)
        #expect(p.problem != nil && p.project == nil)
        p.problem = nil
        if let i = shelf.items.first(where: { $0.url == u }) { shelf.remove(i) }
        #expect(!shelf.items.contains { $0.url == u })
    }

    /// Every hinge picture in the door panel has to show what pressing it would do.
    @Test func theHingePicturesTellTheTruth() async throws {
        let p = try await Self.sample(), s = try #require(p.sheet)
        for o in s.openings where o.door.kind == .single && o.hand != nil {
            s.swapHinge(o.id)
            #expect(s.openings.first { $0.id == o.id }?.hand == o.hand?.reversed)
            p.undo.undo(); s.openOtherWay(o.id)
            #expect(s.openings.first { $0.id == o.id }?.hand == o.hand?.reversed)
            p.undo.undo()
        }
        p.close()
    }

    /// SwiftUI sets the plan up before it is in a window. The doors have to come into sight all the same, without a touch.
    @Test func doorsShowOnAPlanThatWasJustOpened() async throws {
        let p = try await Self.sample(), s = try #require(p.sheet), scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let v = PlanSurface(frame: CGRect(x: 0, y: 0, width: 390, height: 600))
        v.scene.project = p; v.scene.calm = false; v.scene.paper = true; v.scene.openings = s.openings; v.scene.show(s); v.refresh()
        let w = UIWindow(windowScene: scene), c = UIViewController()
        w.frame = CGRect(x: -3000, y: 0, width: 390, height: 600); w.rootViewController = c; w.isHidden = false; c.view.addSubview(v)
        defer { w.isHidden = true; p.close() }
        for _ in 0..<80 where v.isRunning { try await Task.sleep(for: .milliseconds(100)) }
        #expect(!v.isRunning, "the movement comes to an end")
        let f = UIGraphicsImageRendererFormat(); f.scale = 1; f.opaque = true
        let i = try #require(UIGraphicsImageRenderer(bounds: v.bounds, format: f).image { v.layer.render(in: $0.cgContext) }.cgImage)
        let d = try #require(CGContext(data: nil, width: i.width, height: i.height, bitsPerComponent: 8, bytesPerRow: i.width * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        d.draw(i, in: CGRect(x: 0, y: 0, width: i.width, height: i.height))
        let px = d.data!.assumingMemoryBound(to: UInt8.self), red = (0..<i.width * i.height).count { px[$0 * 4] > 200 && px[$0 * 4 + 1] < 90 && px[$0 * 4 + 2] < 90 }
        #expect(red > 400, "only \(red) red points on the plan")
    }

    /// The new issue of three floors against the old one: every sheet is compared, and the order says what it comes to.
    @Test func aWholeSetIsCompared() async throws {
        let mine = Bundle(for: Here.self), p = ProjectModel(), shelf = PlanShelf()
        func file(_ n: String) throws -> URL { try #require(mine.url(forResource: "Three floors, issue \(n)", withExtension: "pdf")) }
        p.open(try shelf.take(try file("B"))); try await Self.ready(p); #expect(p.sheets.count == 3)
        p.mode = .compare; p.compare(with: try file("A"))
        for _ in 0..<400 where p.changes == nil { try await Task.sleep(for: .milliseconds(20)) }
        let c = try #require(p.changes)
        #expect(c.changes == 12 && c.sheets.count == 3 && c.sheets.allSatisfy { $0.comparison?.changes.count == 4 }, "\(c.sheets.map { $0.comparison?.changes.count ?? -1 })")
        // Three doors fewer in all, and three that are wider count as another line.
        #expect(p.orderChanges.reduce(0) { $0 + $1.after.quantity - $1.before.quantity } == -3, "\(p.orderChanges.map { $0.words(p.setup.hands) })")
        #expect(p.changesInWords.contains("What it does to the order") && p.changesInWords.contains("First Floor Plan"))
        // A change on another sheet brings that sheet to the front.
        let last = try #require(c.sheets.last), change = try #require(last.comparison?.changes.first)
        p.look(at: change, on: last, CanvasControl()); #expect(p.current == 2 && p.comparison?.changes.count == 4)
        p.close(); #expect(p.others.isEmpty && p.changes == nil)
    }
    private final class Here {}

    /// Every door can be reached by VoiceOver, and stays the same one while it is being read out.
    @Test func everyDoorCanBeHeard() async throws {
        let p = try await Self.sample(), s = try #require(p.sheet), v = PlanSurface(frame: CGRect(x: 0, y: 0, width: 390, height: 600))
        v.scene.project = p; v.scene.openings = s.openings; v.scene.show(s); v.layoutIfNeeded()
        weak var first: UIAccessibilityElement?
        autoreleasepool { first = v.accessibilityElements?.first as? UIAccessibilityElement }
        #expect(first != nil, "nobody holds on to the doors")
        let all = try #require(v.accessibilityElements as? [UIAccessibilityElement])
        #expect(all.count == s.openings.count && all.first === first && Set(all.compactMap(\.accessibilityIdentifier)).count == all.count)
        #expect(all.allSatisfy { ($0.accessibilityLabel ?? "").contains("millimetres wide") })
        p.close()
    }

    @Test func aPhotoIsStraightened() throws {
        // A white sheet with a black frame, seen from the side.
        let c = try #require(CGContext(data: nil, width: 800, height: 600, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        c.setFillColor(gray: 0.2, alpha: 1); c.fill(CGRect(x: 0, y: 0, width: 800, height: 600))
        let q = [CGPoint(x: 150, y: 520), CGPoint(x: 640, y: 480), CGPoint(x: 720, y: 90), CGPoint(x: 90, y: 60)]
        c.setFillColor(gray: 1, alpha: 1); c.addLines(between: q); c.closePath(); c.fillPath()
        let photo = try #require(c.makeImage()), corners = q.map { Point($0.x / 800, 1 - $0.y / 600) }
        let out = try #require(PhotoShape.straighten(photo, corners: corners))
        let d = try #require(CGContext(data: nil, width: out.width, height: out.height, bitsPerComponent: 8, bytesPerRow: out.width, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
        d.draw(out, in: CGRect(x: 0, y: 0, width: out.width, height: out.height))
        let p = d.data!.assumingMemoryBound(to: UInt8.self), w = out.width, h = out.height
        for (x, y) in [(6, 6), (w - 7, 6), (6, h - 7), (w - 7, h - 7), (w / 2, h / 2)] { #expect(p[y * w + x] > 240, "\(x), \(y) of \(w) by \(h) is \(p[y * w + x])") }
    }
}
