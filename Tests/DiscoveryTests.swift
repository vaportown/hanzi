import CoreText
import Foundation
import Testing
@testable import HanziKit

private let directory = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Library")
private let edition = Result { try Library.bundled(at: directory) }
private let when = Date(timeIntervalSince1970: 1_790_000_000)

@Test func picturesStayInTheirSense() throws {
    let library = try edition.get()
    #expect(library.picture(for: "饭", within: "蛋炒饭")?.glyphs == ["🍚"])
    #expect(library.picture(for: "饭", within: "吃饭了吗")?.glyphs == ["🍽️"])
    #expect(library.picture(for: "面", within: "牛肉面")?.glyphs == ["🍜"])
    let ahead = try #require(library.picture(for: "面", within: "前面"))
    #expect(ahead.subject == "前面")
    #expect(ahead.glyphs == ["@arrow.up"])
    #expect(library.picture(for: "面", within: "面包")?.subject == "面包")
    #expect(library.picture(for: "奶", within: "奶奶", at: 1)?.glyphs == ["👨", "👵"])
    #expect(library.picture(for: "奶", within: "牛奶", at: 1)?.glyphs == ["🥛"])
    #expect(library.picture(for: "酒", within: "酒店")?.glyphs == ["🏨"])
    #expect(library.picture(for: "小", within: "小碗")?.subject == "小")
    #expect(library.picture(for: "小", within: "小时")?.subject == "小时")
    #expect(library.picture(for: "小", within: "小时")?.glyphs == ["@clock"])
    #expect(library.picture(for: "小", within: "小时候")?.glyphs == ["👧"])
    #expect(library.picture(for: "行", within: "行走")?.glyphs == ["🚶"])
    #expect(library.picture(for: "行", within: "银行")?.glyphs == ["🏦"])
    #expect(library.picture(for: "行", within: "一行字")?.glyphs == ["@text.alignleft"])
    #expect(library.picture(for: "还", within: "我还没还书", at: 1)?.glyphs == ["⏳"])
    #expect(library.picture(for: "还", within: "我还没还书", at: 3)?.glyphs == ["@arrow.uturn.backward"])
    #expect(library.picture(for: "还", within: "我还没还书", at: 0) == nil)
    #expect(library.picture(for: "还", within: "我还没还书") == nil)
    #expect(library.picture(for: "子", within: "我还没还书") == nil)
    #expect(library.picture(for: "鱼", within: "鱼香茄子")?.glyphs.contains("🐟") == false)
    #expect(library.picture(for: "火", within: "火车")?.subject == "火车")
    #expect(library.picture(for: "下午好")?.glyphs != library.picture(for: "上午好")?.glyphs)
    #expect(library.picture(for: "意义之外") == nil)
}

@Test func contrastSurvivesPictureMode() throws {
    let library = try edition.get()
    for pair in [["炒饭", "蛋炒饭"], ["不要太辣", "不要辣"], ["中辣", "特辣", "麻辣"],
                 ["入境", "出境"], ["停车场", "请在这里停车"], ["登机时间", "航班延误"],
                 ["出口", "入口"], ["听不见", "听不懂"], ["看得懂", "看不懂"],
                 ["退票", "改签"], ["阴天", "晴天"], ["爷爷", "外公"], ["前面", "后面"],
                 ["小时", "小时候", "分钟"], ["男", "女"], ["母亲", "父亲"],
                 ["上午好", "下午好"], ["睡着", "睡不着"], ["左转", "右转"]] {
        let drawings = pair.compactMap { library.picture(for: $0)?.glyphs }
        #expect(Set(drawings).count == pair.count, "Give each of \(pair) a distinct hint.")
    }
    #expect(library.picture(for: "画蛇添足")?.glyphs == ["🖌️", "🐍", "🦶"])
    #expect(library.pictures.count >= 1_850)
    #expect(library.characters.filter { library.picture(for: $0) != nil }.count >= 340)
    for (key, drawing) in library.pictures {
        let parts = key.components(separatedBy: "#")
        let term = try #require(library.items[parts[0]])
        if parts.count == 2 {
            let position = try #require(Int(parts[1])) - 1
            #expect(drawing.subject == term.letters[position])
            #expect(library.picture(for: drawing.subject, within: term.text, at: position) == drawing)
        } else {
            #expect(library.picture(for: key) == drawing)
        }
        #expect(!drawing.label.contains(term.text))
        #expect(!drawing.label.contains(term.displayReading))
    }
}

@Test func distinctPicturesAtThePointOfChoice() throws {
    let library = try edition.get()
    // A missing clue is fine. Two illustrations in a single question
    // should never direct someone to identical pictures for different answers.
    for stamp in library.stamps {
        let pictures = stamp.stops.compactMap { library.picture(for: $0.text)?.glyphs }
        #expect(pictures.count == Set(pictures).count, "\(stamp.title) reuses a clue")
    }
    for set in [["软卧", "硬卧"], ["硬卧车厢", "软卧车厢"], ["到达站", "站台"],
                ["检票口", "开始检票"], ["接驳车", "免费接驳车"], ["图书馆", "书架"],
                ["出发层", "出发大厅", "起飞"], ["到达层", "到达大厅", "降落"],
                ["下载", "下载中", "免费下载"], ["报警", "派出所", "警察"],
                ["住院", "门诊", "门诊楼", "医院"], ["欢迎", "再见", "你好"],
                ["你吃了吗", "还没吃", "我想吃你做的菜", "想家了", "我也想你", "早点休息"],
                ["电梯", "楼梯", "扶梯"], ["车票", "门票", "小票", "发票", "账单"],
                ["国内到达", "国际到达", "国内出发", "国际出发"],
                ["推开", "拉开", "自动门"], ["单人间", "双人间", "双床房", "大床房"],
                ["检票口变更了", "改签", "检票口"], ["一千", "一万"], ["请出示付款码", "请扫码付款"],
                ["一斤", "半斤", "一共两斤"], ["招牌", "招牌菜", "车牌"]] {
        let clues = Set(set.compactMap { library.picture(for: $0)?.glyphs })
        #expect(clues.count == set.count, "The point of difference is missing in \(set)")
    }
    #expect(library.picture(for: "硬", within: "硬卧")?.glyphs == ["🪨"])
    #expect(library.picture(for: "软", within: "软卧")?.glyphs == ["🪶"])
    #expect(library.picture(for: "想", within: "想家了")?.glyphs == ["💭"])
    #expect(library.picture(for: "鱼", within: "水煮鱼")?.glyphs == ["🐟"])
    #expect(library.picture(for: "鱼", within: "鱼香茄子")?.subject == "鱼香茄子")
    #expect(library.picture(for: "电扶梯")?.glyphs == library.picture(for: "扶梯")?.glyphs)
    #expect(library.picture(for: "铁", within: "地铁")?.glyphs == ["🛤️"])
    #expect(library.picture(for: "铁", within: "拿铁")?.subject == "拿铁")
    #expect(library.picture(for: "请在这里停车")?.glyphs == ["🚗", "✋", "📍"])
    #expect(library.picture(for: "回锅肉")?.glyphs.last == "@frying.pan")
    #expect(library.picture(for: "八折")?.glyphs == ["@8.circle", "@divide", "@10.circle"])
}

@Test func rejectAmbiguousAndMalformedHints() throws {
    let library = try edition.get()
    func picture(_ key: String, symbols: [String] = ["🍚"]) -> PictureGroup {
        PictureGroup(glyphs: symbols, label: "Rice", targets: [key])
    }
    for invalid in [[picture("米饭#9")], [picture("饭#1")], [picture("米饭#0")],
                    [picture("米饭#01")], [picture("米饭#1#2")], [picture("饭"), picture("饭")],
                    [picture("米饭", symbols: ["mǐ fàn"])], [picture("米饭", symbols: ["🍚🍚"])],
                    [picture("米饭", symbols: ["@../../a"])], [picture("米饭", symbols: [])]] {
        #expect(throws: PackError.incomplete) { try Library.indexPictures(invalid, items: library.items) }
    }
    let stamp = try #require(library.stamps.first)
    #expect(throws: PackError.incomplete) { try Library.indexStamps([stamp, stamp], items: library.items) }
}

@Test func previouslyReadWordsEarnAnOutline() throws {
    let library = try edition.get()
    let stamp = try #require(library.stamp(for: "饭"))
    #expect(library.stamp(for: "米饭")?.id == stamp.id)
    #expect(library.stamps.count >= 72)
    var book = Notebook()
    #expect(stamp.progress(in: book).read == 0)
    for stop in stamp.stops {
        try book.apply(Mark(stop.text, "reveal", at: when))
        try book.apply(Mark(stop.text, "reveal", at: when))
    }
    #expect(stamp.progress(in: book).earned)
    #expect(!stamp.progress(in: book).filled)
    #expect(book.reviewed == 0)
    let terms = library.stamps.flatMap { $0.stops.map(\.text) }
    #expect(Set(terms).count == library.stamps.count * 3)
    for entry in library.stamps {
        #expect(entry.stops.allSatisfy { library.stamp(for: $0.text)?.id == entry.id })
        #expect(entry.stops.allSatisfy { !entry.story.isEmpty && !$0.prompt.contains($0.text) })
    }
}

@Test func aMatchCanBeRetriedWithoutChangingTheReviewDate() throws {
    let library = try edition.get()
    let stamp = try #require(library.stamp(for: "饭"))
    var book = Notebook()
    let dueWord = stamp.stops[1].text
    try book.apply(Mark(dueWord, "rate", value: Recall.good.rawValue, at: when))
    let due = try #require(book.nextReview(of: dueWord))
    let scenes = stamp.scenes(in: book, at: due.addingTimeInterval(1))
    #expect(scenes.first?.text == dueWord)
    #expect(Set(scenes.map(\.id)).count == 3)
    for scene in scenes {
        var match = SceneMatch(stamp: stamp, target: scene)
        #expect(Set(match.choices) == Set(stamp.stops.map(\.text)))
        let wrong = try #require(match.choices.first { $0 != scene.text })
        var writes = [Mark]()
        func save(_ event: Mark) -> Bool {
            writes.append(event)
            return true
        }
        match.choose("未知", in: book, record: save)
        #expect(match.selection == nil)
        match.choose(wrong, in: book, record: save)
        #expect(writes.isEmpty)
        #expect(!match.solved)
        #expect(!book.seen.contains(scene.text))
        match.choose(scene.text, in: book) { _ in false }
        #expect(!match.solved)
        #expect(match.selection == wrong)
        match.choose(scene.text, in: book, record: save)
        let event = try #require(writes.first)
        #expect(match.solved)
        #expect(event.action == "spot")
        try book.apply(event)
        match.choose(wrong, in: book, record: save)
        #expect(match.solved)
        var again = SceneMatch(stamp: stamp, target: scene)
        again.choose(scene.text, in: book, record: save)
        #expect(writes.count == 1)
        #expect(again.solved)
    }
    let copy = try Notebook().merging(book.backup())
    #expect(copy.spotted == Set(scenes.map(\.text)))
    #expect(stamp.progress(in: copy).filled)
    #expect(stamp.progress(in: copy).earned)
    #expect(copy.marks.count == 4)
    #expect(copy.reviewed == 1)
    #expect(copy.nextReview(of: dueWord) == due)
    #expect(copy.today(at: .now) == 0)
    #expect(try copy.merging(book.backup()).marks.count == 4)
}

/// A multi-scalar emoji such as 🧑‍🏫 should produce one sign, not a row of
/// unrelated characters. Check the shaped result in Apple's color font.
@Test func emojiComposeAsSinglePictures() throws {
    let library = try edition.get()
    let font = CTFontCreateWithName("AppleColorEmoji" as CFString, 24, nil)
    let glyphs = Set(library.pictures.values.flatMap(\.glyphs).filter { !$0.hasPrefix("@") })
    #expect(glyphs.count > 150)
    for glyph in glyphs {
        let text = NSAttributedString(string: glyph, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font])
        let line = CTLineCreateWithAttributedString(text)
        let runs = CTLineGetGlyphRuns(line) as NSArray
        var ids = [CGGlyph]()
        for object in runs {
            let run = object as! CTRun
            var output = [CGGlyph](repeating: 0, count: CTRunGetGlyphCount(run))
            CTRunGetGlyphs(run, CFRange(location: 0, length: 0), &output)
            ids += output
        }
        #expect(ids.count == 1 && !ids.contains(0), "Missing or split picture \(glyph), glyphs \(ids)")
    }
}
