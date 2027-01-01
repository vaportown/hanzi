import SwiftUI
import HanziKit

struct SelectedWord: Identifiable, Equatable {
    let line: Int
    let span: WordSpan
    var id: String { "\(line).\(span.first)" }
}

/// There are no spaces or color cues in the first view. Opaque local links
/// expose exactly the same words as the more spacious, divided view.
struct PassageText: View {
    @Environment(ReaderModel.self) private var model
    let content: PassageLine
    let line: Int
    let breaks: Bool
    var size: CGFloat = 26
    var book = false
    var highlight: Range<Int>?
    var tint: Color = .ink
    var select: (SelectedWord) -> Void

    /// A closing mark belongs on the previous button’s line. Keep it
    /// outside the tappable range so a bookmark keeps the word's offset.
    private struct GroupedWord: Identifiable {
        let span: WordSpan
        var closing = ""
        var id: Int { span.first }
    }

    private func spelling(_ span: WordSpan) -> String {
        String(content.shown(model.order).dropFirst(span.first).prefix(span.text.count))
    }

    private func groups(_ spans: [WordSpan]) -> [GroupedWord] {
        var result = [GroupedWord]()
        for span in spans {
            if !span.known, !result.isEmpty,
               span.text.allSatisfy({ "。，？！、：；”’）】》」…".contains($0) }) {
                result[result.count - 1].closing += span.text
            } else {
                result.append(GroupedWord(span: span))
            }
        }
        return result
    }

    var body: some View {
        let spans = content.spans(in: model.library)
        Group {
            if breaks {
                WordFlow(gap: 4, lineGap: 5) {
                    ForEach(groups(spans)) { word in
                        let span = word.span
                        if span.known {
                            HStack(spacing: 0) {
                                Button { select(SelectedWord(line: line, span: span)) } label: {
                                    Text(spelling(span))
                                        .fixedSize(horizontal: false, vertical: true)
                                        .padding(.horizontal, 6)
                                        .frame(minWidth: 44, minHeight: 44)
                                        .background(tint.opacity(0.085), in: RoundedRectangle(cornerRadius: 7))
                                        .foregroundStyle(highlight?.overlaps(span.range) == true ? Color.vermilion : tint)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("\(spelling(span)), position \(span.first + 1)")
                                .accessibilityIdentifier("word.\(line).\(span.first)")
                                // A flexible punctuation label otherwise takes
                                // half the line and squeezes the word into “…”.
                                if !word.closing.isEmpty {
                                    Text(word.closing).fixedSize().foregroundStyle(tint)
                                }
                            }
                        } else if !(span.text + word.closing).trimmingCharacters(in: .whitespaces).isEmpty {
                            Text(span.text + word.closing).fixedSize(horizontal: false, vertical: true)
                                .foregroundStyle(tint)
                        }
                    }
                }
            } else {
                Text(links(spans)).lineSpacing(7)
                    .tint(tint)
                    .environment(\.openURL, OpenURLAction { url in
                        guard url.scheme == "hanzi-word", let first = Int(url.lastPathComponent),
                              let span = spans.first(where: { $0.known && $0.first == first }) else { return .discarded }
                        select(SelectedWord(line: line, span: span))
                        return .handled
                    })
                    .accessibilityHint("Tap a word for hints. Words gives you larger buttons.")
                    .accessibilityIdentifier("line.\(line)")
            }
        }
        .font(.custom(model.order.traditional ? (book ? "Songti TC" : "PingFangTC-Regular") :
                          (book ? "HanziBook-Regular" : "PingFangSC-Regular"), size: size, relativeTo: .body))
        .environment(\.locale, model.hanLocale)
        .environment(\.layoutDirection, .leftToRight)
        .fixedSize(horizontal: false, vertical: true)
        .walk("line.\(line).first") {
            if let first = spans.first(where: \.known) { select(SelectedWord(line: line, span: first)) }
        }
        .walk("line.\(line).last") {
            if let last = spans.last(where: \.known) { select(SelectedWord(line: line, span: last)) }
        }
    }

    private func links(_ spans: [WordSpan]) -> AttributedString {
        var text = AttributedString()
        for span in spans {
            var piece = AttributedString(spelling(span))
            piece.foregroundColor = tint
            if span.known {
                piece.link = URL(string: "hanzi-word://read/\(span.first)")
                piece.underlineStyle = Text.LineStyle(pattern: .solid, color: .clear)
            }
            if let highlight, highlight.overlaps(span.range) {
                let range = highlight.clamped(to: span.range)
                let a = piece.characters.index(piece.startIndex, offsetBy: range.lowerBound - span.first)
                let b = piece.characters.index(a, offsetBy: range.count)
                piece[a..<b].backgroundColor = Color.vermilion.opacity(0.18)
                piece[a..<b].underlineStyle = Text.LineStyle(pattern: .solid, color: .vermilion)
            }
            text.append(piece)
        }
        return text
    }
}

struct SaveFromReading: View {
    @Environment(ReaderModel.self) private var model
    let key: String
    let pin: BookmarkSource?

    var body: some View {
        let saved = model.notebook.saved.contains(key)
        let pinned = saved && (pin == nil || model.notebook.source(for: key) == pin)
        let label = pinned ? "Saved" : saved ? "Link this line" : "Save"
        Button { toggle(pinned) } label: {
            Label(label, systemImage: pinned ? "bookmark.fill" : "bookmark")
                .frame(minHeight: 44).contentShape(Rectangle())
        }
        .accessibilityLabel(pinned ? "Remove \(key) from the notebook" : "\(label) · \(key)")
        .accessibilityIdentifier("scene.save")
        .walk("scene.save") { toggle(pinned) }
        .tactile(.selection, trigger: pinned)
    }

    private func toggle(_ pinned: Bool) {
        if !pinned, let pin {
            model.record(Mark(key, "save", value: pin.value))
        } else {
            model.save(key)
        }
    }
}

struct WordInspector: View {
    @Environment(ReaderModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let line: PassageLine
    let selection: SelectedWord
    /// Only curated passages can supply a location for the shared notebook.
    let scene: Passage?
    let requested: (ReadingHelp) -> Void
    let open: (String, WordOccurrence?) -> Void
    @State private var part: Int?
    @State private var settings = false

    var body: some View {
        let span = selection.span
        let offset = span.first + (part ?? 0)
        let key = part.map { String(span.key.dropFirst($0).prefix(1)) } ?? span.key
        let shown = line.shown(model.order)
        let surface = String(shown.dropFirst(span.first).prefix(span.text.count))
        let selected = String(shown.dropFirst(offset).prefix(key.count))
        let position = key.count == 1 ? line.occurrence(at: offset, in: model.library) : nil
        let source = scene?.source(of: key, line: selection.line, offset: offset)
        Page(gap: 13) {
            HStack {
                Text("In this line").font(.book(22))
                Spacer()
                Tool("paintpalette", "Hints and touch", "inspect.settings") { settings = true }
                Tool("xmark", "Close", "inspect.close") { dismiss() }
                    .walk("inspect.close") { dismiss() }
            }.padding(.leading, 22).padding(.trailing, 11).padding(.top, 12)
        } content: {
            Highlight(shown, match: selected, at: offset)
                .font(.chinese(21)).fixedSize(horizontal: false, vertical: true)
                .accessibilityLabel("\(shown), selected \(selected), position \(offset + 1)")
                .accessibilityIdentifier("inspect.line")
            if span.text.count > 1 && model.library.items[span.key] != nil {
                let letters = Array(surface)
                WordFlow(gap: 5) {
                    Button { part = nil } label: {
                        Text("Together").font(.subheadline.weight(.medium))
                            .padding(.horizontal, 10).frame(minHeight: 44)
                            .foregroundStyle(part == nil ? Color.paper : Color.jade)
                            .background(part == nil ? Color.jade : Color.wash, in: RoundedRectangle(cornerRadius: 10))
                    }.accessibilityAddTraits(part == nil ? .isSelected : [])
                    ForEach(letters.indices, id: \.self) { i in
                        Button { part = i } label: {
                            Text(String(letters[i])).font(.chinese(25))
                                .frame(minWidth: 44, minHeight: 44)
                                .foregroundStyle(part == i ? Color.paper : Color.jade)
                                .background(part == i ? Color.jade : Color.wash, in: RoundedRectangle(cornerRadius: 10))
                        }
                        .accessibilityLabel("\(String(letters[i])), character \(i + 1) of \(letters.count)")
                        .accessibilityAddTraits(part == i ? .isSelected : [])
                        .accessibilityIdentifier("inspect.part.\(i)")
                        .walk("inspect.part.\(i)") { part = i }
                    }
                }.buttonStyle(.plain).tactile(.selection, trigger: part)
            }
            if model.library.items[key] == nil, let note = Scripts.variant(span.text) {
                VariantPanel(note: note)
            } else if let item = model.library.items[key] {
                PrintedText(text: selected, face: .sign, size: key.count == 1 ? 90 : min(58, 280 / CGFloat(key.count)))
                    .frame(maxWidth: .infinity, minHeight: 80)
                HintShelf(item: item, context: position?.text, position: position?.index, shown: selected, usage: .scene) {
                    requested(ReadingHelp($0))
                }.id("\(key)-\(offset)")
                Rule()
                WordFlow(gap: 26) {
                    if scene?.heldOut != true {
                        SaveFromReading(key: key, pin: source)
                    }
                    Button {
                        requested(.connections)
                        open(key, position)
                        dismiss()
                    } label: {
                        Label("Explore", systemImage: "book.pages").frame(minHeight: 44)
                    }.accessibilityIdentifier("inspect.explore")
                }.font(.headline).foregroundStyle(Color.jade)
                if scene == nil {
                    Text("Only dictionary entries you save or reveal in Explore go to the shared notebook. Your excerpt stays here.")
                        .font(.footnote).foregroundStyle(Color.secondaryInk)
                }
            }
        }
        .modifier(FollowHints())
        .onChange(of: part) { model.stopSpeaking() }
        .onDisappear { model.stopSpeaking() }
        .foregroundStyle(Color.ink).tint(.jade)
        .sheet(isPresented: $settings) { HintSettings() }
        .presentationDragIndicator(.visible)
        .presentationDetents([.large])
    }
}
