import Foundation

/// A script change preserves the words. A regional choice can also change the
/// vocabulary, its length and pronunciation, and the voice used to read it.
public enum Phrasebook: String, CaseIterable, Sendable {
    case everyday, wedding

    public var sections: [PhraseSection] { PhraseSection.all.filter { $0.book == self } }

    public func speech(_ preference: StudyPreferences.Speech) -> StudyPreferences.Speech {
        self == .wedding ? .mainland : preference
    }
}

public struct PhraseText: Sendable {
    public let mainland: MandarinLine
    public let taiwan: MandarinLine?

    public func line(_ region: StudyPreferences.Speech) -> MandarinLine {
        region == .taiwan ? taiwan ?? mainland : mainland
    }

    fileprivate init?(_ cells: [String]) {
        guard cells.count == 10, !cells[9].isEmpty else { return nil }
        func read(_ start: Int) -> MandarinLine? {
            guard cells[start...start + 2].allSatisfy({ !$0.isEmpty }) else { return nil }
            return MandarinLine(["", cells[start], cells[start + 1], cells[start + 2], cells[9]])
        }
        guard let primary = read(3) else { return nil }
        mainland = primary
        taiwan = read(6)
        if taiwan == nil && cells[6...8].contains(where: { !$0.isEmpty }) { return nil }
    }
}

public struct PhraseTurn: Sendable, Identifiable {
    public let id: String
    public let book: Phrasebook
    public let section: String
    public let cue: PhraseText?
    public let reply: PhraseText
    public let note: String

    public var hasRegionalWording: Bool { cue?.taiwan != nil || reply.taiwan != nil }

    /// Keep one bookmark for a situation, but don't grade a sentence the
    /// learner hasn't seen when the two regions use different language.
    public var bookmark: String { "phrase." + id }

    public func key(_ region: StudyPreferences.Speech) -> String {
        hasRegionalWording ? bookmark + "." + region.rawValue : bookmark
    }

    public static func find(_ id: String) -> PhraseTurn? { index[id] }

    private static let index = PhraseSection.all.flatMap(\.turns).reduce(into: [String: PhraseTurn]()) {
        $0[$1.id] = $1
    }
}

public struct PhraseSection: Sendable, Identifiable {
    public let id: String
    public let book: Phrasebook
    public let isSpeech: Bool
    public let symbol, title, detail: String
    public let turns: [PhraseTurn]

    public static let all = parse(TaiwanFiles.rows("PhraseSections"), lines: TaiwanFiles.rows("Phrases"))

    static func parse(_ sections: [[String]], lines: [[String]]) -> [PhraseSection] {
        let rows = Dictionary(grouping: lines.filter { $0.count == 10 }) {
            String($0[0].prefix(while: { $0 != "." }))
        }
        return sections.compactMap { fields in
            guard fields.count == 6, let book = Phrasebook(rawValue: fields[1]),
                  ["speech", "exchange"].contains(fields[2]), let entries = rows[fields[0]] else { return nil }
            let speech = fields[2] == "speech"
            let length = speech ? 1 : 2
            guard entries.count.isMultiple(of: length) else { return nil }
            var turns = [PhraseTurn]()
            for start in stride(from: 0, to: entries.count, by: length) {
                let line = entries[start + length - 1]
                guard line[1] == "say", let reply = PhraseText(line) else { return nil }
                var cue: PhraseText?
                if !speech {
                    let preceding = entries[start]
                    guard preceding[0] == line[0], preceding[1] == "cue",
                          let question = PhraseText(preceding) else { return nil }
                    cue = question
                }
                turns.append(PhraseTurn(id: line[0], book: book, section: fields[0],
                                        cue: cue, reply: reply, note: line[2]))
            }
            return PhraseSection(id: fields[0], book: book, isSpeech: speech,
                                 symbol: fields[3], title: fields[4], detail: fields[5], turns: turns)
        }
    }
}

/// Fold each authored line once rather than transcribing hundreds of lines
/// to Zhuyin on every keystroke. An explicit regional match opens that wording.
public enum PhraseSearch {
    public struct Hit: Identifiable, Sendable {
        public let turn: PhraseTurn
        public let region: StudyPreferences.Speech
        public var id: String { turn.id }
    }

    private struct Entry: Sendable {
        let turn: PhraseTurn
        let shared, mainland, taiwan: String
        let acronyms: Set<String>
        let readings: (mainland: String, taiwan: String)?

        init(_ turn: PhraseTurn, in section: PhraseSection) {
            self.turn = turn
            let lines = [turn.cue, turn.reply].compactMap { $0 }
            func index(_ variants: [MandarinLine]) -> String {
                MandarinLine.fold(variants.flatMap { [$0.simplified, $0.traditional, $0.pinyin, $0.zhuyin ?? ""] }
                    .joined(separator: "|"))
            }
            let words = lines.map(\.mainland)
            let alternatives = lines.compactMap(\.taiwan)
            shared = MandarinLine.fold(([section.title, turn.note] + words.map(\.english)).joined(separator: "|"))
            mainland = index(words)
            let local = lines.map { $0.line(.taiwan) }
            taiwan = index(local)
            func marked(_ variants: [MandarinLine]) -> String {
                variants.map(\.pinyin).joined(separator: "|").lowercased().filter { !$0.isWhitespace }
            }
            readings = alternatives.isEmpty ? nil : (marked(words), marked(local))
            let text = ([turn.note] + words.map(\.english) + (words + alternatives).map(\.pinyin))
                .joined(separator: " ")
            acronyms = Set(text.split(whereSeparator: { !$0.isLetter })
                .filter { $0.count > 1 && $0.isAcronym }.map(String.init))
        }
    }

    private static let entries = PhraseSection.all.flatMap { section in
        section.turns.map { Entry($0, in: section) }
    }

    private static let abbreviations = Set(entries.flatMap(\.acronyms))

    public static func results(_ input: String, speech: StudyPreferences.Speech,
                               saved: Set<String>? = nil) -> [Hit] {
        let query = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let term = MandarinLine.fold(query)
        let marked = query.lowercased().filter { !$0.isWhitespace }
        // A search for AI should not pick up every occurrence of lái.
        let abbreviation = query.uppercased()
        let acronym = abbreviations.contains(abbreviation)
        return entries.compactMap { entry in
            let turn = entry.turn
            if let saved, !saved.contains(turn.bookmark) { return nil }
            var region = turn.book.speech(speech)
            if !term.isEmpty {
                let primary = entry.mainland.contains(term)
                let alternate = entry.taiwan.contains(term)
                if acronym {
                    guard entry.acronyms.contains(abbreviation) else { return nil }
                } else if !primary && !alternate && !entry.shared.contains(term) { return nil }
                if alternate && !primary { region = .taiwan }
                if primary && !alternate { region = .mainland }
                // 星期 is xīng qī or xīng qí. Only an explicit tone breaks a tie.
                if primary && alternate, marked != term, let readings = entry.readings {
                    let cn = readings.mainland.contains(marked)
                    let tw = readings.taiwan.contains(marked)
                    if cn != tw { region = tw ? .taiwan : .mainland }
                }
            }
            return Hit(turn: turn, region: region)
        }
    }
}

extension CourseRecord {
    /// Return rated turns by due date, then the learner's bookmarks, then new
    /// situations in editorial order. Untouched lines don't count as overdue.
    public func phraseQueue(_ book: Phrasebook, speech: StudyPreferences.Speech,
                            at date: Date = .now, dueOnly: Bool = false) -> [PhraseTurn] {
        guard !privateStudy else { return [] }
        // Mix one situation per section before returning to the same task.
        // Longer wedding readings only enter if deliberately saved or studied.
        let sections = book.sections
        let rounds = sections.map { $0.turns.count }.max() ?? 0
        let turns = (0..<rounds).flatMap { index in
            sections.compactMap { $0.turns.indices.contains(index) ? $0.turns[index] : nil }
        }
        var dueTurns = [(Date, PhraseTurn)]()
        var saved = [PhraseTurn]()
        var fresh = [PhraseTurn]()
        for turn in turns {
            if let review = due(turn.key(speech)) {
                if review <= date { dueTurns.append((review, turn)) }
            } else if !dueOnly {
                if savedWords.contains(turn.bookmark) { saved.append(turn) }
                else if book == .everyday || turn.section == "welcome" { fresh.append(turn) }
            }
        }
        return dueTurns.sorted { $0.0 < $1.0 }.map(\.1) + saved + fresh
    }
}
