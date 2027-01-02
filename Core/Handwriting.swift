import CoreGraphics
import Foundation

/// Store ink in one square even if the writing window changes size between
/// strokes. Points outside the guide are preserved for the comparison.
public struct WritingGrid: Sendable {
    public static let square = CGRect(x: 0, y: 0, width: 1, height: 1)
    public let toScreen: CGAffineTransform
    public let toGrid: CGAffineTransform

    public init?(size: CGSize, inset: CGFloat = 18) {
        let side = min(size.width, size.height) - 2 * inset
        guard size.width.isFinite, size.height.isFinite, inset >= 0, side >= 1 else { return nil }
        toScreen = CGAffineTransform(a: side, b: 0, c: 0, d: side,
                                     tx: (size.width - side) / 2, ty: (size.height - side) / 2)
        toGrid = toScreen.inverted()
    }
}

/// All feedback refers to the reference stroke number. A stroke can have
/// the right shape but run backwards. Order is evaluated independently.
public enum StrokeFeedback: Equatable, Sendable {
    case matched, missing, backwards, short, long, position, shape
}

public struct Handwriting: Sendable, Equatable {
    public let drawn, expected: Int
    public let coverage, precision: Double
    /// Drawn stroke to reference stroke, at most once each.
    public let matches: [Int?]
    public let feedback: [StrokeFeedback]
    /// An explicitly supplied counterpart, never a general OCR guess.
    public internal(set) var closerForm: String?
    /// From the normalized model square back to the learner’s original square.
    public internal(set) var modelToInk = CGAffineTransform.identity

    public var score: Double {
        coverage + precision == 0 ? 0 : 2 * coverage * precision / (coverage + precision)
    }

    public var missing: [Int] { feedback.indices.filter { feedback[$0] == .missing } }
    public var extra: [Int] { matches.indices.filter { matches[$0] == nil } }

    public var outOfOrder: Int {
        let known = matches.compactMap { $0 }
        return zip(known, known.dropFirst()).filter { $0 > $1 }.count
    }

    public var orderChange: (earlier: Int, later: Int)? {
        let known = matches.compactMap { $0 }
        guard let pair = zip(known, known.dropFirst()).first(where: { $0 > $1 }) else { return nil }
        return (pair.1, pair.0)
    }

    /// Preserve the part's own membership. A frame may finish after its contents.
    public func found(in part: Part) -> Int {
        part.strokes.filter { feedback.indices.contains($0) && feedback[$0] != .missing }.count
    }

    public var focus: Int? {
        missing.first ?? feedback.firstIndex(where: { $0 != .matched }) ?? orderChange?.earlier
    }

    /// A starting point for the learner's own rating, never applied for them.
    public var suggestion: Recall {
        if closerForm == nil && score >= 0.67 && drawn == expected && focus == nil { return .good }
        if score >= 0.58 && missing.count <= 1 && extra.count <= 1 { return .hard }
        return .again
    }
}

extension Brush {
    public func compare(_ strokes: [[CGPoint]], in rect: CGRect,
                        contrasting other: (glyph: String, brush: Brush)? = nil) -> Handwriting {
        let drawn = strokes.filter { !$0.isEmpty }
        guard !drawn.isEmpty, drawn.count <= 64, paths.count <= 64,
              rect.width > 0, rect.height > 0, rect.width.isFinite, rect.height.isFinite,
              rect.midX.isFinite, rect.midY.isFinite else { return emptyMatch(drawn.count) }
        let square = WritingGrid.square
        let map = transform(in: rect).inverted().concatenating(transform(in: square))
        let ink = drawn.map { $0.map { $0.applying(map) } }
        guard ink.joined().allSatisfy({ abs($0.x) < 8 && abs($0.y) < 8 }) else {
            return emptyMatch(drawn.count)
        }
        let guide = guide(in: square)
        let target = guide ?? approximateSketch(in: square)
        guard !target.contains(where: \.isEmpty) else { return emptyMatch(drawn.count) }
        var result = StrokeMatcher.compare(ink, to: target, directed: guide != nil)
        // A beginner may write 饭 when prompted for 飯. Only name the
        // counterpart when a complete, ordered drawing favors it by a margin.
        if let other, other.brush.paths.count == drawn.count, result.score < 0.94 {
            let paired = other.brush.compare(drawn, in: rect)
            if paired.suggestion == .good, paired.score >= 0.72, paired.score > result.score + 0.06 {
                result.closerForm = other.glyph
            }
        }
        return result
    }

    private func emptyMatch(_ count: Int) -> Handwriting {
        Handwriting(drawn: count, expected: paths.count, coverage: 0, precision: 0,
                    matches: Array(repeating: nil, count: count),
                    feedback: Array(repeating: .missing, count: paths.count))
    }

    public func sketch(in rect: CGRect) -> [[CGPoint]] {
        guide(in: rect) ?? approximateSketch(in: rect)
    }

    /// For an edition without matching guides, approximate centerlines
    /// from its actual shapes. Never infer a direction from this fallback.
    private func approximateSketch(in rect: CGRect) -> [[CGPoint]] {
        let t = transform(in: rect)
        return paths.map { path in
            let b = path.boundingBoxOfPath
            let wide = b.width >= b.height
            var line = [CGPoint]()
            for k in 1...11 {
                let f = CGFloat(k) / 12
                var inside = [CGFloat]()
                for j in 0...60 {
                    let g = CGFloat(j) / 60
                    let p = wide ? CGPoint(x: b.minX + b.width * f, y: b.minY + b.height * g)
                        : CGPoint(x: b.minX + b.width * g, y: b.minY + b.height * f)
                    if path.contains(p) { inside.append(wide ? p.y : p.x) }
                }
                guard !inside.isEmpty else { continue }
                let mid = inside.reduce(0, +) / CGFloat(inside.count)
                line.append(wide ? CGPoint(x: b.minX + b.width * f, y: mid) : CGPoint(x: mid, y: b.minY + b.height * f))
            }
            return line.map { $0.applying(t) }
        }
    }

    static func resample(_ line: [CGPoint], count: Int) -> [CGPoint] {
        guard line.count > 1 else { return line }
        var lengths = [CGFloat(0)]
        for (a, b) in zip(line, line.dropFirst()) { lengths.append(lengths.last! + hypot(b.x - a.x, b.y - a.y)) }
        let total = lengths.last!
        guard total > 0 else { return [line[0]] }
        var result = [CGPoint]()
        var j = 0
        for k in 0..<count {
            let d = total * CGFloat(k) / CGFloat(count - 1)
            while j < lengths.count - 2 && lengths[j + 1] < d { j += 1 }
            let span = lengths[j + 1] - lengths[j]
            let t = span == 0 ? 0 : (d - lengths[j]) / span
            let a = line[j], b = line[j + 1]
            result.append(CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t))
        }
        return result
    }
}
