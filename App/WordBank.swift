import SwiftUI
import HanziKit

/// A word and its sentence share a single answer area. Keep the target in
/// the heading while reading an example and reset to the word on each turn.
struct WordPanel: View {
    @Environment(ReaderModel.self) private var model
    let word: CourseWord
    var heading: String?
    @State private var expanded: String?

    var body: some View {
        if let example = word.sentence {
            let showing = expanded == word.id
            let label = word.line.face(model.preferences.order)
            let toggle = {
                model.stopSpeaking()
                expanded = showing ? nil : word.id
            }
            Button(action: toggle) {
                Label(showing ? "Back to " + label : "In a sentence",
                      systemImage: showing ? "arrow.uturn.backward" : "text.bubble")
                    .frame(minHeight: 44)
            }
            .accessibilityIdentifier("bank.sentence").foregroundStyle(Color.jade)
            .walk("bank.sentence", toggle)
            PhrasePanel(line: showing ? example : word.line,
                        heading: showing ? label + " · " + word.line.english : heading)
                .id(showing)
        } else {
            PhrasePanel(line: word.line, heading: heading)
        }
    }
}

struct WordBank: View {
    @Environment(ReaderModel.self) private var model
    let topic: Topic?

    init(topic: Topic? = nil, search: String = "") {
        self.topic = topic
        _search = State(initialValue: search)
    }
    @State private var search = ""
    @State private var selected: String?
    @State private var savedOnly = false
    @State private var includeMore = false
    @State private var queue = [String]()
    @State private var position = 0
    @State private var revealed = false
    @State private var promptEnglish = false
    @State private var prior: UUID?
    @State private var practicing = false

    private func reveal(_ word: CourseWord) {
        guard !revealed else { return }
        prior = record.revision(word.id)
        revealed = true
    }

    private var personal: Bool { topic?.isPrivate ?? false }
    private var record: CourseRecord { model.course.record(personal) }

    private var results: [CourseWord] {
        record.terms(in: topic, search: search, savedOnly: savedOnly, includeMore: includeMore)
    }

    var body: some View {
        Page(gap: 15) {
            TopBar(topic?.title ?? "Word bank") {}
        } content: {
            if practicing {
                review
            } else {
                let words = results
                let due = record.ready(words)
                HStack {
                    Image(systemName: "magnifyingglass").foregroundStyle(Color.secondaryInk)
                    TextField("Either script, English, pinyin, or Zhuyin", text: $search)
                        .autocorrectionDisabled().textInputAutocapitalization(.never)
                        .privacySensitive(personal).accessibilityIdentifier("bank.search")
                    if !search.isEmpty { Tool("xmark.circle.fill", "Clear", "bank.clear") { search = "" } }
                }.padding(.horizontal, 13).frame(minHeight: 50).background(Color.wash, in: RoundedRectangle(cornerRadius: 12))
                if !savedOnly && search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Picker("Vocabulary", selection: $includeMore) {
                        Text("Basics").tag(false)
                        Text("All terms").tag(true)
                    }.pickerStyle(.segmented).accessibilityIdentifier("bank.range")
                        .walk("bank.expand") { includeMore = true }
                        .walk("bank.basics") { includeMore = false }
                }
                Toggle("Saved terms only", isOn: $savedOnly).tint(.jade)
                if !due.isEmpty {
                    Picker("Direction", selection: $promptEnglish) {
                        Text("Read").tag(false)
                        Text("Say it").tag(true)
                    }.pickerStyle(.segmented)
                    Button { begin(due) } label: {
                        Label(due.count == 1 ? "Practice 1 term" : "Practice \(min(10, due.count)) terms", systemImage: "rectangle.on.rectangle.angled")
                    }.buttonStyle(ReadingAction(fill: .jade)).accessibilityIdentifier("bank.practice")
                        .walk("bank.practice") { begin(due) }
                    Text("Due terms come first. Search and saved lists include all terms in this bank.")
                        .font(.footnote).foregroundStyle(Color.secondaryInk)
                } else if !words.isEmpty {
                    Text("These terms are all caught up. Tap any word to compare and listen.").foregroundStyle(Color.secondaryInk)
                }
                LabelLine(words.count == 1 ? "1 term" : "\(words.count) terms", tint: .jade)
                if words.isEmpty {
                    ContentUnavailableView("No matching words", systemImage: "text.magnifyingglass",
                                           description: Text(savedOnly ? "Try all terms or save a word first." : "Try a shorter search."))
                }
                LazyVStack(alignment: .leading, spacing: 10) {
                    ForEach(words) { word in
                        row(word)
                        Rule()
                    }
                }
            }
        }
        .onChange(of: search) { selected = nil; model.stopSpeaking() }
        .onChange(of: includeMore) { selected = nil; model.stopSpeaking() }
        .onChange(of: savedOnly) { selected = nil; model.stopSpeaking() }
        .onDisappear { model.stopSpeaking() }
    }

    @ViewBuilder private func row(_ word: CourseWord) -> some View {
        let line = word.line
        HStack(spacing: 8) {
            Button {
                model.stopSpeaking()
                selected = selected == word.id ? nil : word.id
            } label: {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(line.traditional).font(.custom("Songti TC", size: 25, relativeTo: .title3))
                            .environment(\.locale, Locale(identifier: "zh-Hant-TW"))
                        Text(line.english).font(.subheadline).foregroundStyle(Color.secondaryInk)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: selected == word.id ? "chevron.up" : "chevron.down")
                        .font(.caption).foregroundStyle(Color.secondaryInk)
                }.frame(minHeight: 54).contentShape(Rectangle())
            }.buttonStyle(.plain).multilineTextAlignment(.leading)
            let saved = record.savedWords.contains(word.id)
            Tool(saved ? "bookmark.fill" : "bookmark", saved ? "Remove from this list" : "Save in this list", "bank.save") {
                model.course.edit(personal) { $0.save(word) }
            }.foregroundStyle(Color.jade)
        }
        if selected == word.id {
            WordPanel(word: word, heading: word.topic.title)
            if let date = record.due(word.id) {
                Text("Review \(date.formatted(date: .abbreviated, time: .shortened))")
                    .font(.footnote).foregroundStyle(Color.secondaryInk)
            }
            if let scene = record.example(for: word) {
                Button {
                    model.route.append(.conversation(scene.id, personal))
                } label: { Label(scene.title, systemImage: "bubble.left.and.bubble.right").frame(minHeight: 44) }
                    .foregroundStyle(Color.jade)
            }
        }
    }

    private func begin(_ words: [CourseWord]) {
        model.stopSpeaking()
        queue = words.prefix(10).map(\.id)
        position = 0
        revealed = false
        practicing = true
    }

    @ViewBuilder private var review: some View {
        if queue.indices.contains(position), let word = Taiwan.word(queue[position], privateStudy: personal) {
            let line = word.line
            LabelLine("\(position + 1) of \(queue.count)", tint: .jade)
            if !revealed {
                Text(promptEnglish ? word.speakingPrompt : line.face(model.preferences.order))
                    .font(promptEnglish ? .book(31) : model.hanFont(47))
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, minHeight: 190)
                    .padding(16).background(Color.slip, in: RoundedRectangle(cornerRadius: 18))
                Button("Show answer") { reveal(word) }.buttonStyle(ReadingAction(fill: .jade))
                    .accessibilityIdentifier("bank.reveal")
                    .walk("bank.reveal") { reveal(word) }
            } else {
                WordPanel(word: word)
                if record.isDue(word.id), prior == record.revision(word.id) {
                    CourseRatings { choice in
                        if model.course.submit(personal, { $0.revision(word.id) == prior && $0.rate(word, choice) }) {
                            next()
                        }
                    }
                }
            }
            Button("Skip without grading") { next() }.frame(minHeight: 44).foregroundStyle(Color.jade)
        } else {
            Label("End of this set", systemImage: "checkmark.circle").font(.book(25))
        }
        Button("Back to words") { practicing = false; model.stopSpeaking() }
            .buttonStyle(.bordered).tint(.jade)
    }

    private func next() {
        model.stopSpeaking()
        position += 1
        revealed = false
    }
}

struct CourseRatings: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.horizontalSizeClass) private var width
    var rate: (Recall) -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            LabelLine("Rate your recall")
            let count = typeSize.isAccessibilitySize ? 1 : width == .regular ? 4 : 2
            Grid(horizontalSpacing: 8, verticalSpacing: 8) {
                ForEach(Array(stride(from: 0, to: Recall.allCases.count, by: count)), id: \.self) { start in
                    GridRow {
                        ForEach(Recall.allCases.dropFirst(start).prefix(count), id: \.self) { choice in
                            Button { rate(choice) } label: {
                                Text(choice.title).font(.headline).frame(maxWidth: .infinity, minHeight: 44)
                            }.buttonStyle(.bordered).tint(choice == .again ? .vermilion : .jade)
                                .accessibilityIdentifier("recall." + choice.title)
                                .walk("recall." + choice.title) { rate(choice) }
                        }
                    }
                }
            }
        }
    }
}

struct HelpPhrases: View {
    @Environment(ReaderModel.self) private var model
    @State private var section = 0
    @State private var line: MandarinLine?
    init(section: Int = 0) { _section = State(initialValue: section) }

    private let sections = ["Understand", "Getting around", "Urgent help", "Clinic", "Appointments", "Family",
                            "Food", "Symptoms", "Pharmacy"]
    private let order = [0, 1, 6, 2, 3, 7, 8, 4, 5]

    var body: some View {
        Page(gap: 15) {
            TopBar("Help me say it") {}
        } content: {
            if let line {
                PhrasePanel(line: line, large: true, pronunciation: false)
                Button("Choose another phrase") { model.stopSpeaking(); self.line = nil }
                    .buttonStyle(ReadingAction(fill: .jade))
                if section >= 2 && section != 6 {
                    Text("Ask staff for qualified interpretation before decisions, test results, or consent.")
                        .font(.footnote).foregroundStyle(Color.secondaryInk)
                }
            } else {
                WordFlow(gap: 7, lineGap: 5) {
                    ForEach(order, id: \.self) { i in
                        Button {
                            model.stopSpeaking()
                            section = i
                        } label: {
                            Text(sections[i]).font(.subheadline.weight(.medium))
                                .frame(minHeight: 44).padding(.horizontal, 13)
                                .foregroundStyle(section == i ? Color.paper : Color.ink)
                                .background(section == i ? Color.jade : Color.wash, in: Capsule())
                        }.buttonStyle(.plain).accessibilityAddTraits(section == i ? .isSelected : [])
                            .accessibilityIdentifier("help.section.\(i)")
                            .walk("help.section.\(i)") { model.stopSpeaking(); section = i }
                    }
                }
                if section == 2 {
                    Text("In Taiwan, call 119 for an ambulance. Give your location to the dispatcher.")
                        .font(.headline).foregroundStyle(Color.vermilion)
                }
                Text("Tap a phrase to show it in large type. Nothing here is saved.")
                    .font(.footnote).foregroundStyle(Color.secondaryInk)
                ForEach(Taiwan.phrases.filter { $0.section == section }) { phrase in
                    Button { line = phrase.line } label: {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(phrase.line.traditional).font(.custom("Songti TC", size: 23, relativeTo: .body))
                                .environment(\.locale, Locale(identifier: "zh-Hant-TW"))
                            Text(phrase.line.english).font(.subheadline).foregroundStyle(Color.secondaryInk)
                        }.multilineTextAlignment(.leading).frame(maxWidth: .infinity, minHeight: 54, alignment: .leading)
                            .contentShape(Rectangle())
                    }.buttonStyle(.plain)
                        .walk("help.show." + phrase.id) { line = phrase.line }
                    Rule()
                }
            }
        }.privacySensitive().onDisappear { model.stopSpeaking() }
    }
}
