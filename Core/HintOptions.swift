import Foundation

/// Reading support is opt-in at the point of use. The last two requests are
/// separate from the cue sequence, even in the one-step-at-a-time layout.
public enum Clue: String, CaseIterable, Identifiable, Codable, Sendable {
    case association, parts, picture, example, neighbors, print, rhythm, sound, pinyin, meaning

    public var id: Self { self }
    public var tellsAnswer: Bool { self == .pinyin || self == .meaning }
}

public struct HintOptions: Equatable, Sendable {
    public private(set) var order: [Clue]
    public private(set) var disabled: Set<Clue>

    /// Preserve the user's order if another version adds or removes a cue.
    public init(_ storage: String = "") {
        var order = [Clue]()
        var disabled = Set<Clue>()
        for token in storage.split(separator: ",") {
            let off = token.first == "-"
            guard let item = Clue(rawValue: String(off ? token.dropFirst() : token)),
                  !order.contains(item) else { continue }
            order.append(item)
            if off { disabled.insert(item) }
        }
        self.order = order + Clue.allCases.filter { !order.contains($0) }
        self.disabled = disabled
    }

    public var storage: String {
        order.map { (disabled.contains($0) ? "-" : "") + $0.rawValue }.joined(separator: ",")
    }

    public mutating func set(_ cue: Clue, enabled: Bool) {
        if enabled { disabled.remove(cue) } else { disabled.insert(cue) }
    }

    public mutating func earlier(_ cue: Clue) {
        guard !cue.tellsAnswer, let i = order.firstIndex(of: cue),
              let previous = order[..<i].lastIndex(where: { !$0.tellsAnswer }) else { return }
        order.swapAt(i, previous)
    }

    public func offered(among available: Set<Clue>) -> [Clue] {
        order.filter { available.contains($0) && !disabled.contains($0) }
    }

    public func next(among available: Set<Clue>, shown: Set<Clue>) -> Clue? {
        offered(among: available).first { !$0.tellsAnswer && !shown.contains($0) }
    }
}

public enum PrintFace: String, CaseIterable, Identifiable, Sendable {
    case sign, book, brush

    public var id: Self { self }
    public var title: String {
        switch self {
        case .sign: "Sign"
        case .book: "Book"
        case .brush: "Brush"
        }
    }

    /// Count completed reading attempts. Backgrounding the app, rotating a
    /// device or looking for a clue should never change a card's typeface.
    public static func choose(_ text: String, in notebook: Notebook, mix: Bool) -> Self {
        guard mix else { return .sign }
        let count = notebook.marks.lazy.filter { $0.text == text && $0.action == Skill.read.action }.count
        return allCases[count % allCases.count]
    }
}
