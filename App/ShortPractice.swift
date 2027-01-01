import SwiftUI
import HanziKit

private enum PracticeChoice: String, Identifiable {
    case meaning, ear
    var id: Self { self }
}

/// Optional detours start from the answer side. Returning from one
/// leaves both the selected card and its grade under the reader's control.
struct ShortPractice: View {
    @Environment(ReaderModel.self) private var model
    let key: String
    let context: CardContext?
    @State private var practice: PracticeChoice?
    @State private var expanded = false
    var body: some View {
        if let pair = model.library.pair(for: key, context: context) {
            DisclosureGroup("What felt familiar?", isExpanded: $expanded) {
                VStack(alignment: .leading, spacing: 5) {
                    suggestion(.meaning, title: "The meaning", detail: "Compare the sounds of two expressions.", icon: "waveform")
                    suggestion(.ear, title: "I knew it by ear", detail: "Find the word in print.", icon: "ear")
                    if key.count == 1 {
                        ComponentPracticeLink(letter: key)
                    }
                    Text("Come back here to rate the original card.").font(.footnote).foregroundStyle(Color.secondaryInk)
                }.padding(.top, 7)
            }
            .font(.subheadline.weight(.medium)).foregroundStyle(Color.jade).tint(.jade)
            .accessibilityIdentifier("card.detour")
            .walk("card.detour") { expanded = true }
            .sheet(item: $practice) { how in PairPractice(pair: pair, listen: how == .ear) }
        }
    }

    private func suggestion(_ value: PracticeChoice, title: String, detail: String, icon: String) -> some View {
        Button {
            model.stopSpeaking()
            practice = value
        } label: {
            HStack(spacing: 13) {
                Image(systemName: icon).frame(width: 24)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.headline)
                    Text(detail).font(.footnote).foregroundStyle(Color.secondaryInk)
                }.multilineTextAlignment(.leading)
            }.frame(minHeight: 50).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityIdentifier("detour." + value.rawValue)
            .walk("detour." + value.rawValue) { model.stopSpeaking(); practice = value }
    }
}

private struct PairPractice: View {
    @Environment(ReaderModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let pair: ReadingPair
    @State var listen: Bool
    @State private var shown = false
    @State private var last: String?
    @State private var target = 0
    @State private var spoken = false

    var body: some View {
        let key = pair.choices[target]
        Page(gap: 18) {
            HStack {
                Text(listen ? "From sound to print" : "Compare the sounds").font(.book(22))
                Spacer(minLength: 6)
                Tool("xmark", "Close", "pair.close") { dismiss() }
                    .walk("pair.close") { dismiss() }
            }.padding(.leading, 21).padding(.trailing, 12).padding(.top, 14)
        } content: {
            if listen {
                Text("Listen for the whole expression, then choose the one you heard.")
                    .foregroundStyle(Color.secondaryInk)
                WordFlow(gap: 18) {
                    Button { model.say(key); spoken = true } label: {
                        Label(spoken ? "Replay" : "Hear", systemImage: "speaker.wave.2.fill").frame(minHeight: 44)
                    }
                    Button { model.say(key, slowly: true); spoken = true } label: {
                        Label("Slowly", systemImage: "tortoise").frame(minHeight: 44)
                    }
                }.foregroundStyle(Color.jade)
                ForEach(pair.choices, id: \.self) { word in
                    Button {
                        last = word
                        if word == key { shown = true }
                    } label: {
                        HStack(spacing: 12) {
                            Text(model.spelling(word)).font(model.hanFont(29)).multilineTextAlignment(.leading)
                            Spacer()
                            if last == word {
                                Image(systemName: word == key ? "checkmark" : "arrow.counterclockwise")
                                    .foregroundStyle(word == key ? Color.jade : Color.vermilion)
                            }
                        }
                        .padding(15).frame(maxWidth: .infinity, minHeight: 56)
                        .background(Color.slip, in: RoundedRectangle(cornerRadius: 14))
                    }.buttonStyle(.plain).disabled(shown || !spoken)
                }
                if last != nil && !shown { Text("Listen again and check the other word.").foregroundStyle(Color.vermilion) }
                if !shown { Button("Show me") { shown = true }.frame(minHeight: 44) }
            }
            if !listen || shown {
                if listen {
                    Label(model.spelling(key), systemImage: "checkmark.circle").font(.title3).foregroundStyle(Color.jade)
                } else {
                    Text("Say each one aloud. Listen again and follow the tone shapes.")
                        .foregroundStyle(Color.secondaryInk)
                }
                ForEach(pair.choices, id: \.self) { word in
                    if let item = model.library.items[word] {
                        VStack(alignment: .leading, spacing: 11) {
                            HStack {
                                let printed = model.spelling(word)
                                let index = pair.position(in: word)
                                let accent = pair.accent.map { model.spelling($0, within: word, at: index) }
                                Highlight(printed, match: accent ?? printed, at: index)
                                    .font(model.hanFont(28))
                                    .accessibilityLabel(index.map {
                                        "\(printed), character \($0 + 1) highlighted"
                                    } ?? printed)
                                Spacer()
                                Tool("speaker.wave.2", "Hear \(printed)", "pair.\(word)") { model.say(word) }
                                    .foregroundStyle(Color.jade)
                            }
                            let position = item.syllables.contains("r") ? nil : pair.position(in: word)
                            PinyinLine(model.useLocalReading ? item.taiwanReading : item.displayReading, accent: position).foregroundStyle(Color.jade).font(.headline)
                            Text(item.meaning).font(.body).fixedSize(horizontal: false, vertical: true)
                            ToneLine(reading: model.pronunciation(item))
                        }.padding(15).background(Color.slip, in: RoundedRectangle(cornerRadius: 15))
                    }
                }
                Button("Try by ear") { choose() }.buttonStyle(ReadingAction())
                    .accessibilityIdentifier("pair.ear").walk("pair.ear") { choose() }
                Button("Done") { dismiss() }.frame(minHeight: 44)
            }
        }
        .presentationDragIndicator(.visible)
        .foregroundStyle(Color.ink).tint(.jade)
        .tactile(.selection, trigger: last)
        .onAppear { if listen { choose() } }
        .onDisappear { model.stopSpeaking() }
    }

    private func choose() {
        target = Int.random(in: 0..<2)
        listen = true
        last = nil
        shown = false
        model.say(pair.choices[target])
        spoken = true
    }
}

struct ComponentPracticeLink: View {
    @Environment(ReaderModel.self) private var model
    let letter: String
    @State private var writing = false
    var body: some View {
        if let form = model.library.forms[letter], form.parts.count > 1 {
            Button {
                model.stopSpeaking()
                writing = true
            } label: {
                Label("Draw one part of \(letter)", systemImage: "pencil.and.scribble")
                    .multilineTextAlignment(.leading).frame(minHeight: 46)
            }.font(.subheadline.weight(.semibold)).foregroundStyle(Color.jade)
                .accessibilityIdentifier("part.draw")
                .walk("part.draw") { writing = true }
                .sheet(isPresented: $writing) { ComponentPractice(letter: letter) }
        }
    }
}

private struct ComponentPractice: View {
    @Environment(ReaderModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let letter: String
    @State private var part = 0
    @State private var lines = [[CGPoint]]()
    @State private var result: Handwriting?
    @State private var trace = false

    var body: some View {
        Page(gap: 14) {
            HStack {
                Text("Draw one part").font(.book(23))
                Spacer()
                Tool("xmark", "Close", "part.close") { dismiss() }.walk("part.close") { dismiss() }
            }.padding(.leading, 20).padding(.trailing, 11).padding(.top, 15)
        } content: {
            if let form = model.library.forms[letter], let brush = model.library.component(of: letter, index: part) {
                WordFlow(gap: 15) {
                    PrintedText(text: letter, face: .brush, size: 91, part: part)
                    WordFlow(gap: 6) {
                        ForEach(form.parts.indices, id: \.self) { i in
                            Button {
                                if part != i { part = i; lines = []; result = nil }
                            } label: {
                                Text(form.parts[i].symbol).font(.chinese(24)).frame(minWidth: 44, minHeight: 44)
                                    .foregroundStyle(i == part ? Color.paper : Color.jade)
                                    .background(i == part ? Color.jade : Color.wash, in: RoundedRectangle(cornerRadius: 10))
                            }.buttonStyle(.plain).accessibilityAddTraits(part == i ? .isSelected : [])
                                .accessibilityLabel("Part \(i + 1), \(form.parts[i].symbol)")
                        }
                    }
                }
                if let result {
                    WritingResult(brush: brush, lines: lines, result: result)
                    Button("Try again") { lines = []; self.result = nil }.buttonStyle(ReadingAction())
                    Button("Return") { dismiss() }.frame(minHeight: 44)
                } else {
                    Text("Use the whole square for the highlighted strokes. Try it from memory or trace the outline.")
                        .font(.callout).foregroundStyle(Color.secondaryInk)
                    Toggle("Show outline", isOn: $trace).tint(.jade)
                    WritingPad(lines: $lines, ghost: trace ? brush : nil)
                        #if DEBUG && targetEnvironment(simulator)
                        .walk("part.sample") { lines = brush.sketch(in: WritingGrid.square) }
                        #endif
                    Button("Compare") { compare(brush) }
                        .buttonStyle(ReadingAction()).disabled(lines.isEmpty).opacity(lines.isEmpty ? 0.5 : 1)
                        .accessibilityIdentifier("part.check")
                        .walk("part.check") { compare(brush) }
                }
                Text("The comparison follows shape and order. This sketch stays out of your notebook.")
                    .font(.footnote).foregroundStyle(Color.secondaryInk)
            }
        }
        .presentationDragIndicator(.visible)
        .foregroundStyle(Color.ink).tint(.jade).tactile(.selection, trigger: part)
    }

    private func compare(_ brush: Brush) {
        guard !lines.isEmpty else { return }
        result = brush.compare(lines, in: WritingGrid.square)
        #if DEBUG && targetEnvironment(simulator)
        Walk.written = result
        #endif
    }
}
