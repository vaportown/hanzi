import Foundation

public struct Fragment: Equatable, Sendable {
    public let text: String
    public let known: Bool
}

extension Library {
    /// Prefer a complete expression. A leading 从 before a front entrance
    /// points at a place. Keep 从前 available for stories. A line break or a price can't silently join
    /// unrelated words. Unrecognized runs survive verbatim so readers can correct OCR.
    public func segments(in input: String) -> [Fragment] {
        var spans = [Fragment]()
        var unknown = ""
        let letters = Array(input)
        var start = 0
        while start < letters.count {
            var matched = 0
            if items[String(letters[start])] != nil {
                for width in stride(from: min(16, letters.count - start), through: 1, by: -1) {
                    let candidate = String(letters[start..<(start + width)])
                    if candidate == "从前", start + 2 < letters.count, letters[start + 2] == "门" { continue }
                    if items[candidate] != nil {
                        if !unknown.isEmpty {
                            spans.append(Fragment(text: unknown, known: false))
                            unknown = ""
                        }
                        spans.append(Fragment(text: candidate, known: true))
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
                if tail.wholeMatch(of: #/[¥￥]?[ ]?[0-9]{1,5}(?:\.[0-9]{1,2})?/#) != nil,
                   i + 1 < fragments.count, fragments[i + 1].text == "元" {
                    price = tail + "元"
                    i += 2
                } else if let match = tail.prefixMatch(of: #/[¥￥][ ]?[0-9]{1,5}(?:\.[0-9]{1,2})?/#),
                          tail.dropFirst(match.0.count).allSatisfy(\.isWhitespace) {
                    price = String(match.0)
                    i += 1
                }
            }
            result.append(SignMatch(key: current.text, price: price))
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
