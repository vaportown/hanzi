import SwiftUI
import HanziKit

/// Preferences for flashcards, kept on this device. Views that show them also
/// declare matching `@AppStorage` keys so they refresh after a change.
struct CardPreferences {
    var newPerDay = 8
    var listening = true
    var writing = false
    var words = true
    var everyday = true
    var speak = true
    var savedFirst = true
    var topic = -1

    static var current: CardPreferences {
        let defaults = UserDefaults.standard
        var value = CardPreferences()
        if let n = defaults.object(forKey: "cards.new") as? Int { value.newPerDay = n }
        if let b = defaults.object(forKey: "cards.listen") as? Bool { value.listening = b }
        if let b = defaults.object(forKey: "cards.write") as? Bool { value.writing = b }
        if let b = defaults.object(forKey: "cards.words") as? Bool { value.words = b }
        if let b = defaults.object(forKey: "cards.everyday") as? Bool { value.everyday = b }
        if let b = defaults.object(forKey: "cards.speak") as? Bool { value.speak = b }
        if let b = defaults.object(forKey: "cards.savedFirst") as? Bool { value.savedFirst = b }
        if let n = defaults.object(forKey: "cards.topic") as? Int { value.topic = n }
        return value
    }

    func options(source: DeckOptions.Source = .walk, writingOnly: Bool = false) -> DeckOptions {
        var skills: Set<Skill> = writingOnly ? [.write] : [.read]
        if !writingOnly && listening { skills.insert(.listen) }
        if !writingOnly && writing { skills.insert(.write) }
        let focus = ReadingRoom.starters(for: topic).flatMap { [$0.focus, $0.related].compactMap { $0 } }
        return DeckOptions(newPerDay: newPerDay, skills: skills, words: words, source: source,
                           prioritizeSaved: savedFirst, startingWords: focus, everyday: everyday)
    }
}

enum StudyKind: String, Hashable {
    case daily, saved, writing, extra, extraWriting, extraSaved

    var savedOnly: Bool { self == .saved || self == .extraSaved }
    var writingOnly: Bool { self == .writing || self == .extraWriting }
    var bonus: Bool { self == .extra || self == .extraWriting || self == .extraSaved }

    var title: String {
        switch self {
        case .daily, .extra: "Today’s cards"
        case .saved, .extraSaved: "Saved cards"
        case .writing, .extraWriting: "Writing"
        }
    }
}

struct CardsScreen: View {
    @Environment(ReaderModel.self) private var model
    @State private var settings = false
    @State private var hints = false
    @AppStorage("cards.new") private var newPerDay = 8
    @AppStorage("cards.listen") private var listening = true
    @AppStorage("cards.write") private var writing = false
    @AppStorage("cards.words") private var words = true
    @AppStorage("cards.everyday") private var everyday = true
    @AppStorage("cards.savedFirst") private var savedFirst = true
    @AppStorage("cards.topic") private var topic = -1
    @AppStorage("cards.minutes") private var minutes = 0
    private var preferences: CardPreferences {
        CardPreferences(newPerDay: newPerDay, listening: listening, writing: writing, words: words, everyday: everyday, savedFirst: savedFirst, topic: topic)
    }

    var body: some View {
        Page {
            TopBar("Cards", root: true) {
                SearchTool()
                Tool("paintpalette", "Hints and touch", "cards.hints") { hints = true }
                Tool("slider.horizontal.3", "Card settings", "cards.settings") { settings = true }
            }
        } content: {
            TimelineView(.periodic(from: .now, by: 60)) { clock in
                let book = model.notebook
                let library = model.library
                let daily = Deck.queue(book, in: library, options: preferences.options(), at: clock.date)
                let fresh = daily.filter(\.isNew).count
                let more = daily.isEmpty ? Deck.fresh(book, in: library, options: preferences.options(), at: clock.date, extra: 5) : []
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 12) {
                        WordFlow(gap: 12, lineGap: 3) {
                            LabelLine("Today", tint: .jade)
                            if ReadingRoom.topics.indices.contains(topic) {
                                Text(ReadingRoom.topics[topic]).font(.footnote.weight(.medium)).foregroundStyle(Color.jade)
                            }
                            if minutes > 0 {
                                Label("\(minutes) min", systemImage: "timer").font(.footnote).foregroundStyle(Color.secondaryInk)
                            }
                        }
                        if daily.isEmpty {
                            Text("All caught up").font(.book(30))
                            Text(upcoming(book, now: clock.date)).foregroundStyle(Color.secondaryInk)
                        } else {
                            WordFlow(gap: 24, lineGap: 12) {
                                count(daily.count - fresh, "to review")
                                count(fresh, "new")
                            }
                            breakdown(daily)
                        }
                        if !daily.isEmpty {
                            Button { model.route.append(.study(.daily)) } label: {
                                Label("Start", systemImage: "rectangle.on.rectangle.angled")
                            }
                            .buttonStyle(ReadingAction(fill: .jade))
                            .accessibilityIdentifier("cards.start")
                        } else if !more.isEmpty {
                            Button { model.route.append(.study(.extra)) } label: {
                                Label("Learn \(more.count) more", systemImage: "plus")
                            }.buttonStyle(ReadingAction(fill: .jade)).accessibilityIdentifier("cards.more")
                        }
                    }
                    .padding(18).background(Color.slip, in: RoundedRectangle(cornerRadius: 16))

                    if model.ambient.practices > 0 {
                        Label(model.ambient.practices == 1 ? "1 everyday answer today" : "\(model.ambient.practices) everyday answers today", systemImage: "checkmark.circle")
                            .font(.subheadline).foregroundStyle(Color.jade)
                    }
                    StudyLink(title: "Taiwan", detail: "Practice both scripts in a 5, 30, or 60 minute conversation session.",
                              symbol: "tram", id: "cards.taiwan") { model.route.append(.taiwan) }
                    StudyLink(title: "Phrasebooks", detail: "Practice short replies for meals, directions, shopping, and a wedding in Harbin.",
                              symbol: "books.vertical", id: "cards.phrases") { model.route.append(.phrasebooks) }
                    ReadingTeaser(now: clock.date)
                    shortcut("Everyday practice", detail: "Try a quiz, set quiet times, or add a widget.",
                             icon: "bell", key: "cards.ambient") { model.route.append(.notificationOptions) }

                    LabelLine("Practice another way")
                    let savedOptions = preferences.options(source: .saved)
                    let saved = Deck.queue(book, in: library, options: savedOptions, at: clock.date)
                    let bonusSaved = saved.isEmpty && !book.saved.isEmpty
                        ? Deck.fresh(book, in: library, options: savedOptions, at: clock.date, extra: 5) : []
                    if !saved.isEmpty || !bonusSaved.isEmpty {
                        shortcut("Saved cards", detail: saved.isEmpty
                                 ? "Study \(bonusSaved.count) beyond today’s limit."
                                 : "\(saved.count) from your bookmarks.",
                                 icon: "bookmark", key: "cards.saved") {
                            model.route.append(.study(saved.isEmpty ? .extraSaved : .saved))
                        }
                        Rule()
                    }
                    let writeOptions = preferences.options(writingOnly: true)
                    let writing = Deck.queue(book, in: library, options: writeOptions, at: clock.date)
                    let bonusWriting = writing.isEmpty
                        ? Deck.fresh(book, in: library, options: writeOptions, at: clock.date, extra: 5) : []
                    if !writing.isEmpty || !bonusWriting.isEmpty {
                        shortcut("Write from memory", detail: writing.isEmpty
                                 ? "Write \(bonusWriting.count) beyond today’s limit."
                                 : "\(writing.count) ready. Draw with a finger or Apple Pencil.",
                                 icon: "pencil.and.scribble", key: "cards.writing") {
                            model.route.append(.study(writing.isEmpty ? .extraWriting : .writing))
                        }
                        Rule()
                    }
                    shortcut("Read a sign", detail: "Use a picture, a photo, or pasted text.",
                             icon: "text.viewfinder", key: "cards.scan") { model.route.append(.camera) }
                    Rule()
                    shortcut("Hints & touch", detail: "Choose the order, lettering, and haptics.",
                             icon: "paintpalette", key: "cards.layers") { hints = true }
                    Rule()
                    practiceTotals(book)
                }
            }
        }
        .sheet(isPresented: $settings) { CardSettings() }
        .sheet(isPresented: $hints) { HintSettings() }
    }

    private func count(_ value: Int, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("\(value)").font(.book(40)).monospacedDigit()
            Text(label).font(.subheadline).foregroundStyle(Color.secondaryInk)
        }
    }

    @ViewBuilder private func breakdown(_ queue: [Flashcard]) -> some View {
        let skills = Skill.allCases.compactMap { skill -> String? in
            let n = queue.filter { $0.skill == skill }.count
            return n == 0 ? nil : "\(n) \(skill.title.lowercased())"
        }
        if skills.count > 1 {
            Text(skills.joined(separator: " · ")).font(.footnote).foregroundStyle(Color.secondaryInk)
        }
    }

    private func upcoming(_ book: Notebook, now: Date) -> String {
        let options = preferences.options()
        let next = options.skills.flatMap { skill in
            book.practicing(skill).compactMap { key, date in
                date > now && options.includes(key, saved: book.saved) ? date : nil
            }
        }.min()
        guard let next else { return "Choose a topic, save a word, or adjust your deck in Card settings." }
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .full
        return "The next card returns " + formatter.localizedString(for: next, relativeTo: now) + "."
    }

    private func shortcut(_ title: String, detail: String, icon: String, key: String,
                          action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: icon).font(.title3).frame(width: 30)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.book(20))
                    Text(detail).font(.footnote).foregroundStyle(Color.secondaryInk)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right").font(.caption.weight(.semibold))
            }
            .foregroundStyle(Color.ink)
            .frame(minHeight: 56).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityIdentifier(key)
    }

    private func practiceTotals(_ book: Notebook) -> some View {
        HStack(spacing: 0) {
            ForEach(Skill.allCases, id: \.self) { skill in
                VStack(spacing: 2) {
                    Text("\(book.practicing(skill).count)").font(.book(24)).monospacedDigit()
                    Text(skill.title).font(.caption).foregroundStyle(Color.secondaryInk)
                }.frame(maxWidth: .infinity)
            }
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Skill.allCases.map { "\(book.practicing($0).count) in \($0.title.lowercased()) practice" }
            .joined(separator: ", "))
    }
}

struct CardSettings: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("cards.new") private var newPerDay = 8
    @AppStorage("cards.listen") private var listening = true
    @AppStorage("cards.write") private var writing = false
    @AppStorage("cards.words") private var words = true
    @AppStorage("cards.everyday") private var everyday = true
    @AppStorage("cards.savedFirst") private var savedFirst = true
    @AppStorage("cards.topic") private var topic = -1
    @AppStorage("cards.minutes") private var minutes = 0
    @AppStorage("cards.speak") private var speak = true
    @State private var hints = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("New cards a day", selection: $newPerDay) {
                        ForEach([0, 3, 5, 8, 12, 20], id: \.self) { Text("\($0)").tag($0) }
                    }
                    Toggle("Everyday basics", isOn: $everyday)
                        .accessibilityIdentifier("cards.everyday")
                    Picker("Start with", selection: $topic) {
                        Text(everyday ? "Everyday basics" : "The walk").tag(-1)
                        ForEach(ReadingRoom.topics.indices, id: \.self) { i in
                            Text(ReadingRoom.topics[i]).tag(i)
                        }
                    }
                    Picker("Time to pause", selection: $minutes) {
                        Text("No reminder").tag(0)
                        ForEach([3, 5, 10, 15, 20], id: \.self) { n in Text("\(n) min").tag(n) }
                    }
                    Toggle(everyday ? "Introduce words and phrases" : "Add words after their characters", isOn: $words)
                    Toggle("Prioritize bookmarks", isOn: $savedFirst)
                } footer: {
                    Text(everyday
                        ? "Practice \(Deck.everyday.count) everyday cards, your bookmarks, and your chosen topic. Other cards keep their dates. Turn off Everyday basics to include the full walk."
                        : "Add words once you know their characters. Turn on Everyday basics for short, useful expressions from day one.")
                    Text("Due reviews come first. Reading, listening, and writing share one daily allowance.")
                }
                Section {
                    Toggle("Listening cards", isOn: $listening)
                    Toggle("Writing cards every day", isOn: $writing)
                } header: {
                    Text("Ways of knowing")
                } footer: {
                    Text("Listening and writing follow the first reading steps. You can also choose Write from memory once a character is ready.")
                }
                Section {
                    Toggle("Say the answer when a card turns", isOn: $speak)
                    Button("Hints, lettering, and touch") { hints = true }
                } footer: {
                    Text("Hints never grade your cards. Choose a rating only after you turn a card.")
                }
            }
            .tint(.jade)
            .sheet(isPresented: $hints) { HintSettings() }
            .navigationTitle("Cards")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}

struct StudyScreen: View {
    let kind: StudyKind
    @Environment(ReaderModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var width
    @State private var queue = [Flashcard]()
    @State private var index = 0
    @State private var flipped = false
    @State private var started = false
    @State private var finished = 0
    @State private var attempt: Handwriting?
    @State private var lines = [[CGPoint]]()
    @State private var visited = Set<String>()
    @State private var help = Set<Clue>()
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduced
    @AppStorage("cards.mixType") private var mix = false
    @State private var face = PrintFace.sign
    @State private var tick = 0
    @State private var bonus = Set<String>()
    @State private var turn: StudyPrompt?
    @State private var form = FormTurn(text: "", preview: false)
    @State private var otherForm = false
    @State private var previews = 0
    @AppStorage("cards.minutes") private var minutes = 0
    private let preferences = CardPreferences.current

    private var options: DeckOptions {
        preferences.options(source: kind.savedOnly ? .saved : .walk, writingOnly: kind.writingOnly)
    }

    private var extra: [Flashcard] {
        Deck.fresh(model.notebook, in: model.library, options: options, extra: 5)
    }

    private var progress: String {
        let count = resting.filter { !visited.contains($0.id) }.count
        let repeats = resting.count - count
        if repeats == 0 { return "\(count) left" }
        if count == 0 { return "\(repeats) \(repeats == 1 ? "repeat" : "repeats")" }
        return "\(count) left · \(repeats) \(repeats == 1 ? "repeat" : "repeats")"
    }

    var body: some View {
        VStack(spacing: 0) {
            TopBar(kind.title) {
                if index < queue.count {
                    Text(progress).lineLimit(2).minimumScaleFactor(0.7)
                        .font(.subheadline.monospacedDigit()).foregroundStyle(Color.secondaryInk)
                        .padding(.trailing, 8).accessibilityIdentifier("study.progress")
                    if flipped, let turn, turn.card == queue[index] {
                        SaveTool(text: turn.card.text, source: turn.source, identifier: "card.save")
                    }
                }
            }
            if tick >= 0, index < queue.count, !waiting(queue[index]),
               let turn, turn.card == queue[index], let item = model.library.items[turn.card.text] {
                let card = turn.card
                ScrollView {
                    let regular = width == .regular
                    let layout = regular ? AnyLayout(HStackLayout(alignment: .top, spacing: 28))
                        : AnyLayout(VStackLayout(spacing: 22))
                    layout {
                        CardFront(turn: turn, item: item, flipped: flipped, lines: $lines, attempt: attempt,
                                  face: face, help: $help, form: $form, otherForm: $otherForm)
                            .frame(maxWidth: regular ? 460 : .infinity)
                        if flipped {
                            CardBack(turn: turn, item: item, printed: form.text)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .transition(.opacity)
                        }
                    }
                    .padding(.horizontal, 22).padding(.vertical, 12)
                    .frame(maxWidth: regular ? 1100 : .infinity)
                    .frame(maxWidth: .infinity)
                }
                .scrollIndicators(.hidden)
                #if DEBUG && targetEnvironment(simulator)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { bounds in
                    if Walk.running { Walk.cardViewport = bounds }
                }
                #endif
                .modifier(FollowHints())
                .id(card.id + String(finished) + (flipped ? ".answer" : ".prompt"))
                controls(card)
            } else {
                summary
            }
        }
        .background(Color.paper.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .navigationBarBackButtonHidden(true)
        .onAppear {
            guard !started else { return }
            started = true
            queue = kind.bonus ? extra : Deck.queue(model.notebook, in: model.library, options: options)
            if kind.bonus { bonus = Set(queue.map(\.id)) }
            prompt()
        }
        .onDisappear { model.stopSpeaking() }
        .onChange(of: model.notebook.marks.count) { reconcile() }
        .modifier(StudyPause(minutes: minutes, inProgress: index < queue.count))
        .tactile(.impact(weight: .light, intensity: 0.6), trigger: flipped) { _, turned in turned }
        .tactile(.selection, trigger: finished)
        #if DEBUG && targetEnvironment(simulator)
        .onChange(of: queue, initial: true) { _, next in Walk.study = Array(next.dropFirst(index)) }
        .onChange(of: attempt) { _, next in Walk.written = next }
        .walk("card.flip") { flip() }
        .walk("card.good") { rate(.good) }
        .walk("card.sample") {
            if index < queue.count, let brush = model.library.writingModel(form.text) {
                lines = brush.sketch(in: WritingGrid.square)
            }
        }
        #endif
    }

    private func prompt() {
        guard index < queue.count, !waiting(queue[index]) else { turn = nil; return }
        let card = queue[index]
        let next = StudyPrompt(card, in: model.library, notebook: model.notebook)
        turn = next
        otherForm = false
        let traditional = next.traditional
        if card.skill == .read && model.library.supportsForms {
            form = model.formPractice.face(card.text, traditional: traditional, order: model.order,
                                           hasPriorGrade: next.lastReview != nil)
        } else if card.skill == .write, model.library.supportsForms, model.preferences.writeTraditional,
                  traditional != card.text, model.library.writingModel(traditional) != nil {
            form = FormTurn(text: traditional, preview: true)
        } else {
            form = FormTurn(text: card.skill == .listen && model.order.traditional ? traditional : card.text,
                            preview: false)
        }
        face = PrintFace.choose(card.text, in: model.notebook, mix: mix)
        if card.skill == .listen {
            model.say(next.context?.spoken ?? model.library.listeningPrompt(for: card.text).spoken)
        }
    }

    private func reconcile() {
        guard index < queue.count else { return }
        let current = queue[index]
        let updated = Deck.remaining(resting, notebook: model.notebook, options: options, extra: bonus)
        let revised = model.notebook.lastReview(of: current.text, skill: current.skill)
        let changed = updated.first != current || turn?.card != current || revised != turn?.lastReview
        if updated != resting { queue = Array(queue.prefix(index)) + updated }
        if changed {
            model.stopSpeaking()
            help.removeAll()
            flipped = false
            lines = []
            attempt = nil
            advance()
        }
    }

    private func mayStudy(_ card: Flashcard) -> Bool {
        guard let turn, turn.card == card,
              options.includes(card.text, saved: model.notebook.saved) else { return false }
        let last = model.notebook.lastReview(of: card.text, skill: card.skill)
        return last == turn.lastReview && !waiting(card) && (!card.isNew || last == nil)
    }

    private func flip() {
        guard index < queue.count, !flipped else { return }
        guard mayStudy(queue[index]) else { reconcile(); return }
        let card = queue[index]
        if card.skill == .write, let brush = model.library.writingModel(form.text) {
            attempt = brush.compare(lines, in: WritingGrid.square)
        }
        withAnimation(reduced ? nil : .easeOut(duration: 0.18)) { flipped = true }
        if preferences.speak && card.skill != .listen {
            model.say(turn?.context?.spoken ?? card.text)
        }
        if !model.notebook.seen.contains(card.text) { model.record(Mark(card.text, "reveal")) }
    }

    private func rate(_ choice: Recall) {
        guard index < queue.count, flipped else { return }
        let card = queue[index]
        guard mayStudy(card) else { reconcile(); return }
        guard !form.preview, !otherForm else { return }
        guard model.record(Mark(card.text, card.skill.action, value: choice.rawValue)) else { return }
        if card.skill == .read, model.library.supportsForms {
            model.rememberForm(card.text, shown: form.text, result: choice, assisted: !help.isEmpty)
        }
        // Learning steps return within the session, a few cards later.
        if let due = model.notebook.nextReview(of: card.text, skill: card.skill),
           due < Date.now.addingTimeInterval(20 * 60) {
            queue.append(Flashcard(card.text, card.skill))
        }
        finishTurn(card)
    }

    private func deferForm(_ card: Flashcard) {
        guard flipped, (form.preview || otherForm), index < queue.count, queue[index] == card else { return }
        if card.skill == .read {
            model.rememberForm(card.text, shown: form.text, result: nil, assisted: true)
        }
        previews += 1
        finishTurn(card)
    }

    private func finishTurn(_ card: Flashcard) {
        model.stopSpeaking()
        visited.insert(card.id)
        help.removeAll()
        finished += 1
        index += 1
        flipped = false
        attempt = nil
        lines = []
        advance()
    }

    /// A card back from a learning step waits until it is due, so the
    /// 1 and 10 minute steps keep their spacing.
    private func waiting(_ card: Flashcard, at now: Date = .now) -> Bool {
        guard let due = model.notebook.nextReview(of: card.text, skill: card.skill) else { return false }
        return due > now
    }

    private func advance() {
        let now = Date.now
        if index < queue.count, waiting(queue[index], at: now),
           let ready = queue[index...].firstIndex(where: { !waiting($0, at: now) }) {
            queue.insert(queue.remove(at: ready), at: index)
        }
        prompt()
    }

    private var resting: [Flashcard] { index < queue.count ? Array(queue[index...]) : [] }

    @ViewBuilder private func controls(_ card: Flashcard) -> some View {
        VStack(spacing: 8) {
            if flipped && (form.preview || otherForm) {
                Text("Practice only. This review stays due.").font(.footnote).foregroundStyle(Color.secondaryInk)
                Button("Continue without grading") { deferForm(card) }
                    .buttonStyle(ReadingAction(fill: .jade)).accessibilityIdentifier("card.defer")
            } else if flipped {
                let preview = model.notebook.preview(card.text, now: .now, skill: card.skill)
                Text(card.skill == .write ? "How well did you write it?" : help.isEmpty ? "How easily did you know it?" : "Recall before hints")
                    .font(.footnote).foregroundStyle(Color.secondaryInk)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6),
                                         count: typeSize >= .xxLarge ? 2 : 4), spacing: 6) {
                    ForEach(Recall.allCases, id: \.self) { choice in
                        let suggested = attempt?.suggestion == choice
                        Button { rate(choice) } label: {
                            VStack(spacing: 3) {
                                Text(choice.title).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.62)
                                if let date = preview[choice] {
                                    Text(Self.interval(until: date)).font(.caption2).lineLimit(1).minimumScaleFactor(0.7)
                                }
                            }
                            .frame(maxWidth: .infinity, minHeight: 56)
                            .foregroundStyle(choice == .again ? Color.vermilion : Color.jade)
                            .background(Color.wash, in: RoundedRectangle(cornerRadius: 11))
                            .overlay {
                                if suggested { RoundedRectangle(cornerRadius: 11).stroke(Color.jade, lineWidth: 2) }
                            }
                        }
                        .buttonStyle(.plain)
                        .keyboardShortcut(KeyEquivalent(Character(String(choice.rawValue))), modifiers: [])
                        .accessibilityIdentifier("card.rate." + choice.title)
                        .accessibilityHint(suggested ? "Suggested by your handwriting" : "")
                    }
                }
            } else {
                Button(action: flip) {
                    Label(card.skill == .write ? "Check" : "Show answer",
                          systemImage: card.skill == .write ? "checkmark.circle" : "arrow.turn.down.right")
                }
                .buttonStyle(ReadingAction())
                .keyboardShortcut(.space, modifiers: [])
                .accessibilityIdentifier("card.flip")
            }
        }
        .padding(.horizontal, 22).padding(.top, 10).padding(.bottom, 12)
        .frame(maxWidth: 720)
        .frame(maxWidth: .infinity)
        .background(Color.paper)
        .overlay(alignment: .top) { Rule() }
    }

    /// “10 min”, “3 days”: short enough for four buttons on a phone.
    static func interval(until date: Date, from now: Date = .now) -> String {
        let seconds = max(0, date.timeIntervalSince(now))
        func unit(_ n: Double, _ one: String, _ many: String) -> String {
            let value = max(1, Int(n.rounded()))
            return "\(value) \(value == 1 ? one : many)"
        }
        if seconds < 3600 { return unit(seconds / 60, "min", "min") }
        if seconds < 86_400 { return unit(seconds / 3600, "hour", "hours") }
        if seconds < 86_400 * 45 { return unit(seconds / 86_400, "day", "days") }
        if seconds < 86_400 * 365 { return unit(seconds / (86_400 * 30.4), "month", "months") }
        return unit(seconds / (86_400 * 365), "year", "years")
    }

    private var summary: some View {
        ScrollView {
        VStack(spacing: 16) {
            Spacer()
            Seal(size: 54)
            Text(finished == 0 && resting.isEmpty ? "Nothing to study here yet" : "Done for now").font(.book(30))
            if !resting.isEmpty {
                TimelineView(.periodic(from: .now, by: 5)) { clock in
                    let due = resting.compactMap { model.notebook.nextReview(of: $0.text, skill: $0.skill) }.min()
                    if let due, due > clock.date {
                        Text("\(resting.count) learning \(resting.count == 1 ? "card returns" : "cards return") in \(Self.interval(until: due, from: clock.date)).")
                            .font(.subheadline).foregroundStyle(Color.jade)
                    } else {
                        Button { tick += 1; advance() } label: { Label("Continue", systemImage: "arrow.right") }
                            .buttonStyle(ReadingAction()).frame(maxWidth: 320)
                    }
                }
            }
            Text(finished == 0 ? "Read a few characters in Explore, or add more new cards in settings."
                 : "\(visited.count) \(visited.count == 1 ? "card" : "cards") studied. Each one comes back when it’s due.")
                .multilineTextAlignment(.center).foregroundStyle(Color.secondaryInk)
            if previews > 0 {
                Text("\(previews) without grading").font(.subheadline).foregroundStyle(Color.jade)
            }
            if finished > visited.count {
                let count = finished - visited.count
                Text("\(count) \(count == 1 ? "repeat" : "repeats")").foregroundStyle(Color.secondaryInk)
            }
            let additional = extra
            if !additional.isEmpty {
                Button {
                    bonus.formUnion(additional.map(\.id))
                    queue += additional
                    advance()
                } label: { Label("Learn \(additional.count) more", systemImage: "plus") }
                    .buttonStyle(ReadingAction()).frame(maxWidth: 320)
                    .accessibilityIdentifier("study.more")
            }
            Button("Back to cards") { dismiss() }.frame(minHeight: 44)
            Spacer()
        }
        .padding(28).frame(maxWidth: .infinity)
        }
    }
}

/// The question side. It never shows pinyin or a meaning unless the card
/// asks for the character from them.
struct CardFront: View {
    let turn: StudyPrompt
    private var card: Flashcard { turn.card }
    let item: Reading
    let flipped: Bool
    @Binding var lines: [[CGPoint]]
    let attempt: Handwriting?
    @Environment(ReaderModel.self) private var model
    let face: PrintFace
    @Binding var help: Set<Clue>
    @Binding var form: FormTurn
    @Binding var otherForm: Bool
    @Environment(\.horizontalSizeClass) private var width
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(spacing: 16) {
            HStack {
                Label(card.skill.title, systemImage: symbol).font(.caption.weight(.bold))
                    .foregroundStyle(Color.jade)
                if card.isNew {
                    Text("NEW").font(.caption2.weight(.heavy)).tracking(1.2).foregroundStyle(Color.vermilion)
                }
                Spacer()
                if !flipped && form.preview && card.skill == .write {
                    Button("Use Simplified") {
                        lines = []
                        form = FormTurn(text: card.text, preview: false)
                    }
                        .font(.subheadline).foregroundStyle(Color.jade).frame(minHeight: 44)
                        .accessibilityIdentifier("card.useOriginal")
                }
            }
            if !flipped && form.preview {
                Text(card.skill == .write ? "Traditional handwriting practice" : "First look at this form")
                    .font(.subheadline).foregroundStyle(Color.secondaryInk)
            }
            switch card.skill {
            case .read: reading
            case .listen: listening
            case .write: writing
            }
            if flipped && width == .regular, let pin = turn.source,
               let scene = ReadingRoom.passage(pin.passage) {
                DisclosureGroup("Original line") {
                    let line = scene.lines[pin.line]
                    Highlight(line.text, match: card.text, at: pin.offset)
                        .font(.chinese(24)).lineSpacing(5)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityLabel("\(line.text). \(card.text) at position \(pin.offset + 1).")
                }
                .tint(.jade).padding(15)
                .background(Color.jade.opacity(0.06), in: RoundedRectangle(cornerRadius: 13))
                .accessibilityIdentifier("card.original")
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var symbol: String {
        switch card.skill {
        case .read: "eye"
        case .listen: "ear"
        case .write: "pencil.tip"
        }
    }

    private var writingExample: (text: String, sound: String)? {
        let traditional = form.text != card.text || (model.library.supportsForms && model.preferences.writeTraditional && item.traditional == card.text)
        guard let word = model.library.example(for: card.text, meaning: item.meaning, printed: form.text,
                                                traditional: traditional, taiwanVoice: model.useLocalReading),
              let term = model.library.items[word.text] else { return nil }
        let phrase = traditional ? term.traditional : term.text
        return (phrase.replacingOccurrences(of: form.text, with: "〇"), model.pronunciation(term))
    }

    @ViewBuilder private var reading: some View {
        let compactAnswer = typeSize.isAccessibilitySize && flipped
        let natural: CGFloat = card.text.count == 1 ? 150 : card.text.count <= 3 ? 76 : max(34, min(52, 300 / CGFloat(card.text.count)))
        let size = compactAnswer ? min(natural, 74) : natural
        let space: CGFloat = typeSize.isAccessibilitySize ? 160 : 218
        PrintedText(text: form.text, face: face, size: size)
            .frame(maxWidth: .infinity, minHeight: compactAnswer ? 84 : flipped ? 130 : space)
            .background(Color.slip, in: RoundedRectangle(cornerRadius: 18))
            .overlay { RoundedRectangle(cornerRadius: 18).stroke(Color.rule, lineWidth: 0.7) }
            .accessibilityIdentifier("card.text")
        if !flipped {
            let context = turn.context
            if let context {
                let word = context.printed(key: card.text, face: form.text, order: model.order)
                Highlight(word, match: form.text, at: context.index).font(model.hanFont(23))
                    .accessibilityLabel("In \(word), character \(context.index + 1)")
                    .accessibilityIdentifier("card.occurrence")
            }
            if model.library.supportsForms && item.text != turn.traditional {
                if otherForm {
                    let traditional = form.text == item.text
                    Text(traditional ? turn.traditional : item.text)
                        .font(.custom(traditional ? "Songti TC" : "Songti SC", size: 32, relativeTo: .body))
                        .environment(\.locale, Locale(identifier: traditional ? "zh-Hant-TW" : "zh-Hans"))
                        .accessibilityIdentifier("card.otherShown")
                } else {
                    Button("Other form · hint") { otherForm = true }
                        .font(.subheadline).foregroundStyle(Color.jade).frame(minHeight: 44)
                        .accessibilityIdentifier("card.other")
                }
            }
            HintShelf(item: item, context: context?.word, position: context?.index, shown: form.text,
                      requested: { help.insert($0) }).id(form.text)
        }
    }

    @ViewBuilder private var listening: some View {
        let context = turn.context
        let prompt = model.library.listeningPrompt(for: card.text)
        let spoken = context?.spoken ?? prompt.spoken
        VStack(spacing: 14) {
            if flipped {
                Text(form.text).font(model.hanFont(card.text.count == 1 ? 120 : 60))
                    .lineLimit(3).minimumScaleFactor(0.55)
            } else {
                Image(systemName: "waveform").font(.system(size: 64, weight: .light)).foregroundStyle(Color.jade)
                    .accessibilityHidden(true)
                Text(context?.instruction ?? prompt.focus).font(.book(22)).multilineTextAlignment(.center).padding(.horizontal, 10)
            }
            WordFlow(gap: 12, centered: true) {
                Button { model.say(spoken) } label: {
                    Label("Play", systemImage: "speaker.wave.2.fill").frame(minWidth: 110, minHeight: 46)
                }.buttonStyle(.borderedProminent).tint(.jade).accessibilityIdentifier("card.play")
                Button { model.say(spoken, slowly: true) } label: {
                    Label("Slowly", systemImage: "tortoise").frame(minHeight: 46)
                }.buttonStyle(.bordered).tint(.jade)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 230)
        .background(Color.slip, in: RoundedRectangle(cornerRadius: 18))
        .overlay { RoundedRectangle(cornerRadius: 18).stroke(Color.rule, lineWidth: 0.7) }
        if !flipped {
            HintShelf(item: item, context: context?.word, position: context?.index,
                      usage: .listening, requested: { help.insert($0) })
        }
    }

    @ViewBuilder private var writing: some View {
        VStack(spacing: 6) {
            Text(flipped ? item.meaning : item.meaning.replacingOccurrences(of: card.text, with: "〇")).font(.book(28)).multilineTextAlignment(.center)
            HStack(spacing: 10) {
                Text(model.pronunciation(item)).font(.title3).foregroundStyle(Color.jade)
                Button { model.say(card.text) } label: {
                    Image(systemName: "speaker.wave.2").frame(width: 44, height: 44)
                }.buttonStyle(.plain).foregroundStyle(Color.jade).accessibilityLabel("Hear it")
            }
            if let word = writingExample {
                Text(word.text).font(model.hanFont(26))
                    .accessibilityLabel("In the word " + word.sound)
            }
        }
        if let brush = model.library.writingModel(form.text) {
            if flipped, let attempt {
                WritingResult(brush: brush, lines: lines, result: attempt)
            } else {
                WritingPad(lines: $lines)
            }
        }
    }

}

/// The answer side: everything known about the text at once.
struct CardBack: View {
    let turn: StudyPrompt
    private var card: Flashcard { turn.card }
    let item: Reading
    let printed: String
    @Environment(ReaderModel.self) private var model
    @State private var selected: Int?
    @State private var step: Int?
    @State private var tracing = false
    @State private var traced = [[CGPoint]]()

    var body: some View {
        let brush = item.kind == .character ? model.library.writingModel(printed) : nil
        let context = turn.context
        let base = model.useLocalReading ? item.taiwanReading : item.displayReading
        let reading = model.useLocalReading ? model.pronunciation(item, in: context?.word, at: context?.index)
                                            : context?.reading ?? base
        let sense = context?.meaning ?? item.meaning
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .center, spacing: 16) {
                VStack(alignment: .leading, spacing: 3) {
                    PinyinLine(reading).font(.title2.weight(.medium)).foregroundStyle(Color.jade)
                        .accessibilityIdentifier("card.reading")
                    Text(sense).font(.book(sense.count > 26 ? 22 : 27))
                        .fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("card.meaning")
                }
                Spacer(minLength: 4)
                Tool("speaker.wave.2", "Hear Mandarin", "card.say") { model.say(context?.spoken ?? item.text) }
                    .foregroundStyle(Color.jade).background(Color.jade.opacity(0.1), in: Circle())
            }
            ScriptPair(item: item, word: context?.word, index: context?.index, shown: printed)
            if card.skill == .listen || context != nil {
                let spoken = context?.spoken ?? model.library.listeningPrompt(for: card.text).spoken
                if spoken != card.text {
                    VStack(alignment: .leading, spacing: 6) {
                        LabelLine(card.skill == .listen ? "What you heard" : "In your reading")
                        let heard = model.order.heading(spoken)
                        let term = model.spelling(card.text, within: context?.word, at: context?.index)
                        Highlight(heard, match: term, at: context?.index).font(model.hanFont(24))
                        if let word = model.library.items[spoken] {
                            PinyinLine(model.useLocalReading ? word.taiwanReading : word.displayReading).foregroundStyle(Color.jade)
                            Text(word.meaning)
                        }
                    }
                }
            }
            if reading != base || sense != item.meaning {
                Text("On its own, \(model.spelling(item.text)) reads \(base), “\(item.meaning).”")
                    .font(.subheadline).foregroundStyle(Color.secondaryInk)
            }
            if let source = turn.source { OriginalLineLink(key: item.text, source: source) }
            if card.skill != .write { ShortPractice(key: item.text, context: context) }
            let note = context.flatMap { model.library.items[$0.word]?.note } ?? item.note
            if printed != item.text { LabelLine("Simplified reading tip") }
            Text(note).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
            if let brush, card.skill != .write {
                if tracing {
                    VStack(alignment: .leading, spacing: 8) {
                        LabelLine("Trace it from memory", tint: .jade)
                        WritingPad(lines: $traced)
                        if !traced.isEmpty {
                            let result = brush.compare(traced, in: WritingGrid.square)
                            Text(WritingResult.describe(result)).font(.footnote).foregroundStyle(Color.secondaryInk)
                        }
                    }
                } else {
                    InkStudy(text: printed, brush: brush, selected: $selected, step: $step, reveal: {})
                        .frame(maxWidth: 240).frame(maxWidth: .infinity)
                }
                HStack {
                    Button { tracing.toggle(); traced = [] } label: {
                        Label(tracing ? "Show the model" : "Try writing it", systemImage: tracing ? "eye" : "pencil.tip")
                            .frame(minHeight: 44)
                    }.accessibilityIdentifier("card.trace")
                    Spacer()
                }.font(.subheadline.weight(.medium)).foregroundStyle(Color.jade)
                if !tracing {
                    PartsPanel(text: printed, brush: brush, selected: $selected, step: $step, contextualReading: reading)
                }
            } else if item.kind != .character {
                letters
            }
            if let example = item.example { InConversation(item: item, example: example) }
            if item.kind == .figure { Origin(item: item) }
            ContrastExercise(key: item.text)
            uses
            if item.text.count <= 9 {
                DisclosureGroup("Compare lettering") { PrintComparison(text: item.text).padding(.top, 10) }
                    .tint(.jade)
            }
            Button { model.open(item.text, within: context?.word, at: context?.index) } label: {
                Label("Explore", systemImage: "book.pages").frame(maxWidth: .infinity, minHeight: 44)
            }.buttonStyle(.bordered).tint(.jade).accessibilityIdentifier("card.explore")
        }
        .onAppear {
            #if DEBUG && targetEnvironment(simulator)
            if Walk.running { Walk.displayedAnswer = turn }
            #endif
            // Highlight the first part only when there is more than one.
            if selected == nil, let brush, brush.parts.count > 1 { selected = 0 }
        }
    }

    @ViewBuilder private var letters: some View {
        VStack(spacing: 0) {
            ForEach(item.letters.indices, id: \.self) { i in
                Button { model.open(item.letters[i], within: item.text, at: i) } label: {
                    HStack(spacing: 12) {
                        Text(String(Array(printed)[i])).font(model.hanFont(30))
                        Text(model.pronunciation(item, in: item.text, at: i)).foregroundStyle(Color.jade)
                            .lineLimit(1).minimumScaleFactor(0.7).layoutPriority(1)
                        Spacer()
                        Text(model.library.meaning(of: item, at: i)).font(.subheadline).multilineTextAlignment(.trailing)
                        Image(systemName: "chevron.right").font(.caption2)
                    }.frame(minHeight: 44).padding(.vertical, 7).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityIdentifier("card.part.\(i)")
                Rule()
            }
        }
    }

    @ViewBuilder private var uses: some View {
        let words = item.kind == .character
            ? model.library.teachingUses(of: item.text, basicsOnly: CardPreferences.current.everyday)
            : model.library.inside(item.text)
        let related = words.filter { $0 != item.text }.prefix(4)
        if !related.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                LabelLine(item.kind == .character ? "In words" : "Words inside")
                ForEach(Array(related), id: \.self) { term in
                    if let entry = model.library.items[term] {
                        Button { model.open(term) } label: {
                        HStack(spacing: 12) {
                            let position = entry.position(of: item.text, at: nil)
                            let match = model.spelling(item.text, within: term, at: position)
                            Highlight(model.spelling(term), match: match, at: position).font(model.hanFont(22))
                            Spacer()
                            VStack(alignment: .trailing, spacing: 1) {
                                Text(model.useLocalReading ? entry.taiwanReading : entry.displayReading).font(.footnote).foregroundStyle(Color.jade)
                                Text(entry.meaning).font(.caption).foregroundStyle(Color.secondaryInk)
                            }.multilineTextAlignment(.trailing)
                        }.padding(.vertical, 5).frame(minHeight: 44).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    }
                }
            }
        }
    }
}

/// A resizable practice grid shared by cards, tracing, and component practice.
struct WritingPad: View {
    @Binding var lines: [[CGPoint]]
    var ghost: Brush? = nil
    @State private var current = [CGPoint]()
    @GestureState private var drawing = false

    var body: some View {
        VStack(spacing: 8) {
            GeometryReader { proxy in
                let size = proxy.size
                Canvas { context, size in
                    Grid.draw(in: &context, size: size)
                    guard let grid = WritingGrid(size: size) else { return }
                    if let ghost {
                        let t = ghost.transform(in: WritingGrid.square).concatenating(grid.toScreen)
                        for path in ghost.paths { context.fill(Path(path).applying(t), with: .color(.jade.opacity(0.13))) }
                    }
                    let width = max(5, size.width * 0.04)
                    for line in lines { Self.stroke(line, on: grid, in: &context, width: width) }
                    Self.stroke(current, on: grid, in: &context, width: width)
                }
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .local)
                    .updating($drawing) { _, active, _ in active = true }
                    .onChanged { value in
                        guard let grid = WritingGrid(size: size) else { return }
                        current.append(value.location.applying(grid.toGrid))
                    }
                    .onEnded { _ in
                        if !current.isEmpty { lines.append(current) }
                        current = []
                    })
                // A canceled drag never calls onEnded. Discard only that partial stroke.
                .onChange(of: drawing) { _, active in if !active { current = [] } }
            }
            .aspectRatio(1, contentMode: .fit)
            .frame(maxWidth: 360)
            .background(Color.slip, in: RoundedRectangle(cornerRadius: 14))
            .overlay { RoundedRectangle(cornerRadius: 14).stroke(Color.rule, lineWidth: 0.8) }
            .accessibilityLabel("Writing area")
            .accessibilityHint("Draw the character one stroke at a time")
            .accessibilityIdentifier("card.pad")
            WordFlow(gap: 18, lineGap: 4, centered: true) {
                Button(action: undo) {
                    Label("Undo", systemImage: "arrow.uturn.backward").fixedSize().frame(minHeight: 44)
                }
                .disabled(lines.isEmpty).accessibilityIdentifier("card.undo")
                .walk("card.undo", undo)
                Button(action: clear) {
                    Label("Clear", systemImage: "trash").fixedSize().frame(minHeight: 44)
                }
                .disabled(lines.isEmpty).accessibilityIdentifier("card.clear")
                .walk("card.clear", clear)
                Text("\(lines.count) \(lines.count == 1 ? "stroke" : "strokes")").monospacedDigit()
                    .fixedSize().foregroundStyle(Color.secondaryInk)
            }
            .font(.subheadline.weight(.medium))
            .foregroundStyle(lines.isEmpty ? Color.secondaryInk : Color.jade)
            .frame(maxWidth: 360)
            .tactile(.selection, trigger: lines.count) { old, new in new < old }
        }
        .frame(maxWidth: .infinity)
        #if DEBUG && targetEnvironment(simulator)
        .onChange(of: lines.count, initial: true) { _, count in Walk.strokes = count }
        #endif
    }

    private func undo() { _ = lines.popLast() }
    private func clear() { lines = [] }

    static func stroke(_ line: [CGPoint], on grid: WritingGrid, in context: inout GraphicsContext, width: CGFloat) {
        guard let first = line.first?.applying(grid.toScreen) else { return }
        if line.count == 1 {
            context.fill(Path(ellipseIn: CGRect(x: first.x - width / 2, y: first.y - width / 2, width: width, height: width)),
                         with: .color(Color.ink))
            return
        }
        var path = Path()
        path.move(to: first)
        for p in line.dropFirst() { path.addLine(to: p.applying(grid.toScreen)) }
        context.stroke(path, with: .color(Color.ink), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
    }
}

private enum Grid {
    static func draw(in context: inout GraphicsContext, size: CGSize) {
        let rect = CGRect(origin: .zero, size: size).insetBy(dx: 6, dy: 6)
        var rules = Path()
        for (a, b) in [(CGPoint(x: rect.midX, y: rect.minY), CGPoint(x: rect.midX, y: rect.maxY)),
                       (CGPoint(x: rect.minX, y: rect.midY), CGPoint(x: rect.maxX, y: rect.midY)),
                       (CGPoint(x: rect.minX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.maxY)),
                       (CGPoint(x: rect.minX, y: rect.maxY), CGPoint(x: rect.maxX, y: rect.minY))] {
            rules.move(to: a)
            rules.addLine(to: b)
        }
        context.stroke(rules, with: .color(.rule.opacity(0.9)), style: StrokeStyle(lineWidth: 0.7, dash: [3, 4]))
    }
}

/// Your attempt beside the model, with any missing strokes in red.
struct WritingResult: View {
    let brush: Brush
    let lines: [[CGPoint]]
    let result: Handwriting

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                panel("Yours") { context, size in
                    guard let grid = WritingGrid(size: size, inset: 12) else { return }
                    for line in lines { WritingPad.stroke(line, on: grid, in: &context, width: max(3, size.width * 0.04)) }
                }
                panel("Model") { context, size in
                    let t = brush.transform(in: CGRect(origin: .zero, size: size).insetBy(dx: 12, dy: 12))
                    let missing = Set(result.missing)
                    for (i, path) in brush.paths.enumerated() {
                        context.fill(Path(path).applying(t), with: .color(missing.contains(i) ? .vermilion : .ink))
                    }
                }
            }
            Text(Self.describe(result)).font(.subheadline).multilineTextAlignment(.center)
                .accessibilityIdentifier("card.writing.result")
        }
        .frame(maxWidth: 460)
    }

    static func describe(_ result: Handwriting) -> String {
        guard result.drawn > 0 else { return "Nothing drawn yet. Compare with the model, then rate yourself." }
        var parts = ["Shape \(Int((result.score * 100).rounded()))%"]
        parts.append(result.drawn == result.expected ? "\(result.expected) strokes"
                     : "\(result.drawn) of \(result.expected) strokes")
        if !result.missing.isEmpty {
            parts.append("\(result.missing.count) missing in red")
        } else if result.outOfOrder > 0 {
            parts.append("check the stroke order")
        } else if result.drawn == result.expected {
            parts.append("in order")
        }
        return parts.joined(separator: " · ")
    }

    private func panel(_ title: String, _ draw: @escaping (inout GraphicsContext, CGSize) -> Void) -> some View {
        VStack(spacing: 4) {
            Canvas { context, size in
                Grid.draw(in: &context, size: size)
                draw(&context, size)
            }
            .aspectRatio(1, contentMode: .fit)
            .background(Color.slip, in: RoundedRectangle(cornerRadius: 12))
            .overlay { RoundedRectangle(cornerRadius: 12).stroke(Color.rule, lineWidth: 0.7) }
            LabelLine(title)
        }
    }
}

private struct StudyPause: ViewModifier {
    let minutes: Int
    let inProgress: Bool
    @Environment(\.scenePhase) private var phase
    @Environment(\.dismiss) private var dismiss
    @Environment(ReaderModel.self) private var model
    @State private var began: ContinuousClock.Instant?
    @State private var elapsed = Duration.zero
    @State private var reminder = false
    @State private var finished = false

    func body(content: Content) -> some View {
        content
            .task(id: phase == .active && inProgress && !reminder && !finished) {
                guard minutes > 0, phase == .active, inProgress, !reminder, !finished else { return }
                began = .now
                do {
                    try await Task.sleep(for: max(.zero, .seconds(min(minutes, 180) * 60) - elapsed))
                    try Task.checkCancellation()
                    model.stopSpeaking()
                    began = nil
                    reminder = true
                } catch { pause() }
            }
            .onDisappear { pause() }
            .alert("Time for a break?", isPresented: $reminder) {
                Button("Finish here") { dismiss() }
                Button("Another \(minutes) minutes") { elapsed = .zero }
                Button("Keep going", role: .cancel) { finished = true }
            } message: {
                Text("Your grades are saved. You can leave this card without rating it.")
            }
    }

    private func pause() {
        if let began { elapsed += began.duration(to: .now) }
        began = nil
    }
}
