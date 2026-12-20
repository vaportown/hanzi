import Foundation
import Testing
@testable import HanziKit

private let libraryRoot = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Library")
private let edition = Result { try Library.bundled(at: libraryRoot) }
private let start = Date(timeIntervalSince1970: 1_800_000_000)

@Test func everyLineCanBeReconstructedAndEveryKeyCanBeStudied() throws {
    let library = try edition.get()
    let passages = ReadingRoom.passages
    #expect(passages.count == 99)
    #expect(Set(passages.map(\.id)).count == passages.count)
    #expect(ReadingRoom.wayHome.count == 3 && ReadingRoom.changes.count == 3)
    #expect(ReadingRoom.stories.count == 6)
    #expect(ReadingRoom.comparisons.count == 7)
    for p in passages {
        #expect(library.items[p.focus] != nil, "Missing focus \(p.focus) at \(p.id)")
        if let key = p.related { #expect(library.items[key] != nil, "Missing related \(key) at \(p.id)") }
        if let id = p.parent { #expect(ReadingRoom.passage(id)?.parent == nil && ReadingRoom.passage(id) != nil) }
        if let q = p.decision {
            #expect(Set(q.choices).count == q.choices.count && q.choices.count >= 2)
            #expect(q.wrong.count == q.choices.count)
            #expect(!q.hint.isEmpty && !q.why.isEmpty && !q.question.isEmpty)
            #expect(q.choices.indices.contains(q.answer))
            #expect(q.wrong.indices.filter { q.wrong[$0].isEmpty } == [q.answer])
            #expect(p.translation?.isEmpty == false)
            #expect(p.format == .saying || p.source(of: p.focus) != nil)
        } else {
            #expect(p.story && p.lines.count >= 10)
            #expect(p.lines.allSatisfy { $0.translation?.isEmpty == false })
        }
        for (i, line) in p.lines.enumerated() {
            let spans = line.spans(in: library)
            #expect(spans.map(\.text).joined() == line.text)
            #expect(spans.flatMap(\.range) == Array(0..<line.text.count))
            for part in spans {
                if !part.known {
                    #expect(!part.text.unicodeScalars.contains { (0x3400...0x9fff).contains($0.value) },
                            "Missing in \(p.id) at \(part.first): \(part.text)")
                    continue
                }
                let mark = try #require(p.source(of: part.text, line: i, offset: part.first))
                #expect(mark.offset == part.first && mark.line == i)
                #expect(mark.contains(part.text, in: p))
                #expect(BookmarkSource(value: mark.value) == mark)
            }
        }
    }
}

@Test func contextFollowsTheExactOccurrence() throws {
    let lib = try edition.get()
    let source = try #require(ReadingRoom.passage(103))
    let line = source.lines[1]
    let first = try #require(line.occurrence(at: 1, in: lib))
    let second = try #require(line.occurrence(at: 3, in: lib))
    #expect(first.text == second.text && first.index != second.index)
    #expect(lib.items[first.text]?.syllables[first.index] == "hái")
    #expect(lib.items[second.text]?.syllables[second.index] == "huán")
    #expect(line.occurrence(at: -1, in: lib) == nil)
    #expect(line.occurrence(at: 99, in: lib) == nil)
    let reverse = try #require(ReadingRoom.passage(203))
    let returned = try #require(reverse.lines[0].occurrence(at: 3, in: lib))
    let waiting = try #require(reverse.lines[1].occurrence(at: 2, in: lib))
    #expect(lib.items[returned.text]?.syllables[returned.index] == "huán")
    #expect(lib.items[waiting.text]?.syllables[waiting.index] == "hái")
    let note = try #require(ReadingRoom.passage(101))
    let pause = try #require(note.lines[1].occurrence(at: 1, in: lib))
    #expect(lib.meaning(of: try #require(lib.items[pause.text]), at: pause.index).contains("don’t"))
}

@Test func sourcePinsSurviveSyncWithoutChangingDueDates() throws {
    var book = Notebook()
    try book.apply(Mark("还", "rate", value: 3, at: start))
    let due = book.nextReview(of: "还")
    let scene = try #require(ReadingRoom.passage(103))
    let uri = try #require(scene.source(of: "还", line: 1, offset: 3))
    try book.apply(Mark("还", "save", value: uri.value, at: start.addingTimeInterval(1)))
    let tablet = try Notebook().merging(book.backup())
    #expect(tablet.source(for: "还") == uri && tablet.nextReview(of: "还") == due)
    #expect(tablet.source(for: "没") == nil)
    try book.apply(Mark("还", "remove", at: start.addingTimeInterval(2)))
    #expect(book.source(for: "还") == nil)
    try book.apply(Mark("还", "save", value: Int.max, at: start.addingTimeInterval(3)))
    #expect(book.saved.contains("还") && book.source(for: "还") == nil)
    #expect(BookmarkSource(value: -1) == nil)
}

@Test func helpRetryAndRevealPreserveTheFirstDecision() throws {
    let scene = try #require(ReadingRoom.passage(101))
    let correct = try #require(scene.decision?.answer)
    var record = ReadingProgress()
    var initial = record.start(scene, at: start)
    initial.choose(-1)
    #expect(initial.first == nil)
    initial.addTime(8)
    initial.choose(0)
    initial.ask(.cue)
    initial.addTime(5)
    initial.choose(correct)
    initial.reveal()
    #expect(initial.solved && initial.first == .wrong && !initial.revealed)
    #expect(initial.firstSeconds == 8 && initial.seconds == 13 && initial.beforeFirst.isEmpty)
    #expect(initial.choices == [0, correct])
    record.begin(scene)
    record.finish(scene, attempt: initial, at: start)
    #expect(record.attempts.isEmpty)
    #expect(record.completed[scene.id] == start)
    var replay = record.start(scene, at: start)
    replay.choose(correct)
    #expect(replay.first == .preview)
    var helped = ReadingAttempt(passage: scene.id)
    helped.ask(.sound)
    helped.ask(.sound)
    helped.choose(correct)
    #expect(helped.first == .helped && helped.beforeFirst == [.sound])
    var unassisted = ReadingAttempt(passage: scene.id)
    unassisted.choose(correct)
    #expect(unassisted.first == .independent)
    var revealed = ReadingAttempt(passage: scene.id)
    revealed.reveal()
    revealed.choose(correct)
    #expect(revealed.first == .revealed && revealed.choices.isEmpty)
    record.keepingAttempts = true
    var opened = record.start(scene)
    opened.reveal()
    record.finish(scene, attempt: opened)
    record.finish(scene, attempt: opened)
    #expect(record.attempts == [opened] && opened.revealed)
    record.forgetResults()
    #expect(record.attempts.isEmpty && record.completed[scene.id] == start)
}

@Test func earlyAndInterruptedReadingsDoNotCountAsNewDecisions() throws {
    var book = ReadingProgress()
    let first = try #require(ReadingRoom.passage(101))
    let other = try #require(ReadingRoom.passage(201))
    #expect(book.suggestion(at: start) == first)
    #expect(book.start(other, at: start).preview)
    book.begin(first)
    #expect(book.suggestion(at: start) == first)
    #expect(book.start(first, at: start).preview)
    var done = ReadingAttempt(passage: first.id)
    done.choose(1)
    book.finish(first, attempt: done, at: start)
    let due = try #require(book.due(other))
    #expect(book.ready(at: due.addingTimeInterval(-1)).isEmpty)
    #expect(book.suggestion(at: due) == other && !book.start(other, at: due).preview)
}

@Test func pilotPairsAlternateAndEachCheckHasANewLine() throws {
    let prior = Dictionary(uniqueKeysWithValues: (1...16).map { ($0, ReadingPilot.StartingPoint.allCases[$0 % 4]) })
    var trial = ReadingPilot(at: start, baseline: prior, seed: 84)
    #expect(Set(trial.order) == Set(1...16))
    #expect(trial.sceneFamilies.count == 8)
    let practice = Set(ReadingRoom.passages.filter { !$0.heldOut }.map(\.text))
    let tests = ReadingRoom.passages.filter(\.heldOut)
    #expect(Set(tests.map(\.text)).count == 32)
    #expect(tests.allSatisfy { !practice.contains($0.text) })
    for pair in 0..<8 {
        let a = 2 * pair + 1, b = a + 1
        #expect(trial.mode(a) != trial.mode(b))
        #expect(trial.mode(trial.order[pair * 2]) == (pair.isMultiple(of: 2) ? .cards : .scenes))
    }
    for family in 1...16 {
        #expect(ReadingRoom.series(family).count == 3)
        trial.practice(family, seconds: 18, showings: 1, help: 0, retries: 1, stop: .later, at: start)
        let held = tests.filter { $0.family == family }
        #expect(Set(held.compactMap(\.day)) == [7, 28])
        #expect(held.allSatisfy { trial.due($0) == nil })
        trial.practice(family, seconds: 72, showings: 1, help: 2, stop: .done, at: start)
        #expect(trial.rounds[family]?.stop == .timed)
        #expect(trial.rounds[family]?.help == 2 && trial.rounds[family]?.retries == 1)
        for scene in held {
            #expect(trial.due(scene) == Calendar.current.date(byAdding: .day, value: scene.day!, to: start))
        }
    }
    let first = try #require(tests.first)
    trial.markOpened(first)
    var skip = ReadingAttempt(passage: first.id)
    skip.skip()
    trial.record(skip)
    var retry = ReadingAttempt(passage: first.id)
    retry.choose(first.decision!.answer)
    trial.record(retry)
    #expect(trial.checks[first.id]?.first == .skipped)
}

@Test func privateReadingsStayOutsideTheNotebook() throws {
    let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: temp) }
    let first = temp.appendingPathComponent("first")
    let second = temp.appendingPathComponent("second")
    var shelf = LocalReading()
    let text = "米饭 ￥15\n请从前门进"
    let saved = try #require(Clipping(text))
    shelf.keep(saved)
    shelf.keep(saved)
    #expect(shelf.clippings == [saved])
    #expect(Clipping("   \n") == nil)
    #expect(Clipping(String(repeating: "好", count: 1_201)) == nil)
    shelf.progress.pilot = ReadingPilot(at: start, baseline: [:])
    try shelf.write(to: first)
    #expect(try LocalReading(directory: first) == shelf)
    #expect(try LocalReading(directory: second) == LocalReading())
    #expect(try Notebook(directory: first).marks.isEmpty)
    let copy = try Notebook(directory: first).backup()
    #expect(!String(decoding: copy, as: UTF8.self).contains(text))
    shelf.remove(saved)
    try shelf.write(to: first)
    #expect(try LocalReading(directory: first).clippings.isEmpty)
    try Data("broken".utf8).write(to: first.appendingPathComponent("OnDevice/reading.json"))
    #expect(throws: (any Error).self) { try LocalReading(directory: first) }
}

@Test func everyReturnAndEveryGroupRetainTheirSoundAndMeaning() throws {
    let lib = try edition.get()
    let returns = [103: [1], 203: [0], 1150: [0, 2], 1151: [1, 2], 1152: [0], 1157: [1, 2], 1158: [0],
                   2005: [0, 1, 2]]
    var all = 0
    for scene in ReadingRoom.passages {
        var index = 0
        for line in scene.lines {
            for (i, ch) in line.text.enumerated() where ch == "还" || ch == "都" {
                let position = try #require(line.occurrence(at: i, in: lib))
                let word = try #require(lib.items[position.text])
                let reading = word.syllables[position.index]
                let meaning = lib.meaning(of: word, at: position.index)
                if ch == "都" {
                    #expect(reading == "dōu" && meaning == "all")
                    all += 1
                } else {
                    let returnsItem = returns[scene.id]?.contains(index) == true
                    #expect(reading == (returnsItem ? "huán" : "hái"), "In \(line.text) at \(i)")
                    #expect((meaning == "give back, return") == returnsItem)
                    let cue = Association.cue(for: "还", in: lib, context: word.text, at: position.index)
                    #expect(cue == (returnsItem ? .returnTrip : meaning == "still" ? .waiting : nil))
                    index += 1
                }
            }
        }
    }
    #expect(all == 5)
    #expect(Association.cue(for: "还", in: lib, context: "还是算了", at: 0) == nil)
    #expect(lib.items["在这儿吃"]?.displayReading == "zài zhèr chī")
    #expect(lib.items["到哪儿了"]?.displayReading == "dào nǎr le")
    #expect(lib.items["到哪儿了"]?.syllables.count == 4)
    #expect(ReadingRoom.passage(103)?.source(of: "还", line: 1, offset: 2) == nil)
}

@Test func returnDatesAreAboutAPassageAndSurviveReopening() throws {
    let a = try #require(ReadingRoom.passage(103))
    let b = try #require(ReadingRoom.passage(203))
    var history = ReadingProgress()
    history.keepingAttempts = true
    var first = history.start(a, at: start)
    history.begin(a)
    first.ask(.boundary)
    first.addTime(12)
    first.choose(2)
    history.pause(first)
    history = try JSONDecoder().decode(ReadingProgress.self, from: JSONEncoder().encode(history))
    var resumed = history.start(a, at: start.addingTimeInterval(60))
    #expect(resumed.id == first.id && resumed.first == .wrong)
    resumed.choose(0)
    history.finish(a, attempt: resumed, at: start)
    #expect(history.attempts.first?.beforeFirst == [.boundary])
    #expect(history.unfinished.isEmpty)
    let day2 = try #require(history.due(b))
    #expect(day2 == Calendar.current.date(byAdding: .day, value: 2, to: start))
    #expect(history.ready(at: day2) == [b])
    #expect(history.suggestion(at: start, topic: 6)?.family == 13)
    #expect(ReadingRoom.starters(for: -1).isEmpty && ReadingRoom.starters(for: 8).isEmpty)
    #expect(ReadingRoom.starters(for: 2).map(\.family) == [5, 6])
    for topic in ReadingRoom.topics.indices {
        for scene in ReadingRoom.starters(for: topic) {
            let second = try #require(scene.following)
            let last = try #require(second.following)
            #expect(second.delay == 3 && last.delay == 10 && last.following == nil)
            #expect(!scene.heldOut && !second.heldOut && !last.heldOut)
            #expect(ReadingRoom.link(for: scene.focus)?.heldOut == false)
        }
    }
}

@Test func personalComparisonSeparatesMissingAssistedAndIndependentDecisions() throws {
    var book = ReadingProgress()
    var trial = ReadingPilot(at: start, baseline: [:], seed: 12)
    let groups = ReadingRoom.passages.filter { $0.day == 7 && trial.mode($0.family!) == .cards }
    #expect(groups.count == 8)
    for scene in groups {
        trial.practice(scene.family!, seconds: 90, showings: 2, help: 0, stop: .timed, at: start)
    }
    let now = start.addingTimeInterval(8 * 86_400)
    #expect(trial.pending(at: start).isEmpty && trial.pending(at: now).count == 8)
    book.pilot = trial
    for (n, scene) in groups.prefix(6).enumerated() {
        var attempt = book.start(scene, at: now)
        book.begin(scene)
        #expect(attempt.preview == false)
        let answer = try #require(scene.decision?.answer)
        if n == 0 {
            attempt.addTime(19)
            book.pause(attempt)
            attempt = book.start(scene, at: now)
            #expect(attempt.preview == false)
            attempt.choose(answer)
        } else if n == 1 {
            attempt.ask(.sound)
            attempt.choose(answer)
        } else if n == 2 {
            attempt.choose(1 - answer)
            attempt.choose(answer)
        } else if n == 3 {
            attempt.skip()
        } else if n == 4 {
            attempt.reveal()
        } else {
            attempt = book.start(scene, at: now)
            attempt.choose(answer)
        }
        book.finish(scene, attempt: attempt, at: now)
    }
    let record = try #require(book.pilot)
    let counts = record.results(day: 7, mode: .cards, at: now)
    #expect(counts.assigned == 8 && counts.ready == 8 && counts.untried == 2)
    #expect(counts.independent == 1 && counts.helped == 1 && counts.assisted == 1)
    #expect(counts.attempted == 3 && counts.wrong == 1 && counts.retries == 1)
    #expect(counts.average == 19 && counts.skipped == 1 && counts.revealed == 1 && counts.practice == 1)
    #expect(record.results(day: 28, mode: .cards, at: now).ready == 0)
    #expect(record.results(day: 7, mode: .scenes, at: now).recorded == 0)
    #expect(book.attempts.isEmpty && book.completed.isEmpty)
    book.forgetResults()
    #expect(book.pilot == nil && book.unfinished.isEmpty)
    #expect(book.start(groups[0], at: now).preview)
}

@Test func privateSpacesAndLiteralPunctuationRoundTripExactly() throws {
    let lib = try edition.get()
    let raw = "我|还没还书，¥ 8。 🚉   17:35"
    let line = PassageLine(literal: raw)
    #expect(line.text == raw)
    #expect(line.spans(in: lib).map(\.text).joined() == raw)
    var local = LocalReading()
    let clip = try #require(Clipping(raw))
    local.keep(clip)
    let edit = try #require(Clipping("请从 前门 进。"))
    local.update(clip, with: edit)
    #expect(local.clippings.first?.id == clip.id && local.clippings.first?.text == edit.text)
    #expect(local.clippings.first?.date == clip.date)
    #expect(Clipping("a" + String(repeating: "\u{0300}", count: 9_000)) == nil)
}

@Test func readingAheadCannotUseUpAScheduledReturn() throws {
    let home = try #require(ReadingRoom.passage(101))
    let change = try #require(ReadingRoom.passage(201))
    for beforeOriginal in [true, false] {
        var progress = ReadingProgress()
        progress.keepingAttempts = true
        func finish(_ scene: Passage, _ time: Date) throws {
            var attempt = progress.start(scene, at: time)
            progress.begin(scene)
            attempt.choose(try #require(scene.decision?.answer))
            progress.finish(scene, attempt: attempt, at: time)
        }
        if beforeOriginal { try finish(change, start.addingTimeInterval(-86400)) }
        try finish(home, start)
        let due = try #require(progress.due(change))
        if !beforeOriginal { try finish(change, due.addingTimeInterval(-1)) }
        #expect(progress.ready(at: due.addingTimeInterval(-1)).isEmpty)
        #expect(progress.suggestion(at: due) == change)
        #expect(progress.ready(at: due) == [change])
        #expect(progress.start(change, at: due).preview)
        try finish(change, due)
        #expect(progress.ready(at: due).isEmpty)
        #expect(progress.attempts.filter { $0.passage == change.id }.allSatisfy { $0.preview })
    }
}

@Test func returningFromAWordPreservesNestedMissesAndCompletions() throws {
    let scene = try #require(ReadingRoom.passage(101))
    var progress = ReadingProgress()
    progress.keepingAttempts = true
    var original = progress.start(scene, at: start)
    progress.begin(scene)
    original.ask(.word)
    progress.pause(original)
    var fromWord = progress.start(scene)
    fromWord.addTime(4)
    fromWord.ask(.cue)
    fromWord.choose(0)
    progress.pause(fromWord)
    progress.pause(original)
    #expect(progress.unfinished[scene.id] == fromWord)
    #expect(progress.latest(original) == fromWord)
    #expect(progress.start(scene).first == .wrong)
    fromWord.choose(1)
    progress.finish(scene, attempt: fromWord, at: start)
    progress.pause(original)
    #expect(progress.unfinished[scene.id] == nil)
    #expect(progress.start(scene).id != original.id)
    #expect(progress.attempts == [fromWord])
    #expect(progress.latest(original) == fromWord)
    var fresh = progress.start(scene)
    fresh.ask(.sound)
    progress.pause(fresh)
    progress.finish(scene, attempt: fromWord, at: start)
    #expect(progress.unfinished[scene.id] == fresh)
}

@Test func aPausedReadingCanBeFinishedAfterTurningHistoryOff() throws {
    let scene = try #require(ReadingRoom.passage(101))
    var progress = ReadingProgress()
    progress.keepingAttempts = true
    var first = progress.start(scene, at: start)
    progress.begin(scene)
    first.choose(0)
    progress.pause(first)
    progress.keepingAttempts = false
    var fresh = progress.start(scene, at: start)
    #expect(first.id != fresh.id && fresh.choices.isEmpty)
    fresh.choose(1)
    progress.finish(scene, attempt: fresh, at: start)
    #expect(progress.completed[scene.id] == start)
    #expect(progress.unfinished.isEmpty && progress.attempts.isEmpty)
    #expect(progress.current == nil)
}

@Test func anOlderScreenCannotRestoreDeletedOrUnconsentedAnswers() throws {
    let scene = try #require(ReadingRoom.passage(101))
    var history = ReadingProgress()
    var unrecorded = history.start(scene, at: start)
    unrecorded.choose(0)
    history.keepingAttempts = true
    history.pause(unrecorded)
    unrecorded.reveal()
    history.finish(scene, attempt: unrecorded)
    #expect(history.unfinished.isEmpty && history.attempts.isEmpty)

    var earlier = history.start(scene, at: start)
    earlier.ask(.meaning)
    earlier.choose(0)
    history.pause(earlier)
    #expect(history.unfinished[scene.id] == earlier)
    history.forgetResults()
    history.keepingAttempts = true
    history = try JSONDecoder().decode(ReadingProgress.self, from: JSONEncoder().encode(history))
    history.pause(earlier)
    earlier.choose(1)
    history.finish(scene, attempt: earlier)
    #expect(history.attempts.isEmpty && history.unfinished.isEmpty)
    var fresh = history.start(scene, at: start)
    fresh.choose(1)
    history.finish(scene, attempt: fresh)
    #expect(history.attempts == [fresh] && fresh.help.isEmpty && fresh.choices == [1])
}

@Test func deletingAComparisonProtectsTheNextOneFromAnOldScreen() throws {
    let check = try #require(ReadingRoom.passages.first(where: { $0.heldOut }))
    var history = ReadingProgress()
    history.pilot = ReadingPilot(at: start, baseline: [:])
    var old = history.start(check)
    old.ask(.pinyin)
    history.pause(old)
    history.endComparison()
    history.pilot = ReadingPilot(at: start, baseline: [:])
    history.pause(old)
    old.reveal()
    history.finish(check, attempt: old)
    #expect(history.unfinished.isEmpty && history.pilot?.checks.isEmpty == true)
}

@Test func changingOrdinaryHistoryDoesNotInvalidateAnActiveComparison() throws {
    let scene = try #require(ReadingRoom.passage(101))
    let check = try #require(ReadingRoom.passages.first(where: { $0.heldOut }))
    var progress = ReadingProgress()
    progress.keepingAttempts = true
    progress.pilot = ReadingPilot(at: start, baseline: [:])
    let recording = progress.recordingID(for: scene)
    var ordinary = progress.start(scene)
    ordinary.ask(.word)
    ordinary.choose(0)
    progress.pause(ordinary)
    var held = progress.start(check)
    held.ask(.cue)
    progress.pause(held)
    progress.keepingAttempts = false
    progress.keepingAttempts = true
    #expect(progress.recordingID(for: scene) != recording)
    #expect(progress.start(check) == held)
    var resumed = progress.start(scene)
    #expect(resumed.id == ordinary.id && resumed.first == .wrong)
    ordinary.reveal()
    progress.finish(scene, attempt: ordinary)
    #expect(progress.attempts.isEmpty)
    held.skip()
    progress.finish(check, attempt: held)
    #expect(progress.pilot?.checks[check.id] == held)
    resumed.choose(1)
    progress.finish(scene, attempt: resumed)
    #expect(progress.attempts == [resumed] && progress.unfinished.isEmpty)
}
