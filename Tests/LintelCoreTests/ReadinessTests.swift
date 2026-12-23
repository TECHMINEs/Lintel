import Foundation
import Testing
@testable import LintelCore

/// What may leave as final, and what has to say that it is a draft.
@Suite struct ReadinessTests {
    func needs(_ t: Takeoff) -> Set<Need> { Set(t.issues.compactMap(\.need)) }

    @Test func aCheckedOrderIsFinal() {
        let t = takeoff([opening(1, tag: "D1"), opening(2, tag: "D2", left: false)])
        for o in [Output.order, .labels, .cutting, .quantities] { #expect(t.isFinal(o), "\(o): \(t.blocking(o).map(\.title))") }
        #expect(!t.isFinal(.quotation) && t.isFinal(.review))
        #expect(t.draftReason(.order) == nil && t.status(.order) == "Ready")
    }

    @Test func whatNobodyLookedAtIsADraft() {
        let t = takeoff([opening(1, tag: "D1", accepted: false)])
        #expect(!t.isFinal(.order) && t.blocking(.order).map(\.need) == [.count] && t.order.quantity == 1)
        #expect(t.draftReason(.order)?.contains("hasn't been checked") == true)
    }

    /// Each gap holds up only the documents that depend on it.
    @Test func gapsHoldUpOnlyWhatDependsOnThem() {
        func held(_ t: Takeoff) -> Set<Output> { Set(Output.allCases.filter { !t.isFinal($0) }) }
        let all: Set<Output> = [.quantities, .quotation, .cutting, .labels, .order]
        #expect(held(takeoff([opening(1, tag: "D1", height: nil)])) == all)
        #expect(held(takeoff([opening(1, tag: "D1")], sure: false)) == all)
        // Workshop numbers matter to what is made, not to how many doors there are.
        #expect(held(takeoff([opening(1, tag: "D1")], setup: .ready { $0.rules.confirmed = false })) == [.quotation, .cutting, .labels, .order])
        // Too little timber stops the saw and nothing else.
        #expect(held(takeoff([opening(1, tag: "D1", height: 6000)])) == [.quotation, .cutting])
        // Doors that have no hand aren't missing one.
        #expect(held(takeoff([opening(1, tag: "D1", .double, width: 1500)])) == [.quotation])
        #expect(held(takeoff([opening(1, tag: "SD1", .sliding, width: 2400)])) == [.quotation])
    }

    @Test func theScaleMattersOnlyToMeasuredWidths() {
        let row = [ScheduleRow(tag: "D1", width: 900, height: 2100)]
        // The schedule gives the size, so a guessed scale holds nothing up, and it is still mentioned.
        let t = takeoff([opening(1, tag: "D1", width: 870)], schedule: row, sure: false)
        #expect(t.isFinal(.order) && t.issues.contains { $0.id == "scale|0" && $0.need == nil })
        var typed = opening(1, tag: "D1", width: 870)
        typed.decision.width = 900; typed.review = .accepted
        #expect(takeoff([typed], sure: false).isFinal(.order))
        let guess = takeoff([opening(1, tag: "D1", width: 870), opening(2, tag: "D7")], schedule: row, sure: false)
        #expect(guess.blocking(.order).first { $0.need == .width }?.openings == [2])
    }

    @Test func aFindingCanBeLeftAsItIsUntilItChanges() throws {
        let row = [ScheduleRow(tag: "D1", width: 900, height: 2100)]
        func plan(_ w: Double, _ s: Setup = .ready()) -> Takeoff { takeoff([opening(1, tag: "D1", width: w)], schedule: row, setup: s) }
        let t = plan(800), f = try #require(t.blocking(.order).first?.finding)
        #expect(f.kind == .sizeDiffersFromSchedule)
        var s = Setup.ready()
        s.settled = [Settled(f)]
        #expect(plan(800, s).isFinal(.order))
        // The drawing says something else now, so what was settled no longer covers it.
        #expect(!plan(750, s).isFinal(.order))
    }

    @Test func choosingASizeSettlesTheClash() {
        let row = [ScheduleRow(tag: "D2", width: 900, height: 2100)]
        var o = opening(1, tag: "D2", width: 800)
        #expect(!takeoff([o], schedule: row).isFinal(.order))
        o.decision.width = 800; o.review = .accepted
        let kept = takeoff([o], schedule: row)
        #expect(kept.isFinal(.order) && kept.order.lines[0].width == 800)
        #expect(kept.issues.contains { $0.finding?.weight == .note && $0.detail.contains("You set 800 mm") })
    }

    /// D2 is 870 on one sheet and 957 on another. The 87 mm stay in sight and nothing is averaged.
    @Test func oneTagAtTwoSizesOnTwoSheets() throws {
        let t = takeoff([opening(1, tag: "D2", width: 870)], [opening(1, tag: "D2", width: 957), opening(2, tag: "D2", width: 957)])
        let f = try #require(t.across.first)
        #expect(f.kind == .tagDiffersAcrossSheets && f.weight == .wrong && f.openings.count == 3)
        #expect(f.title == "D2 is 870 mm on Floor 1 and 957 mm on Floor 2")
        #expect(f.detail.contains("87 mm apart") && f.detail.contains("1 door on Floor 1") && f.detail.contains("2 doors on Floor 2"))
        #expect(!t.isFinal(.order) && t.openings.map(\.drawnWidth) == [870, 957, 957] && t.order.lines.count == 2)
        // A small difference between two hands is not a finding, and a sheet with a guessed scale proves nothing.
        #expect(takeoff([opening(1, tag: "D2", width: 890)], [opening(1, tag: "D2", width: 910)]).across.isEmpty)
        #expect(takeoff([opening(1, tag: "D2", width: 870)], [opening(1, tag: "D2", width: 957)], sure: false).across.isEmpty)
    }

    @Test func aScheduleOnOneSheetServesTheOthers() {
        let t = takeoff([opening(1, tag: "D1", height: nil)], [opening(1, tag: "D1", height: nil)], schedule: [ScheduleRow(tag: "D1", width: 900, height: 2040)])
        #expect(t.openings.allSatisfy { $0.height == 2040 } && t.order.lines.count == 1 && t.order.lines[0].quantity == 2)
    }

    @Test func aMissingPageKeepsTheSetADraft() {
        let good = Takeoff.Sheet(id: 0, name: "Ground", plan: plan([opening(1, tag: "D1")]))
        for state in [Takeoff.Sheet.State.waiting, .failed("The page is damaged.")] {
            let t = Takeoff(project: "Set", sheets: [good, .init(id: 1, name: "First", state: state, plan: nil)], setup: .ready())
            #expect(!t.isFinal(.order) && t.order.quantity == 1)
            #expect(t.issues.first?.title.hasPrefix("First") == true && t.issues.first?.sheet == 1)
        }
    }

    /// Four kinds of nothing, each with its own explanation.
    @Test func nothingIsExplained() {
        func why(_ p: Plan?, _ s: Takeoff.Sheet.State = .read) -> String { Takeoff(project: "", sheets: [.init(name: "Sheet 1", state: s, plan: p)]).emptiness }
        #expect(why(Plan(drawing: Drawing(), scale: Scale(millimetresPerUnit: 1, source: .unknown))) == "Sheet 1 is blank.")
        #expect(why(plan([])).contains("nothing on it looks like a door"))
        #expect(why(nil, .failed("It is locked.")) == "Sheet 1 couldn't be read. It is locked.")
        var o = opening(1)
        o.review = .rejected
        #expect(why(plan([o])) == "Every door found on Sheet 1 is left out.")
        #expect(takeoff([]).blocking(.order).contains { $0.id == "empty" })
    }

    @Test func impossibleWorkshopNumbersAreNamed() {
        func bad(_ change: (inout ShopRules) -> Void) -> [String] { var r = ShopRules(); change(&r); return r.problems }
        #expect(bad { _ in }.isEmpty)
        #expect(bad { $0.kerf = -1 } == ["The saw cut can't be less than zero."])
        #expect(bad { $0.rebate = 80 }.first?.contains("rebate (80 mm)") == true)
        #expect(bad { $0.gap = 15 }.first?.contains("wider than the rebate") == true)
        #expect(bad { $0.frameFace = 0 }.count == 1)
        let t = takeoff([opening(1, tag: "D1")], setup: .ready { $0.rules.frameFace = 400; $0.rules.rebate = 10 })
        #expect(t.blocking(.order).contains { $0.title.contains("would have a leaf 114 x") })
        #expect(t.setup.rules.frameFace == 400)          // what was typed is still there to be corrected
    }

    @Test func aDoorWithoutAHingeSideHoldsUpTheOrder() {
        var o = opening(1, tag: "D1")
        o.decision.leaves = []; o.review = .accepted
        let t = takeoff([o])
        #expect(t.blocking(.order).map(\.need) == [.hand] && t.isFinal(.cutting) && t.isFinal(.quantities))
    }

    @Test func seriousThingsComeFirst() {
        var lift = opening(9, .lift)
        lift.review = .pending
        let t = takeoff([opening(1, tag: "D1", height: nil, accepted: false), opening(2, tag: "D1", width: 700, confidence: 0.5, accepted: false), lift], setup: Setup())
        let order = t.issues.compactMap(\.need)
        #expect(order == order.sorted() && order.first == .count)
        #expect(t.issues.allSatisfy { !$0.title.isEmpty && !$0.detail.isEmpty && !$0.advice.isEmpty })
        // Everything that holds something up says what.
        #expect(t.issues.allSatisfy { ($0.need == nil) == $0.outputs.isEmpty })
    }
}

/// Corrections, and what becomes of them.
@Suite struct DecisionTests {
    @Test func whatWasReadIsNeverLost() {
        var o = Opening(door: door(1), tag: "D1", drawnWidth: 900, into: "Study")
        o.tag = "D2"; o.into = nil; o.decision.width = 950; o.make = "Teak"
        #expect(o.tag == "D2" && o.readTag == "D1" && o.into == nil && o.readInto == "Study" && o.width == 950 && o.drawnWidth == 900)
        o.decision = Decision()
        #expect(o.tag == "D1" && o.into == "Study" && o.width == 900 && o.make == nil)
        // Taking the tag away is a decision. Never having said anything isn't.
        o.tag = nil
        #expect(o.tag == nil && o.decision.tag == "")
    }

    @Test func theSourceOfEachSizeIsKnown() {
        let r = ShopRules()
        var o = Opening(door: door(1), tag: "D1", drawnWidth: 897)
        #expect(o.size(r) == OrderedSize(width: 900, widthFrom: .drawing, height: 2100, heightFrom: .usual))
        o.scaleIsSure = false
        #expect(o.size(r).widthFrom == .guess)
        o.scheduled = ScheduleRow(tag: "D1", width: 1000, height: 2040)
        #expect(o.size(r) == OrderedSize(width: 1000, widthFrom: .schedule, height: 2040, heightFrom: .schedule))
        o.decision.width = 910; o.decision.height = 2000
        #expect(o.size(r) == OrderedSize(width: 910, widthFrom: .typed, height: 2000, heightFrom: .typed))
    }

    /// Accepting a door covers what it was. A new width, hand, tag or type needs another look; a note doesn't.
    @Test func anAcceptanceCoversOnlyWhatWasSeen() {
        let o = opening(1, tag: "D1")
        #expect(o.isAccepted)
        func after(_ change: (inout Opening) -> Void) -> Opening { var x = o; change(&x); return x }
        for (what, x) in [("width", after { $0.drawnWidth = 870 }), ("tag", after { $0.decision.tag = "D9" }), ("height", after { $0.decision.height = 2400 }), ("hand", after { $0.read = door(1, left: false) }), ("type", after { $0.decision.kind = .sliding })] {
            #expect(!x.isAccepted && !x.lapse.isEmpty, "\(what)")
            #expect(takeoff([x]).blocking(.order).contains { $0.title.contains("changed since you accepted") } || what == "type", "\(what)")
        }
        #expect(after { $0.drawnWidth = 903 }.isAccepted && after { $0.decision.note = "Ask" }.isAccepted && after { $0.into = "Store" }.isAccepted)
        // Accepting again covers what it is now.
        var y = after { $0.drawnWidth = 870 }
        y.review = .accepted
        #expect(y.isAccepted)
    }

    @Test func leavingOutNeedsAReasonAndCanBeUndone() {
        var o = opening(1, tag: "D1")
        o.review = .rejected; o.decision.reason = "By others"
        let t = takeoff([o, opening(2, tag: "D1")])
        #expect(t.excluded.map(\.why) == [.rejected("By others")] && t.order.quantity == 1)
        o.review = .accepted; o.decision.reason = nil
        #expect(takeoff([o, opening(2, tag: "D1")]).order.quantity == 2)
    }

    @Test func doubtfulFindsStayOutUntilAccepted() {
        var o = opening(1, tag: "D1", confidence: 0.6, accepted: false)
        #expect(o.exclusion == .doubtful && takeoff([o]).order.quantity == 0)
        o.review = .accepted
        #expect(o.exclusion == nil && takeoff([o]).isFinal(.order))
    }

    @Test func typesCanBeCorrected() {
        let single = door(1, width: 1200)
        for k in Door.Kind.allCases {
            let l = single.leaves(as: k)
            #expect(l.count == (k == .single ? 1 : k == .double || k == .unequal ? 2 : 0), "\(k)")
            #expect(k == .sliding || k == .lift || abs(l.reduce(0) { $0 + $1.width } - 1200) < 1e-9)
            #expect(l.allSatisfy { $0.tip.y > $0.hinge.y }, "opens to the same side")
        }
        #expect(door(1, .double, width: 1200).leaves(as: .double).count == 2)
    }

    /// An order for one floor of six looks as complete as one for all of them.
    @Test func anOrderSaysWhenOtherSheetsAreLeftAside() {
        let floor = [opening(1, tag: "D1")], sheets = [Takeoff.Sheet(id: 0, name: "Ground", plan: plan(floor))]
        let open = Takeoff(project: "T", sheets: sheets, setup: .ready(), uncovered: ["First Floor", "Second Floor"]), chosen = Takeoff(project: "T", sheets: sheets, setup: .ready())
        #expect(!open.isFinal(.order) && open.blocking(.order).map(\.fix) == [.sheets] && open.blocking(.order)[0].detail.contains("First Floor") && chosen.isFinal(.order))
    }

    /// Text recognition that doesn't answer leaves out tags, sizes and the schedule. An order made without them looks complete and isn't.
    @Test func wordsThatCouldNotBeReadHoldUpTheOrder() throws {
        let image = KnownPlan.first.image(pixelsPerMetre: 160)
        let d = try ImageReader.$pretendRecognitionFails.withValue(true) { try ImageReader.read(image) }
        #expect(d.texts.isEmpty && d.wordsAreMissing)
        let t = Takeoff(project: "T", sheets: [.init(name: "Ground", plan: Plan.read(d, scale: Scale(millimetresPerUnit: 6.25, source: .manual)))])
        #expect(t.blocking(.order).contains { $0.title.contains("couldn't be read") && $0.fix == .readSheet } && !t.isFinal(.quantities))
        // A picture that simply has no words on it is no such case.
        #expect(try !ImageReader.read(image, words: false).wordsAreMissing)
    }

    /// What the tape says is kept beside the drawn size. Where they differ, nothing is final until somebody has chosen.
    @Test func whatWasMeasuredOnSiteHoldsUpADoorThatWouldNotFit() throws {
        var p = Plan.read(try SVGReader.read(KnownPlan.first.svg), scale: Scale(millimetresPerUnit: 1, source: .manual))
        for i in p.openings.indices { p.openings[i].review = .accepted; p.openings[i].decision.height = 2100 }
        func site() -> [LintelCore.Issue] { Takeoff(project: "T", sheets: [.init(name: "G", plan: p)]).issues.filter { $0.fix == .site } }
        let ordered = p.openings[0].size(ShopRules()).width
        p.openings[0].decision.site = SiteSize(width: ordered + 4)
        #expect(site().isEmpty, "four millimetres are plaster")
        p.openings[0].decision.site = SiteSize(width: ordered - 20, height: 2100)
        let i = try #require(site().first)
        #expect(site().count == 1 && i.need == .width && i.outputs.contains(.order) && i.detail.contains("\(Int(ordered) - 20) mm wide on site"))
        #expect(p.openings[0].size(ShopRules()).width == ordered, "measuring changes nothing by itself")
        p.openings[0].decision.site?.isOverruled = true
        #expect(site().isEmpty)
        let back = try JSONDecoder().decode(Decision.self, from: JSONEncoder().encode(p.openings[0].decision))
        #expect(back.site?.width == ordered - 20 && back.site?.isOverruled == true)
    }
}
