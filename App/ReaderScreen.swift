import SwiftUI
import HanziKit

struct ReaderScreen: View {
    let text: String
    let context: String?
    var position: Int? = nil
    var home = false
    var practice = false
    @Environment(ReaderModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.horizontalSizeClass) private var width
    @State private var selected: Int?
    @State private var step: Int?
    @State private var answer: RecallAnchor?
    private var revealed: Bool { answer?.shown == printed }
    @State private var grade: Recall?
    @State private var compared = false
    @State private var assisted = false
    @State private var brush: Brush?

    private var occurrence: Int? {
        context.flatMap { model.library.items[$0]?.position(of: text, at: position) }
    }
    private var printed: String { model.spelling(text, within: context, at: occurrence) }

    var body: some View {
        let library = model.library
        let location = context.flatMap { library.placeFor[$0] } ?? library.placeFor[text]
        let place = location.map { library.places[$0] }
        let item = library.items[text]
        Page(gap: revealed ? 14 : 10, wide: revealed && width == .regular) {
            TopBar(home ? "Hanzi" : item?.kind.title ?? "Explore", root: home) {
                if home && !library.stamps.isEmpty { StampTool() }
                SearchTool()
                SaveTool(text: text)
            }
        } content: {
            if let item {
                if revealed && width == .regular {
                    // iPad: the character and its parts beside everything else.
                    HStack(alignment: .top, spacing: 36) {
                        VStack(alignment: .leading, spacing: 14) {
                            locationLine(item: item, place: place)
                            study(item)
                            meaning(item)
                            parts
                            rating
                        }.frame(maxWidth: 480)
                        VStack(alignment: .leading, spacing: 14) {
                            story(item)
                            connections(item, place: place)
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }
                } else if revealed {
                    locationLine(item: item, place: place)
                    study(item)
                    meaning(item)
                    parts
                    rating
                    story(item)
                    connections(item, place: place)
                } else {
                    locationLine(item: item, place: place)
                    study(item)
                    if item.literal == true { Literally(item: item, guessing: true) }
                    if let place {
                        SceneSlip(place: place, text: text, context: context, position: position)
                    } else if item.kind == .figure {
                        Literally(item: item, guessing: true)
                    } else if item.kind == .idiom {
                        LabelLine("Try reading the four beats aloud")
                        Text("Open the expression for a picture to remember and a moment to use it.")
                            .foregroundStyle(Color.secondaryInk)
                    }
                    if model.notebook.reviewed > 0 { Ambient(excluding: text) }
                    if !practice, let stamp = library.stamp(for: text) {
                        StampLink(stamp: stamp, concealed: true)
                    }
                }
                if !revealed { ReadingSourceLink(key: item.text) }
                next(text, place: place)
            } else {
                ContentUnavailableView("Outside this edition", systemImage: "book.closed",
                                       description: Text("Use search to find another place to start."))
            }
        }
        .modifier(FollowHints())
        .onAppear {
            // Every page starts as a flashcard. Pinyin, meaning and parts
            // appear only after a tap.
            brush = library.writingModel(printed)
        }
        .onChange(of: printed) {
            // The hint closes, but this is the same question. Seeing the
            // answer or asking for help carries through a script round trip.
            if answer != nil { assisted = true }
            answer = nil
            grade = nil
            compared = false
            selected = nil
            step = nil
            brush = library.writingModel(printed)
        }
        .onDisappear { model.stopSpeaking() }
    }

    @ViewBuilder private var parts: some View {
        if let brush {
            PartsPanel(text: printed, brush: brush, selected: $selected, step: $step,
                       contextualReading: contextualReading)
        }
    }

    @ViewBuilder private func story(_ item: Reading) -> some View {
        if let example = item.example { InConversation(item: item, example: example) }
        Origin(item: item)
        ContrastExercise(key: item.text)
    }

    @ViewBuilder private func connections(_ item: Reading, place: Place?) -> some View {
        ReadingSourceLink(key: item.text, offerNew: true)
        if let stamp = model.library.stamp(for: text) {
            StampLink(stamp: stamp)
        }
        if item.kind == .character {
            usesAndFamilies(item, place: place)
        } else {
            wordConnections(item)
        }
    }

    @ViewBuilder private var rating: some View {
        if compared {
            Text("First comparison. Your review date stays the same.")
                .font(.subheadline).foregroundStyle(Color.secondaryInk)
                .accessibilityIdentifier("reader.firstForm")
        } else if let answer {
            RecallPanel(text: text, answer: answer, assisted: assisted, grade: $grade)
        }
    }

    private func reveal() {
        guard !revealed else { return }
        if selected == nil, let brush { selected = brush.parts.indices.first }
        if model.library.supportsForms, model.formPractice.firstComparison(text, shown: printed,
                hasPriorGrade: model.notebook.lastReview(of: text) != nil) {
            compared = true
            model.rememberForm(text, shown: printed, result: nil, assisted: true)
        }
        answer = RecallAnchor(shown: printed, lastReview: model.notebook.lastReview(of: text))
        model.record(Mark(text, "reveal"))
    }

    @ViewBuilder private func locationLine(item: Reading, place: Place?) -> some View {
        let stacked = typeSize >= .xxxLarge
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            : AnyLayout(HStackLayout())
        layout {
            if let place {
                Button { model.route.append(.place(place.id)) } label: {
                    HStack(spacing: 7) {
                        Image(systemName: place.symbol).font(.footnote)
                        LabelLine(place.title, tint: .jade)
                        Image(systemName: "chevron.down").font(.caption2.weight(.bold))
                    }.foregroundStyle(Color.jade).frame(minHeight: 40)
                }.buttonStyle(.plain).accessibilityIdentifier("open.place")
            } else {
                LabelLine(item.kind == .idiom ? model.spelling("成语") : item.kind == .figure ? "Expression" : "Follow the strokes",
                          tint: .jade)
            }
            if !stacked { Spacer(minLength: 6) }
            if let context, context.contains(text), context != text {
                Button { model.open(context) } label: {
                    Highlight(model.spelling(context), match: printed, at: position).font(model.hanFont(19))
                        .lineLimit(stacked ? nil : 1).minimumScaleFactor(0.72)
                        .frame(minHeight: 40)
                }.buttonStyle(.plain)
            } else if let place {
                Text(model.order.heading(place.name)).font(model.hanFont(18)).foregroundStyle(Color.secondaryInk)
            }
        }
    }

    @ViewBuilder private func study(_ entry: Reading) -> some View {
        VStack(spacing: 11) {
            if entry.kind == .character {
                if let brush {
                    InkStudy(text: printed, brush: brush, selected: $selected, step: $step, reveal: reveal)
                        .frame(maxWidth: width == .regular ? 330 : 240)
                } else {
                    Button(action: reveal) { Text(printed).font(model.hanFont(150)) }.frame(height: 248)
                }
            } else {
                WordStudy(item: entry, revealed: revealed, reveal: reveal)
            }
            if !revealed {
                Button(action: reveal) {
                    Label(entry.kind == .character ? "Tap a stroke or show answer" : "Show answer",
                          systemImage: "hand.tap")
                        .font(.subheadline.weight(.medium)).foregroundStyle(Color.secondaryInk)
                        .frame(minHeight: 44)
                }.accessibilityIdentifier("reveal")
                    .walk("reveal") { reveal() }
                HintShelf(item: entry, context: context, position: occurrence, shown: printed, usage: .reader,
                          requested: { _ in assisted = true })
                    .id(printed)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var contextualReading: String? {
        guard let context, let word = model.library.items[context],
              let index = word.position(of: text, at: position) else { return nil }
        return model.useLocalReading ? String(word.taiwanReading.split(separator: " ")[index]) : word.syllables[index]
    }

    @ViewBuilder private func meaning(_ item: Reading) -> some View {
        let use = context.flatMap { model.library.items[$0] }
        let index = use?.position(of: text, at: position)
        let base = model.pronunciation(item)
        let reading = contextualReading ?? base
        let sense = index.flatMap { i in use.map { model.library.meaning(of: $0, at: i) } } ?? item.meaning
        let differs = reading != base || sense != item.meaning
        VStack(alignment: .leading, spacing: 10) {
            if item.readsInPieces { Literally(item: item, guessing: false) }
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    if item.kind == .character {
                        Text(reading).font(.title3.weight(.medium)).foregroundStyle(Color.jade)
                    }
                    Text(sense).font(.book(sense.count > 27 ? 24 : 30)).fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("meaning")
                }
                Spacer(minLength: 8)
                Tool("speaker.wave.2", differs ? "Hear the whole word" : "Hear Mandarin", "hear") {
                    model.say(differs ? context ?? text : text)
                }
                    .foregroundStyle(Color.jade)
                    .background(Color.jade.opacity(0.1), in: Circle())
            }
            ScriptPair(item: item, word: context, index: index)
            if reading != base, let context, item.kind == .character {
                Text("In \(model.spelling(context)) you hear \(reading). On its own, \(model.spelling(text)) reads \(base), “\(item.meaning).”")
                    .font(.subheadline.weight(.medium)).foregroundStyle(Color.secondaryInk)
            }
            if model.order.traditional && item.text != item.traditional { LabelLine("Simplified reading tip") }
            Text(item.note).font(.body).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel("Reading tip. " + item.note)
        }.padding(.bottom, 2)
    }

    @ViewBuilder private func usesAndFamilies(_ item: Reading, place: Place?) -> some View {
        let related = model.library.uses[text] ?? []
        let sayings = related.filter { model.library.items[$0]?.kind == .idiom }
        let figures = related.filter { model.library.items[$0]?.kind == .figure }
        let common = related.filter { ![.idiom, .figure].contains(model.library.items[$0]?.kind) }
        if let place { SceneSlip(place: place, text: text, context: context, position: position) }
        if !common.isEmpty {
            LabelLine("Read it in context")
            WordList(terms: common)
        }
        if !figures.isEmpty {
            LabelLine("Word by word")
            WordList(terms: figures)
        }
        if !sayings.isEmpty {
            LabelLine("In four beats")
            WordList(terms: sayings)
        }
        let groups = model.order.traditional ? model.library.traditionalFamilies : model.library.families
        if let family = groups[printed], !family.isEmpty {
            LabelLine("Built with " + printed)
            GlyphStrip(keys: family)
        }
    }

    @ViewBuilder private func wordConnections(_ item: Reading) -> some View {
        let inner = model.library.inside(item.text)
        if !inner.isEmpty {
            LabelLine("Words inside " + printed)
            WordList(terms: inner)
        }
        LabelLine("Character by character")
        VStack(spacing: 0) {
            ForEach(item.letters.indices, id: \.self) { i in
                let ch = item.letters[i]
                Button { model.open(ch, within: item.text, at: i) } label: {
                    HStack(spacing: 15) {
                        Text(model.spelling(ch, within: item.text, at: i)).font(model.hanFont(31))
                        Text(model.pronunciation(item, in: item.text, at: i)).foregroundStyle(Color.jade).font(.callout).lineLimit(1).minimumScaleFactor(0.7).layoutPriority(1)
                        Spacer()
                        Text(model.library.meaning(of: item, at: i)).font(.subheadline).multilineTextAlignment(.trailing)
                        Image(systemName: "chevron.right").font(.caption2)
                    }.padding(.vertical, 9).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityIdentifier("open.letter.\(i)")
                Rule()
            }
        }
        let relatives = model.library.near(text).filter { $0 != text }
        if !relatives.isEmpty {
            LabelLine("Nearby meanings")
            WordList(terms: Array(relatives.prefix(6)))
        }
    }

    @ViewBuilder private func next(_ key: String, place: Place?) -> some View {
        if let place {
            let targets = place.terms.flatMap { $0.map(String.init) }
            let others = targets.filter { $0 != key }
            if let next = others.first(where: { !model.notebook.seen.contains($0) }) ?? others.first {
                Button {
                    if home { model.showHome(next, within: place.terms.first { $0.contains(next) }) }
                    else { model.open(next, within: place.terms.first { $0.contains(next) }) }
                } label: {
                    HStack {
                        Text("Another character").font(.subheadline.weight(.medium))
                        Spacer()
                        Text(next).font(.chinese(24))
                        Image(systemName: "arrow.right")
                    }.foregroundStyle(Color.jade).frame(minHeight: 48)
                }.accessibilityIdentifier("another")
            }
        }
    }
}

struct Highlight: View {
    let phrase, match: String
    let position: Int?
    init(_ phrase: String, match: String, at position: Int? = nil) {
        self.phrase = phrase
        self.match = match
        self.position = position
    }
    var body: some View {
        var string = AttributedString(phrase)
        if let position, (0..<phrase.count).contains(position),
           phrase.dropFirst(position).hasPrefix(match) {
            let start = string.characters.index(string.startIndex, offsetBy: position)
            let end = string.characters.index(start, offsetBy: match.count)
            string[start..<end].foregroundColor = Color.vermilion
        } else if let range = string.range(of: match) {
            string[range].foregroundColor = Color.vermilion
        }
        return Text(string)
    }
}

struct InConversation: View {
    @Environment(ReaderModel.self) private var model
    let item: Reading
    let example: Example
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                LabelLine("In conversation", tint: .jade)
                Spacer()
                Tool("speaker.wave.2", "Hear example", "example.audio") { model.say(example.sentence) }
                    .foregroundStyle(Color.jade)
            }
            let sentence = model.order.traditional ? Scripts.sentence(example.sentence) ?? example.sentence : example.sentence
            Highlight(sentence, match: model.spelling(item.text)).font(model.hanFont(22)).lineSpacing(5)
                .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
            Text(example.translation).font(.subheadline).lineSpacing(3).foregroundStyle(Color.secondaryInk)
        }
    }
}

struct Origin: View {
    @Environment(ReaderModel.self) private var model
    let item: Reading
    var body: some View {
        if let note = item.history, let source = item.source {
            VStack(alignment: .leading, spacing: 9) {
                LabelLine(title, tint: .jade)
                if model.library.supportsForms, item.kind == .character, item.traditional != item.text {
                    Text("The note follows \(item.text) and its earlier forms. The reference uses \(source).")
                        .font(.footnote).foregroundStyle(Color.secondaryInk)
                }
                Text(note).font(.body).lineSpacing(3)
                if let link = Self.url(source, term: item.text) {
                    Link(destination: link) {
                        Label(source.hasPrefix("moe") ? "Dictionary of Chinese Idioms"
                              : source == "zdic" ? "汉典 · zdic.net" : "CUHK · \(source)",
                              systemImage: "arrow.up.forward.square")
                            .font(.footnote.weight(.medium)).foregroundStyle(Color.jade)
                    }
                }
            }.frame(maxWidth: .infinity, alignment: .leading).padding(16)
                .background(Color.jade.opacity(0.065), in: RoundedRectangle(cornerRadius: 13))
        }
    }

    private var title: String {
        switch item.kind {
        case .idiom: "The story"
        case .figure: item.told == true ? "A story people tell" : "Where it comes from"
        default: "Form history"
        }
    }

    static func url(_ key: String, term: String = "") -> URL? {
        if key == "zdic", !term.isEmpty {
            return URL(string: "https://www.zdic.net/hans/")?.appendingPathComponent(term)
        }
        if key.hasPrefix("moe"), let n = Int(key.dropFirst(3)) {
            return URL(string: "https://dict.idioms.moe.edu.tw/idiomView.jsp?ID=\(n)&la=0&webMd=2")
        }
        guard key.count == 1 else { return nil }
        var components = URLComponents(string: "https://humanum.arts.cuhk.edu.hk/Lexis/lexi-mf/search.php")
        components?.queryItems = [URLQueryItem(name: "word", value: key)]
        return components?.url
    }
}

/// A retained answer can outlive its original review when the learner
/// visits a different tab, or a newer grade arrives from another device.
struct RecallAnchor {
    let shown: String
    let lastReview: Date?
}

struct RecallPanel: View {
    @Environment(ReaderModel.self) private var model
    let text: String
    let answer: RecallAnchor
    let assisted: Bool
    @Binding var grade: Recall?
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var expanded = false
    @Environment(\.hintScroll) private var scroller
    @Environment(\.accessibilityReduceMotion) private var reduced
    private var current: Bool { grade == nil && model.notebook.lastReview(of: text) == answer.lastReview }

    private func schedule(_ choice: Recall) {
        guard current else { return }
        if model.record(Mark(text, "rate", value: choice.rawValue)) {
            grade = choice
            if model.library.supportsForms {
                model.rememberForm(text, shown: answer.shown, result: choice, assisted: assisted)
            }
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !current, let date = model.notebook.nextReview(of: text) {
                Label {
                    if date <= .now {
                        Text("Due for review").font(.subheadline)
                    } else {
                        Text("Returns \(date, style: .relative) from now").font(.subheadline)
                    }
                } icon: { Image(systemName: "checkmark.circle") }
                .foregroundStyle(Color.jade).accessibilityIdentifier("review.saved")
            } else if !current {
                Text("Review changed. Open this card again to rate it.").font(.subheadline)
            } else {
                let due = model.notebook.nextReview(of: text).map { $0 <= .now } ?? false
                Button { expanded.toggle() } label: {
                    HStack {
                        Image(systemName: "arrow.triangle.2.circlepath")
                        Text(due ? "Did you remember?" : "Practice this later").font(.subheadline.weight(.medium))
                        Spacer()
                        Image(systemName: expanded ? "chevron.up" : "chevron.down").font(.caption2)
                    }.foregroundStyle(Color.jade).frame(minHeight: 44).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityIdentifier("practice")
                    .walk("practice") { expanded.toggle() }
                if expanded || due {
                    let now = Date()
                    let preview = model.notebook.preview(text, now: now)
                    Text("How easily did you read this before the reveal?").font(.footnote).foregroundStyle(Color.secondaryInk)
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6),
                                             count: typeSize >= .xxLarge ? 2 : 4), spacing: 6) {
                        ForEach(Recall.allCases, id: \.self) { choice in
                            Button { schedule(choice) } label: {
                                VStack(spacing: 4) {
                                    Text(choice.title).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.65)
                                    if let date = preview[choice] {
                                        Text(date, style: .relative).font(.caption2).lineLimit(1).minimumScaleFactor(0.75)
                                    }
                                }.frame(maxWidth: .infinity, minHeight: 54)
                                    .foregroundStyle(choice == .again ? Color.vermilion : Color.jade)
                                    .background(Color.wash, in: RoundedRectangle(cornerRadius: 10))
                            }.buttonStyle(.plain).accessibilityIdentifier("rate." + choice.title)
                                .walk("good") { if choice == .good { schedule(choice) } }
                        }
                    }
                    #if DEBUG && targetEnvironment(simulator)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { bounds in
                        if Walk.running { Walk.ratingChoices = bounds }
                    }
                    #endif
                }
            }
        }
        .id("reader-rating")
        .task(id: expanded) {
            guard expanded else { return }
            await Task.yield()
            guard !Task.isCancelled, current else { return }
            withAnimation(reduced ? nil : .easeOut(duration: 0.18)) {
                scroller?.scrollTo("reader-rating", anchor: .center)
            }
        }
    }
}

struct Ambient: View {
    @Environment(ReaderModel.self) private var model
    let excluding: String
    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { timeline in
            let options = CardPreferences.current.options()
            let book = model.notebook
            if let key = book.due(at: timeline.date, in: model.library).first(where: {
                $0 != excluding && options.includes($0, saved: book.saved)
            }) {
                VStack(alignment: .leading, spacing: 1) {
                    LabelLine("You’ve met this one")
                    RowLink(text: key, mode: .hanzi, practice: true)
                }
            }
        }
    }
}

/// The word-by-word reading of a figurative expression: 吃 eat + 醋 vinegar.
/// Before the answer it asks for a guess; afterwards it sits above the meaning.
struct Literally: View {
    @Environment(ReaderModel.self) private var model
    let item: Reading
    let guessing: Bool
    var body: some View {
        let senses = model.library.literally(item)
        let letters = item.letters.enumerated().map { model.spelling($0.element, within: item.text, at: $0.offset) }
        VStack(alignment: .leading, spacing: 6) {
            LabelLine(guessing ? "Guess the meaning" : "Literally", tint: guessing ? .secondaryInk : .jade)
            WordFlow(gap: 8) {
                ForEach(senses.indices, id: \.self) { i in
                    HStack(spacing: 5) {
                        if i > 0 { Text("+").foregroundStyle(Color.secondaryInk) }
                        Text(letters[i]).font(model.hanFont(guessing ? 22 : 18))
                        Text(senses[i]).font(.book(guessing ? 20 : 17, .regular))
                    }
                }
                if guessing { Text("= ?").font(.book(20)).foregroundStyle(Color.vermilion) }
            }
            if guessing {
                Text("Put the pieces together, then show the answer.")
                    .font(.subheadline).foregroundStyle(Color.secondaryInk)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel((guessing ? "Guess the meaning: " : "Literally: ")
                            + senses.indices.map { letters[$0] + " " + senses[$0] }.joined(separator: ", ")
                            + (guessing ? ". Put the pieces together, then show the answer." : ""))
        .accessibilityIdentifier("literally")
    }
}
