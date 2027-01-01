import Foundation
import Testing
@testable import HanziKit

private let folder = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Library")
private let sample = Result { try Library.bundled(at: folder) }
private let start = Date(timeIntervalSince1970: 1_780_000_000)

@Test func oneDailyAllowanceIncludesEveryWayOfKnowing() throws {
    let lib = try sample.get()
    var book = Notebook()
    let day = start.addingTimeInterval(86_400)
    for key in Deck.everydayCharacters.prefix(8) {
        try book.apply(Mark(key, "rate", value: Recall.easy.rawValue, at: start))
    }
    for skills: Set<Skill> in [[.read, .listen], [.read, .listen, .write]] {
        let cards = Deck.fresh(book, in: lib, options: DeckOptions(skills: skills), at: day)
        #expect(cards.count == 8)
        #expect(Set(cards.map(\.skill)) == skills)
        #expect(Set(cards.map(\.id)).count == 8)
    }
    for key in Deck.everydayCharacters.prefix(5) {
        try book.apply(Mark(key, "rate.listen", value: Recall.good.rawValue, at: day))
    }
    let queue = Deck.queue(book, in: lib, options: DeckOptions(), at: day.addingTimeInterval(700))
    #expect(queue.filter(\.isNew).count == 3)
    #expect(queue.filter { !$0.isNew && $0.skill == .listen }.count == 5)
    #expect(Deck.fresh(book, in: lib, options: .init(skills: [.write]), at: day).count == 3)
    #expect(Deck.fresh(book, in: lib, options: .init(newPerDay: 0), at: day).isEmpty)
}

@Test func aSavedPhraseCanComeBeforeItsCharacters() throws {
    let lib = try sample.get()
    var book = Notebook()
    try book.apply(Mark("我还没还书", "save", at: start))
    let cards = Deck.fresh(book, in: lib, options: DeckOptions(), at: start)
    #expect(cards.first?.text == "我还没还书")
    #expect(cards[1].text == "米")
    #expect(cards.count == 8)
}

@Test func simultaneousMarksHaveOneOrderOnEveryDevice() throws {
    let first = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
    let last = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!
    let save = Mark("米", "save", at: start, id: first)
    let remove = Mark("米", "remove", at: start, id: last)
    var phone = Notebook(), tablet = Notebook()
    try phone.apply(save)
    try tablet.apply(remove)
    let a = try phone.merging(tablet.backup()), b = try tablet.merging(phone.backup())
    #expect(a.marks == b.marks)
    #expect(a.saved == b.saved)
    #expect(!b.saved.contains("米"))
    #expect(try !a.adds(b.backup()))
    try tablet.apply(save)
    #expect(tablet.saved == a.saved)
    #expect(tablet.marks == a.marks)
    #expect(try a.merging(b.backup()).marks == a.marks)
}

@Test func pendingDownloadsAndPartialFailuresNeverClaimSuccess() {
    #expect(SyncResult(unreadable: true, downloads: 1, uploaded: false) == .incomplete)
    #expect(SyncResult(unreadable: false, downloads: 1, uploaded: true) == .downloading(1))
    #expect(SyncResult(unreadable: false, downloads: 0, uploaded: false) == .uploading)
    #expect(SyncResult(unreadable: false, downloads: 0, uploaded: true) == .upToDate)
}

@Test func audioCardsGiveAWordAndExamplesUseTheRightSound() throws {
    let lib = try sample.get()
    var count = 0
    for key in lib.characters {
        let sound = lib.listeningPrompt(for: key)
        let target = try #require(sound.occurrence, "Give \(key) a context")
        #expect(sound.spoken.count > 1 && Array(sound.spoken)[target.index] == Character(key))
        if let chosen = lib.example(for: key) {
            let term = try #require(lib.items[chosen.text])
            #expect(term.syllables[chosen.index] == lib.items[key]?.reading)
            #expect(term.letters[chosen.index] == key)
            count += 1
        }
    }
    #expect(count > 920)
    #expect(lib.example(for: "米", reading: "mǐ", meaning: "rice, meter")?.text == "米饭")
    #expect(lib.example(for: "米", reading: "mǐ", meaning: "meter", excluding: "一米")?.text != "米饭")
    #expect(lib.example(for: "发")?.text != "理发店")
    #expect(lib.example(for: "长")?.text != "列车长")
    let groups = Dictionary(grouping: lib.order.filter { $0.count > 1 }) { lib.items[$0]?.reading }
    for keys in groups.values where keys.count > 1 {
        for key in keys { #expect(lib.listeningPrompt(for: key).spoken != key) }
    }
}

@Test func listeningBeatsAndMeaningCuesRespectContext() throws {
    let lib = try sample.get()
    #expect(Tone.beats("nǐ hǎo ma") == [.low, .low, .light])
    #expect(Tone.beats("nǎ r") == [.low])
    #expect(Tone.beats("lǜ chā hái") == [.falling, .level, .rising])
    for cue in Association.allCases {
        for key in cue.examples { #expect(lib.items[key] != nil, "Missing example \(key)") }
    }
    for key in ["我还没还书", "我还没还你钱"] {
        #expect(Association.cue(for: "还", in: lib, context: key, at: 1) == .waiting)
        #expect(Association.cue(for: "还", in: lib, context: key, at: 3) == .returnTrip)
        #expect(lib.picture(for: "还", within: key, at: 1)?.glyphs == ["⏳"])
        #expect(lib.picture(for: "还", within: key, at: 3)?.glyphs == ["@arrow.uturn.backward"])
    }
    #expect(Association.cue(for: "别", in: lib, context: "先别出站", at: 1) == .stopping)
    #expect(Association.cue(for: "奶", in: lib, context: "牛奶", at: 1) != .family)
    #expect(Association.cue(for: "面", in: lib, context: "前面", at: 1) != .meal)
}

@Test func boundariesKeepTheDoorAndTheStoryDistinct() throws {
    let lib = try sample.get()
    for input in ["请从前门进。", "从前门走", "我还没还你钱", "还没还书 ¥ 25", "从前，有个人。"] {
        let words = lib.segments(in: input).map(\.text)
        #expect(words.joined() == input)
        #expect(words.contains("从前") == input.hasPrefix("从前，"))
    }
    #expect(lib.segments(in: "从前门走").map(\.text).starts(with: ["从", "前门"]))
    let item = try #require(lib.items["我还没还你钱"])
    #expect(item.syllables == ["wǒ", "hái", "méi", "huán", "nǐ", "qián"])
    #expect(lib.meaning(of: item, at: 3).contains("return"))
}

@Test func cueOrderSurvivesChangesAndStopsBeforeTheAnswer() throws {
    var settings = HintOptions("unknown,pinyin,rhythm,rhythm,-picture,meaning,parts")
    let all = Set(Clue.allCases)
    #expect(Set(settings.order) == all && settings.order.count == all.count)
    #expect(settings.next(among: all, shown: []) == .rhythm)
    settings.earlier(.parts)
    #expect(settings.order.filter { !$0.tellsAnswer }.prefix(3) == [.rhythm, .parts, .picture])
    settings.set(.rhythm, enabled: false)
    let loaded = HintOptions(settings.storage)
    #expect(loaded == settings)
    #expect(loaded.next(among: [.picture, .meaning, .rhythm, .pinyin], shown: []) == nil)
    #expect(loaded.next(among: all, shown: []) == .parts)
    var book = Notebook()
    try book.apply(Mark("米", "reveal"))
    #expect(PrintFace.choose("米", in: book, mix: true) == .sign)
    try book.apply(Mark("米", "rate", value: 3))
    #expect(PrintFace.choose("米", in: book, mix: true) == .book)
    try book.apply(Mark("米", "rate.listen", value: 3))
    #expect(PrintFace.choose("米", in: book, mix: true) == .book)
    #expect(PrintFace.choose("米", in: book, mix: false) == .sign)
}

@Test func newlySharedReviewsTrimAQueueWithoutSpendingAnExtraBlock() throws {
    let lib = try sample.get()
    var book = Notebook()
    let options = DeckOptions(newPerDay: 3)
    let queue = Deck.fresh(book, in: lib, options: options, at: start)
    try book.apply(Mark("米", "rate", value: Recall.easy.rawValue, at: start))
    try book.apply(Mark("水", "rate.listen", value: Recall.good.rawValue, at: start))
    let now = start.addingTimeInterval(5)
    let trimmed = Deck.remaining(queue, notebook: book, options: options, at: now)
    #expect(trimmed.map(\.text) == ["饭"])
    let bonus = Deck.remaining(queue, notebook: book, options: options, extra: Set(queue.map(\.id)), at: now)
    #expect(bonus.map(\.text) == ["饭", "你"])
    let mixed = queue + [Flashcard("水", .listen), Flashcard("米", .read)]
    let adjusted = Deck.remaining(mixed, notebook: book, options: options, at: now)
    #expect(adjusted == [queue[1], Flashcard("水", .listen)])
}

@Test func preferredWordsUseTheSameLimitAndStayOutOfSavedCards() throws {
    let lib = try sample.get()
    var book = Notebook()
    try book.apply(Mark("车票", "save", at: start))
    var options = DeckOptions(newPerDay: 4, startingWords: ["接你", "我还没到", "接你", "🌇"])
    let cards = Deck.fresh(book, in: lib, options: options, at: start)
    #expect(cards.map(\.text) == ["车票", "接你", "我还没到", "米"])
    options.source = .saved
    #expect(Deck.fresh(book, in: lib, options: options, at: start).map(\.text) == ["车票"])
    #expect(Deck.remaining(cards, notebook: book, options: options, at: start) == [cards[0]])
}

@Test func markedSoundAndMeaningAgreeWithThePrompt() throws {
    let lib = try sample.get()
    for word in ["先别走", "别放", "还是", "还没还", "刚还的", "等你"] {
        let phrase = try #require(lib.items[word])
        for i in phrase.letters.indices {
            let key = phrase.letters[i], sound = phrase.syllables[i], sense = lib.meaning(of: phrase, at: i)
            if let other = lib.example(for: key, reading: sound, meaning: sense, excluding: word) {
                let item = try #require(lib.items[other.text])
                #expect(item.text != word)
                #expect(item.syllables[other.index] == sound && lib.meaning(of: item, at: other.index) == sense)
            }
        }
    }
    for ch in ["他","她","它"] {
        let question = lib.listeningPrompt(for: ch)
        #expect(question.spoken.contains(ch))
    }
}

@Test func thePrintedQuestionAndAnswerReferToTheSameBookmarkedPosition() throws {
    let lib = try sample.get()
    let scene = try #require(ReadingRoom.passage(103))
    let source = try #require(scene.source(of: "还", line: 1, offset: 3))
    var book = Notebook()
    try book.apply(Mark("还", "save", value: source.value, at: start))
    let read = try #require(lib.cardContext(Flashcard("还", .read), in: book))
    #expect(read.word == "我还没还书" && read.index == 3)
    #expect(read.reading == "huán" && read.meaning == "give back, return")
    let listen = try #require(lib.cardContext(Flashcard("还", .listen), in: book))
    #expect(listen.index == 3 && listen.spoken == read.word)
    #expect(listen.instruction.contains("4"))
    #expect(lib.cardContext(Flashcard("还", .write), in: book) == nil)
    try book.apply(Mark("还", "remove", at: start.addingTimeInterval(1)))
    #expect(lib.cardContext(Flashcard("还", .read), in: book) == nil)
    for key in lib.characters {
        let prompt = try #require(lib.cardContext(Flashcard(key, .listen), in: book))
        #expect(prompt.spoken.count > 1 && !prompt.instruction.isEmpty)
        #expect(!prompt.reading.isEmpty && !prompt.meaning.isEmpty)
    }
}

@Test func tonePatternsAreBoundedDistinctAndRespectErhua() {
    let patterns = Tone.allCases.map(\.touchPattern)
    #expect(Set(patterns).count == Tone.allCases.count)
    #expect(patterns.allSatisfy { (1...3).contains($0.count) && $0.allSatisfy { (0...1).contains($0) } })
    #expect(Tone.beats("zài zhè r chī") == [.falling, .falling, .level])
}

@Test func shortContrastsAndSeparateComponentPractice() throws {
    let lib = try sample.get()
    let sample = try #require(lib.pair(for: "打包"))
    #expect(sample.primary == "打包" && sample.other != sample.primary)
    let scene = try #require(ReadingRoom.passage(103))
    var book = Notebook()
    let pin = try #require(scene.source(of: "还", line: 1, offset: 3))
    try book.apply(Mark("还", "save", value: pin.value))
    let saved = lib.cardContext(Flashcard("还", .read), in: book)
    let pair = try #require(lib.pair(for: "还", context: saved))
    #expect(pair.primary == "我还没还书" && pair.accent == "还")
    #expect(pair.position(in: pair.primary) == 3)
    let contrast = try #require(pair.position(in: pair.other))
    #expect(lib.items[pair.other]?.syllables[contrast] == "hái")
    #expect(lib.items[pair.other]?.syllables.contains("hái") == true)
    let labels = Association.allCases.flatMap(\.examples)
    #expect(labels.count == Set(labels).count)
    #expect(labels.count > 900)
    for ch in ["清", "晴", "情", "请", "睛"] {
        let parts = try #require(lib.forms[ch]?.parts)
        let index = try #require(parts.firstIndex { $0.symbol != "青" })
        let brush = try #require(lib.component(of: ch, index: index))
        #expect(brush.paths.count == parts[index].strokes.count && brush.parts.count == 1)
        #expect(lib.component(of: ch, index: -1) == nil)
    }
    #expect(lib.component(of: "👩🏼‍🏫", index: 0) == nil)
}

@Test func relatedIdeasPreferFamiliarWordsWithoutRepeatingTheAnswer() throws {
    let lib = try sample.get()
    var book = Notebook()
    try book.apply(Mark("河水", "reveal"))
    let water = Association.water.companions(to: "清", within: "清水", in: lib, notebook: book)
    #expect(water.first == "河水")
    #expect(water.count == 3 && water.allSatisfy { !$0.contains("清") })
    for group in Association.allCases {
        let item = try #require(group.examples.first)
        let linked = group.companions(to: item, within: nil, in: lib, notebook: book)
        #expect(linked.count <= 3 && Set(linked).count == linked.count)
        #expect(linked.allSatisfy { $0 != item && Association.cue(for: $0, in: lib) == group })
    }
}

@Test func sampleAssociationsFollowTheSelectedSense() throws {
    let lib = try sample.get()
    for (word, target, offset, association) in [
        ("还没", "还", 0, Association.waiting), ("还书", "还", 0, .returnTrip),
        ("清水", "清", 0, .water), ("心情", "情", 1, .heart),
        ("米饭", "饭", 1, .meal), ("米饭", "米", 0, .meal)
    ] {
        #expect(Association.cue(for: target, in: lib, context: word, at: offset) == association)
    }
}

@Test func storyOverlapUsesWholeTermsAndIgnoresPunctuation() throws {
    let lib = try sample.get()
    for scene in ReadingRoom.stories {
        let terms = scene.distinctTerms(in: lib)
        #expect(!terms.isEmpty)
        #expect(terms.allSatisfy { lib.items[$0] != nil && scene.text.contains($0) })
        let spans = scene.lines.flatMap { $0.spans(in: lib) }
        #expect(terms.count <= spans.filter(\.known).count)
    }
}

@Test func aLocalBookmarkChangeFollowsAFastRemoteClockAcrossReload() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let scene = try #require(ReadingRoom.passage(103))
    let first = try #require(scene.source(of: "还", line: 1, offset: 1))
    let second = try #require(scene.source(of: "还", line: 1, offset: 3))
    var remote = Notebook()
    let saved = Mark("还", "save", value: first.value, at: start.addingTimeInterval(30))
    try remote.apply(saved)
    var local = try Notebook().merging(remote.backup())
    let change = Mark("还", "save", value: second.value, at: start)
    let relink = local.forRecording(change)
    #expect(relink.id == change.id && relink.date > saved.date)
    try local.apply(relink)
    try local.write(to: directory)
    let onDisk = try Notebook(directory: directory)
    #expect(onDisk.source(for: "还") == second)
    let merged = try remote.merging(onDisk.backup())
    #expect(merged.source(for: "还") == second)
    #expect(merged.marks.first == saved)
    let remove = local.forRecording(Mark("还", "remove", at: start))
    try local.apply(remove)
    try Notebook.append(remove, to: directory)
    let reopened = try Notebook(directory: directory)
    #expect(!reopened.saved.contains("还"))
    #expect(try !merged.merging(reopened.backup()).saved.contains("还"))
    let independent = Mark("米", "save", at: start)
    #expect(local.forRecording(independent) == independent)
}

@Test func aVisibleTurnRetainsItsOccurrenceUntilTheNextPrompt() throws {
    let lib = try sample.get()
    let scene = try #require(ReadingRoom.passage(103))
    let earlier = try #require(scene.source(of: "还", line: 1, offset: 1))
    let later = try #require(scene.source(of: "还", line: 1, offset: 3))
    var book = Notebook()
    try book.apply(Mark("还", "save", value: later.value, at: start))
    let read = Flashcard("还", .read, isNew: true)
    let home = try #require(lib.readingExample(for: "还", in: book))
    let reading = StudyPrompt(read, in: lib, notebook: book)
    let listening = StudyPrompt(Flashcard("还", .listen), in: lib, notebook: book)
    var other = Notebook()
    try other.apply(Mark("还", "save", value: earlier.value, at: start.addingTimeInterval(4)))
    book = try book.merging(other.backup())
    #expect(StudyPrompt(read, in: lib, notebook: book).context?.reading == "hái")
    #expect(reading.context?.reading == "huán" && listening.context?.reading == "huán")
    #expect(listening.context?.index == 3 && listening.source == later)
    try book.apply(Mark("还", "remove", at: start.addingTimeInterval(5)))
    #expect(reading.source == later && reading.context?.meaning == "give back, return")
    #expect(StudyPrompt(read, in: lib, notebook: book).context == nil)
    #expect(home.text == "我还没还书" && home.index == 3)
    #expect(lib.readingExample(for: "睛", in: book)?.index == 3)
    #expect(Deck.remaining([read], notebook: book, options: .init(source: .saved), at: start).isEmpty)
}

@Test func pairAndListeningHintsKeepTheirTargetPosition() throws {
    let lib = try sample.get()
    let pair = try #require(lib.pair(for: "睛"))
    #expect(pair.primary == "眼睛的睛")
    #expect(pair.position(in: pair.primary) == 3)
    let scene = try #require(ReadingRoom.passage(2003))
    let saved = try #require(scene.source(of: "章", line: 7))
    var book = Notebook()
    try book.apply(Mark("章", "save", value: saved.value, at: start))
    let context = try #require(lib.cardContext(Flashcard("章", .listen), in: book))
    #expect(context.word == "章老师" && context.index == 0)
    #expect(context.spoken == "章老师，立早章。")
    #expect(lib.cardContext(Flashcard("章", .read), in: book)?.spoken == "章老师")
}

@Test func listeningCluesNeverPrintTheHiddenCharacter() throws {
    let lib = try sample.get()
    var cases = 0
    func check(_ key: String, _ gloss: String) {
        let clue = ListeningPrompt.meaningClue(gloss, hiding: key)
        #expect(!clue.contains(key))
        if gloss.contains(key) { cases += 1 }
        else { #expect(clue == gloss) }
    }
    for key in lib.order {
        guard let entry = lib.items[key] else { continue }
        check(key, entry.meaning)
        for index in entry.letters.indices {
            check(entry.letters[index], lib.meaning(of: entry, at: index))
        }
    }
    #expect(cases > 50)
    #expect(ListeningPrompt.meaningClue("sound in 咖啡, coffee", hiding: "咖") == "sound in 〇啡, coffee")
}

@Test func everydayBasicsStartsSmallAndKeepsTheFullWalkIntact() throws {
    let lib = try sample.get()
    let cards = Deck.everyday
    #expect(cards.count == 394)
    #expect(cards.count == Set(cards).count)
    #expect(cards.allSatisfy { key in
        guard let entry = lib.items[key] else { return false }
        return entry.kind != .idiom && key.count <= 4
    })
    #expect(["多少钱", "地铁", "下一站", "洗手间", "挂号", "医院", "现金", "牛肉面"].allSatisfy(cards.contains))
    #expect(!cards.contains("都")) // The standalone card teaches dū, capital city.
    var book = Notebook()
    var options = DeckOptions(skills: [.read])
    #expect(Deck.fresh(book, in: lib, options: options, at: start).map(\.text)
            == ["米", "饭", "你", "好", "你好", "水", "一", "车"])
    options.words = false
    #expect(Deck.fresh(book, in: lib, options: options, at: start).map(\.text)
            == Array(Deck.everydayCharacters.prefix(8)))
    options.words = true
    let other = "画蛇添足"
    try book.apply(Mark(other, "rate", value: Recall.easy.rawValue, at: start))
    let due = try #require(book.nextReview(of: other))
    #expect(!Deck.queue(book, in: lib, options: options, at: due).contains { $0.text == other })
    #expect(Deck.fresh(book, in: lib, options: .init(skills: [.listen]), at: due, extra: 5).isEmpty)
    options.everyday = false
    #expect(Deck.queue(book, in: lib, options: options, at: due).first == Flashcard(other, .read))
    options.everyday = true
    try book.apply(Mark(other, "save", at: due))
    #expect(Deck.queue(book, in: lib, options: options, at: due).first == Flashcard(other, .read))
    #expect(book.nextReview(of: other) == due)
    let pending = [Flashcard(other, .read), Flashcard(other, .listen, isNew: true)]
    let extra = Set(pending.map(\.id))
    #expect(Deck.remaining(pending, notebook: book, options: options, extra: extra, at: due) == pending)
    try book.apply(Mark(other, "remove", at: due.addingTimeInterval(1)))
    #expect(Deck.remaining(pending, notebook: book, options: options, extra: extra, at: due).isEmpty)
    #expect(book.nextReview(of: other) == due)
    for text in cards {
        try book.apply(Mark(text, "rate", value: Recall.good.rawValue, at: due))
    }
    #expect(Deck.fresh(book, in: lib, options: options, at: due, extra: 5).isEmpty)
    options.everyday = false
    #expect(Deck.fresh(book, in: lib, options: options, at: due, extra: 5).count == 5)
}

@Test func hintsPreferEverydayMeaningsWithoutChangingTheReaderIndex() throws {
    let lib = try sample.get()
    for (key, term) in Library.preferredUses {
        #expect(lib.uses[key]?.contains(term) == true, "\(term) missing for \(key)")
        #expect(lib.example(for: key)?.text == term, "Example for \(key)")
    }
    for (key, term) in ["等": "等一下", "份": "一份", "东": "东门", "去": "我也想去", "小": "小碗",
                        "冷": "今天很冷", "远": "有点远", "关": "关门", "停": "停车", "开": "开门"] {
        #expect(lib.listeningPrompt(for: key).spoken == term)
    }
    #expect(!lib.teachingUses(of: "等", basicsOnly: true).contains("二等座"))
    #expect(lib.teachingUses(of: "等").contains("二等座"))
}

@Test func topicAndBookmarkPreferencesApplyAcrossNewCardSkills() throws {
    let lib = try sample.get()
    var book = Notebook()
    let word = "接你"
    let saved = "画蛇添足"
    try book.apply(Mark(saved, "save", at: start))
    var options = DeckOptions(skills: [.read], prioritizeSaved: false, startingWords: [word, word])
    #expect(!Deck.everyday.contains(word))
    #expect(Deck.fresh(book, in: lib, options: options, at: start).first?.text == word)
    let tomorrow = start.addingTimeInterval(86400)
    try book.apply(Mark(word, "rate", value: Recall.easy.rawValue, at: start))
    options.skills = [.listen]
    #expect(Deck.fresh(book, in: lib, options: options, at: tomorrow).map(\.text) == [word])
    options.source = .saved
    #expect(Deck.fresh(book, in: lib, options: options, at: tomorrow).isEmpty)
    options.source = .walk
    options.skills = [.read]
    for key in Deck.everyday {
        try book.apply(Mark(key, "rate", value: Recall.good.rawValue, at: start))
    }
    #expect(Deck.fresh(book, in: lib, options: options, at: tomorrow).map(\.text) == [saved])
    try book.apply(Mark(saved, "rate", value: Recall.easy.rawValue, at: start))
    options.skills = [.listen]
    #expect(Deck.fresh(book, in: lib, options: options, at: tomorrow).map(\.text) == [word, saved])
    options.prioritizeSaved = true
    #expect(Deck.fresh(book, in: lib, options: options, at: tomorrow).map(\.text) == [saved, word])
}
