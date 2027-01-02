import SwiftUI
import HanziKit

/// Preferences for flashcards, kept on this device. Views that show them also
/// declare matching `@AppStorage` keys so they refresh after a change.
struct CardPreferences {
    var newPerDay = 8
    var listening = true
    var writing = true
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

    func options(source: DeckOptions.Source = .walk, writingOnly: Bool = false, traditional: Bool = false) -> DeckOptions {
        var skills: Set<Skill> = writingOnly ? [.write] : [.read]
        if !writingOnly && listening { skills.insert(.listen) }
        if !writingOnly && writing { skills.insert(.write) }
        let focus = ReadingRoom.starters(for: topic).flatMap { [$0.focus, $0.related].compactMap { $0 } }
        return DeckOptions(newPerDay: newPerDay, skills: skills, words: words, source: source,
                           prioritizeSaved: savedFirst, startingWords: focus, everyday: everyday, writeTraditional: traditional)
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
    @AppStorage("cards.write") private var writing = true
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
                let daily = Deck.queue(book, in: library, options: preferences.options(traditional: model.preferences.writeTraditional), at: clock.date)
                let fresh = daily.filter(\.isNew).count
                let more = daily.isEmpty ? Deck.fresh(book, in: library, options: preferences.options(traditional: model.preferences.writeTraditional), at: clock.date, extra: 5) : []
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
                            .walk("cards.start") { model.route.append(.study(.daily)) }
                        } else if !more.isEmpty {
                            Button { model.route.append(.study(.extra)) } label: {
                                Label("Learn \(more.count) more", systemImage: "plus")
                            }.buttonStyle(ReadingAction(fill: .jade)).accessibilityIdentifier("cards.more")
                        }
                    }
                    .padding(18).background(Color.slip, in: RoundedRectangle(cornerRadius: 16))

                    let writeOptions = preferences.options(writingOnly: true, traditional: model.preferences.writeTraditional)
                    let strokes = Deck.queue(book, in: library, options: writeOptions, at: clock.date)
                    let bonusWriting = strokes.isEmpty
                        ? Deck.fresh(book, in: library, options: writeOptions, at: clock.date, extra: 5) : []
                    if !strokes.isEmpty || !bonusWriting.isEmpty {
                        let script = model.preferences.writeTraditional && library.supportsForms ? "Traditional" : "Simplified"
                        let detail = strokes.isEmpty
                            ? "\(script) · \(bonusWriting.count) beyond today’s limit"
                            : "\(script) · \(strokes.count) ready"
                        StudyLink(title: "Write from memory", detail: detail, symbol: "pencil.and.scribble",
                                  id: "cards.writing") {
                            model.route.append(.study(strokes.isEmpty ? .extraWriting : .writing))
                        }
                    }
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
                    let savedOptions = preferences.options(source: .saved, traditional: model.preferences.writeTraditional)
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
        let options = preferences.options(traditional: model.preferences.writeTraditional)
        let next = Skill.allCases.filter { options.skills.contains($0.isWriting ? .write : $0) }.flatMap { skill in
            book.practicing(skill).compactMap { key, date -> Date? in
                if skill.isWriting && skill != options.writingSkill(for: key, in: model.library) { return nil }
                return date > now && options.includes(key, saved: book.saved) ? date : nil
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
        let skills: [Skill] = book.practicing(.writeTraditional).isEmpty ? [.read, .listen, .write] : Skill.allCases
        return HStack(spacing: 0) {
            ForEach(skills, id: \.self) { skill in
                VStack(spacing: 2) {
                    Text("\(book.practicing(skill).count)").font(.book(24)).monospacedDigit()
                    Text(skill.title).font(.caption).foregroundStyle(Color.secondaryInk).multilineTextAlignment(.center)
                }.frame(maxWidth: .infinity)
            }
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(skills.map { "\(book.practicing($0).count) in \($0.title.lowercased()) practice" }
            .joined(separator: ", "))
    }
}

struct CardSettings: View {
    @Environment(ReaderModel.self) private var model
    @AppStorage("cards.swipe") private var swipe = true
    @Environment(\.dismiss) private var dismiss
    @AppStorage("cards.new") private var newPerDay = 8
    @AppStorage("cards.listen") private var listening = true
    @AppStorage("cards.write") private var writing = true
    @AppStorage("cards.words") private var words = true
    @AppStorage("cards.everyday") private var everyday = true
    @AppStorage("cards.savedFirst") private var savedFirst = true
    @AppStorage("cards.topic") private var topic = -1
    @AppStorage("cards.minutes") private var minutes = 0
    @AppStorage("cards.speak") private var speak = true
    @State private var hints = false

    var body: some View {
        @Bindable var settings = model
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
                        ForEach([3, 5, 10, 15, 20, 30, 45, 60], id: \.self) { n in Text("\(n) min").tag(n) }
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
                    Toggle("Mix writing into daily cards", isOn: $writing)
                        .accessibilityIdentifier("cards.mixWriting")
                    if model.library.supportsForms {
                        Toggle("Write in Traditional", isOn: $settings.preferences.writeTraditional)
                            .accessibilityIdentifier("cards.traditional")
                    }
                } header: {
                    Text("Ways of knowing")
                } footer: {
                    Text("Write from memory is available from day one. Reading and handwriting have separate review dates. When the shape changes, each script gets its own writing date. Listening follows reading.")
                }
                Section {
                    Toggle("Swipe cards", isOn: $swipe)
                        .accessibilityIdentifier("cards.swipe")
                } footer: {
                    Text("Swipe right to reveal a card or left to move it to the end. After you reveal it, swipe left for Again or right for Good. Writing uses buttons.")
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
    @State private var writing = WritingRound()
    @State private var moved = 0
    @State private var skipped = 0
    @AppStorage("cards.swipe") private var swipe = true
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
    @State private var preferences = CardPreferences.current
    @State private var traditional = false

    private var options: DeckOptions {
        preferences.options(source: kind.savedOnly ? .saved : .walk, writingOnly: kind.writingOnly, traditional: traditional)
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
            TopBar(kind.title, back: {
                if writing.lines.isEmpty { dismiss() }
                else { model.confirmLeavingInk = true }
            }) {
                if index < queue.count {
                    Text(progress).lineLimit(2).minimumScaleFactor(0.7)
                        .font(.subheadline.monospacedDigit()).foregroundStyle(Color.secondaryInk)
                        .padding(.trailing, 8).accessibilityIdentifier("study.progress")
                    if !flipped && queue[index].skill.isWriting && writing.lines.isEmpty && writing.first == nil {
                        Button("Skip", action: skipWriting)
                            .font(.subheadline.weight(.medium)).foregroundStyle(Color.jade)
                            .frame(minWidth: 46, minHeight: 44)
                            .accessibilityHint("Move on without recording a writing grade.")
                            .accessibilityIdentifier("card.skipWriting")
                            .walk("card.skipWriting", skipWriting)
                    } else if flipped, let turn, turn.card == queue[index] {
                        SaveTool(text: turn.card.text, source: turn.source, identifier: "card.save")
                    }
                }
            }
            if tick >= 0, index < queue.count, writing.practiceOnly || !waiting(queue[index]),
               let turn, turn.card == queue[index], let item = model.library.items[turn.card.text] {
                let card = turn.card
                GeometryReader { area in
                    ScrollView {
                        let regular = width == .regular && area.size.width >= 700
                        let layout = regular ? AnyLayout(HStackLayout(alignment: .top, spacing: 28))
                            : AnyLayout(VStackLayout(spacing: 22))
                        layout {
                            let choices = swipe ? gestures(card) : nil
                            CardFront(turn: turn, item: item, flipped: $flipped, writing: $writing,
                                      available: area.size.height, traditional: traditional, choices: choices,
                                      stacked: resting.count > 1, perform: swipeAction(card, options: choices),
                                      face: face, help: $help, form: form, otherForm: $otherForm)
                                .frame(maxWidth: regular ? (flipped ? 460 : 540) : .infinity)
                            if flipped {
                                if card.skill.isWriting && !regular {
                                    DisclosureGroup("Meaning and examples") {
                                        CardBack(turn: turn, item: item, printed: form.text).padding(.top, 12)
                                    }.tint(.jade)
                                } else {
                                    CardBack(turn: turn, item: item, printed: form.text)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .transition(.opacity)
                                }
                            }
                        }
                        .frame(minHeight: regular && !flipped ? area.size.height * 0.88 : nil)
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
                }
                controls(card)
            } else {
                summary
            }
        }
        .background(Color.paper.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .navigationBarBackButtonHidden(true)
        .onAppear {
            guard !started else { reconcile(); return }
            started = true
            traditional = model.preferences.writeTraditional && model.library.supportsForms
            queue = kind.bonus ? extra : Deck.queue(model.notebook, in: model.library, options: options)
            if kind.bonus { bonus = Set(queue.map(\.id)) }
            prompt()
        }
        .onDisappear { model.stopSpeaking() }
        .onChange(of: model.notebook.marks.count) {
            if model.tab == .cards, model.route.last == .study(kind) { reconcile() }
        }
        .onChange(of: writing.lines.isEmpty, initial: true) { _, empty in model.writingInProgress = !empty }
        .tactile(.selection, trigger: moved)
        .modifier(StudyPause(minutes: minutes, inProgress: index < queue.count))
        .tactile(.impact(weight: .light, intensity: 0.6), trigger: flipped) { _, turned in turned }
        .tactile(.selection, trigger: finished)
        #if DEBUG && targetEnvironment(simulator)
        .onChange(of: resting, initial: true) { _, next in Walk.study = next }
        .onChange(of: writing, initial: true) { _, state in Walk.ink = state }
        .walk("card.slideLeft") { simulateDrag(-175) }
        .walk("card.slideRight") { simulateDrag(175) }
        .walk("card.halfway") { simulateDrag(44) }
        .walk("card.firstLine") {
            if let brush = model.library.writingModel(form.text) {
                writing.lines = Array(brush.sketch(in: WritingGrid.square).prefix(1))
            }
        }
        .walk("card.nearMiss") {
            if form.text == "午", let brush = model.library.writingModel("午") {
                var lines = brush.sketch(in: WritingGrid.square)
                guard lines.count == 4, let end = lines[3].last else { return }
                lines[3] = [CGPoint(x: 0.49, y: 0.09), end]
                writing.lines = lines
                return
            }
            let mistake = form.text == "入" ? "八" : "己"
            if let other = model.library.writingModel(mistake) {
                writing.lines = other.sketch(in: WritingGrid.square)
            }
        }
        .walk("card.miss") {
            if let brush = model.library.writingModel(form.text), brush.paths.count > 1 {
                let shift = CGAffineTransform(a: 0.78, b: 0, c: 0, d: 0.78, tx: 0.15, ty: 0.09)
                writing.lines = brush.sketch(in: WritingGrid.square).map { line in line.map { $0.applying(shift) } }
                writing.lines.remove(at: 1)
            }
        }
        .walk("card.replace") {
            if let brush = model.library.writingModel(form.text), let path = writing.guidePath(brush) {
                writing.lines.append(path.points)
            }
        }
        .onChange(of: writing.result) { _, next in Walk.written = next }
        .walk("card.later") { later() }
        .walk("card.inkHint") { writingHint() }
        .walk("card.counterpart") {
            if let turn, let other = model.library.alternateModel(for: turn.card.text, printed: form.text) {
                writing.lines = other.brush.sketch(in: WritingGrid.square)
            }
        }
        .walk("card.retry") { writing.restart(); flipped = false }
        .walk("card.again") { rate(.again) }
        .walk("card.hard") { rate(.hard) }
        .walk("card.flip") { flip() }
        .walk("card.good") { rate(.good) }
        .walk("card.sample") {
            if index < queue.count, let brush = model.library.writingModel(form.text) {
                writing.lines = brush.sketch(in: WritingGrid.square)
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
        } else if card.skill == .writeTraditional {
            form = FormTurn(text: traditional, preview: false)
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
        if current.skill.isWriting, turn?.card == current,
           writing.practiceOnly || (changed && writing.inProgress) {
            writing.continueAsPractice()
            let next = updated.filter { $0.id != current.id }
            queue = Array(queue.prefix(index + 1)) + next
            return
        }
        if updated != resting { queue = Array(queue.prefix(index)) + updated }
        if changed {
            model.stopSpeaking()
            help.removeAll()
            flipped = false
            writing = WritingRound()
            advance()
        }
    }

    private func mayStudy(_ card: Flashcard) -> Bool {
        guard !writing.practiceOnly, let turn, turn.card == card,
              !Deck.remaining([card], notebook: model.notebook, options: options, extra: bonus).isEmpty else { return false }
        let last = model.notebook.lastReview(of: card.text, skill: card.skill)
        return last == turn.lastReview && !waiting(card) && (!card.isNew || last == nil)
    }

    #if DEBUG && targetEnvironment(simulator)
    private func simulateDrag(_ distance: CGFloat) {
        guard index < queue.count, let menu = gestures(queue[index]),
              let action = menu.action(for: CGSize(width: distance, height: 5), width: 320) else { return }
        swipeAction(queue[index], options: menu)(action)
    }
    #endif

    private var pairedWriting: Int? {
        guard index < queue.count, queue[index].isNew, queue[index].skill == .read else { return nil }
        return queue[(index + 1)...].firstIndex {
            $0.skill.isWriting && $0.isNew && $0.text == queue[index].text
        }
    }

    private var canMove: Bool {
        guard help.isEmpty, !otherForm, index + 1 < queue.count else { return false }
        let paired = pairedWriting
        return queue.indices.dropFirst(index + 1).contains { $0 != paired && !waiting(queue[$0]) }
    }

    private func gestures(_ card: Flashcard) -> CardSwipe? {
        CardSwipe(skill: card.skill, answered: flipped, canGrade: !form.preview && !otherForm, canMove: canMove)
    }

    private func swipeAction(_ card: Flashcard, options: CardSwipe?) -> (CardSwipe.Action) -> Void {
        let generation = finished + moved
        return { action in
            guard swipe, generation == finished + moved, index < queue.count, queue[index] == card,
                  let options, options == gestures(card), action == options.left || action == options.right else { return }
            switch action {
            case .later: later()
            case .reveal: flip()
            case .again: rate(.again)
            case .good: rate(.good)
            }
        }
    }

    private func later() {
        guard !flipped, canMove, !queue[index].skill.isWriting else { return }
        model.stopSpeaking()
        let follow = pairedWriting.map { queue.remove(at: $0) }
        let movedCard = queue.remove(at: index)
        queue.append(movedCard)
        if let follow { queue.append(follow) }
        moved += 1
        help.removeAll()
        advance()
    }

    private func skipWriting() {
        guard index < queue.count, !flipped, queue[index].skill.isWriting,
              writing.lines.isEmpty, writing.first == nil else { return }
        model.stopSpeaking()
        skipped += 1
        queue.remove(at: index)
        writing = WritingRound()
        advance()
    }

    private func writingHint() {
        guard !flipped, index < queue.count, queue[index].skill.isWriting,
              let brush = model.library.writingModel(form.text) else { return }
        writing.requestHint(directed: brush.guide(in: WritingGrid.square) != nil)
    }

    private func flip() {
        guard index < queue.count, !flipped else { return }
        guard writing.practiceOnly || mayStudy(queue[index]) else { reconcile(); return }
        let card = queue[index]
        if card.skill.isWriting {
            guard let brush = model.library.writingModel(form.text) else { return }
            writing.check(brush, contrasting: model.library.alternateModel(for: card.text, printed: form.text))
            guard writing.result != nil else { return }
        }
        withAnimation(reduced ? nil : .easeOut(duration: 0.18)) { flipped = true }
        if preferences.speak && card.skill != .listen {
            model.say(turn?.context?.spoken ?? card.text)
        }
        if !writing.practiceOnly && !model.notebook.seen.contains(card.text) {
            model.record(Mark(card.text, "reveal"))
        }
    }

    private func rate(_ choice: Recall) {
        guard index < queue.count, flipped else { return }
        let card = queue[index]
        guard mayStudy(card) else { reconcile(); return }
        guard !form.preview, !otherForm, !card.skill.isWriting || writing.permits(choice) else { return }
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
        guard flipped, (form.preview || otherForm || writing.assisted || writing.practiceOnly),
              index < queue.count, queue[index] == card else { return }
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
        writing = WritingRound()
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

    private func skipRating(_ card: Flashcard) -> some View {
        Button("Skip rating") { deferForm(card) }
            .buttonStyle(ReadingAction(fill: .jade))
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityHint("Continue without changing the review date.")
            .accessibilityIdentifier("card.defer")
            .walk("card.defer") { deferForm(card) }
    }

    private var ratingColumns: Int {
        // The wide answer has room for four choices through Accessibility Large.
        // Keep the comparison in view when the keyboard or tab bar takes space.
        if width == .regular && typeSize <= .accessibility2 { return 4 }
        return typeSize >= .xxLarge ? 2 : 4
    }

    @ViewBuilder private func controls(_ card: Flashcard) -> some View {
        VStack(spacing: 8) {
            if writing.practiceOnly {
                Text("Review changed. Finish as practice.").font(.footnote).foregroundStyle(Color.secondaryInk)
            }
            if flipped && (form.preview || otherForm || writing.practiceOnly) {
                if !writing.practiceOnly {
                    Text("Practice only. This review stays due.").font(.footnote).foregroundStyle(Color.secondaryInk)
                }
                skipRating(card)
            } else if flipped && writing.assisted {
                Text("Guided practice").font(.footnote).foregroundStyle(Color.secondaryInk)
                HStack {
                    Button("Again") { rate(.again) }
                        .frame(minWidth: 70, minHeight: 48)
                        .foregroundStyle(Color.vermilion)
                        .accessibilityIdentifier("card.rate.Again")
                    skipRating(card)
                }
            } else if flipped {
                let preview = model.notebook.preview(card.text, now: .now, skill: card.skill)
                Text(card.skill.isWriting ? "Rate your first try" : help.isEmpty ? "How easily did you know it?" : "Rate your first recall")
                    .font(.footnote).foregroundStyle(Color.secondaryInk)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6),
                                         count: ratingColumns), spacing: 6) {
                    ForEach(Recall.allCases, id: \.self) { choice in
                        let suggested = writing.suggestion == choice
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
                HStack(spacing: 12) {
                    if card.skill.isWriting {
                        if writing.hint == .outline {
                            Button("Hide guide") { writing.hideGuide() }
                                .accessibilityIdentifier("card.hideGuide")
                                .frame(minWidth: 76, minHeight: 48)
                        } else {
                            Button(action: writingHint) {
                                Label(writing.hint == .hidden ? "Hint" : "More", systemImage: "lightbulb")
                                    .frame(minWidth: 76, minHeight: 48)
                            }
                            .accessibilityLabel(writing.hint == .hidden ? "Writing hint" : "Next writing hint")
                            .accessibilityHint("Using a hint before your first check makes this guided practice.")
                            .accessibilityIdentifier("card.inkHint")
                        }
                    } else if canMove {
                        Button("Later", action: later)
                            .frame(minWidth: 68, minHeight: 48)
                            .accessibilityHint("Move this card to the end without grading.")
                            .accessibilityIdentifier("card.later")
                    }
                    let enabled = !card.skill.isWriting || writing.canCheck
                    Button(action: flip) {
                        Label(card.skill.isWriting ? "Check" : "Show answer",
                              systemImage: card.skill.isWriting ? "checkmark.circle" : "arrow.turn.down.right")
                    }
                    .buttonStyle(ReadingAction())
                    .disabled(!enabled).opacity(enabled ? 1 : 0.5)
                    .keyboardShortcut(.space, modifiers: [])
                    .accessibilityIdentifier("card.flip")
                }
                .font(.subheadline.weight(.medium)).foregroundStyle(Color.jade)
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
                Text(finished == 0 && skipped == 0 && resting.isEmpty ? "Nothing to study here yet" : "Done for now").font(.book(30))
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
                if skipped > 0 {
                    Text("\(skipped) writing \(skipped == 1 ? "card" : "cards") skipped. Review dates stayed the same.")
                        .font(.subheadline).foregroundStyle(Color.secondaryInk).multilineTextAlignment(.center)
                }
                Text(finished == 0 ? (skipped > 0 ? "Return to Cards to try again." : "Read a few characters in Explore, or add more new cards in settings.")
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
    @Binding var flipped: Bool
    @Binding var writing: WritingRound
    let available: CGFloat
    let traditional: Bool
    let choices: CardSwipe?
    let stacked: Bool
    let perform: (CardSwipe.Action) -> Void
    @Environment(ReaderModel.self) private var model
    let face: PrintFace
    @Binding var help: Set<Clue>
    let form: FormTurn
    @Binding var otherForm: Bool
    @Environment(\.horizontalSizeClass) private var width
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(spacing: card.skill.isWriting ? 8 : 16) {
            if !card.skill.isWriting && !(flipped && typeSize.isAccessibilitySize) {
                HStack {
                    Label(card.skill.title, systemImage: symbol).font(.caption.weight(.bold))
                        .foregroundStyle(Color.jade)
                    if card.isNew {
                        Text("NEW").font(.caption2.weight(.heavy)).tracking(1.2).foregroundStyle(Color.vermilion)
                    }
                    Spacer()
                }
                if !flipped && form.preview {
                    Text("First look at this form")
                        .font(.subheadline).foregroundStyle(Color.secondaryInk)
                }
            }
            switch card.skill {
            case .read: reading
            case .listen: listening
            case .write, .writeTraditional:
                if let brush = model.library.writingModel(form.text) {
                    WritingQuiz(brush: brush, item: item, printed: form.text, traditional: traditional,
                                available: available, round: $writing, flipped: $flipped)
                }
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
        case .write, .writeTraditional: "pencil.tip"
        }
    }

    @ViewBuilder private var reading: some View {
        let compactAnswer = typeSize.isAccessibilitySize && flipped
        let natural: CGFloat = card.text.count == 1 ? 150 : card.text.count <= 3 ? 76 : max(34, min(52, 300 / CGFloat(card.text.count)))
        let largePrompt = width == .regular && !flipped && !typeSize.isAccessibilitySize && available >= 540
        let size = compactAnswer ? min(natural, 74) : largePrompt ? natural * 1.35 : natural
        let space: CGFloat = typeSize.isAccessibilitySize ? 160 : largePrompt ? min(360, available * 0.44) : 218
        SwipeCard(choices: choices, stacked: stacked, perform: perform) {
            PrintedText(text: form.text, face: face, size: size)
                .frame(maxWidth: .infinity, minHeight: compactAnswer ? 80 : flipped ? 116 : space)
                .accessibilityIdentifier("card.text")
        }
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
        SwipeCard(choices: choices, stacked: stacked, perform: perform) {
            VStack(spacing: 14) {
                if flipped {
                    Text(form.text).font(model.hanFont(card.text.count == 1 ? 120 : 60))
                        .lineLimit(3).minimumScaleFactor(0.55)
                } else {
                    Image(systemName: "waveform").font(.system(size: 64, weight: .light)).foregroundStyle(Color.jade)
                        .accessibilityHidden(true)
                    Text(context?.instruction ?? prompt.focus).font(.book(22)).multilineTextAlignment(.center).padding(.horizontal, 10)
                }
            }.frame(maxWidth: .infinity, minHeight: 160)
        }
        WordFlow(gap: 12, centered: true) {
            Button { model.say(spoken) } label: {
                Label("Play", systemImage: "speaker.wave.2.fill").frame(minWidth: 110, minHeight: 46)
            }.buttonStyle(.borderedProminent).tint(.jade).accessibilityIdentifier("card.play")
            Button { model.say(spoken, slowly: true) } label: {
                Label("Slowly", systemImage: "tortoise").frame(minHeight: 46)
            }.buttonStyle(.bordered).tint(.jade)
        }
        if !flipped {
            HintShelf(item: item, context: context?.word, position: context?.index,
                      usage: .listening, requested: { help.insert($0) })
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
    @State private var trace = WritingRound()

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
            if !card.skill.isWriting { ShortPractice(key: item.text, context: context) }
            let note = context.flatMap { model.library.items[$0.word]?.note } ?? item.note
            if printed != item.text { LabelLine("Simplified reading tip") }
            Text(note).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
            if let brush, !card.skill.isWriting {
                if tracing {
                    VStack(alignment: .leading, spacing: 8) {
                        LabelLine("Writing practice", tint: .jade)
                        Text("This comparison leaves your writing date alone.")
                            .font(.footnote).foregroundStyle(Color.secondaryInk)
                        if let result = trace.result {
                            WritingResult(brush: brush, lines: trace.lines, result: result)
                            Button("Try again") { trace.restart() }
                                .buttonStyle(ReadingAction()).accessibilityIdentifier("card.traceRetry")
                        } else {
                            WritingPad(lines: $trace.lines, ghost: brush)
                            Button("Compare strokes") { trace.check(brush) }
                                .buttonStyle(ReadingAction())
                                .disabled(!trace.canCheck).opacity(trace.canCheck ? 1 : 0.5)
                                .accessibilityIdentifier("card.traceCheck")
                        }
                    }
                } else {
                    InkStudy(text: printed, brush: brush, selected: $selected, step: $step, reveal: {})
                        .frame(maxWidth: 240).frame(maxWidth: .infinity)
                }
                HStack {
                    Button { tracing.toggle(); trace = WritingRound() } label: {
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
                .walk("card.explore") { model.open(item.text, within: context?.word, at: context?.index) }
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
                Text(model.writingInProgress
                     ? "Finishing discards this drawing. Your grades stay saved."
                     : "Your grades are saved. You can leave this card without rating it.")
            }
    }

    private func pause() {
        if let began { elapsed += began.duration(to: .now) }
        began = nil
    }
}
