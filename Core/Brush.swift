import CoreGraphics
import Foundation

/// Arphic coordinates have an upward y axis, with 900 at the top of a 1024-unit box.
/// The view and the hit tester share these exact outlines.
public struct Brush {
    public let paths: [CGPath]
    public let parts: [Part]
    public let bounds: CGRect

    let outlines: [String]
    let selection: [Int]
    var landmark: StrokeLandmark?

    public init(strokes: [String], parts: [Part]) throws {
        try self.init(outlines: strokes, selection: Array(strokes.indices), parts: parts)
    }

    init(outlines: [String], selection: [Int], parts: [Part]) throws {
        guard selection.allSatisfy(outlines.indices.contains) else { throw PackError.badStroke }
        self.outlines = outlines
        self.selection = selection
        let paths = try selection.map { try Self.path(outlines[$0]) }
        self.paths = paths
        self.parts = parts
        self.bounds = paths.reduce(CGRect.null) { $0.union($1.boundingBoxOfPath) }
        guard !bounds.isEmpty else { throw PackError.badStroke }
    }

    public func transform(in rect: CGRect) -> CGAffineTransform {
        let s = min(rect.width / max(800, bounds.width), rect.height / max(800, bounds.height))
        return CGAffineTransform(translationX: rect.midX, y: rect.midY).scaledBy(x: s, y: s)
            .translatedBy(x: -bounds.midX, y: -bounds.midY)
    }

    /// Exact first, topmost last-drawn stroke wins. Expand the touch target in concentric
    /// bands to catch near misses without stealing a tap on a neighboring component.
    public func hit(at point: CGPoint, in rect: CGRect, tolerance: CGFloat = 16) -> Int? {
        guard rect.width > 0, rect.height > 0 else { return nil }
        let map = transform(in: rect)
        let p = point.applying(map.inverted())
        for i in paths.indices.reversed() where paths[i].contains(p) { return i }
        for factor in [0.25, 0.5, 0.75, 1.0] where tolerance > 0 {
            let radius = factor * tolerance / map.a
            for i in paths.indices.reversed() {
                guard paths[i].boundingBox.insetBy(dx: -radius, dy: -radius).contains(p) else { continue }
                if paths[i].copy(strokingWithWidth: 2 * radius, lineCap: .round, lineJoin: .round,
                                 miterLimit: 1).contains(p) { return i }
            }
        }
        return nil
    }

    public func partIndex(for stroke: Int) -> Int? {
        parts.firstIndex { $0.strokes.contains(stroke) }
    }

    static func path(_ source: String) throws -> CGPath {
        let path = CGMutablePath()
        var tokens = source.utf8.split(separator: 32).makeIterator()
        func scalar() throws -> CGFloat {
            guard let raw = tokens.next(), !raw.isEmpty, raw.count <= 5 else { throw PackError.badStroke }
            var value = 0
            let negative = raw.first == 45
            guard !negative || raw.count > 1 else { throw PackError.badStroke }
            for digit in raw.dropFirst(negative ? 1 : 0) {
                guard (48...57).contains(digit) else { throw PackError.badStroke }
                value = value * 10 + Int(digit - 48)
            }
            let number = negative ? -value : value
            guard (-512...1536).contains(number) else { throw PackError.badStroke }
            return CGFloat(number)
        }
        func point() throws -> CGPoint { try CGPoint(x: scalar(), y: 900 - scalar()) }

        guard tokens.next()?.elementsEqual("M".utf8) == true else { throw PackError.badStroke }
        path.move(to: try point())
        while let token = tokens.next() {
            guard token.count == 1, let command = token.first else { throw PackError.badStroke }
            switch command {
            case 76:
                path.addLine(to: try point())
            case 81:
                let c = try point()
                path.addQuadCurve(to: try point(), control: c)
            case 67:
                let c1 = try point(), c2 = try point()
                path.addCurve(to: try point(), control1: c1, control2: c2)
            case 90:
                guard tokens.next() == nil, !path.boundingBox.isEmpty else { throw PackError.badStroke }
                path.closeSubpath()
                return path
            default: throw PackError.badStroke
            }
        }
        throw PackError.badStroke
    }
}

extension Library {
    public func brush(for text: String) -> Brush? {
        guard let paths = strokes[text], let form = forms[text] else { return nil }
        var brush = try? Brush(strokes: paths, parts: form.parts)
        brush?.landmark = StrokeLandmark(rawValue: text)
        return brush
    }
}
