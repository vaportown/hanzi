import SwiftUI
import HanziKit

struct InkStudy: View {
    let text: String
    let brush: Brush
    @Binding var selected: Int?
    @Binding var step: Int?
    let reveal: () -> Void
    @Environment(ReaderModel.self) private var model
    @State private var replay = false

    private func touch(_ location: CGPoint, _ size: CGSize) {
        replay = false
        let area = CGRect(origin: .zero, size: size).insetBy(dx: 18, dy: 18)
        if let hit = brush.hit(at: location, in: area) {
            if step == nil { selected = brush.partIndex(for: hit) } else { step = hit }
        }
        reveal()
    }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            Canvas { context, size in
                let rect = CGRect(origin: .zero, size: size)
                let inset = rect.insetBy(dx: 5, dy: 5)
                var rules = Path()
                for (a, b) in [(CGPoint(x: inset.midX, y: inset.minY), CGPoint(x: inset.midX, y: inset.maxY)),
                               (CGPoint(x: inset.minX, y: inset.midY), CGPoint(x: inset.maxX, y: inset.midY)),
                               (CGPoint(x: inset.minX, y: inset.minY), CGPoint(x: inset.maxX, y: inset.maxY)),
                               (CGPoint(x: inset.minX, y: inset.maxY), CGPoint(x: inset.maxX, y: inset.minY))] {
                    rules.move(to: a)
                    rules.addLine(to: b)
                }
                context.stroke(rules, with: .color(.rule.opacity(0.9)),
                               style: StrokeStyle(lineWidth: 0.7, dash: [3, 4]))
                context.stroke(Path(inset), with: .color(.rule.opacity(0.75)), lineWidth: 0.7)
                let t = brush.transform(in: rect.insetBy(dx: 18, dy: 18))
                for (index, stroke) in brush.paths.enumerated() {
                    let color: Color
                    if let step {
                        color = index == step ? .vermilion : (index < step ? .ink : .ink.opacity(0.14))
                    } else if let selected, brush.parts.indices.contains(selected), brush.parts[selected].strokes.contains(index) {
                        color = .vermilion
                    } else {
                        color = .ink
                    }
                    context.fill(Path(stroke).applying(t), with: .color(color))
                }
            }
            .aspectRatio(1, contentMode: .fit)
            .containerRelativeFrame(.horizontal) { width, _ in
                width <= 380 ? 186 : min(width > 700 ? 320 : 228, width * 0.58)
            }
            .overlay {
                GeometryReader { proxy in
                    Color.clear.contentShape(Rectangle())
                        .onTapGesture { location in touch(location, proxy.size) }
                        .walk("meaning") {
                            touch(CGPoint(x: proxy.size.width * 0.25, y: proxy.size.height * 0.42), proxy.size)
                        }
                        .walk("sound") {
                            touch(CGPoint(x: proxy.size.width * 0.67, y: proxy.size.height * 0.47), proxy.size)
                        }
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier("ink." + text)
            .accessibilityLabel("Explore \(text), \(brush.paths.count) strokes")
            .accessibilityHint("Reveals the reading and the individual components below.")
            .accessibilityAction {
                selected = brush.parts.indices.first
                reveal()
            }
            .tactile(.selection, trigger: selected)
            if let step {
                HStack(spacing: 0) {
                    Tool("chevron.left", "Previous stroke", "stroke.previous") {
                        replay = false
                        self.step = max(0, step - 1)
                    }.disabled(step == 0)
                    Text("\(step + 1) / \(brush.paths.count)").font(.subheadline.monospacedDigit())
                        .frame(minWidth: 54)
                    Tool("chevron.right", "Next stroke", "stroke.next") {
                        replay = false
                        self.step = min(brush.paths.count - 1, step + 1)
                    }.disabled(step == brush.paths.count - 1)
                    Tool(replay ? "pause.fill" : "play.fill", replay ? "Pause" : "Replay strokes", "stroke.play") {
                        if !replay && step == brush.paths.count - 1 { self.step = 0 }
                        replay.toggle()
                    }
                    Tool("xmark", "Return to components", "stroke.close") {
                        replay = false
                        self.step = nil
                    }
                }.padding(.top, 5)
            }
        }
        .onChange(of: step) { _, newStep in
            if newStep == nil { replay = false }
        }
        .task(id: replay) {
            guard replay else { return }
            while let current = step, current + 1 < brush.paths.count {
                do { try await Task.sleep(for: .milliseconds(reduceMotion ? 850 : 500)) }
                catch { return }
                guard !Task.isCancelled && replay else { return }
                guard step == current else { replay = false; return }
                step = current + 1
            }
            replay = false
        }
    }
}

struct PartsPanel: View {
    @Environment(ReaderModel.self) private var model
    let text: String
    let brush: Brush
    @Binding var selected: Int?
    @Binding var step: Int?
    let contextualReading: String?
    var navigable = true

    var body: some View {
        let parts = brush.parts
        let index = selected.flatMap { parts.indices.contains($0) ? $0 : nil } ?? 0
        let part = parts[index]
        let label = model.library.component(part.symbol)
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                LabelLine(parts.count > 1 ? "Inside " + text : "One form")
                Spacer()
                Button {
                    step = step == nil ? 0 : nil
                } label: {
                    Label(step == nil ? "\(brush.paths.count) strokes" : "Show parts", systemImage: "pencil.tip")
                        .font(.subheadline.weight(.medium)).foregroundStyle(Color.jade)
                        .frame(minHeight: 44)
                }.accessibilityIdentifier("strokes")
            }
            if parts.count > 1 {
                HStack(spacing: 8) {
                    ForEach(parts.indices, id: \.self) { i in
                        let symbol = parts[i].symbol
                        let active = i == selected && step == nil
                        Button {
                            step = nil
                            selected = i
                        } label: {
                            HStack(spacing: 6) {
                                Text(symbol.isEmpty ? "···" : symbol).font(.chinese(25))
                                if parts.count <= 3, let name = model.library.component(symbol)?.reading, !name.isEmpty {
                                    Text(name).font(.subheadline)
                                }
                            }
                            .lineLimit(1).minimumScaleFactor(0.65)
                            .foregroundStyle(active ? Color.vermilion : .ink)
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .background(active ? Color.vermilion.opacity(0.09) : .wash, in: RoundedRectangle(cornerRadius: 10))
                            .overlay { if active { RoundedRectangle(cornerRadius: 10).stroke(Color.vermilion, lineWidth: 1) } }
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(active ? .isSelected : [])
                        .accessibilityLabel(symbol.isEmpty ? "Remaining strokes" : symbol)
                        .accessibilityIdentifier("part.\(i)")
                    }
                }
                if let label {
                    let detail =
                        HStack(spacing: 8) {
                            Text(part.role.title).font(.subheadline.weight(.semibold)).foregroundStyle(Color.vermilion)
                            if part.role == .sound, !label.reading.isEmpty, let target = model.library.items[text] {
                                let base = model.pronunciation(target)
                                let other = contextualReading != nil && contextualReading != base
                                Text(label.reading + " → " + base + (other ? " (base)" : "")).font(.subheadline)
                            } else {
                                Text(label.meaning).font(.subheadline).multilineTextAlignment(.leading)
                            }
                            Spacer(minLength: 0)
                            if navigable { Image(systemName: "arrow.up.right").font(.caption.weight(.semibold)) }
                        }.frame(minHeight: 44).contentShape(Rectangle())
                    if navigable {
                        Button { model.route.append(.family(part.symbol)) } label: { detail }
                            .buttonStyle(.plain).accessibilityIdentifier("part.family")
                    } else {
                        detail
                    }
                    let regionalReading = model.useLocalReading && Scripts.entry(text)?.reading != nil
                    if let hint = part.hint, !regionalReading {
                        Text(hint).font(.subheadline).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("part.tip")
                    } else if part.role == .sound {
                        Text("\(part.symbol) on its own can mean “\(label.meaning).” Sound clues can change over time.")
                            .font(.footnote).foregroundStyle(Color.secondaryInk)
                    }
                } else if navigable, model.order.traditional,
                          let members = model.library.traditionalFamilies[part.symbol], members.count > 1 {
                    Button { model.route.append(.family(part.symbol)) } label: {
                        Label("See this shape in \(members.count) characters", systemImage: "square.grid.2x2")
                            .font(.subheadline).foregroundStyle(Color.jade).frame(minHeight: 44)
                    }.accessibilityIdentifier("part.family")
                } else {
                    Text("These strokes stay together here. Try the stroke view to follow their order.")
                        .font(.subheadline).foregroundStyle(Color.secondaryInk)
                }
            } else {
                Text(part.hint ?? "Learn \(text) as a single shape. Step through the strokes above to see how it’s written.")
                    .font(.subheadline).foregroundStyle(Color.secondaryInk)
            }
        }
    }
}

struct WordStudy: View {
    let item: Reading
    let revealed: Bool
    @Environment(\.dynamicTypeSize) private var typeSize
    let reveal: () -> Void
    @Environment(ReaderModel.self) private var model
    var body: some View {
        let keys = item.letters
        let printKeys = model.spelling(item.text).map(String.init)
        let syllables = model.pronunciation(item).split(separator: " ").map(String.init)
        let compact = typeSize.isAccessibilitySize
        let keepTogether = keys.count == 3 && typeSize <= .accessibility2
        let limit = compact && !keepTogether ? 2 : 4
        let count = min(limit, keys.count <= 4 ? keys.count : (keys.count + 1) / 2)
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: count), spacing: 14) {
            ForEach(keys.indices, id: \.self) { index in
                Button {
                    if revealed { model.open(keys[index], within: item.text, at: index) }
                    else { reveal() }
                } label: {
                    VStack(spacing: 5) {
                        Text(printKeys[index]).font(model.hanFont(110)).lineLimit(1).minimumScaleFactor(0.35)
                            .frame(maxWidth: .infinity).aspectRatio(1, contentMode: .fit)
                        if revealed {
                            Text(syllables[index]).foregroundStyle(Color.jade).font(.callout)
                                .lineLimit(1).minimumScaleFactor(0.55)
                        }
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityIdentifier("letter.\(index)")
            }
        }.padding(.vertical, 12)
    }
}
