import SwiftUI
import HanziKit

/// Keep the original order of the print. Only the folded receipt changes
/// layout on small screens. Its cells carry their original offsets.
struct PassageMaterial: View {
    @Environment(ReaderModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.horizontalSizeClass) private var width
    let scene: Passage
    var breaks = false
    var pinned: BookmarkSource?
    var savedKey: String?
    var translated = false
    let select: (SelectedWord) -> Void
    @State private var revealed = Set<Int>()
    @State private var speaking: Int?

    var body: some View {
        if scene.story {
            conversation
        } else {
            VStack(alignment: .leading, spacing: 13) {
                HStack(alignment: .firstTextBaseline) {
                    Label(scene.label, systemImage: scene.symbol)
                        .font(.subheadline.weight(.medium)).foregroundStyle(Color.jade)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 12)
                    if let time = scene.time {
                        Text(time).font(.caption.monospacedDigit()).foregroundStyle(Color.secondaryInk)
                            .fixedSize()
                    }
                }
                switch scene.format {
                case .message:
                    lines(size: 26).padding(16)
                        .background(Color.jade.opacity(0.085),
                                    in: UnevenRoundedRectangle(topLeadingRadius: 5, bottomLeadingRadius: 19,
                                                               bottomTrailingRadius: 19, topTrailingRadius: 19))
                case .receipt:
                    dashed
                    if scene.id == 102 {
                        if typeSize.isAccessibilitySize { foldedReceipt }
                        else { receipt }
                    } else {
                        lines(size: 24)
                    }
                    dashed
                case .board, .notice:
                    lines(size: 25)
                        .padding(.horizontal, 16).padding(.vertical, 19)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.slip, in: RoundedRectangle(cornerRadius: 9))
                        .overlay { RoundedRectangle(cornerRadius: 9).stroke(Color.jade, lineWidth: 1.3) }
                        .overlay(alignment: .topLeading) {
                            Capsule().fill(Color.jade).frame(width: 52, height: 5).offset(x: 16, y: -2)
                        }
                case .note, .shapes, .saying, .story:
                    lines(size: scene.format == .saying ? 24 : 27, book: true)
                        .padding(.horizontal, 15).padding(.vertical, 17)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.slip, in: RoundedRectangle(cornerRadius: 12))
                        .overlay(alignment: .leading) {
                            Capsule().fill(Color.vermilion.opacity(0.7)).frame(width: 3).padding(.vertical, 13)
                        }
                }
            }
        }
    }

    private var dashed: some View {
        GeometryReader { geo in
            Path { path in
                path.move(to: .zero)
                path.addLine(to: .init(x: geo.size.width, y: 0))
            }.stroke(Color.secondaryInk.opacity(0.55), style: StrokeStyle(lineWidth: 0.9, dash: [4, 4]))
        }.frame(height: 1)
    }

    private func marker(_ line: Int) -> Range<Int>? {
        guard let pinned, let savedKey, pinned.line == line else { return nil }
        return pinned.offset..<(pinned.offset + savedKey.count)
    }

    private func lines(size: CGFloat, book: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(scene.lines.indices, id: \.self) { i in
                let measure = width == .regular && typeSize <= .xLarge ? size + 5 : size
                PassageText(content: scene.lines[i], line: i, breaks: breaks, size: measure,
                            book: book, highlight: marker(i), select: select)
                    .id("passage-\(i)")
            }
        }
    }

    // Keep each instruction intact at large sizes, with a divider between
    // dishes. The final column always ends its own order.
    private var foldedReceipt: some View {
        VStack(alignment: .leading, spacing: 11) {
            ForEach(scene.lines.indices, id: \.self) { i in
                let row = scene.lines[i].spans(in: model.library).filter(\.known)
                WordFlow(gap: 22, lineGap: 6) {
                    ForEach(row) { span in
                        receiptCell(span, line: i, expanded: false)
                    }
                }
                if i + 1 < scene.lines.count { Rule() }
            }
        }.environment(\.layoutDirection, .leftToRight)
    }

    private func receiptCell(_ span: WordSpan, line i: Int, expanded: Bool) -> some View {
        let text = String(scene.lines[i].shown(model.order).dropFirst(span.first).prefix(span.text.count))
        return Button { select(SelectedWord(line: i, span: span)) } label: {
            Text(text)
                .font(.custom("PingFangSC-Regular", size: 22, relativeTo: .body))
                .lineLimit(1).minimumScaleFactor(0.65)
                .frame(maxWidth: expanded ? .infinity : nil, minHeight: 44, alignment: .leading)
                .foregroundStyle(marker(i)?.overlaps(span.range) == true ? Color.vermilion : .ink)
                .background(breaks ? Color.jade.opacity(0.08) : .clear, in: RoundedRectangle(cornerRadius: 8))
                .contentShape(Rectangle())
        }.buttonStyle(.plain)
        .accessibilityLabel("Order line \(i + 1), \(text)")
        .accessibilityIdentifier("word.\(i).\(span.first)")
    }

    private var receipt: some View {
        Grid(alignment: .leading, horizontalSpacing: 9, verticalSpacing: 11) {
            ForEach(scene.lines.indices, id: \.self) { i in
                let row = scene.lines[i].spans(in: model.library).filter(\.known)
                GridRow {
                    ForEach(row) { span in
                        receiptCell(span, line: i, expanded: true)
                    }
                }
                if i + 1 < scene.lines.count { Rule().gridCellUnsizedAxes(.horizontal) }
            }
        }.environment(\.layoutDirection, .leftToRight)
    }

    private var conversation: some View {
        VStack(spacing: 17) {
            ForEach(scene.lines.indices, id: \.self) { i in
                let line = scene.lines[i]
                let mine = line.speaker == "我"
                if let time = line.time {
                    Text(time).font(.caption.monospacedDigit()).foregroundStyle(Color.secondaryInk)
                        .frame(maxWidth: .infinity)
                }
                HStack(alignment: .top, spacing: 0) {
                    if mine && !typeSize.isAccessibilitySize { Spacer(minLength: 33) }
                    VStack(alignment: mine ? .trailing : .leading, spacing: 0) {
                        HStack(spacing: 4) {
                            Text(line.speaker ?? "").font(.chinese(17)).foregroundStyle(Color.secondaryInk)
                            Tool("speaker.wave.2", "Hear message \(i + 1)", "story.hear.\(i)") {
                                model.say(line.text)
                                speaking = i
                            }.foregroundStyle(speaking == i ? Color.vermilion : .jade)
                            if !translated {
                                let visible = revealed.contains(i)
                                Tool(visible ? "eye.slash" : "character.book.closed",
                                     visible ? "Hide translation of message \(i + 1)" : "Translate message \(i + 1)",
                                     "story.translate.\(i)") { translate(i) }
                                    .foregroundStyle(visible ? Color.vermilion : .secondaryInk)
                                    .walk("story.translate.\(i)") { translate(i) }
                            }
                        }
                        VStack(alignment: .leading, spacing: 9) {
                            PassageText(content: line, line: i, breaks: breaks, size: 22,
                                        highlight: marker(i), select: select)
                            if translated || revealed.contains(i), let text = line.translation {
                                Rule()
                                Text(text).font(.body).foregroundStyle(Color.secondaryInk)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .accessibilityIdentifier("story.translation.\(i)")
                            }
                        }
                        .padding(.horizontal, 14).padding(.vertical, 12)
                        .background(mine ? Color.jade.opacity(0.10) : Color.slip,
                                    in: UnevenRoundedRectangle(topLeadingRadius: mine ? 18 : 4, bottomLeadingRadius: 18,
                                                               bottomTrailingRadius: 18, topTrailingRadius: mine ? 4 : 18))
                    }
                    if !mine && !typeSize.isAccessibilitySize { Spacer(minLength: 33) }
                }
                .frame(maxWidth: .infinity, alignment: mine ? .trailing : .leading)
                .id("passage-\(i)")
            }
        }
        .tactile(.selection, trigger: revealed)
    }

    private func translate(_ i: Int) {
        if !revealed.insert(i).inserted { revealed.remove(i) }
    }
}
