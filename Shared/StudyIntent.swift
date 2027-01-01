import AppIntents

/// These are the only destinations exposed to the system. No lesson IDs,
/// search strings, or items from the notebook enter an App Intent.
enum PublicActivity: String, AppEnum {
    case five, conversation, sign

    static var typeDisplayRepresentation: TypeDisplayRepresentation { "Practice" }
    static var caseDisplayRepresentations: [Self: DisplayRepresentation] {
        [.five: "Five minutes", .conversation: "One conversation", .sign: "Sign reader"]
    }
}

struct OpenStudyIntent: OpenIntent {
    static var title: LocalizedStringResource { "Open Hanzi practice" }
    static var authenticationPolicy: IntentAuthenticationPolicy { .requiresLocalDeviceAuthentication }
    @available(iOS 26, *)
    static var supportedModes: IntentModes { .foreground }

    @Parameter(title: "Activity") var target: PublicActivity

    init() {}
    init(_ activity: PublicActivity) { target = activity }

    @MainActor func perform() async throws -> some IntentResult {
        #if !HANZI_WIDGET
        switch target {
        case .five: EntryPoints.shared.destination = .immersion(5, 0, false)
        case .conversation: EntryPoints.shared.destination = .nextConversation
        case .sign: EntryPoints.shared.destination = .camera
        }
        #endif
        return .result()
    }
}

#if !HANZI_WIDGET
struct HanziShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: OpenStudyIntent(), phrases: [
            "Open \(\.$target) in \(.applicationName)",
            "Start \(\.$target) in \(.applicationName)",
            "Practice \(\.$target) with \(.applicationName)"
        ], shortTitle: "Open practice", systemImageName: "character.book.closed")
    }
}
#endif
