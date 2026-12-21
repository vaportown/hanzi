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

@Test func keptExcerptsComeAlongAndTheRecordOnlyIntoAnEmptyOne() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let old = root.appendingPathComponent("old"), guest = root.appendingPathComponent("guest")
    var signedIn = LocalReading()
    signedIn.keep(try #require(Clipping("小心地滑")))
    signedIn.keep(try #require(Clipping("出口")))
    signedIn.progress.keepingAttempts = true
    try signedIn.write(to: old)
    var main = LocalReading()
    main.keep(try #require(Clipping("出口")))
    try main.write(to: guest)

    try LocalReading.fold(old, into: guest)
    try LocalReading.fold(old, into: guest)
    let merged = try LocalReading(directory: guest)
    #expect(merged.clippings.map(\.text) == ["出口", "小心地滑"])
    #expect(merged.progress.keepingAttempts)

    // A notebook that already has its own record keeps it.
    let fresh = root.appendingPathComponent("fresh")
    var used = LocalReading(); used.progress.keepingAttempts = true
    try used.write(to: fresh)
    var plain = LocalReading(); plain.progress.keepingAttempts = false
    try plain.write(to: old)
    try LocalReading.fold(old, into: fresh)
    #expect(try LocalReading(directory: fresh).progress.keepingAttempts)
}
