import SwiftUI
import HanziKit

struct ImmersionScreen: View {
    @Environment(ReaderModel.self) private var model
    let minutes: Int
    let sceneID: Int
    let personal: Bool
    @State private var start: StudySession?

    var body: some View {
        Group {
            if let start {
                ActiveSession(session: start, personal: personal)
            } else {
                Page {
                    TopBar("Practice") {}
                } content: {
                    if let previous = model.course.record(personal).resume, sceneID == 0 {
                        Text("You have a paused session").font(.book(26))
                        Button("Resume \(previous.block.title.lowercased())") { start = previous }
                            .walk("session.restore") { start = previous }
                            .buttonStyle(ReadingAction(fill: .jade))
                        Button("Replace it with five minutes") { begin() }.buttonStyle(.bordered).tint(.jade)
                        Text("Completed practice and card ratings stay saved.").font(.footnote)
                    } else {
                        Text("There’s no session to resume.").foregroundStyle(Color.secondaryInk)
                    }
                }
            }
        }
        .onAppear {
            guard start == nil else { return }
            let record = model.course.record(personal)
            if minutes == 0 { start = record.resume }
            else if sceneID != 0 || record.resume == nil { begin() }
        }
    }

    private func begin() {
        let record = model.course.record(personal)
        let candidate = sceneID == 0 ? record.suggestions().first : Taiwan.scene(sceneID, privateStudy: personal)
        guard let scene = candidate, !record.hidden.contains(scene.topic) else { return }
        start = StudySession(minutes: minutes, scene: scene.id, prior: record.revision(scene.key))
    }
}

private struct ActiveSession: View {
    @Environment(ReaderModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @State var session: StudySession
    let personal: Bool
    @State private var paused = false
    @State private var ended = false

    @State private var timerID: UUID?
    private var ownsTimer: Bool { timerID != nil && timerID == model.course.activeTimer }

    private var running: Bool { ownsTimer && phase == .active && !paused && !ended && session.remaining > 0 }
    private var record: CourseRecord { model.course.record(personal) }
    private var scene: Conversation? { Taiwan.scene(session.scene, privateStudy: personal) }

    private func checkpoint() {
        guard ownsTimer, !ended, record.resume != session else { return }
        model.course.edit(personal) { $0.checkpoint(session) }
    }

    private func finish() {
        guard ownsTimer, !ended, model.course.edit(personal, { $0.finish(session) }) else { return }
        ended = true
        model.course.activeTimer = nil
        model.stopSpeaking()
        if !personal && record.minutes(on: .now) >= 30 { Task { await model.ambient.finished(model) } }
    }

    private func next() {
        model.stopSpeaking()
        if session.isLast { finish() }
        else { session.advance(); checkpoint() }
    }

    private func prepare() {
        let already = session.reviewed
        session.prepareReview(in: record) {
            var options = CardPreferences.current.options()
            options.newPerDay = 0
            options.skills = [.read]
            let cards = Deck.queue(model.notebook, in: model.library, options: options)
            guard let card = cards.first(where: { !already.contains("read." + $0.text) }) else { return nil }
            let turn = StudyPrompt(card, in: model.library, notebook: model.notebook)
            guard let last = turn.lastReview else { return nil }
            let form = model.formPractice.face(card.text, traditional: turn.traditional, order: model.order,
                                               hasPriorGrade: true)
            return .reading(key: card.text, lastReview: last, word: turn.context?.word,
                            index: turn.context?.index, face: form.text, preview: form.preview,
                            printedWord: turn.context?.printed(key: card.text, face: form.text, order: model.order))
        }
    }

    private func nextReview() {
        model.stopSpeaking()
        session.finishReview()
        prepare()
        checkpoint()
    }

    var body: some View {
        Page(gap: 15) {
            TopBar(ended ? "Your practice" : "\(session.minutes) minutes") {
                if !ended {
                    Tool(paused ? "play.fill" : "pause.fill", paused ? "Resume" : "Pause", "session.pause") { pause() }
                        .walk("session.pause") { pause() }
                }
            }
        } content: {
            if ended {
                result
            } else if paused {
                Text("Paused").font(.book(30))
                Text("Return to \(session.block.title.lowercased()) when you’re ready. An unfinished turn stays ungraded.")
                Button("Resume", action: pause).buttonStyle(ReadingAction(fill: .jade))
                Button("Leave and resume later") { checkpoint(); dismiss() }
                    .buttonStyle(.bordered).tint(.jade)
                Button("Finish here", action: finish).frame(minHeight: 44)
            } else if let scene {
                clock
                if session.block == .review {
                    recall
                } else {
                    SessionExchange(scene: scene, session: $session)
                        .id(session.scene).id(session.block)
                }
                Rule()
                let upcoming = StudyBlock(rawValue: session.block.rawValue + 1)
                Button(upcoming.map { "Next · " + $0.title } ?? "Finish session", action: next)
                    .buttonStyle(ReadingAction(fill: .jade)).accessibilityIdentifier("session.advance")
                    .walk("session.advance") { next() }
                if !session.isLast {
                    Button("Finish here", action: finish).foregroundStyle(Color.secondaryInk)
                        .walk("session.finish", finish)
                        .frame(minHeight: 44)
                }
                Text(personal && !model.course.saving ? "Your place lasts until you leave private lessons." :
                        "Go back to pause. You can resume from this step.")
                    .font(.footnote).foregroundStyle(Color.secondaryInk)
            }
        }
        .onAppear {
            if timerID == nil {
                timerID = UUID()
                model.course.activeTimer = timerID
            }
            guard ownsTimer else { return }
            prepare()
            checkpoint()
        }
        #if DEBUG && targetEnvironment(simulator)
        .walk("session.minute") { session.study(for: 60); checkpoint() }
        #endif
        .onChange(of: phase) { _, state in
            if state != .active { model.stopSpeaking(); checkpoint() }
        }
        .onChange(of: session) { old, new in
            // Persist an interaction immediately. Timer ticks alone checkpoint
            // every fifteen seconds and when leaving the foreground.
            if old.elapsed == new.elapsed || Int(new.elapsed) / 15 != Int(old.elapsed) / 15 { checkpoint() }
        }
        .onDisappear { model.stopSpeaking(); checkpoint() }
        .task(id: running) {
            guard running, !ReaderModel.rehearsal else { return }
            let clock = ContinuousClock()
            var last = clock.now
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
                guard running else { return }
                let now = clock.now
                let delta = (now - last).components
                // Never count time while the app or the process is suspended.
                session.study(for: min(2, Double(delta.seconds) + Double(delta.attoseconds) / 1e18))
                last = now
            }
        }
    }

    private func pause() {
        model.stopSpeaking()
        paused.toggle()
        checkpoint()
    }

    private var clock: some View {
        VStack(alignment: .leading, spacing: 10) {
            WordFlow(gap: 14) {
                LabelLine("\(session.block.rawValue + 1) of 5 · \(session.block.title)", tint: .jade)
                let time = session.remaining
                Text(time == 0 ? "Timer stopped · move on when ready" : String(format: "%d:%02d left", time / 60, time % 60))
                    .font(.subheadline.monospacedDigit()).foregroundStyle(Color.secondaryInk)
            }
            HStack(spacing: 5) {
                ForEach(StudyBlock.allCases, id: \.self) { block in
                    Capsule().fill(block == session.block ? Color.vermilion :
                        block.rawValue < session.block.rawValue ? Color.jade : Color.rule).frame(height: 4)
                }
            }.accessibilityHidden(true)
        }
    }

    private func mayReview(_ focus: ReviewFocus) -> Bool {
        focus.available(in: model.notebook, library: model.library, options: CardPreferences.current.options())
    }

    @ViewBuilder private var recall: some View {
        if let focus = session.focus {
            switch focus {
            case .word:
                if let word = focus.activeWord(in: record) {
                    Text("What does this mean?").font(.book(24))
                    if session.revealed {
                        WordPanel(word: word, heading: "Word bank")
                        CourseRatings { choice in
                            guard focus.activeWord(in: record) != nil else { return }
                            if model.course.submit(personal, { $0.rate(word, choice) }) { nextReview() }
                        }
                    } else { prompt(word.line.face(model.preferences.order)) }
                } else { changed }
            case let .reading(key, _, word, index, face, preview, printedWord):
                if !personal, let item = model.library.items[key],
                   mayReview(focus) {
                    let turn = StudyPrompt(Flashcard(key, .read), in: model.library, notebook: model.notebook)
                    Text(preview ? "Meet the other form" : "Due in Cards").font(.book(24))
                    if let printedWord, let index {
                        Highlight(printedWord, match: face, at: index).font(model.hanFont(24))
                            .accessibilityLabel("In \(printedWord), character \(index + 1)")
                            .accessibilityIdentifier("session.occurrence")
                    }
                    if session.revealed {
                        Text(face).font(model.hanFont(40))
                        Text(model.pronunciation(item, in: word, at: index)).foregroundStyle(Color.jade)
                        Text(turn.context?.meaning ?? item.meaning).font(.title3)
                        ScriptPair(item: item, word: word, index: index, shown: face)
                        if preview {
                            Text("A first comparison leaves your review date alone.").font(.subheadline)
                            Button("Keep practicing") {
                                guard mayReview(focus) else { nextReview(); return }
                                model.rememberForm(key, shown: face, result: nil, assisted: true)
                                nextReview()
                            }.buttonStyle(ReadingAction())
                        } else {
                            CourseRatings { score in
                                guard mayReview(focus),
                                      model.record(Mark(key, "rate", value: score.rawValue)) else { return }
                                model.rememberForm(key, shown: face, result: score, assisted: false)
                                nextReview()
                            }
                        }
                    } else { prompt(face) }
                } else { changed }
            }
            Button("Skip without grading", action: nextReview).frame(minHeight: 44).foregroundStyle(Color.jade)
        } else {
            Text("You’ve reached the end of this set.").font(.book(24))
        }
    }

    private var changed: some View {
        Text("This card changed or left the set. Skip it to continue.").foregroundStyle(Color.secondaryInk)
    }

    @ViewBuilder private func prompt(_ face: String) -> some View {
        Text(face).font(model.hanFont(48)).multilineTextAlignment(.center)
            .padding(16).frame(maxWidth: .infinity, minHeight: 180)
            .background(Color.slip, in: RoundedRectangle(cornerRadius: 17))
            .accessibilityIdentifier("session.face")
        Button("Show answer") { session.revealed = true }.buttonStyle(ReadingAction())
            .accessibilityIdentifier("session.reveal").walk("session.reveal") { session.revealed = true }
    }

    @ViewBuilder private var result: some View {
        Text("Here’s where you stopped").font(.book(28))
        Label(session.block.title, systemImage: "bookmark")
        Label("\(Int(session.elapsed) / 60) min \(Int(session.elapsed) % 60) sec of timed practice", systemImage: "clock")
        Label("\(session.reviewed.count) prompts visited", systemImage: "rectangle.on.rectangle.angled")
        Label("\(session.practiced.count) scenes visited", systemImage: "bubble.left.and.bubble.right")
        Text("Only the ratings you chose change review dates.").foregroundStyle(Color.secondaryInk)
        Button("Done") { dismiss() }.buttonStyle(ReadingAction(fill: .jade))
            .accessibilityIdentifier("session.done")
    }
}
