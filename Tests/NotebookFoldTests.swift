import Foundation
import Testing
@testable import HanziKit

@Test func signedInNotesFoldIntoTheNotebook() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let old = root.appendingPathComponent("old"), guest = root.appendingPathComponent("guest")
    let day = Date(timeIntervalSince1970: 1_800_000_000)
    var signedIn = Notebook()
    try signedIn.apply(Mark("吃醋", "save", at: day))
    try signedIn.write(to: old)
    var main = Notebook()
    try main.apply(Mark("饭", "save", at: day.addingTimeInterval(60)))
    try main.write(to: guest)

    try Notebook.fold(old, into: guest)
    try Notebook.fold(old, into: guest)
    let merged = try Notebook(directory: guest)
    #expect(Set(merged.marks.map(\.text)) == ["吃醋", "饭"])
    #expect(merged.marks.count == 2)
    // The old notebook stays where it was.
    #expect(try Notebook(directory: old).marks.map(\.text) == ["吃醋"])
    // A missing old notebook changes nothing.
    try Notebook.fold(root.appendingPathComponent("missing"), into: guest)
    #expect(try Notebook(directory: guest).marks.count == 2)
}
