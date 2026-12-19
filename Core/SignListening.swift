import Foundation

/// In spoken Mandarin both choices work. A question about the shapes
/// gives the reader a reason to look more closely.
public struct SoundPair: Equatable, Sendable {
    public let first, second: String
    public var recording: String { first + "。" + second }
    public var question: String {
        let pair = Set([first, second])
        if pair == ["闸机", "炸鸡"] {
            return "You walk through one and eat the other. Can you find the door and the fire?"
        }
        if pair == ["张老师", "章老师"] {
            return "Two teachers. Which surname has a bow in it?"
        }
        if pair == ["木字旁", "目字旁"] {
            return "One part looks like a tree. Can you find the eye in the other?"
        }
        if pair == ["街道", "接到"] {
            return "Look for a hand. Which one could you use for picking someone up?"
        }
        if pair.isSubset(of: ["他们", "她们", "它们"]) {
            return "Both mean “they.” Who or what does the character before 们 point to?"
        }
        return "What changes in the writing?"
    }
}

extension Library {
    /// Equal readings including tone can teach something even when they
    /// should be left out of an audio-only exercise.
    public func sameSound(in matches: [SignMatch]) -> SoundPair? {
        var first = [String: String]()
        for match in matches where match.key.count > 1 {
            guard let row = items[match.key] else { continue }
            let reading = row.displayReading.lowercased()
            if let other = first[reading], other != match.key { return SoundPair(first: other, second: match.key) }
            first[reading] = match.key
        }
        return nil
    }
}

/// A short, optional listening exercise using words from one sign.
/// The notebook can suggest an opening word. Nothing here writes to it.
public struct SignListening: Sendable {
    public let lines: [SignMatch]
    private let order: [Int]
    public private(set) var index = 0
    public private(set) var attempt: String?
    public private(set) var shown = false
    public var target: SignMatch { lines[order[index]] }
    public var last: Bool { index + 1 == order.count }

    /// Leave out orphan characters, repeated labels with inconsistent prices
    /// and competing spellings of the same sound. Even tone alone can be hard
    /// to distinguish in a busy station. All lines remain in the main reader.
    public init?(_ matches: [SignMatch], library: Library, notebook: Notebook,
                 at now: Date = .now, shuffle: Bool = true) {
        var prices = [String: Set<String>]()
        var spellings = [String: Set<String>]()
        var sounds = [String: String]()
        for match in matches where match.key.count > 1 {
            guard let entry = library.items[match.key] else { continue }
            prices[match.key, default: []].insert(match.price ?? "")
            let sound = entry.displayReading.folding(options: [.caseInsensitive, .diacriticInsensitive],
                                                     locale: Locale(identifier: "en_US_POSIX"))
                .filter { !$0.isWhitespace }
            sounds[match.key] = sound
            spellings[sound, default: []].insert(match.key)
        }
        var included = Set<String>()
        let rows = matches.filter { match in
            guard let sound = sounds[match.key], spellings[sound]?.count == 1,
                  prices[match.key]?.count == 1 else { return false }
            return included.insert(match.key).inserted
        }
        guard rows.count >= 2 else { return nil }
        lines = rows
        var indices = Array(rows.indices)
        if shuffle { indices.shuffle() }
        func priority(_ i: Int) -> Int {
            let key = rows[i].key
            if let due = notebook.nextReview(of: key), due <= now { return 0 }
            return notebook.seen.contains(key) ? 2 : 1
        }
        order = indices.sorted { priority($0) < priority($1) }
    }

    /// Keep the choices in print order. Prefer shared characters so the
    /// three appearances of 铁 can turn up together on a long sign.
    public var choices: [SignMatch] {
        let current = order[index]
        if lines.count <= 3 { return lines }
        let shared = Set(target.key)
        let neighbors = lines.indices.filter { $0 != current }.map { i in
            (i, shared.intersection(lines[i].key).count, abs(i - current))
        }.sorted { a, b in
            if a.1 != b.1 { return a.1 > b.1 }
            return a.2 < b.2
        }
        return ([current] + neighbors.prefix(2).map(\.0)).sorted().map { lines[$0] }
    }

    /// Two words can share a perfectly good drawing in the Atlas, but it
    /// wouldn't help a reader choose between them by ear.
    public func hint(in library: Library) -> Picture? {
        guard !shown, let picture = library.picture(for: target.key),
              !choices.contains(where: { $0.key != target.key && library.picture(for: $0.key)?.glyphs == picture.glyphs })
        else { return nil }
        return picture
    }

    public mutating func choose(_ key: String) {
        guard !shown, choices.contains(where: { $0.key == key }) else { return }
        attempt = key
        shown = key == target.key
    }

    public mutating func reveal() { shown = true }

    /// Point back into the writing after a miss, without translating it.
    public func clue(in library: Library) -> String? {
        guard let attempt, !shown else { return nil }
        let a = Array(attempt), b = Array(target.key)
        let first = zip(a, b).prefix { $0 == $1 }.count
        let last = zip(a.reversed(), b.reversed()).prefix { $0 == $1 }.count
        let shortest = min(a.count, b.count)
        // The shared ink can itself be what changed in the recording.
        if let left = library.items[attempt]?.syllables, let right = library.items[target.key]?.syllables {
            if first > 0, first < shortest, left.prefix(first) != right.prefix(first) {
                return "Both start with \(String(a.prefix(first))). Listen for two ways to say it."
            }
            if last > 0, last < shortest, left.suffix(last) != right.suffix(last) {
                return "Both end in \(String(a.suffix(last))). Listen for two ways to say it."
            }
        }
        if first > 0, first < shortest {
            return "Both start with \(String(a.prefix(first))). Listen for what comes next."
        }
        if last > 0, last < shortest {
            return "Both end in \(String(a.suffix(last))). Listen for the beginning."
        }
        if a.count != b.count {
            return "Look for a \(b.count)-character line. Try the slow voice."
        }
        return "That’s \(attempt). Listen again and try another line."
    }

    public mutating func advance() {
        guard shown, !last else { return }
        index += 1
        shown = false
        attempt = nil
    }
}
