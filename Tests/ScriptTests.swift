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
    #expect(lib.key(for: "髮") == "发")
    #expect(lib.search("麵").first == "面")
    #expect(lib.writingModel("飯")?.paths.count != lib.writingModel("饭")?.paths.count)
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
