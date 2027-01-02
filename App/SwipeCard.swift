import SwiftUI
import HanziKit

struct SwipeCard<Face: View>: View {
    let choices: CardSwipe?
    let stacked: Bool
    let perform: (CardSwipe.Action) -> Void
    @ViewBuilder var face: () -> Face
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var translation = CGFloat.zero
    @State private var ready: CardSwipe.Action?

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 19, style: .continuous)
        VStack(spacing: 0) {
            face()
            if let choices {
                HStack {
                    if let left = choices.left { Label(left.rawValue, systemImage: "arrow.left") }
                    Spacer()
                    HStack(spacing: 5) {
                        Text(choices.right.rawValue)
                        Image(systemName: "arrow.right")
                    }
                }
                .foregroundStyle(Color.secondaryInk)
                .font(.caption.weight(.medium))
                .padding(.horizontal, 16).padding(.bottom, 10)
                .accessibilityHidden(true)
            }
        }
        .background(Color.slip, in: shape)
        .overlay { shape.stroke(ready == nil ? Color.rule : tint, lineWidth: ready == nil ? 0.8 : 2.2) }
        .overlay {
            if let ready {
                Text(ready.rawValue).font(.headline.weight(.bold))
                    .foregroundStyle(Color.paper).padding(.horizontal, 18).padding(.vertical, 10)
                    .background(tint, in: Capsule())
                    .accessibilityHidden(true)
            }
        }
        .rotationEffect(.degrees(reduced ? 0 : translation / 32), anchor: .bottom)
        .offset(x: reduced ? 0 : translation * 0.64)
        .background {
            if stacked {
                ForEach([2, 1], id: \.self) { depth in
                    shape.fill(depth == 1 ? Color.slip : Color.wash)
                        .overlay { shape.stroke(Color.rule, lineWidth: 0.8) }
                        .padding(.horizontal, CGFloat(depth) * 8)
                        .offset(y: CGFloat(depth) * 5)
                        .accessibilityHidden(true)
                }
            }
        }
        .overlay {
            if let choices {
                HorizontalPan { offset, width, ended in
                    let action = choices.action(for: offset, width: width)
                    if ended {
                        withAnimation(reduced ? nil : .snappy(duration: 0.20)) {
                            ready = nil
                            translation = 0
                        }
                        if let action { perform(action) }
                    } else {
                        ready = action
                        translation = choices.left == nil && offset.width < 0 ? 0 : min(width, max(-width, offset.width))
                    }
                }
                .accessibilityHidden(true)
            }
        }
        .padding(.bottom, stacked ? 10 : 0)
        .tactile(.selection, trigger: ready) { _, value in value != nil }
    }

    private var tint: Color { ready == .again ? .vermilion : .jade }
}

/// Only the printed face handles pans. Reject vertical starts before
/// recognition so the scroll view can take them, and leave the edges to iOS.
private struct HorizontalPan: UIViewRepresentable {
    var drag: (CGSize, CGFloat, Bool) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(drag) }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.receive))
        pan.maximumNumberOfTouches = 1
        pan.delegate = context.coordinator
        view.addGestureRecognizer(pan)
        return view
    }

    func updateUIView(_ view: UIView, context: Context) { context.coordinator.drag = drag }

    @MainActor final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var drag: (CGSize, CGFloat, Bool) -> Void
        init(_ drag: @escaping (CGSize, CGFloat, Bool) -> Void) { self.drag = drag }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer, let window = pan.view?.window else { return false }
            let movement = pan.translation(in: window)
            let start = pan.location(in: window).x - movement.x
            return start > 30 && start < window.bounds.width - 30 && abs(movement.x) > abs(movement.y) * 1.8
        }

        @objc func receive(_ pan: UIPanGestureRecognizer) {
            let delta = pan.translation(in: pan.view?.window)
            let size = CGSize(width: delta.x, height: delta.y)
            let width = pan.view?.bounds.width ?? 0
            switch pan.state {
            case .began, .changed: drag(size, width, false)
            case .ended: drag(size, width, true)
            default: drag(.zero, width, true)
            }
        }
    }
}
