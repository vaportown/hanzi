import SwiftUI
import HanziKit

private typealias Region = StudyPreferences.Speech

private extension Phrasebook {
    var title: String { self == .wedding ? "A wedding in Harbin" : "Everyday Mandarin" }
}

private extension Region {
    var name: String { self == .mainland ? "Mainland" : "Taiwan" }
    var order: ReadingOrder { self == .mainland ? .simplified : .taiwan }
}

private struct RegionChoice: View {
    @Environment(ReaderModel.self) private var model
    @Binding var region: Region

    var body: some View {
        Picker("Wording and voice", selection: $region) {
            ForEach(Region.allCases, id: \.self) { Text($0.name).tag($0) }
        }
        .pickerStyle(.segmented)
        .accessibilityIdentifier("phrase.region")
        .onChange(of: region) { model.stopSpeaking() }
        .walk("phrase.mainland") { region = .mainland }
        .walk("phrase.taiwan") { region = .taiwan }
    }
}

struct Phrasebooks: View {
    @Environment(ReaderModel.self) private var model
    @State private var book = Phrasebook.everyday
    @State private var moreWedding = false
    @State private var query = ""
    @State private var savedOnly = false
    @FocusState private var searching: Bool
    @AppStorage("phrases.everydayVoice") private var choice = ""

    private var everydayVoice: Region { Region(rawValue: choice) ?? .taiwan }
    private var region: Region { book.speech(everydayVoice) }
    private var record: CourseRecord { model.course.everyday }

    var body: some View {
        Page(gap: 15) {
            TopBar("Phrasebooks") {
                let toggle = { savedOnly.toggle() }
                Tool(savedOnly ? "bookmark.fill" : "bookmark", savedOnly ? "Show both books" : "Saved phrases",
                     "phrases.saved", action: toggle)
                    .foregroundStyle(savedOnly ? Color.vermilion : Color.ink)
                    .accessibilityAddTraits(savedOnly ? .isSelected : [])
                    .walk("phrases.saved", toggle)
            }
        } content: {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundStyle(Color.secondaryInk)
                TextField("Search both books", text: $query)
                    .focused($searching).autocorrectionDisabled().textInputAutocapitalization(.never)
                    .accessibilityIdentifier("phrases.search")
                if !query.isEmpty || searching {
                    Tool("xmark.circle.fill", "Clear search", "phrases.clear") { query = ""; searching = false }
                }
            }
            .padding(.horizontal, 13).frame(minHeight: 50).background(Color.wash, in: RoundedRectangle(cornerRadius: 12))
            if savedOnly || !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                results
            } else {
                Picker("Phrasebook", selection: $book) {
                    Text("Everyday").tag(Phrasebook.everyday)
                    Text("Wedding").tag(Phrasebook.wedding)
                }
                .pickerStyle(.segmented).accessibilityIdentifier("phrases.book")
                .walk("phrases.everyday") { book = .everyday }
                .walk("phrases.wedding") { book = .wedding }
                Text(book.title).font(.book(27)).accessibilityAddTraits(.isHeader)
                if book == .everyday {
                    RegionChoice(region: Binding(get: { everydayVoice }, set: { choice = $0.rawValue }))
                }
                TimelineView(.periodic(from: .now, by: 60)) { clock in
                    quickPractice(at: clock.date)
                }
                if book == .everyday {
                    sections(Array(book.sections.prefix(5)))
                    StudyLink(title: "Clinic and pharmacy", detail: "Show a phrase in large type without saving it.",
                              symbol: "cross.case", id: "phrases.help") { model.route.append(.clinicHelp) }
                    sections(Array(book.sections.dropFirst(5)))
                } else {
                    sections(Array(book.sections.prefix(3)))
                    Button {
                        moreWedding.toggle()
                    } label: {
                        Label(moreWedding ? "Show fewer situations" : "More wedding situations",
                              systemImage: moreWedding ? "chevron.up" : "chevron.down")
                            .frame(minHeight: 44)
                    }.foregroundStyle(Color.jade).accessibilityIdentifier("phrases.moreWedding")
                    if moreWedding { sections(Array(book.sections.dropFirst(3))) }
                }
                Rule()
                Text("Search by Chinese, English, pinyin, or Zhuyin. Bookmarks and ratings stay on this device. These lines stay out of notifications and widgets.")
                    .font(.footnote).foregroundStyle(Color.secondaryInk)
            }
        }
        .scrollDismissesKeyboard(.interactively)
    }

    @ViewBuilder private func sections(_ list: [PhraseSection]) -> some View {
        ForEach(list) { section in
            StudyLink(title: section.title, detail: preview(section), symbol: section.symbol,
                      id: "phrases." + section.id) {
                searching = false
                model.route.append(.phraseSection(section.id, region, start: nil))
            }
            if section.id == "local" {
                StudyLink(title: "When relatives ask about work", detail: "Describe your job in one sentence.",
                          symbol: "laptopcomputer", id: "phrases.familyWork") {
                    model.route.append(.phraseSection("job", .mainland, start: nil))
                }
            }
        }
    }

    private func preview(_ section: PhraseSection) -> String {
        guard let first = section.turns.first else { return "" }
        let sample = (first.cue ?? first.reply).line(region).face(region.order)
        let count = section.turns.count
        return sample + (section.isSpeech ? " · \(count) lines" : " · \(count) replies")
    }

    @ViewBuilder private func quickPractice(at now: Date) -> some View {
        let due = record.phraseQueue(book, speech: region, at: now, dueOnly: true)
        let queue = due.isEmpty ? record.phraseQueue(book, speech: region, at: now) : due
        let batch = Array(queue.prefix(5))
        if !batch.isEmpty {
            Button {
                searching = false
                model.route.append(.replyPractice(batch.map { PhrasePrompt($0, region) }))
            } label: {
                Label(due.isEmpty ? "Practice \(batch.count) " + (batch.count == 1 ? "reply" : "replies")
                      : "Review \(batch.count) of \(due.count) due", systemImage: "waveform")
            }
            .buttonStyle(ReadingAction()).accessibilityIdentifier("phrases.quick")
        } else {
            Label("Reviews complete. Rehearse any section below.", systemImage: "checkmark.circle")
                .foregroundStyle(Color.jade)
        }
    }

    @ViewBuilder private var results: some View {
        let hits = PhraseSearch.results(query, speech: everydayVoice, saved: savedOnly ? record.savedWords : nil)
        if savedOnly { LabelLine("Saved phrases", tint: .jade) }
        if hits.isEmpty {
            Text(savedOnly ? "No matches in saved phrases. Use the bookmark beside a line to keep it here." :
                 "No matching phrases. Try a shorter word, either script, pinyin, or Zhuyin.")
                .foregroundStyle(Color.secondaryInk).accessibilityIdentifier("phrases.empty")
        } else {
            if savedOnly {
                Button {
                    searching = false
                    model.route.append(.replyPractice(hits.map { PhrasePrompt($0.turn, $0.region) }))
                } label: {
                    Label("Practice saved lines", systemImage: "waveform")
                }.buttonStyle(ReadingAction())
            }
            LazyVStack(alignment: .leading, spacing: 12) {
                ForEach(hits) { hit in
                    let turn = hit.turn
                    let region = hit.region
                    let reply = turn.reply.line(region)
                    let cue = turn.cue?.line(region)
                    Button {
                        searching = false
                        model.route.append(.phraseSection(turn.section, region, start: turn.id))
                    } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            LabelLine(turn.book == .wedding ? "Wedding" : "Everyday · " + region.name, tint: .jade)
                            if let cue {
                                Text(cue.face(region.order)).font(.headline)
                                Text(cue.english).font(.subheadline).foregroundStyle(Color.secondaryInk)
                            }
                            Text(reply.face(region.order)).font(.title3).foregroundStyle(Color.jade)
                            Text(reply.english).font(.subheadline)
                        }.multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                            .fixedSize(horizontal: false, vertical: true).contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityIdentifier("phrases.find." + hit.id)
                    Rule()
                }
            }
        }
    }
}

struct PhrasePrompt: Hashable {
    let id: String
    let speech: StudyPreferences.Speech

    init(_ turn: PhraseTurn, _ region: StudyPreferences.Speech) {
        id = turn.id
        speech = turn.book.speech(region)
    }
}

private struct PhraseStop: View {
    @Environment(ReaderModel.self) private var model
    var body: some View {
        Tool("stop.fill", "Stop speaking", "phrase.stop", action: model.stopSpeaking)
            .walk("phrase.stop", model.stopSpeaking)
    }
}

private struct PhraseBookmark: View {
    @Environment(ReaderModel.self) private var model
    let turn: PhraseTurn
    var showMeaning = true

    var body: some View {
        let saved = model.course.everyday.savedWords.contains(turn.bookmark)
        let key = "phrase.save." + turn.id
        let label = saved ? "Remove saved phrase" : "Save phrase"
        // A hidden reply must stay hidden from accessibility as well as sight.
        Tool(saved ? "bookmark.fill" : "bookmark", showMeaning ? label + ", " + turn.reply.mainland.english : label,
             key, action: toggle)
            .foregroundStyle(saved ? Color.vermilion : Color.jade)
            .tactile(.selection, trigger: saved).walk(key, toggle)
    }

    private func toggle() { model.course.edit(false) { $0.save(turn) } }
}

private struct SpokenPhrase: View {
    @Environment(ReaderModel.self) private var model
    let line: MandarinLine
    let region: Region
    let label, id: String
    var other = false
    var audioOnly = false
    @State private var comparing = false

    private func play(_ slow: Bool) {
        model.say(line.face(region.order), slowly: slow, voice: region, source: true, secondSpeaker: other)
    }

    var body: some View {
        let order = region.order
        let subject = other ? "incoming line" : "your line"
        let context = audioOnly ? "" : ", " + line.face(order)
        VStack(alignment: .leading, spacing: 6) {
            WordFlow(gap: 4, lineGap: 2) {
                if audioOnly {
                    Button { play(false) } label: {
                        Label("Play the line", systemImage: "speaker.wave.2.fill").frame(minHeight: 44)
                    }.buttonStyle(.bordered).accessibilityIdentifier(id + ".play")
                        .walk(id + ".play") { play(false) }
                    Button { play(true) } label: {
                        Label("Slower", systemImage: "tortoise").frame(minHeight: 44)
                    }.buttonStyle(.bordered).accessibilityIdentifier(id + ".slow")
                        .walk(id + ".slow") { play(true) }
                } else {
                    LabelLine(label, tint: other ? .secondaryInk : .jade)
                    Tool("speaker.wave.2.fill", "Play " + subject + context, id + ".play") { play(false) }
                        .walk(id + ".play") { play(false) }
                    Tool("tortoise", "Play " + subject + " slowly" + context, id + ".slow") { play(true) }
                        .walk(id + ".slow") { play(true) }
                }
                if !audioOnly, let writing = line.writing {
                    Tool("pencil.and.scribble", "Study characters in " + subject + context, id + ".write") {
                        model.stopSpeaking()
                        comparing = true
                    }
                    .walk(id + ".write") { model.stopSpeaking(); comparing = true }
                    .sheet(isPresented: $comparing) {
                        FormDetail(key: writing.simplified, traditional: writing.traditional,
                                   initial: order.traditional ? writing.traditional : writing.simplified,
                                   readings: writing.readings)
                    }
                }
            }.foregroundStyle(Color.jade)
            if !audioOnly {
                Text(line.face(order))
                    .font(.custom(order.traditional ? "Songti TC" : "Songti SC", size: 26, relativeTo: .title2))
                    .lineSpacing(3).environment(\.locale, Locale(identifier: order.traditional ? "zh-Hant-TW" : "zh-Hans"))
                    .accessibilityIdentifier(id + ".han")
                if line.simplified != line.traditional {
                    Text(order.traditional ? line.simplified : line.traditional)
                        .font(.title3).foregroundStyle(Color.secondaryInk)
                        .environment(\.locale, Locale(identifier: order.traditional ? "zh-Hans" : "zh-Hant-TW"))
                        .accessibilityLabel((order.traditional ? "Simplified. " : "Traditional. ") +
                                            (order.traditional ? line.simplified : line.traditional))
                }
                Text(line.spokenPinyin).font(.body.weight(.medium)).foregroundStyle(Color.jade)
                if model.preferences.showZhuyin, let sounds = line.zhuyin {
                    Text(sounds).foregroundStyle(Color.secondaryInk)
                }
                Text(line.english).lineSpacing(2)
            }
        }.frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
    }
}

private extension MandarinLine {
    var spokenPinyin: String {
        pinyin.split(separator: " ").reduce(into: "") { text, part in
            if !text.isEmpty && part != "r" { text.append(" ") }
            text.append(contentsOf: part)
        }
    }
}

struct PhraseLesson: View {
    @Environment(ReaderModel.self) private var model
    @State private var region: Region
    @AppStorage("phrases.everydayVoice") private var everydayVoice = ""
    @State private var reading = false
    @State private var silent = false
    @State private var pronounce = true
    @State private var traditional = false
    let section: PhraseSection
    let start: String?

    init(section: PhraseSection, speech: StudyPreferences.Speech, start: String?) {
        self.section = section
        self.start = start
        _region = State(initialValue: section.book.speech(speech))
    }

    var body: some View {
        ScrollViewReader { proxy in
            Page(gap: 15) {
                TopBar(section.book == .wedding ? "Wedding" : "Everyday") {
                    if section.isSpeech {
                        Tool(reading ? "list.bullet" : "textformat.size.larger", reading ? "Study lines" : "Open cue card",
                             "phrase.card", action: switchMode).walk("phrase.card", switchMode)
                    }
                    PhraseStop()
                }
            } content: {
                Text(section.title).font(.book(25)).accessibilityAddTraits(.isHeader)
                if reading { cueCard }
                else { transcript }
            }
            .id(reading)
            .task {
                if let start {
                    await Task.yield()
                    proxy.scrollTo(start, anchor: .top)
                }
            }
        }
        .onDisappear { model.stopSpeaking() }
    }

    private func switchMode() {
        model.stopSpeaking()
        reading.toggle()
    }

    private func begin() {
        model.stopSpeaking()
        model.route.append(.replyPractice(section.turns.map { PhrasePrompt($0, region) }))
    }

    @ViewBuilder private var transcript: some View {
        if section.book == .everyday {
            RegionChoice(region: $region)
                .onChange(of: region) { everydayVoice = region.rawValue }
        }
        Text(section.detail).font(.subheadline).foregroundStyle(Color.secondaryInk)
        if section.isSpeech {
            Button(action: switchMode) {
                Label("Read from a cue card", systemImage: "textformat.size.larger")
            }.buttonStyle(ReadingAction()).accessibilityIdentifier("phrase.openCard")
        }
        Button(action: begin) {
            Label(section.isSpeech ? "Practice line by line" : "Practice replies", systemImage: "waveform")
        }
        .buttonStyle(ReadingAction(fill: section.isSpeech ? .secondaryInk : .jade))
        .accessibilityIdentifier("phrase.practice").walk("phrase.practice", begin)
        ForEach(Array(section.turns.enumerated()), id: \.element.id) { index, turn in
            VStack(alignment: .leading, spacing: 9) {
                HStack {
                    LabelLine("\(index + 1) of \(section.turns.count)")
                    Spacer()
                    PhraseBookmark(turn: turn)
                }
                if let cue = turn.cue {
                    SpokenPhrase(line: cue.line(region), region: region, label: "You hear",
                                 id: turn.id + ".cue", other: true)
                    Rule()
                }
                SpokenPhrase(line: turn.reply.line(region), region: region,
                             label: section.isSpeech ? "Your line" : "You say", id: turn.id + ".say")
                if !turn.note.isEmpty { Text(turn.note).font(.footnote).foregroundStyle(Color.secondaryInk) }
            }
            .padding(.horizontal, 15).padding(.vertical, 12)
            .background(Color.slip, in: RoundedRectangle(cornerRadius: 16))
            .id(turn.id)
        }
    }

    private func readAll(slow: Bool) {
        let lines = section.turns.map { $0.reply.mainland.simplified }
        model.say(lines.joined(separator: "\n"), slowly: slow, voice: .mainland, source: true)
    }

    private func openSilent() {
        model.stopSpeaking()
        silent = true
    }

    @ViewBuilder private var cueCard: some View {
        Button(action: openSilent) {
            Label("Silent cue cards", systemImage: "rectangle.stack")
        }.buttonStyle(ReadingAction()).accessibilityIdentifier("phrase.silent")
            .walk("phrase.silent", openSilent)
            .fullScreenCover(isPresented: $silent) {
                SilentCards(section: section, traditional: traditional, pronounce: pronounce)
            }
        WordFlow(gap: 16, lineGap: 6) {
            Button { readAll(slow: false) } label: {
                Label("Hear all", systemImage: "speaker.wave.2.fill").frame(minHeight: 44)
            }.accessibilityIdentifier("phrase.read").walk("phrase.read") { readAll(slow: false) }
            Button { readAll(slow: true) } label: {
                Label("Slower", systemImage: "tortoise").frame(minHeight: 44)
            }.accessibilityIdentifier("phrase.readSlow").walk("phrase.readSlow") { readAll(slow: true) }
            Button(action: switchMode) { Text("Study lines").frame(minHeight: 44) }
        }.foregroundStyle(Color.jade).font(.subheadline.weight(.semibold))
        WordFlow(gap: 16, lineGap: 3) {
            Toggle("Pinyin", isOn: $pronounce)
            Toggle("Traditional", isOn: $traditional)
        }.toggleStyle(.button).tint(.jade)
        ForEach(section.turns) { turn in
            let line = turn.reply.mainland
            VStack(alignment: .leading, spacing: 5) {
                Text(traditional ? line.traditional : line.simplified)
                    .font(.custom(traditional ? "Songti TC" : "Songti SC", size: 31, relativeTo: .title))
                    .lineSpacing(4).environment(\.locale, Locale(identifier: traditional ? "zh-Hant-TW" : "zh-Hans"))
                if pronounce { Text(line.spokenPinyin).font(.title3).foregroundStyle(Color.jade) }
            }.fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// On stage, advancing a line is the only primary action. No speech controls,
/// bookmarks, or rating buttons share the performance screen.
private struct SilentCards: View {
    @Environment(\.dismiss) private var dismiss
    let section: PhraseSection
    let traditional, pronounce: Bool
    @State private var position = 0
    @AccessibilityFocusState private var focus: Bool
    @Environment(\.dynamicTypeSize) private var typeSize

    private var last: Bool { position + 1 == section.turns.count }
    private func advance() {
        if last { dismiss() } else { move(1) }
    }
    private func move(_ delta: Int) {
        let next = position + delta
        guard section.turns.indices.contains(next) else { return }
        position = next
        focus = true
    }

    var body: some View {
        let line = section.turns[position].reply.mainland
        // Leave room for five glyphs across on a narrow screen as text grows.
        let tight = typeSize.isAccessibilitySize
        VStack(spacing: 0) {
            HStack {
                LabelLine("Line \(position + 1) of \(section.turns.count)", tint: .jade)
                Spacer()
                Tool("xmark", "Close silent cards", "silent.close") { dismiss() }
                    .walk("silent.close") { dismiss() }
            }.padding(.horizontal, 16)
            ProgressView(value: Double(position + 1), total: Double(section.turns.count)).tint(.jade)
            ScrollView {
                VStack(alignment: .leading, spacing: tight ? 8 : 22) {
                    Text(traditional ? line.traditional : line.simplified)
                        .font(.custom(traditional ? "Songti TC" : "Songti SC", size: 45, relativeTo: .title))
                        .environment(\.locale, Locale(identifier: traditional ? "zh-Hant-TW" : "zh-Hans"))
                        .lineSpacing(tight ? 2 : 6)
                        .accessibilityFocused($focus).accessibilityIdentifier("silent.line")
                    if pronounce { Text(line.spokenPinyin).font(.title2.weight(.medium)).foregroundStyle(Color.jade) }
                }.frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                    #if DEBUG && targetEnvironment(simulator)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
                        if Walk.running { Walk.silentText = frame }
                    }
                    #endif
                    .padding(.horizontal, tight ? 12 : 24)
                    .padding(.vertical, tight ? 8 : 36)
            }
            .id(position)
            #if DEBUG && targetEnvironment(simulator)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
                if Walk.running { Walk.silentViewport = frame }
            }
            #endif
            HStack(spacing: 16) {
                Tool("arrow.left", "Previous line", "silent.back") { move(-1) }
                    .disabled(position == 0).walk("silent.back") { move(-1) }
                Button(last ? "Done" : "Next line", action: advance)
                    .buttonStyle(ReadingAction()).accessibilityIdentifier("silent.next")
                    .walk("silent.next", advance)
            }.padding(.horizontal, 20).padding(.vertical, 12)
        }
        .frame(maxWidth: 720)
        .frame(maxWidth: .infinity)
        .foregroundStyle(Color.ink)
        .background(Color.paper.ignoresSafeArea())
        #if DEBUG && targetEnvironment(simulator)
        .onChange(of: position, initial: true) { if Walk.running { Walk.silentLine = position } }
        .onDisappear { if Walk.running { Walk.silentLine = nil } }
        #endif
    }
}

struct ReplyPractice: View {
    @Environment(ReaderModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let items: [PhrasePrompt]
    @State private var position = 0
    @State private var rated = 0

    var body: some View {
        ScrollViewReader { proxy in
            rehearsal(proxy)
        }
        .onDisappear { model.stopSpeaking() }
    }

    private func rehearsal(_ proxy: ScrollViewProxy) -> some View {
        Page(gap: 16) {
            TopBar("Rehearse") { PhraseStop() }
        } content: {
            if items.indices.contains(position), let turn = PhraseTurn.find(items[position].id) {
                let item = items[position]
                HStack {
                    LabelLine("\(position + 1) of \(items.count) · \(item.speech.name)", tint: .jade)
                    Spacer()
                    PhraseBookmark(turn: turn, showMeaning: false)
                }.id("reply.top")
                ProgressView(value: Double(position + 1), total: Double(items.count)).tint(.jade)
                ReplyPrompt(turn: turn, region: item.speech, proxy: proxy) { didRate in
                    guard items.indices.contains(position), items[position] == item else { return }
                    model.stopSpeaking()
                    if didRate { rated += 1 }
                    position += 1
                }
            } else {
                Label("End of rehearsal", systemImage: "checkmark.circle").font(.book(26))
                Text("\(rated) rated · \(items.count - rated) without a rating")
                    .foregroundStyle(Color.secondaryInk)
                Button("Done") { dismiss() }.buttonStyle(ReadingAction())
                    .accessibilityIdentifier("phrase.done")
            }
        }.id(position)
    }
}

private struct ReplyPrompt: View {
    @Environment(ReaderModel.self) private var model
    let turn: PhraseTurn
    let region: Region
    let proxy: ScrollViewProxy
    let next: (Bool) -> Void
    @AppStorage("phrases.listenFirst") private var listenFirst = false
    @State private var help = false
    @State private var revealed = false
    @State private var prior: UUID?

    private var key: String { turn.key(region) }
    private var reply: MandarinLine { turn.reply.line(region) }

    var body: some View {
        if revealed {
            SpokenPhrase(line: reply, region: region, label: turn.cue == nil ? "Your line" : "One reply",
                         id: "rehearse.answer")
            if !turn.note.isEmpty {
                Text(turn.note).font(.footnote).foregroundStyle(Color.secondaryInk)
            }
            let record = model.course.everyday
            if record.isDue(key), record.revision(key) == prior {
                CourseRatings(rate: rate)
                    .id("reply.ratings")
                    .walk("rehearse.ratings") { proxy.scrollTo("reply.ratings", anchor: .center) }
            } else if let due = record.due(key) {
                Text("Already scheduled for \(due.formatted(date: .abbreviated, time: .shortened)).")
                    .foregroundStyle(Color.secondaryInk)
            }
        } else {
            if let cue = turn.cue {
                Toggle("Listen first", isOn: $listenFirst).tint(.jade)
                    .accessibilityIdentifier("rehearse.listen")
                    .walk("rehearse.hide") { listenFirst = true }
                    .walk("rehearse.show") { listenFirst = false }
                SpokenPhrase(line: cue.line(region), region: region, label: "You hear", id: "rehearse.cue",
                             other: true, audioOnly: listenFirst)
                Text("How would you reply?").font(.book(23))
                if !help {
                    Button("Hint in English") { help = true }.frame(minHeight: 44).foregroundStyle(Color.jade)
                }
            } else {
                Text("Say this in Mandarin").font(.book(23))
            }
            if help || turn.cue == nil {
                Text(reply.english).font(.title3).accessibilityIdentifier("rehearse.hint")
            }
            Button(turn.cue == nil ? "Show the line" : "Show one reply", action: reveal)
                .buttonStyle(ReadingAction()).accessibilityIdentifier("rehearse.reveal")
                .walk("rehearse.reveal", reveal)
        }
        Button("Next without rating") { next(false) }
            .frame(minHeight: 44).foregroundStyle(Color.jade)
            .accessibilityIdentifier("rehearse.skip").walk("rehearse.skip") { next(false) }
    }

    private func reveal() {
        model.stopSpeaking()
        prior = model.course.everyday.revision(key)
        revealed = true
        proxy.scrollTo("reply.top", anchor: .top)
    }

    private func rate(_ score: Recall) {
        guard revealed else { return }
        if model.course.submit(false, { $0.rate(turn, speech: region, prior: prior, score) }) { next(true) }
    }
}
