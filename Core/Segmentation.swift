import Foundation

public struct Fragment: Equatable, Sendable {
    public let text: String
    public let known: Bool
    /// The source spelling stays visible and preserves its exact offsets.
    public let key: String
    public let hasVariant: Bool

    init(text: String, known: Bool, key: String? = nil, hasVariant: Bool = false) {
        self.text = text
        self.known = known
        self.hasVariant = hasVariant
        self.key = key ?? text
    }
}

extension Library {
    /// Prefer a complete expression. A leading 从 before a front entrance
    /// points at a place. Keep 从前 available for stories. A line break or a price can't silently join
    /// unrelated words. Unrecognized runs survive verbatim so readers can correct OCR.
    public func segments(in input: String, includeVariants: Bool = true) -> [Fragment] {
        var spans = [Fragment]()
        var unknown = ""
        let letters = Array(input)
        var start = 0
        while start < letters.count {
            var matched = 0
            if letters[start].unicodeScalars.first?.properties.isIdeographic == true {
                for width in stride(from: min(16, letters.count - start), through: 1, by: -1) {
                    let candidate = String(letters[start..<(start + width)])
                    if let key = key(for: candidate) {
                        if key == "从前", start + 2 < letters.count,
                           self.key(for: String(letters[start + 2])) == "门" { continue }
                        if !unknown.isEmpty {
                            spans.append(Fragment(text: unknown, known: false))
                            unknown = ""
                        }
                        spans.append(Fragment(text: candidate, known: true, key: key))
                        matched = width
                        break
                    } else if includeVariants, supportsForms, Scripts.variant(candidate) != nil {
                        if !unknown.isEmpty {
                            spans.append(Fragment(text: unknown, known: false))
                            unknown = ""
                        }
                        spans.append(Fragment(text: candidate, known: false, hasVariant: true))
                        matched = width
                        break
                    }
                }
            }
            if matched == 0 { unknown.append(letters[start]) }
            start += max(1, matched)
        }
        if !unknown.isEmpty { spans.append(Fragment(text: unknown, known: false)) }
        return spans
    }
}

public struct SignMatch: Equatable, Sendable {
    public let key: String
    public let source: String
    public let price: String?
}

extension Library {
    /// Attach an immediately following price to the same line. Leave unmarked
    /// numbers (e.g. a flight number) and prices on separate lines alone.
    public func signMatches(_ fragments: [Fragment]) -> [SignMatch] {
        var result = [SignMatch]()
        var i = 0
        while i < fragments.count {
            let current = fragments[i]
            i += 1
            guard current.known else { continue }
            var price: String?
            if i < fragments.count, !fragments[i].known, current.text.count > 1 {
                let tail = fragments[i].text.trimmingCharacters(in: .whitespaces)
                if tail.wholeMatch(of: #/(?:(?:NT)?\$|[¥￥])?[ ]?[0-9]{1,5}(?:\.[0-9]{1,2})?/#) != nil,
                   i + 1 < fragments.count, fragments[i + 1].text == "元" {
                    price = tail + "元"
                    i += 2
                } else if let match = tail.prefixMatch(of: #/(?:(?:NT)?\$|[¥￥])[ ]?[0-9]{1,5}(?:\.[0-9]{1,2})?/#),
                          tail.dropFirst(match.0.count).allSatisfy(\.isWhitespace) {
                    price = String(match.0)
                    i += 1
                }
            }
            result.append(SignMatch(key: current.key, source: current.text, price: price))
        }
        return result
    }

    /// A dish or a station name often contains a word worth learning in its own right.
    public func inside(_ text: String) -> [String] {
        let letters = Array(text)
        guard letters.count > 2, letters.count <= 16 else { return [] }
        var result = [String]()
        for start in 0..<(letters.count - 1) {
            for end in stride(from: letters.count, through: start + 2, by: -1) {
                let subword = String(letters[start..<end])
                if subword != text, items[subword] != nil, !result.contains(subword) {
                    result.append(subword)
                    break
                }
            }
        }
        return result
    }
}

extension Library {
    /// Project previously opened words onto a new spoken line. Scan each start
    /// independently so overlapping words and repeated characters both count.
    public func familiarPositions(in text: String, seen: Set<String>) -> Set<Int> {
        let letters = Array(text)
        guard (1...16).contains(letters.count) else { return [] }
        var familiar = Set<Int>()
        for i in letters.indices {
            for end in stride(from: letters.count, through: i + 1, by: -1) {
                let word = String(letters[i..<end])
                if seen.contains(word), items[word] != nil {
                    familiar.formUnion(i..<end)
                    break
                }
            }
        }
        return familiar
    }
}

/// Supplemental signs use their own vocabulary. A public spelling such as
/// 捷運 should not be silently replaced by a different term like 地铁.
extension Taiwan {
    public struct SignTerm: Identifiable, Sendable {
        public let word: CourseWord
        public let source: String
        public let id: Int
    }

    private static let signs: [String: CourseWord] = {
        var index = [String: CourseWord]()
        for word in words where !word.topic.isPrivate && word.line.traditional.count > 1 {
            index[word.line.traditional] = word
            index[word.line.simplified] = word
        }
        if let platform = index["月臺"] { index["月台"] = platform }
        if let train = index["台鐵"] { index["臺鐵"] = train }
        return index
    }()

    public static func signTerms(in source: String) -> [SignTerm] {
        let letters = Array(source.prefix(1200))
        var found = [SignTerm]()
        var offset = 0
        while offset < letters.count {
            var width = min(12, letters.count - offset)
            while width > 1 {
                let slice = String(letters[offset..<(offset + width)])
                if let term = signs[slice] {
                    found.append(SignTerm(word: term, source: slice, id: offset))
                    break
                }
                width -= 1
            }
            offset += width
        }
        return found
    }
}
