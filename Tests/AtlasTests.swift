import Foundation
import Testing
@testable import HanziKit

private let atlasLibrary = Result {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    return try Library.bundled(at: root.appendingPathComponent("Library"))
}

@Test func atlasCoordinatesRoundTripAndAvoidHoles() throws {
    let library = try atlasLibrary.get(), guide = library.landmarks
    let width = library.width
    var count = 0
    for (index, term) in library.cells.enumerated() {
        let expected = CGPoint(x: CGFloat(index % width) / CGFloat(width - 1),
                               y: CGFloat(index / width) / CGFloat(library.cells.count / width - 1))
        if term.isEmpty {
            #expect(guide.word(at: expected) == nil)
        } else {
            count += 1
            #expect(guide.point(for: term) == expected)
            #expect(guide.word(at: expected) == term)
            #expect(guide.index(of: term) == index)
        }
    }
    #expect(count == library.neighborhoods.count)
    #expect(guide.point(for: "") == nil)
    #expect(guide.word(at: CGPoint(x: -0.1, y: 0.5)) == nil)
    #expect(guide.word(at: CGPoint(x: 0.5, y: 1.1)) == nil)
}

@Test func landmarkPicturesStayDistinctAtBothScales() throws {
    let library = try atlasLibrary.get(), guide = library.landmarks
    let stops = guide.stops
    #expect(stops.count == 24)
    #expect(Set(stops).isSubset(of: guide.markers))
    #expect(stops.contains("米饭") && stops.contains("地铁") && stops.contains("双木林") && stops.contains("面包"))
    #expect(library.picture(for: "双木林")?.glyphs == ["🌳", "🌳"])
    #expect(library.picture(for: "药店")?.glyphs == ["💊", "@storefront.fill"])
    #expect(library.picture(for: "读书")?.glyphs == ["@books.vertical"])
    #expect(library.picture(for: "车票")?.glyphs == ["🚆", "@ticket"])
    #expect(library.picture(for: "音乐")?.glyphs == ["@music.note"])
    #expect(library.picture(for: "门票")?.glyphs == ["🎫"])
    #expect(library.picture(for: "楼上")?.label == "An upward arrow")
    #expect(Set(stops.compactMap { library.picture(for: $0)?.glyphs }).count == stops.count)
    for (i, a) in stops.enumerated() {
        let p = try #require(guide.point(for: a))
        for b in stops.prefix(i) {
            let q = try #require(guide.point(for: b))
            // Even the smallest plot keeps separate 44 x 48 point controls.
            #expect(abs(p.x - q.x) * 270 >= 44 || abs(p.y - q.y) * 322 >= 48)
        }
    }

    let width = library.width
    let markers = guide.markers.sorted()
    for (i, a) in markers.enumerated() {
        let p = try #require(guide.index(of: a))
        let picture = try #require(library.picture(for: a))
        #expect(picture.subject == a && picture.glyphs.count <= 2)
        for b in markers.prefix(i) {
            let q = try #require(guide.index(of: b))
            let dx = abs(p % width - q % width), dy = abs(p / width - q / width)
            if dx < 3 && dy < 3 { #expect(dx + dy >= 4) }
            if dx <= 6 && dy <= 8 { #expect(library.picture(for: b)?.glyphs != picture.glyphs) }
        }
    }
    // No device or random order is involved. Rebuilding picks the same words.
    let new = AtlasLandmarks(cells: library.cells, width: width, pictures: library.pictures)
    #expect(new.stops == stops && new.markers == guide.markers)
    print("Atlas contains \(stops.count) stops and \(markers.count) map markers.")
}

@Test func rearrangedAtlasDropsCollisionsAndMissingPictures() throws {
    let words = ["米饭","地铁","机场","牛肉面","药店","双木林","银行","车票","读书"]
    let library = try atlasLibrary.get()
    let grid = words + Array(repeating: "", count: 48)
    var pictures = library.pictures
    pictures["米饭"] = nil
    let map = AtlasLandmarks(cells: grid, width: 19, pictures: pictures)
    #expect(!map.stops.contains("米饭"))
    #expect(map.stops.contains("地铁"))
    #expect(!map.stops.contains("机场"))
    #expect(map.markers.isDisjoint(with: ["米饭",""]))
    let bare = AtlasLandmarks(cells: grid, width: 19, pictures: [:])
    #expect(bare.markers.isEmpty && bare.stops.isEmpty)
    #expect(bare.word(at: .zero) == "米饭")
}

@Test func personalPinsFavorBookmarksWithoutMovingTheLandmarks() throws {
    let library = try atlasLibrary.get(), guide = library.landmarks
    let fixed = guide.stops
    var book = Notebook()
    let start = Date(timeIntervalSince1970: 1_790_000_000)
    try book.apply(Mark("饭", "save", at: start))
    try book.apply(Mark("车票", "rate", value: 3, at: start))
    #expect(guide.personalStops(in: book).isEmpty)
    try book.apply(Mark("地铁", "spot", at: start))
    try book.apply(Mark("蛋炒饭", "reveal", at: start))
    try book.apply(Mark("米饭", "reveal", at: start.addingTimeInterval(1)))
    #expect(Set(guide.personalStops(in: book)) == ["米饭", "地铁"])
    try book.apply(Mark("蛋炒饭", "save", at: start.addingTimeInterval(2)))
    let marks = book.marks
    #expect(Set(guide.personalStops(in: book)) == ["蛋炒饭", "地铁"])
    #expect(guide.stops == fixed)
    #expect(book.marks == marks && book.reviewed == 1)
    try book.apply(Mark("蛋炒饭", "remove", at: start.addingTimeInterval(3)))
    #expect(Set(guide.personalStops(in: book)) == ["米饭", "地铁"])
    let restored = try Notebook().merging(book.backup())
    #expect(guide.personalStops(in: restored) == guide.personalStops(in: book))
    try book.apply(Mark("米饭", "save", at: start.addingTimeInterval(4)))
    try book.apply(Mark("蛋炒饭", "save", at: start.addingTimeInterval(5)))
    #expect(Set(guide.personalStops(in: book)) == ["米饭", "地铁"])
    try book.apply(Mark("蛋炒饭", "reveal", at: start.addingTimeInterval(6)))
    #expect(Set(guide.personalStops(in: book)) == ["蛋炒饭", "地铁"])
}

@Test func naturalBreaksPreserveTheWholeReading() throws {
    let library = try atlasLibrary.get()
    let items = library.items.values.filter { $0.atlasLines != nil }
    #expect(items.count >= 76)
    for item in items {
        let lines = try #require(item.atlasLines)
        #expect(lines.joined() == item.text)
        #expect((2...3).contains(lines.count))
        #expect(lines.allSatisfy { (1...4).contains($0.count) })
        #expect(item.atlasCaption.replacingOccurrences(of: "\n", with: "") == item.text)
        #expect(item.atlasCaption.split(separator: "\n").count == 2)
        #expect(library.landmarks.index(of: item.text) != nil)
    }
    let phrase = try #require(library.items["我听得懂但是看不懂"])
    #expect(phrase.atlasLines == ["我听得懂", "但是", "看不懂"])
    #expect(phrase.atlasCaption == "我听得懂\n但是看不懂")
    #expect(library.items["弓长张还是立早章"]?.atlasLines == ["弓长张", "还是", "立早章"])
    #expect(library.items["地铁"]?.atlasCaption == "地铁")
}
