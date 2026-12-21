import Foundation

/// Fixed points in one edition of the Atlas. The positions come from the
/// semantic grid itself. A tap, zoom, grade or bookmark can't move one.
public struct AtlasLandmarks: Sendable {
    public let stops: [String]
    public let markers: Set<String>
    private let cells: [String]
    private let positions: [String: Int]
    private let width, height: Int

    public func index(of word: String) -> Int? { positions[word] }

    /// Coordinates on the full sheet, including any holes around the edge.
    public func point(for word: String) -> CGPoint? {
        guard let i = positions[word] else { return nil }
        return CGPoint(x: Double(i % width) / Double(max(1, width - 1)),
                       y: Double(i / width) / Double(max(1, height - 1)))
    }

    /// A tap in an empty square doesn't invent a word.
    public func word(at point: CGPoint) -> String? {
        guard (0...1).contains(point.x), (0...1).contains(point.y) else { return nil }
        let x = Int((point.x * CGFloat(width - 1)).rounded())
        let y = Int((point.y * CGFloat(height - 1)).rounded())
        let index = y * width + x
        guard cells.indices.contains(index), !cells[index].isEmpty else { return nil }
        return cells[index]
    }

    /// Optional personal stops use the same map. Bookmarks come first, then
    /// the most recent openings. Words in a tight cluster share the space.
    public func personalStops(in book: Notebook) -> [String] {
        // Look up each word once, even when a notebook covers the entire grid.
        var candidates = [(index: Int, saved: Bool, opened: Date)]()
        for word in book.seen.union(book.saved) {
            guard let index = positions[word] else { continue }
            candidates.append((index, book.saved.contains(word), book.opened[word] ?? .distantPast))
        }
        candidates.sort { a, b in
            if a.saved != b.saved { return a.saved }
            if a.opened != b.opened { return a.opened > b.opened }
            return cells[a.index] < cells[b.index]
        }
        var pins = [Int]()
        for word in candidates where Self.fits(word.index, among: pins, width: width, height: height) {
            pins.append(word.index)
        }
        return pins.sorted().map { cells[$0] }
    }

    static let stopCount = 24

    // At most six horizontal or just over six vertical gaps fit across
    // the smallest plot. Compare fractions so other grid sizes work too.
    private static func fits(_ index: Int, among pins: [Int], width: Int, height: Int) -> Bool {
        pins.allSatisfy { prior in
            let dx = abs(prior % width - index % width)
            let dy = abs(prior / width - index / width)
            return dx * 6 >= width - 1 || dy * 49 >= 8 * max(1, height - 1)
        }
    }

    init(cells: [String], width: Int, pictures: [String: Picture]) {
        let height = cells.count / width
        self.cells = cells
        self.width = width
        self.height = height
        let indices: [String: Int] = Dictionary(uniqueKeysWithValues: cells.indices.compactMap { i in
            cells[i].isEmpty ? nil : (cells[i], i)
        })
        positions = indices

        // Each name has an edited picture of the complete expression. Keep
        // the overview legible if a later library rearranges the grid.
        let favorites = [
            "米饭", "地铁", "双木林", "面包", "朋友", "听见", "海边", "音乐",
            "毛笔", "你好", "银行", "照片", "登机口", "护照", "红包", "门关了",
            "无线网络", "开车时间", "手里", "请走楼梯", "我还没到", "安全检查", "肉串", "还书处"
        ]
        var selected = [Int]()
        func pin(_ word: String) {
            guard selected.count < Self.stopCount, let index = indices[word], let picture = pictures[word],
                  picture.glyphs.count <= 2, Self.fits(index, among: selected, width: width, height: height),
                  selected.allSatisfy({ pictures[cells[$0]]?.glyphs != picture.glyphs }) else { return }
            selected.append(index)
        }
        favorites.forEach(pin)
        // When new expressions move favorites too close together, fill the
        // remaining stops with other pictured words, shortest labels first.
        for index in indices.values.sorted(by: { (cells[$0].count, $0) < (cells[$1].count, $1) })
        where selected.count < Self.stopCount {
            pin(cells[index])
        }
        stops = selected.sorted().map { cells[$0] }

        // At street scale, prefer short labels and single drawings. Enforce
        // distance in grid units and a wider exclusion zone for exact repeats.
        var taken = Set<Int>()
        var uses = [[String]: [Int]]()
        func mark(_ index: Int, _ tokens: [String]) {
            uses[tokens, default: []].append(index)
            for dy in -2...2 {
                for dx in -2...2 where abs(dx) + abs(dy) <= 3 {
                    let x = index % width + dx, y = index / width + dy
                    if (0..<width).contains(x), (0..<height).contains(y) { taken.insert(y * width + x) }
                }
            }
        }
        for i in selected {
            if let picture = pictures[cells[i]] { mark(i, picture.glyphs) }
        }
        for length in 1...2 {
            for letters in 2...4 {
                for i in cells.indices where !taken.contains(i) && cells[i].count == letters {
                    guard let tokens = pictures[cells[i]]?.glyphs, tokens.count == length,
                          !(uses[tokens]?.contains { prior in
                              abs(prior % width - i % width) <= 6 && abs(prior / width - i / width) <= 8
                          } ?? false) else { continue }
                    selected.append(i)
                    mark(i, tokens)
                }
            }
        }
        markers = Set(selected.map { cells[$0] })
    }
}
