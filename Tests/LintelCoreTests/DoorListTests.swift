import Foundation
import PDFKit
import Testing
@testable import LintelCore

/// Lists of sizes as people write them in messages, and what an order made of one has to be.
@Suite struct DoorListTests {
    private func only(_ s: String) throws -> DoorList.Line { let l = DoorList(s); return try #require(l.lines.first, "\(s): \(l.unread) \(l.headings)") }
    private static func ft(_ feet: Double, _ inches: Double = 0) -> Double { (feet * 12 + inches) * 25.4 }

    /// Line, width, height, how many, left, right.
    @Test(arguments: [
        ("D1 - 3'-6\" x 7'-0\" - 5 nos", ft(3, 6), ft(7), 5, 0, 0),
        ("D1 1050x2100 5 LH", 1050, 2100, 5, 5, 0),
        ("3x7 4 pcs flush, left", ft(3), ft(7), 4, 4, 0),
        ("Main door 42x84 1no teak", ft(0, 42), ft(0, 84), 1, 0, 0),
        ("D2 900 X 2100 = 10 (6L 4R)", 900, 2100, 10, 6, 4),
        ("2'6\"x7' - 12 nos waterproof (bath)", ft(2, 6), ft(7), 12, 0, 0),
        ("30\"x80\" 5", ft(0, 30), ft(0, 80), 5, 0, 0),
        ("1) 36 x 81 - 10", ft(0, 36), ft(0, 81), 10, 0, 0),
        ("D3\t750\t2100\t6\tRH\tFlush laminate", 750, 2100, 6, 0, 6),
        ("90x210 3", 900, 2100, 3, 0, 0),
        ("0.9 x 2.1 m 3 nos", 900, 2100, 3, 0, 0),
        ("D4, 900mm x 2100mm, qty: 3, left hand", 900, 2100, 3, 3, 0),
        ("4 nos 900x2100 right", 900, 2100, 4, 0, 4),
        ("D5 900*2100-2", 900, 2100, 2, 0, 0),
        ("door 2 ft 6 in x 6 ft 9 in, 3 nos", ft(2, 6), ft(6, 9), 3, 0, 0),
        ("32½ x 80¼ 2nos", ft(0, 32.5), ft(0, 80.25), 2, 0, 0),
        ("Size 900 by 2100, 3 doors", 900, 2100, 3, 0, 0),
        ("• 3’ x 7’ – 8 nos.", ft(3), ft(7), 8, 0, 0),
        ("900x2100x35 6 nos", 900, 2100, 6, 0, 0),
        ("3'x7' 5 nos @ 3200", ft(3), ft(7), 5, 0, 0),
        ("D7 1,050 x 2,100 2 nos", 1050, 2100, 2, 0, 0),
        ("900x2100", 900, 2100, 1, 0, 0),
        ("D8 3 x 7 left 3, right 2", ft(3), ft(7), 5, 3, 2),
        ("3'-6 x 7'-0 - 5", ft(3, 6), ft(7), 5, 0, 0),
        ("3' 6 x 7' 0 5 nos", ft(3, 6), ft(7), 5, 0, 0),
        ("3'x7'-2 nos", ft(3), ft(7), 2, 0, 0),
        ("900x2100 left 5 nos", 900, 2100, 5, 5, 0),
        ("12 nos 2'-9\" X 6'-9\" 30mm commercial flush RH", ft(2, 9), ft(6, 9), 12, 0, 12),
    ] as [(String, Double, Double, Int, Int, Int)])
    func aLineIsRead(_ s: String, _ w: Double, _ h: Double, _ n: Int, _ left: Int, _ right: Int) throws {
        let l = try only(s)
        #expect(abs(l.width - w) < 0.6 && abs(l.height - h) < 0.6, "\(l.width) x \(l.height)")
        #expect(l.quantity == n && l.left == left && l.right == right, "\(l.quantity), \(l.left) left, \(l.right) right")
        #expect(l.question == nil, "\(l.question?.text ?? "")")
    }

    @Test func whatADoorIsLikeIsKept() throws {
        #expect(try only("D1 900x2100 4 nos teak veneer").make == "Teak veneer")
        #expect(try only("SD1 2400x2400 sliding aluminium 2 nos").kind == .sliding)
        let glazed = try only("double door 1500 x 2100 2nos glazed"), pairs = try only("1500x2100 2 pairs")
        #expect(glazed.kind == .double && glazed.make == "Glazed")
        #expect(pairs.kind == .double && pairs.quantity == 2)
        #expect(try only("2'6\"x7' 12 nos waterproof (bath)").into == "Bath")
        #expect(try only("900x2100x35 6 nos").make == "35 mm thick")
        #expect(try only("d-1 900x2100 6").tag == "D-1")
    }

    /// Nothing that could mean two things is guessed.
    @Test func doubtsAreAskedAbout() throws {
        let point = try only("3.6 x 7 - 4 nos"), a = try #require(point.question)
        #expect(a.answers.count == 2 && a.answers[0].title.hasPrefix("3'-6\"") && a.answers[1].title.hasPrefix("3'-7"))
        let first = try only(a.answers[0].line), second = try only(a.answers[1].line)
        #expect(abs(first.width - Self.ft(3, 6)) < 0.6 && abs(second.width - Self.ft(3.6)) < 0.6)
        #expect(try only("3.10 x 7 4 nos").question?.answers.first?.title.hasPrefix("3'-10\"") == true)
        #expect(try only("3'x7'-2").question?.text == "Is that 7'-2\" high, or 2 doors?")
        #expect(try only("2.75 x 7 4 nos").question == nil, "there is no 75th inch")
        #expect(try only("7' x 3' 2 nos").question?.text == "Is it 914 wide and 2134 high?")
        #expect(try only("36 x 7 2 nos").question != nil)
        #expect(try only("300 x 600 2 nos").question != nil)
        #expect(try only("D1 900x2100 5 nos 3L 1R").question?.text == "Only 4 of 5 doors have a hand.")
        #expect(try only("D1 900x2100 3 nos 3L 1R").question?.text == "4 doors have a hand, and the line says 3.")
        #expect(try only("D1 900x2100 3200").question?.text == "Are there really 3200 of these?")
        // An answer settles the matter for good.
        for s in ["3.6 x 7 - 4 nos", "3'x7'-2", "7' x 3' 2 nos", "36 x 7 2 nos", "300 x 600 2 nos", "D1 900x2100 5 nos 3L 1R", "D1 900x2100 3 nos 3L 1R", "D1 900x2100 3200", "D1 900 x 2100 2 nos type 7"] {
            let l = DoorList(s)
            for answer in try #require(l.lines[0].question, "\(s)").answers { let now = l.replacing(0, with: answer.line); #expect(now.lines.count == 1 && now.lines[0].question == nil, "\(s) -> \(answer.line): \(now.lines.first?.question?.text ?? "unread")") }
        }
    }

    @Test func leftMeansNothingUntilSomebodySays() throws {
        let l = DoorList("D1 900x2100 3 nos 2L 1R")
        #expect(l.usesLeftAndRight && l.left == nil && l.open == ["Say which door the list calls left."])
        for (c, first) in [(Closing.clockwise, Closing.clockwise), (.anticlockwise, .anticlockwise)] {
            let p = try Plan.read(l.calling(left: c).drawing())
            #expect(p.openings.filter { $0.hand == first }.count == 2 && p.openings.filter { $0.hand == first.reversed }.count == 1)
        }
        // Made all the same, such an order has no hands and can't be final.
        let t = Takeoff(project: "T", sheets: [.init(name: "List", plan: Plan.read(try l.drawing()))], setup: .ready())
        #expect(t.blocking(.order).map(\.need) == [.hand] && t.openings.allSatisfy { $0.hand == nil })
    }

    @Test func titlesTotalsAndNoiseAreToldApart() {
        let l = DoorList("Doors for Example Homes\nFirst floor\nD1 900x2100 5\nD2 750x2100 3\n\nTotal 9 nos\nplease send by 5pm to 12 Example Road")
        #expect(l.lines.count == 2 && l.headings.count == 2 && l.statedTotal == 9 && l.unread.count == 1)
        #expect(l.open.contains("The list says 9 in all, and its lines come to 8.") && l.open.contains("One line wasn't understood."))
        #expect(DoorList("").open == ["There is no size on this list yet."] && DoorList("hello").open.count == 1)
    }

    /// From a message to a final order, through a saved file, without a drawing.
    @Test func aListBecomesAFinalOrder() throws {
        let list = DoorList("""
        D1 1050x2100 1 no left teak main door
        D2 900x2100 4 nos 3R 1L flush veneer
        D3 2'-6" x 7'-0" 2 nos left waterproof (toilet)
        D4 1200x2100 double 1 no glazed
        SD1 2400x2400 sliding 1
        """).calling(left: .anticlockwise)
        #expect(list.open.isEmpty, "\(list.open)")
        let again = DoorList(list.settled)
        #expect(again.open.isEmpty && again.quantity == 9 && again.lines.map(\.quantity) == list.lines.map(\.quantity) && again.left == .anticlockwise, "\(list.settled)")
        let d = try DrawingFile.read(Data(list.settled.utf8), fileExtension: "doorlist"), plan = Plan.read(d)
        let t = Takeoff(project: "List", sheets: [.init(name: "List", plan: plan)], setup: .ready())
        #expect(t.isFinal(.order) && t.isFinal(.cutting), "\(t.issues.map(\.title))")
        #expect(t.order.quantity == 9 && t.order.lines.map { "\($0.tag ?? "") \(Int($0.width))x\(Int($0.height)) \($0.clockwise)/\($0.anticlockwise)" } == ["D1 1050x2100 0/1", "D2 900x2100 3/1", "D3 762x2134 0/2", "D4 1200x2100 0/0", "SD1 2400x2400 0/0"], "\(t.order.lines.map { "\($0.tag ?? "") \(Int($0.width))x\(Int($0.height)) \($0.clockwise)/\($0.anticlockwise)" })")
        #expect(plan.openings.allSatisfy { $0.size(t.setup.rules).widthFrom == .list && $0.isAccepted })
        // No two doors of the picture touch, and nothing on it is a mistake of the drawing.
        for (i, a) in plan.openings.enumerated() { for b in plan.openings[(i + 1)...] { #expect(!a.door.bounds.intersects(b.door.bounds), "\(a.id) and \(b.id)") } }
        #expect(t.issues.allSatisfy { $0.finding == nil }, "\(t.issues.map(\.title))")
    }

    @Test func handsCanWaitForTheSite() throws {
        let l = DoorList("900x2100 3 nos"), t = { (l: DoorList) in Takeoff(project: "T", sheets: [.init(name: "List", plan: Plan.read(try! l.drawing()))], setup: .ready()) }
        #expect(!t(l).isFinal(.order) && t(l.leavingHands(true)).isFinal(.order) && !t(l.leavingHands(true).leavingHands(false)).isFinal(.order))
    }

    /// Three to the left, one to the right and six nobody has decided on: none of the ten may get lost on the way to the paper.
    @Test func knownHandsAreNeverLostAmongUnknownOnes() throws {
        let list = DoorList("D2 900x2100 10 nos 3L 1R (checked)").calling(left: .clockwise)
        let t = Takeoff(project: "T", sheets: [.init(name: "List", plan: Plan.read(try list.leavingHands(true).drawing()))], setup: .ready()), l = try #require(t.order.lines.first)
        #expect(l.clockwise == 3 && l.anticlockwise == 1 && l.withoutHand == "6 hung on site" && t.isFinal(.order))
        let open = Takeoff(project: "T", sheets: [.init(name: "List", plan: Plan.read(try list.drawing()))], setup: .ready())
        #expect(open.order.lines[0].withoutHand == "6 without a hand" && !open.isFinal(.order))
        let page = try #require(PDFDocument(data: OrderSheet.pdf(t))?.string)
        #expect(page.contains("6 hung on site"), "\(page.prefix(600))")
    }

    // MARK: - A list that changes

    private static func plan(_ text: String) throws -> Plan { Plan.read(try DoorList(text).drawing()) }
    private static func carry(_ was: Plan, _ to: String) throws -> (plan: Plan, lost: [DoorRecord]) {
        var r = SheetRecord(id: 0)
        r.take(was)
        let new = try plan(to)
        return r.carried(from: was, to: new).apply(to: new)
    }

    /// One line more, and one line fewer: what was measured in the building stays with its door, under the same number.
    @Test func workOnADoorStaysWhenTheListChanges() throws {
        var was = try Self.plan("# left = clockwise\nD1 1050x2100 1 no left\nD2 900x2100 4 nos 3L 1R\nD3 750x2100 2 nos right")
        was.openings[2].decision.site = SiteSize(width: 912, height: 2095); was.openings[2].decision.note = "Tight corner"   // D2, the second
        was.openings[5].decision.site = SiteSize(width: 741)                                                                // D3, the first
        var (p, lost) = try Self.carry(was, "# left = clockwise\nSD1 2400x2400 sliding 1\nD1 1050x2100 1 no left\nD2 900x2100 5 nos 3L 2R\nD3 750x2100 2 nos right")
        #expect(lost.isEmpty && p.openings.count == 9 && Set(p.openings.map(\.id)).count == 9)
        let d = try #require(p.openings.first { $0.id == 3 })
        #expect(d.tag == "D2" && d.hand == .clockwise && d.decision.site?.width == 912 && d.decision.note == "Tight corner" && d.isAccepted)
        #expect(p.openings.first { $0.id == 6 }?.decision.site?.width == 741 && p.openings.filter { $0.decision.site != nil }.count == 2 && p.openings.allSatisfy(\.isAccepted))
        #expect(p.openings.first { $0.tag == "SD1" }?.id == 8)
        // Two of the D2 go. The one that was measured isn't among them.
        (p, lost) = try Self.carry(was, "# left = clockwise\nD1 1050x2100 1 no left\nD2 900x2100 2 nos 1L 1R\nD3 750x2100 2 nos right")
        #expect(lost.isEmpty && p.openings.count == 5 && p.openings.first { $0.id == 3 }?.decision.site?.width == 912)
    }

    /// Another size on the list doesn't change the hole in the wall. The new size stands, and what was measured there is still known.
    @Test func aNewSizeKeepsWhatWasMeasured() throws {
        var was = try Self.plan("# left = clockwise\nD2 900x2100 2 nos left")
        was.openings[0].decision.site = SiteSize(width: 955, height: 2100); was.openings[1].decision.width = 910
        let (p, lost) = try Self.carry(was, "# left = clockwise\nD2 950x2100 2 nos right")
        #expect(p.openings.map { $0.width } == [950, 950] && p.openings.allSatisfy { $0.hand == .anticlockwise && $0.isAccepted } && p.openings[0].decision.site?.width == 955 && p.openings[1].decision.width == nil && lost.isEmpty)
        let t = Takeoff(project: "T", sheets: [.init(name: "List", plan: p)], setup: .ready())
        #expect(t.isFinal(.order), "\(t.issues.map(\.title))")
    }

    /// A door that was left out goes first when there is one fewer, or the order would be a door short.
    @Test func aRejectedDoorGoesFirst() throws {
        var was = try Self.plan("D3 750x2100 4 nos clockwise")
        was.openings[1].review = .rejected
        #expect(try Self.carry(was, "D3 750x2100 3 nos clockwise").plan.openings.filter(\.isOrdered).count == 3)
        #expect(try Self.carry(was, "D3 750x2100 4 nos clockwise\nD4 800x2100 1 no clockwise").plan.openings.filter(\.isOrdered).count == 4)
    }

    /// Work on a door that is taken off the list isn't dropped without a word.
    @Test func workOnADoorThatIsGoneIsReported() throws {
        var was = try Self.plan("# left = clockwise\nD1 1050x2100 1 no left\nD3 750x2100 1 no right")
        was.openings[1].decision.site = SiteSize(width: 741, height: 2080)
        let (p, lost) = try Self.carry(was, "# left = clockwise\nD1 1050x2100 1 no left")
        #expect(lost.map(\.number) == [2] && p.openings.count == 1)
        let t = Takeoff(project: "T", sheets: [.init(name: "List", plan: p, lost: lost)], setup: .ready()), i = try #require(t.issues.first { $0.fix == .lost })
        #expect(!t.isFinal(.order) && i.sentence.contains("isn't on the list any more") && i.detail.contains("741 x 2080 mm in the building"), "\(i.sentence)")
        #expect(Takeoff(project: "T", sheets: [.init(name: "List", plan: p)], setup: .ready()).isFinal(.order))
        // A plain door that is taken off was taken off on purpose.
        #expect(try Self.carry(was, "D3 750x2100 1 no anticlockwise").lost.isEmpty)
    }

    /// A hand that was turned round on the plan stays turned, wherever the door is drawn now.
    @Test func aCorrectionMovesWithItsDoor() throws {
        var was = try Self.plan("D3 750x2100 2 nos clockwise")
        // The same leaf, hung on the other jamb.
        was.openings[1].decision.leaves = was.openings[1].read.leaves.map { l in Leaf(hinge: l.latch, latch: l.hinge, tip: l.latch + (l.tip - l.hinge)) }
        #expect(was.openings.map(\.hand) == [.clockwise, .anticlockwise])
        let p = try Self.carry(was, "D9 1200x2100 double 9 nos\nD3 750x2100 2 nos clockwise").plan, mine = p.openings.filter { $0.tag == "D3" }
        #expect(mine.map(\.hand) == [.clockwise, .anticlockwise])
        for o in mine { #expect(o.door.leaves.allSatisfy { o.door.opening.midpoint.distance(to: $0.hinge) < 400 }) }
    }

    @Test func aMistakenNumberDoesNotFillTheMemory() { #expect(throws: ImportError.self) { try DoorList("900x2100 99999 nos (checked)").drawing() } }

    /// Whatever is typed, reading it ends and never crashes.
    @Test func anythingCanBeTyped() {
        var g = SystemRandomNumberGenerator()
        let bits = ["D1", "900", "x", "2100", "3'", "6\"", "½", "nos", "L", "R", "left", "-", "=", "(", ")", "@", "₹", "\t", ",", ".", "1/2", "mm", "ft", "total", "#", "# left =", "नोट", "🚪", "3.6", "*", "\n", "  "]
        for _ in 0..<4000 { let s = (0..<Int.random(in: 1...14, using: &g)).map { _ in bits.randomElement(using: &g)! }.joined(separator: Bool.random(using: &g) ? " " : ""); let l = DoorList(s); _ = l.open; _ = DoorList(l.settled).open; if l.quantity < 200 { _ = try? l.drawing() } }
    }
}
