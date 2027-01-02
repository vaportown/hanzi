import CoreGraphics

/// A swipe belongs to a card face. A writing pad and a practice-only
/// answer never participate, even if they happen to be on top of the deck.
public struct CardSwipe: Equatable, Sendable {
    public enum Action: String, Equatable, Sendable {
        case later = "Later", reveal = "Reveal", again = "Again", good = "Good"
    }

    public let left: Action?
    public let right: Action

    public init?(skill: Skill, answered: Bool, canGrade: Bool, canMove: Bool) {
        guard !skill.isWriting, !answered || canGrade else { return nil }
        left = answered ? .again : (canMove ? .later : nil)
        right = answered ? .good : .reveal
    }

    /// Use distance at lift, never predicted velocity. Returning toward
    /// the middle before releasing cancels even a fast swipe.
    public func action(for offset: CGSize, width: CGFloat) -> Action? {
        guard width.isFinite, width > 0, offset.width.isFinite, offset.height.isFinite,
              abs(offset.width) >= min(150, max(78, width * 0.33)),
              abs(offset.width) > 1.8 * abs(offset.height) else { return nil }
        return offset.width < 0 ? left : right
    }
}
