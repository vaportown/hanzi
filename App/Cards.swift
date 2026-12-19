import SwiftUI
import HanziKit

/// Preferences for flashcards, kept on this device. Views that show them also
/// declare matching `@AppStorage` keys so they refresh after a change.
struct CardPreferences {
    var newPerDay = 8
    var listening = true
    var writing = false
    var words = true
    var speak = true

    static var current: CardPreferences {
        let defaults = UserDefaults.standard
        var value = CardPreferences()
        if let n = defaults.object(forKey: "cards.new") as? Int { value.newPerDay = n }
        if let b = defaults.object(forKey: "cards.listen") as? Bool { value.listening = b }
        if let b = defaults.object(forKey: "cards.write") as? Bool { value.writing = b }
        if let b = defaults.object(forKey: "cards.words") as? Bool { value.words = b }
        if let b = defaults.object(forKey: "cards.speak") as? Bool { value.speak = b }
        return value
    }

    func options(source: DeckOptions.Source = .walk, writingOnly: Bool = false) -> DeckOptions {
        var skills: Set<Skill> = writingOnly ? [.write] : [.read]
        if !writingOnly && listening { skills.insert(.listen) }
        if !writingOnly && writing { skills.insert(.write) }
        return DeckOptions(newPerDay: newPerDay, skills: skills, words: words, source: source)
    }
}

enum StudyKind: String, Hashable {
    case daily, saved, writing

    var title: String {
        switch self {
        case .daily: "Today’s cards"
        case .saved: "Saved cards"
        case .writing: "Writing"
        }
    }
}

struct CardsScreen: View {
    @Environment(ReaderModel.self) private var model
    @State private var settings = false
    @AppStorage("cards.new") private var newPerDay = 8
    @AppStorage("cards.listen") private var listening = true
    @AppStorage("cards.write") private var writing = false
    @AppStorage("cards.words") private var words = true
    private var preferences: CardPreferences {
        CardPreferences(newPerDay: newPerDay, listening: listening, writing: writing, words: words)
    }

    var body: some View {
        Page {
            TopBar("Cards", root: true) {
                SearchTool()
                Tool("slider.horizontal.3", "Card settings", "cards.settings") { settings = true }
            }
        } content: {
            TimelineView(.periodic(from: .now, by: 60)) { clock in
                let book = model.notebook
                let library = model.library
                let daily = Deck.queue(book, in: library, options: preferences.options(), at: clock.date)
                let fresh = daily.filter(\.isNew).count
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 12) {
                        LabelLine("Today", tint: .jade)
                        if daily.isEmpty {
                            Text("All caught up").font(.book(30))
                            Text(upcoming(book, now: clock.date)).foregroundStyle(Color.secondaryInk)
                        } else {
                            HStack(alignment: .firstTextBaseline, spacing: 18) {
                                count(daily.count - fresh, "to review")
                                count(fresh, "new")
                            }
                            breakdown(daily)
                        }
                        Button {
                            model.route.append(.study(.daily))
                        } label: {
                            Label(daily.isEmpty ? "Nothing due" : "Start", systemImage: "rectangle.on.rectangle.angled")
                        }
                        .buttonStyle(ReadingAction(fill: daily.isEmpty ? .secondaryInk : .jade))
                        .disabled(daily.isEmpty)
                        .accessibilityIdentifier("cards.start")
                    }
                    .padding(18).background(Color.slip, in: RoundedRectangle(cornerRadius: 16))

                    Text("Each card starts with the Hanzi alone. Hints are there if you ask, and nothing is shown until you flip it.")
                        .font(.subheadline).foregroundStyle(Color.secondaryInk)

                    LabelLine("Practice another way")
                    let writing = Deck.queue(book, in: library, options: preferences.options(writingOnly: true), at: clock.date)
                    shortcut("Write from memory", detail: writing.isEmpty
                             ? "Writing cards open once a character settles in reading."
                             : "\(writing.count) ready. Draw with a finger or Apple Pencil.",
                             icon: "pencil.and.scribble", key: "cards.writing", enabled: !writing.isEmpty) {
                        model.route.append(.study(.writing))
                    }
                    Rule()
                    let saved = Deck.queue(book, in: library, options: preferences.options(source: .saved), at: clock.date)
                    shortcut("Saved cards", detail: book.saved.isEmpty
                             ? "Bookmark a word or character to add it here."
                             : (saved.isEmpty ? "Nothing due from your bookmarks." : "\(saved.count) from your bookmarks."),
                             icon: "bookmark", key: "cards.saved", enabled: !saved.isEmpty) {
                        model.route.append(.study(.saved))
                    }
                    Rule()
                    practiceTotals(book)
                }
            }
        }
        .sheet(isPresented: $settings) { CardSettings().presentationDetents([.medium, .large]) }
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
        let next = Skill.allCases.flatMap { book.practicing($0).values }.filter { $0 > now }.min()
        guard let next else { return "Start the walk to add new cards, or raise the daily amount in settings." }
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .full
        return "The next card returns " + formatter.localizedString(for: next, relativeTo: now) + "."
    }

    private func shortcut(_ title: String, detail: String, icon: String, key: String, enabled: Bool,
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
                if enabled { Image(systemName: "chevron.right").font(.caption.weight(.semibold)) }
            }
            .foregroundStyle(enabled ? Color.ink : Color.secondaryInk)
            .frame(minHeight: 56).contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(!enabled).accessibilityIdentifier(key)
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
    @AppStorage("cards.speak") private var speak = true
    @AppStorage("lists.readings") private var listReadings = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("New cards a day", selection: $newPerDay) {
                        ForEach([0, 3, 5, 8, 12, 20], id: \.self) { Text("\($0)").tag($0) }
                    }
                    Toggle("Add words after their characters", isOn: $words)
                } footer: {
                    Text("New characters follow the walk, from 饭 onward.")
                }
                Section {
                    Toggle("Listening cards", isOn: $listening)
                    Toggle("Writing cards every day", isOn: $writing)
                } header: {
                    Text("Ways of knowing")
                } footer: {
                    Text("A character joins listening and writing once you read it reliably. Leave daily writing off and use Write from memory when you feel like it.")
                }
                Section {
                    Toggle("Say the answer when a card turns", isOn: $speak)
                    Toggle("Show pinyin and meaning in lists", isOn: $listReadings)
                } footer: {
                    Text("Lists in Explore and Places show only Hanzi unless you turn this on.")
                }
            }
            .tint(.jade)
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
    @State private var pad = CGRect.zero
    @State private var extra = 0
    @State private var tick = 0
    private let preferences = CardPreferences.current

    private var options: DeckOptions {
        preferences.options(source: kind == .saved ? .saved : .walk, writingOnly: kind == .writing)
    }

    /// Five more in total: new reading cards, or new writing cards when writing.
    private var more: DeckOptions {
        var options = options
        options.skills = kind == .writing ? [.write] : [.read]
        options.newPerDay += extra
        return options
    }

    var body: some View {
        VStack(spacing: 0) {
            TopBar(kind.title) {
                if index < queue.count {
                    Text("\(finished + 1) of \(finished + queue.count - index)")
                        .font(.subheadline.monospacedDigit()).foregroundStyle(Color.secondaryInk)
                        .padding(.trailing, 8).accessibilityIdentifier("study.progress")
                }
            }
            if tick >= 0, index < queue.count, !waiting(queue[index]), let item = model.library.items[queue[index].text] {
                let card = queue[index]
                ScrollView {
                    let regular = width == .regular
                    let layout = regular ? AnyLayout(HStackLayout(alignment: .top, spacing: 28))
                        : AnyLayout(VStackLayout(spacing: 22))
                    layout {
                        CardFront(card: card, item: item, flipped: flipped, lines: $lines, pad: $pad, attempt: attempt)
                            .frame(maxWidth: regular ? 460 : .infinity)
                        if flipped {
                            CardBack(card: card, item: item)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .transition(.opacity)
                        }
                    }
                    .padding(.horizontal, 22).padding(.vertical, 12)
                    .frame(maxWidth: regular ? 1100 : .infinity)
                    .frame(maxWidth: .infinity)
                }
                .scrollIndicators(.hidden)
                .id(card.id + String(finished))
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
            queue = Deck.queue(model.notebook, in: model.library, options: options)
            prompt()
        }
        #if DEBUG && targetEnvironment(simulator)
        .onChange(of: queue, initial: true) { _, next in Walk.study = Array(next.dropFirst(index)) }
        .onChange(of: attempt) { _, next in Walk.written = next }
        .walk("card.flip") { flip() }
        .walk("card.good") { rate(.good) }
        .walk("card.sample") {
            if index < queue.count, let brush = model.library.brush(for: queue[index].text) {
                lines = brush.sketch(in: pad)
            }
        }
        #endif
    }

    private func prompt() {
        guard index < queue.count else { return }
        if queue[index].skill == .listen { model.say(queue[index].text) }
    }

    private func flip() {
        guard index < queue.count, !flipped else { return }
        let card = queue[index]
        if card.skill == .write, let brush = model.library.brush(for: card.text) {
            attempt = brush.compare(lines, in: pad)
        }
        withAnimation(.easeOut(duration: 0.18)) { flipped = true }
        if preferences.speak && card.skill != .listen { model.say(card.text) }
        if !model.notebook.seen.contains(card.text) { model.record(Mark(card.text, "reveal")) }
    }

    private func rate(_ choice: Recall) {
        guard index < queue.count, flipped else { return }
        let card = queue[index]
        guard model.record(Mark(card.text, card.skill.action, value: choice.rawValue)) else { return }
        // Learning steps return within the session, a few cards later.
        if let due = model.notebook.nextReview(of: card.text, skill: card.skill),
           due < Date.now.addingTimeInterval(20 * 60) {
            queue.append(Flashcard(card.text, card.skill))
        }
        model.stopSpeaking()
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
        guard !card.isNew, let due = model.notebook.nextReview(of: card.text, skill: card.skill) else { return false }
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
            if flipped {
                let preview = model.notebook.preview(card.text, now: .now, skill: card.skill)
                Text(card.skill == .write ? "How well did you write it?" : "How easily did you know it?")
                    .font(.footnote).foregroundStyle(Color.secondaryInk)
                HStack(spacing: 6) {
                    ForEach(Recall.allCases, id: \.self) { choice in
                        let suggested = attempt?.suggestion == choice
                        Button { rate(choice) } label: {
                            VStack(spacing: 3) {
                                Text(choice.title).font(.subheadline.weight(.semibold))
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
                 : "\(finished) \(finished == 1 ? "card" : "cards") studied. Each one comes back when it’s due.")
                .multilineTextAlignment(.center).foregroundStyle(Color.secondaryInk)
            if kind != .saved {
                Button {
                    extra += 5
                    let fresh = Deck.fresh(model.notebook, in: model.library, options: more)
                    queue += fresh.filter { card in !queue[index...].contains { $0.id == card.id } }
                    advance()
                } label: { Label("Learn 5 more", systemImage: "plus") }
                    .buttonStyle(ReadingAction()).frame(maxWidth: 320)
                    .accessibilityIdentifier("study.more")
            }
            Button("Back to cards") { dismiss() }.frame(minHeight: 44)
            Spacer()
        }
        .padding(28).frame(maxWidth: .infinity)
    }
}

/// The question side. It never shows pinyin or a meaning unless the card
/// asks for the character from them.
struct CardFront: View {
    let card: Flashcard
    let item: Reading
    let flipped: Bool
    @Binding var lines: [[CGPoint]]
    @Binding var pad: CGRect
    let attempt: Handwriting?
    @Environment(ReaderModel.self) private var model
    @State private var context = false

    var body: some View {
        VStack(spacing: 16) {
            HStack {
                Label(card.skill.title, systemImage: symbol).font(.caption.weight(.bold))
                    .foregroundStyle(Color.jade)
                if card.isNew {
                    Text("NEW").font(.caption2.weight(.heavy)).tracking(1.2).foregroundStyle(Color.vermilion)
                }
                Spacer()
            }
            switch card.skill {
            case .read: reading
            case .listen: listening
            case .write: writing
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

    private var word: String? {
        guard card.text.count == 1 else { return nil }
        return model.library.uses[card.text]?.first { $0.count > 1 && $0.count <= 6 }
    }

    @ViewBuilder private var reading: some View {
        Text(card.text)
            .font(.chinese(card.text.count == 1 ? 150 : (card.text.count <= 3 ? 76 : 50)))
            .lineLimit(card.text.count > 6 ? 3 : 1).minimumScaleFactor(0.4)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, minHeight: 230)
            .background(Color.slip, in: RoundedRectangle(cornerRadius: 18))
            .overlay { RoundedRectangle(cornerRadius: 18).stroke(Color.rule, lineWidth: 0.7) }
            .accessibilityIdentifier("card.text")
        if !flipped { hints(sound: true) }
    }

    @ViewBuilder private var listening: some View {
        VStack(spacing: 14) {
            if flipped {
                Text(card.text).font(.chinese(card.text.count == 1 ? 120 : 60))
                    .lineLimit(1).minimumScaleFactor(0.4)
            } else {
                Image(systemName: "waveform").font(.system(size: 64, weight: .light)).foregroundStyle(Color.jade)
                    .accessibilityHidden(true)
                Text("What did you hear?").font(.book(22))
            }
            HStack(spacing: 12) {
                Button { model.say(card.text) } label: {
                    Label("Play", systemImage: "speaker.wave.2.fill").frame(minWidth: 110, minHeight: 46)
                }.buttonStyle(.borderedProminent).tint(.jade).accessibilityIdentifier("card.play")
                Button { model.say(card.text, slowly: true) } label: {
                    Label("Slowly", systemImage: "tortoise").frame(minHeight: 46)
                }.buttonStyle(.bordered).tint(.jade)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 230)
        .background(Color.slip, in: RoundedRectangle(cornerRadius: 18))
        .overlay { RoundedRectangle(cornerRadius: 18).stroke(Color.rule, lineWidth: 0.7) }
        if !flipped { hints(sound: false) }
    }

    @ViewBuilder private var writing: some View {
        VStack(spacing: 6) {
            Text(item.meaning).font(.book(28)).multilineTextAlignment(.center)
            HStack(spacing: 10) {
                Text(item.reading).font(.title3).foregroundStyle(Color.jade)
                Button { model.say(card.text) } label: {
                    Image(systemName: "speaker.wave.2").frame(width: 44, height: 44)
                }.buttonStyle(.plain).foregroundStyle(Color.jade).accessibilityLabel("Hear it")
            }
            if let word {
                Text(word.replacingOccurrences(of: card.text, with: "〇")).font(.chinese(26))
                    .accessibilityLabel("In the word " + (model.library.items[word]?.reading ?? ""))
            }
        }
        if let brush = model.library.brush(for: card.text) {
            if flipped, let attempt {
                WritingResult(brush: brush, lines: lines, pad: pad, result: attempt)
            } else {
                WritingPad(lines: $lines, pad: $pad)
            }
        }
    }

    @ViewBuilder private func hints(sound: Bool) -> some View {
        let picture = model.library.picture(for: card.text, within: word, at: nil).flatMap { $0.drawable ? $0 : nil }
        HStack(spacing: 12) {
            if sound {
                Button { model.say(card.text) } label: {
                    Label("Hear", systemImage: "ear").frame(minHeight: 44)
                }.foregroundStyle(Color.jade).accessibilityIdentifier("card.hear")
            }
            if let picture { PictureButton(picture: picture, forWord: picture.subject != card.text).id(card.id) }
            if let word {
                Button { context.toggle() } label: {
                    if context {
                        Highlight(word, match: card.text).font(.chinese(22)).frame(minHeight: 44)
                    } else {
                        Label("In a word", systemImage: "text.word.spacing").frame(minHeight: 44)
                    }
                }.foregroundStyle(Color.jade).accessibilityIdentifier("card.context")
                    .walk("card.context") { context = true }
            }
        }
        .font(.subheadline.weight(.medium))
        .lineLimit(1).minimumScaleFactor(0.75)
    }
}

/// The answer side: everything known about the text at once.
struct CardBack: View {
    let card: Flashcard
    let item: Reading
    @Environment(ReaderModel.self) private var model
    @State private var selected: Int?
    @State private var step: Int?
    @State private var tracing = false
    @State private var traced = [[CGPoint]]()
    @State private var tracePad = CGRect.zero

    var body: some View {
        let brush = item.kind == .character ? model.library.brush(for: item.text) : nil
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .center, spacing: 16) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.displayReading).font(.title2.weight(.medium)).foregroundStyle(Color.jade)
                        .accessibilityIdentifier("card.reading")
                    Text(item.meaning).font(.book(item.meaning.count > 26 ? 22 : 27))
                        .fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("card.meaning")
                }
                Spacer(minLength: 4)
                Tool("speaker.wave.2", "Hear Mandarin", "card.say") { model.say(item.text) }
                    .foregroundStyle(Color.jade).background(Color.jade.opacity(0.1), in: Circle())
            }
            Text(item.note).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
            if let brush, card.skill != .write {
                if tracing {
                    VStack(alignment: .leading, spacing: 8) {
                        LabelLine("Trace it from memory", tint: .jade)
                        WritingPad(lines: $traced, pad: $tracePad, ghost: nil)
                        if !traced.isEmpty {
                            let result = brush.compare(traced, in: tracePad)
                            Text(WritingResult.describe(result)).font(.footnote).foregroundStyle(Color.secondaryInk)
                        }
                    }
                } else {
                    InkStudy(text: item.text, brush: brush, selected: $selected, step: $step, reveal: {})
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
                    PartsPanel(text: item.text, brush: brush, selected: $selected, step: $step, contextualReading: nil)
                }
            } else if item.kind != .character {
                letters
            }
            if let example = item.example { InConversation(item: item, example: example) }
            uses
            HStack(spacing: 10) {
                Button { model.open(item.text) } label: {
                    Label("Explore", systemImage: "book.pages").frame(maxWidth: .infinity, minHeight: 44)
                }.buttonStyle(.bordered).tint(.jade).accessibilityIdentifier("card.explore")
                Button { model.save(item.text) } label: {
                    let saved = model.notebook.saved.contains(item.text)
                    Label(saved ? "Saved" : "Save", systemImage: saved ? "bookmark.fill" : "bookmark")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }.buttonStyle(.bordered).tint(.jade)
            }
        }
        .onAppear {
            // Highlight the first part only when there is more than one.
            if selected == nil, let brush, brush.parts.count > 1 { selected = 0 }
        }
    }

    @ViewBuilder private var letters: some View {
        VStack(spacing: 0) {
            ForEach(item.letters.indices, id: \.self) { i in
                HStack(spacing: 14) {
                    Text(item.letters[i]).font(.chinese(30))
                    Text(item.syllables.indices.contains(i) ? item.syllables[i] : "").foregroundStyle(Color.jade)
                    Spacer()
                    Text(model.library.meaning(of: item, at: i)).font(.subheadline).multilineTextAlignment(.trailing)
                }.padding(.vertical, 7)
                Rule()
            }
        }
    }

    @ViewBuilder private var uses: some View {
        let related = (item.kind == .character ? model.library.uses[item.text] ?? [] : model.library.inside(item.text))
            .filter { $0 != item.text }.prefix(4)
        if !related.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                LabelLine(item.kind == .character ? "In words" : "Words inside")
                ForEach(Array(related), id: \.self) { term in
                    if let entry = model.library.items[term] {
                        HStack(spacing: 12) {
                            Highlight(term, match: item.text).font(.chinese(22))
                            Spacer()
                            VStack(alignment: .trailing, spacing: 1) {
                                Text(entry.displayReading).font(.footnote).foregroundStyle(Color.jade)
                                Text(entry.meaning).font(.caption).foregroundStyle(Color.secondaryInk)
                            }.multilineTextAlignment(.trailing)
                        }.padding(.vertical, 5)
                    }
                }
            }
        }
    }
}

/// A square practice grid. Strokes are recorded in the pad's own coordinates.
struct WritingPad: View {
    @Binding var lines: [[CGPoint]]
    @Binding var pad: CGRect
    var ghost: Brush? = nil
    @State private var current = [CGPoint]()

    var body: some View {
        VStack(spacing: 8) {
            GeometryReader { proxy in
                let size = proxy.size
                Canvas { context, size in
                    Grid.draw(in: &context, size: size)
                    if let ghost {
                        let t = ghost.transform(in: CGRect(origin: .zero, size: size).insetBy(dx: 18, dy: 18))
                        for path in ghost.paths { context.fill(Path(path).applying(t), with: .color(.jade.opacity(0.13))) }
                    }
                    let width = max(5, size.width * 0.04)
                    for line in lines + [current] { Self.stroke(line, in: &context, width: width, color: .ink) }
                }
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .local)
                    .onChanged { value in current.append(value.location) }
                    .onEnded { _ in
                        if !current.isEmpty { lines.append(current) }
                        current = []
                    })
                .onAppear { pad = CGRect(origin: .zero, size: size).insetBy(dx: 18, dy: 18) }
                .onChange(of: size) { _, new in pad = CGRect(origin: .zero, size: new).insetBy(dx: 18, dy: 18) }
            }
            .aspectRatio(1, contentMode: .fit)
            .frame(maxWidth: 360)
            .background(Color.slip, in: RoundedRectangle(cornerRadius: 14))
            .overlay { RoundedRectangle(cornerRadius: 14).stroke(Color.rule, lineWidth: 0.8) }
            .accessibilityLabel("Writing area")
            .accessibilityHint("Draw the character one stroke at a time")
            .accessibilityIdentifier("card.pad")
            HStack(spacing: 18) {
                Button { _ = lines.popLast() } label: { Label("Undo", systemImage: "arrow.uturn.backward") }
                    .disabled(lines.isEmpty)
                Button { lines = [] } label: { Label("Clear", systemImage: "trash") }
                    .disabled(lines.isEmpty)
                Spacer()
                Text("\(lines.count) \(lines.count == 1 ? "stroke" : "strokes")").monospacedDigit()
                    .foregroundStyle(Color.secondaryInk)
            }
            .font(.subheadline.weight(.medium)).foregroundStyle(Color.jade)
            .frame(maxWidth: 360, minHeight: 40)
        }
        .frame(maxWidth: .infinity)
    }

    static func stroke(_ line: [CGPoint], in context: inout GraphicsContext, width: CGFloat, color: Color) {
        guard let first = line.first else { return }
        if line.count == 1 {
            context.fill(Path(ellipseIn: CGRect(x: first.x - width / 2, y: first.y - width / 2, width: width, height: width)),
                         with: .color(color))
            return
        }
        var path = Path()
        path.move(to: first)
        for p in line.dropFirst() { path.addLine(to: p) }
        context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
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
    let pad: CGRect
    let result: Handwriting

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                panel("Yours") { context, size in
                    let scale = size.width / max(1, pad.width + 36)
                    let moved = lines.map { $0.map { CGPoint(x: $0.x * scale, y: $0.y * scale) } }
                    for line in moved { WritingPad.stroke(line, in: &context, width: max(3, size.width * 0.04), color: .ink) }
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
