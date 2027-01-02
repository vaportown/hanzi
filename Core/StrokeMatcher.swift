import CoreGraphics
import Foundation

/// Compare to the requested form, keeping its orientation and stroke identities.
/// Distances are fractions of the practice square, independent of screen size.
enum StrokeMatcher {
    private struct Line {
        let samples: [CGPoint]
        let center: CGPoint
        let length: CGFloat

        init(_ points: [CGPoint]) {
            let sampled = Brush.resample(points, count: 16)
            samples = sampled.count == 1 ? Array(repeating: sampled[0], count: 16) : sampled
            var x = CGFloat.zero, y = CGFloat.zero, l = CGFloat.zero
            for (i, point) in samples.enumerated() {
                x += point.x
                y += point.y
                if i > 0 { l += Self.distance(samples[i - 1], point) }
            }
            center = CGPoint(x: x / 16, y: y / 16)
            length = l
        }

        private static func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat {
            hypot(b.x - a.x, b.y - a.y)
        }

        /// Two overlaid pen paths can be separately assigned to adjacent
        /// horizontals. Compare their actual spacing to the model spacing
        /// without penalizing a pair shifted together by the same amount.
        func separation(from other: Line) -> CGFloat {
            var forward = CGFloat.zero, reverse = CGFloat.zero
            for i in samples.indices {
                forward += Self.distance(samples[i], other.samples[i])
                reverse += Self.distance(samples[i], other.samples[15 - i])
            }
            return min(forward, reverse) / 16
        }

        func fit(_ given: Line, directed: Bool) -> Fit {
            let offset = Self.distance(center, given.center)
            guard offset < 0.24 else { return .reject }
            let ratio = given.length / max(0.001, length)
            let dot = length < 0.16 && given.length < 0.04
            guard dot || (ratio >= 0.28 && ratio < 2.6) else { return .reject }
            // Equal arc lengths give the same weight to a quick flick and
            // a slowly written line. Compare both directions about the center.
            var forward = CGFloat.zero, reverse = CGFloat.zero, peak = CGFloat.zero
            // The model follows the center of a thick printed stroke. A pen
            // may reach farther at either end. Remove a small length difference
            // from the shape comparison and evaluate length separately below.
            let scale = min(1.2, max(1 / 1.2, length / max(given.length, 0.001)))
            for i in samples.indices {
                let aligned = CGPoint(x: center.x + (given.samples[i].x - given.center.x) * scale,
                                      y: center.y + (given.samples[i].y - given.center.y) * scale)
                let error = Self.distance(samples[i], aligned)
                forward += error
                peak = max(peak, error)
                reverse += Self.distance(samples[15 - i], aligned)
            }
            let residual = min(forward, reverse) / 16
            let span = max(0.16, min(0.55, length))
            let shape = residual / span
            let wrongWay = directed && reverse + 0.24 < forward && given.length > 0.055
            let lengthError = abs(length - given.length)
            let cost = offset * 0.74 + residual * 0.80 + shape * 0.23 + lengthError * 0.14
            let feedback: StrokeFeedback
            if wrongWay { feedback = .backwards }
            else if !dot && ratio < 0.65 && lengthError > 0.11 { feedback = .short }
            else if ratio > 1.52 && lengthError > 0.11 { feedback = .long }
            // A short hook can change the character, as in 干 and 于.
            else if shape > 0.16 || (forward <= reverse && peak > 0.155) { feedback = .shape }
            else if offset > 0.12 { feedback = .position }
            else { feedback = .matched }
            return Fit(cost: cost, feedback: feedback)
        }
    }

    private struct Fit {
        let cost: CGFloat
        let feedback: StrokeFeedback
        static let reject = Fit(cost: 1, feedback: .missing)
        // Reserve "missing" for strokes with no plausible match. A close
        // stroke can still need a correction and prevent a Good suggestion.
        static let unmatched: CGFloat = 0.215
    }

    static func compare(_ ink: [[CGPoint]], to target: [[CGPoint]], directed: Bool) -> Handwriting {
        let model = target.map(Line.init)
        var best = measure(ink.map(Line.init), against: model, directed: directed)
        if best.score > 0.995 { return best }
        // Keep the unfitted trial. Expanding three correct water strokes
        // to fill all of 清 would move them into the right-hand component.
        let box = extent(ink), goal = extent(target)
        let span = max(box.width, box.height)
        guard span > 0.08, max(goal.width, goal.height) > 0 else { return best }
        // A short final stroke can shrink a small drawing's overall extent.
        // For a full set of at least three strokes, try the same 25% margin
        // as the aspect fit below, without increasing the uniform zoom.
        let requested = max(goal.width, goal.height) / span
        let margin = model.count >= 3 && ink.count == model.count ? 1.25 : 1.0
        guard requested >= 0.30, requested <= 5 * margin else { return best }
        let scale = min(5, requested)
        func fitted(x: CGFloat, y: CGFloat) -> Handwriting {
            let transformed = ink.map { line in
                Line(line.map { CGPoint(x: goal.midX + ($0.x - box.midX) * x,
                                        y: goal.midY + ($0.y - box.midY) * y) })
            }
            var result = measure(transformed, against: model, directed: directed)
            result.modelToInk = CGAffineTransform(a: 1 / x, b: 0, c: 0, d: 1 / y,
                                                  tx: box.midX - goal.midX / x,
                                                  ty: box.midY - goal.midY / y)
            return result
        }
        let uniform = fitted(x: scale, y: scale)
        if uniform.score > best.score { best = uniform }
        // A learner can draw a wider 月 without stretching its height. Keep
        // the uniform match as a candidate. Only try correcting the aspect
        // of a full drawing with a meaningful extent along both axes.
        if best.focus != nil, model.count >= 3, model.count == ink.count,
           min(box.width, box.height) > 0.23 * span,
           min(goal.width, goal.height) > 0.23 * max(goal.width, goal.height) {
            let x = min(scale * 1.25, max(scale / 1.25, goal.width / box.width))
            let y = min(scale * 1.25, max(scale / 1.25, goal.height / box.height))
            if abs(x - y) > 0.02 * scale {
                let adjusted = fitted(x: x, y: y)
                if adjusted.score > best.score, adjusted.missing.count <= best.missing.count {
                    best = adjusted
                }
            }
        }
        // The balanced transform already maps both axes back to the pen.
        if best.focus != nil, best.modelToInk.a == best.modelToInk.d {
            // A missing stroke can be the leftmost point of the whole
            // character (the second stroke of 清). Place the repair using
            // the same set of sound strokes on each side. Changing the
            // guide must not change the score or the original assignment.
            let anchors = best.matches.indices.filter { i in
                guard let j = best.matches[i] else { return false }
                return best.feedback[j] == .matched
            }
            if anchors.count >= 2 {
                let known = extent(anchors.compactMap { i in best.matches[i].map { target[$0] } })
                let observed = extent(anchors.map { ink[$0] })
                let width = max(known.width, known.height)
                if width >= 0.35 {
                    let size = max(observed.width, observed.height) / width
                    if (0.65...1.5).contains(size / best.modelToInk.a) {
                        best.modelToInk = CGAffineTransform(a: size, b: 0, c: 0, d: size,
                                                           tx: observed.midX - known.midX * size,
                                                           ty: observed.midY - known.midY * size)
                    }
                }
            }
        }
        return best
    }

    private static func extent(_ lines: [[CGPoint]]) -> CGRect {
        var low = lines[0][0], high = low
        for point in lines.joined() {
            low.x = min(low.x, point.x)
            low.y = min(low.y, point.y)
            high.x = max(high.x, point.x)
            high.y = max(high.y, point.y)
        }
        return CGRect(x: low.x, y: low.y, width: high.x - low.x, height: high.y - low.y)
    }

    private static func measure(_ ink: [Line], against model: [Line], directed: Bool) -> Handwriting {
        let costs = model.map { line in ink.map { line.fit($0, directed: directed) } }
        let assigned = assign(costs)
        var matches = [Int?](repeating: nil, count: ink.count)
        var feedback = [StrokeFeedback](repeating: .missing, count: model.count)
        var total = 0.0
        let order = ink.indices.sorted { i, j in
            let a = assigned[i].map { costs[$0][i].cost } ?? Fit.unmatched
            let b = assigned[j].map { costs[$0][j].cost } ?? Fit.unmatched
            return a == b ? i < j : a < b
        }
        var credited = [(pen: Int, reference: Int)]()
        for i in order {
            guard let j = assigned[i], costs[j][i].cost < Fit.unmatched else { continue }
            let duplicate = credited.contains { pair in
                let a = ink[i], b = ink[pair.pen]
                guard hypot(a.center.x - b.center.x, a.center.y - b.center.y) < 0.04 else { return false }
                return a.separation(from: b) < min(0.04, 0.35 * model[j].separation(from: model[pair.reference]))
            }
            guard !duplicate else { continue }
            credited.append((i, j))
            let fit = costs[j][i]
            matches[i] = j
            feedback[j] = fit.feedback
            total += 1 - 2.8 * Double(fit.cost)
        }
        return Handwriting(drawn: ink.count, expected: model.count,
                           coverage: total / Double(model.count), precision: total / Double(ink.count),
                           matches: matches, feedback: feedback)
    }

    /// Rectangular minimum-cost assignment (Hungarian algorithm). Each
    /// reference stroke can take one pen stroke or an empty column. A later
    /// stroke can displace a weaker match, even between neighboring dots.
    private static func assign(_ costs: [[Fit]]) -> [Int?] {
        let rows = costs.count, drawn = costs[0].count
        let columns = drawn + rows
        var u = [CGFloat](repeating: 0, count: rows + 1)
        var v = [CGFloat](repeating: 0, count: columns + 1)
        var owner = [Int](repeating: 0, count: columns + 1)
        var previous = owner
        for row in 1...rows {
            owner[0] = row
            var column = 0
            var used = [Bool](repeating: false, count: columns + 1)
            var slack = [CGFloat](repeating: .infinity, count: columns + 1)
            repeat {
                used[column] = true
                let r = owner[column]
                var delta = CGFloat.infinity, next = 0
                for j in 1...columns where !used[j] {
                    let cost = j <= drawn ? costs[r - 1][j - 1].cost : Fit.unmatched
                    let d = cost - u[r] - v[j]
                    if d < slack[j] {
                        slack[j] = d
                        previous[j] = column
                    }
                    if slack[j] < delta { delta = slack[j]; next = j }
                }
                for j in 0...columns {
                    if used[j] { u[owner[j]] += delta; v[j] -= delta }
                    else { slack[j] -= delta }
                }
                column = next
            } while owner[column] != 0
            repeat {
                let predecessor = previous[column]
                owner[column] = owner[predecessor]
                column = predecessor
            } while column != 0
        }
        return (1...drawn).map { owner[$0] == 0 ? nil : owner[$0] - 1 }
    }
}
