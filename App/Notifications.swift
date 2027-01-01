import SwiftUI
import UserNotifications
import WidgetKit
import AmbientKit
import HanziKit

@MainActor @Observable final class EntryPoints {
    static let shared = EntryPoints()
    var destination: Destination?

    func receive(_ url: URL) {
        guard url.scheme == "hanzi" else { return }
        switch url.host {
        case "practice":
            if let id = UUID(uuidString: url.lastPathComponent) { destination = .question(id) }
        case "settings": destination = .notificationOptions
        case "five": destination = .immersion(5, 0, false)
        case "talk": destination = .nextConversation
        case "sign": destination = .camera
        default: break
        }
    }
}

final class NotificationDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.setNotificationCategories([UNNotificationCategory(
            identifier: Invitation.category, actions: [], intentIdentifiers: [],
            hiddenPreviewsBodyPlaceholder: "A short Mandarin question", options: [])])
        return true
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            didReceive response: UNNotificationResponse) async {
        guard response.actionIdentifier == UNNotificationDefaultActionIdentifier,
              let id = Invitation.id(from: response.notification.request.identifier) else { return }
        await MainActor.run { EntryPoints.shared.destination = .question(id) }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        // Never interrupt a session that's already in progress.
        []
    }
}

@MainActor @Observable final class AmbientController {
    var options = QuizOptions()
    var widget = false
    var status: UNAuthorizationStatus = .notDetermined
    var scheduled = [Date]()
    var days: [String: Int] = [:]
    var practices = 0
    var lastMiss: PublicQuiz?
    var notice: String?
    var busy = false
    private var pending = false
    private var initialized = false
    @ObservationIgnored private let center = UNUserNotificationCenter.current()

    private func storage(_ model: ReaderModel) -> PracticeStore? {
        ReaderModel.rehearsal ? PracticeStore(directory: model.studyFolder.appendingPathComponent("Example"))
                              : PracticeStore.shared
    }

    func load(_ model: ReaderModel) {
        guard let database = storage(model) else { return }
        do {
            let ledger = try database.read()
            if !initialized {
                if !ReaderModel.rehearsal, let data = UserDefaults.standard.data(forKey: "practice.options"),
                   let saved = try? JSONDecoder().decode(QuizOptions.self, from: data) {
                    options = saved
                    widget = UserDefaults.standard.bool(forKey: "practice.widget")
                } else {
                    options = ledger.options
                    widget = ledger.widgetEnabled
                }
                initialized = true
            }
            days = ledger.totals
            practices = ledger.practiced(on: .now)
            lastMiss = options.details ? ledger.lastChallenge : nil
        } catch { notice = "Practice storage is unavailable. Try again after unlocking." }
    }

    func authorize(_ model: ReaderModel, proposed: QuizOptions, widget: Bool) async {
        guard !ReaderModel.rehearsal else { return }
        do {
            let accepted = try await center.requestAuthorization(options: [.alert])
            var settings = proposed
            settings.enabled = accepted
            await change(model, to: settings, widget: widget)
        } catch { notice = "Hanzi couldn’t request alerts. Practice here or use the widget." }
    }

    func change(_ model: ReaderModel, to proposed: QuizOptions, widget: Bool) async {
        options = proposed
        self.widget = widget
        initialized = true
        if !ReaderModel.rehearsal {
            UserDefaults.standard.set(try? JSONEncoder().encode(options), forKey: "practice.options")
            UserDefaults.standard.set(widget, forKey: "practice.widget")
        }
        await reconcile(model)
    }

    func reset(_ model: ReaderModel) async {
        guard let database = storage(model) else { return }
        do {
            try database.update { $0.clearPractice() }
            await reconcile(model)
        } catch { notice = "Practice history couldn’t be cleared." }
    }

    func finished(_ model: ReaderModel) async {
        guard let database = storage(model) else { return }
        do {
            try database.update { $0.finishedSession(at: .now) }
            await reconcile(model)
        } catch { notice = "Couldn’t pause today’s questions." }
    }

    /// Serialize changes across permission prompts, sync, timezone changes
    /// and rapid edits. A newer request is always run after an in-flight pass.
    func reconcile(_ model: ReaderModel) async {
        if busy { pending = true; return }
        busy = true
        defer { busy = false }
        repeat {
            pending = false
            await apply(model)
        } while pending
    }

    private func apply(_ model: ReaderModel) async {
        notice = nil
        load(model)
        guard !ReaderModel.rehearsal else { return }
        status = await center.notificationSettings().authorizationStatus
        guard initialized, let database = storage(model) else {
            notice = "Practice storage is unavailable. Try again after unlocking."
            await remove(except: [], delivered: [])
            return
        }
        var settings = options
        settings.enabled = options.enabled && [.authorized, .provisional, .ephemeral].contains(status)
        if !settings.enabled, !widget, let previous = try? database.read(),
           previous.options == settings, !previous.widgetEnabled, previous.invitations.isEmpty,
           previous.receipts.isEmpty, previous.totals.isEmpty {
            scheduled = []
            // A terminated process could have committed an opt-out but
            // failed to remove the OS requests. Finish that on next launch.
            await remove(except: [], delivered: [])
            return
        }
        let library = model.library
        let course = model.course.everyday
        let reserved: Set<String> = model.local.progress.pilot == nil ? [] : ReadingRoom.reservedQuizRotations
        let due = (model.notebook.ambientReadings(in: library, savedOnly: settings.savedOnly)
            + course.ambientWords(savedOnly: settings.savedOnly)).filter { card in
                guard let quiz = PublicQuiz.byTarget[card.target]?.first else { return false }
                return !reserved.contains(quiz.rotation)
            }
        let familiar = course.practicing.compactMap { PublicQuiz.byTarget[$0]?.first?.rotation }
        let excluded = Set(model.notebook.practicing(.read).keys)
            .union(familiar).union(reserved).intersection(PublicQuiz.all.map(\.target))
        let now = Date()
        do {
            let (slots, ledger, widgetChanged) = try database.update { state in
                let old = state.invitations.filter { $0.source == .widget }
                let enabled = state.widgetEnabled
                let next = state.reconcile(settings, due: due, edition: library.edition, widget: widget,
                                           excluding: excluded, now: now)
                return (next, state, old != state.invitations.filter { $0.source == .widget } || enabled != widget)
            }
            if widgetChanged { WidgetCenter.shared.reloadTimelines(ofKind: "town.vapor.hanzi.practice") }
            let valid = Set(slots.map(\.identifier))
            let current = Set(ledger.invitations.filter { $0.source == .alert }.map(\.identifier))
            await remove(except: valid, delivered: current)
            let existing = Set(await center.pendingNotificationRequests().map(\.identifier))
            for slot in slots where !existing.contains(slot.identifier) {
                guard let quiz = slot.quiz, slot.fire > .now else { continue }
                let content = UNMutableNotificationContent()
                content.categoryIdentifier = Invitation.category
                content.title = settings.visibleText ? quiz.prompt(traditional: slot.traditional) : "One Mandarin question"
                content.body = settings.visibleText ? quiz.question : "Press and hold to practice here."
                content.interruptionLevel = .active
                var date = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: slot.fire)
                date.timeZone = Calendar.current.timeZone
                date.calendar = Calendar.current
                let trigger = UNCalendarNotificationTrigger(dateMatching: date, repeats: false)
                do {
                    try await center.add(UNNotificationRequest(identifier: slot.identifier, content: content, trigger: trigger))
                } catch { notice = "Some questions couldn’t be scheduled. Check notification settings." }
            }
            let confirmed = Set(await center.pendingNotificationRequests().map(\.identifier))
            scheduled = slots.filter { confirmed.contains($0.identifier) }.map(\.fire)
            if scheduled.count < slots.count { notice = "Some requests weren’t confirmed by iOS. Try again later." }
            load(model)
        } catch {
            notice = "Couldn’t update practice. Your notebook is unchanged."
            scheduled = []
            await remove(except: [], delivered: [])
        }
    }

    private func remove(except valid: Set<String>, delivered current: Set<String>) async {
        let old = await center.pendingNotificationRequests().map(\.identifier).filter {
            $0.hasPrefix(Invitation.prefix) && !valid.contains($0)
        }
        if !old.isEmpty { center.removePendingNotificationRequests(withIdentifiers: old) }
        let stale = await center.deliveredNotifications().map(\.request.identifier).filter {
            $0.hasPrefix(Invitation.prefix) && !current.contains($0)
        }
        if !stale.isEmpty { center.removeDeliveredNotifications(withIdentifiers: stale) }
    }
}

struct OpenQuestion: View {
    @Environment(ReaderModel.self) private var model
    let id: UUID
    @State private var state: PracticeLedger?
    var body: some View {
        VStack(spacing: 0) {
            TopBar("Everyday Mandarin") {}
            if let state, let invitation = state.active(id), let quiz = invitation.quiz {
                EverydayQuiz(quiz: quiz, traditional: invitation.traditional, invitation: invitation,
                             prior: state.receipts.first { $0.id == id }) {
                    model.ambient.load(model)
                    if invitation.source == .widget {
                        WidgetCenter.shared.reloadTimelines(ofKind: "town.vapor.hanzi.practice")
                    }
                }
            } else {
                ContentUnavailableView("Question unavailable", systemImage: "clock",
                                       description: Text("Open a new question in Everyday practice. Your review dates are unchanged."))
                Button("Everyday practice") { model.route.append(.notificationOptions) }
                    .buttonStyle(ReadingAction()).padding()
            }
        }.background(Color.paper).navigationBarBackButtonHidden()
            .onAppear { state = try? PracticeStore.shared?.read() }
    }
}
