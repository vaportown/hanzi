import SwiftUI
import HanziKit

private struct HintMaterial {
    let item: Reading
    let context: Reading?
    let index: Int?
    let reading, meaning: String
    let picture: Picture?
    let example: WordOccurrence?
    let association: Association?
    let near: [String]

    @MainActor init(_ item: Reading, context key: String?, at position: Int?, face: String, traditional: Bool, model: ReaderModel) {
        let library = model.library
        self.item = item
        let word = key.flatMap { library.items[$0] }
        let i = word?.position(of: item.text, at: position)
        context = word
        index = i
        reading = model.pronunciation(item, in: key, at: i)
        meaning = i.flatMap { index in word.map { library.meaning(of: $0, at: index) } } ?? item.meaning
        association = Association.cue(for: item.text, in: library, context: key, at: position)
        example = library.example(for: item.text, reading: reading, meaning: meaning, excluding: key,
                                  printed: face, traditional: traditional, taiwanVoice: model.useLocalReading)
        let exact = library.picture(for: item.text, within: key, at: position)
        let fallback = key == nil ? example.flatMap {
            library.picture(for: item.text, within: $0.text, at: $0.index)
        } : nil
        picture = (exact ?? fallback).flatMap { $0.drawable ? $0 : nil }
        let references = library.near(key ?? item.text)
        let anchor = key ?? item.text
        let related = references.filter { $0 != anchor && $0 != item.text && $0.count <= 5 }
        let shared = related.filter { !Set($0).isDisjoint(with: anchor) }
        near = Array((shared + related.filter { !shared.contains($0) }).prefix(3))
    }

    var available: Set<Clue> {
        var choices = Set(Clue.allCases)
        if association == nil { choices.remove(.association) }
        if picture == nil { choices.remove(.picture) }
        if example == nil { choices.remove(.example) }
        if near.isEmpty { choices.remove(.neighbors) }
        if item.text.count > 9 { choices.remove(.print) }
        if reading == "r" { choices.remove(.rhythm) }
        return choices
    }
}

/// Keep a newly chosen layer in the visible portion of its own reading
/// surface. A nil anchor moves the scroll view only as far as necessary.
private struct HintScrollKey: EnvironmentKey {
    static var defaultValue: ScrollViewProxy? { nil }
}

extension EnvironmentValues {
    var hintScroll: ScrollViewProxy? {
        get { self[HintScrollKey.self] }
        set { self[HintScrollKey.self] = newValue }
    }
}

struct FollowHints: ViewModifier {
    func body(content: Content) -> some View {
        ScrollViewReader { proxy in content.environment(\.hintScroll, proxy) }
    }
}

/// Local state by design. An open hint never enters the schedule and each
/// new prompt starts with a fresh shelf. A scene can track its own help use.
struct HintShelf: View {
    enum Usage { case card, reader, scene, listening, sample }
    let item: Reading
    var context: String? = nil
    var position: Int? = nil
    var shown: String?
    var usage: Usage = .card
    var requested: (Clue) -> Void = { _ in }
    @Environment(ReaderModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduced
    @AppStorage("hints.order") private var encoded = ""
    @AppStorage("hints.choose") private var choose = false
    @AppStorage("hints.touch") private var associationTouch = true
    @AppStorage("cards.left") private var left = false
    @State private var palette = false
    @State private var revealed = [Clue]()
    @State private var settings = false
    @Environment(\.hintScroll) private var scroller
    @State private var pulse = 0
    @State private var laidOut = 0
    @State private var last: Clue?

    private var face: String { shown ?? model.spelling(item.text, within: context, at: position) }

    private var traditional: Bool {
        let local = Scripts.glyph(item.text, within: context.flatMap { word in
            position.map { WordOccurrence(text: word, index: $0) }
        })
        return local == item.text ? model.order.traditional : face == local
    }

    private func printWord(_ key: String) -> String {
        traditional ? Scripts.traditional(key) : key
    }

    var body: some View {
        let material = HintMaterial(item, context: context, at: position, face: face, traditional: traditional, model: model)
        let options = HintOptions(encoded)
        let available = usage == .listening
            ? material.available.intersection([.association, .rhythm, .picture, .meaning, .pinyin])
            : material.available
        let choices = options.offered(among: available)
        let next = options.next(among: available, shown: Set(revealed))
        let feedback = (last == .association && associationTouch ? material.association?.pulse : nil) ?? .selection
        VStack(spacing: 10) {
            let quick: Clue? = usage == .reader ? .picture : .example
            WordFlow(gap: 8, lineGap: 2, centered: true) {
                if left { nextButton(next) }
                if let quick, choices.contains(quick), !choose {
                    quickButton(quick, material: material)
                }
                Button {
                    palette.toggle()
                } label: {
                    Label(choose != palette ? "Fewer" : "Choose",
                          systemImage: choose != palette ? "chevron.up" : "square.grid.2x2")
                        .frame(minHeight: 44)
                }.accessibilityIdentifier("hints.choose")
                if !left { nextButton(next) }
            }
            .font(.subheadline.weight(.medium)).buttonStyle(.plain).foregroundStyle(Color.jade)
            if choose != palette || choices.isEmpty {
                VStack(spacing: 6) {
                    WordFlow(gap: 8, lineGap: 5, centered: true) {
                        ForEach(choices.filter { !$0.tellsAnswer }) { cue in
                            chip(cue)
                        }
                    }
                    if choices.contains(where: \.tellsAnswer) {
                        Rule()
                        WordFlow(gap: 8, centered: true) {
                            ForEach(choices.filter(\.tellsAnswer)) { cue in chip(cue) }
                        }
                    }
                    if usage != .sample {
                        Button { settings = true } label: {
                            Label("Arrange hints", systemImage: "slider.horizontal.3")
                                .font(.footnote.weight(.medium)).frame(minHeight: 44)
                        }.foregroundStyle(Color.secondaryInk).accessibilityIdentifier("hints.settings")
                    } else if choices.isEmpty {
                        Text("Turn on a hint in Hints & touch to try it here.").font(.footnote)
                    }
                }.padding(.top, 3).id("hint-palette")
            }
            ForEach(revealed.reversed().filter { choices.contains($0) }) { cue in
                HStack(alignment: .top, spacing: 6) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(cue.title).font(.caption.weight(.semibold)).foregroundStyle(Color.secondaryInk)
                        content(cue, material: material)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Tool("xmark", "Hide " + cue.title, "hints.hide." + cue.rawValue) {
                        if cue == .sound { model.stopSpeaking() }
                        revealed.removeAll { $0 == cue }
                    }.foregroundStyle(Color.secondaryInk)
                }
                .padding(.leading, 14).padding(.vertical, 10)
                .background(Color.slip, in: RoundedRectangle(cornerRadius: 14))
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("hints.layer." + cue.rawValue)
                #if DEBUG && targetEnvironment(simulator)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
                    if Walk.running && usage == .card { Walk.cardClues[cue] = frame }
                }
                #endif
                .transition(.opacity)
                .id("clue-" + cue.rawValue)
            }
        }
        .frame(maxWidth: .infinity)
        .tactile(feedback, trigger: pulse)
        .task(id: laidOut) {
            guard let last, laidOut > 0, laidOut == pulse else { return }
            await Task.yield()
            guard !Task.isCancelled, laidOut == pulse, revealed.contains(last) else { return }
            withAnimation(reduced ? nil : .easeOut(duration: 0.18)) {
                scroller?.scrollTo("clue-" + last.rawValue)
            }
        }
        .onChange(of: palette) {
            if choose != palette {
                withAnimation(reduced ? nil : .easeOut(duration: 0.2)) {
                    scroller?.scrollTo("hint-palette")
                }
            }
        }
        .sheet(isPresented: $settings) { HintSettings() }
        .onChange(of: encoded) { _, code in
            revealed.removeAll { HintOptions(code).disabled.contains($0) }
        }
        .walk("hints.choose") { palette.toggle() }
        .walk("hints.pinyin") { select(.pinyin) }
        .walk("hints.shape") { select(.parts) }
        .walk("hints.tone") { select(.rhythm) }
        .walk("hints.print") { select(.print) }
        .walk("hints.next") { if let next { select(next) } }
        #if DEBUG && targetEnvironment(simulator)
        .walk("reader.inspectClues") { if usage == .reader { Walk.readerClues = revealed } }
        #endif
    }

    @ViewBuilder private func nextButton(_ cue: Clue?) -> some View {
        if let cue {
            Button { select(cue) } label: {
                Label(cue == .sound ? "Listen" : revealed.isEmpty ? "Hint" : "Next hint",
                      systemImage: cue == .sound ? "ear" : "lightbulb")
                    .padding(.horizontal, 13).frame(minHeight: 44)
                    .background(Color.jade.opacity(0.09), in: Capsule())
            }
            .accessibilityHint("Show " + cue.title)
            .accessibilityIdentifier("hints.next")
        } else if !revealed.isEmpty {
            Button("Hide all") {
                if revealed.contains(.sound) { model.stopSpeaking() }
                revealed.removeAll()
            }.frame(minHeight: 44).accessibilityIdentifier("hints.reset")
        }
    }

    @ViewBuilder private func quickButton(_ cue: Clue, material: HintMaterial) -> some View {
        let active = revealed.contains(cue)
        if cue == .picture, let picture = material.picture {
            Button { select(.picture) } label: {
                Label(active ? "Hide picture" : "Picture", systemImage: "photo").frame(minHeight: 44)
            }
            .accessibilityIdentifier("picture.hint")
            .accessibilityLabel(active ? "Hide picture" : "Show picture hint")
            .accessibilityValue(active ? picture.label : "")
            .walk("picture.hint") { select(.picture) }
        } else if cue == .example {
            Button { select(.example) } label: {
                Label(active ? "Hide word" : "In a word", systemImage: cue.icon).frame(minHeight: 44)
            }.accessibilityIdentifier("card.context").walk("card.context") { select(.example) }
        }
    }

    private func chip(_ cue: Clue) -> some View {
        let active = revealed.contains(cue)
        return Button { select(cue) } label: {
            Label(cue.title, systemImage: active ? "checkmark" : cue.icon)
                .font(.subheadline.weight(.medium))
                .padding(.horizontal, 12).frame(minHeight: 44)
                .foregroundStyle(active ? Color.paper : cue.tellsAnswer ? Color.vermilion : Color.jade)
                .background(active ? Color.jade : Color.wash, in: RoundedRectangle(cornerRadius: 11))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(active ? .isSelected : [])
        .accessibilityIdentifier("hint." + cue.rawValue)
    }

    private func select(_ cue: Clue) {
        if cue == .sound {
            requested(.sound)
            model.say(context ?? item.text)
        } else if revealed.contains(cue) {
            revealed.removeAll { $0 == cue }
            return
        } else { requested(cue) }
        palette = choose
        last = cue
        pulse += 1
        guard !revealed.contains(cue) else { laidOut = pulse; return }
        let request = pulse
        // The first clue can make a short card scrollable. Wait until the
        // insertion has changed its content size before following the clue.
        withAnimation(reduced ? nil : .easeOut(duration: 0.15), completionCriteria: .removed) {
            revealed.append(cue)
        } completion: {
            if pulse == request { laidOut = request }
        }
    }

    @ViewBuilder private func content(_ cue: Clue, material: HintMaterial) -> some View {
        switch cue {
        case .association:
            if let association = material.association {
                ColorNote(cue: association)
                if usage != .listening && !HintOptions(encoded).disabled.contains(.neighbors) {
                    let others = association.companions(to: item.text, within: context,
                                                       in: model.library, notebook: model.notebook)
                    if !others.isEmpty {
                        SameCue(others: others, tint: association.tint) { requested(.neighbors) }
                    }
                }
            }
        case .picture:
            if let picture = material.picture {
                PictureStrip(picture: picture, size: 32, tint: revealed.contains(.association) ? material.association?.tint ?? .jade : .jade)
                if picture.subject != item.text {
                    Text(usage == .listening ? "For the spoken word" : "For the whole word \(printWord(picture.subject))").font(.subheadline)
                }
            }
        case .example:
            if let word = material.example {
                let example = printWord(word.text)
                let match = String(example.dropFirst(word.index).prefix(item.text.count))
                Highlight(example, match: match, at: word.index).font(model.hanFont(27))
            }
        case .parts:
            ShapeHint(face: face, tint: revealed.contains(.association) ? material.association?.tint ?? .vermilion : .vermilion)
        case .neighbors:
            WordFlow(gap: 15) {
                ForEach(material.near, id: \.self) { word in
                    Highlight(printWord(word), match: face).font(model.hanFont(21))
                }
            }
        case .rhythm:
            ToneLine(reading: material.reading, tint: revealed.contains(.association) ? material.association?.tint ?? .jade : .jade)
        case .print:
            PrintComparison(text: face)
        case .sound:
            WordFlow {
                Button { model.say(context ?? item.text) } label: {
                    Label("Again", systemImage: "speaker.wave.2").frame(minHeight: 44)
                }
                Button { model.say(context ?? item.text, slowly: true) } label: {
                    Label("Slowly", systemImage: "tortoise").frame(minHeight: 44)
                }
            }.font(.subheadline).foregroundStyle(Color.jade)
        case .pinyin:
            PinyinLine(item.kind == .character || model.useLocalReading ? material.reading : item.displayReading)
                .font(.title3.weight(.medium)).foregroundStyle(Color.jade)
        case .meaning:
            let sense = usage == .listening
                ? ListeningPrompt.meaningClue(material.meaning, hiding: item.text)
                : material.meaning
            Text(sense).font(.book(20)).fixedSize(horizontal: false, vertical: true)
                .accessibilityLabel(sense.replacingOccurrences(of: "〇", with: " blank "))
        }
    }
}

private struct ShapeHint: View {
    let face: String
    let tint: Color
    @Environment(ReaderModel.self) private var model
    @State private var i = 0
    @State private var part = 0
    @State private var stroke: Int?

    private func step(_ count: Int) {
        guard count > 0 else { return }
        if let stroke, stroke + 1 == count { self.stroke = nil }
        else { stroke = (stroke ?? -1) + 1 }
    }

    var body: some View {
        let letters = face.map(String.init)
        let key = letters[i]
        VStack(alignment: .leading, spacing: 5) {
            if letters.count > 1 {
                WordFlow(gap: 3, lineGap: 3) {
                    ForEach(letters.indices, id: \.self) { index in
                        Button { i = index; part = 0; stroke = nil } label: {
                            Text(letters[index]).font(model.hanFont(25)).frame(minWidth: 44, minHeight: 44)
                                .foregroundStyle(i == index ? Color.paper : .ink)
                                .background(i == index ? tint : Color.wash, in: RoundedRectangle(cornerRadius: 9))
                        }
                        .accessibilityLabel("\(letters[index]), character \(index + 1) of \(letters.count)")
                        .accessibilityAddTraits(i == index ? .isSelected : [])
                    }
                }
            }
            if let form = model.library.writingModel(key), form.parts.indices.contains(part) {
                let selected = form.parts[part]
                let count = form.paths.count
                WordFlow(gap: 14) {
                    VStack(spacing: 0) {
                        Button { step(count) } label: {
                            VStack(spacing: 2) {
                                PrintedText(text: key, face: .brush, size: 98, part: part, tint: tint, stroke: stroke)
                                if let stroke {
                                    Text("\(stroke + 1) / \(count)").font(.caption.monospacedDigit())
                                } else {
                                    Text("Step through").font(.caption.weight(.medium))
                                }
                            }.contentShape(Rectangle())
                        }
                        .accessibilityLabel("Next stroke of \(key)")
                        .accessibilityValue(stroke.map { "Stroke \($0 + 1) of \(count)" } ?? "All strokes")
                        .accessibilityIdentifier("hints.stroke")
                        .walk("hints.stroke") { step(count) }
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(count) \(count == 1 ? "stroke" : "strokes")").font(.caption)
                        WordFlow(gap: 3) {
                            ForEach(form.parts.indices, id: \.self) { index in
                                let p = form.parts[index]
                                Button { stroke = nil; part = index } label: {
                                    Text(p.symbol).font(.chinese(23)).frame(minWidth: 44, minHeight: 44)
                                        .foregroundStyle(part == index ? Color.paper : .ink)
                                        .background(part == index ? tint : Color.wash, in: RoundedRectangle(cornerRadius: 9))
                                }
                                .accessibilityAddTraits(part == index ? .isSelected : [])
                                .accessibilityLabel("Part \(index + 1), \(p.symbol)")
                            }
                        }
                        Text(selected.role.title).font(.caption.weight(.medium)).foregroundStyle(tint)
                    }
                }
                let traditional = model.order.traditional && Scripts.traditional(key) == key
                let families = traditional ? model.library.traditionalFamilies : model.library.families
                let family = (families[selected.symbol] ?? []).map { traditional ? Scripts.traditional($0) : $0 }
                    .filter { $0 != key }
                if !family.isEmpty {
                    WordFlow(gap: 12) {
                        ForEach(Array(family.prefix(4)), id: \.self) { letter in
                            let shared = model.library.writingModel(letter)?.parts.firstIndex { $0.symbol == selected.symbol }
                            PrintedText(text: letter, face: .brush, size: 40, part: shared, tint: tint)
                        }
                    }.accessibilityLabel("Also seen in " + family.prefix(4).joined(separator: ", "))
                }
            }
        }
        .buttonStyle(.plain)
        .tactile(.selection, trigger: part)
        .tactile(.selection, trigger: stroke)
    }
}

private struct SameCue: View {
    let others: [String]
    let tint: Color
    let opened: () -> Void
    @State private var visible = false
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.hintScroll) private var scroller

    var body: some View {
        DisclosureGroup("Other words with this cue", isExpanded: $visible) {
            WordFlow(gap: 12) {
                ForEach(others, id: \.self) { text in
                    Text(text).font(.chinese(22)).foregroundStyle(tint)
                        .padding(.horizontal, 9).padding(.vertical, 4)
                        .background(tint.opacity(0.07), in: RoundedRectangle(cornerRadius: 9))
                }
            }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 7)
        }
        .font(.subheadline.weight(.medium)).foregroundStyle(tint).tint(tint)
        .frame(minHeight: 44).accessibilityIdentifier("hints.others")
        .id("same-cue")
        .onChange(of: visible) {
            if visible {
                opened()
                withAnimation(reduced ? nil : .easeOut(duration: 0.18)) { scroller?.scrollTo("same-cue") }
            }
        }
    }
}
