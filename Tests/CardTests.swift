import CoreGraphics
import Foundation
import Testing
@testable import HanziKit

private let bundle = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Library")
private let sample = Result { try Library.bundled(at: bundle) }
private let start = Date(timeIntervalSince1970: 1_780_000_000)

private func trace(_ glyph: Brush, in rect: CGRect) -> [[CGPoint]] { glyph.sketch(in: rect) }

@Test func handwritingRecognizesACarefulAttempt() throws {
    let lib = try sample.get()
    let rect = CGRect(x: 0, y: 0, width: 300, height: 300)
    for ch in ["饭", "米", "林", "说", "一"] {
        let glyph = try #require(lib.brush(for: ch))
        let result = glyph.compare(trace(glyph, in: rect), in: rect)
        #expect(result.drawn == glyph.paths.count)
        #expect(result.score > 0.6, "\(ch) scored \(result.score)")
        #expect(result.outOfOrder == 0, "\(ch) order \(result.matches)")
        #expect(result.missing.isEmpty, "\(ch) missing \(result.missing)")
    }
}

@Test func handwritingForgivesSizeAndPosition() throws {
    let lib = try sample.get()
    let glyph = try #require(lib.brush(for: "饭"))
    let rect = CGRect(x: 0, y: 0, width: 300, height: 300)
    let small = trace(glyph, in: CGRect(x: 150, y: 20, width: 140, height: 140))
    let result = glyph.compare(small, in: rect)
    let reference = glyph.compare(trace(glyph, in: rect), in: rect)
    #expect(abs(result.score - reference.score) < 0.12)
}

@Test func handwritingNoticesTheWrongCharacterAndOrder() throws {
    let lib = try sample.get()
    let rect = CGRect(x: 0, y: 0, width: 300, height: 300)
    let rice = try #require(lib.brush(for: "饭"))
    let tree = try #require(lib.brush(for: "林"))
    let good = rice.compare(trace(rice, in: rect), in: rect)
    let other = rice.compare(trace(tree, in: rect), in: rect)
    #expect(other.score < good.score - 0.15)
    #expect(other.suggestion == .again || other.suggestion == .hard)
    let reversed = rice.compare(trace(rice, in: rect).reversed(), in: rect)
    #expect(reversed.outOfOrder > 0)
    #expect(reversed.suggestion != .good)
    #expect(rice.compare([], in: rect).score == 0)
    let dot = rice.compare([[CGPoint(x: 150, y: 150)]], in: rect)
    #expect(dot.score < 0.3)
}

@Test func skillsKeepSeparateSchedules() throws {
    var book = Notebook()
    try book.apply(Mark("饭", "rate", value: Recall.good.rawValue, at: start))
    try book.apply(Mark("饭", "rate.write", value: Recall.again.rawValue, at: start))
    let read = try #require(book.nextReview(of: "饭"))
    let write = try #require(book.nextReview(of: "饭", skill: .write))
    #expect(write < read)
    #expect(book.reviewed == 1)
    #expect(book.nextReview(of: "饭", skill: .listen) == nil)
    #expect(book.introducedToday(.read, at: start) == 1)
    #expect(book.introducedToday(.listen, at: start) == 0)
    // An older backup reader ignores the new action names; this one restores them.
    let restored = try Notebook().merging(book.backup())
    #expect(restored.nextReview(of: "饭", skill: .write) == write)
    #expect(throws: NotebookError.invalidBackup) {
        var bad = Notebook()
        try bad.apply(Mark("饭", "rate.write", value: 9, at: start))
    }
}

@Test func deckStartsWithDueCardsThenTheWalk() throws {
    let lib = try sample.get()
    var options = DeckOptions(newPerDay: 3, skills: [.read], words: false)
    var book = Notebook()
    let first = Deck.queue(book, in: lib, options: options, at: start)
    #expect(first.map(\.text) == Array(lib.characters.prefix(3)))
    #expect(first.allSatisfy { $0.isNew && $0.skill == .read })
    for card in first { try book.apply(Mark(card.text, "rate", value: Recall.good.rawValue, at: start)) }
    // The day's new cards are used up; the learning steps come back as due.
    let later = start.addingTimeInterval(3600)
    let again = Deck.queue(book, in: lib, options: options, at: later)
    #expect(Set(again.map(\.text)) == Set(first.map(\.text)))
    #expect(again.allSatisfy { !$0.isNew })
    let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: start)!
    let next = Deck.fresh(book, in: lib, options: options, at: tomorrow)
    #expect(next.map(\.text) == Array(lib.characters.dropFirst(3).prefix(3)))
    options.source = .saved
    #expect(Deck.fresh(book, in: lib, options: options, at: tomorrow).isEmpty)
    try book.apply(Mark("蛋炒饭", "save", at: tomorrow))
    #expect(Deck.fresh(book, in: lib, options: options, at: tomorrow).map(\.text) == ["蛋炒饭"])
}

@Test func listeningAndWritingFollowSettledReading() throws {
    let lib = try sample.get()
    let options = DeckOptions(newPerDay: 5, skills: [.read, .listen, .write], words: true)
    var book = Notebook()
    var now = start
    for text in ["米", "饭"] {
        for _ in 0..<3 {
            try book.apply(Mark(text, "rate", value: Recall.easy.rawValue, at: now))
            now = book.nextReview(of: text)!.addingTimeInterval(1)
        }
        #expect(book.settled(text))
    }
    let fresh = Deck.fresh(book, in: lib, options: options, at: now)
    #expect(fresh.contains(Flashcard("米", .listen, isNew: true)))
    #expect(fresh.contains(Flashcard("饭", .write, isNew: true)))
    #expect(fresh.contains(Flashcard("米饭", .read, isNew: true)))
    #expect(!fresh.contains { $0.skill == .write && $0.text.count > 1 })
}

@Test func syncSkipsCopiesWithNothingNew() throws {
    var mine = Notebook()
    try mine.apply(Mark("饭", "rate", value: Recall.good.rawValue, at: start))
    var other = try Notebook().merging(mine.backup())
    #expect(try !mine.adds(other.backup()))
    try other.apply(Mark("米", "rate.listen", value: Recall.hard.rawValue, at: start.addingTimeInterval(60)))
    #expect(try mine.adds(other.backup()))
    #expect(mine.lastReview(of: "饭") == start)
    #expect(throws: (any Error).self) { try mine.adds(Data("{}".utf8)) }
}
