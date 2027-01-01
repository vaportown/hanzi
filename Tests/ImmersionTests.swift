import Foundation
import Testing
import AmbientKit
@testable import HanziKit

private let day = Date(timeIntervalSince1970: 1_800_000_000)
private let folder = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Library")

@Test func taiwanCourseCoversDailyLifeCareAndSchool() throws {
    let essentials = """
    捷運 公車 計程車 悠遊卡 加值 轉乘 月臺 出口 電梯 車站 下車 高鐵
    內用 外帶 便當 發票 載具 統編 收據 半糖 少冰 無糖 結帳 花生
    醫院 診所 掛號 門診 急診 初診 報到 健保卡 號碼牌 候診 批價 領藥
    藥局 回診 轉診單 通譯 護理師 自費 部分負擔 過敏 同意書 婦產科 兒科 檢查
    生殖醫學中心 試管嬰兒 人工授精 凍卵 卵子 解凍 受精 胚胎 冷凍胚胎 植入 著床 取卵
    帶因者 篩檢 診斷 遺傳諮詢 染色體 基因 羊膜穿刺 懷孕 產檢 超音波 預產期 待產
    孩子 小孩 嬰兒 新生兒 奶瓶 尿布 母乳 托嬰中心 幼兒園 預防接種 兒童健康手冊 疫苗
    小學 國小 老師 家長 聯絡簿 回條 報名 課後照顧 請假 接送 作業 放學
    請問 謝謝 不好意思 哪裡 這裡 不要 還沒 已經 還是 但是 取消 預約
    """.split(whereSeparator: \.isWhitespace).map(String.init)
    #expect(essentials.count == 108)
    let terms = Set(Taiwan.words.map(\.line.traditional))
    #expect(Set(essentials).subtracting(terms).isEmpty)
    #expect(Taiwan.words.count == 720)
    #expect(Set(Taiwan.words.map(\.id)).count == Taiwan.words.count)
    #expect(Taiwan.phrases.count == 95)
    #expect(Set(Taiwan.phrases.map(\.id)).count == Taiwan.phrases.count)
    #expect(Set(Taiwan.phrases.map(\.section)) == Set(0...8))
    #expect(Taiwan.stories.count == 6)
    #expect(Taiwan.stories.values.allSatisfy { $0.count == 2 })
    #expect(Taiwan.conversations.count == 84)
    #expect(Set(Taiwan.conversations.map(\.id)) == Set(1...84))
    #expect(Taiwan.visuals.count == Taiwan.conversations.count)
    for topic in Topic.allCases {
        #expect(Taiwan.scenes(in: topic).count >= 6)
        #expect(!Taiwan.terms(in: topic).isEmpty)
    }
    let mrt = try #require(Taiwan.words.first { $0.line.traditional == "捷運" }?.line)
    for query in ["jieyun", "jié yùn", "捷运", "捷運", "ㄐㄧㄝˊ ㄩㄣˋ"] {
        #expect(mrt.matches(query), "\(query)")
    }
    #expect(!mrt.matches("地鐵"))
    #expect(!mrt.matches("車站"))
}

@Test func everyNewUtteranceHasAlignedReadingsAndAReviewedDecision() throws {
    let answers = Array("100101100111010100101110101101001100010001011001110010100101010110101001101001011001")
    #expect(answers.count == Taiwan.conversations.count)
    for scene in Taiwan.conversations {
        #expect(scene.choices.count == 2)
        #expect(scene.choices[0] != scene.choices[1])
        #expect(scene.answer == answers[scene.id - 1].wholeNumberValue)
        #expect(scene.change != scene.reply)
        #expect(!scene.goal.isEmpty && !scene.feedback.isEmpty && !scene.question.isEmpty)
        let visual = try #require(Taiwan.visuals[scene.id])
        #expect(!visual.changedImage.isEmpty && !visual.firstImage.isEmpty && visual.changed != visual.first)
    }
    let lines = Taiwan.conversations.flatMap(\.turns) + Taiwan.phrases.map(\.line)
        + Taiwan.words.map(\.line) + Taiwan.stories.values.flatMap { $0 }
    #expect(lines.count == 1163)
    var glyphs = Set<Character>()
    for line in lines {
        let text = line.traditional
        let syllables = line.pinyin.split(separator: " ").count
        let spelling = try #require(line.writing, "\(text)")
        glyphs.formUnion(spelling.simplified)
        glyphs.formUnion(spelling.traditional)
        #expect(!text.isEmpty && !line.english.isEmpty)
        #expect(text.count == line.simplified.count, "\(text)")
        #expect(syllables == text.unicodeScalars.filter { (0x3400...0x9fff).contains($0.value) }.count, "\(text)")
        #expect(line.zhuyin?.split(separator: " ").count == syllables, "\(text) \(line.pinyin)")
    }
    let library = try Library.bundled(at: folder)
    for glyph in glyphs {
        let brush = try #require(library.writingModel(String(glyph)), "\(glyph)")
        #expect(brush.parts.flatMap(\.strokes).sorted() == Array(brush.paths.indices))
        #expect(brush.parts.allSatisfy { !$0.strokes.isEmpty })
        #expect(!brush.bounds.isEmpty)
    }
    #expect(Taiwan.contrasts.count == 85)
    for (key, clue) in Taiwan.contrasts {
        #expect(library.items[key] != nil, "\(key)")
        #expect(!clue.cue.isEmpty && !clue.task.isEmpty && !clue.answer.isEmpty)
        #expect(clue.source?.scheme == "https")
    }
}

@Test func privateSessionsAndRatingsStayInTheirOwnStore() throws {
    let care = try #require(Taiwan.scene(26, privateStudy: true))
    let food = try #require(Taiwan.scene(13, privateStudy: false))
    let term = try #require(Taiwan.terms(in: care.topic).first)
    var everyday = CourseRecord(privateStudy: false)
    var local = CourseRecord(privateStudy: true)
    #expect(Taiwan.scene(care.id, privateStudy: false) == nil)
    #expect(Taiwan.word(term.id, privateStudy: false) == nil)
    everyday.save(term)
    everyday.attempted(care, correct: true, spoke: true)
    everyday.checkpoint(StudySession(minutes: 5, scene: care.id))
    everyday.toggle(care.topic)
    let acceptedScene = everyday.rate(care, .easy, at: day)
    #expect(!acceptedScene)
    let acceptedTerm = everyday.rate(term, .easy, at: day)
    #expect(!acceptedTerm)
    #expect(everyday.resume == nil && everyday.savedWords.isEmpty && everyday.hidden.isEmpty)
    #expect(everyday.replies.isEmpty && everyday.decisions.isEmpty && everyday.practicing.isEmpty)
    #expect(everyday.suggestions(in: care.topic).isEmpty)
    #expect(everyday.vocabulary(in: care.topic).isEmpty)
    let acceptedEveryday = local.rate(food, .again, at: day)
    #expect(!acceptedEveryday)
    var study = StudySession(minutes: 30, scene: care.id)
    var inspected = false
    study.prepareReview(in: local, at: day) { inspected = true; return nil }
    #expect(!inspected)
    #expect(study.focus != nil)
    local.checkpoint(study)
    local.attempted(care, correct: false, spoke: true)
    local.save(term)
    #expect(local.vocabulary(at: day, in: care.topic).first?.id == term.id)
    #expect(local.suggestions(at: day, in: care.topic).first?.id == care.id)
    let firstReview = local.rate(care, .good, at: day)
    #expect(firstReview)
    let due = try #require(local.due(care.key))
    #expect(due > day)
    let duplicate = local.rate(care, .easy, at: day)
    #expect(!duplicate)
    #expect(local.due(care.key) == due)
    let wordRating = local.rate(term, .again, at: day)
    #expect(wordRating)
    local.toggle(care.topic)
    #expect(local.resume == nil)
    #expect(local.suggestions(at: due, in: care.topic).isEmpty)
    let whileHidden = local.rate(care, .hard, at: due)
    #expect(!whileHidden)
    local.toggle(care.topic)
    #expect(local.suggestions(at: due, in: care.topic).first?.id == care.id)
    let resumedReview = local.rate(care, .hard, at: due)
    #expect(resumedReview)
    #expect(local.replies == [care.id: 1])
    #expect(everyday.filename != local.filename)

    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    try DeviceFiles.write(local, in: root, file: local.filename)
    let recovered = try DeviceFiles.read(CourseRecord.self, in: root, file: local.filename)
    let copy = try #require(recovered)
    #expect(copy.savedWords == local.savedWords && copy.due(term.id) == local.due(term.id))
    #expect(try DeviceFiles.read(CourseRecord.self, in: root, file: everyday.filename) == nil)
    try Data("invalid".utf8).write(to: root.appendingPathComponent(local.filename))
    #expect(throws: DecodingError.self) { try DeviceFiles.read(CourseRecord.self, in: root, file: local.filename) }
}

@Test func interruptionResumesTheExactPromptAndRejectsStaleGrades() throws {
    let library = try Library.bundled(at: folder)
    var book = Notebook()
    try book.apply(Mark("饭", "rate", value: Recall.good.rawValue, at: day))
    let due = try #require(book.nextReview(of: "饭"))
    let card = ReviewFocus.reading(key: "饭", lastReview: day, word: nil, index: nil, face: "飯", preview: true)
    var record = CourseRecord(privateStudy: false)
    var session = StudySession(minutes: 30, scene: 11)
    session.prepareReview(in: record, at: due) { card }
    session.study(for: 9)
    session.revealed = true
    record.checkpoint(session)
    let copy = try JSONDecoder().decode(CourseRecord.self, from: JSONEncoder().encode(record))
    #expect(copy.resume == session)
    #expect(copy.resume?.focus == card)
    #expect(!card.available(in: book, library: library, at: day))
    #expect(card.available(in: book, library: library, at: due))
    try book.apply(Mark("饭", "rate", value: Recall.again.rawValue, at: due))
    #expect(!card.available(in: book, library: library, at: due.addingTimeInterval(86400)))
    session.finishReview()
    session.prepareReview(in: record, at: due) { card }
    #expect(session.focus != card)
    #expect(!session.revealed && session.reviewed == [card.key])
}

@Test func resumedSessionChecksPrintedOccurrenceAndOldWordGrades() throws {
    let library = try Library.bundled(at: folder)
    var book = Notebook()
    let passage = try #require(ReadingRoom.passage(103))
    let saved = try #require(passage.source(of: "还", line: 1, offset: 3))
    try book.apply(Mark("还", "save", value: saved.value, at: day))
    try book.apply(Mark("还", "rate", value: Recall.good.rawValue, at: day))
    let due = try #require(book.nextReview(of: "还"))
    let context = try #require(library.cardContext(Flashcard("还", .read), in: book))
    let printed = context.printed(key: "还", face: "還", order: .simplified)
    #expect(printed == "我還沒還書")
    #expect(context.printed(key: "还", face: "还", order: .taiwan) == "我还没还书")
    let focus = ReviewFocus.reading(key: "还", lastReview: day, word: context.word, index: context.index,
                                    face: "還", preview: true, printedWord: printed)
    let restored = try JSONDecoder().decode(ReviewFocus.self, from: JSONEncoder().encode(focus))
    #expect(restored.available(in: book, library: library, at: due))
    #expect(context.index == 3 && context.reading == "huán")
    var session = StudySession(minutes: 30, scene: 10)
    var record = CourseRecord(privateStudy: false)
    session.prepareReview(in: record, at: day)
    let active = try #require(session.focus)
    let word = try #require(active.activeWord(in: record, at: day))
    session.revealed = true
    record.checkpoint(session)
    record.rate(word, .again, at: day)
    let later = try #require(record.due(word.id))
    #expect(record.isDue(word.id, at: later))
    #expect(record.resume?.focus?.activeWord(in: record, at: later) == nil)
}

@Test func oneRetellingCanBeRatedOnlyOnceEvenAfterItsNextDueDate() throws {
    var record = CourseRecord(privateStudy: false)
    let scene = try #require(Taiwan.scene(10, privateStudy: false))
    var turn = StudySession(minutes: 30, scene: scene.id)
    while !turn.isLast { turn.advance() }
    #expect(!turn.canRate(in: record, at: day))
    turn.spoke = true
    turn.decision = 1
    let before = turn
    #expect(turn.canRate(in: record, at: day))
    let success = turn.rate(.again, in: &record, at: day)
    #expect(success)
    let due = try #require(record.due(scene.key))
    let saved = try JSONDecoder().decode(CourseRecord.self, from: JSONEncoder().encode(record))
    var resumed = try #require(saved.resume)
    #expect(resumed.graded)
    #expect(!resumed.canRate(in: saved, at: due))
    #expect(!before.canRate(in: saved, at: due))
    let retry = resumed.rate(.good, in: &record, at: due)
    #expect(!retry)
    #expect(record.due(scene.key) == due)
    resumed.change(to: 11)
    #expect(!resumed.graded && !resumed.spoke && resumed.decision == nil)
}

@Test func studyBudgetsAndSessionResumeRespectScope() {
    for minutes in [5, 30, 60] {
        var session = StudySession(minutes: minutes, scene: 5)
        var record = CourseRecord(privateStudy: false)
        #expect(session.seconds.reduce(0, +) == minutes * 60)
        session.study(for: -.infinity)
        session.study(for: .nan)
        #expect(session.elapsed == 0)
        for block in StudyBlock.allCases {
            #expect(session.block == block)
            session.study(for: Double(session.seconds[block.rawValue]))
            #expect(session.remaining == 0)
            record.checkpoint(session)
            #expect(record.resume == session)
            session.advance()
        }
        #expect(session.isLast)
        record.finish(session, at: day)
        #expect(record.minutes(on: day) == minutes)
        #expect(record.resume == nil)
    }
}

@Test func studyWeekSeparatesShortAnswersPrivateTimeAndForegroundIdleTime() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: "Asia/Taipei"))
    var record = CourseRecord(privateStudy: false)
    var local = CourseRecord(privateStudy: true)
    var session = StudySession(minutes: 30, scene: 5)
    session.study(for: 86_000)
    session.study(for: 9)
    #expect(session.remaining == 0 && session.elapsed == 420)
    record.finish(session, at: day, calendar: calendar)
    let yesterday = day.addingTimeInterval(-86_400)
    var privateSession = StudySession(minutes: 60, scene: 26)
    privateSession.study(for: 240)
    local.finish(privateSession, at: yesterday, calendar: calendar)
    var short = StudySession(minutes: 5, scene: 3)
    short.study(for: 33)
    record.finish(short, at: day, calendar: calendar)
    record.finish(short, at: day, calendar: calendar)
    let answers = [PracticeLedger.day(yesterday, calendar: calendar): 2]
    let week = record.week(answers: answers, ending: day, calendar: calendar)
    #expect(week.map(\.minutes) == [0, 0, 0, 0, 0, 0, 8])
    #expect(week.map(\.answers) == [0, 0, 0, 0, 0, 2, 0])
    let privateWeek = local.week(answers: answers, ending: day, calendar: calendar)
    #expect(privateWeek.map(\.minutes) == [0, 0, 0, 0, 0, 4, 0])
    #expect(privateWeek.allSatisfy { $0.answers == 0 })
}

@Test func publicSignVocabularyKeepsThePrintedOrderAndRepeatedStops() throws {
    let source = "捷運 → 月臺 2\n月台 3　捷运\n捷\n運"
    let terms = Taiwan.signTerms(in: source)
    #expect(terms.map(\.source) == ["捷運", "月臺", "月台", "捷运"])
    #expect(terms.map(\.word.line.traditional) == ["捷運", "月臺", "月臺", "捷運"])
    for term in terms {
        #expect(source.dropFirst(term.id).hasPrefix(term.source))
    }
    #expect(Taiwan.signTerms(in: "生殖醫學中心　胚胎植入").allSatisfy { !$0.word.topic.isPrivate })
    #expect(Taiwan.signTerms(in: String(repeating: " ", count: 1200) + "捷運").isEmpty)
}

@Test func theBankStartsWithBasicsAndKeepsTheReferenceShelfAvailable() throws {
    var record = CourseRecord(privateStudy: false)
    let daily = record.terms()
    #expect(daily.count == 320)
    #expect(record.vocabulary(at: day).prefix(5).map(\.line.traditional) == ["你好", "捷運", "水", "手機", "一"])
    let fuller = record.terms(includeMore: true)
    let reference = try #require(fuller.first { $0.line.traditional == "統編" })
    #expect(record.terms(search: "统编").first?.id == reference.id)
    #expect(record.terms(search: "    ").count == daily.count)
    #expect(!record.terms().contains { $0.id == reference.id })
    #expect(record.terms(search: "急診").isEmpty)
    record.save(reference)
    #expect(record.terms(savedOnly: true).map(\.id) == [reference.id])
    let accepted = record.rate(reference, .easy, at: day)
    #expect(accepted)
    let due = try #require(record.due(reference.id))
    #expect(record.vocabulary(at: due).allSatisfy { $0.id != reference.id })
    #expect(record.vocabulary(at: due, includeMore: true).first?.id == reference.id)
    let first = try #require(record.terms(in: .numbers).first { $0.line.traditional == "幾點" })
    let second = try #require(record.terms(in: .repair).first { $0.line.traditional == "幾點" })
    #expect(first.id == "word.0.幾點" && first.id == second.id)
    #expect(Set(daily.map(\.id)).count == daily.count)
    let numbers = record.terms(in: .numbers).map(\.line.traditional)
    #expect(["二", "兩", "半", "分鐘", "幾號", "多少錢"].allSatisfy(numbers.contains))
    #expect(record.terms(in: .meals).contains { $0.line.traditional == "刷卡" })
}

@Test func aShortSessionStartsFromAWordTheSpeakerActuallyUses() throws {
    let everyday = CourseRecord(privateStudy: false)
    var local = CourseRecord(privateStudy: true)
    #expect(everyday.suggestions().prefix(4).map(\.id) == [1, 67, 68, 61])
    #expect(everyday.suggestions().count == 34)
    #expect(local.suggestions().count == 10)
    #expect(local.suggestions().first?.id == 79 && local.terms().count == 50)
    #expect(local.suggestions().allSatisfy { $0.topic == .care })
    #expect(Set(Taiwan.conversations.compactMap(\.priority)) == Set(1...44))
    #expect(Set(Taiwan.words.map(\.line.traditional)).count == Taiwan.words.count)
    for scene in Taiwan.conversations {
        let owner = scene.topic.isPrivate ? local : everyday
        #expect(!scene.focus.isEmpty)
        for target in scene.focus {
            let word = try #require(Taiwan.words.first { $0.line.traditional == target })
            #expect(word.topic.isPrivate == scene.topic.isPrivate)
            #expect(scene.turns.contains { $0.traditional.contains(target) })
            #expect(scene.priority == nil || word.basic)
            #expect(owner.example(for: word) != nil)
        }
        var session = StudySession(minutes: 5, scene: scene.id)
        session.prepareReview(in: owner, at: day)
        let picked = try #require(session.focus?.activeWord(in: owner, at: day))
        #expect(picked.line.traditional == scene.focus.first)
    }
    let number = try #require(Taiwan.word("word.1.號", privateStudy: false))
    #expect(everyday.example(for: number)?.id != 56)
    let interpreter = try #require(Taiwan.word("word.3.口譯", privateStudy: true))
    local.toggle(.care)
    #expect(local.suggestions().isEmpty && local.terms().isEmpty)
    #expect(local.example(for: interpreter) == nil)
    #expect(!local.suggestions(in: .fertility).isEmpty)
    #expect(local.suggestions(in: .fertility).allSatisfy { $0.topic == .fertility })
    var session = StudySession(minutes: 5, scene: 34)
    session.prepareReview(in: local, at: day)
    #expect(session.focus?.activeWord(in: local, at: day)?.topic == .pregnancy)
}

@Test func sentencesUseEveryBeginnerWordWithItsOwnScriptAndSound() throws {
    let rows = TaiwanFiles.rows("Examples")
    let basics = Taiwan.words.filter(\.basic)
    let targets = rows.flatMap { $0[0].split(separator: " ").map(String.init) }
    #expect(rows.count == 237)
    #expect(basics.count == 418)
    #expect(targets.sorted() == basics.map(\.line.traditional).sorted())
    #expect(Taiwan.words.allSatisfy { ($0.sentence != nil) == $0.basic })
    let library = try Library.bundled(at: folder)
    var glyphs = Set<Character>()
    var domains = [MandarinLine: Set<Int>]()
    for word in basics {
        let example = try #require(word.sentence)
        let sample = try #require(example.writing)
        let term = try #require(word.line.writing)
        let key = term.traditional
        domains[example, default: []].insert(word.topic.isPrivate ? word.topic.id : -1)
        #expect(example.zhuyin != nil && !example.english.isEmpty)
        #expect(sample.readings.count <= 12)
        let matched = sample.readings.indices.contains { i in
            sample.traditional.dropFirst(i).hasPrefix(key) &&
                sample.simplified.dropFirst(i).hasPrefix(term.simplified) &&
                sample.readings.dropFirst(i).starts(with: term.readings)
        }
        #expect(matched, "\(word.line.traditional) in \(example.traditional)")
        glyphs.formUnion(sample.simplified)
        glyphs.formUnion(sample.traditional)
    }
    #expect(domains.count == rows.count && domains.values.allSatisfy { $0.count == 1 })
    for glyph in glyphs {
        #expect(library.writingModel(String(glyph)) != nil, "\(glyph)")
    }
}

@Test func sayItHidesTheWrittenAnswerAndResumingHonorsTheActiveDeck() throws {
    for word in Taiwan.words {
        #expect(!word.speakingPrompt.isEmpty)
        #expect(!word.speakingPrompt.unicodeScalars.contains { $0.properties.isIdeographic })
    }
    let platform = try #require(Taiwan.word("word.1.月臺", privateStudy: false))
    #expect(platform.speakingPrompt == "train platform")
    #expect(platform.line.matches("月台"))

    let library = try Library.bundled(at: folder)
    let other = "画蛇添足"
    var book = Notebook()
    try book.apply(Mark(other, "rate", value: Recall.good.rawValue, at: day))
    let due = try #require(book.nextReview(of: other))
    let focus = ReviewFocus.reading(key: other, lastReview: day, word: nil, index: nil, face: other, preview: false)
    var session = StudySession(minutes: 30, scene: 1)
    var record = CourseRecord(privateStudy: false)
    session.prepareReview(in: record, at: due) { focus }
    session.revealed = true
    record.checkpoint(session)
    let restored = try #require(record.resume?.focus)
    #expect(restored.available(in: book, library: library, options: .init(everyday: false), at: due))
    #expect(!restored.available(in: book, library: library, at: due))
    try book.apply(Mark(other, "save", at: due))
    #expect(restored.available(in: book, library: library, at: due))
    #expect(book.nextReview(of: other) == due)
}
