import Foundation

public enum ReadingHelp: String, Codable, CaseIterable, Sendable {
    case boundary, cue, sound, word, picture, parts, tones, association, lettering, pinyin, meaning, connections

    public init(_ hint: Clue) {
        switch hint {
        case .association: self = .association
        case .parts: self = .parts
        case .picture: self = .picture
        case .example: self = .word
        case .neighbors: self = .connections
        case .print: self = .lettering
        case .rhythm: self = .tones
        case .sound: self = .sound
        case .pinyin: self = .pinyin
        case .meaning: self = .meaning
        }
    }

    public var title: String {
        switch self {
        case .boundary: "word breaks"
        case .cue: "clue"
        case .sound: "audio"
        case .word: "word lookup"
        case .picture: "picture"
        case .parts: "shape"
        case .tones: "tones"
        case .association: "association"
        case .lettering: "lettering"
        case .pinyin: "pinyin"
        case .meaning: "meaning"
        case .connections: "connections"
        }
    }
}

public enum FirstDecision: String, Codable, CaseIterable, Sendable {
    case independent, helped, wrong, revealed, skipped, preview

    public var title: String {
        switch self {
        case .independent: "First try, unaided"
        case .helped: "First try with help"
        case .wrong: "Missed on first try"
        case .revealed: "Answer opened"
        case .skipped: "Skipped"
        case .preview: "Practice"
        }
    }
}

/// Deliberately has no link to the scheduler. A successful retry can finish a
/// passage, but can never turn an earlier miss into independent recognition.
public struct ReadingAttempt: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    fileprivate var recordingID: UUID?
    public let passage: Int
    public let date: Date
    public let previousReview: Date?
    public let preview: Bool
    public private(set) var choices = [Int]()
    public private(set) var help = [ReadingHelp]()
    public private(set) var beforeFirst = [ReadingHelp]()
    public private(set) var seconds = 0
    public private(set) var firstSeconds: Int?
    public private(set) var revealed = false
    public private(set) var skipped = false
    public private(set) var solved = false

    public init(passage: Int, preview: Bool = false, at date: Date = .now, previousReview: Date? = nil) {
        id = UUID()
        self.passage = passage
        self.date = date
        self.previousReview = previousReview
        self.preview = preview
    }

    public var finished: Bool { solved || revealed || skipped }

    public var first: FirstDecision? {
        if preview { return .preview }
        if let choice = choices.first, let answer = ReadingRoom.passage(passage)?.decision?.answer {
            if choice != answer { return .wrong }
            return beforeFirst.isEmpty ? .independent : .helped
        }
        if skipped { return .skipped }
        if revealed { return .revealed }
        return nil
    }

    public mutating func addTime(_ elapsed: Int) {
        guard !finished else { return }
        seconds = min(86_400, max(0, seconds) + max(0, min(86_400, elapsed)))
    }

    public mutating func ask(_ kind: ReadingHelp) {
        guard !finished else { return }
        if choices.isEmpty && !beforeFirst.contains(kind) { beforeFirst.append(kind) }
        if !help.contains(kind) { help.append(kind) }
    }

    public mutating func choose(_ index: Int) {
        guard !finished, let decision = ReadingRoom.passage(passage)?.decision,
              decision.choices.indices.contains(index) else { return }
        if choices.isEmpty { firstSeconds = seconds }
        choices.append(index)
        solved = decision.answer == index
    }

    public mutating func reveal() {
        if !finished { revealed = true }
    }

    public mutating func skip() {
        if !finished { skipped = true }
    }
}

/// The optional comparison assigns one skill in each setting to each
/// condition. The two conditions alternate which one goes first.
public struct ReadingPilot: Codable, Equatable, Sendable {
    public enum Mode: String, Codable, Sendable {
        case cards, scenes
        public var title: String { self == .cards ? "Cards" : "Cards & scenes" }
    }
    public enum StartingPoint: String, Codable, CaseIterable, Sendable {
        case unfamiliar, byEar, inPrint, both
        public var title: String {
            switch self {
            case .unfamiliar: "New"
            case .byEar: "By ear"
            case .inPrint: "In print"
            case .both: "Both"
            }
        }
    }
    public enum Stop: String, Codable, Sendable {
        case timed, done, later
    }
    public struct Round: Codable, Equatable, Sendable {
        public var seconds = 0
        public var showings = 0
        public var help = 0
        public var retries = 0
        public var stop: Stop?
        public var date: Date?
    }
    public let date: Date
    fileprivate let recordingID: UUID?
    public let baseline: [Int: StartingPoint]
    public let sceneFamilies: Set<Int>
    public private(set) var rounds = [Int: Round]()
    public private(set) var opened = Set<Int>()
    public private(set) var checks = [Int: ReadingAttempt]()
    public private(set) var otherPractice = Set<Int>()

    public static let duration = 90

    public init(at date: Date = .now, baseline: [Int: StartingPoint], seed: UInt8 = .random(in: .min ... .max)) {
        self.date = date
        recordingID = UUID()
        self.baseline = baseline
        // Choose at random among the best-balanced assignments, keeping
        // each pair intact and the availability of prior help comparable.
        var best = [Set<Int>]()
        var cost = Int.max
        for mask in 0..<256 {
            let assigned = Set((0..<8).map { 2 * $0 + (mask >> $0 & 1) + 1 })
            var gap = 0
            for level in StartingPoint.allCases {
                let group = (1...16).filter { baseline[$0] == level }
                gap += abs(2 * group.filter(assigned.contains).count - group.count)
            }
            if gap < cost { cost = gap; best.removeAll() }
            if gap == cost { best.append(assigned) }
        }
        sceneFamilies = best[Int(seed) % best.count]
    }

    public func mode(_ family: Int) -> Mode { sceneFamilies.contains(family) ? .scenes : .cards }

    public var order: [Int] {
        (0..<8).flatMap { pair -> [Int] in
            let a = 2 * pair + 1, b = a + 1
            return (mode(a) == .cards) == pair.isMultiple(of: 2) ? [a, b] : [b, a]
        }
    }

    public mutating func practice(_ family: Int, seconds: Int, showings: Int, help: Int, retries: Int = 0,
                                  stop: Stop, at date: Date) {
        guard (1...16).contains(family), rounds[family]?.date == nil else { return }
        var round = rounds[family] ?? Round()
        round.seconds = min(Self.duration, round.seconds + max(0, min(seconds, Self.duration)))
        round.showings += max(0, min(showings, 1_000))
        round.help += max(0, min(help, 1_000))
        round.retries += max(0, min(retries, 1_000))
        round.stop = round.seconds == Self.duration ? .timed : stop
        if round.stop != .later { round.date = date }
        rounds[family] = round
    }

    public func due(_ passage: Passage, calendar: Calendar = .current) -> Date? {
        guard let day = passage.day, let family = passage.family, let start = rounds[family]?.date else { return nil }
        return calendar.date(byAdding: .day, value: day, to: start)
    }

    public mutating func markOpened(_ passage: Passage) {
        if passage.heldOut { opened.insert(passage.id) }
        else if let family = passage.family { otherPractice.insert(family) }
    }

    public mutating func record(_ attempt: ReadingAttempt) {
        guard let scene = ReadingRoom.passage(attempt.passage), scene.heldOut,
              attempt.finished, checks[scene.id] == nil else { return }
        checks[scene.id] = attempt
    }
}

/// Passage history is a device-local opt-in. Completion dates support the
/// reading list and optional return visits without retaining answers.
public struct ReadingProgress: Codable, Equatable, Sendable {
    // Only the view opened under this recording choice can write answers.
    // A comparison has its own consent, independent of ordinary history.
    private var historyID: UUID?
    public var keepingAttempts = false {
        didSet {
            if oldValue != keepingAttempts { historyID = keepingAttempts ? UUID() : nil }
        }
    }

    public func recordingID(for passage: Passage) -> UUID? {
        passage.heldOut ? pilot?.recordingID : historyID
    }
    public private(set) var unfinished = [Int: ReadingAttempt]()
    public var pilot: ReadingPilot?
    public private(set) var current: Int?
    public private(set) var completed = [Int: Date]()
    public private(set) var visits = [Int: Int]()
    public private(set) var attempts = [ReadingAttempt]()
    public private(set) var started = Set<Int>()

    public init() {}

    public func due(_ passage: Passage, calendar: Calendar = .current) -> Date? {
        if passage.heldOut { return pilot?.due(passage, calendar: calendar) }
        guard let firstID = passage.parent, let start = completed[firstID] else { return nil }
        guard let days = passage.delay else { return nil }
        return calendar.date(byAdding: .day, value: days, to: start)
    }

    public func start(_ passage: Passage, at now: Date = .now, previousReview: Date? = nil) -> ReadingAttempt {
        let recording = recordingID(for: passage)
        if (passage.heldOut || keepingAttempts), var active = unfinished[passage.id], !active.finished {
            // An explicit return can resume a saved attempt after switching
            // history off and on. Deletion always clears these drafts.
            active.recordingID = recording
            return active
        }
        let early = (due(passage) ?? .distantPast) > now || (passage.parent != nil && due(passage) == nil)
        let preview = early || started.contains(passage.id) ||
            (passage.heldOut && (pilot?.opened.contains(passage.id) != false || due(passage) == nil))
        var attempt = ReadingAttempt(passage: passage.id, preview: preview, at: now, previousReview: previousReview)
        attempt.recordingID = recording
        return attempt
    }

    public mutating func begin(_ scene: Passage) {
        started.insert(scene.id)
        if !scene.heldOut {
            current = scene.id
            visits[scene.id, default: 0] += 1
        }
        pilot?.markOpened(scene)
    }

    /// A bookmark can lead back to a passage further down the navigation
    /// stack. On return prefer the furthest point reached in that same try.
    public func latest(_ attempt: ReadingAttempt) -> ReadingAttempt {
        if let finished = attempts.last(where: { $0.id == attempt.id }) { return finished }
        if let checked = pilot?.checks[attempt.passage], checked.id == attempt.id { return checked }
        guard let paused = unfinished[attempt.passage], paused.id == attempt.id else { return attempt }
        guard attempt.choices.starts(with: paused.choices), attempt.help.starts(with: paused.help),
              attempt.seconds >= paused.seconds else { return paused }
        return attempt
    }

    public mutating func pause(_ attempt: ReadingAttempt) {
        guard !attempt.finished, latest(attempt) == attempt,
              unfinished[attempt.passage].map({ $0.id == attempt.id }) ?? true,
              let scene = ReadingRoom.passage(attempt.passage), attempt.recordingID == recordingID(for: scene),
              scene.heldOut ? pilot != nil : keepingAttempts else { return }
        unfinished[scene.id] = attempt
    }

    public mutating func endComparison() {
        pilot = nil
        unfinished = unfinished.filter { ReadingRoom.passage($0.key)?.heldOut != true }
    }

    public mutating func finish(_ scene: Passage, attempt: ReadingAttempt?, at now: Date = .now) {
        if let attempt {
            guard attempt.passage == scene.id, attempt.finished, attempt.recordingID == recordingID(for: scene),
                  latest(attempt) == attempt,
                  !attempts.contains(where: { $0.id == attempt.id }) else { return }
            // With history off a fresh unrecorded reading can finish a
            // paused line. Its choices must never be copied into history.
            if scene.heldOut || keepingAttempts, let paused = unfinished[scene.id],
               paused.id != attempt.id { return }
            unfinished[scene.id] = nil
            if scene.heldOut { pilot?.record(attempt) }
            else if keepingAttempts {
                attempts.append(attempt)
            }
            if attempt.skipped {
                if current == scene.id { current = nil }
                return
            }
        } else if !scene.story { return }
        if !scene.heldOut {
            // Count an early read in the bookshelf but leave its scheduled
            // encounter pending until the reader finishes it on or after
            // the return date. Never move the original lesson's date.
            let returning = pendingReturn(scene).map { $0 <= now } ?? false
            if completed[scene.id] == nil || returning { completed[scene.id] = now }
        }
        if current == scene.id { current = nil }
    }

    public mutating func forgetResults() {
        attempts.removeAll()
        unfinished.removeAll()
        pilot = nil
        keepingAttempts = false
    }

    public func pendingReturn(_ scene: Passage) -> Date? {
        guard !scene.heldOut, let date = due(scene), (completed[scene.id] ?? .distantPast) < date else { return nil }
        return date
    }

    public func ready(at date: Date) -> [Passage] {
        ReadingRoom.passages.compactMap { scene -> (Date, Passage)? in
            guard let due = pendingReturn(scene), due <= date else { return nil }
            return (due, scene)
        }.sorted { ($0.0, $0.1.id) < ($1.0, $1.1.id) }.map { $0.1 }
    }

    public func suggestion(at date: Date, topic: Int? = nil, everyday: Bool = true) -> Passage? {
        if let current, let scene = ReadingRoom.passage(current), !scene.heldOut { return scene }
        if let next = ready(at: date).first { return next }
        if let topic, let next = ReadingRoom.starters(for: topic).first(where: { completed[$0.id] == nil }) { return next }
        if everyday {
            let order = [101, 102, 103, 2001, 2002, 1010, 1030, 1080, 1020, 1040, 1090, 1060, 1160]
            return order.lazy.compactMap(ReadingRoom.passage).first { completed[$0.id] == nil && !$0.heldOut }
        }
        return (ReadingRoom.wayHome + ReadingRoom.stories.prefix(1) +
                ReadingRoom.passages.filter { $0.family != nil && $0.parent == nil && !$0.heldOut } +
                ReadingRoom.stories.dropFirst() + ReadingRoom.comparisons)
            .first { completed[$0.id] == nil }
    }
}

extension ReadingPilot {
    public var nextTraining: Int? { order.first { rounds[$0]?.date == nil } }

    public func pending(at date: Date) -> [Passage] {
        ReadingRoom.passages.filter { passage in
            passage.heldOut && checks[passage.id] == nil && (due(passage) ?? .distantFuture) <= date
        }.sorted { (due($0) ?? .distantFuture, $0.id) < (due($1) ?? .distantFuture, $1.id) }
    }

    public struct Results: Equatable, Sendable {
        public let assigned, ready: Int
        public let independent, helped, wrong, revealed, skipped, practice: Int
        public let assisted, retries: Int
        public let independentSeconds: Int
        public var attempted: Int { independent + helped + wrong }
        public var recorded: Int { attempted + revealed + skipped + practice }
        public var untried: Int { max(0, ready - recorded) }
        public var average: Int? { independent > 0 ? independentSeconds / independent : nil }
    }

    public func results(day: Int, mode: Mode, at date: Date) -> Results {
        let group = ReadingRoom.passages.filter {
            $0.day == day && $0.family.map { self.mode($0) == mode } == true
        }
        let ready = group.filter { (due($0) ?? .distantFuture) <= date }
        let attempts = ready.compactMap { checks[$0.id] }
        func count(_ outcome: FirstDecision) -> Int { attempts.filter { $0.first == outcome }.count }
        let times = attempts.filter { $0.first == .independent }.compactMap(\.firstSeconds)
        return Results(assigned: group.count, ready: ready.count, independent: count(.independent),
                       helped: count(.helped), wrong: count(.wrong), revealed: count(.revealed),
                       skipped: count(.skipped), practice: count(.preview),
                       assisted: attempts.filter { !$0.beforeFirst.isEmpty }.count,
                       retries: attempts.reduce(0) { $0 + max(0, $1.choices.count - 1) },
                       independentSeconds: times.reduce(0, +))
    }
}
