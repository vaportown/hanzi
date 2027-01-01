import Foundation
import Testing
import AmbientKit
@testable import HanziKit

private let phraseDay = Date(timeIntervalSince1970: 1_800_000_000)

@Test func phrasebooksCoverCompleteExchangesAndTwoPerformableScripts() throws {
    let sections = PhraseSection.all
    let turns = sections.flatMap(\.turns)
    #expect(sections.count == TaiwanFiles.rows("PhraseSections").count)
    #expect(Set(sections.map(\.id)).count == 36)
    #expect(Set(turns.map(\.id)).count == turns.count)
    #expect(Phrasebook.wedding.sections.flatMap(\.turns).count == 125)
    #expect(Phrasebook.everyday.sections.flatMap(\.turns).count == 95)
    #expect(sections.filter(\.isSpeech).map(\.id) == ["toast", "vows"])
    #expect(sections.allSatisfy { !$0.title.isEmpty && !$0.detail.isEmpty && $0.turns.count >= 5 })
    #expect(Phrasebook.wedding.speech(.taiwan) == .mainland)
    #expect(Phrasebook.everyday.speech(.taiwan) == .taiwan)
    for section in sections {
        for turn in section.turns {
            #expect(turn.id.hasPrefix(section.id + "."))
            #expect(turn.cue == nil ? section.isSpeech : !section.isSpeech)
            #expect(turn.book == section.book)
            #expect(turn.cue?.mainland != turn.reply.mainland)
            #expect(turn.book != .wedding || !turn.hasRegionalWording)
            #expect(PhraseTurn.find(turn.id)?.section == section.id)
        }
    }
    let lines = turns.flatMap { [$0.cue, $0.reply].compactMap { $0 } }
    #expect(lines.count == 427 && lines.count == TaiwanFiles.rows("Phrases").count)
    #expect(lines.compactMap(\.taiwan).count == 30)
    let taiwan = lines.compactMap(\.taiwan)
    let all = lines.map(\.mainland) + taiwan
    var glyphs = Set<Character>()
    for line in all {
        let writing = try #require(line.writing, "\(line.simplified) \(line.pinyin)")
        let bopomofo = try #require(line.zhuyin, "\(line.pinyin)")
        #expect(line.pinyin.split(separator: " ").count == bopomofo.split(separator: " ").count)
        #expect(line.simplified.filter { !$0.isLetter || $0.isASCII } ==
                line.traditional.filter { !$0.isLetter || $0.isASCII })
        #expect(line.pinyin.filter { $0.isUppercase } == line.simplified.filter { $0.isUppercase })
        #expect(!line.english.isEmpty)
        glyphs.formUnion(writing.traditional)
        glyphs.formUnion(writing.simplified)
    }
    let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    let library = try Library.bundled(at: folder.appendingPathComponent("Library"))
    for glyph in glyphs {
        let brush = try #require(library.writingModel(String(glyph)), "\(glyph)")
        #expect(!brush.paths.isEmpty && !brush.bounds.isEmpty)
        #expect(brush.parts.flatMap(\.strokes).sorted() == Array(brush.paths.indices))
    }
}

@Test func classicWishesAreHeardAndTactfulRepliesArePracticed() throws {
    let wedding = Phrasebook.wedding.sections.flatMap(\.turns)
    let incoming = wedding.compactMap { $0.cue?.mainland.simplified }.joined()
    for text in ["恭喜恭喜", "新婚快乐", "百年好合", "永结同心", "白头偕老", "琴瑟和鸣",
                 "比翼双飞", "珠联璧合", "喜结连理", "佳偶天成", "喜结良缘", "花好月圆", "早生贵子", "交换戒指", "入场", "敬酒"] {
        #expect(incoming.contains(text), "\(text)")
    }
    let said = wedding.map(\.reply.mainland.simplified).joined()
    for text in ["借您吉言", "哈尔滨站还是哈尔滨西站", "锅包肉", "妈，请喝茶", "我是今天的新郎", "我愿意", "以茶代酒", "不用喝完"] {
        #expect(said.contains(text), "\(text)")
    }
    #expect(!said.contains("早生贵子"))
    #expect(PhraseTurn.find("classics.tact")?.cue?.mainland.pinyin.hasSuffix("guì zǐ") == true)
    #expect(PhraseTurn.find("classics.tact")?.reply.mainland.pinyin.hasSuffix("zhào zhāng xiàng ba") == true)
    #expect(PhraseTurn.find("arrival.lost")?.reply.mainland.traditional.hasPrefix("別著急") == true)
    #expect(PhraseTurn.find("pickup.shoe")?.reply.mainland.traditional.contains("一隻") == true)
    #expect(PhraseTurn.find("ceremony.promise")?.reply.mainland.traditional == "我願意。")
}

@Test func regionalLessonsKeepWordingVoiceAndPrintedCharactersTogether() throws {
    let intro = try #require(PhraseTurn.find("job.role"))
    #expect(intro.reply.line(.mainland).traditional == "我是軟件工程師。")
    #expect(intro.reply.line(.taiwan).traditional == "我是軟體工程師。")
    #expect(intro.reply.line(.taiwan).simplified == "我是软体工程师。")
    #expect(intro.reply.line(.taiwan).pinyin.contains("ruǎn tǐ"))
    let metro = try #require(PhraseTurn.find("metro.station")?.reply)
    #expect(metro.line(.taiwan).traditional == "我要搭捷運。")
    #expect(metro.line(.taiwan).pinyin.contains("dā jié yùn"))
    #expect(metro.line(.mainland).simplified == "我要坐地铁。")
    let ai = try #require(PhraseTurn.find("job.ai")?.reply.line(.taiwan))
    let writing = try #require(ai.writing)
    #expect(writing.traditional == "我做相關的工作")
    #expect(writing.readings[2] == "xiāng")
    #expect(ai.zhuyin?.contains(" AI ") == true)
}

@Test func phraseSearchFindsEitherSideAndOpensTheMatchingRegionalWording() throws {
    for term in ["bainianhaohe", "bǎi nián hǎo hé", "百年好合", "ㄅㄞˇ ㄋㄧㄢˊ ㄏㄠˇ ㄏㄜˊ", "lifetime"] {
        #expect(PhraseSearch.results(term, speech: .taiwan).contains { $0.id == "wishes.hundred" && $0.region == .mainland })
    }
    for query in ["軟體工程師", "软体工程师", "ruǎn tǐ gōng chéng shī"] {
        #expect(PhraseSearch.results(query, speech: .mainland).contains { $0.id == "job.role" && $0.region == .taiwan })
    }
    #expect(PhraseSearch.results("软件工程师", speech: .taiwan).first?.region == .mainland)
    // 星期 has the same printed characters in each region.
    func friday(_ term: String, _ voice: StudyPreferences.Speech) -> StudyPreferences.Speech? {
        PhraseSearch.results(term, speech: voice).first { $0.id == "time.friday" }?.region
    }
    #expect(friday("xīng qí", .mainland) == .taiwan)
    #expect(friday("XĪNGQĪ", .taiwan) == .mainland)
    #expect(friday("xing qi", .taiwan) == .taiwan)
    #expect(friday("星期", .mainland) == .mainland)
    #expect(PhraseSearch.results("捷运", speech: .mainland).first?.region == .taiwan)
    #expect(PhraseSearch.results("地铁", speech: .taiwan).first?.region == .mainland)
    #expect(!PhraseSearch.results("AI", speech: .taiwan).contains { $0.turn.book == .wedding })
    #expect(PhraseSearch.results("AI", speech: .taiwan).map(\.id) == ["job.ai", "job.use"])
    #expect(PhraseSearch.results("ai", speech: .mainland).map(\.id) == PhraseSearch.results("AI", speech: .mainland).map(\.id))
    #expect(PhraseSearch.results("ài", speech: .mainland).contains { $0.turn.book == .wedding })
    for query in ["language model", "retrieval", "code review", "debugging", "模型", "程式碼", "隱私", "評估"] {
        #expect(PhraseSearch.results(query, speech: .mainland).isEmpty)
    }
    #expect(PhraseSearch.results("zzzzzz", speech: .mainland).isEmpty)
    #expect(PhraseSearch.results("", speech: .mainland, saved: []).isEmpty)
}

@Test func brokenPairsNeverPresentTheWrongAnswer() throws {
    let section = [try #require(TaiwanFiles.rows("PhraseSections").first)]
    let rows = Array(TaiwanFiles.rows("Phrases").prefix(4))
    #expect(PhraseSection.parse(section, lines: rows).first?.turns.count == 2)
    #expect(PhraseSection.parse(section, lines: [rows[0]]).isEmpty)
    #expect(PhraseSection.parse(section, lines: [rows[0], rows[3]]).isEmpty)
    #expect(PhraseSection.parse(section, lines: [rows[1], rows[0]]).isEmpty)
    var partial = rows
    partial[0][6] = "未完成"
    #expect(PhraseSection.parse(section, lines: partial).isEmpty)
}

@Test func phraseReviewPreservesOtherQueuesAndRejectsStaleAndEarlyAnswers() throws {
    let turn = try #require(PhraseTurn.find("metro.station"))
    let word = try #require(Taiwan.terms(in: .travel).first)
    var record = CourseRecord(privateStudy: false)
    let recordedWord = record.rate(word, .good, at: phraseDay)
    #expect(recordedWord)
    let originalDue = record.due(word.id)
    let originalRevision = record.vocabularyRevision
    let key = turn.key(.taiwan)
    #expect(record.phraseQueue(.everyday, speech: .taiwan, at: phraseDay, dueOnly: true).isEmpty)
    record.save(turn)
    #expect(record.phraseQueue(.everyday, speech: .taiwan, at: phraseDay).first?.id == turn.id)
    #expect(record.due(key) == nil)
    let first = record.rate(turn, speech: .taiwan, prior: nil, .good, at: phraseDay)
    #expect(first)
    let review = try #require(record.due(key))
    let prior = try #require(record.revision(key))
    let early = record.rate(turn, speech: .taiwan, prior: prior, .again, at: phraseDay)
    #expect(!early)
    #expect(record.phraseQueue(.everyday, speech: .taiwan, at: review, dueOnly: true).map(\.id) == [turn.id])
    #expect(record.due(turn.key(.mainland)) == nil)
    #expect(record.phraseQueue(.everyday, speech: .mainland, at: review, dueOnly: true).isEmpty)
    #expect(record.phraseQueue(.wedding, speech: .mainland, at: review, dueOnly: true).isEmpty)
    let stale = record.rate(turn, speech: .taiwan, prior: nil, .easy, at: review)
    #expect(!stale)
    let onTime = record.rate(turn, speech: .taiwan, prior: prior, .good, at: review)
    #expect(onTime)
    #expect(record.revision(key) != prior)
    let copy = try JSONDecoder().decode(CourseRecord.self, from: JSONEncoder().encode(record))
    #expect(copy.due(key) == record.due(key))
    #expect(copy.due(word.id) == originalDue && copy.vocabularyRevision == originalRevision)
    #expect(copy.ambientWords(savedOnly: false).allSatisfy { $0.target != key })
    #expect(PublicQuiz.byTarget[key] == nil)
    #expect(PhraseSearch.results("", speech: .mainland, saved: copy.savedWords).map(\.id) == [turn.id])
    record.save(turn)
    #expect(!record.savedWords.contains(turn.bookmark) && record.due(key) != nil)
    var personal = CourseRecord(privateStudy: true)
    personal.save(turn)
    let invalid = personal.rate(turn, speech: .mainland, prior: nil, .good, at: phraseDay)
    #expect(!invalid)
    #expect(personal.savedWords.isEmpty && personal.practicing.isEmpty)
    #expect(personal.phraseQueue(.everyday, speech: .mainland).isEmpty)
    let shared = try #require(PhraseTurn.find("wishes.happy"))
    #expect(shared.key(.mainland) == shared.key(.taiwan))
}

@Test func firstRepliesAreShortVariedAndSafeForReturningLearners() throws {
    var book = CourseRecord(privateStudy: false)
    let everyday = book.phraseQueue(.everyday, speech: .taiwan)
    #expect(everyday.map(\.id).prefix(5) == ["understand.slow", "order.meal", "street.way", "metro.station", "checkout.card"])
    #expect(everyday.count == 95)
    #expect(everyday.filter { $0.section == "job" }.count == 5)
    let essentials = book.phraseQueue(.wedding, speech: .mainland)
    #expect(essentials.count == 6 && essentials.allSatisfy { $0.section == "welcome" })
    for turn in everyday + essentials {
        for region in StudyPreferences.Speech.allCases {
            #expect(turn.reply.line(region).traditional.filter(\.isLetter).count <= 9)
        }
    }
    let classic = try #require(PhraseTurn.find("wishes.hundred"))
    book.save(classic)
    #expect(book.phraseQueue(.wedding, speech: .mainland).first?.id == classic.id)
    #expect(PhraseTurn.find("intro.role") == nil)
    #expect(PhraseSearch.results("", speech: .taiwan, saved: ["phrase.intro.role"]).isEmpty)
}
