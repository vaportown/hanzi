import Foundation

public struct Clipping: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public let date: Date
    public let text: String

    public init?(_ text: String, at date: Date = .now, id: UUID = UUID()) {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, clean.count <= 1_200, clean.utf8.count <= 16_384 else { return nil }
        self.id = id
        self.date = date
        self.text = clean
    }
}

/// This file lives outside the journal, iCloud Documents and exported backups.
/// It can contain text only after a deliberate "Keep on this device" action.
public struct LocalReading: Codable, Equatable, Sendable {
    private let version: Int
    public var progress: ReadingProgress
    public private(set) var clippings: [Clipping]

    public init() {
        version = 1
        progress = ReadingProgress()
        clippings = []
    }

    public mutating func keep(_ clipping: Clipping) {
        clippings.removeAll { $0.text == clipping.text || $0.id == clipping.id }
        clippings.insert(clipping, at: 0)
    }

    public mutating func update(_ clipping: Clipping, with revision: Clipping) {
        guard let i = clippings.firstIndex(of: clipping),
              let next = Clipping(revision.text, at: clipping.date, id: clipping.id) else { return }
        clippings[i] = next
    }

    public mutating func remove(_ clipping: Clipping) {
        clippings.removeAll { $0.id == clipping.id }
    }

    /// Adds kept excerpts from `old` to `directory`. Two records of the same
    /// passages can't be combined, so the reading record comes along when
    /// `directory` has none, or when `preferred` says `old` was the notebook
    /// in use. The record it replaces is kept beside it as prior-reading.json.
    public static func fold(_ old: URL, into directory: URL, preferred: Bool = false) throws {
        let source = try LocalReading(directory: old)
        var target = try LocalReading(directory: directory)
        let before = target
        if preferred, source.progress != ReadingProgress(), target.progress != ReadingProgress(),
           source.progress != target.progress {
            let file = Self.file(directory)
            let prior = file.deletingLastPathComponent().appendingPathComponent("prior-reading.json")
            if !FileManager.default.fileExists(atPath: prior.path) {
                try FileManager.default.copyItem(at: file, to: prior)
            }
            target.progress = source.progress
        }
        for clipping in source.clippings
        where !target.clippings.contains(where: { $0.id == clipping.id || $0.text == clipping.text }) {
            target.clippings.append(clipping)
        }
        if target.progress == ReadingProgress() { target.progress = source.progress }
        if target != before { try target.write(to: directory) }
    }

    private static func file(_ folder: URL) -> URL {
        folder.appendingPathComponent("OnDevice", isDirectory: true).appendingPathComponent("reading.json")
    }

    public init(directory: URL) throws {
        let file = Self.file(directory)
        guard FileManager.default.fileExists(atPath: file.path) else { self.init(); return }
        let content = try Data(contentsOf: file)
        let saved = try JSONDecoder().decode(LocalReading.self, from: content)
        guard saved.version == 1 else { throw NotebookError.unreadable }
        self = saved
    }

    public func write(to directory: URL) throws {
        let file = Self.file(directory)
        var local = file.deletingLastPathComponent()
        let manager = FileManager.default
        try manager.createDirectory(at: local, withIntermediateDirectories: true)
        var attributes = URLResourceValues()
        attributes.isExcludedFromBackup = true
        try local.setResourceValues(attributes)
        let bytes = try JSONEncoder().encode(self)
        #if os(iOS)
        try bytes.write(to: file, options: [.atomic, .completeFileProtection])
        #else
        try bytes.write(to: file, options: .atomic)
        #endif
    }
}
