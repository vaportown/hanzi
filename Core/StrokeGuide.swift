import CoreGraphics
import CryptoKit
import Foundation

/// Only use a pen path when all the outlines and their order agree. A
/// downloaded edition may change one stroke without changing the glyph.
private struct Guides: Decodable {
    let guides: [String: [[Int]]]
    static let all: [String: [[Int]]] = {
        guard let url = TaiwanFiles.resource("Guides", type: "json"),
              let bytes = try? Data(contentsOf: url),
              let result = try? JSONDecoder().decode(Self.self, from: bytes) else { return [:] }
        return result.guides
    }()
}

extension Brush {
    /// One path per pen lift, including the turns in hooked strokes.
    public func guide(in rect: CGRect) -> [[CGPoint]]? {
        let digest = SHA256.hash(data: Data(outlines.joined(separator: "\n").utf8))
        guard let lines = Guides.all[Data(digest).base64EncodedString()],
              lines.count == outlines.count else { return nil }
        let map = transform(in: rect)
        var result = [[CGPoint]]()
        for index in selection {
            let line = lines[index]
            guard line.count >= 4, line.count.isMultiple(of: 2) else { return nil }
            result.append(stride(from: 0, to: line.count, by: 2).map { i in
                CGPoint(x: line[i], y: 900 - line[i + 1]).applying(map)
            })
        }
        return result
    }
}
