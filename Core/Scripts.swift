import Foundation

/// Script choice changes presentation. Original text remains the identity of
/// a reading, its bookmark and its FSRS events, even after an edition update.
public enum ReadingOrder: String, Codable, CaseIterable, Sendable {
    case simplified = "Simplified first"
    case taiwan = "Taiwan first"
    case compare = "Compare"

    public var traditional: Bool { self != .simplified }

    public func face(_ key: String) -> String {
        traditional ? Scripts.traditional(key) : key
    }

    public func heading(_ key: String) -> String {
        traditional ? Scripts.sentence(key) ?? Scripts.traditional(key) : key
    }
}

extension Place {
    /// All Chinese terms in these editorial tips have individual entries.
    /// Leave unfamiliar terms and the surrounding punctuation as printed.
    public func tip(in order: ReadingOrder) -> String {
        guard order.traditional else { return tip }
        return tip.replacing(/[一-鿿]+/) { match in
            Scripts.traditional(String(match.output))
        }
    }
}

public struct Forms: Sendable, Equatable {
    public let traditional: String
    public let reading: String?
    public let note: String?
    public let spellings: [String]
}

public struct VariantReading: Identifiable, Sendable {
    public let example: String
    public let line: MandarinLine
    public var id: String { line.traditional }
}

public enum Scripts {
    /// Some distinct meanings collapse onto one Simplified glyph. The
    /// original card cannot stand in for the alternate sense on a sign.
    public static let variants: [VariantReading] = TaiwanFiles.rows("Variants").compactMap { row in
        guard row.count == 5 else { return nil }
        return VariantReading(example: row[0], line: MandarinLine(row))
    }
    private static let variantKeys: [String: VariantReading] = {
        var result = [String: VariantReading]()
        for variant in variants {
            result[variant.line.traditional] = variant
            if variant.line.simplified.count > 1 { result[variant.line.simplified] = variant }
        }
        return result
    }()
    public static func variant(_ text: String) -> VariantReading? { variantKeys[text] }
    /// Only reviewed, same-length equivalents can refer back to a notebook
    /// item. A Taiwan *word* like 捷運 has its own identity, distinct from 地铁.
    private struct Index: Sendable {
        let forms: [String: Forms]
        let aliases: [String: String]
        let sentences: [String: String]

        init() {
            var entries = [String: Forms]()
            var reverse = [String: Set<String>]()
            for row in TaiwanFiles.rows("Forms") where row.count == 5 {
                let key = row[0]
                guard !key.isEmpty, row[1].count == key.count else { continue }
                let other = row[4] == "-" ? [] : row[4].split(separator: "|").map(String.init)
                let spellings = ([row[1]] + other).filter { $0.count == key.count && $0 != key }
                entries[key] = Forms(traditional: row[1], reading: row[2] == "-" ? nil : row[2],
                                     note: row[3] == "-" ? nil : row[3], spellings: spellings)
                for alias in spellings where Scripts.variant(alias) == nil { reverse[alias, default: []].insert(key) }
            }
            forms = entries
            aliases = reverse.compactMapValues { $0.count == 1 ? $0.first : nil }
            var lines = [String: String]()
            for row in TaiwanFiles.rows("Sentences") where row.count == 2 && row[0].count == row[1].count {
                lines[row[0]] = row[1]
            }
            sentences = lines
        }
    }

    static func supports(edition: Int, readerDigest: String?) -> Bool {
        edition == 14 && readerDigest == "15ebd1bb27ff7a363e057bba32ccb5dc554fa92235348183898312a79bfcf564"
    }

    private static let data = Index()
    public static var count: Int { data.forms.count }
    public static func entry(_ key: String) -> Forms? { data.forms[key] }
    public static func alias(_ text: String) -> String? { data.aliases[text] }
    public static func traditional(_ key: String) -> String { entry(key)?.traditional ?? key }

    /// No character-by-character guessing for names, photographs, clippings
    /// or words from a newer edition. Only authored parallel lines are used.
    public static func sentence(_ original: String) -> String? { data.sentences[original] }

    public static func glyph(_ key: String, within context: WordOccurrence?) -> String {
        if let context, context.index >= 0,
           String(context.text.dropFirst(context.index).prefix(1)) == key,
           let form = entry(context.text)?.traditional {
            return String(form.dropFirst(context.index).prefix(1))
        }
        return traditional(key)
    }
}

enum TaiwanFiles {
    static func resource(_ name: String, type: String = "tsv") -> URL? {
        Bundle.module.url(forResource: name, withExtension: type, subdirectory: "Taiwan")
    }

    static func rows(_ name: String) -> [[String]] {
        guard let url = resource(name), let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return text.split(whereSeparator: \.isNewline).dropFirst().map { line in
            line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
        }
    }
}

extension Reading {
    public var traditional: String { Scripts.traditional(text) }
    public var taiwanReading: String { Scripts.entry(text)?.reading ?? reading }
    public var taiwanNote: String? { Scripts.entry(text)?.note }
}

extension Library {
    public func key(for source: String) -> String? {
        if items[source] != nil { return source }
        guard supportsForms, let key = Scripts.alias(source), items[key] != nil else { return nil }
        return key
    }
}
