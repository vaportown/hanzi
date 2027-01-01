import Foundation

/// One line in an original scene. A bar marks a word boundary for this
/// occurrence. Punctuation, prices and line breaks remain part of the source.
public struct PassageLine: Decodable, Hashable, Sendable {
    public let speaker: String?
    public let time: String?
    public let words: String
    public let translation: String?
    private let literal: Bool?
    public var text: String { literal == true ? words : words.replacingOccurrences(of: "|", with: "") }

    public init(literal text: String) {
        words = text
        literal = true
        speaker = nil
        time = nil
        translation = nil
    }

    public init(_ words: String, translation: String? = nil, speaker: String? = nil, time: String? = nil) {
        self.words = words
        self.translation = translation
        self.speaker = speaker
        self.time = time
        literal = nil
    }

    public func shown(_ order: ReadingOrder) -> String {
        guard literal != true, order.traditional else { return text }
        return Scripts.sentence(text) ?? text
    }

    public func spans(in library: Library) -> [WordSpan] {
        var offset = 0
        var spans = [WordSpan]()
        let groups = literal == true ? [words[...]] : words.split(separator: "|")
        for group in groups {
            for span in library.segments(in: String(group), includeVariants: literal == true) {
                spans.append(WordSpan(text: span.text, key: span.key, first: offset, known: span.known || span.hasVariant))
                offset += span.text.count
            }
        }
        return spans
    }

    /// Look outward only within this line. The longest containing phrase
    /// determines the local reading of a single character.
    public func occurrence(at offset: Int, in library: Library) -> WordOccurrence? {
        let letters = Array(text)
        guard letters.indices.contains(offset) else { return nil }
        let final = min(letters.count, 16)
        for width in stride(from: final, through: 2, by: -1) {
            let low = max(0, offset + 1 - width)
            let high = min(offset, letters.count - width)
            for start in low...high {
                guard let key = library.key(for: String(letters[start..<(start + width)])) else { continue }
                if key == "从前", start + 2 < letters.count,
                   library.key(for: String(letters[start + 2])) == "门" { continue }
                return WordOccurrence(text: key, index: offset - start)
            }
        }
        return nil
    }
}

public struct WordSpan: Identifiable, Hashable, Sendable {
    public let text: String
    public let key: String
    public let first: Int
    public let known: Bool
    public var id: Int { first }
    public var range: Range<Int> { first..<(first + text.count) }
}

public struct Decision: Decodable, Hashable, Sendable {
    public let question: String
    public let choices: [String]
    public let answer: Int
    public let wrong: [String]
    public let hint: String
    public let why: String
}

public struct Passage: Decodable, Hashable, Identifiable, Sendable {
    public enum Format: String, Decodable, Sendable {
        case message, receipt, note, notice, board, story, shapes, saying
    }

    /// Each ID identifies one edition of the printed line. Changing its
    /// wording or answer requires a new ID so a saved position stays valid.
    public let id: Int
    public let title, label: String
    public let time: String?
    public let format: Format
    public let lines: [PassageLine]
    public let translation: String?
    public let focus: String
    public let related: String?
    public let note: String
    public let decision: Decision?
    public let family: Int?
    public let day: Int?
    public let parent: Int?

    public var text: String { lines.map(\.text).joined(separator: "\n") }

    public func shown(_ order: ReadingOrder) -> String {
        lines.map { $0.shown(order) }.joined(separator: "\n")
    }
    /// Previously opened terms describe overlap without predicting mastery.
    public func distinctTerms(in library: Library) -> Set<String> {
        Set(lines.flatMap { $0.spans(in: library) }.filter(\.known).map(\.key))
    }

    public var heldOut: Bool { day != nil }
    public var story: Bool { format == .story }

    public func source(of key: String, line: Int? = nil, offset: Int? = nil) -> BookmarkSource? {
        guard !key.isEmpty else { return nil }
        for i in lines.indices where line == nil || line == i {
            let text = lines[i].text
            if let offset {
                guard offset >= 0, text.dropFirst(offset).hasPrefix(key) else { continue }
                return BookmarkSource(passage: id, line: i, offset: offset)
            }
            if let range = text.range(of: key) {
                return BookmarkSource(passage: id, line: i, offset: text.distance(from: text.startIndex, to: range.lowerBound))
            }
        }
        return nil
    }
}

/// An optional location on a saved entry. Earlier notebook versions keep
/// the integer unchanged. No private text or reading results enter it.
public struct BookmarkSource: Hashable, Sendable {
    public let passage, line, offset: Int
    public var value: Int { passage * 1_000_000 + line * 10_000 + offset }

    public init?(passage: Int, line: Int, offset: Int) {
        guard (1...99_999).contains(passage), (0..<100).contains(line), (0..<10_000).contains(offset) else { return nil }
        self.passage = passage
        self.line = line
        self.offset = offset
    }

    public init?(value: Int) {
        guard value >= 0 else { return nil }
        self.init(passage: value / 1_000_000, line: value / 10_000 % 100, offset: value % 10_000)
    }

    public func contains(_ key: String, in scene: Passage) -> Bool {
        passage == scene.id && scene.lines.indices.contains(line) && scene.lines[line].text.dropFirst(offset).hasPrefix(key)
    }
}

extension Notebook {
    public func source(for key: String) -> BookmarkSource? {
        guard saved.contains(key), let value = marks.last(where: { $0.text == key && $0.action == "save" })?.value,
              let source = BookmarkSource(value: value), let passage = ReadingRoom.passage(source.passage),
              !passage.heldOut, source.contains(key, in: passage) else { return nil }
        return source
    }
}

public enum ReadingRoom {
    public static let passages: [Passage] = {
        guard let url = Bundle.module.url(forResource: "Passages", withExtension: "json"),
              let bytes = try? Data(contentsOf: url),
              let readings = try? JSONDecoder().decode([Passage].self, from: bytes) else { return [] }
        return readings
    }()

    public static func passage(_ id: Int) -> Passage? { passages.first { $0.id == id } }
    public static var wayHome: [Passage] { passages.filter { (101...103).contains($0.id) } }
    public static var changes: [Passage] { passages.filter { (201...203).contains($0.id) } }
    public static var stories: [Passage] { passages.filter(\.story) }
    public static var comparisons: [Passage] { passages.filter { $0.format == .shapes || $0.format == .saying } }
    public static let topics = ["Family", "Food", "Shops", "Street", "Metro", "Rail", "Airport", "Errands"]

    public static func topic(_ family: Int) -> String {
        guard (1...16).contains(family) else { return "Everyday reading" }
        return topics[(family - 1) / 2]
    }

    public static func series(_ family: Int) -> [Passage] {
        passages.filter { $0.family == family && !$0.heldOut }
    }
}

extension Passage {
    public var series: [Passage] {
        if heldOut { return [] }
        if let family { return ReadingRoom.series(family) }
        if story { return ReadingRoom.stories }
        if format == .shapes || format == .saying { return ReadingRoom.comparisons }
        return parent == nil ? ReadingRoom.wayHome : ReadingRoom.changes
    }

    public var chapter: String {
        if let day { return "Day \(day)" }
        if let family { return ReadingRoom.topic(family) }
        if story { return "Four bowls" }
        if format == .shapes { return "The 青 family" }
        if format == .saying { return "The last line" }
        return parent == nil ? "The way home" : "Two days later"
    }

    public var ordinal: Int { (series.firstIndex { $0.id == id } ?? 0) + 1 }

    public var delay: Int? {
        if let day { return day }
        guard parent != nil else { return nil }
        return family == nil ? 2 : (id % 10 == 1 ? 3 : 10)
    }

    public var following: Passage? {
        let group = series
        return group.indices.contains(ordinal) ? group[ordinal] : nil
    }
}

extension ReadingRoom {
    /// Personalize the reading order without changing a scheduled card.
    public static func starters(for topic: Int) -> [Passage] {
        guard topics.indices.contains(topic) else { return [] }
        return [topic * 2 + 1, topic * 2 + 2].compactMap { series($0).first }
    }

    public static func link(for word: String) -> Passage? {
        let candidates = passages.filter { !$0.heldOut && $0.parent == nil }
        return candidates.first { $0.focus == word } ?? candidates.first { $0.related == word }
            ?? candidates.first { ($0.story || $0.family == nil) && $0.text.contains(word) }
    }
}
