import SwiftUI
import HanziKit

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
    @State private var queue = [String]()
    @State private var position = 0
    @State private var revealed = false
    @State private var promptEnglish = false
    @State private var practicing = false

    private var personal: Bool { topic?.isPrivate ?? false }
    private var record: CourseRecord { model.course.record(personal) }

    private var results: [CourseWord] {
        let scoped = Taiwan.words.filter {
            $0.topic.isPrivate == personal && (topic == nil || $0.topic == topic)
                && (!savedOnly || record.savedWords.contains($0.id))
        }
        return search.isEmpty ? scoped : scoped.filter { $0.line.matches(search) }
    }

    var body: some View {
        Page(gap: 15) {
            TopBar(topic?.title ?? "Word bank") {}
        } content: {
            if practicing {
                review
            } else {
                let words = results
                let scope = Set(words.map(\.id))
                let due = record.vocabulary(in: topic).filter { scope.contains($0.id) }
                HStack {
                    Image(systemName: "magnifyingglass").foregroundStyle(Color.secondaryInk)
                    TextField("Either script, English, pinyin, or Zhuyin", text: $search)
                        .autocorrectionDisabled().textInputAutocapitalization(.never)
                        .privacySensitive(personal).accessibilityIdentifier("bank.search")
                    if !search.isEmpty { Tool("xmark.circle.fill", "Clear", "bank.clear") { search = "" } }
                }.padding(.horizontal, 13).frame(minHeight: 50).background(Color.wash, in: RoundedRectangle(cornerRadius: 12))
                Toggle("Saved terms only", isOn: $savedOnly).tint(.jade)
                if !due.isEmpty {
                    Picker("Direction", selection: $promptEnglish) {
                        Text("Read").tag(false)
                        Text("Say it").tag(true)
                    }.pickerStyle(.segmented)
                    Button { begin(due) } label: {
                        Label(due.count == 1 ? "Practice 1 term" : "Practice \(min(10, due.count)) terms", systemImage: "rectangle.on.rectangle.angled")
                    }.buttonStyle(ReadingAction(fill: .jade)).accessibilityIdentifier("bank.practice")
                    Text("Due terms first, then saved or new words. This word bank has its own review dates.")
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
            PhrasePanel(line: line, heading: word.topic.title)
            if let date = record.due(word.id) {
                Text("Review \(date.formatted(date: .abbreviated, time: .shortened))")
                    .font(.footnote).foregroundStyle(Color.secondaryInk)
            }
            let scenes = Taiwan.scenes(in: word.topic).filter { scene in
                scene.turns.contains { $0.traditional.contains(line.traditional) }
            }
            if let scene = scenes.first {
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
                Text(promptEnglish ? line.english : line.face(model.preferences.order))
                    .font(promptEnglish ? .book(31) : model.hanFont(47))
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, minHeight: 190)
                    .padding(16).background(Color.slip, in: RoundedRectangle(cornerRadius: 18))
                Button("Show answer") { revealed = true }.buttonStyle(ReadingAction(fill: .jade))
                    .accessibilityIdentifier("bank.reveal")
            } else {
                PhrasePanel(line: line)
                if record.isDue(word.id) {
                    CourseRatings { choice in
                        if model.course.submit(personal, { $0.rate(word, choice) }) { next() }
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
    private let sections = ["Understand", "Getting around", "Urgent help", "Clinic", "Appointments", "Family"]

    var body: some View {
        Page(gap: 15) {
            TopBar("Help me say it") {}
        } content: {
            if let line {
                PhrasePanel(line: line, large: true, pronunciation: false)
                Button("Choose another phrase") { model.stopSpeaking(); self.line = nil }
                    .buttonStyle(ReadingAction(fill: .jade))
                if section >= 2 {
                    Text("Ask staff for qualified interpretation before decisions, test results, or consent.")
                        .font(.footnote).foregroundStyle(Color.secondaryInk)
                }
            } else {
                WordFlow(gap: 7, lineGap: 5) {
                    ForEach(sections.indices, id: \.self) { i in
                        Button {
                            model.stopSpeaking()
                            section = i
                        } label: {
                            Text(sections[i]).font(.subheadline.weight(.medium))
                                .frame(minHeight: 44).padding(.horizontal, 13)
                                .foregroundStyle(section == i ? Color.paper : Color.ink)
                                .background(section == i ? Color.jade : Color.wash, in: Capsule())
                        }.buttonStyle(.plain).accessibilityAddTraits(section == i ? .isSelected : [])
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
                    Rule()
                }
            }
        }.privacySensitive().onDisappear { model.stopSpeaking() }
    }
}
