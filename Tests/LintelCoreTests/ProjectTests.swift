import Foundation
import Testing
@testable import LintelCore

/// A person's decisions are the one thing Lintel can't work out again, so losing them is the worst it could do.
@Suite struct ProjectTests {
    static func plan(_ shift: Point = .zero) -> Plan {
        LintelCoreTests.plan((1...4).map { opening($0, tag: "D1", width: 900, height: nil, at: Point(Double($0) * 1400, 0) + shift, into: "Room \($0)", accepted: false) }, schedule: [ScheduleRow(tag: "D1", width: 900, height: 2100)])
    }

    static func decided() -> Plan {
        var p = plan()
        p.openings[0].decision.width = 950; p.openings[0].review = .accepted
        p.openings[1].decision.leaves = [Leaf(hinge: Point(3700, 0), latch: Point(2800, 0), tip: Point(3700, 900))]
        p.openings[1].tag = "D9"; p.openings[1].decision.note = "Ask the client"
        p.openings[2].review = .rejected; p.openings[2].decision.reason = "By others"
        p.openings[3].into = "Store"; p.openings[3].tag = nil; p.openings[3].decision.height = 0
        p.link()
        return p
    }

    static func project() -> Project {
        var p = Project(name: "Flat", source: .init(name: "flat.pdf", data: Data("drawing".utf8), pages: 1)), r = SheetRecord(id: 0)
        r.take(decided()); r.copies = 6; r.name = "Typical floor"; r.millimetresPerUnit = 17.5
        p.sheets = [r]
        p.setup = .ready { $0.prices = [LinePrice(line: "a", supplier: "S", price: rs("12650.05")), LinePrice(line: "b", isFree: true)]; $0.rules.leafRate = rs("413.37"); $0.terms.discount = Decimal(string: "2.5")!; $0.terms.gst = 18 }
        p.wholeSet = true
        return p
    }

    @Test func everythingSurvivesTheFile() throws {
        let p = Self.project(), back = try ProjectFile.decode(ProjectFile.encode(p, by: "test"))
        #expect(back.sheets == p.sheets && back.setup == p.setup && back.id == p.id && back.wholeSet && back.source == p.source)
        #expect(back.sheets[0].scale?.source == .manual && back.sheets[0].copies == 6)
        // Laid over a fresh reading, the plan is what it was.
        let (again, lost) = back.sheets[0].apply(to: Self.plan())
        #expect(lost.isEmpty && again.openings == Self.decided().openings)
        #expect(again.openings[3].decision.height == 0 && again.openings[2].decision.height == nil)      // zero, and never set
        #expect(again.openings[3].tag == nil && again.openings[3].readTag == "D1")
    }

    @Test func savingTwiceGivesTheSameFile() throws {
        let p = Self.project()
        #expect(try ProjectFile.encode(p) == ProjectFile.encode(p))
    }

    /// Doors come back in another order, one moved a little, one is gone and one is new.
    @Test func decisionsGoToTheRightDoors() throws {
        var r = SheetRecord(id: 0)
        r.take(Self.decided())
        var fresh = Self.plan(Point(20, 5))
        fresh.openings = [fresh.openings[3], fresh.openings[1], fresh.openings[0]]                       // 3 wasn't found
        fresh.openings.append(opening(4, tag: "D1", width: 900, height: nil, at: Point(9000, 0), accepted: false))
        for i in fresh.openings.indices { fresh.openings[i].read.id = i + 1 }                             // numbered afresh
        let (p, lost) = r.apply(to: fresh)
        #expect(p.openings.map(\.id) == [4, 2, 1, 5], "numbers stay with their doors, and a new door gets a new one")
        #expect(p.openings[2].decision.width == 950 && p.openings[1].tag == "D9" && p.openings[0].into == "Store" && p.openings[3].decision.isEmpty)
        #expect(lost.map(\.number) == [3] && lost[0].decision?.reason == "By others")
        // The lost one is kept, and returns with its door.
        var next = SheetRecord(id: 0)
        next.take(p, lost: lost)
        let whole = next.apply(to: Self.plan())
        #expect(whole.lost.isEmpty && whole.plan.openings.first { $0.id == 3 }?.review == .rejected)
    }

    @Test func anAddedDoorIsKeptWhole() {
        var p = Self.plan()
        var o = Opening(door: door(5, width: 800, at: Point(9000, 0)), drawnWidth: 800)
        o.addedByHand = true; o.tag = "D7"; o.review = .accepted
        p.openings.append(o); p.link()
        var r = SheetRecord(id: 0)
        r.take(p)
        let back = r.apply(to: Self.plan()).plan
        #expect(back.openings.count == 5 && back.openings[4].tag == "D7" && back.openings[4].addedByHand && back.openings[4].isAccepted && back.openings[4].id == 5)
        // With another scale it is measured again, like every other door.
        var twice = Self.plan()
        twice.scale = Scale(millimetresPerUnit: 2, source: .manual)
        #expect(r.apply(to: twice).plan.openings[4].drawnWidth == 1600)
    }

    // MARK: - Files from other versions

    /// Exactly what Lintel 1.0 wrote.
    static let old = Data(#"{"0":{"millimetresPerUnit":17.638888888888889,"marks":[{"at":{"x":1850,"y":0},"review":"accepted","tag":"D1","tagChanged":true,"height":2100,"hand":{"hinge":{"x":1400,"y":0},"latch":{"x":2300,"y":0},"tip":{"x":1400,"y":900}}},{"at":{"x":3250,"y":0},"review":"pending","tag":"D9","tagChanged":true,"width":950,"height":2040},{"at":{"x":4650,"y":0},"review":"rejected","tag":"D1","tagChanged":true,"height":2100},{"at":{"x":9450,"y":0},"review":"accepted","tag":"D5","tagChanged":true,"added":{"door":{"id":5,"kind":"single","leaves":[{"hinge":{"x":9000,"y":0},"latch":{"x":9900,"y":0},"tip":{"x":9000,"y":900}}],"opening":{"a":{"x":9000,"y":0},"b":{"x":9900,"y":0}},"confidence":1,"evidence":[],"sources":[],"doubleAction":false},"tag":"D5","tagHeight":0,"drawnWidth":900,"height":2100,"review":"accepted","addedByHand":true}}]}}"#.utf8)

    @Test func whatVersionOneSavedStillOpens() throws {
        let r = try #require(try ProjectFile.decodeOld(Self.old).first)
        #expect(r.scale?.source == .manual)
        var (p, lost) = r.apply(to: Self.plan())
        ProjectFile.settle(&p)
        #expect(lost.isEmpty && p.openings.count == 5)
        #expect(p.openings[0].isAccepted && p.openings[0].decision.tag == nil && p.openings[0].decision.height == nil && p.openings[0].decision.leaves == nil, "what agrees with the drawing isn't a correction")
        #expect(p.openings[1].tag == "D9" && p.openings[1].decision.width == 950 && p.openings[1].decision.height == 2040)
        #expect(p.openings[2].review == .rejected && p.openings[3].decision.isEmpty)
        #expect(p.openings[4].addedByHand && p.openings[4].tag == "D5" && p.openings[4].isAccepted)
        #expect(throws: ProjectError.damaged) { try ProjectFile.decodeOld(Data("{}[".utf8)) }
    }

    @Test func aNewerFileIsLeftAlone() throws {
        let d = Data(#"{"lintel":99,"by":"4.0","project":{"unheard":"of"}}"#.utf8)
        #expect(throws: ProjectError.newer(by: "4.0")) { try ProjectFile.decode(d) }
        for bad in ["", "{}", "[]", "null", "%PDF-1.7", #"{"lintel":2,"by":"","project":{}}"#] { #expect(throws: ProjectError.damaged, "\(bad)") { try ProjectFile.decode(Data(bad.utf8)) } }
    }

    /// Fields added since are filled in, and odd ones can't do harm.
    @Test func missingFieldsGetUsualValues() throws {
        let d = Data(#"{"lintel":2,"by":"","project":{"id":"7B1C2C52-6E0B-4C59-8B0D-111111111111","name":"Old","source":{"name":"a.pdf","fingerprint":"ff","pages":1},"sheets":[{"id":0,"copies":-4,"millimetresPerUnit":-1,"doors":[{"number":1,"at":{"x":1,"y":2},"span":3,"decision":{"note":"hi"}}]}]}}"#.utf8)
        let p = try ProjectFile.decode(d)
        #expect(p.setup == Setup() && p.sheets[0].copies == 1 && p.sheets[0].scale == nil && p.sheets[0].doors[0].decision?.note == "hi" && p.issued.isEmpty)
    }

    /// Rates used to be plain numbers, with zero for "not set".
    @Test func oldRatesBecomeMoney() throws {
        func rules(_ s: String) throws -> ShopRules { try JSONDecoder().decode(ShopRules.self, from: Data(s.utf8)) }
        let a = try rules(#"{"frameFace":70,"leafRate":0,"frameRate":0,"hingeRate":0,"stock":[2440]}"#)
        #expect(a.frameFace == 70 && a.leafRate == nil && a.stock == [2440] && !a.confirmed)
        let b = try rules(#"{"leafRate":420.5,"frameRate":0,"hingeRate":90}"#)
        #expect(b.leafRate == rs("420.50") && b.frameRate == .zero && b.hingeRate == rs("90"))
        #expect(try rules(String(decoding: JSONEncoder().encode(b), as: UTF8.self)) == b)
        let t = try JSONDecoder().decode(QuoteTerms.self, from: Data(#"{"firm":"F","address":"","gstin":"","client":"","number":"","gst":18,"validDays":30,"notes":"n"}"#.utf8))
        #expect(t.gst == 18 && t.validDays == 30 && t.discount == 0 && !t.gstConfirmed)
    }

    @Test func aCopyIsAProjectOfItsOwn() {
        var p = Self.project()
        p.setup.terms.number = "12"
        let c = p.duplicate(named: "Flat, copy")
        #expect(c.id != p.id && c.name == "Flat, copy" && c.sheets == p.sheets && c.setup.terms.number.isEmpty && c.issued.isEmpty)
    }
}

/// A disk that fails at a chosen step, and stays failed, as when the power goes.
private final class FailingDisk: FileAccess, @unchecked Sendable {
    let disk = Disk()
    var stepsLeft: Int
    /// Leaves half a file behind when a write is cut short.
    let half: Bool
    init(after n: Int, half: Bool = false) { stepsLeft = n; self.half = half }
    private func step() throws { if stepsLeft <= 0 { throw CocoaError(.fileWriteOutOfSpace) }; stepsLeft -= 1 }
    func read(_ u: URL) throws -> Data { try disk.read(u) }
    func exists(_ u: URL) -> Bool { disk.exists(u) }
    func write(_ d: Data, to u: URL) throws { do { try step() } catch { if half { try? disk.write(d.prefix(d.count / 2), to: u) }; throw error }; try disk.write(d, to: u) }
    func replace(_ u: URL, with new: URL) throws { try step(); try disk.replace(u, with: new) }
    func copy(_ u: URL, to v: URL) throws { try step(); try disk.copy(u, to: v) }
    func remove(_ u: URL) { if stepsLeft > 0 || !half { disk.remove(u) } }
    func makeFolder(_ u: URL) throws { try step(); try disk.makeFolder(u) }
}

@Suite struct ProjectStoreTests {
    /// Cuts the power at every step of a save in turn. What is on the disk is always one whole version or the other.
    @Test(arguments: [false, true]) func aSaveCutShortLosesNothing(half: Bool) throws {
        try inFolder { folder in
            let u = folder.appendingPathComponent("a.lintel"), backup = folder.appendingPathComponent("back/a.lintel"), real = ProjectStore()
            var old = ProjectTests.project(), new = old
            old.name = "Before"; new.name = "After"
            var finished = 0
            for n in 0..<12 {
                try? FileManager.default.removeItem(at: folder)
                let stamp = try real.save(old, to: u)
                let done = (try? ProjectStore(files: FailingDisk(after: n, half: half)).save(new, to: u, over: stamp, backup: backup)) != nil
                let found = try real.load(u).project
                #expect(found.name == (done ? "After" : "Before"), "step \(n)")
                if FileManager.default.fileExists(atPath: backup.path) { #expect(try real.load(backup).project.name == "Before") }
                if done { finished += 1 }
            }
            #expect(finished > 0 && finished < 12, "some of these must fail and some succeed")
        }
    }

    @Test func failuresAreReportedAndCanBeTriedAgain() throws {
        try inFolder { folder in
            let u = folder.appendingPathComponent("a.lintel"), p = ProjectTests.project()
            #expect { try ProjectStore(files: FailingDisk(after: 0)).save(p, to: u) } throws: { ($0 as? ProjectError).map { if case .notSaved = $0 { true } else { false } } ?? false }
            #expect(!FileManager.default.fileExists(atPath: u.path))
            try ProjectStore().save(p, to: u)
            // A folder that can't be written to.
            try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder.path)
            #expect(throws: ProjectError.self) { try ProjectStore().save(p, to: u) }
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path)
            #expect(try ProjectStore().load(u).project.sheets == p.sheets)
            // Nothing is left lying about.
            #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == ["a.lintel"])
        }
    }

    @Test func aChangeMadeElsewhereIsNotOverwritten() throws {
        try inFolder { folder in
            let u = folder.appendingPathComponent("a.lintel"), s = ProjectStore()
            var mine = ProjectTests.project(), theirs = mine
            let stamp = try s.save(mine, to: u)
            theirs.name = "Theirs"
            try s.save(theirs, to: u)
            mine.name = "Mine"
            #expect(throws: ProjectError.changedElsewhere) { try s.save(mine, to: u, over: stamp) }
            #expect(try s.load(u).project.name == "Theirs")
        }
    }

    @Test func theLibraryKnowsADrawingByItsContents() throws {
        try inFolder { folder in
            let lib = ProjectLibrary(folder: folder), a = Project.Source(name: "plan.pdf", data: Data("one".utf8), pages: 1), b = Project.Source(name: "plan.pdf", data: Data("two".utf8), pages: 1)
            func name(_ s: Project.Source) -> String? { if case .project(let p, _) = lib.find(s) { p.name } else { nil } }
            var p = Project(name: "First", source: a)
            p.drawing = Data("one".utf8)
            let stamp = try lib.save(p, over: nil)
            #expect(name(a) == "First" && name(b) == nil, "the same file name isn't the same drawing")
            #expect(name(.init(name: "renamed.pdf", data: Data("one".utf8), pages: 1)) == "First")
            if case .project(let q, _) = lib.find(a) { #expect(q.drawing == nil, "the library doesn't hoard drawings") }
            // Damage: nothing is thrown away, and the version before is offered.
            p.name = "Second"
            try lib.save(p, over: stamp)
            try Data("rubbish".utf8).write(to: lib.place(a.fingerprint))
            guard case .unusable(.damaged, let earlier) = lib.find(a) else { Issue.record("damage not noticed"); return }
            #expect(earlier?.name == "First")
            let aside = try lib.setAside(a.fingerprint)
            #expect(try Data(contentsOf: aside) == Data("rubbish".utf8))
            if case .nothing = lib.find(a) {} else { Issue.record("still there") }
        }
    }

    @Test func marksFromVersionOneAreFoundAndLeftInPlace() throws {
        try inFolder { folder in
            let lib = ProjectLibrary(folder: folder), s = Project.Source(name: "plan.pdf", data: Data("one".utf8), pages: 1), old = folder.appendingPathComponent("\(s.fingerprint.prefix(32)).json")
            try ProjectTests.old.write(to: old)
            guard case .old(let sheets) = lib.find(s) else { Issue.record("not found"); return }
            #expect(sheets[0].doors.count == 4)
            var p = Project(name: "Plan", source: s)
            p.sheets = sheets
            try lib.save(p, over: nil)
            if case .project = lib.find(s) {} else { Issue.record("the new file should be used") }
            #expect(try Data(contentsOf: old) == ProjectTests.old)
        }
    }

    @Test func fileNamesStayInTheirFolder() {
        for (bad, good) in [("../../etc/passwd", "etc passwd"), ("Flat 3/B: \"north\"", "Flat 3 B north"), ("...", "Untitled"), ("", "Untitled"), ("a\nb", "a b"), ("  फ्लैट १ ", "फ्लैट १"), (".hidden", "hidden")] { #expect(FileName.safe(bad) == good) }
        #expect(FileName.safe(String(repeating: "फ", count: 300)).utf8.count <= 180)
    }

    @Test func theVersionIsTheSameEverywhere() throws {
        #expect(try String(contentsOf: repo.appendingPathComponent("VERSION"), encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines) == Lintel.version)
    }
}
