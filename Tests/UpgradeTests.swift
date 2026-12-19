import Foundation
import Testing
@testable import HanziKit

/// Read a previous edition supplied by Scripts/test.py. The candidate files
/// stand in for GitHub. This test never needs the network or user data.
private let previous = ProcessInfo.processInfo.environment["HANZI_PREVIOUS_LIBRARY"]
private let candidate = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Library")

private actor FileTransfer {
    private(set) var received = [String: Int]()

    func read(_ name: String, limit: Int) throws -> Data {
        let bytes = try Data(contentsOf: candidate.appendingPathComponent(name + ".json"))
        guard bytes.count <= limit else { throw PackError.download }
        received[name, default: 0] += bytes.count
        return bytes
    }
}

@Test(.enabled(if: previous != nil))
func updateFromPreviousLibrary() async throws {
    let source = URL(fileURLWithPath: try #require(previous))
    let before = try Edition.decode(Data(contentsOf: source.appendingPathComponent("current.json")))
    let after = try Edition.decode(Data(contentsOf: candidate.appendingPathComponent("current.json")))
    let changed = after.files.filter { before.files[$0.key] != $0.value }
    let cache = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: cache) }
    let transfer = FileTransfer()
    let shelf = Shelf(bundled: source, cache: cache) { name, limit in try await transfer.read(name, limit: limit) }
    let installed = try await shelf.open()
    #expect(installed.edition == before.edition)
    let update = try await shelf.refresh()
    let received = await transfer.received
    var expected = changed.mapValues(\.size)
    expected["current"] = try Data(contentsOf: candidate.appendingPathComponent("current.json")).count
    #expect(received == expected)
    if changed.isEmpty {
        #expect(after.edition == before.edition, "A new edition must change the library.")
        #expect(update == nil)
        return
    }
    try #require(after.edition > before.edition, "Increment the edition when the data changes.")
    let next = try #require(update)
    #expect(next.edition == after.edition)
    #expect(Set(installed.items.keys).isSubset(of: Set(next.items.keys)))
    let offline = Shelf(bundled: source, cache: cache) { _, _ in throw PackError.download }
    let reopened = try await offline.open()
    #expect(reopened.edition == after.edition)
    #expect(reopened.items == next.items)
    #expect(reopened.pictures == next.pictures)
    #expect(reopened.stamps.map(\.id) == next.stamps.map(\.id))
    // After installing an app update, a cached earlier edition must not
    // take priority over newer bundled activities while offline.
    let priorCache = cache.appendingPathComponent("prior")
    try FileManager.default.createDirectory(at: priorCache, withIntermediateDirectories: true)
    for (name, resource) in before.files {
        try FileManager.default.copyItem(at: source.appendingPathComponent(name + ".json"),
                                         to: priorCache.appendingPathComponent(resource.sha256 + ".json"))
    }
    try FileManager.default.copyItem(at: source.appendingPathComponent("current.json"),
                                     to: priorCache.appendingPathComponent("current.json"))
    let upgraded = Shelf(bundled: candidate, cache: priorCache) { _, _ in throw PackError.download }
    let builtIn = try await upgraded.open()
    #expect(builtIn.edition == after.edition)
    #expect(builtIn.picture(for: "饭", within: "蛋炒饭")?.glyphs == ["🍚"])
    #expect(builtIn.stamp(for: "饭")?.id == "rice")
    #expect(reopened.forms.mapValues(\.parts) == next.forms.mapValues(\.parts))
    print("Library \(before.edition) → \(after.edition), \(received.values.reduce(0, +)) bytes including manifest")
}
