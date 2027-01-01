import Foundation

public struct StudyPreferences: Codable, Sendable, Equatable {
    public enum Speech: String, Codable, CaseIterable, Sendable {
        case mainland = "zh-CN", taiwan = "zh-TW"
    }
    public var order = ReadingOrder.simplified
    public var speech = Speech.mainland
    public var showZhuyin = false
    public var taiwanUsage = true
    public var writeTraditional = false

    public init() {}

    public mutating func chooseTaiwan() {
        order = .taiwan
        speech = .taiwan
        taiwanUsage = true
    }
}

public struct FormPractice: Codable, Equatable, Sendable {
    public struct Evidence: Codable, Equatable, Sendable {
        public private(set) var independent = 0
        public private(set) var misses = 0
        public private(set) var helped = 0
        public private(set) var contrast = false
        private var consecutive = 0
        private var previousDay: Date?
        public private(set) var lastAttempt: Date?

        fileprivate mutating func record(_ result: Recall?, assisted: Bool, at date: Date, calendar: Calendar) {
            lastAttempt = date
            guard !assisted, let result else { helped += 1; return }
            guard previousDay.map({ !calendar.isDate($0, inSameDayAs: date) }) ?? true else { return }
            previousDay = date
            if result == .again {
                misses += 1
                consecutive = 0
                if misses >= 2 { contrast = true }
            } else {
                independent += 1
                consecutive += 1
                if consecutive >= 2 { contrast = false; misses = 0 }
            }
        }
    }

    private var encounters = [String: Evidence]()
    private var turns = [String: Int]()
    public init() {}

    public func evidence(for glyph: String) -> Evidence? { encounters[glyph] }
    public var contrasts: [String] { encounters.filter { $0.value.contrast }.keys.sorted() }

    public func firstComparison(_ key: String, shown: String, hasPriorGrade: Bool) -> Bool {
        key != shown && hasPriorGrade && encounters[shown] == nil
    }

    /// The first encounter with a changed form on an already graded card
    /// is a comparison only. Neither a preview nor a hint consumes a turn.
    public func face(_ key: String, traditional: String, order: ReadingOrder, hasPriorGrade: Bool) -> FormTurn {
        guard key != traditional, order != .simplified else {
            return FormTurn(text: key, preview: false)
        }
        let count = turns[key, default: 0]
        let chooseTraditional = order == .taiwan ? count % 3 != 2 : count.isMultiple(of: 2)
        let face = chooseTraditional ? traditional : key
        return FormTurn(text: face, preview: firstComparison(key, shown: face, hasPriorGrade: hasPriorGrade))
    }

    public mutating func record(_ key: String, shown: String, result: Recall?, assisted: Bool,
                                at date: Date = .now, calendar: Calendar = .current) {
        encounters[shown, default: Evidence()].record(result, assisted: assisted, at: date, calendar: calendar)
        if !assisted && result != nil { turns[key, default: 0] += 1 }
    }
}

public struct FormTurn: Equatable, Sendable {
    public var text: String
    public var preview: Bool
    public init(text: String, preview: Bool) { self.text = text; self.preview = preview }
}

/// All study supplements are local. Private progress has a separate directory
/// and independent deletion. Failed reads must never be replaced by defaults.
public enum DeviceFiles {
    public static func read<T: Decodable>(_ type: T.Type, in directory: URL, file: String) throws -> T? {
        let url = directory.appendingPathComponent(file)
        do {
            return try JSONDecoder().decode(type, from: Data(contentsOf: url))
        } catch CocoaError.fileReadNoSuchFile { return nil }
    }

    public static func write<T: Encodable>(_ value: T, in directory: URL, file: String) throws {
        let fm = FileManager.default
        var folder = directory
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        var flags = URLResourceValues()
        flags.isExcludedFromBackup = true
        try folder.setResourceValues(flags)
        let data = try JSONEncoder().encode(value)
        let url = directory.appendingPathComponent(file)
        #if os(iOS)
        try data.write(to: url, options: [.atomic, .completeFileProtection])
        // The simulator writes on the Mac's filesystem. It omits the
        // hardware protection class even when this write succeeds.
        #if !targetEnvironment(simulator)
        let properties = try fm.attributesOfItem(atPath: url.path)
        guard properties[.protectionKey] as? FileProtectionType == .complete else {
            throw CocoaError(.fileWriteNoPermission)
        }
        #endif
        #else
        try data.write(to: url, options: .atomic)
        #endif
    }
}
