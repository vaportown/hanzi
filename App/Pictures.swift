import SwiftUI
import HanziKit

enum CueMode: String, CaseIterable {
    static var preferred: Self { UserDefaults.standard.bool(forKey: "lists.readings") ? .readings : .hanzi }
    case hanzi = "Hanzi"
    case pictures = "Pictures"
    case readings = "Readings"
}

struct CuePicker: View {
    @Binding var selection: CueMode

    var body: some View {
        HStack(spacing: 3) {
            ForEach(CueMode.allCases, id: \.self) { mode in
                let current = mode == selection
                Button { selection = mode } label: {
                    Text(mode.rawValue).font(.subheadline.weight(current ? .semibold : .regular))
                        .lineLimit(1).minimumScaleFactor(0.45).padding(.horizontal, 5)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .foregroundStyle(current ? Color.jade : Color.secondaryInk)
                        .background(current ? Color.slip : Color.clear, in: Capsule())
                        .overlay { if current { Capsule().stroke(Color.jade.opacity(0.22)) } }
                        .contentShape(Rectangle())
                }.buttonStyle(.plain)
                    .accessibilityIdentifier("cues." + mode.rawValue)
                    .walk("cues." + mode.rawValue) { selection = mode }
                    .accessibilityAddTraits(current ? .isSelected : [])
            }
        }
        .padding(3).background(Color.wash, in: Capsule())
        .tactile(.selection, trigger: selection)
    }
}

extension Picture {
    /// Missing tokens can reverse a meaning, for example a minus sign and a
    /// chili. Suppress the entire clue if this phone lacks one symbol.
    @MainActor var drawable: Bool {
        glyphs.allSatisfy { !$0.hasPrefix("@") || UIImage(systemName: String($0.dropFirst())) != nil }
    }
}

struct PictureStrip: View {
    let picture: Picture
    var size: CGFloat = 23
    var tint: Color = .jade
    var body: some View {
        HStack(spacing: size * 0.16) {
            ForEach(picture.glyphs.indices, id: \.self) { i in
                let glyph = picture.glyphs[i]
                if glyph.hasPrefix("@") {
                    Image(systemName: String(glyph.dropFirst()))
                        .resizable().scaledToFit().foregroundStyle(tint)
                        .frame(width: size, height: size * 0.88)
                } else {
                    Text(glyph).font(.system(size: size)).lineLimit(1)
                }
            }
        }
        .fixedSize()
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Picture hint. " + picture.label)
        .accessibilityIdentifier("picture." + picture.subject)
    }
}

/// This view owns the hint state locally. It never opens the reader or
/// records a mark. On compact screens the pictures replace the button text.
struct PictureButton: View {
    let picture: Picture
    var forWord = false
    @State private var shown = false

    var body: some View {
        Button { shown.toggle() } label: {
            HStack(spacing: 6) {
                if shown {
                    VStack(spacing: 1) {
                        PictureStrip(picture: picture, size: forWord ? 20 : 26, tint: .paper)
                        if forWord { Text("Whole word").font(.caption2.weight(.medium)) }
                    }
                } else {
                    Image(systemName: "lightbulb")
                    Text(forWord ? "Word hint" : "Hint").lineLimit(1).minimumScaleFactor(0.75)
                }
            }
            .foregroundStyle(shown ? Color.paper : Color.jade).font(.subheadline.weight(.semibold))
            .padding(.horizontal, shown ? 9 : 12)
            .frame(minWidth: 74, minHeight: 38)
            .background(shown ? Color.jade : Color.jade.opacity(0.08), in: Capsule())
            .frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("picture.hint")
        .accessibilityLabel(shown ? "Hide picture" : (forWord ? "Picture for the whole word" : "Show picture hint"))
        .accessibilityValue(shown ? (forWord ? "Whole word. " : "") + picture.label : "")
        .tactile(.selection, trigger: shown)
        .walk("picture.hint") { shown.toggle() }
    }
}
