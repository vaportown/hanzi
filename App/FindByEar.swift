import SwiftUI
import HanziKit

/// Move from sound to print without saving a photo or recording guesses.
struct FindByEar: View {
    @Environment(ReaderModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @State var round: SignListening
    let clippings: [String: CGImage]
    var sheet: PrintedSign? = nil
    let leave: () -> Void
    @State private var preferType = false
    @State private var started = false

    private func close() {
        model.stopSpeaking()
        leave()
    }

    private func next() {
        if round.last { close(); return }
        round.advance()
        model.say(round.target.key)
    }

    private func tryLine(_ key: String) {
        round.choose(key)
        // A long, incorrect line may still be playing when the answer appears.
        model.say(key)
    }

    private func reveal() {
        round.reveal()
        model.say(round.target.key)
    }

    var body: some View {
        let rows = round.choices
        let photo = rows.allSatisfy { clippings[$0.key] != nil }
        let showPhoto = !preferType && photo
        Page(gap: 16) {
            TopBar("Find by ear", back: close) {
                if photo {
                    Button { preferType.toggle() } label: {
                        Label(showPhoto ? "Type" : "Photo", systemImage: showPhoto ? "textformat" : "photo")
                            .font(.subheadline.weight(.semibold)).foregroundStyle(Color.jade)
                            .padding(.horizontal, 9).frame(minHeight: 44)
                    }.buttonStyle(.plain).accessibilityIdentifier("find.format")
                        .accessibilityLabel(showPhoto ? "Switch to typed lines" : "Show the original lettering")
                        .walk("find.format") { preferType.toggle() }
                }
            }
        } content: {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    LabelLine(sheet?.title ?? (showPhoto ? "From your photo" : "On your sign"), tint: .jade)
                    Spacer()
                    Text("\(round.index + 1) of \(round.lines.count)")
                        .font(.footnote.monospacedDigit()).foregroundStyle(Color.secondaryInk)
                }
                Playback(text: round.target.key, prefix: "find")
                if !round.shown {
                    let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading))
                        : AnyLayout(HStackLayout(spacing: 10))
                    layout {
                        Text("Tap what you hear.").font(.book(22)).frame(maxWidth: .infinity, alignment: .leading)
                        if let clue = round.hint(in: model.library), clue.drawable {
                            PictureButton(picture: clue)
                        }
                    }
                }
            }
            VStack(spacing: 9) {
                ForEach(rows, id: \.key) { line in
                    choice(line, clip: showPhoto ? clippings[line.key] : nil)
                }
            }
            if round.shown, let item = model.library.items[round.target.key] {
                result(item)
            } else {
                if let clue = round.clue(in: model.library) {
                    Text(clue).font(.body).lineSpacing(3).foregroundStyle(Color.secondaryInk)
                        .fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("find.retry")
                }
                Button(action: reveal) {
                    Label("Show me", systemImage: "eye").font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.jade).frame(maxWidth: .infinity, minHeight: 44)
                }.buttonStyle(.plain).accessibilityIdentifier("find.show").walk("find.show", reveal)
            }
        }
        .id(round.index)
        .onAppear {
            guard !started else { return }
            started = true
            model.say(round.target.key)
        }
        .tactile(.selection, trigger: round.shown) { _, shown in shown && round.attempt == round.target.key }
        .walk("find.back", close)
    }

    private func choice(_ line: SignMatch, clip: CGImage?) -> some View {
        let answer = round.shown && round.target == line
        let retry = !round.shown && round.attempt == line.key
        let description = clip == nil ? nil : sheet?.regions.first { $0.term == line.key }?.spoken
        return Button { tryLine(line.key) } label: {
            HStack(spacing: 10) {
                if let clip {
                    Image(decorative: clip, scale: 1).resizable().scaledToFit()
                        .frame(maxWidth: .infinity, maxHeight: 65, alignment: .leading)
                } else {
                    Text(line.source).font(model.hanFont(line.key.count > 6 ? 23 : 29))
                        .fixedSize(horizontal: false, vertical: true).multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    if let price = line.price {
                        Text(price).font(.subheadline.monospacedDigit()).foregroundStyle(Color.vermilion)
                            .minimumScaleFactor(0.8).lineLimit(1).layoutPriority(1)
                    }
                }
                if round.shown || retry {
                    Image(systemName: answer ? "checkmark.circle.fill" : "speaker.wave.2")
                        .foregroundStyle(answer ? Color.jade : Color.secondaryInk)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 52).padding(.horizontal, 14).padding(.vertical, 6)
            .background(answer || retry ? Color.wash : Color.slip, in: RoundedRectangle(cornerRadius: 12))
            .overlay {
                RoundedRectangle(cornerRadius: 12).stroke(answer ? Color.jade : retry ? Color.secondaryInk : Color.rule,
                                                        lineWidth: answer ? 1.5 : 0.75)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("find.line." + line.key)
        .accessibilityLabel(description ?? [line.source, line.price].compactMap { $0 }.joined(separator: " "))
        .accessibilityAddTraits(answer ? .isSelected : [])
        .accessibilityHint(round.shown ? "Hear this line again." : "Choose this line.")
        .walk("find.line." + line.key) { tryLine(line.key) }
    }

    private func result(_ item: Reading) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Button { model.open(item.text) } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(model.useLocalReading ? item.taiwanReading : item.displayReading).font(.headline).foregroundStyle(Color.jade)
                        Text(item.meaning).font(.book(24))
                    }
                    Spacer()
                    Image(systemName: "arrow.up.right").foregroundStyle(Color.jade)
                }.multilineTextAlignment(.leading).frame(minHeight: 48).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityIdentifier("find.answer")
            .accessibilityHint("Explore this expression.")
            .walk("find.answer") { model.open(item.text) }
            Button(action: next) {
                Label(round.last ? "Back to the sign" : "Hear another", systemImage: round.last ? "text.viewfinder" : "waveform")
            }.buttonStyle(ReadingAction()).accessibilityIdentifier("find.next").walk("find.next", next)
            Text(item.note).font(.body).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
        }
    }
}
