import AppIntents
import SwiftUI
import WidgetKit
import AmbientKit

struct CheckPracticeIntent: AppIntent {
    static var title: LocalizedStringResource { "Check a Hanzi answer" }
    static var authenticationPolicy: IntentAuthenticationPolicy { .requiresLocalDeviceAuthentication }
    static var isDiscoverable: Bool { false }

    @Parameter(title: "Question") var question: String
    @Parameter(title: "Response") var response: String

    init() {}
    init(_ id: UUID, _ action: String) {
        question = id.uuidString
        response = action
    }

    func perform() async throws -> some IntentResult {
        guard let id = UUID(uuidString: question), let store = PracticeStore.shared else { return .result() }
        try store.update { ledger in
            guard ledger.active(id)?.source == .widget else { return }
            if response == "reveal" { ledger.revealWidget(id) }
            else if ledger.widgetRevealed == id, let outcome = PracticeResponse(rawValue: response),
                    outcome == .recalled || outcome == .unsure {
                ledger.answer(id, outcome)
            }
        }
        return .result()
    }
}

struct QuestionEntry: TimelineEntry {
    let date: Date
    var invitation: Invitation?
    var revealed = false
    var done = false
    var sample = false
}

struct PracticeTimeline: TimelineProvider {
    func placeholder(in context: Context) -> QuestionEntry { QuestionEntry(date: .now, sample: true) }

    func getSnapshot(in context: Context, completion: @escaping (QuestionEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : entries(at: .now)[0])
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<QuestionEntry>) -> Void) {
        let rows = entries(at: .now)
        completion(Timeline(entries: rows, policy: .atEnd))
    }

    private func entries(at now: Date) -> [QuestionEntry] {
        guard let ledger = try? PracticeStore.shared?.read(), ledger.widgetEnabled else {
            return [QuestionEntry(date: now)]
        }
        let items = ledger.invitations.filter { $0.source == .widget && $0.expiry > now }.sorted { $0.fire < $1.fire }
        var rows = [QuestionEntry]()
        for invitation in items {
            let start = max(now, invitation.fire)
            guard ledger.active(invitation.id, now: start) != nil else { continue }
            rows.append(QuestionEntry(date: start, invitation: invitation,
                revealed: ledger.widgetRevealed == invitation.id,
                done: ledger.receipts.contains { $0.id == invitation.id }))
        }
        if rows.first?.date != now { rows.insert(QuestionEntry(date: now), at: 0) }
        if let last = rows.last?.invitation { rows.append(QuestionEntry(date: last.expiry)) }
        return rows
    }
}

struct QuizWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: QuestionEntry

    var body: some View {
        Group {
            if family == .accessoryCircular {
                Image(systemName: "character.book.closed").accessibilityLabel("Practice Mandarin")
                    .widgetURL(URL(string: "hanzi://five"))
            } else if let item = entry.invitation, let quiz = item.quiz {
                practice(quiz, item: item)
                    .privacySensitive()
                    .widgetURL(URL(string: "hanzi://practice/\(item.id.uuidString)"))
            } else {
                VStack(alignment: .leading, spacing: 7) {
                    Label("Hanzi", systemImage: "character.book.closed").font(.headline)
                    Text(entry.sample ? "先別出站，在站裡等我。" : "One everyday question")
                        .font(.system(.title3, design: .serif))
                    Text(entry.sample ? "Where will you wait?" : "Set up in Hanzi")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .widgetURL(URL(string: "hanzi://settings"))
            }
        }.containerBackground(.background, for: .widget)
    }

    @ViewBuilder private func practice(_ quiz: PublicQuiz, item: Invitation) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if entry.revealed {
                Label(quiz.correct, systemImage: entry.done ? "checkmark.circle.fill" : "lightbulb")
                    .font(.headline).foregroundStyle(.primary)
                Text(quiz.why).font(.subheadline).minimumScaleFactor(0.8)
                if entry.done {
                    Text("Practice saved").font(.caption.bold()).foregroundStyle(.secondary)
                } else {
                    HStack {
                        Button(intent: CheckPracticeIntent(item.id, "recalled")) { Label("Knew it", systemImage: "checkmark") }
                        Button(intent: CheckPracticeIntent(item.id, "unsure")) { Label("Unsure", systemImage: "questionmark") }
                    }.buttonStyle(.bordered).font(.subheadline)
                }
            } else {
                Text(quiz.prompt(traditional: item.traditional))
                    .font(.system(.title3, design: .serif, weight: .medium)).minimumScaleFactor(0.8)
                Text(quiz.question).font(.subheadline)
                Button(intent: CheckPracticeIntent(item.id, "reveal")) {
                    Label("Show answer", systemImage: "eye")
                }.buttonStyle(.borderedProminent).font(.subheadline)
            }
        }.tint(Color(red: 0.05, green: 0.41, blue: 0.36))
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

@main
struct HanziWidgets: WidgetBundle {
    var body: some Widget {
        QuizWidget()
        if #available(iOS 18.0, *) { FiveMinuteControl() }
    }
}

@available(iOS 18.0, *)
struct FiveMinuteControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "town.vapor.hanzi.five") {
            ControlWidgetButton(action: OpenStudyIntent(.five)) {
                Label("Five minutes", systemImage: "character.book.closed")
            }
        }
        .displayName("Five minutes of Mandarin")
        .description("Open an everyday practice session in Hanzi.")
    }
}

struct QuizWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "town.vapor.hanzi.practice", provider: PracticeTimeline()) { entry in
            QuizWidgetView(entry: entry)
        }
        .configurationDisplayName("Everyday Mandarin")
        .description("Reveal a question on the Home Screen or start five minutes from the Lock Screen.")
        .supportedFamilies([.systemMedium, .accessoryCircular])
    }
}
