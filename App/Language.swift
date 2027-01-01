import SwiftUI
import HanziKit

extension ReaderModel {
    var studyFolder: URL { directory.appendingPathComponent("Practice", isDirectory: true) }
    var order: ReadingOrder { library.supportsForms ? preferences.order : .simplified }
    var useLocalReading: Bool { library.supportsForms && preferences.speech == .taiwan }
    var hanLocale: Locale { Locale(identifier: order.traditional ? "zh-Hant-TW" : "zh-Hans") }

    func spelling(_ text: String, within word: String? = nil, at index: Int? = nil) -> String {
        guard order.traditional else { return text }
        if let word, let index {
            return Scripts.glyph(text, within: WordOccurrence(text: word, index: index))
        }
        return Scripts.traditional(text)
    }

    func pronunciation(_ item: Reading, in word: String? = nil, at index: Int? = nil) -> String {
        if let word, let index, let term = library.items[word] {
            let syllables = useLocalReading ? term.taiwanReading.split(separator: " ").map(String.init) : term.syllables
            if syllables.indices.contains(index) { return syllables[index] }
        }
        return useLocalReading ? item.taiwanReading : item.reading
    }

    func hanFont(_ size: CGFloat) -> Font {
        order.traditional ? .custom("Songti TC", size: size, relativeTo: .body) : .chinese(size)
    }

    func rememberForm(_ key: String, shown: String, result: Recall?, assisted: Bool) {
        guard !protectedStudy, formsIntact else { return }
        var next = formPractice
        next.record(key, shown: shown, result: result, assisted: assisted)
        do {
            try DeviceFiles.write(next, in: studyFolder, file: "forms.json")
            formPractice = next
        } catch { issue = "Couldn’t save this form comparison. Check storage and try again." }
    }
}

struct LanguageSettings: View {
    @Environment(ReaderModel.self) private var model

    var body: some View {
        @Bindable var state = model
        Page {
            TopBar("Scripts and sound") {}
        } content: {
            LabelLine("On this device", tint: .jade)
            Text("One word, two forms").font(.book(27))
            Text("Read a single form before the answer. Compare the pair after you recall it. Your saved words and review dates stay together.")
            if model.library.supportsForms {
                Button { model.preferences.chooseTaiwan() } label: {
                    Label("Use Taiwan Mandarin", systemImage: "character.book.closed")
                }
                .buttonStyle(ReadingAction(fill: .jade))
                .accessibilityIdentifier("language.taiwan")
                .walk("language.taiwan") { model.preferences.chooseTaiwan() }
                Text("Chooses Traditional first, Taiwan usage notes, and the Taiwan voice. Writing has its own setting.")
                    .font(.footnote).foregroundStyle(Color.secondaryInk)
                ForEach(ReadingOrder.allCases, id: \.self) { option in
                    Button { model.preferences.order = option } label: {
                        HStack {
                            Image(systemName: model.order == option ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(Color.jade)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(option.rawValue).font(.headline)
                                Text(option == .compare ? "Alternate forms on review turns." :
                                     option == .taiwan ? "Two Traditional turns, then one Simplified." :
                                     "Keep Simplified on the front.")
                                    .font(.subheadline).foregroundStyle(Color.secondaryInk)
                            }
                            Spacer()
                            Text(option == .compare ? "飯 饭" : option.face("饭")).font(.chinese(30))
                        }.frame(minHeight: 52).contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityAddTraits(model.order == option ? .isSelected : [])
                }
                Rule()
                Picker("Voice and reading", selection: $state.preferences.speech) {
                    Text("Taiwan").tag(StudyPreferences.Speech.taiwan)
                    Text("Mainland").tag(StudyPreferences.Speech.mainland)
                }
                .pickerStyle(.menu).tint(.jade)
                Button { model.say("我还没还书") } label: {
                    Label("Hear \(model.spelling("我还没还书"))", systemImage: "speaker.wave.2")
                        .frame(minHeight: 44)
                }.foregroundStyle(Color.jade)
                Text("Uses voices installed on this device. The written tones show dictionary readings. A speaker can change them in conversation.")
                    .font(.footnote).foregroundStyle(Color.secondaryInk)
                Toggle("Show Zhuyin after reveal", isOn: $state.preferences.showZhuyin)
                Toggle("Show Taiwan usage notes", isOn: $state.preferences.taiwanUsage)
                Toggle("Practice Traditional handwriting", isOn: $state.preferences.writeTraditional)
                Text("Changed forms use a separate drawing for comparison. Practice a Traditional shape without grading your Simplified handwriting.")
                    .font(.footnote).foregroundStyle(Color.secondaryInk)
                if let item = model.library.items["牛肉面"] { ScriptPair(item: item, showBoth: true) }
                if !model.formsIntact {
                    Text("Form practice is unavailable. The saved file is unchanged.").foregroundStyle(Color.vermilion)
                }
                if !model.formPractice.contrasts.isEmpty {
                    LabelLine("Compare again")
                    ForEach(model.formPractice.contrasts, id: \.self) { glyph in
                        if let variant = Scripts.variant(glyph) {
                            VariantPanel(note: variant)
                        } else if let key = model.library.key(for: glyph), let item = model.library.items[key] {
                            ScriptPair(item: item, showBoth: true)
                        }
                    }
                }
            } else {
                Text("This edition has no matching Traditional supplement. Your saved preferences will apply when the edition matches.")
            }
        }.onDisappear { model.stopSpeaking() }
    }
}

/// Only mounted after recall. The alternate spelling is a single action,
/// with the original key and occurrence kept intact for a deeper comparison.
struct ScriptPair: View {
    @Environment(ReaderModel.self) private var model
    let item: Reading
    var word: String?
    var index: Int?
    var showBoth = false
    var shown: String?
    @State private var selection: String?

    var body: some View {
        if model.library.supportsForms, let pair = Scripts.entry(item.text) {
            let tw = Scripts.glyph(item.text, within: word.flatMap { text in
                index.map { WordOccurrence(text: text, index: $0) }
            })
            let traditionalFirst = shown.map { $0 == tw } ?? model.order.traditional
            let reading = model.pronunciation(item, in: word, at: index)
            VStack(alignment: .leading, spacing: 9) {
                if tw != item.text {
                    let both = showBoth || model.order == .compare
                    if both { row(traditionalFirst ? tw : item.text, traditional: traditionalFirst) }
                    row(traditionalFirst ? item.text : tw, traditional: !traditionalFirst)
                } else if model.order == .compare || showBoth {
                    Label("Same spelling in both scripts", systemImage: "equal.circle")
                        .font(.subheadline).foregroundStyle(Color.secondaryInk)
                }
                if model.preferences.showZhuyin, let transcription = Zhuyin.line(reading) {
                    Text(transcription).font(.title3).foregroundStyle(Color.jade)
                        .accessibilityLabel("Zhuyin, " + transcription)
                }
                if model.preferences.taiwanUsage, let note = pair.note {
                    Text(note).fixedSize(horizontal: false, vertical: true)
                        .font(.subheadline).foregroundStyle(Color.secondaryInk)
                }
            }
            .sheet(isPresented: Binding(get: { selection != nil }, set: { if !$0 { selection = nil } })) {
                if let selection { FormDetail(key: item.text, traditional: tw, initial: selection) }
            }
        }
    }

    private func row(_ text: String, traditional: Bool) -> some View {
        Button { selection = text } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    LabelLine(traditional ? "Traditional" : "Simplified", tint: .jade)
                    Text(text).font(.custom(traditional ? "Songti TC" : "Songti SC", size: 31, relativeTo: .title))
                        .environment(\.locale, Locale(identifier: traditional ? "zh-Hant-TW" : "zh-Hans"))
                }
                Spacer()
                Image(systemName: "square.split.2x1").foregroundStyle(Color.jade)
            }
            .frame(minHeight: 44).contentShape(Rectangle())
        }.buttonStyle(.plain)
            .accessibilityIdentifier(traditional ? "form.traditional" : "form.simplified")
            .walk(traditional ? "form.traditional" : "form.simplified") { selection = text }
    }
}

struct FormDetail: View {
    @Environment(\.scenePhase) private var phase
    @Environment(ReaderModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let key: String
    let traditional: String
    let initial: String
    var readings: [String] = []
    @State private var index = 0
    @State private var traditionalFirst = true
    @State private var selected: Int? = 0
    @State private var step: Int?
    @State private var lines = [[CGPoint]]()
    @State private var result: Handwriting?
    @State private var writing = false

    var body: some View {
        let original = Array(key)
        let other = Array(traditional)
        let glyph = String(traditionalFirst ? other[index] : original[index])
        Page {
            HStack {
                Text("Compare forms").font(.book(23))
                Spacer()
                Tool("xmark", "Close", "forms.close") { dismiss() }.walk("forms.close") { dismiss() }
            }.padding(.horizontal, 18).padding(.top, 9)
        } content: {
            WordFlow(gap: 7) {
                ForEach(original.indices, id: \.self) { i in
                    Button { index = i } label: {
                        VStack(spacing: 3) {
                            Text(String(other[i])).font(.custom("Songti TC", size: 29))
                            if original[i] != other[i] { Text(String(original[i])).font(.chinese(25)) }
                        }.frame(minWidth: 48, minHeight: 74)
                            .background(i == index ? Color.jade.opacity(0.12) : Color.wash, in: RoundedRectangle(cornerRadius: 9))
                    }
                    .accessibilityLabel("Position \(i + 1), Traditional \(String(other[i])), Simplified \(String(original[i]))")
                    .accessibilityAddTraits(i == index ? .isSelected : [])
                }
            }
            if readings.indices.contains(index) {
                WordFlow(gap: 12) {
                    Text(glyph).font(model.hanFont(29))
                    Text(readings[index]).font(.title3).foregroundStyle(Color.jade)
                    if model.preferences.showZhuyin, let sound = Zhuyin.line(readings[index]) {
                        Text(sound).font(.title3).foregroundStyle(Color.secondaryInk)
                    }
                }
            }
            Picker("Writing model", selection: $traditionalFirst) {
                Text("Traditional").tag(true)
                Text("Simplified").tag(false)
            }.pickerStyle(.segmented)
            if let modelInk = model.library.writingModel(glyph) {
                if writing {
                    if let result {
                        WritingResult(brush: modelInk, lines: lines, result: result)
                        Button("Try again") { self.result = nil; lines = [] }.buttonStyle(ReadingAction())
                    } else {
                        WritingPad(lines: $lines)
                        Button("Compare strokes") { result = modelInk.compare(lines, in: WritingGrid.square) }
                            .disabled(lines.isEmpty).buttonStyle(ReadingAction())
                    }
                } else {
                    InkStudy(text: glyph, brush: modelInk, selected: $selected, step: $step, reveal: {})
                        .id(glyph).frame(maxWidth: 310).frame(maxWidth: .infinity)
                    PartsPanel(text: glyph, brush: modelInk, selected: $selected, step: $step,
                               contextualReading: nil, navigable: false)
                }
                Button(writing ? "See the model" : "Try writing \(glyph)") { writing.toggle() }
                    .buttonStyle(ReadingAction(fill: .jade))
                Text("Shape comparison only. Your card dates stay the same.").font(.footnote).foregroundStyle(Color.secondaryInk)
            } else { Text("There is no stroke model for this spelling.") }
            if !model.protectedStudy && readings.isEmpty, let stats = model.formPractice.evidence(for: traditionalFirst ? traditional : key) {
                let days = stats.independent == 1 ? "1 independent recall day" : "\(stats.independent) independent recall days"
                let helped = stats.helped == 1 ? "1 preview or hint" : "\(stats.helped) previews or hints"
                Text(days + " · " + helped)
                    .font(.footnote).foregroundStyle(Color.secondaryInk)
            }
        }
        .accessibilityHidden(model.protectedStudy && phase != .active)
        .overlay {
            if model.protectedStudy && phase != .active { Color.paper.ignoresSafeArea() }
        }
        .onAppear { traditionalFirst = initial == traditional }
        .onChange(of: glyph) { step = nil; selected = 0; lines = []; result = nil }
        .foregroundStyle(Color.ink).tint(.jade)
    }
}

struct VariantPanel: View {
    let note: VariantReading
    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            PhrasePanel(line: note.line, heading: "On a sign · " + note.example)
            Text("This meaning has no separate review card. Compare both spellings here.")
                .font(.footnote).foregroundStyle(Color.secondaryInk)
        }
    }
}
