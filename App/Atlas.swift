import SwiftUI
import HanziKit

struct AtlasScreen: View {
    @Environment(ReaderModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var chart = false
    @State private var overview = false
    @State private var history = [Visit]()
    @State private var picking = false
    @State private var magnified = false
    @State private var locate = 0
    @State private var mode: CueMode = .pictures

    private struct Visit {
        let word: String
        let overview, magnified: Bool
    }

    var body: some View {
        let center = model.mapCenter
        VStack(spacing: 0) {
            TopBar("Atlas", root: true) {
                if !model.library.landmarks.stops.isEmpty {
                    ChartLink(personal: false, key: "map.landmarks") { chart = true }
                }
                Tool(overview ? "viewfinder" : "square.grid.4x3.fill",
                     overview ? "Nearby meanings" : "Whole map", "map.overview") { overview.toggle() }
                    .walk("map.overview") { overview.toggle() }
                Tool("magnifyingglass", "Choose a starting point", "map.search") { picking = true }
            }
            HStack(spacing: 0) {
                Tool("arrow.uturn.backward", "Previous word", "map.back", action: goBack)
                    .disabled(history.isEmpty).opacity(history.isEmpty ? 0.34 : 1)
                    .walk("map.back", goBack)
                CuePicker(selection: $mode).padding(.trailing, overview ? 0 : 8)
                if overview {
                    Tool(magnified ? "minus.magnifyingglass" : "plus.magnifyingglass",
                         magnified ? "Zoom out" : "Zoom in", "map.zoom") { magnified.toggle() }
                        .walk("map.zoom") { magnified.toggle() }
                }
            }.padding(.horizontal, 10).padding(.bottom, 7)
            if overview {
                overviewGrid(center)
            } else {
                GeometryReader { geo in
                    let height = max(72, (geo.size.height - 32) / 5)
                    ScrollView {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                            ForEach(model.library.neighborhoods[center] ?? [], id: \.self) { key in
                                cell(key, center: center, height: height)
                            }
                        }.padding(.horizontal, 18)
                    }.scrollBounceBehavior(.basedOnSize)
                }
            }
            if let item = model.library.items[center] {
                selection(item)
            }
        }
        .background(Color.paper.ignoresSafeArea())
        .allowsHitTesting(!chart)
        .accessibilityHidden(chart)
        .overlay {
            if chart {
                AtlasChart(center: center, close: { chart = false }) { term in
                    // Even a second visit to the same stop is navigation.
                    move(to: term, whole: true)
                    chart = false
                }
            }
        }
        .sheet(isPresented: $picking) { AtlasPicker { move(to: $0, whole: overview) } }
    }

    private func selection(_ item: Reading) -> some View {
        HStack(spacing: 8) {
            if overview {
                Tool("scope", "Center map on \(item.text)", "map.locate") { locate += 1 }
                    .foregroundStyle(Color.jade)
                    .walk("map.locate") { locate += 1 }
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(item.atlasCaption).font(.chinese(24)).lineLimit(2).minimumScaleFactor(0.52)
                    .accessibilityLabel(item.text)
                    .accessibilityIdentifier("map.word")
                if mode == .readings {
                    Text(item.displayReading).font(.subheadline).foregroundStyle(Color.jade)
                        .lineLimit(2).minimumScaleFactor(0.7)
                        .accessibilityIdentifier("map.pinyin")
                    Text(item.meaning).font(.subheadline).lineLimit(2)
                } else if overview && mode == .pictures, let picture = model.library.picture(for: item.text),
                          picture.drawable {
                    PictureStrip(picture: picture, size: 19)
                } else {
                    Text(overview ? "Tap again to read it" : "Tap the center to read it")
                        .font(.footnote).foregroundStyle(Color.secondaryInk)
                }
            }
            Spacer(minLength: 0)
            Tool("speaker.wave.2", "Hear word", "map.hear") { model.say(item.text) }
            Button { model.open(item.text) } label: {
                Image(systemName: "arrow.up.right").font(.headline)
                    .foregroundStyle(Color.paper).frame(width: 46, height: 46)
                    .background(Color.jade, in: Circle())
            }.accessibilityLabel("Read \(item.text)").accessibilityIdentifier("map.open")
        }
        .padding(.leading, overview ? 10 : 22).padding(.trailing, 22).padding(.vertical, overview ? 10 : 15)
    }

    private func move(to key: String, whole: Bool) {
        guard model.library.neighborhoods[key] != nil else { return }
        if key != model.mapCenter || overview != whole {
            history.append(Visit(word: model.mapCenter, overview: overview, magnified: magnified))
        }
        overview = whole
        if key == model.mapCenter { locate += 1 }
        withAnimation(reduced || whole ? nil : .easeInOut(duration: 0.23)) { model.mapCenter = key }
    }

    private func goBack() {
        guard let past = history.popLast() else { return }
        overview = past.overview
        magnified = past.magnified
        model.mapCenter = past.word
    }

    private func choose(_ key: String) {
        if key == model.mapCenter { model.open(key) }
        else { move(to: key, whole: overview) }
    }

    private func cell(_ key: String, center: String, height: CGFloat) -> some View {
        let isCenter = key == center
        let saved = model.notebook.saved.contains(key)
        let shared = !Set(key).isDisjoint(with: center)
        let guide = model.library.landmarks
        let showCue = mode == .pictures && (!overview || magnified || guide.markers.contains(key) || isCenter)
        let clue = showCue ? model.library.picture(for: key).flatMap { $0.drawable ? $0 : nil } : nil
        let marker = clue != nil && guide.markers.contains(key)
        let stop = marker && guide.stops.contains(key)
        let shape = RoundedRectangle(cornerRadius: 11)
        let showGloss = mode == .readings && !overview
        let lines = model.library.items[key]?.atlasLines
        let meaning = showGloss ? model.library.items[key]?.meaning : nil
        let hint = clue.map { (stop ? "Landmark. " : "Picture hint. ") + $0.label } ?? meaning ?? ""
        return Button { choose(key) } label: {
            VStack(spacing: 4) {
                Text(lines?.joined(separator: "\n") ?? key)
                    .font(.chinese(textSize(key, compact: overview && !magnified)))
                    .lineLimit(lines?.count ?? (key.count >= 7 ? 3 : 2))
                    .minimumScaleFactor(0.46).multilineTextAlignment(.center)
                if let clue {
                    PictureStrip(picture: clue, size: overview ? (stop ? 23 : 18) : (height < 84 ? 16 : 20),
                                 tint: isCenter ? .paper : .jade)
                } else if let meaning {
                    Text(meaning).font(.caption2).lineLimit(2).minimumScaleFactor(0.7)
                }
            }
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            .padding(.top, saved ? 9 : 0)
            .padding(4).frame(maxWidth: .infinity).frame(height: height)
            .foregroundStyle(isCenter ? Color.paper : shared ? Color.jade : Color.ink)
            .background(isCenter ? Color.jade : marker && overview ? Color.slip :
                            shared ? Color.jade.opacity(0.09) : Color.wash, in: shape)
            .overlay {
                if !isCenter && (stop || (marker && overview)) {
                    shape.strokeBorder(Color.jade.opacity(stop ? 0.62 : 0.26), lineWidth: stop ? 1.4 : 1)
                }
            }
            .overlay(alignment: .topTrailing) {
                if saved {
                    Image(systemName: "bookmark.fill").font(.system(size: 9))
                        .foregroundStyle(isCenter ? Color.paper : Color.vermilion)
                        .padding(.trailing, 7).padding(.top, 2)
                }
            }
        }.buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(key)
            .accessibilityValue(saved ? "Saved. " + hint : hint)
            .accessibilityHint(isCenter ? "Open this word" : "Move to this word")
            .accessibilityAddTraits(isCenter ? .isSelected : [])
            .accessibilityIdentifier("cell." + key)
    }

    private func textSize(_ key: String, compact: Bool) -> CGFloat {
        if compact { return key.count < 4 ? 21 : 17 }
        return key.count < 4 ? 26 : 19
    }

    private func overviewGrid(_ center: String) -> some View {
        AtlasGrid(library: model.library, center: center, magnified: magnified, locate: locate,
                  mode: mode, saved: model.notebook.saved) { key, height in
            cell(key, center: center, height: height)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct AtlasPicker: View {
    @Environment(ReaderModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    let select: (String) -> Void
    var body: some View {
        let matched = query.isEmpty ? ["机场", "药店", "米饭", "我吃素", "入乡随俗", "换乘"] :
            model.library.search(query, limit: 140).filter { $0.count > 1 }
        Page {
            TopBar("Start from a word") { EmptyView() }
        } content: {
            TextField("Word, pinyin or meaning", text: $query).textInputAutocapitalization(.never)
                .autocorrectionDisabled().padding().background(Color.wash, in: RoundedRectangle(cornerRadius: 12))
            if matched.isEmpty { Text("Try one character from a word or a different spelling.") }
            LazyVStack(spacing: 0) {
                ForEach(matched, id: \.self) { key in
                    RowLink(text: key) {
                        dismiss()
                        select(key)
                    }
                    Rule()
                }
            }
        }
    }
}
