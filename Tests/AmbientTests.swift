import AmbientKit
import Foundation
import Testing
@testable import HanziKit

private let localTime: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Asia/Taipei")!
    return calendar
}()

private let morning = localTime.date(from: DateComponents(year: 2027, month: 3, day: 3, hour: 7))!
private let hour: TimeInterval = 3600

private func settings() -> QuizOptions {
    var options = QuizOptions()
    options.enabled = true
    options.first = 8 * 60
    options.lessons = true
    return options
}

private func card(_ word: String, _ due: Date) -> DueReading {
    DueReading(target: word, due: due, grade: UUID(), reviewed: morning.addingTimeInterval(-86400))
}

@Test func onlyApprovedEverydayTargetsAreShared() throws {
    let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("Library")
    let lib = try Library.bundled(at: url)
    #expect(lib.supportsForms)
    #expect(PublicQuiz.all.count >= 40)
    #expect(Set(PublicQuiz.all.map(\.id)).count == PublicQuiz.all.count)
    for quiz in PublicQuiz.all {
        #expect(lib.items[quiz.target] != nil)
        #expect(quiz.simplified.contains(quiz.target))
        #expect(quiz.choices.count == 2 && quiz.choices[0] != quiz.choices[1])
        #expect(quiz.traditional.count == quiz.simplified.count)
        let prompt = quiz.simplified.filter(\.isLetter)
        let reply = quiz.reply.filter(\.isLetter)
        for scene in ReadingRoom.passages where scene.heldOut {
            for line in scene.lines {
                let reserved = line.text.filter(\.isLetter)
                let alternative = line.shown(.taiwan).filter(\.isLetter)
                #expect(prompt != reserved && reply != alternative)
            }
        }
    }
    var book = Notebook()
    for (i, key) in ["医院", "饭", "米", "牛肉面"].enumerated() {
        let date = morning.addingTimeInterval(Double(i))
        try book.apply(Mark(key, "rate", value: (i == 2 ? Recall.again : .easy).rawValue, at: date))
    }
    #expect(Set(book.ambientReadings(in: lib).map(\.target)) == Set(["饭", "牛肉面"]))
    #expect(book.ambientReadings(in: lib, savedOnly: true).isEmpty)
}

@Test func comparisonMaterialsStayOutOfIncidentalFeedbackAndReplies() throws {
    let excluded = ReadingRoom.reservedQuizRotations
    for id in [6, 10, 11, 14, 22, 24, 30] {
        let quiz = try #require(PublicQuiz.find(id))
        #expect(excluded.contains(quiz.rotation), "quiz \(id)")
    }
    #expect(!excluded.contains("饭"))
}

@Test func oldestDueStableReservationsAndNoPrematureStarter() throws {
    var options = settings()
    options.second = 15 * 60
    let a = card("面", morning), b = card("饭", morning.addingTimeInterval(-200))
    var ledger = PracticeLedger()
    let first = ledger.reconcile(options, due: [a, b], edition: 14, widget: false, now: morning, calendar: localTime)
    #expect(first.count == 6)
    #expect(first.prefix(2).compactMap(\.due) == [b, a])
    #expect(first.map(\.quizID).count == Set(first.map(\.quizID)).count)
    let again = ledger.reconcile(options, due: [b, a], edition: 14, widget: false, now: morning, calendar: localTime)
    #expect(first == again)
    let saved = try #require(first.first)
    #expect(ledger.active(saved.id, now: morning, calendar: localTime) == nil)
    let replacement = card("饭", morning.addingTimeInterval(3 * hour))
    let next = ledger.reconcile(options, due: [replacement], edition: 14, widget: false, now: morning, calendar: localTime)
    #expect(next.first?.due == nil)
    #expect(next.dropFirst().first?.due == replacement)
    #expect(ledger.answer(saved.id, .correct, now: saved.fire, calendar: localTime) == .expired)
    options.lessons = false
    #expect(ledger.reconcile(options, due: [], edition: 14, widget: false, now: morning, calendar: localTime).isEmpty)
}

@Test func respectQuietTimeDailyCapAndFullSessionSuppression() throws {
    var options = settings()
    options.second = 18 * 60
    var ledger = PracticeLedger()
    let first = ledger.reconcile(options, due: [], edition: 14, widget: true, now: morning, calendar: localTime)
    let later = morning.addingTimeInterval(1.5 * hour)
    options.first = 12 * 60 + 30
    for _ in 0..<3 {
        let next = ledger.reconcile(options, due: [], edition: 14, widget: true, now: later, calendar: localTime)
        #expect(next.filter { localTime.isDate($0.fire, inSameDayAs: later) }.count == 1)
    }
    #expect(!first.isEmpty)
    ledger.finishedSession(at: later, calendar: localTime)
    let next = ledger.reconcile(options, due: [], edition: 14, widget: true, now: later, calendar: localTime)
    #expect(!next.contains { localTime.isDate($0.fire, inSameDayAs: later) })
    ledger.clearPractice()
    #expect(ledger.completedSession == nil)
    options.quietStart = 18 * 60
    options.first = 6 * 60
    #expect(ledger.reconcile(options, due: [], edition: 14, widget: false, now: later, calendar: localTime).isEmpty)
    options.first = 8 * 60
    options.weekdays.remove(localTime.component(.weekday, from: morning))
    options.pausedUntil = morning.addingTimeInterval(30 * hour)
    #expect(ledger.reconcile(options, due: [], edition: 14, widget: false, now: morning, calendar: localTime).count == 3)
}

@Test func theNextWeekStartsWithAnUpcomingSlotEvenAfterAPause() throws {
    var options = settings()
    options.week = true
    let evening = morning.addingTimeInterval(11 * hour)
    let tomorrow = try #require(localTime.date(byAdding: .day, value: 1, to: morning))
    var ledger = PracticeLedger()
    let week = ledger.reconcile(options, due: [], edition: 14, widget: false, now: evening, calendar: localTime)
    #expect(week.count == 7)
    #expect(week.first?.fire == tomorrow.addingTimeInterval(hour))
    let pauseEnd = try #require(localTime.date(byAdding: .day, value: 7, to: evening))
    options.pausedUntil = pauseEnd
    let after = ledger.reconcile(options, due: [], edition: 14, widget: false, now: evening, calendar: localTime)
    #expect(after.count == 7)
    #expect(after.allSatisfy { $0.fire >= pauseEnd })
    #expect(after.first?.fire == pauseEnd.addingTimeInterval(14 * hour))
    #expect(ledger.active(week[0].id, now: week[0].fire, calendar: localTime) == nil)
    #expect(ledger.active(after[0].id, now: after[0].fire, calendar: localTime) != nil)
    options.pausedUntil = tomorrow.addingTimeInterval(hour)
    #expect(ledger.reconcile(options, due: [], edition: 14, widget: false, now: evening, calendar: localTime).first?.fire == options.pausedUntil)
}

@Test func sparseWidgetScheduleShowsEmptyDaysAndExpiresAtMidnight() throws {
    var options = settings()
    options.enabled = false
    options.savedOnly = true
    let midnight = localTime.startOfDay(for: morning)
    let nextDay = midnight.addingTimeInterval(24 * hour)
    let later = midnight.addingTimeInterval(72 * hour)
    var ledger = PracticeLedger()
    ledger.reconcile(options, due: [card("饭", morning), card("面", later)], edition: 14,
                     widget: true, now: morning, calendar: localTime)
    let plan = ledger.widgetTimeline(from: morning, calendar: localTime)
    #expect(plan.map(\.date) == [morning, nextDay, later, later.addingTimeInterval(24 * hour)])
    #expect(plan.map { $0.item?.due?.target } == ["饭", nil, "面", nil])
    let gap = ledger.widgetTimeline(from: nextDay, calendar: localTime)
    #expect(gap.first?.item == nil && gap.first?.date == nextDay)
    var second = PracticeLedger()
    second.reconcile(options, due: [card("饭", morning), card("面", nextDay)], edition: 14,
                     widget: true, now: morning, calendar: localTime)
    #expect(second.widgetTimeline(from: morning, calendar: localTime).map(\.date) ==
            [morning, nextDay, nextDay.addingTimeInterval(24 * hour)])
}

@Test func sevenDaysOfflineFirstAnswerWinsDetailConsentAndExpiry() throws {
    var ledger = PracticeLedger()
    var options = settings()
    options.week = true
    options.details = true
    options.second = 18 * 60
    let week = ledger.reconcile(options, due: [], edition: 14, widget: true, now: morning, calendar: localTime)
    #expect(week.count == 7)
    #expect(ledger.invitations.count == 14)
    for item in week {
        #expect(ledger.answer(item.id, .missed, now: item.fire, calendar: localTime) == .saved)
        #expect(ledger.answer(item.id, .correct, now: item.fire, calendar: localTime) == .duplicate)
        #expect(ledger.practiced(on: item.fire, calendar: localTime) == 1)
        #expect(ledger.answer(item.id, .correct, now: item.expiry, calendar: localTime) == .expired)
    }
    #expect(ledger.receipts.count == 7)
    #expect(ledger.receipts.allSatisfy { $0.outcome == .missed })
    let last = try #require(week.last)
    #expect(ledger.lastChallenge?.id == last.quizID)
    // A retired question on upgrade must not hide an earlier missed question.
    let archived = try JSONEncoder().encode(ledger)
    var state = try #require(JSONSerialization.jsonObject(with: archived) as? [String: Any])
    var receipts = try #require(state["receipts"] as? [[String: Any]])
    receipts[receipts.count - 1]["quizID"] = -1
    state["receipts"] = receipts
    let upgraded = try JSONDecoder().decode(PracticeLedger.self, from: JSONSerialization.data(withJSONObject: state))
    #expect(upgraded.lastChallenge?.id == week.dropLast().last?.quizID)
    options.details = false
    options.enabled = false
    let dayEight = morning.addingTimeInterval(7 * 86400)
    #expect(ledger.reconcile(options, due: [], edition: 14, widget: false, now: dayEight, calendar: localTime).isEmpty)
    #expect(ledger.receipts.allSatisfy { $0.quizID == nil && $0.outcome == nil })
    #expect(ledger.totals.count == 7)
    #expect(ledger.lastChallenge == nil)
    #expect(ledger.active(last.id, now: last.fire, calendar: localTime) == nil)
    #expect(ledger.practiced(on: dayEight, calendar: localTime) == 0)
}

@Test func savedOnlyDoesNotOfferStartersOnEitherSurface() throws {
    var options = settings()
    options.savedOnly = true
    var ledger = PracticeLedger()
    let alerts = ledger.reconcile(options, due: [], edition: 14, widget: true, now: morning, calendar: localTime)
    #expect(alerts.isEmpty && ledger.invitations.isEmpty)
    let item = card("饭", morning)
    options.enabled = false
    ledger.reconcile(options, due: [item], edition: 14, widget: true, now: morning, calendar: localTime)
    #expect(ledger.invitations.count == 1)
    #expect(ledger.invitations.first?.source == .widget)
    #expect(ledger.invitations.first?.due == item)
}

@Test func daylightChangesSkipMissingHourAndRejectStaleLocalTime() throws {
    var us = localTime
    us.timeZone = TimeZone(identifier: "America/New_York")!
    let start = try #require(us.date(from: DateComponents(year: 2027, month: 3, day: 14, hour: 0)))
    var options = settings()
    options.first = 150
    options.quietEnd = 0
    var ledger = PracticeLedger()
    let slots = ledger.reconcile(options, due: [], edition: 14, widget: false, now: start, calendar: us)
    #expect(slots.count == 2)
    let next = try #require(slots.first)
    #expect(us.component(.day, from: next.fire) == 15)
    #expect(ledger.active(next.id, now: next.fire, calendar: localTime) == nil)
}

@Test func overlappingProcessesCommitOneAttemptAndRollbackAnInterruption() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = PracticeStore(directory: directory)
    let date = Calendar.current.startOfDay(for: Date())
    let list = try store.update { state in
        state.reconcile(settings(), due: [], edition: 14, widget: true, now: date)
    }
    let item = try #require(list.first)
    let outcomes = await withTaskGroup(of: PracticeSave.self, returning: [PracticeSave].self) { group in
        for _ in 0..<12 { group.addTask { store.answer(item.id, .correct, at: item.fire) } }
        var values = [PracticeSave]()
        for await value in group { values.append(value) }
        return values
    }
    #expect(outcomes.filter { $0 == .saved }.count == 1)
    #expect(outcomes.filter { $0 == .duplicate }.count == 11)
    enum Interrupted: Error { case crash }
    do {
        try store.update { state in state.clearPractice(); throw Interrupted.crash }
    } catch Interrupted.crash { }
    let reopened = try PracticeStore(directory: directory).read()
    #expect(reopened.receipts.count == 1)
    #expect(reopened.receipts.first?.outcome == nil)
    #expect(reopened.practiced(on: item.fire) == 1)
    #expect(store.answer(UUID(), .correct) == .expired)
}

@Test func editorialRecallCoverageMatchesPublishedWordLists() throws {
    let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("Library")
    let lib = try Library.bundled(at: url)
    #expect(PublicQuiz.recall.count == 424)
    #expect(PublicQuiz.all.count == 64)
    #expect(Set(PublicQuiz.approved.map(\.id)).count == PublicQuiz.approved.count)
    #expect(Set(PublicQuiz.approved.map(\.target)).count == PublicQuiz.approved.count)
    for item in PublicQuiz.recall {
        #expect(item.recallOnly && item.lesson == nil)
        #expect(!ReadingRoom.reservedPracticeWords.contains(item.rotation))
        #expect(item.simplified.count == item.traditional.count)
        #expect(item.correct.split(separator: " ").count == item.traditional.count)
        #expect(!item.why.isEmpty)
        if item.id >= 20_000 {
            let word = try #require(Taiwan.word(item.target, privateStudy: false))
            #expect(item.traditional == word.line.traditional && item.simplified == word.line.simplified)
            #expect(item.correct == word.line.pinyin && item.why == word.line.english)
        } else {
            let entry = try #require(lib.items[item.target])
            #expect(item.traditional == entry.traditional && item.simplified == entry.text)
            #expect(item.correct == entry.taiwanReading)
        }
    }
    #expect(Taiwan.words.filter { $0.topic.isPrivate }.allSatisfy { PublicQuiz.byTarget[$0.id] == nil })
}

@Test func onlyGradedPublicWordsCanSupplyRecallAndARegradeInvalidatesTheRequest() throws {
    var course = CourseRecord(privateStudy: false)
    var local = CourseRecord(privateStudy: true)
    let transit = try #require(Taiwan.words.first { $0.line.traditional == "捷運" })
    let privateTerm = try #require(Taiwan.terms(in: .fertility).first)
    local.rate(privateTerm, .easy, at: morning)
    #expect(local.ambientWords(savedOnly: false).isEmpty)
    #expect(course.ambientWords(savedOnly: false).isEmpty)
    course.rate(transit, .easy, at: morning)
    #expect(course.ambientWords(savedOnly: true).isEmpty)
    course.save(transit)
    let due = try #require(course.ambientWords(savedOnly: true).first)
    #expect(due.target == transit.id && due.due > morning)
    var options = settings()
    options.lessons = false
    var ledger = PracticeLedger()
    let slots = ledger.reconcile(options, due: [due], edition: 14, widget: false, now: due.due, calendar: localTime)
    let item = try #require(slots.first)
    #expect(item.fire >= due.due && item.quiz?.recallOnly == true)
    course.rate(transit, .again, at: due.due)
    let next = course.ambientWords(savedOnly: false)
    #expect(next.isEmpty)
    ledger.reconcile(options, due: next, edition: 14, widget: false, now: due.due, calendar: localTime)
    #expect(ledger.answer(item.id, .recalled, now: item.fire, calendar: localTime) == .expired)
}

@Test func starterRotationAndRecallStayWithinTheirPublicScope() throws {
    let everyday = Set(Deck.everyday)
    let words = Set(CourseRecord(privateStudy: false).terms().map(\.id))
    let feedback = PublicQuiz.approved.flatMap { [$0.traditional, $0.simplified, $0.reply, $0.why] }.joined()
    for text in ["醫院", "掛號", "医院", "看診", "懷孕", "胚胎", "藥局", "孩子", "婚禮", "工程師", "軟體", "統編"] {
        #expect(!feedback.contains(text))
    }
    #expect(PublicQuiz.all.filter { $0.answer == 0 }.count == 32)
    for quiz in PublicQuiz.approved {
        #expect(everyday.contains(quiz.target) || words.contains(quiz.target))
    }
    for key in ["下一站", "现金", "洗手间", "分钟", "一碗", "听不懂"] {
        #expect(PublicQuiz.byTarget[key]?.first?.lesson != nil)
    }
    #expect(Set(PublicQuiz.all.map(\.traditional)).count == PublicQuiz.all.count)
    #expect(PublicQuiz.all.allSatisfy { $0.lesson != nil && $0.traditional.count <= 25 })
    #expect(PublicQuiz.byTarget["word.2.統編"] == nil)
    #expect(PublicQuiz.byTarget["蘸"] == nil)
}

@Test func changingThePromptBankExpiresDeliveredActionsWithoutLosingCounts() throws {
    var ledger = PracticeLedger()
    let options = settings()
    let items = ledger.reconcile(options, due: [], edition: 14, widget: true, now: morning, calendar: localTime)
    let first = try #require(items.first { $0.source == .alert })
    let outcome = ledger.answer(first.id, .correct, now: first.fire, calendar: localTime)
    #expect(outcome == .saved)
    var data = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(ledger)) as? [String: Any])
    var pending = try #require(data["invitations"] as? [[String: Any]])
    for i in pending.indices { pending[i]["version"] = 1 }
    data["invitations"] = pending
    var upgraded = try JSONDecoder().decode(PracticeLedger.self, from: JSONSerialization.data(withJSONObject: data))
    #expect(upgraded.active(first.id, now: first.fire, calendar: localTime) == nil)
    let stale = upgraded.answer(first.id, .correct, now: first.fire, calendar: localTime)
    #expect(stale == .expired)
    let next = upgraded.reconcile(options, due: [], edition: 14, widget: true, now: first.fire, calendar: localTime)
    #expect(!next.isEmpty && next.allSatisfy { $0.version == PublicQuiz.version && $0.quiz != nil })
    #expect(Set(items.map(\.id)).isDisjoint(with: next.map(\.id)))
    #expect(upgraded.practiced(on: first.fire, calendar: localTime) == 1)
}
