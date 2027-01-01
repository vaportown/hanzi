import SwiftUI
import HanziKit

/// A few lines of print in their usual setting. Every label uses a real library entry.
struct SceneSlip: View {
    @Environment(ReaderModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    let place: Place
    let text: String
    let context: String?
    let position: Int?

    private var transit: Bool { ["metro", "rail", "air", "street", "bus"].contains(place.id) }
    private var meal: Bool { ["menu", "kitchen", "breakfast", "tea", "market"].contains(place.id) }

    private var samples: [String] {
        var options: [String]
        switch place.id {
        case "menu": options = ["蛋炒饭", "牛肉面", "米饭"]
        case "metro": options = ["下一站", "换乘", "出口"]
        case "rail": options = ["检票口", "车厢", "座位"]
        case "air": options = ["值机", "登机口", "行李提取"]
        case "kitchen": options = ["麻婆豆腐", "宫保鸡丁", "酸辣汤"]
        case "tea": options = ["乌龙茶", "奶茶", "冰水"]
        default: options = Array(place.words.prefix(3))
        }
        let target = [context].compactMap { $0 }.first { place.terms.contains($0) && $0.contains(text) }
            ?? place.terms.first { $0.contains(text) }
        if let target, !options.contains(target), target != text, !options.isEmpty {
            options[0] = target
        }
        if options.first == text { options.append(options.removeFirst()) }
        return options
    }

    var body: some View {
        VStack(spacing: 0) {
            let stacked = typeSize.isAccessibilitySize
            let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
                : AnyLayout(HStackLayout(spacing: 10))
            layout {
                HStack(spacing: 10) {
                    if meal {
                        Bowl().stroke(Color.vermilion, style: StrokeStyle(lineWidth: 1.7, lineCap: .round, lineJoin: .round))
                            .frame(width: 39, height: 33).accessibilityHidden(true)
                    } else {
                        Image(systemName: place.symbol).font(.title3)
                    }
                    Text(model.order.heading(place.id == "menu" ? "今日菜单" : place.name)).font(model.hanFont(20).weight(.semibold))
                }
                if !stacked { Spacer() }
                Button { model.route.append(.place(place.id)) } label: {
                    HStack(spacing: 6) {
                        Text(meal ? "Full menu" : "Explore").font(.footnote.weight(.semibold))
                        Image(systemName: "arrow.up.right").font(.caption2.weight(.bold))
                    }.frame(minHeight: 44).foregroundStyle(transit ? Color.white : .vermilion)
                }.buttonStyle(.plain).accessibilityIdentifier("scene.all")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.bottom, 3)
            Rectangle().frame(height: 1.2)
            Rectangle().frame(height: 0.7).padding(.top, 2)
            ForEach(Array(samples.enumerated()), id: \.element) { index, term in
                Button { model.open(term) } label: {
                    let prices = model.order.traditional && model.preferences.taiwanUsage
                        ? ["蛋炒饭": "NT$90", "牛肉面": "NT$150", "米饭": "NT$15"]
                        : ["蛋炒饭": "¥16", "牛肉面": "¥26", "米饭": "¥3"]
                    let price = place.id == "menu" ? prices[term] : nil
                    let row = stacked && price != nil ? AnyLayout(VStackLayout(alignment: .leading, spacing: 3)) :
                        AnyLayout(HStackLayout(spacing: 12))
                    row {
                        if transit {
                            Image(systemName: index == 0 ? "arrow.up" : (index == 1 ? "arrow.right" : "arrow.turn.up.left"))
                        }
                        if transit {
                            Text(model.spelling(term)).font(model.hanFont(22))
                        } else {
                            let location = term == context ? position : model.library.items[term]?.position(of: text, at: nil)
                            Highlight(model.spelling(term), match: model.spelling(text, within: term, at: location), at: location)
                                .font(model.hanFont(22)).multilineTextAlignment(.leading)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        if let price {
                            if !stacked {
                                Rectangle().fill(.clear).frame(maxWidth: .infinity, maxHeight: 1).overlay {
                                    DottedRule().stroke(Color.secondaryInk.opacity(0.52),
                                        style: StrokeStyle(lineWidth: 1.4, lineCap: .round, dash: [0.1, 5]))
                                }
                            }
                            Text(price).font(.system(stacked ? .caption : .body, design: .monospaced))
                                .fixedSize().padding(.bottom, stacked ? 6 : 0)
                        } else {
                            Spacer()
                            Image(systemName: "chevron.right").font(.caption)
                        }
                    }
                    .frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityIdentifier("scene." + term)
                if !meal && index < samples.count - 1 {
                    Rectangle().fill(.primary.opacity(0.18)).frame(height: 0.6)
                }
            }
        }
        .foregroundStyle(transit ? Color.white : Color.ink)
        .padding(.horizontal, 20).padding(.vertical, 11)
        .background(transit ? Color(red: 0.05, green: 0.28, blue: 0.26) : Color.slip,
                    in: RoundedRectangle(cornerRadius: transit ? 9 : 4))
        .overlay { RoundedRectangle(cornerRadius: transit ? 9 : 4).stroke(Color.rule, lineWidth: 0.65) }
        .shadow(color: Color.black.opacity(0.045), radius: 5, x: 0, y: 3)
    }
}

private struct DottedRule: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: 0, y: rect.midY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        }
    }
}

private struct Bowl: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.addEllipse(in: CGRect(x: 1, y: 13, width: 38, height: 6))
        p.move(to: CGPoint(x: 1, y: 16))
        p.addCurve(to: CGPoint(x: 39, y: 16), control1: CGPoint(x: 6, y: 34), control2: CGPoint(x: 34, y: 34))
        p.move(to: CGPoint(x: 14, y: 31))
        p.addLine(to: CGPoint(x: 26, y: 31))
        for x: CGFloat in [13, 19, 25] {
            p.move(to: CGPoint(x: x, y: 11))
            p.addCurve(to: CGPoint(x: x + 1, y: x == 19 ? 0 : 3), control1: CGPoint(x: x - 5, y: 7),
                       control2: CGPoint(x: x + 4, y: 7))
        }
        return p
    }
}

struct GlyphStrip: View {
    @Environment(ReaderModel.self) private var model
    let keys: [String]
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 54), spacing: 8)], spacing: 10) {
            ForEach(keys, id: \.self) { ch in
                let seen = model.notebook.seen.contains(ch)
                Button { model.open(ch) } label: {
                    VStack(spacing: 4) {
                        Text(model.spelling(ch)).font(model.hanFont(32)).foregroundStyle(seen ? Color.jade : .ink)
                        if seen { Circle().fill(Color.jade).frame(width: 4, height: 4) }
                    }
                    .frame(maxWidth: .infinity, minHeight: 65)
                    .background(seen ? .jade.opacity(0.09) : Color.wash,
                                in: RoundedRectangle(cornerRadius: 11))
                }.buttonStyle(.plain).accessibilityIdentifier("glyph." + ch)
            }
        }
    }
}

struct FamilyScreen: View {
    @Environment(ReaderModel.self) private var model
    let key: String
    @State private var showHints = CueMode.preferred == .readings
    var body: some View {
        let canonical = model.library.key(for: key) ?? key
        let label = model.library.component(key)
        let traditional = model.order.traditional && model.library.traditionalFamilies[key] != nil
        let forms = (traditional ? model.library.traditionalFamilies : model.library.families)[key] ?? []
        Page {
            TopBar("Shared shapes") { SearchTool() }
        } content: {
            HStack(spacing: 16) {
                Text(key).font(.chinese(72)).foregroundStyle(Color.vermilion)
                if showHints {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(label?.reading ?? "").font(.headline).foregroundStyle(Color.jade)
                        Text(label?.meaning ?? "Component").font(.book(23))
                    }
                }
                Spacer()
                Button(showHints ? "Hide hints" : "Show hints") { showHints.toggle() }
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Color.jade)
                    .frame(minHeight: 44).accessibilityIdentifier("family.hints")
            }
            if let full = label?.full {
                Text("\(key) is a compact form of \(full).").foregroundStyle(Color.secondaryInk)
                if model.library.items[full] != nil { RowLink(text: full) }
            } else if model.library.items[canonical] != nil {
                RowLink(text: canonical, source: key)
            }
            let sound = forms.filter { text in
                (!traditional || Scripts.traditional(text) == text) &&
                    model.library.forms[text]?.parts.contains(where: { $0.symbol == key && $0.role == .sound }) == true
            }
            if !forms.isEmpty { LabelLine(traditional ? "Shared in Traditional" : "Shared in Simplified") }
            if !sound.isEmpty {
                Button { model.say(sound.prefix(8).joined(separator: "。")) } label: {
                    Label("Hear the sound family", systemImage: "ear")
                        .font(.subheadline.weight(.medium)).foregroundStyle(Color.jade)
                }.accessibilityIdentifier("family.say")
                Comparisons(keys: sound, shared: key, hints: showHints, traditional: traditional)
            }
            let rest = forms.filter { !sound.contains($0) }
            if !rest.isEmpty {
                if !sound.isEmpty { LabelLine("Other uses") }
                Comparisons(keys: rest, shared: key, hints: showHints, traditional: traditional)
            }
            if forms.isEmpty && model.library.items[key] == nil {
                Text("This is the only example in this edition.").foregroundStyle(Color.secondaryInk)
            }
        }
    }
}

struct Comparisons: View {
    let keys: [String]
    let shared: String
    let hints: Bool
    let traditional: Bool
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 92), spacing: 9)], spacing: 9) {
            ForEach(keys, id: \.self) { key in PreviewGlyph(text: key, shared: shared, hints: hints, traditional: traditional) }
        }
    }
}

/// Draw the same outlines as the full-size reader. A component such as 木
/// can occur more than once in a character and every instance should light up.
private struct PreviewGlyph: View {
    @Environment(ReaderModel.self) private var model
    let text, shared: String
    let hints: Bool
    let traditional: Bool
    @State private var shape: Brush?

    var body: some View {
        let item = model.library.items[text]
        let printed = traditional ? Scripts.traditional(text) : text
        Button { model.open(text) } label: {
            VStack(spacing: 5) {
                if let shape {
                    Canvas { context, size in
                        let rect = CGRect(origin: .zero, size: size).insetBy(dx: 3, dy: 3)
                        let transform = shape.transform(in: rect)
                        for part in shape.parts {
                            let match = part.symbol == shared || (!traditional && model.library.labels[part.symbol]?.full == shared)
                            for stroke in part.strokes {
                                context.fill(Path(shape.paths[stroke]).applying(transform),
                                             with: .color(match ? .vermilion : .ink))
                            }
                        }
                    }.frame(height: 68)
                } else {
                    Text(printed).font(model.hanFont(46)).frame(height: 68)
                }
                if hints, let item {
                    Text(model.pronunciation(item)).foregroundStyle(Color.jade).font(.subheadline)
                    Text(item.meaning).font(.caption).foregroundStyle(Color.secondaryInk)
                        .lineLimit(2, reservesSpace: true).minimumScaleFactor(0.8).multilineTextAlignment(.center)
                }
            }.padding(8).frame(maxWidth: .infinity)
                .background(Color.slip, in: RoundedRectangle(cornerRadius: 10))
        }.buttonStyle(.plain).accessibilityIdentifier("family.glyph." + text)
            .accessibilityLabel(hints ? [printed, item.map { model.pronunciation($0) }, item?.meaning].compactMap { $0 }.joined(separator: ", ") : printed)
            .onChange(of: printed, initial: true) { shape = model.library.writingModel(printed) }
    }
}
