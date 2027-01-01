import Foundation

private struct Outlines: Decodable, Sendable {
    struct Glyph: Decodable, Sendable {
        let strokes: [String]
        let parts: [Part]
    }

    let glyphs: [String: Glyph]
    static let bundled: [String: Glyph] = {
        guard let url = TaiwanFiles.resource("Models", type: "json"),
              let data = try? Data(contentsOf: url),
              let models = try? JSONDecoder().decode(Outlines.self, from: data) else { return [:] }
        return models.glyphs
    }()
}

extension Library {
    /// A model always belongs to the literal glyph. A script alias can
    /// resolve a word for reading but can never choose a writing template.
    public func writingModel(_ glyph: String) -> Brush? {
        if let original = brush(for: glyph) { return original }
        guard let outline = Outlines.bundled[glyph] else { return nil }
        return try? Brush(strokes: outline.strokes, parts: outline.parts)
    }
}
