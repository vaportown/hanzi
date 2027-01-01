import SwiftUI
import HanziKit

/// A private rehearsal. The practice condition limits the material shown
/// here. The ordinary card scheduler is never advanced by this view.
struct ComparisonPractice: View {
    @Environment(ReaderModel.self) private var model
    @Environment(\.scenePhase) private var phase
    @Environment(\.dismiss) private var dismiss
    let family: Int
    @State private var activeSince: ContinuousClock.Instant?
    @State private var elapsed: Duration = .zero
    @State private var started = false
    @State private var visible = false
    @State private var seconds = 0
    @State private var credited = 0
    @State private var showings = 0
    @State private var hints = 0
    @State private var retries = 0
    @State private var failed: ReadingPilot.Stop?
    @State private var round = 0
    @State private var turned = false
    @State private var miss: Int?
    @State private var complete = false

    var body: some View {
        Page(gap: 17) {
            TopBar("Practice", back: { pauseAndLeave() }) {
                Text("\(max(0, ReadingPilot.duration - seconds))s")
                    .font(.callout.monospacedDigit()).foregroundStyle(Color.jade).padding(.trailing, 13)
                    .accessibilityIdentifier("training.clock")
            }
        } content: {
            if let trial = model.local.progress.pilot, let scene = ReadingRoom.series(family).first,
               let entry = model.library.items[scene.focus] {
                if complete || trial.rounds[family]?.date != nil {
                    Text("Practice saved").font(.book(25))
                    Text("You’ll find a new line to try in a week.")
                    Button("Back to comparison") { dismiss() }.buttonStyle(ReadingAction())
                } else if let stop = failed {
                    Text("Practice paused").font(.book(25))
                    Text("This part hasn’t been saved. Try again before leaving to keep the time and attempts.")
                    Button("Try again") { end(stop) }.buttonStyle(ReadingAction())
                    Button("Leave without saving") { complete = true; dismiss() }.frame(minHeight: 44)
                } else {
                    let contextual = trial.mode(family) == .scenes && !round.isMultiple(of: 2)
                    ProgressView(value: Double(seconds), total: Double(ReadingPilot.duration)).tint(.jade)
                    LabelLine(contextual ? "Read the line" : "Recall the word", tint: .jade)
                    if contextual, let question = scene.decision {
                        sceneStudy(scene, question)
                    } else {
                        studyCard(entry)
                    }
                    if turned {
                        Button("Next") { advance() }.buttonStyle(ReadingAction())
                            .accessibilityIdentifier("training.next")
                    }
                    Rule()
                    WordFlow(gap: 22) {
                        Button("Continue later") { pauseAndLeave() }.frame(minHeight: 44)
                            .accessibilityIdentifier("training.pause")
                        Button("Finish early") { end(.done) }.frame(minHeight: 44)
                            .accessibilityIdentifier("training.finish").walk("training.finish") { end(.done) }
                    }.foregroundStyle(Color.jade)
                }
            }
        }
        .onAppear {
            visible = true
            if !started {
                started = true
                let prior = model.local.progress.pilot?.rounds[family]
                credited = prior?.seconds ?? 0
                seconds = credited
                elapsed = .seconds(credited)
                round = prior?.showings ?? 0
                showings = 1
                complete = prior?.date != nil
            }
            updateClock()
        }
        .onDisappear { visible = false; pause() }
        .onChange(of: phase) { _, value in
            if value == .active { updateClock() }
            else { pause() }
        }
        .task(id: failed) {
            guard failed == nil else { return }
            while !Task.isCancelled && !complete {
                do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
                guard failed == nil, phase == .active, visible else { continue }
                updateClock()
                if seconds >= ReadingPilot.duration { end(.timed) }
            }
        }
        .tactile(.selection, trigger: turned) { _, next in next }
    }

    @ViewBuilder private func studyCard(_ item: Reading) -> some View {
        PrintedText(text: model.spelling(item.text), face: .sign, size: min(72, 245 / CGFloat(item.text.count)))
            .frame(maxWidth: .infinity, minHeight: 135)
            .background(Color.slip, in: RoundedRectangle(cornerRadius: 16))
        if turned {
            PinyinLine(model.useLocalReading ? item.taiwanReading : item.displayReading).font(.title2).foregroundStyle(Color.jade)
            Text(item.meaning).font(.book(24)).fixedSize(horizontal: false, vertical: true)
        } else {
            Button("Show answer") { turned = true }.buttonStyle(ReadingAction())
                .accessibilityIdentifier("training.turn").walk("training.turn") { turned = true }
        }
        WordFlow(gap: 20) {
            Button { hints += 1; model.say(item.text) } label: {
                Label("Hear", systemImage: "speaker.wave.2").frame(minHeight: 44)
            }
            Button { hints += 1; model.say(item.text, slowly: true) } label: {
                Label("Slowly", systemImage: "tortoise").frame(minHeight: 44)
            }
        }.foregroundStyle(Color.jade)
    }

    @ViewBuilder private func sceneStudy(_ scene: Passage, _ decision: Decision) -> some View {
        Text(scene.shown(model.order)).font(model.hanFont(26)).fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading).padding(16)
            .background(Color.slip, in: RoundedRectangle(cornerRadius: 15))
        Button { hints += 1; model.say(scene.text) } label: {
            Label("Hear this line", systemImage: "speaker.wave.2").frame(minHeight: 44)
        }.foregroundStyle(Color.jade)
        Text(decision.question).font(.book(22))
        if turned {
            Text(decision.choices[decision.answer]).font(.headline).foregroundStyle(Color.jade)
            Text(decision.why)
        } else {
            if let miss {
                Text(decision.wrong[miss]).foregroundStyle(Color.vermilion)
            }
            ForEach(decision.choices.indices, id: \.self) { i in
                Button(decision.choices[i]) {
                    if miss != nil { retries += 1 }
                    if i == decision.answer { turned = true }
                    else { miss = i }
                }.buttonStyle(ReadingAction())
            }
            Button("Show me") { hints += 1; turned = true }.frame(minHeight: 44)
        }
    }

    private func advance() {
        model.stopSpeaking()
        round += 1
        showings += 1
        miss = nil
        turned = false
    }

    private func updateClock() {
        let now = ContinuousClock.now
        if let activeSince { elapsed += activeSince.duration(to: now) }
        seconds = min(ReadingPilot.duration, Int(elapsed.components.seconds))
        activeSince = phase == .active && visible && !complete && failed == nil ? now : nil
    }

    private func end(_ stop: ReadingPilot.Stop) {
        guard !complete else { return }
        model.stopSpeaking()
        updateClock()
        if model.updateLocal({ local in
            local.progress.pilot?.practice(family, seconds: seconds - credited,
                                           showings: showings, help: hints, retries: retries, stop: stop, at: .now)
        }) {
            credited = seconds
            hints = 0
            retries = 0
            failed = nil
            showings = 0
            complete = stop != .later || seconds >= ReadingPilot.duration
            activeSince = complete || !visible || phase != .active ? nil : .now
        } else {
            activeSince = nil
            failed = stop
        }
    }

    private func pause() {
        guard !complete, failed == nil else { return }
        updateClock()
        if seconds != credited || showings > 0 || hints > 0 || retries > 0 { end(.later) }
        activeSince = nil
    }

    private func pauseAndLeave() {
        pause()
        if failed == nil { dismiss() }
    }
}
