import Foundation

/// An explicit, closed set of everyday situations. None of the extension
/// targets link the reader, private course, speech engine, or notebook.
public struct PublicQuiz: Identifiable, Equatable, Sendable {
    public let id: Int
    public let target: String
    public let traditional: String
    public let simplified: String
    public let question: String
    public let choices: [String]
    public let answer: Int
    public let why: String
    public let reply: String
    public let english: String
    public let lesson: String?

    public var recallOnly: Bool { choices.isEmpty }
    public var correct: String { recallOnly ? reply : choices[answer] }
    /// The word bank and the notebook schedule independently. Rotate a
    /// spelling once, even when it appears in both stores.
    public var rotation: String { recallOnly ? simplified : target }
    public func prompt(traditional: Bool) -> String { traditional ? self.traditional : simplified }

    public static let version = 1
    public static let all: [PublicQuiz] = {
        guard let url = Bundle.module.url(forResource: "Prompts", withExtension: "tsv"),
              let data = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return data.split(whereSeparator: \.isNewline).dropFirst().compactMap { line in
            let row = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            guard row.count == 12, let id = Int(row[0]), let correct = Int(row[7]),
                  (0...1).contains(correct), row[5] != row[6], row.allSatisfy({ !$0.isEmpty }) else { return nil }
            return PublicQuiz(id: id, target: row[1], traditional: row[2], simplified: row[3], question: row[4],
                              choices: [row[5], row[6]], answer: correct, why: row[8], reply: row[9],
                              english: row[10], lesson: row[11] == "-" ? nil : row[11])
        }
    }()
    /// Explicit allowlist for self-checks. Unknown words never gain
    /// permission by being in a deck or by matching part of another word.
    public static let recall: [PublicQuiz] = {
        guard let url = Bundle.module.url(forResource: "Recall", withExtension: "tsv"),
              let data = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return data.split(whereSeparator: \.isNewline).dropFirst().compactMap { line in
            let row = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            guard row.count == 6, let id = Int(row[0]), id > 10_000,
                  row.allSatisfy({ !$0.isEmpty }) else { return nil }
            return PublicQuiz(id: id, target: row[1], traditional: row[2], simplified: row[3],
                              question: "Say the reading and meaning.", choices: [], answer: 0,
                              why: row[5], reply: row[4], english: "", lesson: nil)
        }
    }()
    public static let approved = all + recall
    private static let index = Dictionary(approved.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    public static let byTarget = Dictionary(grouping: approved, by: \.target)
    public static func find(_ id: Int) -> PublicQuiz? { index[id] }
}

public struct DueReading: Codable, Sendable, Equatable {
    public let target: String
    public let due: Date
    public let grade: UUID
    public let reviewed: Date

    public init(target: String, due: Date, grade: UUID, reviewed: Date) {
        self.target = target
        self.due = due
        self.grade = grade
        self.reviewed = reviewed
    }
}

public struct QuizOptions: Codable, Equatable, Sendable {
    public var enabled = false
    public var week = false
    public var lessons = false
    public var visibleText = false
    public var traditional = true
    public var savedOnly = false
    public var details = false
    public var first = 8 * 60 + 15
    public var second: Int?
    public var weekdays = Set(1...7)
    public var pausedUntil: Date?
    public var skipAfterStudy = true
    public var quietStart = 22 * 60
    public var quietEnd = 7 * 60

    public init() {}

    public func allowed(_ minute: Int) -> Bool {
        guard (0..<1440).contains(minute) else { return false }
        if quietStart == quietEnd { return true }
        if quietStart < quietEnd { return minute < quietStart || minute >= quietEnd }
        return minute < quietStart && minute >= quietEnd
    }

    public var hours: [Int] {
        var slots = [first]
        if !week, let second, second >= first + 240 { slots.append(second) }
        return slots.filter(allowed)
    }
}

public enum Delivery: String, Codable, Sendable { case alert, widget }
public struct Invitation: Codable, Identifiable, Sendable, Equatable {
    public let id: UUID
    public let generation: UUID
    public let version: Int
    public let edition: Int
    public let source: Delivery
    public let quizID: Int
    public let fire: Date
    public let expiry: Date
    public let zone: String
    public let traditional: Bool
    public let due: DueReading?
    public var quiz: PublicQuiz? { version == PublicQuiz.version ? PublicQuiz.find(quizID) : nil }
    public var identifier: String { Self.prefix + id.uuidString }
    public static let prefix = "hanzi.practice."
    public static let category = "HANZI_PRACTICE"
    public static func id(from identifier: String) -> UUID? {
        guard identifier.hasPrefix(prefix) else { return nil }
        return UUID(uuidString: String(identifier.dropFirst(prefix.count)))
    }
}

public enum PracticeResponse: String, Codable, Sendable {
    case correct, missed, recalled, unsure
}

public struct PracticeReceipt: Identifiable, Codable, Sendable, Equatable {
    public let id: UUID
    public let at: Date
    public let day: String
    public let outcome: PracticeResponse?
    public let quizID: Int?
}

public enum PracticeSave: Equatable, Sendable {
    case saved, duplicate, expired, unavailable

    public var message: String {
        switch self {
        case .saved: "Practice saved on this device."
        case .duplicate: "Practice already saved."
        case .expired: "This question has expired. No practice recorded."
        case .unavailable: "Couldn’t save. Try again after unlocking."
        }
    }
}
