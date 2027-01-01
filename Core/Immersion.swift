import Foundation
import FSRS
import AmbientKit

public enum Topic: Int, CaseIterable, Codable, Identifiable, Sendable {
    case repair, travel, meals, care, fertility, pregnancy, earlyYears, school, neighborhood, numbers

    public var id: Int { rawValue }
    public var isPrivate: Bool {
        switch self {
        case .repair, .travel, .meals, .neighborhood, .numbers: false
        default: true
        }
    }

    public var title: String {
        switch self {
        case .repair: "Making yourself understood"
        case .travel: "Getting around"
        case .meals: "Food and shops"
        case .care: "Clinics and hospitals"
        case .fertility: "Fertility and genetics"
        case .pregnancy: "Pregnancy, birth, and recovery"
        case .earlyYears: "The early years"
        case .school: "Elementary school"
        case .neighborhood: "Home and neighborhood"
        case .numbers: "Numbers and time"
        }
    }

    public var script: String {
        switch self {
        case .repair: "請問"
        case .travel: "捷運"
        case .meals: "外帶"
        case .care: "掛號"
        case .fertility: "諮詢"
        case .pregnancy: "產檢"
        case .earlyYears: "托育"
        case .school: "國小"
        case .neighborhood: "生活"
        case .numbers: "幾點"
        }
    }

    public var symbol: String {
        switch self {
        case .repair: "bubble.left.and.bubble.right"
        case .travel: "tram"
        case .meals: "takeoutbag.and.cup.and.straw"
        case .care: "cross.case"
        case .fertility: "list.clipboard"
        case .pregnancy: "heart.text.clipboard"
        case .earlyYears: "figure.and.child.holdinghands"
        case .school: "backpack"
        case .neighborhood: "house"
        case .numbers: "clock"
        }
    }
}

extension Substring {
    var isAcronym: Bool { !isEmpty && utf8.allSatisfy { (65...90).contains($0) } }
}

public struct MandarinLine: Decodable, Hashable, Sendable {
    public let traditional: String
    public let simplified: String
    public let pinyin: String
    public let english: String

    public var zhuyin: String? {
        var parts = [String]()
        for word in pinyin.split(separator: " ") {
            if word.isAcronym { parts.append(String(word)) }
            else if let sounds = Zhuyin.syllable(String(word)) { parts.append(sounds) }
            else { return nil }
        }
        return parts.joined(separator: " ")
    }

    public struct Writing: Sendable {
        public let simplified: String
        public let traditional: String
        public let readings: [String]
    }

    /// Index the printed Han characters only. Punctuation, prices and
    /// Latin abbreviations should never shift the reading onto another glyph.
    public var writing: Writing? {
        let keep: (Character) -> Bool = { letter in
            letter.unicodeScalars.count == 1 && letter.unicodeScalars.first?.properties.isIdeographic == true
        }
        let sc = simplified.filter(keep)
        let tc = traditional.filter(keep)
        let readings = pinyin.split(separator: " ").filter { !$0.isAcronym }.map(String.init)
        guard !tc.isEmpty, sc.count == readings.count, sc.count == tc.count else { return nil }
        return Writing(simplified: sc, traditional: tc, readings: readings)
    }
    public func face(_ order: ReadingOrder) -> String { order.traditional ? traditional : simplified }

    init(_ row: [String]) {
        traditional = row[1]
        simplified = row[2]
        pinyin = row[3]
        english = row[4]
    }

    public func matches(_ term: String) -> Bool {
        let string = term.trimmingCharacters(in: .whitespacesAndNewlines)
        if string.isEmpty { return true }
        let token = Self.fold(string)
        guard !token.isEmpty else { return false }
        return [traditional, simplified, pinyin, english, zhuyin ?? ""].contains { Self.fold($0).contains(token) }
    }

    static func fold(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive],
                     locale: Locale(identifier: "en_US_POSIX")).filter { !$0.isWhitespace }
    }
}

public struct CourseWord: Identifiable, Sendable {
    public let topic: Topic
    public let line: MandarinLine
    public let basic: Bool
    let position: Int
    let related: Topic?

    /// The same word can appear in two topic lists without a second grade.
    public func belongs(to subject: Topic) -> Bool {
        topic == subject || related == subject
    }

    public var id: String { "word.\(topic.rawValue).\(line.traditional)" }

    /// Hide a spelling or usage note in the English-to-Mandarin direction.
    /// Keep the complete gloss, including other names, on the answer.
    public var speakingPrompt: String {
        let text = line.english
        guard text.unicodeScalars.contains(where: { $0.properties.isIdeographic }),
              let comma = text.firstIndex(of: ",") else { return text }
        return String(text[..<comma])
    }

    /// Examples are optional context for a word, never another scheduled item.
    public var sentence: MandarinLine? { Self.examples[line.traditional] }

    private static let examples: [String: MandarinLine] = {
        var result = [String: MandarinLine]()
        for row in TaiwanFiles.rows("Examples") where row.count == 5 {
            let sentence = MandarinLine(row)
            for target in row[0].split(separator: " ") {
                result[String(target)] = sentence
            }
        }
        return result
    }()
}

public struct HelpPhrase: Identifiable, Sendable {
    public let section: Int
    public let line: MandarinLine
    public var id: String { line.traditional }
}

public struct Conversation: Decodable, Identifiable, Sendable {
    public let id: Int
    public let topic: Topic
    public let title, situation, goal, feedback: String
    public let turns: [MandarinLine]
    public let question: String
    public let choices: [String]
    public let answer: Int
    public var key: String { "talk.\(id)" }
    public var priority: Int? { Taiwan.visuals[id]?.priority }
    public var focus: [String] { Taiwan.visuals[id]?.focus ?? [] }
    public var opening: MandarinLine { turns[0] }
    public var reply: MandarinLine { turns[1] }
    public var response: MandarinLine { turns[2] }
    public var change: MandarinLine { turns[3] }
}

public struct Contrast: Sendable {
    public let title, cue, task, answer: String
    public let source: URL?
}

public struct SceneCard: Sendable {
    public let first, firstImage, changed, changedImage: String
    public let priority: Int?
    public let focus: [String]
}

public enum Taiwan {
    public static let visuals: [Int: SceneCard] = {
        var result = [Int: SceneCard]()
        for row in TaiwanFiles.rows("Scenes") where row.count == 7 {
            if let id = Int(row[0]) {
                result[id] = SceneCard(first: row[1], firstImage: row[2], changed: row[3], changedImage: row[4],
                                       priority: Int(row[5]), focus: row[6].split(separator: " ").map(String.init))
            }
        }
        return result
    }()
    public static let words: [CourseWord] = TaiwanFiles.rows("Words").enumerated().compactMap { index, row in
        guard row.count == 7, let id = Int(row[0]), let topic = Topic(rawValue: id),
              row[5] == "core" || row[5] == "more" else { return nil }
        let related = Int(row[6]).flatMap(Topic.init(rawValue:))
        guard row[6] == "-" || related?.isPrivate == topic.isPrivate else { return nil }
        return CourseWord(topic: topic, line: MandarinLine(row), basic: row[5] == "core", position: index, related: related)
    }
    public static let stories: [Int: [MandarinLine]] = {
        var chapters = [Int: [MandarinLine]]()
        for row in TaiwanFiles.rows("Stories") where row.count == 5 {
            if let stage = Int(row[0]) { chapters[stage, default: []].append(MandarinLine(row)) }
        }
        return chapters
    }()
    public static let phrases: [HelpPhrase] = TaiwanFiles.rows("Help").compactMap { row in
        guard row.count == 5, let id = Int(row[0]) else { return nil }
        return HelpPhrase(section: id, line: MandarinLine(row))
    }
    public static let conversations: [Conversation] = {
        guard let url = TaiwanFiles.resource("Conversations", type: "json"), let data = try? Data(contentsOf: url),
              let conversations = try? JSONDecoder().decode([Conversation].self, from: data) else { return [] }
        return conversations.filter { $0.turns.count == 4 && $0.choices.count == 2 && $0.choices.indices.contains($0.answer) }
    }()
    public static let contrasts: [String: Contrast] = {
        var lookup = [String: Contrast]()
        for row in TaiwanFiles.rows("Cues") where row.count == 6 {
            lookup[row[0]] = Contrast(title: row[1], cue: row[2], task: row[3], answer: row[4],
                                      source: URL(string: row[5]))
        }
        return lookup
    }()
    public static func terms(in topic: Topic) -> [CourseWord] { words.filter { $0.belongs(to: topic) } }
    public static func scenes(in topic: Topic) -> [Conversation] {
        conversations.filter { $0.topic == topic }.sorted {
            ($0.priority ?? .max, $0.id) < ($1.priority ?? .max, $1.id)
        }
    }

    public static func word(_ key: String, privateStudy: Bool) -> CourseWord? {
        words.first { $0.id == key && $0.topic.isPrivate == privateStudy }
    }

    public static func scene(_ id: Int, privateStudy: Bool) -> Conversation? {
        conversations.first { $0.id == id && $0.topic.isPrivate == privateStudy }
    }
}

/// Keeps explicit learner ratings separate from the notebook. Public and
/// private course records are never merged, exported, or passed to extensions.
public struct CourseRecord: Codable, Sendable {
    public let privateStudy: Bool
    private var cards = [String: Card]()
    private var grades = [String: UUID]()
    public private(set) var vocabularyRevision = UUID()
    public private(set) var hidden = Set<Topic>()
    public private(set) var replies = [Int: Int]()
    public private(set) var decisions = [Int: Bool]()
    public private(set) var savedWords = Set<String>()
    public private(set) var recentSeconds = [String: Int]()
    public private(set) var resume: StudySession?
    public private(set) var practicing = Set<String>()
    public private(set) var story = 0
    public var filename: String { privateStudy ? "local.json" : "everyday.json" }

    public init(privateStudy: Bool) { self.privateStudy = privateStudy }

    private func permits(_ topic: Topic) -> Bool {
        privateStudy == topic.isPrivate && !hidden.contains(topic)
    }

    public mutating func toggle(_ topic: Topic) {
        guard privateStudy, topic.isPrivate else { return }
        if !hidden.insert(topic).inserted { hidden.remove(topic) }
        if let resume, let scene = Taiwan.scene(resume.scene, privateStudy: privateStudy),
           scene.topic == topic { self.resume = nil }
    }

    public func revision(_ key: String) -> UUID? { grades[key] }
    public func due(_ key: String) -> Date? { cards[key]?.due }
    public func isDue(_ key: String, at date: Date = .now) -> Bool { (cards[key]?.due ?? .distantPast) <= date }

    @discardableResult public mutating func rate(_ word: CourseWord, _ score: Recall, at date: Date = .now) -> Bool {
        guard permits(word.topic) else { return false }
        return grade(word.id, score, at: date)
    }

    @discardableResult public mutating func rate(_ scene: Conversation, _ score: Recall, at date: Date = .now) -> Bool {
        guard permits(scene.topic) else { return false }
        return grade(scene.key, score, at: date)
    }

    private mutating func grade(_ key: String, _ score: Recall, at date: Date) -> Bool {
        guard isDue(key, at: date),
              let response = try? Notebook.fsrs.next(card: cards[key] ?? Card(due: date), now: date, grade: score.rating)
        else { return false }
        cards[key] = response.card
        grades[key] = UUID()
        if !privateStudy, key.hasPrefix("word.") {
            vocabularyRevision = UUID()
        }
        practicing.insert(key)
        return true
    }

    public mutating func save(_ word: CourseWord) {
        guard permits(word.topic) else { return }
        if !savedWords.insert(word.id).inserted { savedWords.remove(word.id) }
        if !privateStudy { vocabularyRevision = UUID() }
    }

    public mutating func save(_ phrase: PhraseTurn) {
        guard !privateStudy else { return }
        if !savedWords.insert(phrase.bookmark).inserted { savedWords.remove(phrase.bookmark) }
    }

    @discardableResult public mutating func rate(_ phrase: PhraseTurn, speech: StudyPreferences.Speech,
                                                prior: UUID?, _ score: Recall, at date: Date = .now) -> Bool {
        let key = phrase.key(speech)
        guard !privateStudy, revision(key) == prior else { return false }
        return grade(key, score, at: date)
    }

    public func ambientWords(savedOnly: Bool) -> [DueReading] {
        guard !privateStudy else { return [] }
        return Taiwan.words.compactMap { word in
            guard !word.topic.isPrivate, let card = cards[word.id], card.state == .review,
                  let last = card.lastReview, let grade = grades[word.id],
                  !savedOnly || savedWords.contains(word.id),
                  let quiz = PublicQuiz.byTarget[word.id]?.first,
                  quiz.traditional == word.line.traditional && quiz.simplified == word.line.simplified else { return nil }
            return DueReading(target: word.id, due: card.due, grade: grade, reviewed: last)
        }
    }

    public mutating func attempted(_ scene: Conversation, correct: Bool, spoke: Bool) {
        guard permits(scene.topic) else { return }
        if spoke { replies[scene.id, default: 0] += 1 }
        decisions[scene.id] = correct
    }

    /// General sessions cover everyday conversations or clinic basics.
    /// Private family topics and more detailed lessons require a deliberate choice.
    public func suggestions(at date: Date = .now, in topic: Topic? = nil,
                            includeMore: Bool = false) -> [Conversation] {
        let pool = Taiwan.conversations.filter { permits($0.topic) && (topic == nil || topic == $0.topic) }
        let basics = pool.filter { $0.priority != nil }
        let selected = topic != nil && (includeMore || basics.isEmpty) ? pool : basics
        func order(_ scene: Conversation) -> (Int, Date, Int, Int) {
            let rank = scene.priority ?? .max
            if let review = cards[scene.key]?.due { return (review <= date ? 0 : 4, review, rank, scene.id) }
            if decisions[scene.id] == false { return (1, .distantPast, rank, scene.id) }
            return (decisions[scene.id] == nil ? 2 : 3, .distantPast, rank, scene.id)
        }
        return selected.sorted { order($0) < order($1) }
    }

    public func terms(in topic: Topic? = nil, search: String = "", savedOnly: Bool = false,
                      includeMore: Bool = false) -> [CourseWord] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        let expanded = includeMore || savedOnly || !query.isEmpty
        return Taiwan.words.filter { word in
            guard permits(word.topic), expanded || word.basic,
                  !savedOnly || savedWords.contains(word.id) else { return false }
            if let topic {
                guard permits(topic), word.belongs(to: topic) else { return false }
            } else if privateStudy && word.topic != .care { return false }
            return query.isEmpty || word.line.matches(query)
        }
    }

    public func vocabulary(at date: Date = .now, in topic: Topic? = nil,
                           includeMore: Bool = false) -> [CourseWord] {
        ready(terms(in: topic, includeMore: includeMore), at: date)
    }

    public func ready(_ terms: [CourseWord], at date: Date = .now) -> [CourseWord] {
        func order(_ word: CourseWord) -> (Int, Date, Int) {
            if let due = cards[word.id]?.due { return (0, due, word.position) }
            return (savedWords.contains(word.id) ? 1 : 2, .distantPast, word.position)
        }
        return terms.filter { permits($0.topic) && isDue($0.id, at: date) }
            .sorted { order($0) < order($1) }
    }

    /// Only link an example when the speaker uses this word in its intended
    /// sense. For example, 號 in 對號座 doesn't teach an address number.
    public func example(for word: CourseWord) -> Conversation? {
        guard permits(word.topic) else { return nil }
        return Taiwan.conversations.filter {
            permits($0.topic) && $0.focus.contains(word.line.traditional)
        }.min { ($0.priority ?? .max, $0.id) < ($1.priority ?? .max, $1.id) }
    }

    fileprivate func reviewWords(for scene: Conversation, at date: Date) -> [CourseWord] {
        guard permits(scene.topic) else { return [] }
        let targets = Set(scene.focus)
        let pool = Taiwan.words.filter { word in
            (word.basic || scene.priority == nil && targets.contains(word.line.traditional)) &&
            (word.belongs(to: scene.topic) || targets.contains(word.line.traditional))
        }
        return ready(pool, at: date)
    }

    public mutating func checkpoint(_ session: StudySession?) {
        if let session {
            guard let scene = Taiwan.scene(session.scene, privateStudy: privateStudy), permits(scene.topic) else { return }
        }
        resume = session
    }

    public func minutes(on date: Date, calendar: Calendar = .current) -> Int {
        recentSeconds[PracticeLedger.day(date, calendar: calendar), default: 0] / 60
    }

    public func week(answers: [String: Int] = [:], ending date: Date = .now, calendar: Calendar = .current) -> [StudyDay] {
        (-6...0).compactMap { n in
            guard let day = calendar.date(byAdding: .day, value: n, to: date) else { return nil }
            let key = PracticeLedger.day(day, calendar: calendar)
            return StudyDay(date: day, minutes: minutes(on: day, calendar: calendar),
                            answers: privateStudy ? 0 : answers[key, default: 0])
        }
    }

    public mutating func finish(_ session: StudySession, at date: Date = .now, calendar: Calendar = .current) {
        guard let scene = Taiwan.scene(session.scene, privateStudy: privateStudy), permits(scene.topic) else { return }
        if session.elapsed >= 1 {
            let day = PracticeLedger.day(date, calendar: calendar)
            recentSeconds[day, default: 0] += Int(session.elapsed.rounded())
        }
        let cutoff = calendar.date(byAdding: .day, value: -27, to: date) ?? date
        let oldest = PracticeLedger.day(cutoff, calendar: calendar)
        recentSeconds = recentSeconds.filter { $0.key >= oldest }
        resume = nil
        story += 1
    }
}

public struct StudyDay: Identifiable, Sendable {
    public let date: Date
    public var id: Date { date }
    public let minutes: Int
    public let answers: Int
}

public enum StudyBlock: Int, CaseIterable, Codable, Sendable {
    case review, listen, respond, read, retell
    public var title: String {
        switch self {
        case .review: "Recall"
        case .listen: "Listen"
        case .respond: "Speak"
        case .read: "Read"
        case .retell: "Retell"
        }
    }
}

public enum ReviewFocus: Codable, Sendable, Equatable {
    case reading(key: String, lastReview: Date, word: String?, index: Int?, face: String, preview: Bool,
                 printedWord: String? = nil)
    case word(String, prior: UUID?)

    public var key: String {
        switch self {
        case .reading(let key, _, _, _, _, _, _): "read." + key
        case .word(let id, _): id
        }
    }

    public func activeWord(in record: CourseRecord, at now: Date = .now) -> CourseWord? {
        guard case let .word(id, prior) = self, record.revision(id) == prior, record.isDue(id, at: now),
              let word = Taiwan.word(id, privateStudy: record.privateStudy),
              !record.hidden.contains(word.topic) else { return nil }
        return word
    }

    public func available(in notebook: Notebook, library: Library, options: DeckOptions = DeckOptions(),
                          at now: Date = .now) -> Bool {
        guard case let .reading(key, last, word, index, face, _, printedWord) = self,
              options.includes(key, saved: notebook.saved),
              let due = notebook.nextReview(of: key), due <= now, library.items[key] != nil else { return false }
        let current = StudyPrompt(Flashcard(key, .read), in: library, notebook: notebook)
        return current.lastReview == last && current.context?.word == word && current.context?.index == index
            && (printedWord == word || (library.supportsForms && printedWord == word.map(Scripts.traditional)))
            && (key == face || (library.supportsForms && current.traditional == face))
    }
}

public struct StudySession: Codable, Sendable, Equatable {
    public let minutes: Int
    public private(set) var block = StudyBlock.review
    public private(set) var scene: Int
    public private(set) var elapsed: TimeInterval = 0
    public private(set) var blockSeconds: TimeInterval = 0
    public var step = 0
    public var decision: Int?
    public var spoke = false
    public var revealed = false
    public var reviewed = [String]()
    public var focus: ReviewFocus?
    public var practiced = [Int]()
    public var helped = false
    public var listeningText = false
    public private(set) var graded = false
    private var prior: UUID?

    public init(minutes: Int, scene: Int, prior: UUID? = nil) {
        self.prior = prior
        self.minutes = [5, 30, 60].contains(minutes) ? minutes : 5
        self.scene = scene
    }

    public var seconds: [Int] {
        switch minutes {
        case 60: [600, 600, 900, 900, 600]
        case 30: [420, 360, 420, 360, 240]
        default: [60, 60, 60, 60, 60]
        }
    }
    public var remaining: Int { max(0, seconds[block.rawValue] - Int(blockSeconds)) }
    public var isLast: Bool { block == .retell }

    public mutating func study(for delta: TimeInterval) {
        guard delta.isFinite, delta > 0 else { return }
        // A block waits at its boundary. Leaving the screen awake after
        // one prompt cannot complete the other four blocks.
        let budget = TimeInterval(seconds[block.rawValue])
        let credited = min(delta, max(0, budget - blockSeconds))
        elapsed += credited
        blockSeconds += credited
    }

    public mutating func prepareReview(in record: CourseRecord, at now: Date = .now,
                                       cards: () -> ReviewFocus? = { nil }) {
        guard block == .review, focus == nil,
              let current = Taiwan.scene(scene, privateStudy: record.privateStudy) else { return }
        if !record.privateStudy, let card = cards(), !reviewed.contains(card.key) {
            focus = card
            return
        }
        let words = record.reviewWords(for: current, at: now).filter { !reviewed.contains($0.id) }
        let match = current.focus.lazy.compactMap { target in
            words.first { $0.line.traditional == target }
        }.first
        let choice = words.first { record.due($0.id) != nil || record.savedWords.contains($0.id) }
            ?? match ?? words.first
        focus = choice.map { .word($0.id, prior: record.revision($0.id)) }
    }

    public mutating func finishReview() {
        guard block == .review, let focus else { return }
        reviewed.append(focus.key)
        self.focus = nil
        revealed = false
    }

    public mutating func advance() {
        guard let next = StudyBlock(rawValue: block.rawValue + 1) else { return }
        block = next
        blockSeconds = 0
        focus = nil
        step = 0
        revealed = false
        listeningText = false
        if next == .listen { decision = nil; spoke = false }
    }

    public func canRate(in record: CourseRecord, at date: Date = .now) -> Bool {
        guard let turn = Taiwan.scene(scene, privateStudy: record.privateStudy), !record.hidden.contains(turn.topic),
              let decision, turn.choices.indices.contains(decision) else { return false }
        return block == .retell && spoke && !helped && !graded && record.revision(turn.key) == prior
            && record.isDue(turn.key, at: date)
    }

    /// A resumed turn and its rating are a single file replacement.
    public mutating func rate(_ score: Recall, in record: inout CourseRecord, at date: Date = .now) -> Bool {
        guard canRate(in: record, at: date), let turn = Taiwan.scene(scene, privateStudy: record.privateStudy),
              record.rate(turn, score, at: date) else { return false }
        graded = true
        record.checkpoint(self)
        return true
    }

    public mutating func change(to id: Int, prior: UUID? = nil) {
        scene = id
        self.prior = prior
        graded = false
        helped = false
        decision = nil
        spoke = false
        revealed = false
        step = 0
        listeningText = false
    }
}
