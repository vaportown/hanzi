import Foundation
import Testing
import AmbientKit
@testable import HanziKit

private let phraseDay = Date(timeIntervalSince1970: 1_800_000_000)

@Test func phrasebooksCoverCompleteExchangesAndTwoPerformableScripts() throws {
    let sections = PhraseSection.all
    let turns = sections.flatMap(\.turns)
    #expect(sections.count == TaiwanFiles.rows("PhraseSections").count)
    #expect(Set(sections.map(\.id)).count == 37)
    #expect(Set(turns.map(\.id)).count == turns.count)
    #expect(Phrasebook.wedding.sections.flatMap(\.turns).count == 119)
    #expect(Phrasebook.engineering.sections.flatMap(\.turns).count == 110)
    #expect(sections.filter(\.isSpeech).map(\.id) == ["toast", "vows"])
    #expect(sections.allSatisfy { !$0.title.isEmpty && !$0.detail.isEmpty && $0.turns.count >= 5 })
    #expect(Phrasebook.wedding.speech(.taiwan) == .mainland)
    #expect(Phrasebook.engineering.speech(.taiwan) == .taiwan)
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
    #expect(lines.count == 445 && lines.count == TaiwanFiles.rows("Phrases").count)
    #expect(lines.compactMap(\.taiwan).count == 100)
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
    let intro = try #require(PhraseTurn.find("intro.role"))
    #expect(intro.reply.line(.mainland).traditional == "我是軟件工程師，主要做人工智能方面的工作。")
    #expect(intro.reply.line(.taiwan).traditional == "我是軟體工程師，主要做人工智慧方面的工作。")
    #expect(intro.reply.line(.taiwan).simplified == "我是软体工程师，主要做人工智慧方面的工作。")
    #expect(intro.reply.line(.taiwan).pinyin.contains("ruǎn tǐ"))
    let confirm = try #require(PhraseTurn.find("scope.confirm"))
    #expect(confirm.reply.line(.taiwan).traditional.contains("只儲存"))
    #expect(confirm.reply.line(.taiwan).pinyin.contains("zhǐ chú cún"))
    #expect(confirm.reply.line(.mainland).traditional.contains("只保存"))
    let conflict = try #require(PhraseTurn.find("review.conflict")?.cue)
    #expect(conflict.line(.mainland).pinyin.contains("chōng tū"))
    #expect(conflict.line(.taiwan).pinyin.contains("chōng tú"))
    let api = try #require(PhraseTurn.find("systems.api")?.cue?.line(.taiwan))
    let writing = try #require(api.writing)
    #expect(writing.traditional == "這個會回傳什麼")
    #expect(writing.readings[2] == "huì")
    #expect(api.zhuyin?.contains(" API ") == true)
    #expect(PhraseTurn.find("bugs.logs")?.reply.taiwan?.pinyin.contains("sì fú qì") == true)
}

@Test func phraseSearchFindsEitherSideAndOpensTheMatchingRegionalWording() throws {
    for term in ["bainianhaohe", "bǎi nián hǎo hé", "百年好合", "ㄅㄞˇ ㄋㄧㄢˊ ㄏㄠˇ ㄏㄜˊ", "lifetime"] {
        #expect(PhraseSearch.results(term, speech: .taiwan).contains { $0.id == "wishes.hundred" && $0.region == .mainland })
    }
    for query in ["軟體工程師", "软体工程师", "ruǎn tǐ gōng chéng shī", "人工智慧"] {
        #expect(PhraseSearch.results(query, speech: .mainland).contains { $0.id == "intro.role" && $0.region == .taiwan })
    }
    #expect(PhraseSearch.results("软件工程师", speech: .taiwan).first?.region == .mainland)
    // 衝突 has the same printed characters in each region.
    func conflict(_ term: String, _ voice: StudyPreferences.Speech) -> StudyPreferences.Speech? {
        PhraseSearch.results(term, speech: voice).first { $0.id == "review.conflict" }?.region
    }
    #expect(conflict("chōng tú", .mainland) == .taiwan)
    #expect(conflict("CHŌNGTŪ", .taiwan) == .mainland)
    #expect(conflict("chong tu", .taiwan) == .taiwan)
    #expect(conflict("衝突", .mainland) == .mainland)
    #expect(PhraseSearch.results("PR", speech: .taiwan).contains { $0.id == "review.open" })
    #expect(!PhraseSearch.results("AI", speech: .taiwan).contains { $0.turn.book == .wedding })
    #expect(PhraseSearch.results("llm", speech: .taiwan).contains { $0.id == "models.goal" })
    #expect(PhraseSearch.results("ai", speech: .mainland).map(\.id) == PhraseSearch.results("AI", speech: .mainland).map(\.id))
    #expect(PhraseSearch.results("ài", speech: .mainland).contains { $0.turn.book == .wedding })
    #expect(PhraseSearch.results("RAG", speech: .mainland).contains { $0.id == "retrieval.rag" })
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
    let turn = try #require(PhraseTurn.find("bugs.logs"))
    let word = try #require(Taiwan.terms(in: .travel).first)
    var record = CourseRecord(privateStudy: false)
    let recordedWord = record.rate(word, .good, at: phraseDay)
    #expect(recordedWord)
    let originalDue = record.due(word.id)
    let originalRevision = record.vocabularyRevision
    let key = turn.key(.taiwan)
    #expect(record.phraseQueue(.engineering, speech: .taiwan, at: phraseDay, dueOnly: true).isEmpty)
    record.save(turn)
    #expect(record.phraseQueue(.engineering, speech: .taiwan, at: phraseDay).first?.id == turn.id)
    #expect(record.due(key) == nil)
    let first = record.rate(turn, speech: .taiwan, prior: nil, .good, at: phraseDay)
    #expect(first)
    let review = try #require(record.due(key))
    let prior = try #require(record.revision(key))
    let early = record.rate(turn, speech: .taiwan, prior: prior, .again, at: phraseDay)
    #expect(!early)
    #expect(record.phraseQueue(.engineering, speech: .taiwan, at: review, dueOnly: true).map(\.id) == [turn.id])
    #expect(record.due(turn.key(.mainland)) == nil)
    #expect(record.phraseQueue(.engineering, speech: .mainland, at: review, dueOnly: true).isEmpty)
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
    #expect(personal.phraseQueue(.engineering, speech: .mainland).isEmpty)
    let shared = try #require(PhraseTurn.find("wishes.happy"))
    #expect(shared.key(.mainland) == shared.key(.taiwan))
}
