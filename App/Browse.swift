import SwiftUI
import HanziKit

struct Lookup: View {
    @Environment(ReaderModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var mode = CueMode.preferred
    @FocusState private var focused: Bool
    var body: some View {
        let results = query.isEmpty ? ["饭", "地铁", "请", "药店", "多少钱", "银行", "汉字"] : model.library.search(query)
        VStack(spacing: 0) {
            HStack {
                Text("Look up").font(.book(28))
                Spacer()
                Tool("xmark", "Close", "lookup.close") { dismiss() }
            }.padding(.vertical, 7)
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundStyle(Color.secondaryInk)
                TextField("Hanzi, pinyin or English", text: $query)
                    .textInputAutocapitalization(.never).autocorrectionDisabled().focused($focused)
                    .accessibilityIdentifier("lookup.input")
                if !query.isEmpty {
                    Tool("xmark.circle.fill", "Clear search", "lookup.clear") { query = "" }
                }
            }.padding(.horizontal, 13).frame(minHeight: 52)
                .background(Color.wash, in: RoundedRectangle(cornerRadius: 13))
            if query.isEmpty {
                Button {
                    dismiss()
                    model.route.append(.camera)
                } label: {
                    Label(model.route.contains(.camera) ? "Back to sign" : "Read a sign or photo", systemImage: "text.viewfinder")
                        .frame(maxWidth: .infinity, alignment: .leading).frame(minHeight: 56)
                        .foregroundStyle(Color.jade)
                }.accessibilityIdentifier("lookup.scan")
            }
            let queryKey = query.trimmingCharacters(in: .whitespacesAndNewlines)
            let families = model.order.traditional ? model.library.traditionalFamilies : model.library.families
            if let members = families[queryKey], !members.isEmpty {
                Button {
                    dismiss()
                    model.route.append(.family(queryKey))
                } label: {
                    HStack {
                        Text(queryKey).font(.chinese(25))
                        Text("Shared by \(members.count) characters").font(.subheadline)
                        Spacer()
                        Image(systemName: "arrow.up.right")
                    }.foregroundStyle(Color.jade).frame(minHeight: 52)
                }.accessibilityIdentifier("lookup.family")
            }
            let local = !queryKey.isEmpty && Taiwan.words.contains { !$0.topic.isPrivate && $0.line.matches(queryKey) }
            if local {
                Button {
                    dismiss()
                    model.route.append(.wordBank(queryKey))
                } label: {
                    Label("See Taiwan vocabulary", systemImage: "character.book.closed")
                        .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                }.foregroundStyle(Color.jade).accessibilityIdentifier("lookup.taiwan")
            }
            let detail = model.library.supportsForms ? Scripts.variant(queryKey) : nil
            if results.isEmpty && !local && detail == nil {
                ContentUnavailableView {
                    Label("Outside this edition", systemImage: "text.magnifyingglass")
                } description: {
                    Text("Try one character, an English word or pinyin without tones.")
                } actions: {
                    Button("Clear search") { query = "" }
                }.accessibilityIdentifier("lookup.empty")
            } else if !results.isEmpty || detail != nil {
                ScrollView {
                    VStack(alignment: .leading, spacing: 4) {
                        if let detail { VariantPanel(note: detail) }
                        if !results.isEmpty {
                            CuePicker(selection: $mode).padding(.top, 8)
                            LabelLine(query.isEmpty ? "Try one of these" : "Matches").padding(.top, 16)
                        }
                        LazyVStack(spacing: 0) {
                            ForEach(results, id: \.self) { key in
                                RowLink(text: key, mode: mode) {
                                    dismiss()
                                    model.open(key)
                                }
                                Rule()
                            }
                        }
                    }
                }.scrollDismissesKeyboard(.interactively)
            }
        }
        .foregroundStyle(Color.ink).padding(.horizontal, 20).padding(.top, 12)
        .background(Color.paper.ignoresSafeArea())
        .onAppear { focused = true }
    }
}

struct PlacesScreen: View {
    @Environment(ReaderModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var filter = 0
    @AppStorage("lists.readings") private var listReadings = false

    var body: some View {
        Page {
            TopBar("Places", root: true) {
                Tool("text.bubble", "Help me say it", "places.help") { model.route.append(.help) }
                Tool("text.viewfinder", "Read a sign", "sign") { model.route.append(.camera) }
                SearchTool()
            }
        } content: {
            let sections = ["City walks", "Components", "Expressions"]
            let stacked = typeSize >= .xxLarge
            let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                : AnyLayout(HStackLayout(spacing: 22))
            layout {
                ForEach(sections.indices, id: \.self) { i in
                    let name = sections[i]
                    Button { filter = i } label: {
                        Text(name).font(.subheadline.weight(filter == i ? .semibold : .regular))
                            .lineLimit(1).minimumScaleFactor(0.8)
                            .foregroundStyle(filter == i ? Color.vermilion : .secondaryInk)
                            .padding(.vertical, stacked ? 5 : 13)
                            .frame(minHeight: 44)
                            .overlay(alignment: .bottom) {
                                if i == filter { Rectangle().fill(Color.vermilion).frame(height: 2) }
                            }
                    }.buttonStyle(.plain).accessibilityIdentifier("browse.\(i)")
                        .accessibilityAddTraits(filter == i ? .isSelected : [])
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
            if filter == 0 {
                StudyLink(title: "Taiwan", detail: "Practice an outing, a call, or a school day.",
                          symbol: "tram", id: "places.taiwan") { model.route.append(.taiwan) }
                BookLink(title: "Readings", detail: "Everyday choices, short conversations, and contrasts.",
                         icon: "books.vertical", destination: .readings)
                    .accessibilityIdentifier("places.readings")
                LabelLine("Start anywhere", tint: .jade)
                Text("Choose something you’d like to read. Follow one character as far as you like.")
                    .font(.book(22, .regular)).lineSpacing(2)
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(model.library.places.enumerated()), id: \.element.id) { i, place in
                        if let section = [0: "First steps", 8: "Everyday choices", 16: "Living in the city", 24: "Closer to home", 27: "Around town"][i] {
                            LabelLine(section).padding(.top, 14).padding(.bottom, 9)
                            Rule()
                        }
                        let chars = Set(place.terms.joined().map(String.init))
                        Button { model.route.append(.place(place.id)) } label: {
                            HStack(spacing: 14) {
                                Text(String(format: "%02d", i + 1)).font(.footnote.monospacedDigit()).foregroundStyle(Color.secondaryInk)
                                Text(model.spelling(place.focus)).font(model.hanFont(39)).foregroundStyle(Color.vermilion)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(place.title).font(.body.weight(.medium))
                                    Text(model.order.heading(place.name) + "   ·   \(chars.intersection(model.notebook.seen).count) of \(chars.count) seen")
                                        .font(.footnote).foregroundStyle(Color.secondaryInk)
                                }.multilineTextAlignment(.leading)
                                Spacer(minLength: 3)
                                Image(systemName: "chevron.right").font(.caption)
                            }.padding(.vertical, 14).contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityIdentifier("place." + place.id)
                        Rule()
                    }
                }
            } else if filter == 1 {
                LabelLine("From one part to a family", tint: .jade)
                Text("Some parts suggest a meaning. Others echo a sound or simply help you remember a shape.")
                    .font(.body).lineSpacing(3)
                let source = model.order.traditional
                    ? "氵扌口亻木忄艹糹言月辶火土日女貝宀釒飠刂目阝⺮石禾足一山犭疒大巾衤青門馬包反占方巴"
                    : "氵扌口亻木忄艹纟讠月辶火土日女贝宀钅饣刂目阝⺮石禾足一山犭疒大巾衤青门马包反占方巴"
                let groups = model.order.traditional ? model.library.traditionalFamilies : model.library.families
                let keys = source.map(String.init).filter { groups[$0]?.isEmpty == false }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 10)], spacing: 10) {
                    ForEach(keys, id: \.self) { key in
                        let info = model.library.component(key)
                        Button { model.route.append(.family(key)) } label: {
                            VStack(spacing: 6) {
                                Text(key).font(model.hanFont(39)).foregroundStyle(Color.jade)
                                if listReadings, let info { Text(info.meaning).font(.caption).multilineTextAlignment(.center) }
                            }.padding(5).frame(maxWidth: .infinity, minHeight: 101)
                                .background(Color.wash, in: RoundedRectangle(cornerRadius: 11))
                        }.buttonStyle(.plain).accessibilityIdentifier("family." + key)
                    }
                }
            } else {
                let figures = model.library.collections.filter(\.figurative)
                if !figures.isEmpty {
                    Text("吃醋").font(.chinese(46)).foregroundStyle(Color.vermilion)
                    Text("Eat vinegar and you’re jealous. These everyday words say one thing and mean another. Guess from the pieces, then find out why.")
                        .font(.book(21, .regular)).lineSpacing(3)
                    VStack(spacing: 0) {
                        ForEach(figures) { guide in collectionRow(guide) }
                    }
                }
                Text(model.order.heading("四个字")).font(model.hanFont(46)).foregroundStyle(Color.vermilion)
                    .padding(.top, figures.isEmpty ? 0 : 18)
                Text("Four characters can carry a whole story. Start with a familiar expression, then meet the chengyu behind the fables.")
                    .font(.book(21, .regular)).lineSpacing(3)
                VStack(spacing: 0) {
                    ForEach(model.library.collections.filter { !$0.figurative }) { guide in
                        Button { model.route.append(.sayings(guide.id)) } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(guide.title).font(.headline)
                                    Text(guide.terms.prefix(2).map { model.spelling($0) }.joined(separator: "    ")).font(model.hanFont(18))
                                        .foregroundStyle(Color.secondaryInk)
                                }
                                Spacer()
                                Image(systemName: "arrow.right")
                            }.padding(.vertical, 16).contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityIdentifier("sayings." + guide.id)
                        Rule()
                    }
                }
            }
        }
    }
}

extension PlacesScreen {
    @ViewBuilder func collectionRow(_ guide: CollectionGuide) -> some View {
        Button { model.route.append(.sayings(guide.id)) } label: {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(guide.title).font(.headline)
                    Text(guide.terms.prefix(3).map { model.spelling($0) }.joined(separator: "    ")).font(model.hanFont(18))
                        .foregroundStyle(Color.secondaryInk)
                }
                Spacer()
                Image(systemName: "arrow.right")
            }.padding(.vertical, 16).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityIdentifier("sayings." + guide.id)
        Rule()
    }
}

struct PlaceScreen: View {
    @Environment(ReaderModel.self) private var model
    let place: Place
    @State private var mode = CueMode.preferred

    var body: some View {
        let chars = place.terms.joined().reduce(into: [String]()) { result, ch in
            if !result.contains(String(ch)) { result.append(String(ch)) }
        }
        Page {
            TopBar(place.title) { SearchTool() }
        } content: {
            HStack {
                Text(model.order.heading(place.name)).font(model.hanFont(42)).foregroundStyle(Color.jade)
                    .lineLimit(1).minimumScaleFactor(0.66)
                Spacer()
                Button { model.route.append(.listen(place.id)) } label: {
                    Label("Listen first", systemImage: "waveform").font(.subheadline.weight(.semibold))
                        .frame(minHeight: 44).padding(.horizontal, 14)
                        .foregroundStyle(Color.jade).background(Color.wash, in: Capsule())
                }.buttonStyle(.plain).accessibilityIdentifier("place.listen")
            }
            Text(place.tip(in: model.order)).font(.book(21, .regular)).lineSpacing(3)
            Button {
                let key = model.library.start(in: place, excluding: model.notebook.seen)
                model.open(key, within: place.terms.first { $0.contains(key) })
            } label: {
                Label("Explore a character", systemImage: "hand.tap")
            }.buttonStyle(ReadingAction())
            CuePicker(selection: $mode)
            LabelLine("Read a phrase")
            WordList(terms: place.phrases, mode: mode)
            LabelLine("On the signs")
            WordList(terms: place.words, mode: mode)
            LabelLine("\(chars.count) characters")
            GlyphStrip(keys: chars)
        }
    }
}

struct SayingScreen: View {
    @State private var mode = CueMode.preferred
    @Environment(ReaderModel.self) private var model
    let key: String
    var body: some View {
        if let guide = model.library.collections.first(where: { $0.id == key }) {
            Page {
                TopBar(guide.title) { SearchTool() }
            } content: {
                let first = guide.terms.first { !model.notebook.seen.contains($0) }
                if let first {
                    LabelLine("Next to discover", tint: .jade)
                    Button { model.open(first) } label: {
                        HStack {
                            Text(model.spelling(first)).font(model.hanFont(37))
                            Spacer()
                            Image(systemName: "arrow.right")
                        }.foregroundStyle(Color.vermilion).contentShape(Rectangle())
                    }.accessibilityIdentifier("next.idiom")
                }
                CuePicker(selection: $mode)
                WordList(terms: guide.terms, mode: mode)
            }
        }
    }
}
