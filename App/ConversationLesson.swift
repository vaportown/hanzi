import SwiftUI
import HanziKit

/// The other person's line starts behind a deliberate play or read action.
/// Nothing in a private lesson can call the notebook, save a term to cloud,
/// or navigate to a public word page.
struct ConversationLesson: View {
    @Environment(ReaderModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let scene: Conversation
    @State private var stage = 0
    @State private var opening = false
    @State private var text = false
    @State private var spoke = false
    @State private var decision: Int?
    @State private var showChange = false
    @State private var helped = false
    @State private var partner = false
    @State private var graded = false
    @State private var started = false
    @State private var prior: UUID?
    @AccessibilityFocusState private var stageFocus: Bool

    private var personal: Bool { scene.topic.isPrivate }
    private var record: CourseRecord { model.course.record(personal) }

    private func next() {
        model.stopSpeaking()
        stage += 1
    }

    private func choose(_ answer: Int) {
        guard decision == nil else { return }
        decision = answer
        let right = answer == scene.answer
        model.course.edit(personal) { $0.attempted(scene, correct: right, spoke: spoke) }
    }

    var body: some View {
        Page(gap: 16) {
            TopBar(scene.title) {
                Tool("person.2", "Practice with a partner", "talk.partner") {
                    partner.toggle()
                    if partner { helped = true }
                    model.stopSpeaking()
                }
            }
        } content: {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    LabelLine(["Ask", "Listen", "Reply", "One detail changes", "Your recap"][min(stage, 4)], tint: .jade)
                        .accessibilityFocused($stageFocus)
                    Spacer()
                    Text("\(min(5, stage + 1)) / 5").font(.caption.monospacedDigit()).foregroundStyle(Color.secondaryInk)
                }
                ProgressView(value: Double(min(stage + 1, 5)), total: 5).tint(.jade)
                if partner {
                    LabelLine("For your partner")
                    Text("Read the first line aloud. Change one detail using the second line. Ask your partner to confirm it before showing the text.")
                    PhrasePanel(line: scene.reply, heading: "First time", other: true)
                    PhrasePanel(line: scene.change, heading: "Change", other: true)
                    Button("Back to practice") { partner = false; model.stopSpeaking() }.buttonStyle(ReadingAction())
                } else {
                    switch stage {
                    case 0: openingTurn
                    case 1: hearTurn
                    case 2: response
                    case 3: decisionTurn
                    default: summary
                    }
                }
            }.id(stage)
            if personal {
                Label(model.course.saving ? "Device-only practice" : "No history", systemImage: "lock")
                    .font(.footnote).foregroundStyle(Color.secondaryInk)
            }
        }.id(stage)
            .onAppear {
                guard !started else { return }
                prior = record.revision(scene.key)
                started = true
            }
            .onChange(of: stage) { stageFocus = true }
            .onDisappear { model.stopSpeaking() }
    }

    @ViewBuilder private var openingTurn: some View {
        Text(scene.situation).font(.book(25)).fixedSize(horizontal: false, vertical: true)
        Text("Try the question out loud in your own words.").foregroundStyle(Color.secondaryInk)
        if opening {
            PhrasePanel(line: scene.opening, heading: "One way to ask")
            Button("Hear the reply", action: next).buttonStyle(ReadingAction())
                .accessibilityIdentifier("talk.listen").walk("talk.listen") { next() }
        } else {
            Button("Compare my question") { opening = true }.buttonStyle(ReadingAction())
                .accessibilityIdentifier("talk.opening").walk("talk.opening") { opening = true }
            Button("Show me first") { opening = true; helped = true }.buttonStyle(.bordered).tint(.jade)
        }
    }

    @ViewBuilder private var hearTurn: some View {
        Text("What does the other person say?").font(.book(25))
        SpeakLine(line: scene.reply, label: "Play reply", other: true)
        if text {
            PhrasePanel(line: scene.reply, other: true, pronunciation: false, translation: false, speaker: false)
        } else {
            Button("Read instead") { text = true }.buttonStyle(.bordered).tint(.jade)
                .accessibilityIdentifier("talk.silent").walk("talk.silent") { text = true }
        }
        Text(scene.goal).font(.headline)
        Text("Answer before you look. A different wording can work.").font(.subheadline).foregroundStyle(Color.secondaryInk)
        Button("I replied") { spoke = true; next() }.buttonStyle(ReadingAction())
            .accessibilityIdentifier("talk.spoke")
        Button("Show me a reply") { helped = true; next() }.buttonStyle(.bordered).tint(.jade)
            .accessibilityIdentifier("talk.help").walk("talk.help") { helped = true; next() }
    }

    @ViewBuilder private var response: some View {
        PhrasePanel(line: scene.reply, heading: "You heard", other: true)
        Text(scene.feedback).foregroundStyle(Color.secondaryInk)
        PhrasePanel(line: scene.response, heading: "One possible response")
        EchoPlayback(scene: scene, change: false)
        Button("Try a changed reply", action: next).buttonStyle(ReadingAction())
            .accessibilityIdentifier("talk.change").walk("talk.change") { next() }
    }

    @ViewBuilder private var decisionTurn: some View {
        Text(scene.question).font(.book(24))
        SpeakLine(line: scene.change, label: "Play change", other: true)
        if showChange || decision != nil {
            PhrasePanel(line: scene.change, other: true, pronunciation: decision != nil, translation: decision != nil, speaker: false)
        } else {
            Button("Read instead") { showChange = true }.buttonStyle(.bordered).tint(.jade)
                .accessibilityIdentifier("talk.changedText").walk("talk.changedText") { showChange = true }
        }
        DecisionButtons(scene: scene, picked: decision, choose: choose)
        if let decision {
            DecisionFeedback(scene: scene, picked: decision)
            Button("Recap", action: next).buttonStyle(ReadingAction())
                .accessibilityIdentifier("talk.recap").walk("talk.recap") { next() }
        }
    }

    @ViewBuilder private var summary: some View {
        Text("Say it another way").font(.book(27))
        Text("What stayed the same? What changed? Say the detail back and ask one more question.")
        SituationGraphic(scene: scene)
        EchoPlayback(scene: scene, change: true)
        if let decision {
            Label(decision == scene.answer ? "Caught the change" : "Review the change",
                  systemImage: decision == scene.answer ? "checkmark.circle" : "arrow.uturn.backward.circle")
                .foregroundStyle(Color.jade)
        }
        if record.isDue(scene.key), prior == record.revision(scene.key), !graded, !helped {
            Text("Rate the conversation you recalled before seeing the model. Only this conversation’s date changes.")
                .font(.subheadline).foregroundStyle(Color.secondaryInk)
            CourseRatings { choice in
                if model.course.submit(personal, { $0.revision(scene.key) == prior && $0.rate(scene, choice) }) {
                    graded = true
                }
            }
        }
        if let date = record.due(scene.key), date > Date() {
            Text("Review \(date.formatted(date: .abbreviated, time: .shortened))").foregroundStyle(Color.secondaryInk)
        } else if helped {
            Text("Supported practice. No rating needed.").font(.subheadline).foregroundStyle(Color.secondaryInk)
        }
        Button("Back to conversations") { dismiss() }.buttonStyle(ReadingAction(fill: .jade))
        Button("Switch roles") { partner = true }.frame(minHeight: 44).foregroundStyle(Color.jade)
    }
}

struct DecisionButtons: View {
    let scene: Conversation
    let picked: Int?
    let choose: (Int) -> Void

    var body: some View {
        ForEach(scene.choices.indices, id: \.self) { i in
            Button { choose(i) } label: {
                HStack(spacing: 12) {
                    let icon = picked == nil ? "circle" : scene.answer == i ? "checkmark.circle.fill" : picked == i ? "xmark.circle" : "circle"
                    Image(systemName: icon)
                    Text(scene.choices[i]).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                }
                .frame(minHeight: 44).padding(.horizontal, 14).padding(.vertical, 6)
                .background(Color.slip, in: RoundedRectangle(cornerRadius: 12))
                .foregroundStyle(picked == i && scene.answer != i ? Color.vermilion : Color.jade)
            }.buttonStyle(.plain).disabled(picked != nil)
                .accessibilityLabel(scene.choices[i] + (picked == nil ? "" : i == scene.answer ? ", correct" : ", incorrect"))
                .accessibilityIdentifier("choice.\(i)").walk("choice.\(i)") { choose(i) }
        }
    }
}

struct DecisionFeedback: View {
    let scene: Conversation
    let picked: Int
    @AccessibilityFocusState private var announced: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Label(picked == scene.answer ? "You caught it" : "Listen for the change",
                  systemImage: picked == scene.answer ? "checkmark.circle" : "ear")
                .font(.headline).foregroundStyle(Color.jade)
            Text(scene.choices[scene.answer]).font(.book(23))
            Text(scene.change.english).foregroundStyle(Color.secondaryInk)
        }.accessibilityElement(children: .combine)
            .accessibilityFocused($announced)
            .onAppear { announced = true }
    }
}

struct EchoPlayback: View {
    @Environment(ReaderModel.self) private var model
    let scene: Conversation
    let change: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("Practice by ear", systemImage: "headphones").font(.headline)
            Text(change ? "Answer in the seven-second gap, then catch the change at the end." :
                    "Listen to both roles. Try your reply in the seven-second gap before the example.")
                .font(.subheadline).foregroundStyle(Color.secondaryInk)
            WordFlow(gap: 18) {
                Button { model.rehearse(scene, slowly: false, change: change) } label: {
                    Label("Play", systemImage: "play.fill").frame(minHeight: 44)
                }
                Button { model.rehearse(scene, slowly: true, change: change) } label: {
                    Label("Slower", systemImage: "tortoise").frame(minHeight: 44)
                }
                Button { model.stopSpeaking() } label: {
                    Label("Stop", systemImage: "stop.fill").frame(minHeight: 44)
                }
            }.foregroundStyle(Color.jade)
            Text("Uses installed Taiwan voices. One voice can read both parts. No microphone.")
                .font(.footnote).foregroundStyle(Color.secondaryInk)
        }.padding(14).background(Color.wash, in: RoundedRectangle(cornerRadius: 12))
    }
}
