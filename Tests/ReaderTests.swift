import Foundation
import Testing
@testable import HanziKit

private let bundle = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Library")
private let sample = Result { try Library.bundled(at: bundle) }
private let now = Date(timeIntervalSince1970: 1_780_000_000)

@Test func contextAndFamilies() throws {
    let lib = try sample.get()
    #expect(lib.places.count >= 27)
    #expect(lib.characters.count >= 767)
    #expect(lib.items["饭"]?.reading == "fàn")
    #expect(lib.items["银行"]?.reading == "yín háng")
    #expect(lib.items["行李"]?.reading.hasPrefix("xíng") == true)
    #expect(lib.uses["行"]?.contains("银行") == true)
    #expect(Set(lib.families["青"] ?? []).isSuperset(of: ["请", "清", "晴", "睛", "情"]))
    #expect(lib.families["水"]?.contains("河") == true)
    #expect(lib.items["刻舟求剑"]?.kind == .idiom)
    #expect(lib.search("NiuRouMian").first == "牛肉面")
    #expect(lib.search("yín háng").contains("银行"))
    #expect(lib.search("station").contains("车站"))
    #expect(lib.search("饭").first == "饭")
    #expect(lib.search("  ").isEmpty)
    #expect(lib.near("米饭").contains("炒饭"))
    #expect(lib.near("换乘").contains("地铁"))
    #expect(!lib.near("换乘").contains("我要换货"))
    #expect(lib.near("入乡随俗")[7] == "入乡随俗")
}

@Test func everyPathAndOwnership() throws {
    let lib = try sample.get()
    for ch in lib.characters {
        let glyph = try #require(lib.brush(for: ch), "Invalid outline in \(ch)")
        for (i, path) in glyph.paths.enumerated() {
            #expect(glyph.partIndex(for: i) != nil)
            #expect(!path.boundingBoxOfPath.isEmpty)
        }
    }
    #expect(throws: PackError.badStroke) { try Brush.path("M 1 3 Q - 42 Z") }
    #expect(throws: PackError.badStroke) { try Brush.path("M 0 0 L 10000000 0 Z") }
}

@Test func actualInkHitTesting() throws {
    let lib = try sample.get()
    let glyph = try #require(lib.brush(for: "饭"))
    #expect(glyph.parts.map(\.symbol) == ["饣", "反"])
    #expect(glyph.parts.map(\.role) == [.meaning, .sound])
    let rect = CGRect(x: 8, y: 16, width: 265, height: 235)
    let t = glyph.transform(in: rect)
    var hit = Set<Int>()
    for path in glyph.paths {
        let b = path.boundingBoxOfPath
        for step in 1...9 {
            let loc = CGPoint(x: b.minX + b.width * CGFloat(step) / 10, y: b.midY)
            if path.contains(loc), let index = glyph.hit(at: loc.applying(t), in: rect, tolerance: 0),
               let part = glyph.partIndex(for: index) { hit.insert(part) }
        }
    }
    #expect(hit == [0, 1])
    #expect(glyph.hit(at: .zero, in: rect) == nil)
    let enclosure = try #require(lib.brush(for: "国"))
    #expect(enclosure.parts[0].strokes == [0, 1, 7])
    #expect(enclosure.parts[1].symbol == "玉")
}

@Test func exposureDoesNotGrade() throws {
    let lib = try sample.get()
    var notebook = Notebook()
    let first = Mark("饭", "reveal", at: now)
    try notebook.apply(first)
    try notebook.apply(first)
    try notebook.apply(Mark("米饭", "reveal", at: now))
    #expect(notebook.seen.count == 2)
    #expect(notebook.marks.count == 2)
    #expect(notebook.today(at: now) == 1)
    #expect(notebook.nextReview(of: "饭") == nil)
    #expect(lib.start(in: lib.places[0], excluding: notebook.seen) == "米")
    let preview = notebook.preview("饭", now: now)
    #expect(preview.count == 4)
    #expect(try #require(preview[.easy]) > #require(preview[.again]))
    try notebook.apply(Mark("饭", "rate", value: 1, at: now))
    let next = try #require(notebook.nextReview(of: "饭"))
    #expect(next == preview[.again])
    #expect(notebook.due(at: now, in: lib).isEmpty)
    #expect(notebook.due(at: next, in: lib) == ["饭"])
    try notebook.apply(Mark("饭", "rate", value: 3, at: next))
    #expect(notebook.due(at: next, in: lib).isEmpty)
    #expect(notebook.nextReview(of: "米饭") == nil)
    #expect(throws: NotebookError.invalidBackup) { try notebook.apply(Mark("米饭", "rate", value: 8)) }
}

@Test func notebookRoundTripAndForwardCompatibility() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    for (i, action) in ["reveal", "save", "future", "rate"].enumerated() {
        try Notebook.append(Mark("车", action, value: action == "rate" ? 4 : nil,
                                 at: now.addingTimeInterval(Double(i))), to: root)
    }
    var loaded = try Notebook(directory: root)
    let data = try loaded.backup()
    try loaded.apply(Mark("车", "remove", at: now.addingTimeInterval(10)))
    let copy = try loaded.merging(data)
    #expect(copy.marks.count == 5)
    #expect(copy.saved.isEmpty)
    #expect(copy.nextReview(of: "车") == loaded.nextReview(of: "车"))
    try copy.write(to: root)
    #expect(try Notebook(directory: root).marks == copy.marks)
    #expect(throws: (any Error).self) { try copy.merging(Data("{}".utf8)) }
}

private func remoteFiles(edition: Int, corrupt: Bool = false) throws -> [String: Data] {
    var manifest = try #require(JSONSerialization.jsonObject(with: Data(contentsOf:
        bundle.appendingPathComponent("current.json"))) as? [String: Any])
    manifest["edition"] = edition
    var files = try #require(manifest["files"] as? [String: Any])
    var reader = try Data(contentsOf: bundle.appendingPathComponent("reader.json"))
    reader.append(Data(repeating: 32, count: edition % 16 + 1))
    files["reader"] = ["size": reader.count, "sha256": Resource.digest(reader)]
    manifest["files"] = files
    if corrupt { reader.append(32) }
    return ["current": try JSONSerialization.data(withJSONObject: manifest), "reader": reader]
}

@Test func lastKnownGoodEdition() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let edition = try sample.get().edition
    let files = try remoteFiles(edition: edition + 1)
    let shelf = Shelf(bundled: bundle, cache: root) { name, _ in
        guard let bytes = files[name] else { throw PackError.download }
        return bytes
    }
    #expect(try await shelf.open().edition == edition)
    let one = try await shelf.refresh()?.edition
    #expect(one == edition + 1)
    let persisted = try Edition.decode(Data(contentsOf: root.appendingPathComponent("current.json")))
    #expect(persisted.edition == edition + 1)
    for (name, spec) in persisted.files {
        let blob = root.appendingPathComponent(spec.sha256 + ".json")
        let bytes = try Data(contentsOf: blob)
        try spec.check(bytes, name: name)
    }
    let second = try await shelf.refresh()?.edition
    #expect(second == nil)
    let broken = try remoteFiles(edition: edition + 2, corrupt: true)
    let bad = Shelf(bundled: bundle, cache: root) { name, _ in broken[name] ?? Data() }
    await #expect(throws: PackError.damaged("reader")) { try await bad.refresh() }
    #expect(try await bad.open().edition == edition + 1)
    let offline = Shelf(bundled: bundle, cache: root) { _, _ in throw PackError.download }
    #expect(try await offline.open().edition == edition + 1)
    try Data("broken".utf8).write(to: root.appendingPathComponent("current.json"))
    #expect(try await offline.open().edition == edition)
}

@Test func readASign() throws {
    let lib = try sample.get()
    let sign = "牛肉面 28元\n蛋炒饭 18元→换乘二号线"
    let spans = lib.segments(in: sign)
    #expect(spans.map(\.text).joined() == sign)
    #expect(spans.filter(\.known).map(\.text) == ["牛肉面", "元", "蛋炒饭", "元", "换乘", "二号线"])
    #expect(lib.segments(in: "🧭 abc 123").allSatisfy { !$0.known })
    #expect(lib.segments(in: "出\n口").count == 3)
    #expect(lib.segments(in: "请先下后上").count == 1)
    #expect(lib.segments(in: "").isEmpty)
}

@Test func pricesStayWithDishes() throws {
    let lib = try sample.get()
    let rows = lib.signMatches(lib.segments(in: "牛肉面 28元   蛋炒饭 18元\n米饭 ¥3.50\n换乘二号线"))
    #expect(rows.map(\.key) == ["牛肉面", "蛋炒饭", "米饭", "换乘", "二号线"])
    #expect(rows.map(\.price) == ["28元", "18元", "¥3.50", nil, nil])
    #expect(lib.signMatches(lib.segments(in: "牛肉面\n28元")).first?.price == nil)
    #expect(lib.signMatches(lib.segments(in: "行李 28")).first?.price == nil)
    #expect(lib.inside("牛肉面") == ["牛肉"])
    #expect(lib.inside("蛋炒饭") == ["炒饭"])
}

@Test func contextualSensesAndExamples() throws {
    let lib = try sample.get()
    for (text, index, target) in [("理发店", 1, "hair"), ("音乐", 1, "music"), ("有空房吗", 1, "vacant"),
                                  ("快递柜", 2, "locker, cabinet"), ("柜台", 0, "counter"),
                                  ("一举两得", 3, "gain"), ("狐假虎威", 1, "borrow")] {
        let item = try #require(lib.items[text])
        #expect(lib.meaning(of: item, at: index) == target)
    }
    #expect(lib.items["有空房吗"]?.displayReading == "yǒu kōng fáng ma")
    #expect(lib.items["有空常回来"]?.displayReading == "yǒu kòng cháng huí lái")
    for entry in lib.items.values where entry.kind == .idiom {
        #expect(entry.example?.sentence.contains(entry.text) == true)
    }
}

@Test func hearingBeforeReading() throws {
    let lib = try sample.get()
    #expect(lib.familiarPositions(in: "来一碗牛肉面", seen: ["牛肉面", "米饭"]) == [3, 4, 5])
    #expect(lib.familiarPositions(in: "来一碗牛肉面", seen: ["来", "一", "牛肉面"]) == [0, 1, 3, 4, 5])
    #expect(lib.familiarPositions(in: "一心一意", seen: ["一"]) == [0, 2])
    #expect(lib.familiarPositions(in: "炒饭", seen: []).isEmpty)
    #expect(lib.familiarPositions(in: "炒饭", seen: ["炒饭"]) == [0, 1])
    #expect(lib.familiarPositions(in: "牛肉面", seen: ["牛肉面包"]).isEmpty)
}

@Test func tappedSyllableIsPositional() throws {
    let library = try sample.get()
    for (text, first, second) in [("妈妈", "mā", "ma"), ("谢谢", "xiè", "xie")] {
        let word = try #require(library.items[text])
        let letter = String(text.prefix(1))
        let a = try #require(word.position(of: letter, at: 0))
        let b = try #require(word.position(of: letter, at: 1))
        #expect(word.syllables[a] == first)
        #expect(word.syllables[b] == second)
        #expect(word.position(of: letter, at: -1) == 0)
        #expect(word.position(of: "米", at: 0) == nil)
    }
    let term = try #require(library.items["牛肉面"])
    #expect(term.position(of: "面", at: 1) == 2)
}

@Test func interruptedAppendRecoversWithoutDroppingHistory() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let file = root.appendingPathComponent("marks.ndjson")
    let original = Mark("字", "save", at: now)
    try Notebook.append(original, to: root)
    let good = try Data(contentsOf: file)
    let torn = good + Data("{\"text\":\"饭\"".utf8)
    try torn.write(to: file)
    let loaded = try Notebook(directory: root)
    #expect(loaded.recoveredTail)
    #expect(loaded.marks == [original])
    let files = try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
    let prior = try #require(files.first { $0.lastPathComponent.hasPrefix("prior-") })
    #expect(try Data(contentsOf: prior) == torn)

    let next = Mark("米", "reveal", at: now.addingTimeInterval(30))
    try Notebook.append(next, to: root)
    #expect(try Notebook(directory: root).marks == [original, next])
    try good.dropLast().write(to: file)
    #expect(try Notebook(directory: root).marks == [original])
    try Notebook.append(next, to: root)
    #expect(try Notebook(directory: root).marks == [original, next])
}

@Test func interiorCorruptionAndFutureFormatsNeedExplicitRestore() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let file = root.appendingPathComponent("marks.ndjson")
    try Notebook.append(Mark("书", "save", at: now), to: root)
    let copy = try Notebook(directory: root)
    let good = try Data(contentsOf: file)
    let bad = good + Data("{bad\n".utf8) + good
    for data in [good + Data("{}".utf8), bad] {
        try data.write(to: file)
        #expect(throws: (any Error).self) { try Notebook(directory: root) }
        #expect(try Data(contentsOf: file) == data)
    }
    try copy.write(to: root, preservingOriginal: true)
    #expect(try Notebook(directory: root).saved == ["书"])
    let files = try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
    let prior = try #require(files.first { $0.lastPathComponent.hasPrefix("prior-") })
    #expect(try Data(contentsOf: prior) == bad)
}

@Test func glossesFollowTheWordAtTheTappedPosition() throws {
    let lib = try sample.get()
    let cases = [
        ("奶奶", 0, "paternal grandmother"), ("奶奶", 1, "paternal grandmother"),
        ("外公", 1, "grandfather"), ("姥爷", 0, "maternal side"), ("女儿", 1, "child"),
        ("我看不懂", 2, "can’t, unable to"), ("我在路上", 3, "on, along"),
        ("请随手关门", 3, "close"), ("可以打包吗", 2, "pack"), ("行李寄存", 0, "travel"),
        ("衣服", 1, "clothes"), ("单人间", 0, "single"), ("一点儿", 2, "r-colored ending"),
        ("煎饼果子", 2, "part of 果子, fried dough"), ("不远千里", 3, "a unit of distance"),
        ("有大一点的吗", 4, "a bigger one"), ("有空房吗", 1, "vacant")
    ]
    for (term, offset, gloss) in cases {
        let entry = try #require(lib.items[term])
        #expect(lib.meaning(of: entry, at: offset) == gloss, "Wrong gloss in \(term)")
    }
    #expect(lib.items["哪儿"]?.displayReading == "nǎr")
    #expect(lib.items["一点儿"]?.displayReading == "yī diǎnr")
}

@Test func simplifiedShortcutsStaySeparateFromSourceClaims() throws {
    let lib = try sample.get()
    for (key, symbol) in [("尝", "云"), ("药", "约"), ("点", "灬"), ("象", "豕"), ("员", "贝"), ("辣", "束")] {
        let part = try #require(lib.brush(for: key)?.parts.first { $0.symbol == symbol })
        #expect(part.role == .shape)
        #expect(part.hint != nil)
    }
    #expect(lib.labels["兴"]?.reading == "xīng")
    #expect(lib.labels["干"]?.reading == "gān")
}

@Test func aSecondContextForEveryCharacter() throws {
    let lib = try sample.get()
    for ch in lib.characters {
        let examples = Set(lib.uses[ch] ?? [])
        #expect(examples.count >= 2, "Give \(ch) another distinct expression")
        #expect(examples.allSatisfy { $0.count > 1 && $0.contains(ch) })
    }
    #expect(lib.uses["虾"]?.contains("虾仁炒饭") == true)
    #expect(lib.uses["虾"]?.contains("虾仁") == true)
    #expect(lib.uses["妈"]?.contains("爸妈") == true)
    #expect(lib.uses["株"]?.contains("守株待兔") == true)
    #expect(lib.uses["株"]?.contains("一株树") == true)
    #expect(lib.inside("虾仁炒饭").contains("炒饭"))
    #expect(lib.near("米饭").contains("虾仁炒饭"))
    #expect(lib.near("换乘").contains("同站换乘"))
    let rows = lib.signMatches(lib.segments(in: "虾仁炒饭 29元\n酸辣土豆丝 ¥12"))
    #expect(rows.map(\.key) == ["虾仁炒饭", "酸辣土豆丝"])
    #expect(rows.map(\.price) == ["29元", "¥12"])
}

@Test func soundAndMeaningTravelTogether() throws {
    let lib = try sample.get()
    for (text, index, sound, gloss) in [
        ("处方", 0, "chǔ", "prescribe"), ("取药处", 2, "chù", "place"),
        ("交通堵塞", 3, "sè", "blocked"), ("大家都来了", 2, "dōu", "all"),
        ("吹头发", 2, "fa", "hair"), ("理发师", 1, "fà", "hair"),
        ("看着", 1, "zhe", "continuing action"), ("着急", 0, "zháo", "become, feel"),
        ("时刻表", 2, "biǎo", "table, chart"), ("我听得懂", 2, "de", "can, able to"),
        ("目的地", 1, "dì", "target"), ("记牢", 1, "láo", "firmly"),
        ("对牛弹琴", 3, "qín", "zither"), ("弹琴", 1, "qín", "piano or stringed instrument")
    ] {
        let entry = try #require(lib.items[text])
        #expect(entry.syllables[index] == sound, "\(text) pronunciation")
        #expect(lib.meaning(of: entry, at: index) == gloss, "\(text) context")
    }
    #expect(lib.items["我在这儿"]?.displayReading == "wǒ zài zhèr")
    #expect(lib.familiarPositions(in: "你爸妈好吗", seen: ["爸妈"]) == [1, 2])
}

@Test func twoReadingsOfTheSameCharacter() throws {
    let lib = try sample.get()
    let phrase = try #require(lib.items["我还没还书"])
    #expect(phrase.syllables == ["wǒ", "hái", "méi", "huán", "shū"])
    let still = try #require(phrase.position(of: "还", at: 1))
    let giveBack = try #require(phrase.position(of: "还", at: 3))
    #expect(lib.meaning(of: phrase, at: still) == "still")
    #expect(lib.meaning(of: phrase, at: giveBack) == "give back, return")
    #expect(lib.familiarPositions(in: phrase.text, seen: ["还书"]) == [3, 4])
    #expect(lib.inside(phrase.text).contains("还书"))
    for (text, index, sound, gloss) in [
        ("睡觉", 1, "jiào", "sleep, nap"), ("觉得", 0, "jué", "feel, think"),
        ("你早点睡", 1, "zǎo", "early"), ("我睡不着", 2, "bu", "can’t"),
        ("我得重新打包", 1, "děi", "have to"), ("得到", 0, "dé", "gain"),
        ("你说得对", 2, "de", "links a verb to a description"),
        ("变更", 1, "gēng", "change"), ("更早", 0, "gèng", "more, even more"),
        ("列车长", 2, "zhǎng", "person in charge"), ("超重", 1, "zhòng", "heavy, weight"),
        ("重庆北", 0, "chóng", "part of 重庆, Chongqing"), ("好学", 0, "hào", "like, enjoy"),
        ("味道", 1, "dao", "part of 味道, taste or smell"), ("等一等", 2, "děng", "wait"),
        ("还有一个问题", 5, "tí", "question"), ("我有个问题", 3, "wèn", "ask"),
        ("小时候", 0, "xiǎo", "little, young"), ("这道菜有肉吗", 1, "dào", "measure word for dishes")
    ] {
        let word = try #require(lib.items[text])
        #expect(word.syllables[index] == sound, "\(text) pronunciation")
        #expect(lib.meaning(of: word, at: index) == gloss, "\(text) meaning")
    }
}

@Test func aSichuanMenuAndAFamilyMessage() throws {
    let lib = try sample.get()
    let lines = lib.signMatches(lib.segments(in: "水煮鱼 38元\n鱼香茄子 ¥22\n干锅花菜 26元"))
    #expect(lines.map(\.key) == ["水煮鱼", "鱼香茄子", "干锅花菜"])
    #expect(lines.map(\.price) == ["38元", "¥22", "26元"])
    #expect(Set(lib.inside("鱼香茄子")) == ["鱼香", "茄子"])
    #expect(lib.items["我小时候常听这首歌"]?.kind == .phrase)
    #expect(lib.familiarPositions(in: "我小时候常听这首歌", seen: ["小时候", "这首歌"]) == [1, 2, 3, 6, 7, 8])
    #expect(lib.items["一见如故"]?.example?.sentence.contains("一见如故") == true)
    #expect(lib.items["一见如故"]?.source == "moe261")
}

@Test func teaAndHotPotOrders() throws {
    let lib = try sample.get()
    let menu = "鲜虾肠粉 16元\n皮蛋瘦肉粥 ¥21\n鸳鸯锅 42元\n毛肚 32元\n肥牛卷 28元"
    let orders = lib.signMatches(lib.segments(in: menu))
    #expect(orders.map(\.key) == ["鲜虾肠粉", "皮蛋瘦肉粥", "鸳鸯锅", "毛肚", "肥牛卷"])
    #expect(orders.map(\.price) == ["16元", "¥21", "42元", "32元", "28元"])
    #expect(Set(lib.inside("皮蛋瘦肉粥")).isSuperset(of: ["皮蛋", "瘦肉"]))
    let rolls = try #require(lib.items["鲜虾肠粉"])
    let offal = try #require(lib.items["鸭肠"])
    #expect(lib.meaning(of: rolls, at: 2) == "tube shape of the rice roll")
    #expect(lib.meaning(of: offal, at: 1) == "intestine")
    #expect(lib.familiarPositions(in: "来两笼虾饺", seen: ["虾饺"]) == [3, 4])
    #expect(Set(lib.families["昜"] ?? []).isSuperset(of: ["汤", "肠", "场"]))
    #expect(lib.forms["蘸"]?.parts.allSatisfy { $0.role == .shape } == true)
}

@Test func aNewReadingOrAShiftInMeaning() throws {
    let lib = try sample.get()
    for (text, index, sound, sense) in [
        ("毛肚", 1, "dǔ", "animal stomach, tripe"), ("肚子好饿", 0, "dù", "belly"),
        ("我们在北京转机", 5, "zhuǎn", "change, transfer"), ("行李转盘", 2, "zhuàn", "spin"),
        ("你来接我吗", 2, "jiē", "pick up"), ("怎么没接电话", 3, "jiē", "answer"),
        ("接驳车", 0, "jiē", "connect"), ("请选择目的地", 4, "dì", "target")
    ] {
        let entry = try #require(lib.items[text])
        #expect(entry.syllables[index] == sound, "\(text) pronunciation")
        #expect(lib.meaning(of: entry, at: index) == sense, "\(text) context")
    }
    let line = "上海虹桥 → 浦东机场\n行李转盘 6\n免费接驳车"
    let signs = lib.signMatches(lib.segments(in: line))
    #expect(signs.map(\.key) == ["上海虹桥", "浦东机场", "行李转盘", "免费接驳车"])
    #expect(signs.allSatisfy { $0.price == nil })
    #expect(lib.forms["载"]?.parts.map(\.symbol) == ["十", "车", "戈"])
    #expect(lib.forms["截"]?.parts.map(\.symbol) == ["十", "隹", "戈"])
    #expect(lib.forms["载"]?.parts.last?.strokes == [2, 7, 8, 9])
    #expect(lib.forms["截"]?.parts.last?.strokes == [2, 11, 12, 13])
}

@Test func hearTheDifferenceInTheMiddle() throws {
    let lib = try sample.get()
    let text = "我听得懂但是看不懂"
    let phrase = try #require(lib.items[text])
    #expect(phrase.syllables == ["wǒ", "tīng", "de", "dǒng", "dàn", "shì", "kàn", "bu", "dǒng"])
    #expect(lib.meaning(of: phrase, at: 2) == "can, able to")
    #expect(lib.meaning(of: phrase, at: 7) == "can’t, unable to")
    #expect(lib.familiarPositions(in: text, seen: ["听得懂", "看不懂"]) == [1, 2, 3, 6, 7, 8])
    #expect(Set(lib.inside(text)).isSuperset(of: ["听得懂", "看不懂"]))
    #expect(lib.near(text).contains("听得懂") && lib.near(text).contains("看不懂"))
    for (key, index, syllable) in [
        ("我听不懂", 2, "bu"), ("我看不懂", 2, "bu"), ("听不见", 1, "bu"),
        ("你累不累", 2, "bu"), ("行不行", 1, "bu"), ("不要辣", 0, "bù"),
        ("读一读", 1, "yi"), ("等一等", 1, "yi"), ("第一笔", 1, "yī"),
        ("眼睛的睛", 1, "jing"), ("眼睛的睛", 3, "jīng"),
        ("李先生", 0, "lǐ"), ("行李", 1, "li")
    ] {
        let item = try #require(lib.items[key])
        #expect(item.syllables[index] == syllable, "Sound in \(key)")
    }
}

@Test func spellingANameAloud() throws {
    let lib = try sample.get()
    let question = try #require(lib.items["弓长张还是立早章"])
    #expect(question.syllables == ["gōng", "cháng", "zhāng", "hái", "shi", "lì", "zǎo", "zhāng"])
    #expect(lib.meaning(of: question, at: 2) == "surname Zhang")
    #expect(lib.meaning(of: question, at: 7) == "surname Zhang")
    #expect(lib.meaning(of: question, at: 3) == "part of 还是, or")
    #expect(Set(lib.inside(question.text)) == ["弓长张", "还是", "立早章"])
    #expect(lib.near("弓长张").contains("立早章"))
    #expect(lib.forms["张"]?.parts.map(\.symbol) == ["弓", "长"])
    #expect(lib.forms["章"]?.parts.map(\.symbol) == ["立", "早"])
    #expect(lib.forms["章"]?.parts.map(\.role) == [.shape, .shape])
    #expect(lib.forms["胡"]?.parts.last?.symbol == "⺼")
    #expect(lib.forms["王"]?.parts.map(\.strokes) == [[0, 1, 3], [2]])
    #expect(lib.forms["许"]?.parts.first?.symbol == "讠")
    #expect(lib.items["陈"]?.source == "陳")
    #expect(lib.items["吴"]?.source == "吳")
}

@Test func figurativeExpressionsReadWordByWord() throws {
    let lib = try sample.get()
    let guides = lib.collections.filter(\.figurative)
    #expect(guides.count == 10)
    let vinegar = try #require(lib.items["吃醋"])
    #expect(vinegar.kind == .figure)
    #expect(lib.literally(vinegar) == ["eat", "vinegar"])
    // The vinegar is a later retelling: the earliest version only has poison.
    #expect(vinegar.told == true && vinegar.source == "zdic")
    #expect(lib.items["马大哈"]?.told == nil && lib.items["马大哈"]?.history != nil)
    #expect(lib.items["背黑锅"]?.reading.hasPrefix("bēi") == true)
    for text in guides.flatMap(\.terms) {
        let item = try #require(lib.items[text])
        #expect(item.kind == .figure)
        #expect(item.example?.sentence.contains(text) == true)
        #expect(lib.literally(item).allSatisfy { !$0.isEmpty })
    }
    // A figure stays out of the chengyu collections and the reverse.
    #expect(lib.collections.filter { !$0.figurative }.flatMap(\.terms).allSatisfy { lib.items[$0]?.kind == .idiom })
    #expect(lib.uses["醋"]?.contains("吃醋") == true)
    // Every figure has an edited literal picture for the hint before pinyin.
    #expect(guides.flatMap(\.terms).allSatisfy { lib.picture(for: $0) != nil })
}

@Test func sceneWordsCanReadInPieces() throws {
    let lib = try sample.get()
    let soon = try #require(lib.items["马上"])
    #expect(soon.kind == .word && soon.literal == true && soon.readsInPieces)
    #expect(lib.literally(soon) == ["horse", "on"])
    #expect(lib.items["东西"]?.reading == "dōng xi")
    #expect(lib.items["米饭"]?.readsInPieces == false)
    // The pieces belong to 马上 itself; a longer phrase reads it as a unit.
    #expect(lib.items["我马上下来"]?.senses?[1] == "part of 马上, right away")
    #expect(lib.items["加油站"]?.senses?.first == "add")
    for item in lib.items.values where item.literal == true {
        #expect(lib.literally(item).allSatisfy { !$0.isEmpty })
    }
}
