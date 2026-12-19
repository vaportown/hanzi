import Foundation
import Testing
@testable import HanziKit

private let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
private let edition = Result { try Library.bundled(at: root.appendingPathComponent("Library")) }

private func listening(_ text: String, book: Notebook = Notebook()) throws -> SignListening? {
    let library = try edition.get()
    return SignListening(library.signMatches(library.segments(in: text)),
                         library: library, notebook: book, shuffle: false)
}

@Test func signListeningDoesNotAskForTheImpossible() throws {
    #expect(try listening("XYZ 10.80") == nil)
    #expect(try listening("饭 面 牛肉面") == nil)
    #expect(try listening("牛肉面 牛肉面") == nil)
    #expect(try listening("张老师 章老师") == nil)
    let library = try edition.get()
    let pair = try #require(library.sameSound(in: library.signMatches(library.segments(in: "张老师 章老师"))))
    #expect(pair.0 == "张老师" && pair.1 == "章老师")
    #expect(library.sameSound(in: library.signMatches(library.segments(in: "张老师 张老师"))) == nil)
    #expect(library.sameSound(in: library.signMatches(library.segments(in: "地铁 高铁 拿铁"))) == nil)
    let visitors = try #require(try listening("张老师 章老师 地铁 高铁"))
    #expect(visitors.lines.map(\.key) == ["地铁", "高铁"])
    let menu = try #require(try listening("牛肉面 28元 牛肉面 30元 米饭 3元 蛋炒饭 18元 米饭 3元"))
    #expect(menu.lines.map(\.key) == ["米饭", "蛋炒饭"])
    #expect(menu.lines.compactMap(\.price) == ["3元", "18元"])
    // Don't suggest a picture that also fits a competing label.
    let shared = try #require(try listening("米饭 白米饭"))
    #expect(try shared.hint(in: edition.get()) == nil)
}

@Test func signListeningLetsYouKeepLooking() throws {
    let library = try edition.get()
    var book = Notebook()
    try book.apply(Mark("拿铁", "rate", value: Recall.good.rawValue, at: Date(timeIntervalSince1970: 1_670_000_000)))
    let marks = book.marks
    let due = try #require(book.nextReview(of: "拿铁"))
    var game = try #require(try listening("地铁 牛肉面 28元 换乘 拿铁 高铁", book: book))
    #expect(game.target.key == "拿铁")
    #expect(game.choices.map(\.key) == ["地铁", "拿铁", "高铁"])
    #expect(game.hint(in: library)?.subject == "拿铁")
    game.choose("换乘")
    #expect(game.attempt == nil)
    game.choose("高铁")
    #expect(!game.shown)
    #expect(game.clue?.contains("铁") == true)
    game.advance()
    #expect(game.index == 0)
    game.choose("拿铁")
    #expect(game.shown && game.clue == nil && game.hint(in: library) == nil)
    game.choose("地铁")
    #expect(game.attempt == "拿铁")
    game.advance()
    #expect(game.index == 1 && game.attempt == nil && !game.shown)
    #expect(book.marks == marks && book.nextReview(of: "拿铁") == due)
    var flight = try #require(try listening("国内出发 国内到达"))
    flight.choose("国内到达")
    #expect(flight.clue?.contains("国内") == true)
    flight.reveal()
    #expect(flight.shown && flight.attempt == "国内到达")
    flight.advance()
    #expect(flight.last && !flight.shown)
    flight.reveal()
    flight.advance()
    #expect(flight.last && flight.index == 1)
}

@Test func listenAcrossTheSixPracticeSigns() throws {
    let library = try edition.get()
    let markdown = try String(contentsOf: root.appendingPathComponent("Docs/Practice/README.md"), encoding: .utf8)
    let samples = markdown.components(separatedBy: "```text\n").dropFirst().compactMap { $0.components(separatedBy: "```").first }
    #expect(samples.count == 6)
    for text in samples {
        let matches = library.signMatches(library.segments(in: text))
        var round = try #require(SignListening(matches, library: library, notebook: Notebook()))
        var visited = Set<String>()
        for step in round.lines.indices {
            let rows = round.choices
            #expect(visited.insert(round.target.key).inserted)
            #expect(rows.contains(round.target) && (2...3).contains(rows.count))
            #expect(rows.allSatisfy(matches.contains))
            #expect(round.index == step)
            #expect(Set(rows.map(\.key)).count == rows.count)
            if let hint = round.hint(in: library) {
                #expect(rows.filter { library.picture(for: $0.key)?.glyphs == hint.glyphs }.count == 1)
            }
            for line in rows where line != round.target {
                round.choose(line.key)
                #expect(!round.shown && round.clue != nil)
            }
            round.choose(round.target.key)
            #expect(round.shown)
            round.advance()
        }
        #expect(visited == Set(round.lines.map(\.key)))
    }
}
