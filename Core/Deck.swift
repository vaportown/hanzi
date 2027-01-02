import Foundation

/// One prompt in a study session. The same text can be practiced in each skill
/// with an independent schedule.
public struct Flashcard: Hashable, Identifiable, Sendable {
    public let text: String
    public let skill: Skill
    public let isNew: Bool
    public var id: String { skill.rawValue + ":" + text }

    public init(_ text: String, _ skill: Skill, isNew: Bool = false) {
        self.text = text
        self.skill = skill
        self.isNew = isNew
    }
}

public struct DeckOptions: Sendable, Equatable {
    public enum Source: String, CaseIterable, Sendable {
        case walk, saved
    }

    /// One limit shared by every skill and source. Due reviews do not spend it.
    public var newPerDay: Int
    public var skills: Set<Skill>
    /// Include useful whole expressions in the beginner sequence. On the
    /// full walk, words wait until their individual characters have settled.
    public var words: Bool
    public var everyday: Bool
    public var source: Source
    public var prioritizeSaved: Bool
    public var startingWords: [String]
    public var writeTraditional: Bool

    public init(newPerDay: Int = 8, skills: Set<Skill> = [.read, .listen], words: Bool = true,
                source: Source = .walk, prioritizeSaved: Bool = true, startingWords: [String] = [],
                everyday: Bool = true, writeTraditional: Bool = false) {
        self.newPerDay = newPerDay
        self.skills = skills
        self.words = words
        self.everyday = everyday
        self.source = source
        self.prioritizeSaved = prioritizeSaved
        self.startingWords = startingWords
        self.writeTraditional = writeTraditional
    }

    /// Shared glyphs have one writing schedule. Changed glyphs keep the
    /// original bookmark key but have separate Simplified and Traditional dates.
    public func writingSkill(for text: String, in library: Library) -> Skill {
        writeTraditional && library.supportsForms && Scripts.traditional(text) != text ? .writeTraditional : .write
    }

    /// A filter on the session only. Switching back to the full walk must
    /// restore the very same review dates. Explicit saves always stay in scope.
    public func includes(_ text: String, saved: Set<String>) -> Bool {
        if saved.contains(text) { return true }
        return source == .walk && (!everyday || Deck.members.contains(text) || startingWords.contains(text))
    }
}

public enum Deck {
    /// Learn useful chunks directly. A rider can learn 行李 without first
    /// studying 行 as a trade and 李 as a plum. Only keys in the reader belong here.
    public static let everyday: [String] = """
    米 饭 你 好 你好 水 一 车
    我 要 不 是 请 问 请问 谢谢
    这 这里 哪 哪里 有 没 没有 吗
    人 个 一个 吃 米饭 去 在 车站
    二 两 两个 多 少 钱 多少钱 不要
    到 上 下 上车 下车 左 右 走
    三 四 五 六 七 八 九 十
    来 回 路 口 路口 直走 左转 右转
    看 听 说 什么 听不懂 再 慢 可以吗
    杯 一杯 茶 热 冰 冰水 热水 不用
    出 进 出口 入口 这边 那 那边 里
    大 小 份 一份 面 碗 一碗 牛肉面
    点 分 半 现在 今天 明天 早上 晚上
    等 等一下 会 能 用 可以 不用了 再见
    买 票 买票 车票 地铁 地铁站 公交车 站
    菜 菜单 鸡蛋 牛肉 猪肉 鱼 汤 水饺
    零 百 千 元 块 现金 付 找 零钱
    前 后 前面 后面 左边 右边 对面 旁边
    叫 谁 他 她 我们 他们 名字 认识
    想 喝 奶 牛奶 咖啡 奶茶 糖 两杯
    门 开 关 楼 电梯 楼梯 厕所 洗手间
    医院 医生 诊所 挂号 药店 急诊 头痛 痛
    帮 怎么 中文 英文 写 写下来 看不懂 对不起
    没关系 不客气 不好意思 没事 对啊 错 懂 知道
    坐 换 换乘 下一站 进站 出站 我还没到
    好吃 好喝 辣 不辣 少辣 加 饱 吃饭
    家 回家 外 里面 外面 过 走路 过马路
    几 号 早 晚 昨天 上午 中午 下午
    时间 什么时候 小时 分钟 周末 早安 晚安 每
    手机 电话 打车 出租车 地址 司机 远 近
    打包 结账 买单 信用卡 太贵了 超市 商店 袋
    火车 火车站 高铁 站台 飞机 机场 行李 护照
    做 工作 上班 下班 公司 同学 朋友 老师
    很 也 真 太 还 还有 还是 的 了
    蛋炒饭 炒饭 加饭 找零 发票 卡 还没 晚点
    早餐 午饭 晚饭 餐厅 包子 面包 面条 筷子
    药 药房 门诊 护士 头 手 疼 头疼
    南 北 东 西 地图 马路 红绿灯 小心
    先 先别 给 让 一起 次 以后
    爸爸 妈妈 孩子 家人 生日 生日快乐 喜欢 爱
    快 停 往 从 向 带 接 送
    水果 苹果 香蕉 豆浆 果汁 绿茶 鸡肉 甜
    天 年 月 日 长 久 最 第 以前
    红 绿 白 黑 高 低 新 干净 纸巾
    学 学生 书 读 字 笔 纸 电脑 上网
    天气 雨 下雨 雨伞 冷 风 晴天
    旅馆 房间 公园 市场 银行 书店 东西 丢 报警
    山 木 树 花 海 河 桥
    女儿 儿子 小孩 快乐 高兴 真的 一样 说中文
    """.split(whereSeparator: \.isWhitespace).map(String.init)
    fileprivate static let members = Set(everyday)
    public static let everydayCharacters = everyday.filter { $0.count == 1 }

    /// Due reviews first, oldest due date first across skills, then new cards.
    public static func queue(_ notebook: Notebook, in library: Library, options: DeckOptions,
                             at now: Date = .now, calendar: Calendar = .current) -> [Flashcard] {
        var due = [(Date, Flashcard)]()
        for skill in Skill.allCases where options.skills.contains(skill.isWriting ? .write : skill) {
            let dates = notebook.practicing(skill)
            for text in notebook.due(at: now, in: library, skill: skill) {
                guard options.includes(text, saved: notebook.saved) else { continue }
                if skill.isWriting && (text.count != 1 || skill != options.writingSkill(for: text, in: library)) { continue }
                due.append((dates[text] ?? now, Flashcard(text, skill)))
            }
        }
        due.sort { ($0.0, $0.1.id) < ($1.0, $1.1.id) }
        return due.map(\.1) + fresh(notebook, in: library, options: options, at: now, calendar: calendar)
    }

    /// A change of deck or skill never refills today's allowance. The optional
    /// extra block is one deliberate request, independent of earlier sessions.
    public static func fresh(_ notebook: Notebook, in library: Library, options: DeckOptions,
                             at now: Date = .now, calendar: Calendar = .current, extra: Int? = nil) -> [Flashcard] {
        let used = Skill.allCases.reduce(0) { $0 + notebook.introducedToday($1, at: now, calendar: calendar) }
        let budget = min(100, max(0, extra ?? (max(0, options.newPerDay) - used)))
        guard budget > 0 else { return [] }
        let reading = notebook.practicing(.read)
        let saved = notebook.saved
        let prioritize = options.prioritizeSaved || options.source == .saved
        let bookmarks = (prioritize || options.everyday) && !saved.isEmpty
            ? library.order.filter { saved.contains($0) } : []
        // Keep the same eligible texts across skills. Priority changes the
        // order of saved cards, never their membership in the beginner set.
        let order: [String]
        if options.source == .saved {
            order = bookmarks
        } else if options.everyday {
            let basics = options.words ? everyday : everydayCharacters
            var seen = Set<String>()
            let topical = options.startingWords + basics
            let entries = prioritize ? bookmarks + topical : topical + bookmarks
            order = entries.filter { seen.insert($0).inserted }
        } else {
            order = bookmarks.isEmpty ? library.order : bookmarks + library.order.filter { !saved.contains($0) }
        }
        // Listening and multi-character expansion follow graduated readings.
        let graduated = reading.keys.contains { notebook.settled($0) }
        var piles = [Skill: [String]]()
        if options.skills.contains(.read) {
            if options.everyday || options.source == .saved {
                piles[.read] = Array(order.lazy.filter { library.items[$0] != nil && reading[$0] == nil }.prefix(budget))
            } else {
                var picks = Array(bookmarks.filter { reading[$0] == nil }.prefix(budget))
                for key in options.startingWords where picks.count < budget {
                    guard library.items[key] != nil, reading[key] == nil, !picks.contains(key) else { continue }
                    picks.append(key)
                }
                let priority = Set(picks)
                let characters = library.characters.lazy.filter { reading[$0] == nil && !priority.contains($0) }
                let candidates = options.words && graduated ? library.order : []
                let words = candidates.lazy.filter { text in
                    guard text.count > 1, reading[text] == nil,
                          !priority.contains(text), library.items[text]?.kind == .word else { return false }
                    return text.allSatisfy { notebook.settled(String($0)) }
                }
                var c = characters.makeIterator(), w = words.makeIterator()
                while picks.count < budget {
                    let a = c.next(), b = w.next()
                    if a == nil && b == nil { break }
                    if let a { picks.append(a) }
                    if let b { picks.append(b) }
                }
                piles[.read] = picks
            }
        }
        if graduated && options.skills.contains(.listen) {
            let known = notebook.practicing(.listen)
            piles[.listen] = Array(order.lazy.filter { text in
                known[text] == nil && notebook.settled(text) && library.items[text] != nil
            }.prefix(budget))
        }
        let mixed = options.skills.contains(.read) && options.skills.contains(.write)
        if options.skills.contains(.write) {
            // Start with characters the learner reads. A dedicated writing
            // session also offers familiar shapes on the very first day.
            let eligible = order.filter { key in
                key.count == 1 && library.strokes[key] != nil &&
                    notebook.lastReview(of: key, skill: options.writingSkill(for: key, in: library)) == nil
            }
            var ready = eligible.filter { notebook.settled($0) }
            ready += eligible.filter { reading[$0] != nil && !notebook.settled($0) }
            if !mixed {
                let starters = ["一", "二", "人", "大", "十", "木", "口", "三", "上", "下"]
                let permitted = Set(eligible)
                ready += eligible.filter { (prioritize && saved.contains($0)) || notebook.seen.contains($0) }
                ready += starters.filter(permitted.contains)
                ready += eligible
            }
            var seen = Set<String>()
            let limit = mixed && piles[.read]?.isEmpty == false ? (budget + 3) / 4 : budget
            piles[.write] = Array(ready.filter { seen.insert($0).inserted }.prefix(limit))
        }
        // Take turns. Reverse the secondary skills on alternate rounds so
        // writing gets a turn in a five-card session. Empty piles cost nothing.
        let cycle: [Skill] = [.read, .listen, .write, .read, .write, .listen]
        var cards = [Flashcard]()
        let introduced = Skill.allCases.reduce(0) { $0 + notebook.practicing($1).count }
        var offset = budget < 3 ? introduced : used
        if mixed && !graduated && budget >= 3 { offset = 0 }
        while cards.count < budget {
            guard let step = cycle.indices.first(where: {
                !(piles[cycle[(offset + $0) % cycle.count]]?.isEmpty ?? true)
            }) else { break }
            offset += step
            let skill = cycle[offset % cycle.count]
            if let key = piles[skill]?.removeFirst() {
                let selected = skill == .write ? options.writingSkill(for: key, in: library) : skill
                cards.append(Flashcard(key, selected, isNew: true))
            }
            offset += 1
        }
        // On day one, separate the first reading from its writing prompt
        // by two other cards. This uses a place inside the shared allowance.
        if mixed, cards.count >= 4, !cards.contains(where: { $0.skill.isWriting }),
           let first = cards.prefix(3).first(where: {
               $0.skill == .read && $0.text.count == 1 &&
               notebook.lastReview(of: $0.text, skill: options.writingSkill(for: $0.text, in: library)) == nil
           }), let index = cards.firstIndex(of: first), index + 3 < budget {
            if cards.count == budget { cards.removeLast() }
            cards.insert(Flashcard(first.text, options.writingSkill(for: first.text, in: library), isNew: true),
                         at: min(index + 3, cards.count))
        }
        return cards
    }

    /// Keep the current order when sync or another page grades a card.
    /// An explicitly requested extra block retains its own allowance. A
    /// long-interval review belongs to a later session.
    public static func remaining(_ pending: [Flashcard], notebook: Notebook, options: DeckOptions,
                                 extra: Set<String> = [], at now: Date = .now,
                                 calendar: Calendar = .current) -> [Flashcard] {
        let used = Skill.allCases.reduce(0) { $0 + notebook.introducedToday($1, at: now, calendar: calendar) }
        var left = max(0, min(100, options.newPerDay) - used)
        return pending.filter { card in
            guard options.includes(card.text, saved: notebook.saved) else { return false }
            let due = notebook.nextReview(of: card.text, skill: card.skill)
            if !card.isNew { return due.map { $0 <= now.addingTimeInterval(20 * 60) } ?? false }
            guard due == nil else { return false }
            if extra.contains(card.id) { return true }
            guard left > 0 else { return false }
            left -= 1
            return true
        }
    }
}

/// Character counts for the notebook. Each side has its own denominator.
/// A saved phrase, an ungraded reveal, or a practice trace adds no evidence.
public struct CharacterProgress: Equatable, Sendable {
    public struct Counts: Equatable, Sendable {
        public fileprivate(set) var started = 0
        public fileprivate(set) var inReview = 0
    }

    public private(set) var reading = Counts()
    public private(set) var writing = Counts()
    public private(set) var both = 0
    public var readingOnly: Int { reading.inReview - both }

    public init(_ notebook: Notebook, in library: Library, traditional: Bool) {
        let options = DeckOptions(writeTraditional: traditional)
        for key in library.characters {
            let skill = options.writingSkill(for: key, in: library)
            let reads = notebook.settled(key)
            let writes = notebook.settled(key, skill: skill)
            if notebook.lastReview(of: key) != nil { reading.started += 1 }
            if notebook.lastReview(of: key, skill: skill) != nil { writing.started += 1 }
            if reads { reading.inReview += 1 }
            if writes { writing.inReview += 1 }
            if reads && writes { both += 1 }
        }
    }
}
