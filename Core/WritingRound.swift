import CoreGraphics
import Foundation

/// Transient ink for one writing card. Only the rating enters the journal.
public struct WritingRound: Equatable, Sendable {
    public enum Hint: Int, CaseIterable, Sendable {
        case hidden, count, start, stroke, outline
    }

    public private(set) var hint: Hint = .hidden
    public private(set) var first: Handwriting?
    public private(set) var result: Handwriting?
    public private(set) var assisted = false
    public private(set) var practiceOnly = false
    public var lines = [[CGPoint]]()
    public private(set) var repair: Int?
    public private(set) var guideTransform = CGAffineTransform.identity
    private var insertion = 0
    private var retained = 0

    public init() {}

    public var canCheck: Bool {
        if repair != nil && lines.count != retained + 1 { return false }
        // A short bar on a small character can be shorter than the pad’s
        // usual tap threshold. Measure it at the scale of the repair guide.
        let minimum = 0.035 * min(1, abs(guideTransform.a), abs(guideTransform.d))
        return lines.dropFirst(protectedPrefix).contains { line in
            guard let start = line.first else { return false }
            return line.contains { hypot($0.x - start.x, $0.y - start.y) > minimum }
        }
    }

    /// Keep the pad open if a newer grade, a changed saved list, or the
    /// daily limit removes this turn while the learner is drawing.
    public var inProgress: Bool { !lines.isEmpty || first != nil || assisted }
    public mutating func continueAsPractice() { practiceOnly = true }

    public var suggestion: Recall? { practiceOnly ? nil : assisted ? .again : first?.suggestion }

    public func permits(_ rating: Recall) -> Bool {
        !practiceOnly && result != nil && (!assisted || rating == .again)
    }

    public mutating func requestHint(directed: Bool) {
        guard result == nil, let next = Hint(rawValue: hint.rawValue + 1) else { return }
        hint = !directed && next == .start ? .outline : next
        if first == nil { assisted = true }
    }

    public mutating func hideGuide() { hint = .hidden }

    /// Return to a blank grid without turning a helped answer into a success.
    public mutating func restart() {
        guard first != nil || assisted else { return }
        result = nil
        hint = .hidden
        repair = nil
        guideTransform = .identity
        lines = []
    }

    public mutating func check(_ brush: Brush, contrasting other: (glyph: String, brush: Brush)? = nil) {
        guard result == nil, canCheck else { return }
        // A targeted repair goes into its original slot. Only the first,
        // uninterrupted attempt is evidence of order for the review.
        if repair != nil {
            let replacement = lines.removeLast()
            lines.insert(replacement, at: min(insertion, lines.count))
            repair = nil
            guideTransform = .identity
        }
        let comparison = brush.compare(lines, in: WritingGrid.square, contrasting: other)
        if first == nil { first = comparison }
        result = comparison
    }

    /// Keep the rest of the learner's ink. A pure order mistake needs
    /// another attempt from the beginning, not a replacement stroke.
    public var repairable: Int? {
        guard let result, let target = result.focus, result.feedback[target] != .matched,
              result.matches.count == lines.count else { return nil }
        return target
    }

    public mutating func fixStroke(_ focus: Int? = nil, directed: Bool = true) {
        guard let result, let target = focus ?? repairable,
              result.matches.count == lines.count, result.feedback.indices.contains(target),
              result.feedback[target] != .matched else { return }
        let original = result.matches.firstIndex(of: target)
        guard lines.count < 64 || original != nil else { return }
        insertion = original ?? result.matches.firstIndex { ($0 ?? -1) > target } ?? lines.count
        if let original { lines.remove(at: original) }
        repair = target
        retained = lines.count
        guideTransform = result.modelToInk
        hint = directed ? .stroke : .outline
        self.result = nil
    }

    /// Only offer to remove a pen stroke with no match. The first
    /// comparison remains the basis for a rating, including after a retry.
    public mutating func removeExtra(_ index: Int, comparing brush: Brush,
                                     contrasting other: (glyph: String, brush: Brush)? = nil) {
        guard let result, result.matches.count == lines.count, lines.count > 1,
              result.extra.contains(index) else { return }
        lines.remove(at: index)
        self.result = brush.compare(lines, in: WritingGrid.square, contrasting: other)
    }

    public var repairComplete: Bool { repair != nil && lines.count > retained }
    public var protectedPrefix: Int { repair == nil ? 0 : retained }

    public func nextStroke(_ brush: Brush) -> Int? {
        guard hint.rawValue >= Hint.start.rawValue else { return nil }
        if let repair { return repair }
        if lines.isEmpty { return brush.paths.indices.first }
        return brush.compare(lines, in: WritingGrid.square).missing.first
    }

    public func guidePath(_ brush: Brush) -> (index: Int, points: [CGPoint])? {
        guard let index = nextStroke(brush), let guides = brush.guide(in: WritingGrid.square),
              guides.indices.contains(index) else { return nil }
        let points = guides[index].map { $0.applying(guideTransform) }
        guard repair == index, let landmark = brush.landmark, retained <= lines.count else {
            return (index, points)
        }
        return (index, placingStart(of: points, for: landmark))
    }

    /// A replacement must meet the learner’s retained ink. A scaled copy
    /// of the printed stroke can otherwise teach the same gap twice.
    private func placingStart(of points: [CGPoint], for landmark: StrokeLandmark) -> [CGPoint] {
        guard let start = points.first else { return points }
        func movingStart(to contact: CGPoint) -> [CGPoint] {
            // Taper towards the original end.
            let path = Brush.resample(points, count: 25)
            guard path.count > 1 else { return points }
            return path.enumerated().map { i, p in
                let weight = 1 - CGFloat(i) / CGFloat(path.count - 1)
                return CGPoint(x: p.x + weight * (contact.x - start.x),
                               y: p.y + weight * (contact.y - start.y))
            }
        }
        switch landmark {
        case .together where repair == 0 && insertion == 0 && retained == 1:
            guard let contact = StrokeLandmark.junction(on: lines[0], near: start),
                  hypot(contact.x - start.x, contact.y - start.y) < 0.18 * guideTransform.a else { return points }
            return movingStart(to: contact)
        case .onTopBar, .throughTopBar:
            guard repair == 3, insertion == 3, retained == 3,
                  let bars = StrokeLandmark.bars(lines, at: start.x) else { return points }
            let y = landmark == .onTopBar ? bars.top : max(0, bars.top - 0.75 * bars.spacing)
            guard abs(y - start.y) < 0.32 * guideTransform.d else { return points }
            return movingStart(to: CGPoint(x: start.x, y: y))
        case .atBar, .aboveBar:
            guard repair == 2, insertion == 2, retained == 2,
                  let top = lines[0].first, let bar = lines[1].first, top.y < bar.y else { return points }
            let y = landmark == .atBar ? bar.y : (top.y + bar.y) / 2
            guard abs(bar.x - start.x) < 0.2 * guideTransform.a,
                  abs(y - start.y) < 0.24 * guideTransform.d else { return points }
            // Replace the printed tip, keeping the turn and hook below it.
            let tail = points.drop(while: { $0.y < y + 0.04 * guideTransform.d })
            guard tail.count > 2 else { return points }
            return [CGPoint(x: bar.x, y: y)] + tail
        default: return points
        }
    }
}

extension Library {
    public func alternateModel(for key: String, printed: String) -> (glyph: String, brush: Brush)? {
        guard supportsForms, key.count == 1 else { return nil }
        let traditional = Scripts.traditional(key)
        guard key != traditional, printed == key || printed == traditional else { return nil }
        let other = printed == key ? traditional : key
        guard let brush = writingModel(other) else { return nil }
        return (other, brush)
    }
}
