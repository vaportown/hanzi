import SwiftUI
import HanziKit

struct PenGuide: Equatable {
    let index: Int
    let line: [CGPoint]
    let startOnly: Bool

    init?(_ brush: Brush, index: Int?, startOnly: Bool = false) {
        guard let index, let lines = brush.guide(in: WritingGrid.square), lines.indices.contains(index),
              lines[index].count > 1 else { return nil }
        self.index = index
        line = lines[index]
        self.startOnly = startOnly
    }

    init?(path: (index: Int, points: [CGPoint])?, startOnly: Bool) {
        guard let path, path.points.count > 1 else { return nil }
        self.index = path.index
        line = path.points
        self.startOnly = startOnly
    }

    var description: String {
        let a = region(line[0])
        let b = region(line[line.count - 1])
        if startOnly { return "Stroke \(index + 1) starts \(a)." }
        if a == b, let end = line.last {
            let dx = end.x - line[0].x, dy = end.y - line[0].y
            let horizontal = dx < 0 ? "left" : "right"
            let vertical = dy < 0 ? "up" : "down"
            let direction = abs(dy) < abs(dx) * 0.35 ? horizontal :
                abs(dx) < abs(dy) * 0.35 ? vertical : vertical + " and " + horizontal
            if hypot(dx, dy) > 0.005 { return "Stroke \(index + 1) starts \(a). Move \(direction)." }
            return "Stroke \(index + 1) starts \(a)."
        }
        return "Stroke \(index + 1) starts \(a) and ends \(b)."
    }

    private func region(_ p: CGPoint) -> String {
        let column = p.x < 0.34 ? 0 : p.x > 0.66 ? 2 : 1
        let row = p.y < 0.34 ? 0 : p.y > 0.66 ? 2 : 1
        return [
            ["at the top left", "near the top", "at the top right"],
            ["on the left", "near the center", "on the right"],
            ["at the bottom left", "near the bottom", "at the bottom right"]
        ][row][column]
    }
}

/// The open circle marks the start. The arrow remains after playback,
/// including when Reduce Motion skips the animation.
struct StrokeGuideView: View {
    let guide: PenGuide
    let inset: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var progress: CGFloat = 0

    var body: some View {
        GeometryReader { area in
            if let grid = WritingGrid(size: area.size, inset: inset) {
                let points = guide.line.map { $0.applying(grid.toScreen) }
                let width = min(6, max(3, area.size.width * 0.018))
                if !guide.startOnly {
                    Path { path in path.addLines(points) }
                        .trim(from: 0, to: reduced ? 1 : progress)
                        .stroke(Color.vermilion, style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
                    arrow(points, width: width)
                        .stroke(Color.vermilion, style: StrokeStyle(lineWidth: width * 0.8, lineCap: .round, lineJoin: .round))
                        .opacity(reduced || progress == 1 ? 1 : 0)
                }
                Circle().fill(Color.slip)
                    .overlay { Circle().stroke(Color.vermilion, lineWidth: width * 0.68) }
                    .frame(width: 2.5 * width, height: 2.5 * width).position(points[0])
            }
        }
        .onChange(of: guide, initial: true) {
            progress = 0
            if !reduced, !guide.startOnly {
                withAnimation(.easeInOut(duration: 0.9)) { progress = 1 }
            }
        }
        .accessibilityHidden(true).allowsHitTesting(false)
    }

    private func arrow(_ points: [CGPoint], width: CGFloat) -> Path {
        let b = points[points.count - 1]
        let a = points.dropLast().reversed().first { hypot($0.x - b.x, $0.y - b.y) > 2 * width } ?? points[0]
        let angle = atan2(b.y - a.y, b.x - a.x)
        var path = Path()
        for delta in [-0.58, 0.58] as [CGFloat] {
            path.move(to: b)
            path.addLine(to: CGPoint(x: b.x - width * 2.1 * cos(angle + delta),
                                     y: b.y - width * 2.1 * sin(angle + delta)))
        }
        return path
    }
}
