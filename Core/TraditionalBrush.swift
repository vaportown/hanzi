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
    /// Build the index from the printed outline. Converting a list of
    /// Simplified members would incorrectly put 葉 in the 口 family.
    static func traditionalFamilies(_ keys: [String], forms: [String: Form]) -> [String: [String]] {
        var result = [String: [String]]()
        for key in keys {
            let glyph = Scripts.traditional(key)
            let parts = forms[glyph]?.parts ?? Outlines.bundled[glyph]?.parts ?? []
            for part in parts where !part.symbol.isEmpty && part.role != .whole && part.role != .remainder {
                if result[part.symbol]?.last != key { result[part.symbol, default: []].append(key) }
            }
        }
        return result
    }

    /// Look up a component by its printed shape. A shared label does not
    /// imply matching outlines, roles, or historical origins.
    public func component(_ symbol: String) -> Component? {
        if let label = labels[symbol] { return label }
        guard supportsForms else { return nil }
        switch symbol {
        case "飠": return labels["饣"]
        case "釒": return labels["钅"]
        default:
            guard let key = Scripts.alias(symbol), Scripts.traditional(key) == symbol else { return nil }
            return labels[key]
        }
    }

    /// A model always belongs to the literal glyph. A script alias can
    /// resolve a word for reading but can never choose a writing template.
    public func writingModel(_ glyph: String) -> Brush? {
        if let original = brush(for: glyph) { return original }
        guard let outline = Outlines.bundled[glyph] else { return nil }
        return try? Brush(strokes: outline.strokes, parts: outline.parts)
    }
}
