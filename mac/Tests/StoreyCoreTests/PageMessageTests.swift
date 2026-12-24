import Foundation
import Testing
@testable import StoreyCore

/// What the planner's page may ask the app for, and what it can't.
struct PageMessageTests {
    private func message(_ name: String, _ data: String = "JVBERi0=", does: String = "save", more: [String: Any] = [:]) -> [String: Any] { ["do": does, "name": name, "data": data].merging(more) { $1 } }
    private func file(_ m: [String: Any]) -> SavedFile? { if case .save(let f)? = PageMessage(m) { f } else { nil } }

    @Test func aFileKeepsItsNameAndContent() throws {
        let f = try #require(file(message("Villa, A-01 rev 2.pdf")))
        #expect(f.name == "Villa, A-01 rev 2.pdf")
        #expect(f.data == Data("%PDF-".utf8))
        #expect(f.project == nil && !f.anew)
    }
    @Test func aNameIsNeverAPath() {
        #expect(file(message("../../Library/x.pdf"))?.name == "Libraryx.pdf")
        #expect(file(message(".hidden.pdf"))?.name == "hidden.pdf")
        #expect(file(message("a\u{0}b\n.pdf"))?.name == "ab.pdf")
    }
    @Test(arguments: ["run.command", "x.app", "noending", "", ".pdf", String(repeating: "a", count: 200) + ".pdf"]) func otherKindsAreDropped(_ name: String) { #expect(PageMessage(message(name)) == nil) }
    @Test func onlyOpeningAndSavingAreKnown() {
        #expect(PageMessage(["do": "open"]) == .open)
        #expect(PageMessage(message("a.pdf", does: "delete")) == nil)
        #expect(PageMessage(message("a.pdf", "")) == nil)
        #expect(PageMessage(message("a.pdf", "not base64 !")) == nil)
        #expect(PageMessage("save") == nil)
        #expect(PageMessage(["name": "a.pdf"]) == nil)
    }
    /// A drawing always asks where it goes. Only a project may go back into its own file.
    @Test func onlyAProjectHasANumber() {
        #expect(file(message("Villa.storey", more: ["project": 3]))?.project == 3)
        #expect(file(message("Villa.storey", more: ["project": 3, "anew": true]))?.anew == true)
        #expect(file(message("Villa.pdf", more: ["project": 3]))?.project == nil)
        #expect(file(message("Villa.storey", more: ["project": "3"]))?.project == nil)
    }
}
