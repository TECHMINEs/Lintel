import Foundation
import Testing
@testable import StoreyCore

/// The shelf of projects on an iPad or iPhone.
struct LibraryTests {
    let place = FileManager.default.temporaryDirectory.appendingPathComponent("storey-library-\(UUID().uuidString)")
    var shelf: Library { Library(folder: place.appendingPathComponent("Documents"), bin: place.appendingPathComponent("Deleted")) }
    private var names: [String] { shelf.list().map(\.name).sorted() }

    @Test func aProjectKeepsItsFileAndFollowsItsName() throws {
        defer { try? FileManager.default.removeItem(at: place) }
        #expect(try shelf.put("one", name: "Villa.storey", at: nil) == "Villa.storey")
        #expect(try shelf.put("two", name: "Villa.storey", at: "Villa.storey") == "Villa.storey")
        #expect(shelf.take("Villa.storey") == "two" && names == ["Villa.storey"])
        #expect(try shelf.put("three", name: "Lake house.storey", at: "Villa.storey") == "Lake house.storey")
        #expect(names == ["Lake house.storey"] && shelf.take("Lake house.storey") == "three")
        #expect(try shelf.put("four", name: "lake House.storey", at: "Lake house.storey") == "lake House.storey")
        #expect(shelf.list().count == 1)
    }
    @Test func noProjectTakesThePlaceOfAnother() throws {
        defer { try? FileManager.default.removeItem(at: place) }
        _ = try shelf.put("first", name: "Villa.storey", at: nil)
        #expect(try shelf.put("second", name: "Villa.storey", at: nil) == "Villa 2.storey")
        #expect(try shelf.put("second again", name: "Villa.storey", at: "Villa 2.storey") == "Villa 2.storey")
        #expect(shelf.take("Villa.storey") == "first" && shelf.take("Villa 2.storey") == "second again")
        // Somebody deleted the file in the Files app while the project was open.
        #expect(try shelf.put("back", name: "Gone.storey", at: "Gone.storey") == "Gone.storey")
    }
    @Test func deletedAndBroughtBack() throws {
        defer { try? FileManager.default.removeItem(at: place) }
        _ = try shelf.put("a", name: "Villa.storey", at: nil)
        shelf.drop("Villa.storey"); #expect(names.isEmpty)
        _ = try shelf.put("b", name: "Villa.storey", at: nil)
        shelf.back("Villa.storey"); #expect(names == ["Villa 2.storey", "Villa.storey"] && shelf.take("Villa 2.storey") == "a")
        shelf.drop("Villa.storey"); shelf.sweep(); shelf.back("Villa.storey"); #expect(names.count == 2)
        shelf.drop("Villa.storey"); shelf.sweep(before: Date(timeIntervalSinceNow: 60)); shelf.back("Villa.storey"); #expect(names.count == 1)
    }
    @Test func aNameIsNeverAPath() throws {
        defer { try? FileManager.default.removeItem(at: place) }
        #expect(Library.clean("../../x.storey") == "x.storey" && Library.clean("x.pdf") == nil && Library.clean(".storey") == nil && Library.clean("घर, नया.storey") == "घर, नया.storey")
        #expect(shelf.take("../Deleted/x.storey") == nil)
        #expect(throws: (any Error).self) { try shelf.put("x", name: "/", at: nil) }
    }
}
