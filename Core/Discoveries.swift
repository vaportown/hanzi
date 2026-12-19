import Foundation

/// An editor can reuse the same drawing in several places. A position like
/// 我还没还书#4 is one-based in print. It is never inferred from another word.
struct PictureGroup: Decodable, Sendable {
    let glyphs: [String]
    let label: String
    let targets: [String]
}

public struct Picture: Equatable, Sendable {
    public let glyphs: [String]
    public let label: String
    /// When this differs from the requested character, name the whole word
    /// alongside the picture so it cannot be mistaken for a character gloss.
    public let subject: String
}

public struct InkStamp: Decodable, Identifiable, Sendable {
    public struct Stop: Decodable, Sendable, Identifiable {
        public let text, prompt: String
        public var id: String { text }
    }

    public let id, seal, title, story: String
    public let stops: [Stop]

    public func progress(in notebook: Notebook) -> StampProgress {
        StampProgress(read: stops.filter { notebook.seen.contains($0.text) }.count,
                      spotted: stops.filter { notebook.spotted.contains($0.text) }.count)
    }

    /// Cover each scene once per round. An overdue word gets first chance,
    /// then one the reader has yet to recognize. Answers shuffle separately.
    public func scenes(in notebook: Notebook, at date: Date = .now) -> [Stop] {
        func priority(_ stop: Stop) -> Int {
            if let due = notebook.nextReview(of: stop.text), due <= date { return 0 }
            return notebook.spotted.contains(stop.text) ? 2 : 1
        }
        return stops.shuffled().sorted { priority($0) < priority($1) }
    }
}

public struct StampProgress: Sendable, Equatable {
    public let read, spotted: Int
    public var earned: Bool { read == 3 }
    public var filled: Bool { spotted == 3 }
}

extension Library {
    public func picture(for key: String, within context: String? = nil, at position: Int? = nil) -> Picture? {
        guard key.count == 1, let context, context != key else { return pictures[key] }
        guard let word = items[context], let index = word.position(of: key, at: position),
              position == nil || position == index else { return nil }
        // If both characters are alike, wait for an explicit position.
        if position != nil || word.letters.filter({ $0 == key }).count == 1,
           let exact = pictures[context + "#" + String(index + 1)] { return exact }
        return pictures[context]
    }

    public func stamp(for key: String) -> InkStamp? { stampLinks[key] }

    static func indexPictures(_ groups: [PictureGroup], items: [String: Reading]) throws -> [String: Picture] {
        var index = [String: Picture]()
        for group in groups {
            guard !group.targets.isEmpty, (1...90).contains(group.label.count),
                  (1...3).contains(group.glyphs.count), group.glyphs.allSatisfy(validGlyph)
            else { throw PackError.incomplete }
            for target in group.targets {
                let parts = target.components(separatedBy: "#")
                guard index[target] == nil, parts.count <= 2, let key = parts.first,
                      let item = items[key] else { throw PackError.incomplete }
                let subject: String
                if parts.count == 2 {
                    guard key.count > 1, let n = Int(parts[1]), String(n) == parts[1],
                          (1...key.count).contains(n) else { throw PackError.incomplete }
                    subject = item.letters[n - 1]
                } else { subject = key }
                index[target] = Picture(glyphs: group.glyphs, label: group.label, subject: subject)
            }
        }
        return index
    }

    private static func validGlyph(_ value: String) -> Bool {
        if value.hasPrefix("@") {
            return (2...65).contains(value.utf8.count) && value.utf8.dropFirst().allSatisfy {
                (97...122).contains($0) || (48...57).contains($0) || $0 == 46
            }
        }
        guard value.count == 1, value.unicodeScalars.count <= 12,
              let first = value.unicodeScalars.first, first.value >= 0x2100
        else { return false }
        return first.properties.isEmoji && (first.properties.isEmojiPresentation || value.unicodeScalars.contains("\u{fe0f}"))
    }

    static func indexStamps(_ stamps: [InkStamp], items: [String: Reading]) throws -> [String: InkStamp] {
        var links = [String: InkStamp]()
        var ids = Set<String>()
        for stamp in stamps {
            guard stamp.stops.count == 3, ids.insert(stamp.id).inserted,
                  (1...30).contains(stamp.id.utf8.count), stamp.id.utf8.allSatisfy({ (97...122).contains($0) }),
                  (1...60).contains(stamp.title.count), (1...240).contains(stamp.story.count),
                  items[stamp.seal]?.kind == .character, links[stamp.seal] == nil
            else { throw PackError.incomplete }
            links[stamp.seal] = stamp
            for stop in stamp.stops {
                guard (1...140).contains(stop.prompt.count), links[stop.text] == nil,
                      stop.text.count > 1, items[stop.text] != nil else { throw PackError.incomplete }
                links[stop.text] = stamp
            }
        }
        return links
    }
}

/// Only the first successful match for a word needs to reach the journal.
/// An incorrect choice stays on screen until a retry and leaves no history.
public struct SceneMatch: Sendable {
    public let target: InkStamp.Stop
    public let choices: [String]
    public private(set) var selection: String?
    public var solved: Bool { selection == target.text }

    public init(stamp: InkStamp, target: InkStamp.Stop) {
        self.target = target
        self.choices = stamp.stops.map(\.text).shuffled()
    }

    public mutating func choose(_ key: String, in notebook: Notebook, record: (Mark) -> Bool) {
        guard !solved, choices.contains(key) else { return }
        if key == target.text && !notebook.spotted.contains(key) {
            // Keep every choice available after a failed append. A completed
            // stamp must agree with the progress in the saved notebook.
            guard record(Mark(key, "spot")) else { return }
        }
        selection = key
    }
}
