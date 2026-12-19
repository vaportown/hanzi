import SwiftUI
import HanziKit

struct AtlasScreen: View {
    @Environment(ReaderModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var overview = false
    @State private var history = [String]()
    @State private var picking = false
    @State private var size = 1.0
    @State private var mode: CueMode = .pictures

    var body: some View {
        let center = model.mapCenter
        let grid = model.library.neighborhoods[center] ?? []
        VStack(spacing: 0) {
            TopBar("Atlas", root: true) {
                Tool(overview ? "viewfinder" : "square.grid.4x3.fill",
                     overview ? "Nearby meanings" : "Whole map", "map.overview") { overview.toggle() }
                Tool("magnifyingglass", "Choose a starting point", "map.search") { picking = true }
            }
            HStack(spacing: 0) {
                Tool("arrow.uturn.backward", "Previous word", "map.back") {
                    if let past = history.popLast() { model.mapCenter = past }
                }.disabled(history.isEmpty).opacity(history.isEmpty ? 0.34 : 1)
                if overview {
                    Text("Pan across every expression").font(.footnote).foregroundStyle(Color.secondaryInk)
                    Spacer()
                    Tool(size == 1 ? "plus.magnifyingglass" : "minus.magnifyingglass", "Zoom map", "map.zoom") {
                        size = size == 1 ? 1.44 : 1
                    }
                } else {
                    CuePicker(selection: $mode).padding(.trailing, 8)
                }
            }.padding(.horizontal, 10).padding(.bottom, 7)
            if overview {
                overviewGrid(center)
            } else {
                GeometryReader { geo in
                    let height = max(62, (geo.size.height - 32) / 5)
                    ScrollView {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                            ForEach(grid, id: \.self) { key in
                                cell(key, center: center, height: height)
                            }
                        }.padding(.horizontal, 18)
                    }.scrollBounceBehavior(.basedOnSize)
                }
            }
            if let item = model.library.items[center] {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(center).font(.chinese(24)).lineLimit(1).minimumScaleFactor(0.7)
                        if mode == .readings || overview {
                            Text(item.displayReading).font(.subheadline).foregroundStyle(Color.jade).lineLimit(1).minimumScaleFactor(0.7)
                            Text(item.meaning).font(.subheadline).lineLimit(2)
                        } else {
                            Text("Tap the center to read it").font(.footnote).foregroundStyle(Color.secondaryInk)
                        }
                    }
                    Spacer()
                    Tool("speaker.wave.2", "Hear word", "map.hear") { model.say(center) }
                    Button { model.open(center) } label: {
                        Image(systemName: "arrow.up.right").font(.headline)
                            .foregroundStyle(Color.paper).frame(width: 46, height: 46)
                            .background(Color.jade, in: Circle())
                    }.accessibilityLabel("Read \(center)").accessibilityIdentifier("map.open")
                }.padding(.horizontal, 22).padding(.vertical, 15)
            }
        }.background(Color.paper.ignoresSafeArea())
            .sheet(isPresented: $picking) { AtlasPicker { key in choose(key, center) } }
    }

    private func choose(_ key: String, _ current: String) {
        guard key != current else { model.open(key); return }
        history.append(current)
        withAnimation(reduced ? nil : .easeInOut(duration: 0.23)) { model.mapCenter = key }
    }

    private func cell(_ key: String, center: String, height: CGFloat) -> some View {
        let isCenter = key == center
        let shared = !Set(key).isDisjoint(with: center)
        return Button { choose(key, center) } label: {
            VStack(spacing: 4) {
                Text(key).font(.chinese(key.count < 4 ? 26 : 19)).lineLimit(2)
                    .minimumScaleFactor(0.65).multilineTextAlignment(.center)
                if !overview, mode == .pictures, let picture = model.library.picture(for: key), picture.drawable {
                    PictureStrip(picture: picture, size: height < 84 ? 16 : 20, tint: isCenter ? .paper : .jade)
                } else if mode == .readings && !overview {
                    Text(model.library.items[key]?.meaning ?? "").font(.caption2)
                        .lineLimit(2).minimumScaleFactor(0.7)
                }
            }
            .padding(4).frame(maxWidth: .infinity).frame(height: height)
            .foregroundStyle(isCenter ? Color.paper : shared ? Color.jade : Color.ink)
            .background(isCenter ? Color.jade : shared ? Color.jade.opacity(0.09) : Color.wash,
                        in: RoundedRectangle(cornerRadius: 11))
            .overlay(alignment: .bottomTrailing) {
                if model.notebook.saved.contains(key) {
                    Image(systemName: "bookmark.fill").font(.caption2).foregroundStyle(Color.vermilion).padding(6)
                }
            }
        }.buttonStyle(.plain)
            .accessibilityAddTraits(isCenter ? .isSelected : [])
            .accessibilityIdentifier("cell." + key)
    }

    private func overviewGrid(_ center: String) -> some View {
        let terms = model.library.cells
        let width = model.library.width
        let w: CGFloat = 80 * size
        return ScrollViewReader { proxy in
            ScrollView([.horizontal, .vertical]) {
                LazyVStack(spacing: 4) {
                    ForEach(0..<(terms.count / width), id: \.self) { row in
                        HStack(spacing: 4) {
                            ForEach(0..<width, id: \.self) { column in
                                let key = terms[row * width + column]
                                if key.isEmpty {
                                    Color.clear.frame(width: w, height: w * 0.78)
                                } else {
                                    cell(key, center: center, height: w * 0.78)
                                        .frame(width: w).id(key)
                                }
                            }
                        }.id(row)
                    }
                }.padding(8)
            }
            .task(id: "\(size)-\(center)") {
                if let i = terms.firstIndex(of: center) {
                    proxy.scrollTo(i / width, anchor: .center)
                    await Task.yield()
                    if !Task.isCancelled { proxy.scrollTo(center, anchor: .center) }
                }
            }
        }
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
