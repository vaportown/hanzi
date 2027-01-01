import Foundation

/// The target position stays attached to the recording. It distinguishes the
/// first 还 from the second one, even if a word contains both pronunciations.
public struct WordOccurrence: Equatable, Sendable {
    public let text: String
    public let index: Int
    public init(text: String, index: Int) { self.text = text; self.index = index }
}

public struct ListeningPrompt: Equatable, Sendable {
    public let spoken: String
    public let focus: String
    public let occurrence: WordOccurrence?

    /// Some glosses name the character as part of a word. On a listening
    /// prompt the printed answer stays hidden, including in VoiceOver.
    public static func meaningClue(_ sense: String, hiding target: String) -> String {
        guard !target.isEmpty else { return sense }
        return sense.replacingOccurrences(of: target, with: "〇")
    }
}

extension Library {
    /// A dictionary's first example can teach the wrong use of a familiar
    /// character, such as 去 in 去冰. Prefer a short phrase in its everyday
    /// sense, then the starter words in study order. Leave the full index
    /// intact for saved contexts, other readings, and deliberate browsing.
    static let preferredUses = [
        "是": "这是谁", "去": "我也想去", "在": "我在路上", "吃": "吃饭", "二": "二十块", "三": "三元",
        "四": "四元", "五": "五元", "六": "六元", "七": "七元", "八": "八元", "九": "九元",
        "十": "十元", "来": "请进来", "慢": "请说慢一点", "大": "大碗", "小": "小碗", "点": "点菜",
        "半": "七点半", "会": "我会说一点中文", "能": "能便宜点吗", "鱼": "鱼肉", "汤": "鸡汤", "百": "一百",
        "千": "一千", "元": "一元", "块": "十五块", "付": "付款", "叫": "你叫什么名字", "谁": "这是谁",
        "想": "你想喝什么", "糖": "无糖", "门": "大门", "开": "开门", "关": "关门", "帮": "请帮我一下",
        "错": "走错了", "坐": "这里可以坐吗", "饱": "吃饱", "几": "现在几点", "号": "一号线", "每": "每天",
        "近": "附近", "袋": "一袋", "做": "做饭", "很": "很好", "也": "我也想去", "的": "谁的",
        "还": "还没", "南": "南门", "北": "北门", "东": "东门", "西": "西门", "给": "请给我一杯水",
        "让": "让一让", "次": "下次再见", "爱": "爱好", "快": "机场快线", "停": "停车", "往": "一直往前走",
        "从": "从哪里上车", "向": "方向", "带": "带走", "接": "接人", "送": "送到", "甜": "甜点",
        "年": "新年", "长": "很长", "久": "好久不见", "最": "最高", "第": "第一笔", "白": "白色",
        "黑": "黑色", "低": "最低", "新": "新年", "学": "学生", "读": "读书", "字": "汉字",
        "笔": "毛笔", "风": "大风", "丢": "我的包丢了", "山": "山上", "木": "树木", "树": "树木",
        "花": "花店", "海": "海边", "河": "河边", "桥": "天桥"
    ]

    private static let starterUses: [String: [String]] = {
        var uses = preferredUses.mapValues { [$0] }
        for term in Deck.everyday where term.count > 1 {
            for glyph in Set(term.map(String.init)) where preferredUses[glyph] != term {
                uses[glyph, default: []].append(term)
            }
        }
        return uses
    }()

    public func teachingUses(of key: String, basicsOnly: Bool = false) -> [String] {
        let list = uses[key] ?? []
        let first = (Self.starterUses[key] ?? []).filter { list.contains($0) }
        if basicsOnly && Deck.everydayCharacters.contains(key) { return first }
        return first + list.filter { !first.contains($0) }
    }

    /// Prefer short words in the library's teaching order. An optional
    /// headword example must use the reading we are actually practicing.
    public func example(for letter: String, reading: String? = nil, meaning: String? = nil,
                        excluding: String? = nil, printed: String? = nil, traditional: Bool = false,
                        taiwanVoice: Bool = false) -> WordOccurrence? {
        guard let base = items[letter] else { return nil }
        let target = reading ?? (taiwanVoice ? base.taiwanReading : base.reading)
        for key in teachingUses(of: letter) where key != excluding {
            guard (2...6).contains(key.count) || key == Self.preferredUses[letter] else { continue }
            guard let item = items[key] else { continue }
            if excluding == nil, item.kind == .idiom, Deck.everydayCharacters.contains(letter) { continue }
            let sounds = taiwanVoice ? item.taiwanReading.split(separator: " ").map(String.init) : item.syllables
            let shown = traditional ? item.traditional : item.text
            if let i = item.letters.indices.first(where: { i in
                guard item.letters[i] == letter, sounds.indices.contains(i), sounds[i] == target else { return false }
                if let printed, String(shown.dropFirst(i).prefix(1)) != printed { return false }
                guard let meaning else { return true }
                let sense = self.meaning(of: item, at: i)
                // 米 has two dictionary senses. Its first example 米饭
                // should be available on a standalone card. In context,
                // keep an exact match so a distance never suggests food.
                return sense == meaning || (excluding == nil && meaning == items[letter]?.meaning &&
                                             meaning.hasPrefix(sense + ", "))
            }) {
                return WordOccurrence(text: key, index: i)
            }
        }
        return nil
    }

    /// Give words with the same sound a discriminating oral context. A few
    /// bound forms are always unstressed in this edition. Retain that sound
    /// in the prompt and show that word's pronunciation on the answer.
    public func listeningPrompt(for key: String) -> ListeningPrompt {
        let spoken = Self.spokenContexts[key] ?? key
        guard key.count == 1, let entry = items[key] else {
            return ListeningPrompt(spoken: spoken, focus: spoken == key ? "What did you hear?" : "Which word fits the line?",
                                   occurrence: nil)
        }
        if let phrase = ["冷": "今天很冷", "远": "有点远", "快": "他走得很快"][key] {
            return ListeningPrompt(spoken: phrase, focus: "Listen for the last character.",
                                   occurrence: WordOccurrence(text: phrase, index: phrase.count - 1))
        }
        if let phrase = ["它": "它是一只猫。", "他": "他是我哥哥。", "她": "她是我姐姐。"][key] {
            return ListeningPrompt(spoken: phrase, focus: "Listen for the first character.",
                                   occurrence: WordOccurrence(text: phrase, index: 0))
        }
        let options = teachingUses(of: key).compactMap { items[$0] }.filter {
            $0.text.count <= 7 && Self.spokenContexts[$0.text] == nil
        }
        for matchReading in [true, false] {
            for item in options {
                let sounds = item.syllables, letters = item.letters
                for i in letters.indices where letters[i] == key && (!matchReading || sounds[i] == entry.reading) {
                    let position = i == 0 ? "first character" : i == letters.count - 1 ? "last character" : "character number \(i + 1)"
                    return ListeningPrompt(spoken: item.text, focus: "Listen for the \(position).",
                                           occurrence: WordOccurrence(text: item.text, index: i))
                }
            }
        }
        return ListeningPrompt(spoken: key, focus: "Which spellings can you think of?", occurrence: nil)
    }

    private static let spokenContexts = [
        "闸机": "刷卡过闸机。", "炸鸡": "我想吃炸鸡。", "街道": "这条街道很长。", "接到": "接到电话。",
        "他们": "他们是我爸爸和哥哥。", "她们": "她们是我妈妈和姐姐。", "它们": "它们是两只猫。",
        "张老师": "张老师，弓长张。", "章老师": "章老师，立早章。",
        "木字旁": "树木的木，木字旁。", "目字旁": "目标的目，目字旁。"
    ]
}

/// Lexical tone contours, independent of pinyin spelling. An erhua suffix
/// belongs to the previous syllable and doesn't get its own beat.
public enum Tone: Int, CaseIterable, Sendable {
    case light, level, rising, low, falling

    public init(_ syllable: String) {
        let marks = syllable.decomposedStringWithCanonicalMapping.unicodeScalars
        if marks.contains("\u{304}") { self = .level }
        else if marks.contains("\u{301}") { self = .rising }
        else if marks.contains("\u{30C}") { self = .low }
        else if marks.contains("\u{300}") { self = .falling }
        else { self = .light }
    }

    public static func beats(_ reading: String) -> [Tone] {
        reading.split(separator: " ").filter { $0 != "r" }.map { Tone(String($0)) }
    }

    public var name: String {
        switch self {
        case .light: "light"
        case .level: "high and level"
        case .rising: "rising"
        case .low: "low, dipping"
        case .falling: "falling"
        }
    }
}

/// Recurring memory cues, assigned to specific readings or a documented
/// meaning component. They are associations, never claims about origins.
public enum Association: String, CaseIterable, Sendable {
    case water, heat, meal, heart, words, sight, light, hand, shelter, tree
    case journey, waiting, returnTrip, stopping, open, family, money, time

    case music, delivery

    private static let meanings: [String: Association] = [
        "氵": .water, "火": .heat, "饣": .meal, "忄": .heart, "讠": .words, "目": .sight,
        "日": .light, "扌": .hand, "木": .tree, "辶": .journey, "足": .journey, "贝": .money
    ]

    public static func cue(for text: String, in library: Library, context: String? = nil,
                           at index: Int? = nil) -> Association? {
        if text.count == 1, let context, let term = library.items[context],
           let offset = term.position(of: text, at: index) {
            let sound = term.syllables[offset]
            if text == "还" {
                if sound == "huán" { return .returnTrip }
                return library.meaning(of: term, at: offset) == "still" ? .waiting : nil
            }
            if text == "别", library.meaning(of: term, at: offset).contains("don’t") { return .stopping }
            if text == "饭", library.meaning(of: term, at: offset) == "cooked rice" { return .meal }
            if text == "米", library.meaning(of: term, at: offset) == "rice" { return .meal }
            // Suppress a default that may be about a different sense.
            guard sound == library.items[text]?.reading,
                  library.meaning(of: term, at: offset) == library.items[text]?.meaning else { return nil }
        }
        if let cue = Self.index[text] { return cue }
        guard let part = library.forms[text]?.parts.first(where: { $0.role == .meaning }) else { return nil }
        return meanings[part.symbol]
    }
}

extension Tone {
    /// A short tactile mnemonic for a citation tone. This does not model
    /// speech duration, pitch in a particular voice, or tone sandhi.
    public var touchPattern: [Double] {
        switch self {
        case .level: [0.55, 0.55]
        case .rising: [0.25, 0.65]
        case .low: [0.46, 0.17, 0.53]
        case .falling: [0.75, 0.21]
        case .light: [0.18]
        }
    }
}

/// A character can have a different sound or sense in the saved line.
/// Keep that position on both sides of the card. The schedule remains
/// keyed by term and skill, even if a different occurrence is saved later.
public struct CardContext: Equatable, Sendable {
    public let word: String
    public let index: Int
    public let reading: String
    public let meaning: String
    public let spoken: String
    public let instruction: String

    public func printed(key: String, face: String, order: ReadingOrder) -> String {
        let localized = Scripts.glyph(key, within: WordOccurrence(text: word, index: index))
        let traditional = key == localized ? order.traditional : face == localized
        return traditional ? Scripts.traditional(word) : word
    }
}

extension Library {
    public func readingExample(for key: String, in notebook: Notebook, within term: String? = nil) -> WordOccurrence? {
        if let term, let i = items[term]?.position(of: key, at: nil) {
            return WordOccurrence(text: term, index: i)
        }
        if let saved = cardContext(Flashcard(key, .read), in: notebook) {
            return WordOccurrence(text: saved.word, index: saved.index)
        }
        return example(for: key)
    }

    public func cardContext(_ card: Flashcard, in notebook: Notebook) -> CardContext? {
        let key = card.text
        guard key.count == 1, let entry = items[key], card.skill != .write else { return nil }
        if let pin = notebook.source(for: key), let scene = ReadingRoom.passage(pin.passage),
           let position = scene.lines[pin.line].occurrence(at: pin.offset, in: self),
           let word = items[position.text] {
            var spoken = position.text
            if card.skill == .listen, let phrase = Self.spokenContexts[position.text] {
                // Put the selected word first so counting from the start
                // works for the recording and the printed highlight.
                spoken = phrase.hasPrefix(position.text) ? phrase : position.text + "。" + phrase
            }
            return CardContext(word: position.text, index: position.index, reading: word.syllables[position.index],
                               meaning: meaning(of: word, at: position.index), spoken: spoken,
                               instruction: "Listen for character number \(position.index + 1).")
        }
        guard card.skill == .listen else { return nil }
        let prompt = listeningPrompt(for: key)
        guard let occurrence = prompt.occurrence else { return nil }
        let word = items[occurrence.text]
        let i = occurrence.index
        return CardContext(word: occurrence.text, index: i, reading: word?.syllables[i] ?? entry.reading,
                           meaning: word.map { meaning(of: $0, at: i) } ?? entry.meaning, spoken: prompt.spoken,
                           instruction: prompt.focus)
    }
}

/// Select a pair the reader can actually tell apart by ear. Prefer two
/// readings of the same character, then an editorial contrast, then a
/// neighboring expression. The two printed choices stay in the same order.
public struct ReadingPair: Sendable, Equatable {
    public let primary, other: String
    public let accent: String?

    let primaryIndex, otherIndex: Int?
    public var choices: [String] { [primary, other] }
    public func position(in word: String) -> Int? {
        word == primary ? primaryIndex : word == other ? otherIndex : nil
    }
}

extension Library {
    public func pair(for key: String, context: CardContext? = nil) -> ReadingPair? {
        guard let item = items[key] else { return nil }
        let target: String
        var comparisons = [String]()
        var accent: String?
        var targetIndex: Int?
        if key.count == 1 {
            let use = context.flatMap { c in
                items[c.word].map { WordOccurrence(text: $0.text, index: c.index) }
            } ?? example(for: key)
            target = use?.text ?? key
            targetIndex = use?.index
            let sound = context?.reading ?? item.reading
            let uses = (uses[key] ?? []).filter { $0.count <= 6 }
            let contrast = uses.filter { word in
                guard let row = items[word] else { return false }
                let syllables = row.syllables
                return row.letters.enumerated().contains { i, ch in ch == key && syllables[i] != sound }
            }
            comparisons += contrast
            comparisons += uses
            accent = key
        } else {
            target = key
            if let edited = ReadingRoom.passages.first(where: { $0.focus == key && !$0.heldOut })?.related {
                comparisons.append(edited)
            }
        }
        let nearby = near(target)
        comparisons += nearby.filter { !Set($0).isDisjoint(with: target) }
        comparisons += nearby
        func sound(_ word: String) -> String {
            (items[word]?.displayReading ?? "")
                .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
                .filter { !$0.isWhitespace }
        }
        let original = sound(target)
        guard let other = comparisons.first(where: { $0 != target && items[$0] != nil && sound($0) != original }) else { return nil }
        guard let accent, let left = items[target], let right = items[other],
              let first = left.position(of: accent, at: targetIndex),
              let second = right.position(of: accent, at: nil) else {
            return ReadingPair(primary: target, other: other, accent: nil, primaryIndex: nil, otherIndex: nil)
        }
        let syllables = right.syllables, letters = right.letters, current = left.syllables[first]
        let contrasting = letters.indices.first { letters[$0] == accent && syllables[$0] != current }
        return ReadingPair(primary: target, other: other, accent: accent,
                           primaryIndex: first, otherIndex: contrasting ?? second)
    }

    /// Build the exact left, right, or enclosing form from the character's
    /// strokes, preserving the original order and the visual proportions.
    public func component(of letter: String, index: Int) -> Brush? {
        guard let row = forms[letter], row.parts.indices.contains(index), let ink = strokes[letter] else { return nil }
        let target = row.parts[index]
        let outlines = target.strokes.sorted().compactMap { ink.indices.contains($0) ? ink[$0] : nil }
        guard !outlines.isEmpty else { return nil }
        let one = Part(symbol: target.symbol, strokes: Array(outlines.indices), role: target.role, hint: target.hint)
        return try? Brush(strokes: outlines, parts: [one])
    }
}

/// Keep the question and its answer together for one turn. A bookmark
/// edited here or on another device can change the next turn's context.
public struct StudyPrompt: Equatable, Sendable {
    public let card: Flashcard
    public let source: BookmarkSource?
    public let context: CardContext?
    public let lastReview: Date?

    public var traditional: String {
        Scripts.glyph(card.text, within: context.map { WordOccurrence(text: $0.word, index: $0.index) })
    }

    public init(_ card: Flashcard, in library: Library, notebook: Notebook) {
        self.card = card
        source = notebook.source(for: card.text)
        context = library.cardContext(card, in: notebook)
        lastReview = notebook.lastReview(of: card.text, skill: card.skill)
    }
}
