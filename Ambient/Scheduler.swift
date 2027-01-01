import Foundation

/// This device's public practice record. The whole reconcile or answer runs
/// under one writer transaction, including rechecking permission and expiry.
public struct PracticeLedger: Codable, Equatable, Sendable {
    public private(set) var generation = UUID()
    public private(set) var options = QuizOptions()
    public private(set) var invitations = [Invitation]()
    public private(set) var receipts = [PracticeReceipt]()
    public private(set) var totals = [String: Int]()
    public private(set) var widgetEnabled = false
    public private(set) var widgetRevealed: UUID?
    public private(set) var completedSession: String?
    private var used = [Reservation]()

    private struct Reservation: Codable, Equatable, Sendable {
        let quizID: Int
        let at: Date
        let grade: UUID?
        let source: Delivery
    }

    public init() {}

    public static func day(_ date: Date, calendar: Calendar = .current) -> String {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        let parts = gregorian.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    public func practiced(on date: Date, calendar: Calendar = .current) -> Int {
        totals[Self.day(date, calendar: calendar), default: 0]
    }

    /// Only the most recent attempt at each question is relevant. Do not
    /// suggest a retry after a later correct response, or without consent.
    public var lastChallenge: PublicQuiz? {
        guard options.details else { return nil }
        var recent = Set<Int>()
        for receipt in receipts.reversed() {
            guard let id = receipt.quizID, recent.insert(id).inserted else { continue }
            if receipt.outcome == .missed || receipt.outcome == .unsure,
               let quiz = PublicQuiz.find(id) { return quiz }
        }
        return nil
    }

    public mutating func finishedSession(at now: Date, calendar: Calendar = .current) {
        completedSession = Self.day(now, calendar: calendar)
    }

    public mutating func clearPractice() {
        totals = [:]
        receipts = []
        used = []
        completedSession = nil
        widgetRevealed = nil
        invitations = []
        generation = UUID()
    }

    public func active(_ id: UUID, now: Date = .now, calendar: Calendar = .current) -> Invitation? {
        guard let invite = invitations.first(where: { $0.id == id }),
              invite.generation == generation, invite.quiz != nil,
              invite.zone == calendar.timeZone.identifier, invite.fire <= now, now < invite.expiry,
              invite.source == .alert ? options.enabled : widgetEnabled else { return nil }
        return invite
    }

    @discardableResult public mutating func answer(_ id: UUID, _ outcome: PracticeResponse,
                                                   now: Date = .now, calendar: Calendar = .current) -> PracticeSave {
        guard let item = active(id, now: now, calendar: calendar) else { return .expired }
        guard !receipts.contains(where: { $0.id == id }) else { return .duplicate }
        let day = Self.day(now, calendar: calendar)
        receipts.append(PracticeReceipt(id: id, at: now, day: day, outcome: options.details ? outcome : nil,
                                        quizID: options.details ? item.quizID : nil))
        totals[day, default: 0] += 1
        if item.source == .widget { widgetRevealed = id }
        return .saved
    }

    public mutating func revealWidget(_ id: UUID, now: Date = .now, calendar: Calendar = .current) {
        guard active(id, now: now, calendar: calendar)?.source == .widget else { return }
        widgetRevealed = id
    }

    public struct WidgetMoment: Sendable {
        public let date: Date
        public let item: Invitation?
    }

    /// Expiration has to be a timeline entry of its own on a day with
    /// no question. System refreshes can occur much later than midnight.
    public func widgetTimeline(from now: Date, calendar: Calendar = .current) -> [WidgetMoment] {
        let items = invitations.filter { $0.source == .widget && $0.expiry > now }.sorted { $0.fire < $1.fire }
        var entries = [WidgetMoment]()
        var cursor = now
        for item in items {
            let start = max(item.fire, now)
            guard let current = active(item.id, now: start, calendar: calendar) else { continue }
            if start > cursor { entries.append(WidgetMoment(date: cursor, item: nil)) }
            entries.append(WidgetMoment(date: start, item: current))
            cursor = item.expiry
        }
        entries.append(WidgetMoment(date: cursor, item: nil))
        return entries
    }

    /// All times are local wall-clock times. Skip nonexistent times in a DST
    /// gap and choose the first occurrence of a repeated time. No catch-up.
    public func slots(from now: Date, calendar: Calendar = .current) -> [Date] {
        guard options.enabled else { return [] }
        // Count eligible calendar days from the next plan, not a window
        // already elapsed. A pause must also be able to end while offline.
        let earliest = max(now, options.pausedUntil ?? now)
        var start = calendar.startOfDay(for: earliest)
        let current = calendar.component(.hour, from: earliest) * 60 + calendar.component(.minute, from: earliest)
        guard let last = options.hours.max() else { return [] }
        let exactEnd = earliest > now && earliest == calendar.dateInterval(of: .minute, for: earliest)?.start
        if last < current || (last == current && !exactEnd) {
            guard let next = calendar.date(byAdding: .day, value: 1, to: start) else { return [] }
            start = next
        }
        var result = [Date]()
        for i in 0..<(options.week ? 7 : 3) {
            guard let day = calendar.date(byAdding: .day, value: i, to: start),
                  options.weekdays.contains(calendar.component(.weekday, from: day)),
                  !options.skipAfterStudy || completedSession != Self.day(day, calendar: calendar) else { continue }
            for minutes in options.hours {
                guard let slot = calendar.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0,
                                               of: day, matchingPolicy: .strict, repeatedTimePolicy: .first),
                      calendar.isDate(slot, inSameDayAs: day), slot > now,
                      slot >= options.pausedUntil ?? .distantPast,
                      result.last.map({ slot.timeIntervalSince($0) >= 14_400 }) ?? true else { continue }
                result.append(slot)
            }
        }
        return result
    }

    /// Keep delivered questions usable for the remainder of their day. A
    /// changed grade, setting, time zone or edition invalidates stale actions.
    @discardableResult
    public mutating func reconcile(_ requested: QuizOptions, due: [DueReading], edition: Int,
                                   widget: Bool, excluding: Set<String> = [], now: Date = .now,
                                   calendar: Calendar = .current) -> [Invitation] {
        let old = invitations
        let changed = options != requested || widgetEnabled != widget
        if changed { generation = UUID(); widgetRevealed = nil }
        options = requested
        widgetEnabled = widget
        let cutoff = calendar.date(byAdding: .day, value: -7, to: now) ?? now
        used.removeAll { $0.at <= cutoff }
        for item in old where item.fire <= now && item.fire > cutoff {
            let saved = Reservation(quizID: item.quizID, at: item.fire, grade: item.due?.grade, source: item.source)
            if !used.contains(saved) { used.append(saved) }
        }
        let horizon = calendar.date(byAdding: .day, value: options.details ? -30 : -7, to: now) ?? now
        receipts = receipts.filter { $0.at > horizon }.map {
            options.details ? $0 : PracticeReceipt(id: $0.id, at: $0.at, day: $0.day, outcome: nil, quizID: nil)
        }
        let past = Self.day(calendar.date(byAdding: .year, value: -1, to: now) ?? now, calendar: calendar)
        totals = totals.filter { $0.key >= past }
        let zone = calendar.timeZone.identifier
        var keep = [Invitation]()
        for item in old where !changed && item.fire <= now && item.expiry > now && item.edition == edition
            && item.zone == zone && item.quiz != nil {
            if item.source == .alert {
                guard options.enabled, now >= options.pausedUntil ?? .distantPast,
                      !options.skipAfterStudy || completedSession != Self.day(now, calendar: calendar) else { continue }
            } else if !widget { continue }
            if let grade = item.due, !due.contains(grade) { continue }
            if item.due == nil, let quiz = item.quiz, excluding.contains(quiz.target) { continue }
            keep.append(item)
        }

        let allowlist = PublicQuiz.byTarget
        let eligible = due.filter { allowlist[$0.target] != nil && $0.reviewed <= now }
            .sorted { ($0.due, $0.target) < ($1.due, $1.target) }
        var reserved = used
        func available(_ candidate: PublicQuiz, at date: Date, grade: UUID?) -> Bool {
            !reserved.contains { record in
                guard let previous = PublicQuiz.find(record.quizID), previous.rotation == candidate.rotation else { return false }
                if calendar.isDate(record.at, inSameDayAs: date) { return true }
                if previous.target == candidate.target, let grade, grade != record.grade, record.grade != nil { return false }
                let last = calendar.date(byAdding: .day, value: 7, to: record.at) ?? record.at
                return date < last
            }
        }
        func add(_ quiz: PublicQuiz, _ reading: DueReading?, _ date: Date, _ source: Delivery) {
            guard let expiry = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: date)) else { return }
            let match = old.first { item in
                item.fire == date && item.expiry == expiry && item.source == source &&
                item.edition == edition && item.quizID == quiz.id && item.zone == zone &&
                item.generation == generation && item.version == PublicQuiz.version && item.due == reading
            }
            let invite = match ?? Invitation(id: UUID(), generation: generation, version: PublicQuiz.version,
                edition: edition, source: source, quizID: quiz.id, fire: date, expiry: expiry, zone: zone,
                traditional: requested.traditional, due: reading)
            keep.append(invite)
            reserved.append(Reservation(quizID: quiz.id, at: date, grade: reading?.grade, source: source))
        }
        let futureTargets = Set(eligible.compactMap { allowlist[$0.target]?.first?.rotation }).union(excluding)
        let starters = PublicQuiz.all.filter { $0.lesson != nil && !futureTargets.contains($0.target) }
        func lesson(_ date: Date) -> PublicQuiz? {
            guard !starters.isEmpty else { return nil }
            let start = (calendar.ordinality(of: .day, in: .era, for: date) ?? 0) % starters.count
            for offset in starters.indices {
                let quiz = starters[(start + offset) % starters.count]
                if available(quiz, at: date, grade: nil) { return quiz }
            }
            return nil
        }
        for slot in slots(from: now, calendar: calendar) {
            // Replanning at lunch must respect the minimum interval from
            // the morning slot even if the clock has changed since then.
            let today = reserved.filter { $0.source == .alert && calendar.isDate($0.at, inSameDayAs: slot) }
            if today.count >= (requested.week || requested.second == nil ? 1 : 2) ||
                reserved.contains(where: { $0.source == .alert && abs(slot.timeIntervalSince($0.at)) < 14_400 }) { continue }
            if let reading = eligible.first(where: {
                guard $0.due <= slot, let quiz = allowlist[$0.target]?.first else { return false }
                return available(quiz, at: slot, grade: $0.grade)
            }), let quiz = allowlist[reading.target]?.first {
                add(quiz, reading, slot, .alert)
            } else if requested.lessons && !requested.savedOnly, let starter = lesson(slot) {
                add(starter, nil, slot, .alert)
            }
        }
        if widget {
            for offset in 0..<7 {
                guard let start = calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: now)),
                      !keep.contains(where: { $0.source == .widget && $0.fire == start }) else { continue }
                let availableAt = max(now, start)
                if let reading = eligible.first(where: {
                    guard $0.due <= availableAt, let quiz = allowlist[$0.target]?.first else { return false }
                    return available(quiz, at: start, grade: $0.grade)
                }), let quiz = allowlist[reading.target]?.first {
                    add(quiz, reading, start, .widget)
                } else if !requested.savedOnly, let quiz = lesson(start) {
                    add(quiz, nil, start, .widget)
                }
            }
        }
        invitations = keep
        return keep.filter { $0.source == .alert && $0.fire > now }
    }
}
