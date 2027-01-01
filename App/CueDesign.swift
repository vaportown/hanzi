import SwiftUI
import HanziKit

/// Flow whole controls, words or syllables onto another line before shrinking
/// an individual label. Use the same measured rows for layout and placement.
struct WordFlow: Layout {
    var gap: CGFloat = 8
    var lineGap: CGFloat = 6
    var centered = false

    private func rows(_ subviews: Subviews, width: CGFloat) -> [[(Int, CGSize)]] {
        var result = [[(Int, CGSize)]]()
        var row = [(Int, CGSize)]()
        var used: CGFloat = 0
        for i in subviews.indices {
            let natural = subviews[i].sizeThatFits(.unspecified)
            let size = natural.width <= width ? natural : subviews[i].sizeThatFits(.init(width: width, height: nil))
            if !row.isEmpty && used + size.width > width + 0.1 {
                result.append(row)
                row = []
                used = 0
            }
            row.append((i, size))
            used += size.width + gap
        }
        if !row.isEmpty { result.append(row) }
        return result
    }

    private func size(_ row: [(Int, CGSize)]) -> CGSize {
        CGSize(width: row.reduce(0) { $0 + $1.1.width } + gap * CGFloat(max(0, row.count - 1)),
               height: row.map(\.1.height).max() ?? 0)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let sizes = rows(subviews, width: proposal.width ?? .infinity).map(size)
        let natural = sizes.map(\.width).max() ?? 0
        return CGSize(width: min(proposal.width ?? natural, natural),
                      height: sizes.reduce(0) { $0 + $1.height } + lineGap * CGFloat(max(0, sizes.count - 1)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(subviews, width: bounds.width) {
            let measured = size(row)
            var x = bounds.minX + (centered ? (bounds.width - measured.width) / 2 : 0)
            for (index, item) in row {
                subviews[index].place(at: CGPoint(x: x, y: y + (measured.height - item.height) / 2),
                                      proposal: ProposedViewSize(item))
                x += item.width + gap
            }
            y += measured.height + lineGap
        }
    }
}

struct PinyinLine: View {
    let value: String
    let accent: Int?
    init(_ value: String, accent: Int? = nil) { self.value = value; self.accent = accent }

    var body: some View {
        let pieces = value.split(separator: " ").map(String.init)
        WordFlow(gap: 5, lineGap: 2) {
            ForEach(pieces.indices, id: \.self) { i in
                Text(pieces[i]).lineLimit(1).minimumScaleFactor(0.55)
                    .underline(i == accent, color: .vermilion)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .ignore).accessibilityLabel(value)
    }
}

extension View {
    func tactile<T: Equatable>(_ feedback: SensoryFeedback, trigger: T,
                               when allowed: @escaping (T, T) -> Bool = { _, _ in true }) -> some View {
        sensoryFeedback(feedback, trigger: trigger) { old, new in
            (UserDefaults.standard.object(forKey: "touch.enabled") as? Bool ?? true) && allowed(old, new)
        }
    }
}

extension Association {
    var symbol: String {
        switch self {
        case .water: "water.waves"
        case .heat: "flame"
        case .meal: "fork.knife"
        case .heart: "heart"
        case .words: "bubble.left"
        case .sight: "eye"
        case .light: "sun.max"
        case .hand: "hand.raised"
        case .shelter: "house"
        case .tree: "leaf"
        case .journey: "arrow.triangle.turn.up.right.diamond"
        case .waiting: "hourglass"
        case .returnTrip: "arrow.uturn.backward"
        case .stopping: "pause.circle"
        case .open: "door.left.hand.open"
        case .family: "person.2"
        case .money: "tag"
        case .time: "clock"
        case .music: "waveform"
        case .delivery: "shippingbox"
        }
    }

    var title: String {
        switch self {
        case .water: "Ripples"
        case .heat: "Sparks"
        case .meal: "Around the table"
        case .heart: "A feeling"
        case .words: "A voice"
        case .sight: "A glance"
        case .light: "Daylight"
        case .hand: "A gesture"
        case .shelter: "A doorway"
        case .tree: "Branches"
        case .journey: "On the move"
        case .waiting: "Sand falling"
        case .returnTrip: "A turn back"
        case .stopping: "A pause"
        case .open: "A way through"
        case .family: "Family"
        case .money: "A price tag"
        case .time: "A clock face"
        case .music: "A sound"
        case .delivery: "A parcel"
        }
    }

    var tint: Color {
        switch self {
        case .water, .sight, .journey, .music: Color(day: 0x235D82, night: 0x90D6F1)
        case .hand, .open, .tree, .returnTrip: .jade
        case .heart, .family, .words: Color(day: 0x824367, night: 0xF4AACB)
        case .meal, .money, .light, .delivery: Color(day: 0x87480F, night: 0xFFBF78)
        case .time, .waiting, .shelter: Color(day: 0x614C81, night: 0xC7B3FE)
        case .stopping, .heat: .vermilion
        }
    }

    var pulse: SensoryFeedback {
        switch self {
        case .water, .heart, .words, .family, .sight, .music: .impact(flexibility: .soft, intensity: 0.6)
        case .stopping, .heat, .money, .hand: .impact(flexibility: .rigid, intensity: 0.45)
        case .waiting, .time, .shelter: .selection
        default: .impact(weight: .light, intensity: 0.65)
        }
    }
}

struct ColorNote: View {
    let cue: Association
    @AppStorage("hints.names") private var names = true
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var appeared = false
    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle().fill(cue.tint.opacity(0.09))
                Circle().stroke(cue.tint.opacity(0.4), style: StrokeStyle(lineWidth: 1, dash: [2, 3]))
                Image(systemName: cue.symbol).font(.system(size: 23, weight: .medium))
                    .scaleEffect(reduced || appeared ? 1 : 0.81)
                    .offset(y: reduced || appeared ? 0 : 3)
            }.frame(width: 48, height: 48)
            if names { Text(cue.title).font(.book(19)) }
        }
        .foregroundStyle(cue.tint)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(cue.title)
        .onAppear {
            withAnimation(reduced ? nil : .spring(duration: 0.34, bounce: 0.25)) { appeared = true }
        }
    }
}

struct ToneLine: View {
    let reading: String
    var tint: Color = .jade
    @State private var playing = false
    @State private var beat: Int?
    @State private var strength = 0.3
    @State private var pulse = 0
    @AppStorage("touch.enabled") private var touch = true
    @AppStorage("hints.tones") private var taps = true
    @Environment(\.scenePhase) private var phase
    @ScaledMetric(relativeTo: .body) private var width: CGFloat = 34

    var body: some View {
        let tones = Tone.beats(reading)
        VStack(alignment: .leading, spacing: 5) {
            WordFlow(gap: 6) {
                ForEach(tones.indices, id: \.self) { i in
                    let tone = tones[i]
                    VStack(spacing: 1) {
                        Canvas { context, size in
                            let w = size.width, h = size.height
                            var path = Path()
                            switch tone {
                            case .light:
                                path.addEllipse(in: CGRect(x: w * 0.5 - 2, y: h * 0.5 - 2, width: 4, height: 4))
                            case .level:
                                path.move(to: CGPoint(x: 4, y: h * 0.2))
                                path.addLine(to: CGPoint(x: w - 4, y: h * 0.2))
                            case .rising:
                                path.move(to: CGPoint(x: 4, y: h * 0.64))
                                path.addLine(to: CGPoint(x: w - 4, y: h * 0.15))
                            case .low:
                                path.move(to: CGPoint(x: 4, y: h * 0.54))
                                path.addQuadCurve(to: CGPoint(x: w - 4, y: h * 0.32),
                                                  control: CGPoint(x: w * 0.45, y: h * 1.25))
                            case .falling:
                                path.move(to: CGPoint(x: 4, y: h * 0.14))
                                path.addLine(to: CGPoint(x: w - 4, y: h * 0.86))
                            }
                            context.stroke(path, with: .color(tint), style: StrokeStyle(lineWidth: 3, lineCap: .round))
                        }.frame(width: min(50, width), height: min(40, width * 0.72))
                        Text(tone == .light ? "·" : String(tone.rawValue)).font(.caption.monospacedDigit())
                    }
                    .foregroundStyle(Color.secondaryInk)
                    .background(beat == i ? tint.opacity(0.14) : .clear, in: RoundedRectangle(cornerRadius: 8))
                }
            }
            .environment(\.layoutDirection, .leftToRight)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(tones.map(\.name).joined(separator: ", "))
            if !tones.isEmpty {
                Button { playing.toggle() } label: {
                    Label(playing ? "Stop" : "Follow the tones",
                          systemImage: playing ? "stop" : "waveform.path")
                        .font(.subheadline.weight(.medium))
                        .lineLimit(nil).multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true).frame(minHeight: 44)
                }
                .buttonStyle(.plain).foregroundStyle(tint)
                .accessibilityIdentifier("tones.play")
                .walk("tones.play") { playing.toggle() }
                .accessibilityHint("Follows the contour of each syllable.")
                .tactile(.impact(weight: .light, intensity: strength), trigger: pulse) { _, _ in touch && taps }
            }
            Text("Dictionary tones. They can change in speech.").font(.caption).foregroundStyle(Color.secondaryInk)
        }
        .onChange(of: phase) { if phase != .active { playing = false } }
        .onChange(of: playing) { if !playing { beat = nil } }
        .task(id: playing) {
            guard playing else { return }
            do {
                for (i, tone) in tones.enumerated() {
                    try Task.checkCancellation()
                    beat = i
                    for level in tone.touchPattern {
                        strength = level
                        pulse += 1
                        try await Task.sleep(for: .milliseconds(130))
                    }
                    try await Task.sleep(for: .milliseconds(180))
                }
                playing = false
            } catch { return }
        }
    }
}

struct PrintedText: View {
    let text: String
    let face: PrintFace
    let size: CGFloat
    var part: Int?
    var tint: Color = .vermilion
    var stroke: Int?
    @Environment(ReaderModel.self) private var model

    var body: some View {
        Group {
            if face == .brush && text.allSatisfy({ model.library.writingModel(String($0)) != nil }) {
                let glyphs = text.compactMap { model.library.writingModel(String($0)) }
                WordFlow(gap: 0, lineGap: 3, centered: true) {
                    ForEach(glyphs.indices, id: \.self) { i in
                        let brush = glyphs[i]
                        Canvas { context, bounds in
                            let box = CGRect(origin: .zero, size: bounds)
                            let transform = brush.transform(in: box.insetBy(dx: size * 0.08, dy: size * 0.08))
                            for (j, outline) in brush.paths.enumerated() {
                                let ink: Color
                                if let stroke {
                                    ink = stroke == j ? tint : j < stroke ? .ink : .ink.opacity(0.16)
                                } else {
                                    ink = part.map { brush.partIndex(for: j) == $0 } == true ? tint : .ink
                                }
                                context.fill(Path(outline).applying(transform), with: .color(ink))
                            }
                        }
                        .frame(width: size, height: size)
                    }
                }.environment(\.layoutDirection, .leftToRight)
            } else {
                let tc = model.order.traditional || Scripts.alias(text) != nil
                let font = tc ? (face == .book ? "Songti TC" : "PingFangTC-Regular")
                              : (face == .book ? "HanziBook-Regular" : "PingFangSC-Regular")
                Text(text)
                    .font(.custom(font, fixedSize: size))
                    .lineLimit(text.count > 6 ? 3 : 1).minimumScaleFactor(0.36)
                    .multilineTextAlignment(.center).environment(\.locale, Locale(identifier: tc ? "zh-Hant-TW" : "zh-Hans"))
            }
        }
        .accessibilityElement(children: .ignore).accessibilityLabel(text)
    }
}

struct PrintComparison: View {
    let text: String
    var body: some View {
        let single = text.count == 1
        let layout = single ? AnyLayout(HStackLayout(spacing: 8)) : AnyLayout(VStackLayout(spacing: 8))
        layout {
            ForEach(PrintFace.allCases) { face in
                VStack(spacing: 4) {
                    PrintedText(text: text, face: face, size: single ? 68 : min(45, 260 / CGFloat(text.count)))
                        .frame(maxWidth: .infinity, minHeight: single ? 74 : 47)
                    Text(face.title).font(.caption.weight(.semibold)).foregroundStyle(Color.secondaryInk)
                }.accessibilityElement(children: .combine)
            }
        }.frame(maxWidth: .infinity)
    }
}
