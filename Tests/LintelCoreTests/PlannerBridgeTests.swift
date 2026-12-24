import Foundation
import Testing
@testable import LintelCore

/// What the planner's page may ask the app for, and what it can't.
struct PlannerBridgeTests {
    private func message(_ name: String, _ data: String = "JVBERi0=", does: String = "save") -> [String: Any] { ["do": does, "name": name, "data": data] }

    @Test func aFileKeepsItsNameAndContent() throws {
        let f = try #require(SavedFile(message("Villa, A-01 rev 2.pdf")))
        #expect(f.name == "Villa, A-01 rev 2.pdf")
        #expect(f.data == Data("%PDF-".utf8))
    }
    @Test func aNameIsNeverAPath() {
        #expect(SavedFile(message("../../Library/x.pdf"))?.name == "Libraryx.pdf")
        #expect(SavedFile(message(".hidden.pdf"))?.name == "hidden.pdf")
        #expect(SavedFile(message("a\u{0}b\n.pdf"))?.name == "ab.pdf")
    }
    @Test(arguments: ["run.command", "x.app", "noending", "", ".pdf", String(repeating: "a", count: 200) + ".pdf"]) func otherKindsAreDropped(_ name: String) { #expect(SavedFile(message(name)) == nil) }
    @Test func onlySavingIsKnown() {
        #expect(SavedFile(message("a.pdf", does: "open")) == nil)
        #expect(SavedFile(message("a.pdf", "")) == nil)
        #expect(SavedFile(message("a.pdf", "not base64 !")) == nil)
        #expect(SavedFile("save") == nil)
        #expect(SavedFile(["name": "a.pdf"]) == nil)
    }
}
