import SwiftUI
import HanziKit

struct SessionExchange: View {
    @Environment(ReaderModel.self) private var model
    let scene: Conversation
    @Binding var session: StudySession
    @State private var partner = false
    @State private var showGuide = false
    @State private var swap = false

    private var personal: Bool { scene.topic.isPrivate }
    private var record: CourseRecord { model.course.record(personal) }

    var body: some View {
        Text(scene.title).font(.book(26))
        if partner {
            Text("For your partner").font(.headline).foregroundStyle(Color.jade)
            Text("Start with the first line. Change one detail without warning. Ask the learner where, when, or what to do.")
            PhrasePanel(line: scene.reply, heading: "Start", other: true)
            PhrasePanel(line: scene.change, heading: "Change one detail", other: true)
        } else {
            switch session.block {
            case .review: EmptyView()
            case .listen: listen
            case .respond: respond
            case .read: read
            case .retell: retell
            }
        }
        WordFlow(gap: 16) {
            Button {
                model.stopSpeaking()
                partner.toggle()
                if partner { session.helped = true }
            } label: {
                Label(partner ? "Back to my turn" : "Partner mode", systemImage: "person.2").frame(minHeight: 44)
            }
            if !partner, let another = another {
                Button {
                    model.stopSpeaking()
                    var next = session
                    if !next.practiced.contains(scene.id) { next.practiced.append(scene.id) }
                    next.change(to: another.id, prior: record.revision(another.key))
                    session = next
                } label: {
                    Label("Another scene", systemImage: "arrow.clockwise").frame(minHeight: 44)
                }
            }
        }.font(.subheadline.weight(.medium)).foregroundStyle(Color.jade)
    }

    private var another: Conversation? {
        let same = record.suggestions(in: scene.topic, includeMore: scene.priority == nil)
        let options = scene.priority == nil ? same : same + record.suggestions()
        return options.first { $0.id != scene.id && !session.practiced.contains($0.id) }
    }

    @ViewBuilder private var listen: some View {
        Text(scene.situation).fixedSize(horizontal: false, vertical: true)
        if session.step == 0 {
            Text("Try the question before hearing it. Then listen for the other person’s answer.")
                .font(.subheadline).foregroundStyle(Color.secondaryInk)
            SpeakLine(line: scene.opening, label: "Play question")
            if session.listeningText {
                PhrasePanel(line: scene.opening, speaker: false)
            } else {
                Button("Show the question") { session.listeningText = true }.buttonStyle(.bordered).tint(.jade)
            }
            Button("Ready for the reply") { model.stopSpeaking(); session.step = 1; session.listeningText = false }
                .buttonStyle(ReadingAction()).accessibilityIdentifier("session.reply")
                .walk("session.reply") { session.step = 1; session.listeningText = false }
        } else {
            Text("What did they say?").font(.headline)
            SpeakLine(line: scene.reply, label: "Play reply", other: true)
            if !session.revealed {
                if session.listeningText {
                    PhrasePanel(line: scene.reply, other: true, pronunciation: false, translation: false, speaker: false)
                } else {
                    Button("Read instead") { session.listeningText = true }.buttonStyle(.bordered).tint(.jade)
                }
            }
            if session.revealed {
                PhrasePanel(line: scene.reply, heading: "Compare", other: true)
                Text("Echo a short phrase. Change a time, place, or object.").foregroundStyle(Color.secondaryInk)
            } else {
                Button("Check what I heard") { session.revealed = true; session.helped = true }
                    .buttonStyle(ReadingAction())
            }
        }
    }

    @ViewBuilder private var respond: some View {
        if !session.revealed {
            Text(scene.situation).font(.subheadline).foregroundStyle(Color.secondaryInk)
            SpeakLine(line: scene.reply, label: "Hear the reply", other: true)
            Text(scene.goal).font(.headline)
            if session.listeningText {
                PhrasePanel(line: scene.reply, other: true, pronunciation: false, translation: false, speaker: false)
            } else {
                Button("Read instead") { session.listeningText = true }.buttonStyle(.bordered).tint(.jade)
            }
            Button("I replied") { session.spoke = true; session.revealed = true; model.stopSpeaking() }
                .buttonStyle(ReadingAction())
                .accessibilityIdentifier("session.spoke").walk("session.spoke") { session.spoke = true; session.revealed = true }
            Button("Show me first") { session.helped = true; session.revealed = true }
                .foregroundStyle(Color.jade).frame(minHeight: 44)
        } else {
            PhrasePanel(line: scene.response, heading: "One possible reply")
            EchoPlayback(scene: scene, change: false)
            Text(scene.feedback).foregroundStyle(Color.secondaryInk)
            Text("Try again. Use your own words and keep the important detail.")
            Button("Try it from memory") {
                model.stopSpeaking()
                session.revealed = false
                session.helped = true
                session.listeningText = false
            }.buttonStyle(.bordered).tint(.jade)
        }
    }

    @ViewBuilder private var read: some View {
        Text(scene.question).font(.headline)
        PhrasePanel(line: scene.change, heading: "The message changes", other: true,
                    pronunciation: session.decision != nil, translation: session.decision != nil)
        DecisionButtons(scene: scene, picked: session.decision) { choice in
            guard session.decision == nil else { return }
            session.decision = choice
            if !session.practiced.contains(scene.id) { session.practiced.append(scene.id) }
            model.course.edit(personal) { $0.attempted(scene, correct: choice == scene.answer, spoke: session.spoke) }
        }
        if let picked = session.decision {
            DecisionFeedback(scene: scene, picked: picked)
            SituationGraphic(scene: scene)
            Button(swap ? "Hide the first reply" : "Compare both replies") { swap.toggle() }
                .buttonStyle(.bordered).tint(.jade)
            if swap { PhrasePanel(line: scene.reply, heading: "First reply", other: true) }
        }
    }

    @ViewBuilder private var retell: some View {
        Text("Tell it in three sentences").font(.headline)
        Text("Where were you? What did the other person say? What changed?")
        if showGuide {
            SituationGraphic(scene: scene)
            PhrasePanel(line: scene.opening, heading: "Your question")
            PhrasePanel(line: scene.reply, heading: "The first reply", other: true)
            PhrasePanel(line: scene.change, heading: "What changed", other: true)
            EchoPlayback(scene: scene, change: true)
        } else {
            Button("Show the conversation") { showGuide = true; session.helped = true }
                .buttonStyle(.bordered).tint(.jade)
        }
        if let due = record.due(scene.key), due > .now {
            Text("Review \(due.formatted(date: .abbreviated, time: .shortened))").foregroundStyle(Color.secondaryInk)
        } else if session.graded {
            Text("Rated. Start a new turn to review this conversation.").foregroundStyle(Color.secondaryInk)
        } else if session.canRate(in: record) {
            Text("How well did you recall the exchange? This sets a date for this conversation.")
                .font(.subheadline).foregroundStyle(Color.secondaryInk)
            CourseRatings { choice in
                var next = session
                if model.course.submit(personal, { next.rate(choice, in: &$0) }) { session = next }
            }
        } else {
            Text("Practice without a grade. Try the scene later without the model reply.")
                .font(.subheadline).foregroundStyle(Color.secondaryInk)
        }
    }
}
