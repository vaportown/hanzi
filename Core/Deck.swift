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

    /// One limit shared by every skill and source. Due reviews do not spend it.
    public var newPerDay: Int
    public var skills: Set<Skill>
    /// Add words once each of their characters is in practice.
    public var words: Bool
    public var source: Source
    public var prioritizeSaved: Bool
    public var startingWords: [String]

    public init(newPerDay: Int = 8, skills: Set<Skill> = [.read, .listen], words: Bool = true,
                source: Source = .walk, prioritizeSaved: Bool = true, startingWords: [String] = []) {
        self.newPerDay = newPerDay
        self.skills = skills
        self.words = words
        self.source = source
        self.prioritizeSaved = prioritizeSaved
        self.startingWords = startingWords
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

    /// A change of deck or skill never refills today's allowance. The optional
    /// extra block is one deliberate request, independent of earlier sessions.
    public static func fresh(_ notebook: Notebook, in library: Library, options: DeckOptions,
                             at now: Date = .now, calendar: Calendar = .current, extra: Int? = nil) -> [Flashcard] {
        let used = Skill.allCases.reduce(0) { $0 + notebook.introducedToday($1, at: now, calendar: calendar) }
        let budget = min(100, max(0, extra ?? (max(0, options.newPerDay) - used)))
        guard budget > 0 else { return [] }
        let reading = notebook.practicing(.read)
        let saved = notebook.saved
        let chosen = options.prioritizeSaved || options.source == .saved
        let bookmarks = chosen && !saved.isEmpty ? library.order.filter { saved.contains($0) } : []
        // Avoid walking the dictionary for each tab and practice shortcut
        // on a new notebook. These piles only use graduated readings.
        let graduated = reading.keys.contains { notebook.settled($0) }
        var piles = [Skill: [String]]()
        if options.skills.contains(.read) {
            var picks = Array(bookmarks.filter { reading[$0] == nil }.prefix(budget))
            if options.source == .walk && picks.count < budget {
                for key in options.startingWords where picks.count < budget {
                    guard library.items[key] != nil, reading[key] == nil, !picks.contains(key) else { continue }
                    picks.append(key)
                }
                let priority = Set(picks)
                let characters = library.characters.lazy.filter { reading[$0] == nil && !priority.contains($0) }
                let candidates = options.words && graduated ? library.order : []
                let words = candidates.lazy.filter { text in
                    guard text.count > 1, reading[text] == nil,
                          !priority.contains(text), library.items[text]?.kind == .word else { return false }
                    return text.allSatisfy { notebook.settled(String($0)) }
                }
                var c = characters.makeIterator(), w = words.makeIterator()
                while picks.count < budget {
                    let a = c.next(), b = w.next()
                    if a == nil && b == nil { break }
                    if let a { picks.append(a) }
                    if let b { picks.append(b) }
                }
            }
            piles[.read] = picks
        }
        for skill in [Skill.listen, .write] where graduated && options.skills.contains(skill) {
            let known = notebook.practicing(skill)
            let source = options.source == .saved ? bookmarks :
                (bookmarks.isEmpty ? library.order : bookmarks + library.order.filter { !saved.contains($0) })
            piles[skill] = Array(source.lazy.filter { text in
                known[text] == nil && notebook.settled(text) && (skill != .write || text.count == 1)
            }.prefix(budget))
        }
        // Take turns. Reverse the secondary skills on alternate rounds so
        // writing gets a turn in a five-card session. Empty piles cost nothing.
        let cycle: [Skill] = [.read, .listen, .write, .read, .write, .listen]
        var cards = [Flashcard]()
        let introduced = Skill.allCases.reduce(0) { $0 + notebook.practicing($1).count }
        var offset = budget < 3 ? introduced : used
        while cards.count < budget {
            guard let step = cycle.indices.first(where: {
                !(piles[cycle[(offset + $0) % cycle.count]]?.isEmpty ?? true)
            }) else { break }
            offset += step
            let skill = cycle[offset % cycle.count]
            if let key = piles[skill]?.removeFirst() {
                cards.append(Flashcard(key, skill, isNew: true))
            }
            offset += 1
        }
        return cards
    }

    /// Keep the current order when sync or another page grades a card.
    /// An explicitly requested extra block retains its own allowance. A
    /// long-interval review belongs to a later session.
    public static func remaining(_ pending: [Flashcard], notebook: Notebook, options: DeckOptions,
                                 extra: Set<String> = [], at now: Date = .now,
                                 calendar: Calendar = .current) -> [Flashcard] {
        let used = Skill.allCases.reduce(0) { $0 + notebook.introducedToday($1, at: now, calendar: calendar) }
        var left = max(0, min(100, options.newPerDay) - used)
        return pending.filter { card in
            if options.source == .saved && !notebook.saved.contains(card.text) { return false }
            let due = notebook.nextReview(of: card.text, skill: card.skill)
            if !card.isNew { return due.map { $0 <= now.addingTimeInterval(20 * 60) } ?? false }
            guard due == nil else { return false }
            if extra.contains(card.id) { return true }
            guard left > 0 else { return false }
            left -= 1
            return true
        }
    }
}
