import SwiftUI
import AmbientKit

/// The app preview, tap-through and expanded notification use this same
/// view. No media playback or network calls are involved in an answer.
struct EverydayQuiz: View {
    let quiz: PublicQuiz
    let traditional: Bool
    var invitation: Invitation?
    var preview = false
    var replay = false
    var prior: PracticeReceipt?
    var onSaved: (() -> Void)?
    @State private var answer: Int?
    @State private var revealed = false
    @State private var showHint = false
    @State private var result: PracticeSave?
    @State private var skipped = false
    @State private var retry = false
    @State private var lastChoice: PracticeResponse?
    @Environment(\.dynamicTypeSize) private var size
    @Environment(\.colorScheme) private var scheme
    private var action: Color {
        scheme == .dark ? Color(red: 0.54, green: 0.82, blue: 0.73) : Color(red: 0.05, green: 0.41, blue: 0.36)
    }
    @AccessibilityFocusState private var feedback: Bool
    private var finished: Bool { revealed || prior != nil }
    private var line: String { quiz.prompt(traditional: traditional) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if skipped {
                    Label("Skipped. No review changed.", systemImage: "checkmark")
                        .foregroundStyle(.secondary)
                } else {
                    Text(line).font(.system(.title2, design: .serif, weight: .medium)).lineSpacing(4)
                        .environment(\.locale, Locale(identifier: traditional ? "zh-Hant-TW" : "zh-Hans"))
                    if !finished || retry {
                        Text(quiz.question).font(.headline)
                        if showHint, !finished, let lesson = quiz.lesson {
                            Text(lesson).font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                                .accessibilityIdentifier("quiz.lesson")
                        }
                        let row = size.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8)) :
                            AnyLayout(HStackLayout(spacing: 8))
                        row {
                            ForEach(quiz.choices.indices, id: \.self) { i in
                                Button { choose(i) } label: {
                                    Text(quiz.choices[i]).font(.body.weight(.medium))
                                        .foregroundStyle(scheme == .dark ? Color.black : Color.white)
                                        .multilineTextAlignment(.center)
                                        .frame(maxWidth: .infinity, minHeight: 44)
                                }
                                .buttonStyle(.borderedProminent).accessibilityIdentifier("quiz.choice.\(i)")
                            }
                        }
                        let tools = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) :
                            AnyLayout(HStackLayout())
                        tools {
                            if invitation?.due == nil, quiz.lesson != nil, !finished, !showHint {
                                Button { showHint = true } label: {
                                    Text("Hint").frame(minWidth: 44, minHeight: 44)
                                }
                                .accessibilityIdentifier("quiz.hint")
                            }
                            Button { revealed = true; retry = false; feedback = true } label: {
                                Text(quiz.recallOnly ? "Reveal answer" : "Show me").frame(minHeight: 44)
                            }
                            .accessibilityIdentifier("quiz.reveal")
                            if !size.isAccessibilitySize { Spacer() }
                            Button { skipped = true } label: {
                                Text("Skip").frame(minWidth: 44, minHeight: 44)
                            }
                        }.foregroundStyle(action)
                    } else {
                        let correct = answer.map { $0 == quiz.answer }
                        Label(quiz.correct, systemImage: correct == true ? "checkmark.circle.fill" :
                                correct == false ? "arrow.turn.down.right" : "lightbulb")
                            .font(.headline).accessibilityFocused($feedback)
                            .accessibilityLabel((correct == true ? "Correct. " : "Answer. ") + quiz.correct)
                            .accessibilityIdentifier("quiz.answer")
                        Text(quiz.why).font(.body)
                        if quiz.traditional != quiz.simplified {
                            Text(quiz.prompt(traditional: !traditional)).font(.subheadline).foregroundStyle(.secondary)
                                .accessibilityLabel((traditional ? "Simplified. " : "Traditional. ") + quiz.prompt(traditional: !traditional))
                        }
                        if !quiz.recallOnly {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(quiz.reply).font(.title3)
                                    .environment(\.locale, Locale(identifier: "zh-Hant-TW"))
                                Text(quiz.english).font(.subheadline)
                            }
                        }
                        if result == nil && prior == nil && answer == nil {
                            Text("Could you say it before looking?").font(.subheadline)
                            WordButtons(first: "Yes", second: "Still learning") { save(.recalled) } other: { save(.unsure) }
                        }
                        if let result {
                            Text(replay ? "Retry only. Your first answer stays saved." :
                                 preview ? "Preview only. No practice recorded." : result.message)
                                .font(.footnote).foregroundStyle(.secondary)
                            if result == .unavailable, let lastChoice {
                                Button("Try saving again") { save(lastChoice) }.frame(minHeight: 44)
                            }
                        } else if prior != nil {
                            Text("Practice already saved.").font(.footnote).foregroundStyle(.secondary)
                        }
                        if correct == false {
                            Button("Try this question again") { retry = true }
                                .frame(minHeight: 44)
                        }
                    }
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
        }.tint(action)
    }

    private func choose(_ i: Int) {
        answer = i
        revealed = true
        if !retry { save(i == quiz.answer ? .correct : .missed) }
        retry = false
        feedback = true
    }

    private func save(_ outcome: PracticeResponse) {
        if preview { result = .duplicate; return }
        lastChoice = outcome
        guard let invitation, let store = PracticeStore.shared else { result = .unavailable; return }
        result = store.answer(invitation.id, outcome)
        if result == .saved { onSaved?() }
    }
}

private struct WordButtons: View {
    let first, second: String
    let action: () -> Void
    let other: () -> Void
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack { buttons }.fixedSize(horizontal: true, vertical: false)
            VStack(alignment: .leading) { buttons }
        }.buttonStyle(.bordered)
    }
    @ViewBuilder private var buttons: some View {
        Button(first, action: action).frame(minHeight: 44)
        Button(second, action: other).frame(minHeight: 44)
    }
}
