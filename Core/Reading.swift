import Foundation

public struct Place: Decodable, Identifiable, Sendable {
    public let id, title, name, symbol, focus, tip: String
    public let words, phrases: [String]

    public var terms: [String] { words + phrases }
}

public struct CollectionGuide: Decodable, Identifiable, Sendable {
    public let id, title: String
    public let terms: [String]
    /// Absent for the chengyu collections. Figurative collections say `figure`.
    public let kind: Kind?

    public var figurative: Bool { kind == .figure }

    public init(id: String, title: String, terms: [String], kind: Kind? = nil) {
        self.id = id
        self.title = title
        self.terms = terms
        self.kind = kind
    }
}

public enum Kind: String, Codable, Sendable {
    case character, word, phrase, idiom, figure

    public var title: String {
        switch self {
        case .character: "Character"
        case .word: "Word"
        case .phrase: "Phrase"
        case .idiom: "Four-character expression"
        case .figure: "Word by word"
        }
    }
}

public struct Example: Codable, Equatable, Sendable {
    public let sentence, translation: String
}

public struct Reading: Codable, Identifiable, Sendable, Equatable {
    public let text, reading, meaning, note: String
    public let kind: Kind
    public let history: String?
    public let source: String?
    /// The story is a popular explanation rather than an established origin.
    public let told: Bool?
    /// A scene word whose parts tell a story, as in 马上: horse + on, right away.
    public let literal: Bool?
    public let example: Example?
    public let senses: [String]?
    public let atlasLines: [String]?
    public var id: String { text }

    /// Shows the word-by-word line before and above its meaning.
    public var readsInPieces: Bool { kind == .figure || literal == true }

    public var displayReading: String {
        guard reading.contains(" r") else { return reading }
        var joined = [String]()
        for syllable in syllables {
            if syllable == "r", !joined.isEmpty { joined[joined.count - 1] += "r" }
            else { joined.append(syllable) }
        }
        return joined.joined(separator: " ")
    }

    /// The footer can fit two longer lines. Join the closest pair without
    /// breaking a phrase or changing the text used for speech or lookup.
    public var atlasCaption: String {
        guard let lines = atlasLines, (2...3).contains(lines.count) else { return text }
        if lines.count == 2 { return lines.joined(separator: "\n") }
        let boundary = lines[0].count >= lines[2].count ? 1 : 2
        return lines.prefix(boundary).joined() + "\n" + lines.dropFirst(boundary).joined()
    }

    public var syllables: [String] { reading.split(separator: " ").map(String.init) }
    public var letters: [String] { text.map(String.init) }

    /// Preserve the tapped occurrence in pairs such as 妈妈 (mā ma).
    public func position(of letter: String, at hint: Int?) -> Int? {
        let keys = letters
        if let hint, keys.indices.contains(hint), keys[hint] == letter { return hint }
        return keys.firstIndex(of: letter)
    }

    public init(text: String, reading: String, meaning: String, note: String, kind: Kind,
                history: String? = nil, source: String? = nil, told: Bool? = nil, literal: Bool? = nil,
                example: Example? = nil, senses: [String]? = nil, atlasLines: [String]? = nil) {
        self.text = text
        self.reading = reading
        self.meaning = meaning
        self.note = note
        self.kind = kind
        self.history = history
        self.source = source
        self.told = told
        self.literal = literal
        self.example = example
        self.senses = senses
        self.atlasLines = atlasLines
    }
}

public struct Part: Decodable, Hashable, Sendable {
    public enum Role: String, Decodable, Sendable {
        case shape, meaning, sound, whole, remainder
        public var title: String {
            switch self {
            case .shape: "Shape"
            case .meaning: "Meaning clue"
            case .sound: "Sound clue"
            case .whole: "Whole form"
            case .remainder: "Other strokes"
            }
        }
    }
    public let symbol: String
    public let strokes: [Int]
    public let role: Role
    public let hint: String?
}

public struct Component: Decodable, Sendable {
    public let meaning: String
    public let reading: String
    public let full: String?
}

public struct Form: Decodable, Sendable {
    public let radical: String
    public let parts: [Part]
}

struct DictionaryFile: Decodable, Sendable {
    let forms: [String: Form]
    let labels: [String: Component]
}

struct StrokeFile: Decodable, Sendable {
    let strokes: [String: [String]]
}

struct ReaderFile: Decodable, Sendable {
    let places: [Place]
    let collections: [CollectionGuide]
    let entries: [Reading]
    let pictures: [PictureGroup]?
    let stamps: [InkStamp]?
}

struct AtlasFile: Decodable, Sendable {
    let neighborhoods: [String: [String]]
    let cells: [String]
    let width: Int
}

public struct Library: Sendable {
    public let edition: Int
    public let supportsForms: Bool
    public let places: [Place]
    public let collections: [CollectionGuide]
    public let items: [String: Reading]
    public let order: [String]
    public let characters: [String]
    public let forms: [String: Form]
    public let labels: [String: Component]
    public let strokes: [String: [String]]
    public let landmarks: AtlasLandmarks
    public let neighborhoods: [String: [String]]
    public let cells: [String]
    public let width: Int
    public let families: [String: [String]]
    public let traditionalFamilies: [String: [String]]
    public let uses: [String: [String]]
    public let placeFor: [String: Int]
    private let searchKeys: [String: String]
    public let stamps: [InkStamp]
    let stampLinks: [String: InkStamp]
    let pictures: [String: Picture]

    init(edition: Int, reader: ReaderFile, dictionary: DictionaryFile, ink: StrokeFile, atlas: AtlasFile,
         readerDigest: String? = nil) throws {
        try Self.validate(reader, dictionary, ink, atlas)
        self.edition = edition
        supportsForms = Scripts.supports(edition: edition, readerDigest: readerDigest)
        places = reader.places
        collections = reader.collections
        items = Dictionary(uniqueKeysWithValues: reader.entries.map { ($0.text, $0) })
        pictures = try Self.indexPictures(reader.pictures ?? [], items: items)
        stamps = reader.stamps ?? []
        stampLinks = try Self.indexStamps(stamps, items: items)
        forms = dictionary.forms
        labels = dictionary.labels
        strokes = ink.strokes
        neighborhoods = atlas.neighborhoods
        cells = atlas.cells
        width = atlas.width
        landmarks = AtlasLandmarks(cells: atlas.cells, width: atlas.width, pictures: pictures)
        let terms = places.flatMap(\.terms) + collections.flatMap(\.terms)
        var seen = Set<String>()
        var sequence = [String]()
        var related = [String: [String]]()
        var context = [String: Int]()
        var family = [String: [String]]()
        for (index, place) in places.enumerated() {
            for term in place.terms {
                context[term] = index
                for c in term.map(String.init) where context[c] == nil { context[c] = index }
            }
        }
        for term in terms {
            for key in term.map(String.init) {
                if related[key]?.last != term { related[key, default: []].append(term) }
                if seen.insert(key).inserted { sequence.append(key) }
            }
        }
        for key in sequence {
            for part in forms[key]?.parts ?? [] where part.role != .whole && part.role != .remainder {
                if family[part.symbol]?.last != key { family[part.symbol, default: []].append(key) }
            }
        }
        for (key, label) in labels {
            if let base = label.full, let more = family[key] {
                family[base, default: []].append(contentsOf: more)
            }
        }
        characters = sequence
        traditionalFamilies = supportsForms ? Self.traditionalFamilies(sequence, forms: forms) : [:]
        order = sequence + terms
        uses = related
        families = family.mapValues { group in
            var unique = Set<String>()
            return group.filter { unique.insert($0).inserted }
        }
        placeFor = context
        var search = [String: String]()
        for entry in reader.entries {
            let roman = Self.fold(entry.reading)
            var fields = [entry.text, roman, roman.replacingOccurrences(of: " ", with: "")]
            if supportsForms, let pair = Scripts.entry(entry.text) {
                fields += pair.spellings.filter { Scripts.variant($0) == nil }
                if let local = pair.reading {
                    fields += [Self.fold(local), Self.fold(local).replacingOccurrences(of: " ", with: "")]
                }
            }
            fields.append(Self.fold(entry.meaning))
            search[entry.text] = fields.joined(separator: "\n")
        }
        searchKeys = search
    }

    public func search(_ input: String, limit: Int = 75) -> [String] {
        let word = Self.fold(input.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !word.isEmpty, limit > 0 else { return [] }
        let exact = key(for: word)
        var hits = [[String]](repeating: [], count: 4)
        for text in order {
            guard let key = searchKeys[text], key.contains(word) else { continue }
            if text == exact { hits[0].append(text) }
            else if text.hasPrefix(word) || key.contains("\n" + word + "\n") || key.hasSuffix("\n" + word) {
                hits[1].append(text)
            } else if key.contains("\n" + word) || text.contains(word) { hits[2].append(text) }
            else { hits[3].append(text) }
        }
        var results = Array(hits.joined())
        if let members = families[word] {
            let others = members.filter { !results.contains($0) }
            results.insert(contentsOf: others, at: results.first != nil && results.first == exact ? 1 : 0)
        }
        return Array(results.prefix(limit))
    }

    public func meaning(of word: Reading, at index: Int) -> String {
        guard word.letters.indices.contains(index) else { return "" }
        if let override = word.senses, override.indices.contains(index), !override[index].isEmpty {
            return override[index]
        }
        return items[word.letters[index]]?.meaning ?? ""
    }

    /// Word by word, as in 吃 eat + 醋 vinegar, before the figurative meaning.
    public func literally(_ word: Reading) -> [String] {
        word.letters.indices.map { meaning(of: word, at: $0) }
    }

    public func near(_ text: String) -> [String] {
        if let direct = neighborhoods[text] { return direct }
        guard let first = uses[text]?.first else { return [] }
        return neighborhoods[first] ?? []
    }

    public func start(in place: Place, excluding seen: Set<String>) -> String {
        if !seen.contains(place.focus) { return place.focus }
        for text in place.terms {
            for ch in text.map(String.init) where !seen.contains(ch) { return ch }
        }
        return place.focus
    }

    private static func fold(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive],
                     locale: Locale(identifier: "en_US_POSIX"))
    }
}
