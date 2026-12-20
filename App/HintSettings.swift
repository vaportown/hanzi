import SwiftUI
import HanziKit

extension Clue {
    var title: String {
        switch self {
        case .association: "Color & symbol"
        case .parts: "Shape"
        case .picture: "Picture"
        case .example: "In a word"
        case .neighbors: "Connections"
        case .print: "Lettering"
        case .rhythm: "Tones"
        case .sound: "Listen"
        case .pinyin: "Pinyin"
        case .meaning: "Meaning"
        }
    }
    var icon: String {
        switch self {
        case .association: "paintpalette"
        case .parts: "square.on.square.dashed"
        case .picture: "photo"
        case .example: "text.word.spacing"
        case .neighbors: "point.3.connected.trianglepath.dotted"
        case .print: "textformat"
        case .rhythm: "waveform.path"
        case .sound: "ear"
        case .pinyin: "character.phonetic"
        case .meaning: "text.book.closed"
        }
    }
    var detail: String {
        switch self {
        case .association: "A recurring color, symbol, and touch. Compare words with the same cue."
        case .parts: "Look for a repeated piece of ink."
        case .picture: "See an image chosen for this word or position."
        case .example: "See the character in another word with the same reading."
        case .neighbors: "Compare nearby words without translation."
        case .print: "Compare sign, book, and brush forms."
        case .rhythm: "Trace the dictionary tones without spelling."
        case .sound: "Hear the word or its surrounding phrase."
        case .pinyin: "Show the pronunciation by itself."
        case .meaning: "Show the meaning by itself."
        }
    }
}

struct HintSettings: View {
    var canSample = true
    @Environment(\.dismiss) private var dismiss
    @AppStorage("hints.order") private var encoded = ""
    @AppStorage("hints.choose") private var expanded = false
    @AppStorage("hints.touch") private var associations = true
    @AppStorage("touch.enabled") private var feedback = true
    @AppStorage("cards.mixType") private var mix = false
    @AppStorage("hints.names") private var names = true
    @AppStorage("hints.tones") private var tones = true
    @AppStorage("cards.left") private var left = false
    @AppStorage("lists.readings") private var readings = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if canSample {
                        NavigationLink {
                            HintSampler()
                        } label: {
                            Label("Try your hints", systemImage: "sparkles.rectangle.stack")
                        }.accessibilityIdentifier("hints.try")
                    }
                    Picker("Hint buttons", selection: $expanded) {
                        Text("One step at a time").tag(false)
                        Text("Choose a hint").tag(true)
                    }
                    Toggle("Name color and symbol hints", isOn: $names)
                    Toggle("Show readings in lists", isOn: $readings)
                } footer: {
                    Text("Cards start without pinyin or meanings. Save a character from a reading to see its word on the front. Choose a hint directly or skip to the answer.")
                }
                Section {
                    ForEach(HintOptions(encoded).order.filter { !$0.tellsAnswer }) { cue in
                        option(cue)
                    }
                } header: {
                    Text("Order of hints")
                } footer: {
                    Text("Use the arrows to move hints earlier. A hint appears only where it fits. Color and symbols are memory aids.")
                }
                Section {
                    ForEach([Clue.pinyin, .meaning]) { cue in option(cue) }
                } header: {
                    Text("Separate reveals")
                } footer: {
                    Text("These open only when you choose them. Next hint stops before either one.")
                }
                Section {
                    PrintComparison(text: "饭")
                    Toggle("Vary lettering on later cards", isOn: $mix)
                } header: {
                    Text("Recognize different hands")
                } footer: {
                    Text("Start in sign lettering. After each reading grade, the next review switches to another face. Writing always uses the same stroke model.")
                }
                Section {
                    Toggle("Haptic feedback", isOn: $feedback)
                    if feedback {
                        Toggle("Vary touch by association", isOn: $associations)
                        Toggle("Tap out tone contours", isOn: $tones)
                    }
                    Toggle("Put the next hint on the left", isOn: $left)
                } header: {
                    Text("Touch")
                } footer: {
                    Text("On supported devices, a soft tap accompanies water and feelings. A firmer tap accompanies a stop. Follow the tones plays a short pattern of lighter and stronger taps. The lines show the pattern on every device.")
                }
                Button("Restore hint defaults") {
                    encoded = ""
                    expanded = false
                    feedback = true
                    associations = true
                    names = true
                    tones = true
                    mix = false
                    left = false
                    readings = false
                }
            }
            .tint(.jade)
            .navigationTitle("Hints & touch")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }

    private func option(_ cue: Clue) -> some View {
        HStack(alignment: .center, spacing: 10) {
            if !cue.tellsAnswer {
                let canMove = cue != HintOptions(encoded).order.first(where: { !$0.tellsAnswer })
                Button {
                    var options = HintOptions(encoded)
                    options.earlier(cue)
                    encoded = options.storage
                } label: {
                    Image(systemName: "arrow.up").frame(width: 44, height: 44)
                }
                .buttonStyle(.borderless)
                .disabled(!canMove)
                .accessibilityLabel("Move \(cue.title) earlier")
                .accessibilityIdentifier("hint.earlier." + cue.rawValue)
            }
            Toggle(isOn: Binding(get: { !HintOptions(encoded).disabled.contains(cue) }, set: { enabled in
                var options = HintOptions(encoded)
                options.set(cue, enabled: enabled)
                encoded = options.storage
            })) {
                VStack(alignment: .leading, spacing: 4) {
                    Label(cue.title, systemImage: cue.icon).font(.body.weight(.medium))
                    Text(cue.detail).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }.accessibilityIdentifier("hint.toggle." + cue.rawValue)
        }
    }
}

/// Try a layered hint without touching a real card, history, or grade.
private struct HintSampler: View {
    @Environment(ReaderModel.self) private var model
    @State private var index = 0
    private let samples = [("还", "还没"), ("还", "还书"), ("清", "清水"), ("情", "心情"), ("饭", "米饭")]

    var body: some View {
        let (key, word) = samples[index]
        ScrollView {
            VStack(alignment: .leading, spacing: 19) {
                Text("Switch between 还没 and 还书 to compare the symbols and tones of 还. Try Shape to see what changes on the left of 清 and 情.")
                    .font(.callout).foregroundStyle(Color.secondaryInk)
                WordFlow(gap: 8) {
                    ForEach(samples.indices, id: \.self) { i in
                        Button { model.stopSpeaking(); index = i } label: {
                            Text(samples[i].1).font(.chinese(21)).padding(.horizontal, 12).frame(minHeight: 44)
                                .foregroundStyle(index == i ? Color.paper : .ink)
                                .background(index == i ? Color.jade : Color.wash, in: RoundedRectangle(cornerRadius: 11))
                        }.buttonStyle(.plain).accessibilityAddTraits(index == i ? .isSelected : [])
                        .accessibilityIdentifier("sample.\(i)")
                    }
                }
                if let entry = model.library.items[key] {
                    Highlight(word, match: key).font(.chinese(44)).frame(maxWidth: .infinity, minHeight: 98)
                        .background(Color.slip, in: RoundedRectangle(cornerRadius: 16))
                    HintShelf(item: entry, context: word, position: word.first == Character(key) ? 0 : 1, usage: .sample)
                        .id(index)
                }
                Text("Practice here stays out of your notebook.").font(.footnote).foregroundStyle(Color.secondaryInk)
            }
            .padding(20).frame(maxWidth: 560)
        }
        .modifier(FollowHints())
        .tactile(.selection, trigger: index)
        .frame(maxWidth: .infinity).foregroundStyle(Color.ink)
        .background(Color.paper.ignoresSafeArea())
        .navigationTitle("Try your hints").navigationBarTitleDisplayMode(.inline)
        .onDisappear { model.stopSpeaking() }
    }
}
