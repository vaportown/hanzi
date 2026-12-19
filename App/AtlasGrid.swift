import SwiftUI
import HanziKit

/// A two-dimensional grid with known cell coordinates. A word can be far
/// outside the rendered rows and columns when the user arrives here.
struct AtlasGrid<Tile: View>: UIViewRepresentable {
    let library: Library
    let center: String
    let magnified: Bool
    let locate: Int
    let mode: CueMode
    let saved: Set<String>
    let tile: (String, CGFloat) -> Tile

    private var layout: AtlasLayout.Metrics {
        .init(columns: library.width, rows: library.cells.count / library.width,
              width: magnified ? 116 : 80, height: magnified ? 100 : 74)
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> AtlasViewport {
        let view = AtlasViewport(frame: .zero, collectionViewLayout: AtlasLayout())
        view.contentInsetAdjustmentBehavior = .never
        view.backgroundColor = .clear
        view.clipsToBounds = true
        view.allowsSelection = false
        // Offscreen prefetched configurations would keep the old hints or
        // selection after switching modes. Only visible cells are reconfigured.
        view.isPrefetchingEnabled = false
        view.showsHorizontalScrollIndicator = false
        view.showsVerticalScrollIndicator = false
        view.register(UICollectionViewCell.self, forCellWithReuseIdentifier: "word")
        view.dataSource = context.coordinator
        return view
    }

    func updateUIView(_ view: AtlasViewport, context: Context) {
        let old = context.coordinator.grid
        let rebuild = view.grid.metrics != layout || old.library.edition != library.edition
        let move = rebuild || old.center != center || old.locate != locate
        context.coordinator.grid = self
        if move {
            view.pending = library.landmarks.index(of: center)
            view.setNeedsLayout()
        }
        if rebuild {
            view.grid.metrics = layout
            view.grid.invalidateLayout()
            view.reloadData()
        } else if old.center != center || old.mode != mode || old.saved != saved {
            view.reconfigureItems(at: view.indexPathsForVisibleItems)
        }
    }

    @MainActor final class Coordinator: NSObject, UICollectionViewDataSource {
        var grid: AtlasGrid
        init(_ grid: AtlasGrid) { self.grid = grid }

        func collectionView(_ view: UICollectionView, numberOfItemsInSection section: Int) -> Int {
            grid.library.cells.count
        }

        func collectionView(_ view: UICollectionView, cellForItemAt path: IndexPath) -> UICollectionViewCell {
            let cell = view.dequeueReusableCell(withReuseIdentifier: "word", for: path)
            let key = grid.library.cells[path.item]
            if key.isEmpty {
                cell.contentConfiguration = nil
            } else {
                let tile = grid.tile(key, grid.layout.height)
                cell.contentConfiguration = UIHostingConfiguration { tile }.margins(.all, 0)
            }
            return cell
        }
    }
}

final class AtlasViewport: UICollectionView {
    var grid: AtlasLayout { collectionViewLayout as! AtlasLayout }
    var pending: Int?

    override func layoutSubviews() {
        super.layoutSubviews()
        guard let index = pending, bounds.width > 0, bounds.height > 0, contentSize.width > 0 else { return }
        pending = nil
        let target = grid.frame(for: index)
        let x = min(target.midX - bounds.width / 2, contentSize.width - bounds.width)
        let y = min(target.midY - bounds.height / 2, contentSize.height - bounds.height)
        setContentOffset(CGPoint(x: max(0, x), y: max(0, y)), animated: false)
    }
}

/// Lay out only the visible rectangle. Empty squares still take up space.
final class AtlasLayout: UICollectionViewLayout {
    struct Metrics: Equatable {
        let columns, rows: Int
        let width, height: CGFloat
    }

    var metrics = Metrics(columns: 1, rows: 0, width: 80, height: 74)
    private let gap: CGFloat = 4
    private let inset: CGFloat = 8
    private var stepX: CGFloat { metrics.width + gap }
    private var stepY: CGFloat { metrics.height + gap }

    override var collectionViewContentSize: CGSize {
        CGSize(width: CGFloat(metrics.columns) * stepX - gap + 2 * inset,
               height: CGFloat(metrics.rows) * stepY - gap + 2 * inset)
    }

    func frame(for index: Int) -> CGRect {
        CGRect(x: CGFloat(index % metrics.columns) * stepX + inset,
               y: CGFloat(index / metrics.columns) * stepY + inset,
               width: metrics.width, height: metrics.height)
    }

    override func layoutAttributesForItem(at indexPath: IndexPath) -> UICollectionViewLayoutAttributes? {
        guard indexPath.item < metrics.rows * metrics.columns else { return nil }
        let result = UICollectionViewLayoutAttributes(forCellWith: indexPath)
        result.frame = frame(for: indexPath.item)
        return result
    }

    override func layoutAttributesForElements(in rect: CGRect) -> [UICollectionViewLayoutAttributes]? {
        let rect = rect.intersection(CGRect(origin: .zero, size: collectionViewContentSize))
        guard !rect.isEmpty, metrics.rows > 0 else { return [] }
        let left = max(0, Int((rect.minX - inset) / stepX))
        let top = max(0, Int((rect.minY - inset) / stepY))
        let right = min(metrics.columns, Int((rect.maxX - inset) / stepX) + 1)
        let bottom = min(metrics.rows, Int((rect.maxY - inset) / stepY) + 1)
        var result = [UICollectionViewLayoutAttributes]()
        for row in top..<bottom {
            for column in left..<right {
                let index = IndexPath(item: row * metrics.columns + column, section: 0)
                if let attributes = layoutAttributesForItem(at: index) { result.append(attributes) }
            }
        }
        return result
    }
}
