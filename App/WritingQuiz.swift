import HanziKit
import SwiftUI

struct WritingQuiz: View {
    let brush: Brush
    let item: Reading
    let printed: String
    let traditional: Bool
    let available: CGFloat
    @Binding var round: WritingRound
    @Binding var flipped: Bool
    @Environment(ReaderModel.self) private var model
    @Environment(\.horizontalSizeClass) private var width
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var header: CGFloat = 108
    @State private var replay = 0

    private var shortCard: Bool {
        // Keep the correction beside the count while the ratings appear.
        // In landscape they can change the available height during layout.
        available < 480 || typeSize.isAccessibilitySize
    }

    var body: some View {
        if let result = round.result, flipped {
            VStack(spacing: 12) {
                WritingResult(brush: brush, lines: round.lines, result: result, target: printed, repair: { index in
                    round.fixStroke(index, directed: brush.guide(in: WritingGrid.square) != nil)
                    flipped = false
                }, remove: { index in
                    round.removeExtra(index, comparing: brush, contrasting: model.library.alternateModel(for: item.text, printed: printed))
                }, retry: {
                    round.restart()
                    flipped = false
                }, compact: shortCard)
                HStack(spacing: 14) {
                    Text(printed).font(.custom(traditional ? "Songti TC" : "Songti SC", size: 40, relativeTo: .body))
                    Text(model.pronunciation(item)).foregroundStyle(Color.jade)
                    Text(item.meaning).font(.book(20))
                }
                .accessibilityElement(children: .combine)
                if let first = round.first, first != result {
                    Text("First try · " + WritingResult.firstTry(first))
                        .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                        .font(.footnote).foregroundStyle(Color.secondaryInk)
                        .accessibilityIdentifier("card.firstTry")
                }
            }
        } else {
            let guide = PenGuide(path: round.guidePath(brush), startOnly: round.hint == .start)
            VStack(spacing: 8) {
                VStack(spacing: 5) {
                    if let index = round.repair {
                        // The active guide names the stroke and describes the
                        // movement. Leave room for the grid and undo controls.
                        let invalid = round.repairComplete && !round.canCheck
                        if !shortCard || guide == nil || round.hint == .hidden {
                            Text("Replace stroke \(index + 1)").font(.book(22))
                        }
                        if !shortCard || invalid {
                            Text(invalid ? "Undo the dot and draw the stroke." : "The other strokes stay in place.")
                                .font(.subheadline).multilineTextAlignment(.center).foregroundStyle(Color.secondaryInk)
                        }
                    } else {
                        question
                    }
                    if round.hint != .hidden {
                        hint(guide)
                    }
                }
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { header = $0 }
                WritingPad(lines: $round.lines, ghost: round.hint == .outline ? brush : nil,
                           placement: round.guideTransform, guide: guide,
                           side: min(width == .regular ? 520 : 380, max(185, available - header - 86)),
                           retained: round.protectedPrefix, locked: round.repairComplete)
                    .id(replay)
                    #if DEBUG && targetEnvironment(simulator)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
                        if Walk.running && round.repair != nil { Walk.repairGrid = frame }
                    }
                    #endif
                if round.repair != nil {
                    Button("Start over") { round.restart() }.frame(minHeight: 44).foregroundStyle(Color.jade)
                }
            }
        }
    }

    private var question: some View {
        VStack(spacing: 3) {
            Text(traditional ? "Write in Traditional" : "Write in Simplified")
                .font(.subheadline.weight(.semibold)).foregroundStyle(Color.secondaryInk)
            Text(masked(item.meaning)).font(.book(26)).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("card.writePrompt")
            WordFlow(gap: 12, lineGap: 4, centered: true) {
                HStack(spacing: 2) {
                    Text(model.pronunciation(item)).font(.title3).foregroundStyle(Color.jade)
                    Tool("speaker.wave.2", "Hear it", "card.writeAudio") { model.say(item.text) }
                        .foregroundStyle(Color.jade)
                }
                if let word = writingExample {
                    Text(word.text).font(.custom(traditional ? "Songti TC" : "Songti SC", size: 25, relativeTo: .body))
                        .accessibilityLabel("In the word " + word.sound)
                }
            }
        }
    }

    private func masked(_ text: String) -> String {
        [item.text, item.traditional, printed].reduce(text) { $0.replacingOccurrences(of: $1, with: "〇") }
    }

    private var writingExample: (text: String, sound: String)? {
        guard let word = model.library.example(for: item.text, meaning: item.meaning, printed: printed,
                                               traditional: traditional, taiwanVoice: model.useLocalReading),
              let term = model.library.items[word.text] else { return nil }
        let phrase = traditional ? term.traditional : term.text
        guard phrase.contains(printed) else { return nil }
        return (masked(phrase), model.pronunciation(term))
    }

    private func hint(_ guide: PenGuide?) -> some View {
        let count = brush.paths.count
        let shape = brush.parts.count > 1 ? " · \(brush.parts.count) parts" : ""
        let total = "\(count) \(count == 1 ? "stroke" : "strokes")" + shape
        return HStack(spacing: 6) {
            Image(systemName: "lightbulb").accessibilityHidden(true)
            Text(guide?.description ?? total)
                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("card.inkClue")
            if let guide, !guide.startOnly {
                Tool("arrow.clockwise", "Replay stroke \(guide.index + 1)", "card.replayStroke") { replay += 1 }
            }
        }
        .font(.subheadline.weight(.medium)).foregroundStyle(Color.jade)
    }
}

/// Localize one useful correction first. Each part can be isolated on both
/// panels, even when the same symbol occurs twice, as in 林.
struct WritingResult: View {
    let brush: Brush
    let lines: [[CGPoint]]
    let result: Handwriting
    var target: String?
    var repair: ((Int) -> Void)?
    var remove: ((Int) -> Void)?
    var retry: (() -> Void)?
    var compact = false
    @State private var selected: Int?

    private var focus: Int? {
        if let selected, brush.parts.indices.contains(selected) {
            let numbers = brush.parts[selected].strokes
            return numbers.first { result.feedback.indices.contains($0) && result.feedback[$0] != .matched }
        }
        return result.focus
    }

    private func partName(_ index: Int) -> String {
        let piece = brush.parts[index]
        if piece.role == .remainder || piece.symbol.isEmpty { return "Part \(index + 1)" }
        let copies = brush.parts.indices.filter { brush.parts[$0].symbol == piece.symbol }
        if copies.count > 1, let place = copies.firstIndex(of: index) {
            return "\(piece.symbol) \(place + 1)"
        }
        return piece.symbol
    }

    private var replacement: Int? {
        guard let index = focus, result.canRepair(index),
              lines.count < 64 || result.matches.contains(index) else { return nil }
        return index
    }

    private func fix(_ index: Int, _ action: @escaping (Int) -> Void) -> some View {
        Button { action(index) } label: {
            Label("Fix stroke \(index + 1)", systemImage: "pencil.and.outline").frame(minHeight: 44)
        }
        .font(.subheadline.weight(.semibold)).foregroundStyle(Color.jade)
        .accessibilityIdentifier("card.repair")
        .walk("card.repair") { action(index) }
        #if DEBUG && targetEnvironment(simulator)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
            if Walk.running { Walk.repairButton = frame }
        }
        #endif
    }

    var body: some View {
        let early = compact && selected == nil
        VStack(spacing: 9) {
            if early, let index = replacement, let repair {
                WordFlow(gap: 18, lineGap: 2, centered: true) {
                    Text("\(result.expected - result.missing.count)/\(result.expected)").font(.headline)
                        .monospacedDigit()
                        .accessibilityLabel(Self.describe(result))
                        .accessibilityIdentifier("card.writing.result")
                    fix(index, repair)
                }
            } else {
                Text(Self.describe(result)).font(.headline)
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("card.writing.result")
            }
            Text(advice).font(.subheadline)
                .foregroundStyle(result.focus == nil && result.extra.isEmpty && result.closerForm == nil ? Color.jade : Color.ink)
                .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("card.writing.advice")
            HStack(spacing: 12) {
                panel("Yours") { context, size in
                    guard let grid = WritingGrid(size: size, inset: 12) else { return }
                    for (i, line) in lines.enumerated() {
                        let match = result.matches.indices.contains(i) ? result.matches[i] : nil
                        WritingPad.stroke(line, on: grid, in: &context, width: max(3, size.width * 0.033),
                                          color: color(for: match))
                    }
                }
                panel("Model", guide: PenGuide(brush, index: focus)) { context, size in
                    let t = brush.transform(in: CGRect(origin: .zero, size: size).insetBy(dx: 12, dy: 12))
                    for (i, path) in brush.paths.enumerated() {
                        context.fill(Path(path).applying(t), with: .color(color(for: i)))
                    }
                }
            }.accessibilityHidden(true)
            if brush.parts.count > 1 {
                WordFlow(gap: 8, lineGap: 6, centered: true) {
                    ForEach(brush.parts.indices, id: \.self) { index in
                        part(index)
                    }
                }
            }
            if let retry {
                WordFlow(gap: 16, lineGap: 6, centered: true) {
                    if let index = replacement, let repair {
                        if !early { fix(index, repair) }
                    } else if selected == nil, let index = result.extra.first, lines.count > 1, let remove {
                        Button { remove(index) } label: {
                            Label("Remove extra stroke \(index + 1)", systemImage: "eraser").frame(minHeight: 44)
                        }
                        .accessibilityIdentifier("card.removeExtra")
                    }
                    Button(action: retry) {
                        Label("Write again", systemImage: "arrow.counterclockwise").frame(minHeight: 44)
                    }
                    .accessibilityIdentifier("card.retry")
                }.font(.subheadline.weight(.semibold)).foregroundStyle(Color.jade)
            }
        }
        .frame(maxWidth: 460)
    }

    private func color(for index: Int?) -> Color {
        guard let index, result.feedback.indices.contains(index) else { return .vermilion }
        if let selected, selected != brush.partIndex(for: index) { return .ink.opacity(0.13) }
        if index == focus || result.feedback[index] != .matched { return .vermilion }
        return selected == nil ? .ink : .jade
    }

    private func part(_ index: Int) -> some View {
        let component = brush.parts[index]
        let matched = result.found(in: component)
        let expected = component.strokes.count
        let needsWork = component.strokes.contains { result.feedback.indices.contains($0) && result.feedback[$0] != .matched }
        let title = partName(index)
        return Button {
            selected = selected == index ? nil : index
        } label: {
            HStack(spacing: 6) {
                Image(systemName: needsWork ? "circle.dashed" : "checkmark.circle.fill")
                Text(title).font(.body.weight(.medium))
                Text("\(matched)/\(expected)").font(.subheadline.monospacedDigit())
            }
            .padding(.horizontal, 10).frame(minHeight: 44)
            .foregroundStyle(needsWork ? Color.vermilion : Color.jade)
            .background(Color.wash, in: RoundedRectangle(cornerRadius: 11))
            .overlay {
                if selected == index { RoundedRectangle(cornerRadius: 11).stroke(Color.jade, lineWidth: 2) }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(title), \(matched) of \(expected) strokes found" + (needsWork ? ", check the shape" : ""))
        .accessibilityHint(selected == index ? "Show the whole character" : "Highlight this part in both drawings")
        .accessibilityAddTraits(selected == index ? .isSelected : [])
        .accessibilityIdentifier("card.inkPart.\(index)")
    }

    static func firstTry(_ result: Handwriting) -> String {
        if let other = result.closerForm { return "Closer to \(other)" }
        if !result.missing.isEmpty { return describe(result) }
        if let extra = result.extra.first { return "Extra stroke \(extra + 1)" }
        guard let i = result.focus else { return describe(result) }
        let stroke = "Stroke \(i + 1)"
        switch result.feedback[i] {
        case .aboveBar, .atBar, .onTopBar, .throughTopBar, .position: return "\(stroke) needed a different start"
        case .crossTopBar: return "Stroke 4 missed the top line"
        case .apart: return "The strokes were too close"
        case .together: return "Stroke 1 missed the side of stroke 2"
        case .short: return "\(stroke) was short"
        case .long: return "\(stroke) was long"
        case .backwards: return "\(stroke) went the other way"
        case .shape: return "Check the shape of stroke \(i + 1)"
        case .matched: return "Check the stroke order"
        case .missing: return describe(result)
        }
    }

    static func describe(_ result: Handwriting) -> String {
        let found = result.expected - result.missing.count
        let unit = result.expected == 1 ? "stroke" : "strokes"
        return "\(found) of \(result.expected) \(unit) found"
    }

    private var advice: String {
        if selected == nil, let other = result.closerForm, let target {
            return "This looks closer to \(other). Try \(target)."
        }
        guard let i = focus else {
            if let selected, brush.parts.indices.contains(selected) { return "All strokes found in \(partName(selected))." }
            if let extra = result.extra.first { return "Check your stroke \(extra + 1). It may be extra." }
            return "All strokes match in order."
        }
        if result.needsRoomAbove && i == 3 {
            return "Write the character a little lower to leave room above the top line."
        }
        let suffix: String
        if brush.parts.count > 1, let part = brush.partIndex(for: i) {
            suffix = " in \(partName(part))"
        } else { suffix = "" }
        let stroke = "stroke \(i + 1)" + suffix
        switch result.feedback[i] {
        case .missing:
            return "Add \(stroke)."
        case .backwards: return "Try \(stroke) in the other direction."
        case .short: return "Extend \(stroke) a little farther."
        case .long: return "Try a shorter \(stroke)."
        case .position: return "Check where \(stroke) starts."
        case .shape: return "Follow the shape of \(stroke)."
        case .atBar: return "In 己, start stroke 3 at the middle line."
        case .aboveBar: return "In 已, start stroke 3 between the two horizontal lines."
        case .onTopBar: return "In 午 (noon), start stroke 4 on the top line."
        case .throughTopBar: return "In 牛 (cow), start stroke 4 above the top line."
        case .crossTopBar: return "In 牛, draw stroke 4 down through both lines."
        case .apart: return "In 八, leave a gap between the two strokes."
        case .together: return "In 入, stroke 1 meets stroke 2 below the top."
        case .matched:
            if let change = result.orderChange {
                return "Try stroke \(change.earlier + 1) before stroke \(change.later + 1)."
            }
            return "Compare \(stroke) with the model."
        }
    }

    private func panel(_ title: String, guide: PenGuide? = nil,
                       _ draw: @escaping (inout GraphicsContext, CGSize) -> Void) -> some View {
        VStack(spacing: 4) {
            ZStack {
                Canvas { context, size in
                    PracticeGrid.draw(in: &context, size: size)
                    draw(&context, size)
                }
                if let guide { StrokeGuideView(guide: guide, inset: 12) }
            }
            .aspectRatio(1, contentMode: .fit)
            .background(Color.slip, in: RoundedRectangle(cornerRadius: 12))
            .overlay { RoundedRectangle(cornerRadius: 12).stroke(Color.rule, lineWidth: 0.7) }
            LabelLine(title)
        }
    }
}
