import SwiftUI
import UserNotifications
import AmbientKit

struct QuestionSettings: View {
    @Environment(ReaderModel.self) private var model
    @Environment(\.openURL) private var openURL
    @State private var draft = QuizOptions()
    @State private var widget = false
    @State private var preview = false
    @State private var selfCheck = false
    @State private var erase = false
    @State private var applying = false
    @State private var saved = false
    private var controller: AmbientController { model.ambient }

    var body: some View {
        Page {
            TopBar("Everyday practice") {}
        } content: {
            VStack(alignment: .leading, spacing: 10) {
                LabelLine("One question", tint: .jade)
                Text("A little Mandarin between stops").font(.book(27))
                Text("Press and hold a notification to answer without opening Hanzi. If it opens the app instead, the same question waits here.")
                Picker("Try a question", selection: $selfCheck) {
                    Text("Conversation").tag(false)
                    Text("Recall a word").tag(true)
                }.pickerStyle(.segmented)
                Button { preview = true } label: {
                    Label("Try a quiz", systemImage: "rectangle.expand.vertical")
                }.buttonStyle(ReadingAction(fill: .jade))
                    .accessibilityIdentifier("alerts.preview")
                    .walk("alerts.preview") { preview = true }
                Text("Preview answers aren’t saved. Live answers count as practice and leave review dates alone.")
                    .font(.footnote).foregroundStyle(Color.secondaryInk)
            }
            Rule()
            Toggle("Everyday questions on the Home Screen", isOn: $widget)
            if widget {
                Text("Add the Hanzi widget from the Home Screen. It offers due questions, even with alerts off. Unless you limit it to saved items, it can also show short public lessons. The Lock Screen shortcut opens five minutes of practice.")
                    .font(.footnote).foregroundStyle(Color.secondaryInk)
            }
            DisclosureGroup("Shortcuts and controls") {
                VStack(alignment: .leading, spacing: 8) {
                    Text("In Shortcuts, choose Hanzi and pick Five minutes, One conversation, or Sign reader. Try “Start one conversation in Hanzi.”")
                    if #available(iOS 18, *) {
                        Text("In Control Center, add Five minutes of Mandarin. The same control works with a supported Action button.")
                    }
                    Text("These shortcuts open everyday practice. They don’t play audio until you tap a speaker.")
                }.font(.subheadline).foregroundStyle(Color.secondaryInk).padding(.top, 8)
            }.tint(.jade)
            if !draft.enabled && !controller.options.enabled {
                Button {
                    draft.enabled = true
                    draft.week = true
                    draft.lessons = true
                    draft.savedOnly = false
                    draft.second = nil
                    draft.visibleText = false
                    draft.pausedUntil = nil
                } label: {
                    Label("Set up a week of questions", systemImage: "calendar.badge.plus")
                        .frame(minHeight: 44)
                }.foregroundStyle(Color.jade)
                Text("One quiet invitation each day, including short lessons when no reviews are due. Check the times before you save.")
                    .font(.footnote).foregroundStyle(Color.secondaryInk)
            }
            Toggle("Quiet notifications", isOn: $draft.enabled)
                .accessibilityIdentifier("alerts.enabled")
            if draft.enabled {
                schedule
            }
            if draft.enabled || widget || controller.options.details {
                Rule()
                Toggle("Traditional prompts", isOn: $draft.traditional)
                Toggle("Saved cards and terms only", isOn: $draft.savedOnly)
                Toggle("Keep response details for 30 days", isOn: $draft.details)
                Text("Everyday questions only. No health or family lessons, personal text, or photos appear here. This device keeps practice day counts for a year and short-lived identifiers and schedule data to prevent repeats. Turn off details to remove individual answers.")
                    .font(.footnote).foregroundStyle(Color.secondaryInk)
            }
            Button { apply() } label: {
                Text(draft.enabled && controller.status == .notDetermined ? "Allow notifications and save" : "Save settings")
            }
            .buttonStyle(ReadingAction(fill: .jade))
            .disabled(applying || (draft.enabled && (!draft.allowed(draft.first) || draft.weekdays.isEmpty || invalidSecond)))
            .accessibilityIdentifier("alerts.save")
            if saved { Text("Settings saved on this device.").foregroundStyle(Color.jade) }
            status.disabled(applying)
            Rule()
            Button("Clear everyday practice history", role: .destructive) { erase = true }
                .frame(minHeight: 44)
        }
        .onAppear { controller.load(model); draft = controller.options; widget = controller.widget }
        .onChange(of: draft) { saved = false }
        .onChange(of: widget) { saved = false }
        .alert("Clear everyday practice?", isPresented: $erase) {
            Button("Cancel", role: .cancel) {}
            Button("Clear", role: .destructive) { Task { await controller.reset(model) } }
        } message: {
            Text("Deletes local quiz details, counts, and rotation history. New questions may repeat. Your card reviews stay the same.")
        }
        .sheet(isPresented: $preview) {
            VStack {
                HStack {
                    Text("Preview").font(.book(22))
                    Spacer()
                    Tool("xmark", "Close", "preview.close") { preview = false }
                        .walk("preview.close") { preview = false }
                }.padding(.horizontal, 16).padding(.top, 10)
                if let quiz = selfCheck ? PublicQuiz.recall.first(where: { $0.traditional == "捷運" }) : PublicQuiz.all.first {
                    EverydayQuiz(quiz: quiz, traditional: draft.traditional, preview: true)
                }
            }.background(Color.paper).presentationDetents([.medium, .large])
        }
    }

    private var invalidSecond: Bool {
        !draft.week && draft.second.map { $0 < draft.first + 240 || !draft.allowed($0) } == true
    }

    @ViewBuilder private var schedule: some View {
        Toggle("Show quiz text in banners", isOn: $draft.visibleText)
        Text(draft.visibleText ? "The question may be visible to people nearby and on linked devices." :
             "Banners use a generic invitation. Expand to see an everyday question.")
            .font(.footnote).foregroundStyle(Color.secondaryInk)
        Toggle("Plan a week offline", isOn: $draft.week)
        Text(draft.week ? "Up to seven days, one question per day. Open Hanzi to refresh the next week." :
                "Plan three days at a time. No sound or badge. Delivery depends on iOS and Focus.")
            .font(.footnote).foregroundStyle(Color.secondaryInk)
        time("First question", minute: $draft.first)
        if !draft.week {
            Toggle("Second question", isOn: Binding(get: { draft.second != nil }, set: {
                draft.second = $0 ? min(1439, max(17 * 60 + 30, draft.first + 240)) : nil
            }))
            if draft.second != nil {
                time("Later question", minute: Binding(get: { draft.second ?? 0 }, set: { draft.second = $0 }))
            }
        }
        LabelLine("Days to include")
        WordFlow(gap: 7) {
            ForEach(1...7, id: \.self) { day in
                let on = draft.weekdays.contains(day)
                Button {
                    if on { draft.weekdays.remove(day) } else { draft.weekdays.insert(day) }
                } label: {
                    Text(Calendar.current.shortWeekdaySymbols[day - 1]).font(.subheadline.weight(.medium))
                        .frame(minWidth: 46, minHeight: 44).foregroundStyle(on ? Color.paper : Color.ink)
                        .background(on ? Color.jade : Color.wash, in: RoundedRectangle(cornerRadius: 10))
                }.buttonStyle(.plain).accessibilityLabel(Calendar.current.weekdaySymbols[day - 1])
                    .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        time("Quiet hours begin", minute: $draft.quietStart)
        time("Quiet hours end", minute: $draft.quietEnd)
        if invalidSecond || !draft.allowed(draft.first) || draft.weekdays.isEmpty {
            Text("Pick at least one day. Keep times outside quiet hours and at least four hours apart.")
                .font(.footnote).foregroundStyle(Color.vermilion)
        }
        if !draft.savedOnly {
            Toggle("Add short lessons on empty days", isOn: $draft.lessons)
        }
        Toggle("Stop after 30 minutes of everyday sessions today", isOn: $draft.skipAfterStudy)
        Text("First come familiar reading cards and everyday words due by that time. Only approved prompts qualify. New cards and learning steps stay in the app. Ignore or skip any question without a penalty.")
            .font(.footnote).foregroundStyle(Color.secondaryInk)
    }

    @ViewBuilder private var status: some View {
        if let message = controller.notice { Text(message).foregroundStyle(Color.vermilion) }
        if controller.status == .denied {
            Text("Notifications are off in iOS. You can still use the widget or practice here.")
            Button("Open iOS settings") {
                if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
            }.foregroundStyle(Color.jade)
        }
        if controller.options.enabled {
            if let until = controller.options.pausedUntil, until > Date() {
                Text("Paused until \(until.formatted(date: .abbreviated, time: .shortened))")
                Button("Resume questions") { revise { $0.pausedUntil = nil } }
            } else {
                if let last = controller.scheduled.last {
                    Text("\(controller.scheduled.count) scheduled through \(last.formatted(date: .abbreviated, time: .shortened)).")
                } else { Text("No eligible questions scheduled. Try a short lesson on empty days.") }
                WordFlow(gap: 14) {
                    Button("Skip today") {
                        revise { $0.pausedUntil = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: .now)) }
                    }
                    Button("Pause a week") {
                        revise { $0.pausedUntil = Calendar.current.date(byAdding: .day, value: 7, to: .now) }
                    }
                }.foregroundStyle(Color.jade).buttonStyle(.bordered)
            }
            Button("Turn off") { revise { $0.enabled = false; $0.pausedUntil = nil } }
                .frame(minHeight: 44).foregroundStyle(Color.jade)
        }
    }

    private func time(_ title: String, minute: Binding<Int>) -> some View {
        DatePicker(title, selection: Binding(get: {
            Calendar.current.date(bySettingHour: minute.wrappedValue / 60, minute: minute.wrappedValue % 60,
                                  second: 0, of: Date()) ?? .now
        }, set: { value in
            minute.wrappedValue = Calendar.current.component(.hour, from: value) * 60 + Calendar.current.component(.minute, from: value)
        }), displayedComponents: .hourAndMinute)
    }

    private func revise(_ update: (inout QuizOptions) -> Void) {
        guard !applying else { return }
        // A pause must never opt into an unsaved banner, log or widget.
        var saved = controller.options
        update(&saved)
        draft = saved
        widget = controller.widget
        apply(askPermission: false)
    }

    private func apply(askPermission: Bool = true) {
        guard !applying else { return }
        let draft = self.draft, widget = self.widget
        applying = true
        Task {
            if askPermission && draft.enabled && controller.status == .notDetermined {
                await controller.authorize(model, proposed: draft, widget: widget)
            } else {
                await controller.change(model, to: draft, widget: widget)
            }
            self.draft = controller.options
            self.widget = controller.widget
            saved = controller.notice == nil
            applying = false
        }
    }
}
