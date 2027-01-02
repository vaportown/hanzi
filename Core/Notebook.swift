import Foundation
import FSRS

public enum Recall: Int, CaseIterable, Sendable {
    case again = 1, hard, good, easy

    public var title: String {
        switch self {
        case .again: "Again"
        case .hard: "Hard"
        case .good: "Good"
        case .easy: "Easy"
        }
    }

    var rating: Rating {
        switch self {
        case .again: .again
        case .hard: .hard
        case .good: .good
        case .easy: .easy
        }
    }
}

/// Each way of knowing keeps its own FSRS schedule. Reading keeps the
/// original "rate" action so earlier notebooks and builds stay compatible.
public enum Skill: String, CaseIterable, Sendable, Hashable {
    case read, listen, write, writeTraditional

    public var isWriting: Bool { self == .write || self == .writeTraditional }

    public var action: String {
        switch self {
        case .read: "rate"
        case .listen: "rate.listen"
        case .write: "rate.write"
        case .writeTraditional: "rate.write.traditional"
        }
    }

    public init?(action: String) {
        guard let skill = Self.allCases.first(where: { $0.action == action }) else { return nil }
        self = skill
    }

    public var title: String {
        switch self {
        case .read: "Read"
        case .listen: "Listen"
        case .write: "Write"
        case .writeTraditional: "Write Traditional"
        }
    }
}

public enum NotebookError: Error, Equatable {
    case invalidBackup, outOfSequence, unreadable
}

/// Portable source of truth. Text is the stable id across library editions.
/// A new action does not require migrating existing rows or saving library text.
public struct Mark: Codable, Identifiable, Hashable, Sendable {
    public let id: UUID
    public let date: Date
    public let text: String
    public let action: String
    public let value: Int?

    public init(_ text: String, _ action: String, value: Int? = nil, at date: Date = Date(), id: UUID = UUID()) {
        self.id = id
        self.date = date
        self.text = text
        self.action = action
        self.value = value
    }
}

public struct Notebook: Sendable {
    static let fsrs = FSRS(parameters: .init(requestRetention: 0.90, w: FSRSDefaults.defaultWv6,
                                                    enableFuzz: false, enableShortTerm: true,
                                                    learningSteps: ["1m", "10m"], relearningSteps: ["10m"]))
    public private(set) var marks = [Mark]()
    public private(set) var recoveredTail = false
    public private(set) var saved = Set<String>()
    public private(set) var seen = Set<String>()
    public private(set) var spotted = Set<String>()
    public private(set) var opened = [String: Date]()
    public private(set) var firstRead = [String: Date]()
    private var schedules = [Skill: [String: Card]]()
    /// When each text first entered practice, per skill.
    private var introduced = [Skill: [String: Date]]()
    private var ids = Set<UUID>()
    private var cards: [String: Card] { schedules[.read] ?? [:] }
    public var reviewed: Int { cards.count }

    public init() {}

    public func nextReview(of text: String, skill: Skill = .read) -> Date? { schedules[skill]?[text]?.due }

    /// The latest rating in this skill, possibly from another device's clock.
    public func lastReview(of text: String, skill: Skill = .read) -> Date? { schedules[skill]?[text]?.lastReview }

    public func practicing(_ skill: Skill) -> [String: Date] { schedules[skill]?.mapValues(\.due) ?? [:] }

    /// A card has graduated from its first learning steps.
    public func settled(_ text: String, skill: Skill = .read) -> Bool {
        guard let card = schedules[skill]?[text] else { return false }
        return card.state == .review
    }

    public func due(at now: Date, in library: Library, skill: Skill = .read) -> [String] {
        (schedules[skill] ?? [:]).filter { $0.value.due <= now && library.items[$0.key] != nil }
            .sorted { ($0.value.due, $0.key) < ($1.value.due, $1.key) }.map(\.key)
    }

    /// Texts that entered practice in this skill on the same day as `now`.
    public func introducedToday(_ skill: Skill = .read, at now: Date, calendar: Calendar = .current) -> Int {
        (introduced[skill] ?? [:]).values.filter { calendar.isDate($0, inSameDayAs: now) }.count
    }

    public func preview(_ text: String, now: Date, skill: Skill = .read) -> [Recall: Date] {
        let card = schedules[skill]?[text] ?? Card(due: now)
        guard let results = try? Self.fsrs.repeat(card: card, now: now) else { return [:] }
        return Recall.allCases.reduce(into: [:]) { $0[$1] = results[$1.rating]?.card.due }
    }

    public func today(at now: Date, calendar: Calendar = .current) -> Int {
        firstRead.filter { $0.key.count == 1 && calendar.isDate($0.value, inSameDayAs: now) }.count
    }

    public func recent(limit: Int, in library: Library) -> [String] {
        Array(opened.filter { library.items[$0.key] != nil }.sorted {
            $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value
        }.prefix(limit).map(\.key))
    }

    /// Replaying a union of devices must give the same result in either
    /// direction, even when two clocks agree to the last fraction of a second.
    private static func earlier(_ a: Mark, _ b: Mark) -> Bool {
        if a.date != b.date { return a.date < b.date }
        return a.id.uuidString < b.id.uuidString
    }

    /// A local action happens after the previous action that the person
    /// has already seen. Keep dates from imports and replays untouched.
    public func forRecording(_ mark: Mark) -> Mark {
        let previous: Date?
        if let skill = Skill(action: mark.action) {
            previous = lastReview(of: mark.text, skill: skill)
        } else if mark.action == "save" || mark.action == "remove" {
            previous = marks.last { $0.text == mark.text && ($0.action == "save" || $0.action == "remove") }?.date
        } else { return mark }
        guard let previous, previous >= mark.date else { return mark }
        return Mark(mark.text, mark.action, value: mark.value, at: previous.addingTimeInterval(1), id: mark.id)
    }

    public mutating func apply(_ mark: Mark) throws {
        guard !ids.contains(mark.id) else { return }
        if let last = marks.last, Self.earlier(mark, last) {
            self = try Notebook(replaying: marks + [mark])
        } else {
            try accept(mark)
        }
    }

    private init(replaying entries: [Mark]) throws {
        self.init()
        for mark in entries.sorted(by: Self.earlier) { try accept(mark) }
    }

    private mutating func accept(_ mark: Mark) throws {
        guard !ids.contains(mark.id) else { return }
        guard (1...16).contains(mark.text.count),
              mark.text.unicodeScalars.allSatisfy({ (0x3400...0x9fff).contains($0.value) }),
              !mark.action.isEmpty, mark.action.utf8.count <= 32,
              (0...32_503_680_000).contains(mark.date.timeIntervalSince1970)
        else { throw NotebookError.invalidBackup }
        switch mark.action {
        case "reveal", "spot":
            // A successful match opens the word and its meaning. Only an
            // explicit rating below is allowed to change the FSRS card.
            if mark.action == "spot" { spotted.insert(mark.text) }
            opened[mark.text] = mark.date
            if seen.insert(mark.text).inserted { firstRead[mark.text] = mark.date }
        case "save": saved.insert(mark.text)
        case "remove": saved.remove(mark.text)
        case Skill.read.action, Skill.listen.action, Skill.write.action, Skill.writeTraditional.action:
            guard let skill = Skill(action: mark.action), let value = mark.value,
                  let grade = Recall(rawValue: value) else { throw NotebookError.invalidBackup }
            let card = schedules[skill]?[mark.text] ?? Card(due: mark.date)
            if let last = card.lastReview, last > mark.date { throw NotebookError.outOfSequence }
            let result = try Self.fsrs.next(card: card, now: mark.date, grade: grade.rating)
            schedules[skill, default: [:]][mark.text] = result.card
            if introduced[skill]?[mark.text] == nil { introduced[skill, default: [:]][mark.text] = mark.date }
        default: break // Preserve future event types when exporting.
        }
        marks.append(mark)
        ids.insert(mark.id)
    }

    private struct Backup: Codable {
        let version: Int
        let marks: [Mark]
    }

    public func backup() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return try encoder.encode(Backup(version: 1, marks: marks))
    }

    /// Whether a backup holds any mark this notebook lacks, without replaying it.
    public func adds(_ data: Data) throws -> Bool {
        guard data.count < 24 * 1024 * 1024 else { throw NotebookError.invalidBackup }
        let other = try JSONDecoder().decode(Backup.self, from: data)
        guard other.version == 1 else { throw NotebookError.invalidBackup }
        return other.marks.contains { !ids.contains($0.id) }
    }

    public func merging(_ data: Data) throws -> Notebook {
        guard data.count < 24 * 1024 * 1024 else { throw NotebookError.invalidBackup }
        let other = try JSONDecoder().decode(Backup.self, from: data)
        guard other.version == 1 else { throw NotebookError.invalidBackup }
        let candidates = marks + other.marks.filter { !ids.contains($0.id) }
        return try Notebook(replaying: candidates)
    }

    /// Adds every mark from the notebook in `old` to the one in `directory`.
    /// Merging by id makes this safe to repeat. `old` keeps its marks; only
    /// an interrupted last line there is repaired, as on any open. Returns
    /// whether the target needed that repair, so the caller can say so.
    @discardableResult
    public static func fold(_ old: URL, into directory: URL) throws -> Bool {
        let target = try Notebook(directory: directory)
        let source = try Notebook(directory: old)
        let merged = try target.merging(source.backup())
        if merged.marks.count != target.marks.count { try merged.write(to: directory) }
        return target.recoveredTail
    }

    public init(directory: URL) throws {
        self.init()
        let file = directory.appendingPathComponent("marks.ndjson")
        guard FileManager.default.fileExists(atPath: file.path) else { return }
        let data = try Data(contentsOf: file)
        let decoder = JSONDecoder()
        var entries = [Mark]()
        for line in data.split(separator: 10) {
            do {
                entries.append(try decoder.decode(Mark.self, from: line))
            } catch {
                // A failed append can leave an incomplete final JSON object. A
                // valid JSON object with an unknown format may be from a newer
                // reader. Never discard that object or skip an interior error.
                guard line.endIndex == data.endIndex, data.last != 10,
                      (try? JSONSerialization.jsonObject(with: line, options: .fragmentsAllowed)) == nil
                else { throw error }
                self = try Notebook(replaying: entries)
                try write(to: directory, preservingOriginal: true)
                recoveredTail = true
                return
            }
        }
        self = try Notebook(replaying: entries)
        // A final object can be complete even when its newline was lost.
        if !data.isEmpty, data.last != 10 {
            var repaired = data
            repaired.append(10)
            try repaired.write(to: file, options: .atomic)
        }
    }

    public func write(to directory: URL, preservingOriginal: Bool = false) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        var data = Data()
        for mark in marks {
            data.append(try encoder.encode(mark))
            data.append(10)
        }
        let file = directory.appendingPathComponent("marks.ndjson")
        if preservingOriginal {
            let prior = directory.appendingPathComponent("prior-" + UUID().uuidString + ".ndjson")
            try FileManager.default.copyItem(at: file, to: prior)
        }
        try data.write(to: file, options: .atomic)
    }

    /// One small append per deliberate action. A failed write leaves the in-memory notebook usable.
    public static func append(_ mark: Mark, to directory: URL) throws {
        let file = directory.appendingPathComponent("marks.ndjson")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var data = try JSONEncoder().encode(mark)
        data.append(10)
        guard FileManager.default.fileExists(atPath: file.path) else {
            try data.write(to: file, options: .atomic)
            return
        }
        let handle = try FileHandle(forWritingTo: file)
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: data)
    }
}
