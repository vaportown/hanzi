import Foundation

/// One prompt in a study session. The same text can be practiced in each skill
/// with an independent schedule.
public struct Flashcard: Hashable, Identifiable, Sendable {
    public let text: String
    public let skill: Skill
    public let isNew: Bool
    public var id: String { skill.rawValue + ":" + text }

    public init(_ text: String, _ skill: Skill, isNew: Bool = false) {
        self.text = text
        self.skill = skill
        self.isNew = isNew
    }
}

public struct DeckOptions: Sendable, Equatable {
    public enum Source: String, CaseIterable, Sendable {
        case walk, saved
    }

    /// New texts a day for reading. Listening and writing each add up to the
    /// same number from items that already passed their first reading steps.
    public var newPerDay: Int
    public var skills: Set<Skill>
    /// Add words once each of their characters is in practice.
    public var words: Bool
    public var source: Source

    public init(newPerDay: Int = 8, skills: Set<Skill> = [.read, .listen], words: Bool = true,
                source: Source = .walk) {
        self.newPerDay = newPerDay
        self.skills = skills
        self.words = words
        self.source = source
    }
}

public enum Deck {
    /// Due reviews first, oldest due date first across skills, then new cards.
    public static func queue(_ notebook: Notebook, in library: Library, options: DeckOptions,
                             at now: Date = .now, calendar: Calendar = .current) -> [Flashcard] {
        var due = [(Date, Flashcard)]()
        for skill in Skill.allCases where options.skills.contains(skill) {
            let dates = notebook.practicing(skill)
            for text in notebook.due(at: now, in: library, skill: skill) {
                guard options.source == .walk || notebook.saved.contains(text) else { continue }
                due.append((dates[text] ?? now, Flashcard(text, skill)))
            }
        }
        due.sort { ($0.0, $0.1.id) < ($1.0, $1.1.id) }
        return due.map(\.1) + fresh(notebook, in: library, options: options, at: now, calendar: calendar)
    }

    public static func fresh(_ notebook: Notebook, in library: Library, options: DeckOptions,
                             at now: Date = .now, calendar: Calendar = .current) -> [Flashcard] {
        let limit = max(0, min(100, options.newPerDay))
        var result = [Flashcard]()
        if options.skills.contains(.read) {
            let budget = max(0, limit - notebook.introducedToday(.read, at: now, calendar: calendar))
            let reading = notebook.practicing(.read)
            var picks = [String]()
            let candidates: [String]
            switch options.source {
            case .walk:
                var words = [String]()
                if options.words {
                    words = library.order.filter { text in
                        guard text.count > 1, reading[text] == nil, library.items[text]?.kind == .word else { return false }
                        return text.allSatisfy { notebook.settled(String($0)) }
                    }
                }
                let characters = library.characters.filter { reading[$0] == nil }
                // Alternate so a new word reinforces characters already met.
                var merged = [String]()
                var w = words.makeIterator(), c = characters.makeIterator()
                while merged.count < budget {
                    let a = c.next(), b = w.next()
                    if a == nil && b == nil { break }
                    if let a { merged.append(a) }
                    if let b { merged.append(b) }
                }
                candidates = merged
            case .saved:
                candidates = library.order.filter { notebook.saved.contains($0) && reading[$0] == nil }
            }
            picks = Array(candidates.prefix(budget))
            result += picks.map { Flashcard($0, .read, isNew: true) }
        }
        for skill in [Skill.listen, .write] where options.skills.contains(skill) {
            let budget = max(0, limit - notebook.introducedToday(skill, at: now, calendar: calendar))
            let known = notebook.practicing(skill)
            let ready = library.order.filter { text in
                known[text] == nil && notebook.settled(text) &&
                    (options.source == .walk || notebook.saved.contains(text)) &&
                    (skill != .write || text.count == 1)
            }
            result += ready.prefix(budget).map { Flashcard($0, skill, isNew: true) }
        }
        return result
    }
}
