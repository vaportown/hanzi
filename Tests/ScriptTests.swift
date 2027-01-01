import Foundation
import Testing
@testable import HanziKit

private let library = Result {
    try Library.bundled(at: URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Library"))
}

@Test func everyEntryHasAlignedFormsAndEveryPrintedGlyphHasItsOwnInk() throws {
    let lib = try library.get()
    #expect(Scripts.count == lib.items.count)
    var glyphs = Set<Character>()
    for entry in lib.items.values {
        let pair = try #require(Scripts.entry(entry.text), "\(entry.text)")
        #expect(pair.traditional.count == entry.text.count)
        #expect(lib.key(for: pair.traditional) == entry.text, "\(entry.text) → \(pair.traditional)")
        #expect(entry.taiwanReading.split(separator: " ").count == entry.text.count, "\(entry.text)")
        #expect(Zhuyin.line(entry.taiwanReading) != nil, "\(entry.text) \(entry.taiwanReading)")
        glyphs.formUnion(pair.traditional)
        if let example = entry.example {
            #expect(Scripts.sentence(example.sentence)?.count == example.sentence.count)
        }
    }
    for glyph in glyphs {
        let model = try #require(lib.writingModel(String(glyph)), "\(glyph)")
        #expect(model.parts.flatMap(\.strokes).sorted() == Array(model.paths.indices))
        #expect(model.bounds.width > 0 && model.bounds.height > 0)
    }
    for passage in ReadingRoom.passages {
        for line in passage.lines {
            #expect(Scripts.sentence(line.text)?.count == line.text.count, "\(passage.id) \(line.text)")
        }
    }
    #expect(Scripts.sentence("Unseen source 飯 12") == nil)
    #expect(lib.writingModel("牛肉麵") == nil)
}

@Test func scriptChangesRespectSensesAndKeepSingleNotebookKeys() throws {
    let lib = try library.get()
    for (key, tw) in ["米":"米", "饭":"飯", "牛肉面":"牛肉麵", "对面":"對面", "头发":"頭髮",
                      "发票":"發票", "别着急":"別著急", "加面":"加麵", "素面":"素麵", "我还没还书":"我還沒還書"] {
        #expect(Scripts.traditional(key) == tw)
        #expect(lib.search(tw, limit: 1) == [key], "\(tw)")
    }
    #expect(Scripts.glyph("面", within: .init(text: "牛肉面", index: 2)) == "麵")
    #expect(Scripts.glyph("面", within: .init(text: "对面", index: 1)) == "面")
    #expect(lib.items["头发"]?.taiwanReading == "tóu fǎ")
    #expect(lib.items["消息"]?.taiwanReading == "xiāo xí")
    #expect(lib.key(for: "捷運") != "地铁")
    #expect(lib.key(for: "站台") == lib.key(for: "站臺"))
    #expect(lib.key(for: "髮") == nil)
    #expect(lib.search("麵").first == "面")
    #expect(lib.writingModel("飯")?.paths.count != lib.writingModel("饭")?.paths.count)
}

@Test func distinctSensesNeverOpenOrGradeTheWrongStandaloneCharacter() throws {
    let lib = try library.get()
    #expect(Scripts.variants.count == 17)
    for note in Scripts.variants {
        let shown = note.line.traditional
        #expect(note.line.zhuyin != nil)
        #expect(note.line.writing != nil)
        #expect(lib.key(for: shown) == nil)
        #expect(!lib.search(shown).contains(note.line.simplified))
        let fields = lib.segments(in: shown)
        #expect(fields.first?.hasVariant == true)
        #expect(lib.signMatches(fields).isEmpty)
        let literal = PassageLine(literal: shown)
        #expect(literal.spans(in: lib).first?.known == true)
        #expect(literal.spans(in: lib).first?.key == shown)
        for glyph in shown + note.line.simplified { #expect(lib.writingModel(String(glyph)) != nil) }
    }
    for (glyph, sound) in ["髮": "fǎ", "隻": "zhī", "幹": "gàn", "皇后": "huáng hòu",
                           "干活": "gàn huó", "公里": "gōng lǐ"] {
        #expect(Scripts.variant(glyph)?.line.pinyin == sound)
    }
    let sign = "髮 頭髮 發票 幹活 乾洗 皇后 以後 公里 裡面"
    let fragments = lib.segments(in: sign)
    #expect(fragments.map(\.text).joined() == sign)
    #expect(lib.signMatches(fragments).map(\.key) == ["头发", "发票", "干洗", "以后", "里面"])
    #expect(lib.key(for: "裏") == "里")
    #expect(lib.key(for: "賬") == "账")
}

@Test func headingsAndReadingTextUseWholeTermsWithoutRewritingSigns() throws {
    let lib = try library.get()
    for place in lib.places {
        #expect((Scripts.entry(place.name)?.traditional ?? Scripts.sentence(place.name)) != nil, "\(place.id)")
        #expect(ReadingOrder.simplified.heading(place.name) == place.name)
        #expect(place.tip(in: .simplified) == place.tip)
        for word in place.tip.matches(of: /[一-鿿]+/) {
            #expect(Scripts.entry(String(word.output)) != nil, "\(word.output)")
        }
    }
    #expect(ReadingOrder.taiwan.heading("面馆") == "麵館")
    #expect(ReadingOrder.taiwan.heading("收银台") == "收銀檯")
    #expect(ReadingOrder.compare.heading("今日菜单") == "今日菜單")
    #expect(lib.places.first { $0.id == "shops" }?.tip(in: .taiwan).contains("店, 館") == true)
    for scene in ReadingRoom.passages {
        #expect(scene.shown(.simplified) == scene.text)
        #expect(scene.shown(.taiwan).count == scene.text.count)
    }
    #expect(PassageLine(literal: "今日菜单").shown(.taiwan) == "今日菜单")
}

@Test func familyMembersExamplesAndReadingsFollowThePrintedCharacter() throws {
    let lib = try library.get()
    #expect(lib.families["口"]?.contains("叶") == true)
    #expect(lib.traditionalFamilies["口"]?.contains("叶") == false)
    #expect(lib.traditionalFamilies["口"]?.contains("后") == false)
    #expect(lib.traditionalFamilies["門"]?.isEmpty == false)
    #expect(lib.traditionalFamilies["飠"]?.contains("饭") == true)
    #expect(lib.traditionalFamilies["釒"]?.isEmpty == false)
    #expect(lib.component("飠")?.full == "食")
    #expect(lib.component("釒")?.full == "金")
    #expect(lib.component("馬")?.reading == "mǎ")
    #expect(lib.component("門")?.reading == "mén")
    #expect(lib.component("髮") == nil)
    for (component, keys) in lib.traditionalFamilies {
        #expect(Set(keys).count == keys.count)
        for key in keys {
            let printed = Scripts.traditional(key)
            let model = try #require(lib.writingModel(printed))
            #expect(model.parts.contains { $0.symbol == component }, "\(component) in \(printed)")
        }
    }
    for key in lib.characters {
        let item = try #require(lib.items[key])
        let glyph = item.traditional
        if let use = lib.example(for: key, meaning: item.meaning, printed: glyph, traditional: true, taiwanVoice: true) {
            let word = try #require(lib.items[use.text])
            #expect(String(word.traditional.dropFirst(use.index).prefix(1)) == glyph)
            #expect(word.taiwanReading.split(separator: " ")[use.index] == item.taiwanReading)
        }
    }
    #expect(lib.example(for: "圳", printed: "圳", traditional: true, taiwanVoice: true)?.text != "深圳")
    #expect(lib.example(for: "烟", printed: "煙", traditional: true, taiwanVoice: true)?.text != "禁止吸烟")
}

@Test func traditionalSourceKeepsRangesPricesAndRepeatedReadings() throws {
    let lib = try library.get()
    let text = "牛肉麵 NT$120\n蛋炒飯 80元"
    let spans = lib.segments(in: text)
    #expect(spans.map(\.text).joined() == text)
    let items = lib.signMatches(spans)
    #expect(items.map(\.key) == ["牛肉面", "蛋炒饭"])
    #expect(items.map(\.price) == ["NT$120", "80元"])
    let line = PassageLine(literal: "我還沒還書。")
    #expect(line.spans(in: lib).first?.key == "我还没还书")
    #expect(line.occurrence(at: 1, in: lib) == WordOccurrence(text: "我还没还书", index: 1))
    #expect(line.occurrence(at: 3, in: lib) == WordOccurrence(text: "我还没还书", index: 3))
    #expect(!lib.segments(in: "從前門").contains { $0.key == "从前" })
}

@Test func zhuyinConvertsCitationSyllablesAndNeutralTone() {
    #expect(Zhuyin.line("niú ròu miàn") == "ㄋㄧㄡˊ ㄖㄡˋ ㄇㄧㄢˋ")
    #expect(Zhuyin.line("zhī shì zi") == "ㄓ ㄕˋ ˙ㄗ")
    #expect(Zhuyin.line("jué qū xǔ yuè nǚ") == "ㄐㄩㄝˊ ㄑㄩ ㄒㄩˇ ㄩㄝˋ ㄋㄩˇ")
    #expect(Zhuyin.line("duì xiōng yě yùn wēn") == "ㄉㄨㄟˋ ㄒㄩㄥ ㄧㄝˇ ㄩㄣˋ ㄨㄣ")
    #expect(Zhuyin.line("invalid") == nil)
}

@Test func aTraditionalPreviewAndHelpNeverConsumeAnIndependentTurn() throws {
    let first = Date(timeIntervalSince1970: 1_800_000_000)
    var practice = FormPractice()
    let original = practice.face("饭", traditional: "飯", order: .simplified, hasPriorGrade: true)
    #expect(original == FormTurn(text: "饭", preview: false))
    let preview = practice.face("饭", traditional: "飯", order: .taiwan, hasPriorGrade: true)
    #expect(preview == FormTurn(text: "飯", preview: true))
    practice.record("饭", shown: preview.text, result: nil, assisted: true, at: first)
    practice.record("饭", shown: preview.text, result: .good, assisted: true, at: first)
    #expect(practice.evidence(for: "飯")?.helped == 2)
    #expect(practice.evidence(for: "飯")?.independent == 0)
    #expect(practice.evidence(for: "饭") == nil)
    for (i, expected) in ["飯", "飯", "饭", "飯", "飯", "饭"].enumerated() {
        let visit = practice.face("饭", traditional: "飯", order: .taiwan, hasPriorGrade: true)
        #expect(!visit.preview && visit.text == expected)
        practice.record("饭", shown: visit.text, result: .good, assisted: false, at: first.addingTimeInterval(Double(i)))
    }
    #expect(practice.evidence(for: "飯")?.independent == 1)
    #expect(practice.evidence(for: "饭")?.independent == 1)
    let copied = try JSONDecoder().decode(FormPractice.self, from: JSONEncoder().encode(practice))
    #expect(copied == practice)
    #expect(copied.face("米", traditional: "米", order: .compare, hasPriorGrade: true).preview == false)
}

@Test func missesOnDifferentDaysOfferComparisonAndIndependentDaysRetireIt() {
    var practice = FormPractice()
    let date = Date(timeIntervalSince1970: 1_800_000_000)
    var taiwan = Calendar(identifier: .gregorian)
    taiwan.timeZone = TimeZone(identifier: "Asia/Taipei")!
    for (offset, score) in [Recall.again, .again, .hard, .good].enumerated() {
        let day = date.addingTimeInterval(Double(offset) * 86400)
        practice.record("头发", shown: "頭髮", result: score, assisted: false, at: day, calendar: taiwan)
        #expect(practice.contrasts.contains("頭髮") == (offset == 1 || offset == 2))
    }
    #expect(practice.evidence(for: "頭髮")?.independent == 2)
}

@Test func listeningAnswersPrintTheReviewedLineAtTheSpokenPosition() throws {
    let lib = try library.get()
    for key in lib.order {
        let prompt = lib.listeningPrompt(for: key)
        let text = prompt.spoken
        if lib.items[text] == nil {
            #expect(Scripts.sentence(text) != nil, "Missing parallel line for \(text)")
            if key.count > 1 && !text.hasPrefix(key) {
                let pinned = key + "。" + text
                #expect(Scripts.sentence(pinned) == Scripts.traditional(key) + "。" + ReadingOrder.taiwan.heading(text))
            }
        }
        if let target = prompt.occurrence {
            let line = ReadingOrder.taiwan.heading(text)
            let glyph = Scripts.glyph(key, within: target)
            #expect(String(line.dropFirst(target.index).prefix(1)) == glyph, "\(key) in \(line)")
        }
    }
    #expect(ReadingOrder.taiwan.heading("有点远") == "有點遠")
    #expect(ReadingOrder.simplified.heading("有点远") == "有点远")
    #expect(ReadingOrder.compare.heading("它是一只猫。") == "它是一隻貓。")
}
