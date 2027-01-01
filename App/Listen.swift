import SwiftUI
import HanziKit

/// Hear the line first. Familiar words stay visible even if the whole phrase is new.
struct ListenScreen: View {
    @Environment(ReaderModel.self) private var model
    let place: Place
    @State private var position = 0
    @State private var uncovered = Set<Int>()
    @State private var showAll = false
    @State private var started = false

    private var phrases: [String] { place.phrases }

    private func reveal(_ item: Reading) {
        guard !showAll else { return }
        showAll = true
        model.record(Mark(item.text, "reveal"))
    }

    private func move(_ delta: Int) {
        guard !phrases.isEmpty else { return }
        position = (position + delta + phrases.count) % phrases.count
        uncovered = []
        showAll = false
        model.say(phrases[position])
    }

    var body: some View {
        Page {
            TopBar("Listen first") { SearchTool() }
        } content: {
            if phrases.indices.contains(position), let item = model.library.items[phrases[position]] {
                let familiar = model.library.familiarPositions(in: item.text, seen: model.notebook.seen.subtracting([item.text]))
                HStack {
                    LabelLine(place.title, tint: .jade)
                    Spacer()
                    Text("\(position + 1) of \(phrases.count)").font(.footnote).foregroundStyle(Color.secondaryInk)
                }
                Playback(text: item.text, prefix: "listen")
                tiles(item, familiar: familiar)
                if !showAll, let picture = model.library.picture(for: item.text), picture.drawable {
                    PictureButton(picture: picture).id(item.text).frame(maxWidth: .infinity)
                }
                if showAll {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(model.useLocalReading ? item.taiwanReading : item.displayReading).font(.headline).foregroundStyle(Color.jade)
                        Text(item.meaning).font(.book(27)).accessibilityIdentifier("listen.meaning")
                        Text(item.note).font(.body).lineSpacing(3)
                    }
                    Button { model.open(item.text) } label: {
                        Label("Explore the phrase", systemImage: "arrow.up.right")
                    }.buttonStyle(ReadingAction()).accessibilityIdentifier("listen.open")
                } else {
                    Text(familiar.isEmpty ? "Tap a space to reveal a character. Tap once more to explore its strokes."
                         : "Words you’ve met stay visible. Tap a space to fill it in, or a character to explore it.")
                        .font(.body).lineSpacing(3).foregroundStyle(Color.secondaryInk)
                    Button { reveal(item) } label: {
                        Label("Show the whole line", systemImage: "text.alignleft")
                    }.buttonStyle(ReadingAction()).accessibilityIdentifier("listen.show")
                        .walk("listen.show") { reveal(item) }
                }
                Rule()
                if phrases.count > 1 {
                    HStack {
                        Tool("arrow.left", "Previous phrase", "listen.previous") { move(-1) }
                        Spacer()
                        Button { move(1) } label: {
                            HStack {
                                Text("Another phrase").font(.subheadline.weight(.semibold))
                                Image(systemName: "arrow.right")
                            }.foregroundStyle(Color.jade).frame(minHeight: 46)
                        }.buttonStyle(.plain).accessibilityIdentifier("listen.next")
                    }
                }
            }
        }
        .onAppear {
            guard !started, !phrases.isEmpty else { return }
            started = true
            position = phrases.firstIndex { !model.notebook.seen.contains($0) } ?? 0
            model.say(phrases[position])
        }
        .onDisappear { model.stopSpeaking() }
    }

    private func tiles(_ item: Reading, familiar: Set<Int>) -> some View {
        let letters = item.letters
        let count = letters.count > 6 ? min(5, (letters.count + 1) / 2) : letters.count
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: count), spacing: 10) {
            ForEach(letters.indices, id: \.self) { index in
                let visible = showAll || uncovered.contains(index) || familiar.contains(index)
                let letter = letters[index]
                let shown = model.spelling(letter, within: item.text, at: index)
                Button {
                    if visible {
                        model.open(letter, within: item.text, at: index)
                    } else {
                        uncovered.insert(index)
                    }
                } label: {
                    ZStack {
                        RoundedRectangle(cornerRadius: 9).fill(visible ? Color.slip : Color.wash)
                        if visible {
                            Text(shown).font(model.hanFont(42)).minimumScaleFactor(0.6).lineLimit(1)
                                .foregroundStyle(familiar.contains(index) ? Color.ink : Color.vermilion)
                        } else {
                            Capsule().fill(Color.secondaryInk.opacity(0.6)).frame(width: 21, height: 2).offset(y: 13)
                        }
                    }.frame(height: 74)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(visible ? "Explore \(shown)" : "Reveal character \(index + 1)")
                .accessibilityIdentifier("listen.tile.\(index)")
                .tactile(.selection, trigger: uncovered.contains(index))
            }
        }.padding(.vertical, 16)
    }
}

struct Playback: View {
    @Environment(ReaderModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    let text: String
    let prefix: String

    var body: some View {
        let playback = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8))
            : AnyLayout(HStackLayout(spacing: 12))
        playback {
            Button { model.say(text) } label: {
                Label("Hear again", systemImage: "waveform")
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .foregroundStyle(Color.paper).background(Color.jade, in: Capsule())
            }.accessibilityIdentifier(prefix + ".replay").walk(prefix + ".replay") { model.say(text) }
            Button { model.say(text, slowly: true) } label: {
                Label("Slower", systemImage: "tortoise")
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.horizontal, 16)
                    .frame(maxWidth: typeSize.isAccessibilitySize ? .infinity : nil, minHeight: 52)
                    .foregroundStyle(Color.jade).background(Color.wash, in: Capsule())
            }.accessibilityIdentifier(prefix + ".slow").walk(prefix + ".slow") { model.say(text, slowly: true) }
        }.buttonStyle(.plain).font(.subheadline.weight(.semibold))
    }
}
