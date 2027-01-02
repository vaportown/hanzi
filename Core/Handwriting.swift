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

/// A small gap or junction can carry more information than the average
/// distance between two strokes. Only apply these checks to whole forms.
enum StrokeLandmark: String {
    case atBar = "己", aboveBar = "已", apart = "八", together = "入"
    case onTopBar = "午", throughTopBar = "牛"

    /// A tilted horizontal can start above or below its intersection.
    static func height(_ line: [CGPoint], at x: CGFloat) -> CGFloat? {
        for (a, b) in zip(line, line.dropFirst()) where a.x <= x && x <= b.x && b.x > a.x {
            return a.y + (b.y - a.y) * ((x - a.x) / (b.x - a.x))
        }
        return nil
    }

    struct Bars {
        let top, spacing: CGFloat
        static let highestTip: CGFloat = -0.016

        /// Leave the full start circle visible in the square's 18 pt margin,
        /// even on the 520 pt iPad pad. Allow some room above the threshold.
        var projectingTip: CGFloat? {
            let y = max(Self.highestTip, top - 0.75 * spacing)
            return top - y >= 0.36 * spacing ? y : nil
        }
    }

    static func bars(_ lines: [[CGPoint]], at x: CGFloat, scale: CGFloat) -> Bars? {
        guard lines.count >= 3, let upper = height(lines[1], at: x), let lower = height(lines[2], at: x),
              lower - upper > 0.05 * scale else { return nil }
        return Bars(top: upper, spacing: lower - upper)
    }

    static func moveStart(_ points: [CGPoint], to contact: CGPoint) -> [CGPoint] {
        guard let start = points.first else { return points }
        let path = Brush.resample(points, count: 25)
        guard path.count > 1 else { return points }
        return path.enumerated().map { i, p in
            let weight = 1 - CGFloat(i) / CGFloat(path.count - 1)
            return CGPoint(x: p.x + weight * (contact.x - start.x),
                           y: p.y + weight * (contact.y - start.y))
        }
    }

    /// Preview the same path we will offer to the learner. The start
    /// alone cannot tell us where a curved vertical will cross the bar.
    func verticalGuide(_ points: [CGPoint], over lines: [[CGPoint]], scale: CGFloat) -> [CGPoint]? {
        guard let start = points.first else { return nil }
        if let bars = Self.bars(lines, at: start.x, scale: scale) {
            guard let y = self == .onTopBar ? bars.top : bars.projectingTip, y >= Bars.highestTip else { return nil }
            if abs(y - start.y) < 0.32 * scale {
                return Self.moveStart(points, to: CGPoint(x: start.x, y: y))
            }
        }
        return start.y >= Bars.highestTip ? points : nil
    }

    /// Resample by distance so two-point flicks can meet partway along
    /// a line and dense Pencil traces cost the same after sampling.
    static func touch(_ a: [CGPoint], _ b: [CGPoint], radius: CGFloat) -> Bool {
        let second = Brush.resample(b, count: 65)
        return Brush.resample(a, count: 49).contains { p in
            second.contains { hypot(p.x - $0.x, p.y - $0.y) < radius }
        }
    }

    /// Find a point on the upper side of the descending stroke, excluding
    /// its tip. The check and the replacement arrow use the same junction.
    static func junction(on stroke: [CGPoint], near start: CGPoint) -> CGPoint? {
        let side = Brush.resample(stroke, count: 65).dropFirst(6).prefix(36)
        func distance(_ point: CGPoint) -> CGFloat { hypot(point.x - start.x, point.y - start.y) }
        return side.min(by: { distance($0) < distance($1) })
    }
}

/// All feedback refers to the reference stroke number. A stroke can have
/// the right shape but run backwards. Order is evaluated independently.
public enum StrokeFeedback: Equatable, Sendable {
    case matched, missing, backwards, short, long, position, shape
    case atBar, aboveBar, apart, together, onTopBar, throughTopBar, crossTopBar

    fileprivate var distinguishesForm: Bool {
        switch self {
        case .atBar, .aboveBar, .apart, .together, .onTopBar, .throughTopBar, .crossTopBar: return true
        default: return false
        }
    }
}

public struct Handwriting: Sendable, Equatable {
    public let drawn, expected: Int
    public let coverage, precision: Double
    /// Drawn stroke to reference stroke, at most once each.
    public let matches: [Int?]
    public private(set) var feedback: [StrokeFeedback]
    public private(set) var needsRoomAbove = false

    public func canRepair(_ index: Int) -> Bool {
        feedback.indices.contains(index) && feedback[index] != .matched && !(needsRoomAbove && index == 3)
    }

    /// An explicitly supplied counterpart, never a general OCR guess.
    public internal(set) var closerForm: String?
    /// From the normalized model square back to the learner’s original square.
    public internal(set) var modelToInk = CGAffineTransform.identity

    /// Read relationships in the writer's coordinates. Requiring a complete,
    /// ordered assignment prevents an extra mark from supplying a landmark.
    mutating func check(_ landmark: StrokeLandmark, in lines: [[CGPoint]], model: [[CGPoint]]) {
        let complete = drawn == expected && score >= 0.5 && !feedback.contains(.backwards)
            && matches == lines.indices.map(Optional.some)
        switch landmark {
        case .onTopBar, .throughTopBar:
            guard model.count == 4, lines.count >= 3, matches.prefix(3).elementsEqual([0, 1, 2]) else { return }
            let projected = model[3].map { $0.applying(modelToInk) }
            let guide = landmark.verticalGuide(projected, over: lines, scale: modelToInk.d)
            if complete, let tip = projected.first {
                checkVertical(landmark, in: lines, tip: tip, guide: guide)
            }
            // A missing or backwards stroke may also need a replacement.
            // Preserve that diagnosis and its contribution to the first grade.
            needsRoomAbove = feedback[3] != .matched && guide == nil
        case .atBar, .aboveBar:
            guard complete, lines.count == 3, let top = lines[0].first, let bar = lines[1].first,
                  let start = lines[2].first else { return }
            let height = bar.y - top.y
            guard height > 0.05 * modelToInk.d else { return }
            let rise = (bar.y - start.y) / height
            // The printed tip of 己 rises about a quarter of the way up.
            // Keep some room for pen wobble, with a shared boundary so a
            // single drawing cannot pass for both characters.
            if landmark == .atBar, !(-0.25..<0.375).contains(rise) { feedback[2] = .atBar }
            if landmark == .aboveBar, !(0.375...0.92).contains(rise) { feedback[2] = .aboveBar }
        case .apart, .together:
            guard complete, lines.count == 2, let start = lines[0].first, let left = lines[0].last,
                  let right = lines[1].last, right.x - left.x > 0.15 * modelToInk.a else { return }
            // In 八 both strokes stay apart all the way down. In 入 the
            // first stroke starts on the side of the second, below its tip.
            // Sample by distance so a two-point flick can cross another line.
            let radius = (right.x - left.x) * 0.06
            if landmark == .apart {
                if StrokeLandmark.touch(lines[0], lines[1], radius: radius) { feedback[0] = .apart }
            } else if let meeting = StrokeLandmark.junction(on: lines[1], near: start),
                      hypot(start.x - meeting.x, start.y - meeting.y) >= radius {
                feedback[0] = .together
            }
        }
    }

    private mutating func checkVertical(_ landmark: StrokeLandmark, in lines: [[CGPoint]],
                                        tip: CGPoint, guide: [CGPoint]?) {
        guard lines.count == 4, let start = lines[3].first else { return }
        let scale = modelToInk.d
        let bars = StrokeLandmark.bars(lines, at: start.x, scale: scale)
        let cow = landmark == .throughTopBar
        let advice: StrokeFeedback
        if let bars {
            // Allow a little overlap in 午. A projecting stroke must also
            // pass through the bar, even when the line bends after its tip.
            let rise = (bars.top - start.y) / bars.spacing
            if cow && rise < 0.35 { advice = .throughTopBar }
            else if !cow && !(-0.32..<0.35).contains(rise) { advice = .onTopBar }
            else if cow && !StrokeLandmark.touch(lines[3], lines[1], radius: 0.04 * scale) {
                advice = .crossTopBar
            } else { return }
        } else {
            advice = .position
        }

        // Replacing a correct vertical cannot fix a bar that falls short
        // of the guide. Point to the horizontal that needs to reach it.
        for i in [1, 2] where StrokeLandmark.height(lines[i], at: tip.x) == nil {
            feedback[i] = (lines[i].last?.x ?? tip.x) < tip.x ? .short : .position
            return
        }
        if cow, let guide, !StrokeLandmark.touch(guide, lines[1], radius: 0.04 * scale) {
            feedback[1] = .short
            return
        }
        if advice != .position || feedback[3] == .matched { feedback[3] = advice }
    }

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
        // Teach the distinction between characters before fine adjustments.
        missing.first ?? feedback.firstIndex(where: \.distinguishesForm)
            ?? feedback.firstIndex(where: { $0 != .matched }) ?? orderChange?.earlier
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
        if let landmark, guide != nil { result.check(landmark, in: ink, model: target) }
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
