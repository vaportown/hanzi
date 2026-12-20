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

/// How closely a handwritten attempt follows the reference outline. Size and
/// position are forgiven: the attempt is fitted to the character's own box.
public struct Handwriting: Sendable, Equatable {
    /// Strokes drawn and strokes in the reference.
    public let drawn, expected: Int
    /// Share of the reference ink the attempt reached.
    public let coverage: Double
    /// Share of the attempt that lies on the reference ink.
    public let precision: Double
    /// For each drawn stroke, the reference stroke it follows best.
    public let matches: [Int?]

    public var score: Double {
        coverage + precision == 0 ? 0 : 2 * coverage * precision / (coverage + precision)
    }

    /// Adjacent drawn strokes that follow the reference in reverse order.
    public var outOfOrder: Int {
        let known = matches.compactMap { $0 }
        return zip(known, known.dropFirst()).filter { $0 > $1 }.count
    }

    public var missing: [Int] {
        let found = Set(matches.compactMap { $0 })
        return (0..<expected).filter { !found.contains($0) }
    }

    /// A starting point for the learner's own rating, never applied for them.
    public var suggestion: Recall {
        if score >= 0.75 && drawn == expected && missing.isEmpty && outOfOrder == 0 { return .good }
        if score >= 0.6 && missing.count <= 1 && abs(drawn - expected) <= 1 { return .hard }
        return .again
    }
}

extension Brush {
    /// The square, in outline units, that holds the character with a margin.
    var frame: CGRect {
        let side = max(800, bounds.width, bounds.height) * 1.1
        return CGRect(x: bounds.midX - side / 2, y: bounds.midY - side / 2, width: side, height: side)
    }

    /// Compare strokes drawn in `rect`, the same rect used for `transform(in:)`.
    public func compare(_ strokes: [[CGPoint]], in rect: CGRect) -> Handwriting {
        let drawn = strokes.filter { !$0.isEmpty }
        guard !drawn.isEmpty, rect.width > 0, rect.height > 0 else {
            return Handwriting(drawn: 0, expected: paths.count, coverage: 0, precision: 0, matches: [])
        }
        let inverse = transform(in: rect).inverted()
        var lines = drawn.map { $0.map { $0.applying(inverse) } }
        // Fit the attempt to the reference box, keeping its proportions.
        let points = lines.joined()
        let xs = points.map(\.x), ys = points.map(\.y)
        let box = CGRect(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!)
        let span = max(box.width, box.height), target = max(bounds.width, bounds.height)
        if span > target * 0.05 {
            let s = target / span
            lines = lines.map { line in
                line.map { CGPoint(x: bounds.midX + ($0.x - box.midX) * s, y: bounds.midY + ($0.y - box.midY) * s) }
            }
        }
        let side = frame.width
        let reference = CGMutablePath()
        for path in paths { reference.addPath(path) }
        let strict = mask { $0.addPath(reference); $0.fillPath() }
        let loose = mask { context in
            context.addPath(reference); context.fillPath()
            context.addPath(reference); context.setLineWidth(side * 0.06); context.strokePath()
        }
        let thin = mask { context in Self.draw(lines, in: context, width: side * 0.05) }
        let thick = mask { context in Self.draw(lines, in: context, width: side * 0.13) }
        func count(_ a: [UInt8], _ b: [UInt8]? = nil) -> Int {
            var n = 0
            for i in a.indices where a[i] > 127 && (b.map { $0[i] > 127 } ?? true) { n += 1 }
            return n
        }
        let ink = count(strict), attempt = count(thin)
        let coverage = ink == 0 ? 0 : Double(count(strict, thick)) / Double(ink)
        let precision = attempt == 0 ? 0 : Double(count(thin, loose)) / Double(attempt)
        let tolerance = side * 0.045
        let outlines = paths.map { $0.copy(strokingWithWidth: 2 * tolerance, lineCap: .round, lineJoin: .round, miterLimit: 1) }
        let matches: [Int?] = lines.map { line in
            let samples = Self.resample(line, count: 12)
            var best: (Int, Int)?
            for i in paths.indices {
                let hits = samples.filter { paths[i].contains($0) || outlines[i].contains($0) }.count
                if hits * 2 >= samples.count, hits > (best?.1 ?? 0) { best = (i, hits) }
            }
            return best?.0
        }
        return Handwriting(drawn: drawn.count, expected: paths.count, coverage: coverage,
                           precision: precision, matches: matches)
    }

    /// A rough centerline through each outline in drawing order, as a
    /// careful writer might trace it inside `rect`.
    public func sketch(in rect: CGRect) -> [[CGPoint]] {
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

    private static func draw(_ lines: [[CGPoint]], in context: CGContext, width: CGFloat) {
        context.setLineWidth(width)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        for line in lines {
            guard let first = line.first else { continue }
            if line.count == 1 {
                context.fillEllipse(in: CGRect(x: first.x - width / 2, y: first.y - width / 2, width: width, height: width))
                continue
            }
            context.move(to: first)
            for point in line.dropFirst() { context.addLine(to: point) }
            context.strokePath()
        }
    }

    /// An 8-bit coverage grid over `frame`.
    private func mask(size: Int = 96, _ paint: (CGContext) -> Void) -> [UInt8] {
        var pixels = [UInt8](repeating: 0, count: size * size)
        pixels.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(data: buffer.baseAddress, width: size, height: size, bitsPerComponent: 8,
                                          bytesPerRow: size, space: CGColorSpaceCreateDeviceGray(),
                                          bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return }
            let s = CGFloat(size) / frame.width
            context.scaleBy(x: s, y: s)
            context.translateBy(x: -frame.minX, y: -frame.minY)
            context.setFillColor(gray: 1, alpha: 1)
            context.setStrokeColor(gray: 1, alpha: 1)
            paint(context)
        }
        return pixels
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
