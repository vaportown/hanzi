import SwiftUI
import HanziKit

/// Alternate square, clipped and round impressions. The edge is drawn at
/// stamp size so the white cut through the ink stays sharp at any scale.
private struct StampEdge: Shape {
    let variant: Int

    func path(in rect: CGRect) -> Path {
        var line = Path()
        if variant == 1 {
            line.move(to: CGPoint(x: 49, y: 1))
            line.addCurve(to: CGPoint(x: 99, y: 51), control1: CGPoint(x: 78, y: 0), control2: CGPoint(x: 100, y: 22))
            line.addCurve(to: CGPoint(x: 51, y: 99), control1: CGPoint(x: 100, y: 83), control2: CGPoint(x: 75, y: 98))
            line.addCurve(to: CGPoint(x: 1, y: 50), control1: CGPoint(x: 22, y: 100), control2: CGPoint(x: 0, y: 81))
            line.addCurve(to: CGPoint(x: 49, y: 1), control1: CGPoint(x: 0, y: 19), control2: CGPoint(x: 23, y: 1))
        } else {
            let d: CGFloat = variant == 2 ? 16 : 7
            line.move(to: CGPoint(x: d, y: 1))
            line.addLines([CGPoint(x: 42, y: 1.4), CGPoint(x: 44, y: 3.6), CGPoint(x: 45, y: 1.3),
                           CGPoint(x: 100 - d, y: 1), CGPoint(x: 99, y: d), CGPoint(x: 98, y: 74),
                           CGPoint(x: 99, y: 100 - d), CGPoint(x: 100 - d, y: 99),
                           CGPoint(x: d, y: 98), CGPoint(x: 1, y: 100 - d),
                           CGPoint(x: 2, y: 38), CGPoint(x: 0.5, y: d)])
        }
        line.closeSubpath()
        return line.applying(.init(a: rect.width / 100, b: 0, c: 0, d: rect.height / 100,
                                   tx: rect.minX, ty: rect.minY))
    }
}

struct Impression: View {
    @Environment(ReaderModel.self) private var model
    @State private var brush: Brush?
    let stamp: InkStamp
    let progress: StampProgress
    var size: CGFloat = 58

    var body: some View {
        let n = Int(stamp.seal.unicodeScalars.first?.value ?? 0)
        let style = StampEdge(variant: n % 3)
        let tint = progress.earned ? Color.vermilion : progress.read > 0 ? Color.jade : Color.secondaryInk
        let solid = progress.filled
        ZStack {
            style.fill(solid ? tint : tint.opacity(progress.earned ? 0.055 : 0.025))
            style.stroke(tint.opacity(progress.read == 0 ? 0.46 : 1), lineWidth: size * (progress.earned ? 0.042 : 0.024))
            if progress.earned {
                style.stroke(solid ? Color.paper : tint, lineWidth: size * 0.018).padding(size * 0.061)
            }
            if let brush {
                Canvas { context, canvas in
                    let margin = canvas.width * (n % 3 == 1 ? 0.19 : 0.155)
                    let map = brush.transform(in: CGRect(origin: .zero, size: canvas).insetBy(dx: margin, dy: margin))
                    let color = GraphicsContext.Shading.color(solid ? .paper : tint)
                    for path in brush.paths {
                        let ink = Path(path).applying(map)
                        context.fill(ink, with: color)
                        context.stroke(ink, with: color, style: StrokeStyle(lineWidth: size * 0.009, lineJoin: .round))
                    }
                }
            } else {
                Text(stamp.seal).font(.custom("Songti SC", fixedSize: size * 0.64).bold())
                    .foregroundStyle(solid ? .paper : tint)
            }
        }
        .frame(width: size, height: size)
        .rotationEffect(.degrees(Double(n % 9) - 4))
        .onChange(of: stamp.seal, initial: true) { _, seal in brush = model.library.brush(for: seal) }
        .accessibilityHidden(true)
    }
}

private struct StampDots: View {
    let progress: StampProgress
    var body: some View {
        HStack(spacing: 5) {
            ForEach(0..<3, id: \.self) { i in
                let filled = progress.earned ? i < progress.spotted : i < progress.read
                let tint = progress.earned ? Color.vermilion : Color.jade
                Circle().fill(filled ? tint : .clear).frame(width: 5, height: 5)
                    .overlay { Circle().stroke(tint.opacity(filled ? 1 : 0.38), lineWidth: 1) }
            }
        }.accessibilityHidden(true)
    }
}

private extension StampProgress {
    var caption: String {
        if filled { return "All three spotted" }
        if earned { return "Stamp earned · \(spotted) of 3 spotted" }
        return "\(read) of 3 read"
    }
}

struct StampTool: View {
    @Environment(ReaderModel.self) private var model
    var body: some View {
        Tool("seal", "Ink stamps", "stamps") { model.route.append(.stamps) }
    }
}

struct AlbumLink: View {
    @Environment(ReaderModel.self) private var model

    var body: some View {
        let stamps = model.library.stamps
        let earned = stamps.filter { $0.progress(in: model.notebook).earned }
        Button { model.route.append(.stamps) } label: {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Ink stamps").font(.book(21))
                    Text(earned.isEmpty ? "Follow three words" : "\(earned.count) of \(stamps.count) collected")
                        .font(.footnote).foregroundStyle(Color.secondaryInk)
                }
                Spacer()
                ForEach((earned + stamps.filter { !$0.progress(in: model.notebook).earned }).prefix(3)) { stamp in
                    Impression(stamp: stamp, progress: stamp.progress(in: model.notebook), size: 35)
                }
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(Color.secondaryInk)
            }
            .frame(minHeight: 58).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityIdentifier("notebook.stamps")
    }
}

struct StampLink: View {
    @Environment(ReaderModel.self) private var model
    let stamp: InkStamp
    var concealed = false

    var body: some View {
        let state = stamp.progress(in: model.notebook)
        Button {
            if model.route.dropLast().last == .stamp(stamp.seal) { model.route.removeLast() }
            else { model.route.append(.stamp(stamp.seal)) }
        } label: {
            HStack(spacing: 14) {
                Impression(stamp: stamp, progress: state, size: 39)
                VStack(alignment: .leading, spacing: 3) {
                    Text(concealed ? "Follow three words" : stamp.title).font(.book(18))
                    Text(state.earned ? state.caption : "Ink stamp · " + state.caption)
                        .font(.footnote).foregroundStyle(Color.secondaryInk)
                }
                Spacer()
                Image(systemName: "arrow.up.right").font(.subheadline.weight(.semibold)).foregroundStyle(Color.jade)
            }
            .padding(.horizontal, 14).padding(.vertical, 12)
            .background(Color.wash.opacity(0.7), in: RoundedRectangle(cornerRadius: 11))
        }
        .buttonStyle(.plain).accessibilityIdentifier("stamp.link." + stamp.id)
    }
}

struct StampAlbum: View {
    @Environment(ReaderModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var lastSurprise: String?

    private func surprise() {
        let book = model.notebook
        let pool = model.library.stamps.filter { $0.id != lastSurprise }
        let choices = pool.filter { !$0.progress(in: book).filled }
        if let next = choices.randomElement() ?? pool.randomElement() ?? model.library.stamps.first {
            lastSurprise = next.id
            model.route.append(.stamp(next.seal))
        }
    }

    var body: some View {
        let stamps = model.library.stamps
        let earned = stamps.filter { $0.progress(in: model.notebook).earned }.count
        let columns = Array(repeating: GridItem(.flexible(), spacing: 13), count: typeSize.isAccessibilitySize ? 2 : 3)
        Page(gap: 16) {
            TopBar("Ink stamps") { EmptyView() }
        } content: {
            HStack {
                LabelLine("\(earned) of \(stamps.count) collected", tint: .vermilion)
                Spacer()
                Button(action: surprise) { Label("Surprise me", systemImage: "shuffle") }
                    .font(.subheadline.weight(.medium)).foregroundStyle(Color.jade)
                    .frame(minHeight: 44).accessibilityIdentifier("stamps.surprise")
            }
            Text("Read three connected expressions to earn a stamp. Spot each one in a scene to fill it with ink.")
                .font(.body).lineSpacing(2).foregroundStyle(Color.secondaryInk)
            Rule()
            LazyVGrid(columns: columns, alignment: .center, spacing: 24) {
                ForEach(stamps) { stamp in
                    let state = stamp.progress(in: model.notebook)
                    Button { model.route.append(.stamp(stamp.seal)) } label: {
                        VStack(spacing: 10) {
                            Impression(stamp: stamp, progress: state)
                            StampDots(progress: state)
                            Text(stamp.title).font(.book(15, .medium)).multilineTextAlignment(.center)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityIdentifier("stamp." + stamp.id)
                    .accessibilityLabel("\(stamp.seal). \(stamp.title)").accessibilityValue(state.caption)
                }
            }.padding(.top, 8)
        }
    }
}

struct StampPage: View {
    @Environment(ReaderModel.self) private var model
    let stamp: InkStamp
    @State private var peek = false

    var body: some View {
        let state = stamp.progress(in: model.notebook)
        Page(gap: 18) {
            TopBar("Ink stamp") {
                if !model.route.contains(.stamps) { StampTool() }
            }
        } content: {
            HStack(spacing: 20) {
                Button { model.open(stamp.seal) } label: {
                    Impression(stamp: stamp, progress: state, size: 74)
                }.buttonStyle(.plain).accessibilityLabel("Explore " + stamp.seal)
                    .accessibilityIdentifier("stamp.seal")
                VStack(alignment: .leading, spacing: 6) {
                    Text(stamp.title).font(.book(25)).accessibilityAddTraits(.isHeader)
                    Text(state.caption).font(.footnote.weight(.medium))
                        .foregroundStyle(state.earned ? Color.vermilion : Color.jade)
                        .accessibilityIdentifier("stamp.progress")
                }
            }.padding(.vertical, 10)
            Text(state.earned ? "Read any word again or try it in a scene." : "Open the three expressions in any order.")
                .font(.subheadline).foregroundStyle(Color.secondaryInk)
            VStack(spacing: 0) {
                ForEach(stamp.stops) { stop in
                    let read = model.notebook.seen.contains(stop.text)
                    let found = model.notebook.spotted.contains(stop.text)
                    HStack(spacing: 10) {
                        Image(systemName: found ? "seal.fill" : read ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(found ? Color.vermilion : read ? Color.jade : Color.rule)
                            .accessibilityLabel(found ? "Spotted" : read ? "Read" : "Unread")
                        RowLink(text: stop.text, mode: .pictures)
                    }
                    Rule()
                }
            }
            if state.earned || peek {
                StampStory(stamp: stamp)
            } else {
                Button { peek = true } label: {
                    Label("Peek at the connection", systemImage: "eye")
                        .foregroundStyle(Color.jade).font(.subheadline.weight(.medium)).frame(minHeight: 44)
                }.accessibilityIdentifier("stamp.peek")
                    .walk("stamp.peek") { peek = true }
            }
            Button { model.route.append(.spot(stamp.seal)) } label: {
                Label(state.filled ? "Spot them again" : "Spot it", systemImage: "viewfinder")
            }.buttonStyle(ReadingAction()).accessibilityIdentifier("stamp.play")
            Text("Listen to any of the three scenes. Some also have picture hints.")
                .font(.footnote).foregroundStyle(Color.secondaryInk)
        }
        .sensoryFeedback(.success, trigger: state.earned)
    }
}

struct StampStory: View {
    let stamp: InkStamp
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            LabelLine("The connection", tint: .vermilion)
            Text(stamp.story).font(.body).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
        }.frame(maxWidth: .infinity, alignment: .leading)
            .padding(16).background(Color.vermilion.opacity(0.055), in: RoundedRectangle(cornerRadius: 13))
            .accessibilityIdentifier("stamp.story")
    }
}
