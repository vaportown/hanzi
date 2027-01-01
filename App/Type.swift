import SwiftUI
import HanziKit

extension Color {
    init(day: UInt32, night: UInt32) {
        self.init(uiColor: UIColor { trait in
            let n = trait.userInterfaceStyle == .dark ? night : day
            return UIColor(red: CGFloat(n >> 16) / 255, green: CGFloat((n >> 8) & 255) / 255,
                           blue: CGFloat(n & 255) / 255, alpha: 1)
        })
    }
    static let paper = Color(day: 0xFAF7EF, night: 0x151B19)
    static let slip = Color(day: 0xFFFEFA, night: 0x222A26)
    static let ink = Color(day: 0x1A2E2A, night: 0xF8F2E4)
    static let secondaryInk = Color(day: 0x606862, night: 0xB9C4BC)
    static let vermilion = Color(day: 0xB43120, night: 0xFF8D70)
    static let jade = Color(day: 0x10635A, night: 0x89D2BB)
    static let rule = Color(day: 0xD8D6C8, night: 0x3C4942)
    static let wash = Color(day: 0xEFECE1, night: 0x26332E)
}

extension Font {
    static func book(_ size: CGFloat, _ weight: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: weight, design: .serif)
    }
    static func chinese(_ size: CGFloat) -> Font {
        .custom("Songti SC", size: size, relativeTo: .body)
    }
}

struct Seal: View {
    let size: CGFloat
    var body: some View {
        Image("Seal").resizable().interpolation(.high).frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: size * 0.21, style: .continuous))
            .accessibilityHidden(true)
    }
}

struct Rule: View {
    var body: some View { Rectangle().fill(Color.rule).frame(height: 0.7) }
}

struct LabelLine: View {
    let text: String
    var tint: Color = .secondaryInk
    init(_ text: String, tint: Color = .secondaryInk) { self.text = text; self.tint = tint }
    var body: some View {
        Text(text.uppercased()).font(.caption2.weight(.bold)).tracking(1.45).foregroundStyle(tint)
    }
}

struct Tool: View {
    let icon, name, key: String
    var action: () -> Void
    init(_ icon: String, _ name: String, _ key: String, action: @escaping () -> Void) {
        self.icon = icon; self.name = name; self.key = key; self.action = action
    }
    var body: some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 19, weight: .medium))
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel(name).accessibilityIdentifier(key)
    }
}

struct TopBar<Actions: View>: View {
    @Environment(ReaderModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let title: String
    let root: Bool
    let back: (() -> Void)?
    let actions: Actions
    init(_ title: String, root: Bool = false, back: (() -> Void)? = nil, @ViewBuilder actions: () -> Actions) {
        self.title = title
        self.root = root
        self.back = back
        self.actions = actions()
    }
    var body: some View {
        HStack(spacing: 0) {
            if root {
                Seal(size: 30).padding(.leading, 9).padding(.trailing, 10)
            } else {
                Tool("chevron.left", "Back", "back") {
                    if let back { back() } else { dismiss() }
                }
            }
            Text(title).font(.book(root ? 28 : 21)).lineLimit(1).minimumScaleFactor(0.72)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            actions
        }
        .padding(.horizontal, 13).padding(.vertical, 4)
        .background(Color.paper)
    }
}

struct SearchTool: View {
    @Environment(ReaderModel.self) private var model
    var body: some View {
        Tool("magnifyingglass", "Look up a character or word", "search") { model.searchVisible = true }
    }
}

struct SaveTool: View {
    @Environment(ReaderModel.self) private var model
    let text: String
    var source: BookmarkSource?
    var identifier = "save"

    private func toggle() {
        if let source, !model.notebook.saved.contains(text) {
            model.record(Mark(text, "save", value: source.value))
        } else { model.save(text) }
    }

    var body: some View {
        let saved = model.notebook.saved.contains(text)
        Tool(saved ? "bookmark.fill" : "bookmark", saved ? "Remove bookmark" : "Save to notebook", identifier) {
            toggle()
        }
        .foregroundStyle(saved ? Color.vermilion : Color.ink)
        .tactile(.selection, trigger: saved)
        .walk("bookmark") { toggle() }
    }
}

struct Page<Header: View, Content: View>: View {
    var header: Header
    var content: Content
    let gap: CGFloat
    /// On iPad, a reading column, or the full width for two columns.
    let wide: Bool
    @Environment(\.horizontalSizeClass) private var width
    init(gap: CGFloat = 21, wide: Bool = false, @ViewBuilder header: () -> Header, @ViewBuilder content: () -> Content) {
        self.gap = gap
        self.wide = wide
        self.header = header()
        self.content = content()
    }
    var body: some View {
        VStack(spacing: 0) {
            header.frame(maxWidth: width == .regular ? (wide ? 1180 : 820) : .infinity)
            ScrollView {
                VStack(alignment: .leading, spacing: gap) { content }
                    .padding(.horizontal, width == .regular ? 32 : 22).padding(.top, 9).padding(.bottom, 32)
                    .frame(maxWidth: width == .regular ? (wide ? 1180 : 820) : .infinity, alignment: .leading)
                    .frame(maxWidth: .infinity)
            }.scrollIndicators(.hidden)
        }
        .background(Color.paper.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .navigationBarBackButtonHidden(true)
    }
}

struct RowLink: View {
    @Environment(ReaderModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    let text: String
    var source: String? = nil
    var annotation: String?
    /// Without an explicit mode, lists show Hanzi alone unless the reader
    /// asked for readings in settings.
    var mode: CueMode? = nil
    var practice = false
    var action: (() -> Void)?
    @AppStorage("lists.readings") private var listReadings = false
    var body: some View {
        let mode = mode ?? (listReadings ? .readings : .hanzi)
        if let item = model.library.items[text] {
            Button {
                if let action { action() } else { model.open(text, practice: practice) }
            } label: {
                HStack(spacing: 12) {
                    let stacked = typeSize.isAccessibilitySize && (text.count > 4 || mode == .readings)
                    let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
                        : AnyLayout(HStackLayout(spacing: 12))
                    layout {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(source ?? model.spelling(text)).font(model.hanFont(text.count > 4 ? 21 : 25))
                                .environment(\.locale, model.hanLocale)
                            if (model.order == .compare || mode == .readings), model.library.supportsForms,
                               item.traditional != text {
                                let showTraditional = (source ?? model.spelling(text)) == text
                                Text(showTraditional ? item.traditional : text)
                                    .font(.body).foregroundStyle(Color.secondaryInk)
                                    .environment(\.locale, Locale(identifier: showTraditional ? "zh-Hant-TW" : "zh-Hans"))
                            }
                        }.multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                            .layoutPriority(1)
                        if !stacked { Spacer(minLength: 0) }
                        if let annotation {
                            Text(annotation).font(.footnote.monospacedDigit()).foregroundStyle(Color.vermilion)
                                .lineLimit(1).minimumScaleFactor(0.7)
                        }
                        if mode == .pictures, let picture = model.library.picture(for: text), picture.drawable {
                            PictureStrip(picture: picture)
                        } else if mode == .readings {
                            VStack(alignment: stacked ? .leading : .trailing, spacing: 3) {
                                PinyinLine(model.useLocalReading ? item.taiwanReading : item.displayReading).font(.subheadline).foregroundStyle(Color.jade)
                                Text(item.meaning).font(.footnote).foregroundStyle(Color.secondaryInk)
                            }.multilineTextAlignment(stacked ? .leading : .trailing)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(Color.secondaryInk)
                }.padding(.vertical, 10).frame(minHeight: 55).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityIdentifier("term." + text)
        }
    }
}

struct WordList: View {
    let terms: [String]
    var mode: CueMode? = nil
    var practice = false
    var body: some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(terms, id: \.self) { text in
                RowLink(text: text, mode: mode, practice: practice)
                Rule()
            }
        }
    }
}

struct ReadingAction: ButtonStyle {
    var fill: Color = .jade
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.subheadline.weight(.semibold))
            .frame(maxWidth: .infinity, minHeight: 48).padding(.horizontal, 8)
            .foregroundStyle(Color.paper).background(fill.opacity(configuration.isPressed ? 0.72 : 1),
                                                 in: RoundedRectangle(cornerRadius: 13))
    }
}
