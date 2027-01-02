import SwiftUI
import UIKit
import HanziKit

/// The guide, current stroke, and finished ink all use the same square.
struct WritingPad: View {
    @Binding var lines: [[CGPoint]]
    var ghost: Brush?
    var placement = CGAffineTransform.identity
    var guide: PenGuide?
    var side: CGFloat = 360
    var retained = 0
    var locked = false

    private var full: Bool { lines.count >= 64 }

    var body: some View {
        VStack(spacing: 3) {
            ZStack {
                Canvas { context, size in
                    PracticeGrid.draw(in: &context, size: size)
                    guard let grid = WritingGrid(size: size), let ghost else { return }
                    let map = ghost.transform(in: WritingGrid.square).concatenating(placement).concatenating(grid.toScreen)
                    for path in ghost.paths {
                        context.fill(Path(path).applying(map), with: .color(.jade.opacity(0.18)))
                    }
                }
                if let guide { StrokeGuideView(guide: guide, inset: 18) }
                Canvas { context, size in
                    guard let grid = WritingGrid(size: size) else { return }
                    for (index, line) in lines.enumerated() {
                        Self.stroke(line, on: grid, in: &context, width: max(4, size.width * 0.033),
                                    color: index < retained ? .ink.opacity(0.58) : .ink)
                    }
                }
                if !locked && !full {
                    InkInput { stroke in
                        guard !locked, !full, !stroke.isEmpty else { return }
                        lines.append(stroke)
                    }
                }
            }
            .aspectRatio(1, contentMode: .fit)
            .frame(maxWidth: side)
            .background(Color.slip)
            .clipShape(RoundedRectangle(cornerRadius: 15))
            .overlay { RoundedRectangle(cornerRadius: 15).stroke(Color.rule, lineWidth: 1) }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Writing area")
            .accessibilityValue(counter)
            .accessibilityHint(locked ? "Check your correction or undo it." : "Draw one stroke at a time.")
            .accessibilityAddTraits(.allowsDirectInteraction)
            .accessibilityIdentifier("card.pad")
            HStack(spacing: 10) {
                Tool("arrow.uturn.backward", "Undo last stroke", "card.undo", action: undo)
                    .disabled(lines.count <= retained).walk("card.undo", undo)
                Text(counter).font(.subheadline.monospacedDigit())
                    .foregroundStyle(Color.secondaryInk)
                    .fixedSize(horizontal: false, vertical: true)
                Tool("trash", retained > 0 ? "Clear correction" : "Clear drawing", "card.clear", action: clear)
                    .disabled(lines.count <= retained).walk("card.clear", clear)
            }
            .foregroundStyle(Color.jade)
            .frame(maxWidth: 390)
            .tactile(.selection, trigger: lines.count) { old, new in new < old }
        }
        .frame(maxWidth: .infinity)
        #if DEBUG && targetEnvironment(simulator)
        .onChange(of: lines.count, initial: true) { _, count in Walk.strokes = count }
        #endif
    }

    private var counter: String {
        if full { return "64 strokes · undo to continue" }
        return "\(lines.count) \(lines.count == 1 ? "stroke" : "strokes")"
    }

    private func undo() { if lines.count > retained { _ = lines.popLast() } }
    private func clear() { lines = Array(lines.prefix(retained)) }

    static func stroke(_ line: [CGPoint], on grid: WritingGrid, in context: inout GraphicsContext, width: CGFloat, color: Color = .ink) {
        guard let first = line.first?.applying(grid.toScreen) else { return }
        if line.count == 1 {
            context.fill(Path(ellipseIn: CGRect(x: first.x - width / 2, y: first.y - width / 2, width: width, height: width)),
                         with: .color(color))
            return
        }
        var path = Path()
        path.move(to: first)
        for p in line.dropFirst() { path.addLine(to: p.applying(grid.toScreen)) }
        context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
    }
}

enum PracticeGrid {
    static func draw(in context: inout GraphicsContext, size: CGSize) {
        let rect = CGRect(origin: .zero, size: size).insetBy(dx: 6, dy: 6)
        var rules = Path()
        for (a, b) in [(CGPoint(x: rect.midX, y: rect.minY), CGPoint(x: rect.midX, y: rect.maxY)),
                       (CGPoint(x: rect.minX, y: rect.midY), CGPoint(x: rect.maxX, y: rect.midY)),
                       (CGPoint(x: rect.minX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.maxY)),
                       (CGPoint(x: rect.minX, y: rect.maxY), CGPoint(x: rect.maxX, y: rect.minY))] {
            rules.move(to: a)
            rules.addLine(to: b)
        }
        context.stroke(rules, with: .color(.rule.opacity(0.9)), style: StrokeStyle(lineWidth: 0.7, dash: [3, 4]))
    }
}

/// Capture the drawing before a vertical move can scroll the page. Render
/// coalesced finger or Pencil samples directly and publish one line at lift.
private struct InkInput: UIViewRepresentable {
    let finish: ([CGPoint]) -> Void

    func makeUIView(context: Context) -> InkView { InkView() }
    func updateUIView(_ view: InkView, context: Context) { view.finish = finish }

    final class InkView: UIView {
        var finish: (([CGPoint]) -> Void)?
        private let live = CAShapeLayer()
        private let pen = Pen()
        private var canvas = CGSize.zero
        private var path = CGMutablePath()
        private var points = [CGPoint]()

        init() {
            super.init(frame: .zero)
            live.fillColor = nil
            live.lineCap = .round
            live.lineJoin = .round
            layer.addSublayer(live)
            pen.addTarget(self, action: #selector(receive))
            addGestureRecognizer(pen)
        }

        required init?(coder: NSCoder) { nil }

        @objc private func receive() {
            switch pen.state {
            case .began:
                canvas = bounds.size
                live.strokeColor = UIColor(Color.ink).resolvedColor(with: traitCollection).cgColor
                live.lineWidth = max(4, bounds.width * 0.033)
                path = CGMutablePath()
                points.removeAll(keepingCapacity: true)
                sample()
            case .changed:
                sample()
            case .ended:
                sample()
                if bounds.size == canvas { finish?(points) }
                clear()
            default: clear()
            }
        }

        private func sample() {
            guard let grid = WritingGrid(size: canvas) else { return }
            for point in pen.batch where points.count < 4096 {
                let value = point.applying(grid.toGrid)
                if let last = points.last, hypot(last.x - value.x, last.y - value.y) < 0.002 { continue }
                if points.isEmpty { path.move(to: point) }
                path.addLine(to: point)
                points.append(value)
            }
            live.path = path
        }

        private func clear() {
            live.path = nil
            points = []
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window == nil { clear() }
        }
    }

    private final class Pen: UIGestureRecognizer {
        var batch = [CGPoint]()
        private weak var tracked: UITouch?

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
            guard tracked == nil, let touch = touches.first else { return }
            tracked = touch
            batch = [touch.location(in: view)]
            state = .began
        }

        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
            guard let tracked, touches.contains(tracked) else { return }
            batch = (event.coalescedTouches(for: tracked) ?? [tracked]).map { $0.location(in: view) }
            state = .changed
        }

        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
            guard let tracked, touches.contains(tracked) else { return }
            batch = [tracked.location(in: view)]
            state = .ended
        }

        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { state = .cancelled }
        override func reset() {
            super.reset()
            tracked = nil
            batch = []
        }
    }
}
