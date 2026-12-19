import SwiftUI
import HanziKit

/// The same six sheets as the printable guide. The source rectangles let
/// someone try a sign offline, including on a phone without Chinese OCR.
struct PrintedSign: Decodable, Identifiable {
    struct Region: Decodable {
        let label: String
        // Preserve non-dictionary information printed beside a target. Never
        // include these details in the Mandarin prompt or lookup key.
        let spoken: String?
        let x, y, width, height: CGFloat
        var rect: CGRect { CGRect(x: x, y: y, width: width, height: height) }
        var term: String { String(label.prefix { !$0.isWhitespace }) }
        var price: String? { label.split(separator: " ").dropFirst().first.map(String.init) }
    }

    let id, title, guide: String
    let regions: [Region]

    static let all: [PrintedSign] = {
        guard let file = Bundle.main.url(forResource: "Signs", withExtension: "json"),
              let data = try? Data(contentsOf: file) else { return [] }
        return (try? JSONDecoder().decode([PrintedSign].self, from: data)) ?? []
    }()

    @MainActor func exercise(_ model: ReaderModel) -> SignListening? {
        let matches = regions.flatMap { model.library.signMatches(model.library.segments(in: $0.label)) }
        return SignListening(matches, library: model.library, notebook: model.notebook, shuffle: !ReaderModel.rehearsal)
    }

    // These sheets are bundled PNGs, outside the asset catalog.
    @ViewBuilder var picture: some View {
        if let pixels = UIImage(named: id)?.cgImage {
            Image(decorative: pixels, scale: 1).resizable().scaledToFit()
        } else {
            Label("Picture unavailable", systemImage: "photo")
        }
    }

    func clips() -> [String: CGImage] {
        guard let image = UIImage(named: id)?.cgImage else { return [:] }
        var clips = [String: CGImage]()
        for region in regions where clips[region.term] == nil {
            clips[region.term] = image.cropping(to: region.rect)
        }
        return clips
    }
}

struct SignGallery: View {
    let select: (PrintedSign) -> Void

    var body: some View {
        if !PrintedSign.all.isEmpty {
            LabelLine("Try a picture", tint: .jade)
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 14) {
                    ForEach(PrintedSign.all) { sample in
                        Button { select(sample) } label: {
                            VStack(alignment: .leading, spacing: 8) {
                                sample.picture
                                    .clipShape(RoundedRectangle(cornerRadius: 9))
                                    .overlay(RoundedRectangle(cornerRadius: 9).stroke(Color.rule, lineWidth: 0.7))
                                Text(sample.title).font(.subheadline.weight(.medium))
                                    .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                            }.frame(width: 134, alignment: .leading).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                        .accessibilityLabel(sample.title)
                        .accessibilityIdentifier("sample." + sample.id)
                        .walk("sample." + sample.id) { select(sample) }
                    }
                }
            }.scrollIndicators(.hidden)
        }
    }
}

struct PrintedSignScreen: View {
    @Environment(ReaderModel.self) private var model
    let sample: PrintedSign
    let leave: () -> Void
    @State private var focus: Int?
    @State private var listening: SignListening?

    private func close() {
        model.stopSpeaking()
        leave()
    }

    private func hear(_ index: Int) {
        let key = sample.regions[index].term
        if focus == index {
            model.stopSpeaking()
            model.open(key)
        } else {
            focus = index
            model.say(key)
        }
    }

    var body: some View {
        if let listening {
            FindByEar(round: listening, clippings: sample.clips(), sheet: sample) { self.listening = nil }
        } else {
            Page(gap: 14) {
                TopBar(sample.title, back: close) {
                    if let lesson = sample.exercise(model) {
                        Button { listening = lesson } label: {
                            Label("Find by ear", systemImage: "waveform")
                                .font(.subheadline.weight(.semibold)).foregroundStyle(Color.jade)
                                .padding(.horizontal, 8).frame(minHeight: 44)
                        }.buttonStyle(.plain).accessibilityIdentifier("sample.play")
                            .walk("sample.play") { listening = lesson }
                    }
                }
            } content: {
                Text(sample.guide).font(.book(20, .regular)).lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
                artwork
                if let focus {
                    let line = sample.regions[focus]
                    HStack(spacing: 9) {
                        Tool("speaker.wave.2", "Hear the line again", "sample.hear") {
                            model.say(line.term)
                        }.foregroundStyle(Color.jade).background(Color.wash, in: Circle())
                        RowLink(text: line.term, annotation: line.price, mode: .pictures)
                    }
                } else {
                    Label("Tap a line to hear it. Tap it again to explore.", systemImage: "hand.tap")
                        .font(.subheadline).foregroundStyle(Color.secondaryInk)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Rule()
                LabelLine("On the page")
                let terms = sample.regions.map(\.term).reduce(into: [String]()) { seen, key in
                    if !seen.contains(key) { seen.append(key) }
                }
                WordList(terms: terms, mode: .pictures)
            }
            .sensoryFeedback(.selection, trigger: focus)
            .walk("sample.back", close)
        }
    }

    private var artwork: some View {
        sample.picture.accessibilityHidden(true)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.rule, lineWidth: 0.8))
            .overlay {
                GeometryReader { proxy in
                    let scale = proxy.size.width / 1080
                    ForEach(sample.regions.indices, id: \.self) { i in
                        let line = sample.regions[i]
                        let selected = focus == i
                        Button { hear(i) } label: {
                            RoundedRectangle(cornerRadius: 5)
                                .strokeBorder(.white, lineWidth: selected ? 4 : 0)
                                .overlay(RoundedRectangle(cornerRadius: 5)
                                    .strokeBorder(Color(red: 0.04, green: 0.34, blue: 0.31), lineWidth: selected ? 2 : 0))
                                .frame(width: line.width * scale, height: line.height * scale)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .position(x: line.rect.midX * scale, y: line.rect.midY * scale)
                        .accessibilityLabel(line.spoken ?? line.label)
                        .accessibilityHint(selected ? "Explore this expression." : "Hear this line.")
                        .accessibilityAddTraits(selected ? .isSelected : [])
                        .accessibilityIdentifier("ink." + sample.id + "." + String(i))
                        .walk("ink." + sample.id + "." + String(i)) { hear(i) }
                    }
                }
            }
    }
}
