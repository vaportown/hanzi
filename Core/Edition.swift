import CryptoKit
import Foundation

public enum PackError: Error, Sendable, Equatable {
    case badManifest, damaged(String), incomplete, badStroke, download
}

struct Resource: Codable, Equatable, Sendable {
    let sha256: String
    let size: Int

    func check(_ bytes: Data, name: String) throws {
        guard bytes.count == size, Self.digest(bytes) == sha256 else { throw PackError.damaged(name) }
    }

    static func digest(_ bytes: Data) -> String {
        SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
    }
}

struct Edition: Decodable, Sendable {
    static let names = ["reader", "ink", "dictionary", "atlas"]
    let schema: Int
    let edition: Int
    let files: [String: Resource]

    static func decode(_ bytes: Data) throws -> Self {
        guard bytes.count <= 4096 else { throw PackError.badManifest }
        let manifest = try JSONDecoder().decode(Self.self, from: bytes)
        guard (1...2).contains(manifest.schema), manifest.edition > 0,
              Set(manifest.files.keys) == Set(names),
              manifest.files.values.allSatisfy({ file in
                  (1...16_777_216).contains(file.size) && file.sha256.utf8.count == 64 &&
                  file.sha256.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
              }) else { throw PackError.badManifest }
        return manifest
    }

    func library(using data: [String: Data]) throws -> Library {
        for name in Self.names {
            guard let part = data[name], let spec = files[name] else { throw PackError.incomplete }
            try spec.check(part, name: name)
        }
        let decoder = JSONDecoder()
        func decode<T: Decodable>(_ name: String) throws -> T {
            guard let part = data[name] else { throw PackError.incomplete }
            return try decoder.decode(T.self, from: part)
        }
        return try Library(edition: edition, reader: decode("reader"), dictionary: decode("dictionary"),
                           ink: decode("ink"), atlas: decode("atlas"), readerDigest: files["reader"]?.sha256)
    }
}

extension Library {
    static func validate(_ reader: ReaderFile, _ dictionary: DictionaryFile, _ ink: StrokeFile,
                         _ atlas: AtlasFile) throws {
        let entries = reader.entries
        let guides = reader.collections
        let places = reader.places
        let forms = dictionary.forms
        let characters = Set(entries.filter { $0.kind == .character }.map(\.text))
        let words = places.flatMap(\.words)
        let phrases = places.flatMap(\.phrases)
        let sayings = guides.flatMap(\.terms)
        let all = words + phrases + sayings
        let terms = Set(all)
        guard !places.isEmpty, !guides.isEmpty, !entries.isEmpty, entries.count <= 30_000,
              characters.contains("饭"), terms.isSuperset(of: ["米饭", "蛋炒饭"]),
              Set(places.map(\.id)).count == places.count, Set(guides.map(\.id)).count == guides.count,
              entries.count == Set(entries.map(\.text)).count,
              terms.count == all.count, Set(entries.map(\.text)) == characters.union(terms),
              Set(entries.filter { $0.kind == .idiom }.map(\.text)) ==
                Set(guides.filter { $0.kind == nil }.flatMap(\.terms)),
              Set(entries.filter { $0.kind == .figure }.map(\.text)) ==
                Set(guides.filter(\.figurative).flatMap(\.terms)),
              guides.allSatisfy({ $0.kind == nil || $0.kind == .figure }),
              Set(entries.filter { $0.kind == .phrase }.map(\.text)) == Set(phrases),
              Set(entries.filter { $0.kind == .word }.map(\.text)) == Set(words),
              characters == Set(all.joined().map(String.init)),
              characters == Set(forms.keys), characters == Set(ink.strokes.keys),
              guides.allSatisfy({ !$0.terms.isEmpty && !$0.title.isEmpty }),
              places.allSatisfy({ place in !place.words.isEmpty && !place.phrases.isEmpty && !place.title.isEmpty &&
                  characters.contains(place.focus) && place.terms.contains(where: { term in term.contains(place.focus) })
              }) else { throw PackError.incomplete }
        for item in entries {
            guard (1...16).contains(item.text.count), !item.meaning.isEmpty, !item.note.isEmpty,
                  item.reading.count <= 160, item.meaning.count <= 100, item.note.count <= 400,
                  item.text.unicodeScalars.allSatisfy({ (0x3400...0x9fff).contains($0.value) }),
                  item.text.count == item.syllables.count, (item.kind == .character) == (item.text.count == 1),
                  (item.history == nil) == (item.source == nil), item.told == nil || item.history != nil,
                  item.history?.count ?? 0 <= 600, item.source?.count ?? 0 <= 24 else { throw PackError.incomplete }
            if let lines = item.atlasLines {
                guard (2...3).contains(lines.count), lines.allSatisfy({ (1...4).contains($0.count) }),
                      lines.joined() == item.text else { throw PackError.incomplete }
            }
            if let senses = item.senses {
                guard senses.count == item.text.count, senses.allSatisfy({ $0.count <= 100 })
                else { throw PackError.incomplete }
            }
            guard item.literal != true || item.kind == .word || item.kind == .phrase
            else { throw PackError.incomplete }
            if item.readsInPieces {
                // Every piece needs a gloss, and a figurative expression also needs a use.
                guard item.kind != .figure || item.example != nil, let senses = item.senses,
                      senses.allSatisfy({ !$0.isEmpty }) else { throw PackError.incomplete }
            }
            if let example = item.example {
                guard example.sentence.contains(item.text), example.sentence.count <= 120,
                      (1...300).contains(example.translation.count)
                else { throw PackError.incomplete }
            }
        }
        for (text, form) in forms {
            guard let lines = ink.strokes[text], (1...64).contains(lines.count),
                  !form.parts.isEmpty, dictionary.labels[form.radical] != nil,
                  form.parts.flatMap(\.strokes).sorted() == Array(lines.indices),
                  form.parts.allSatisfy({ !$0.strokes.isEmpty && ($0.hint?.count ?? 0) <= 240 &&
                      ($0.role == .remainder || dictionary.labels[$0.symbol] != nil) }),
                  lines.allSatisfy({ !$0.isEmpty && $0.utf8.count <= 4096 }) else { throw PackError.badStroke }
        }
        guard (3...256).contains(atlas.width), atlas.cells.count.isMultiple(of: atlas.width),
              atlas.cells.count <= terms.count + atlas.width, Set(atlas.cells.filter { !$0.isEmpty }) == terms,
              atlas.cells.filter({ !$0.isEmpty }).count == terms.count, Set(atlas.neighborhoods.keys) == terms
        else { throw PackError.incomplete }
        for (term, grid) in atlas.neighborhoods {
            guard grid.count == 15, grid[7] == term, Set(grid).count == 15, Set(grid).isSubset(of: terms)
            else { throw PackError.incomplete }
        }
    }

    public static func bundled(at directory: URL) throws -> Library {
        try Edition.decode(Data(contentsOf: directory.appendingPathComponent("current.json")))
            .library(using: Dictionary(uniqueKeysWithValues: try Edition.names.map {
                ($0, try Data(contentsOf: directory.appendingPathComponent($0 + ".json"), options: .mappedIfSafe))
            }))
    }
}

/// The catalog is public. A request never includes an account, a term, or a review.
/// Immutable blobs are written before committing a new manifest in one atomic rename.
public actor Shelf {
    public typealias Fetch = @Sendable (_ name: String, _ maxBytes: Int) async throws -> Data
    private let bundled: URL
    private let cache: URL
    private let fetch: Fetch
    private var checking = false

    public init(bundled: URL, cache: URL, fetch: @escaping Fetch = Shelf.remote) {
        self.bundled = bundled
        self.cache = cache
        self.fetch = fetch
    }

    public static func remote(_ name: String, _ maxBytes: Int) async throws -> Data {
        guard (Edition.names + ["current"]).contains(name), (1...16_777_216).contains(maxBytes),
              let url = URL(string: "https://raw.githubusercontent.com/vaportown/hanzi/main/Library/\(name).json")
        else { throw PackError.badManifest }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForResource = 45
        configuration.httpShouldSetCookies = false
        configuration.urlCache = nil
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        let (bytes, response) = try await session.bytes(from: url)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              response.url == url, response.expectedContentLength <= maxBytes else { throw PackError.download }
        var data = Data()
        data.reserveCapacity(maxBytes)
        for try await byte in bytes {
            guard data.count < maxBytes else { throw PackError.download }
            data.append(byte)
        }
        return data
    }

    private var current: URL { cache.appendingPathComponent("current.json") }

    private func blob(_ stamp: Resource) -> URL {
        cache.appendingPathComponent(stamp.sha256 + ".json")
    }

    private func available(_ manifest: Edition, from directory: URL?) throws -> Library {
        var bytes = [String: Data]()
        for (key, stamp) in manifest.files {
            let url = directory?.appendingPathComponent(key + ".json") ?? blob(stamp)
            bytes[key] = try Data(contentsOf: url, options: .mappedIfSafe)
        }
        return try manifest.library(using: bytes)
    }

    public func open() throws -> Library {
        let builtIn = try Edition.decode(Data(contentsOf: bundled.appendingPathComponent("current.json")))
        if let local = try? Edition.decode(Data(contentsOf: current)), local.edition > builtIn.edition,
           let lib = try? available(local, from: nil) { return lib }
        return try available(builtIn, from: bundled)
    }

    /// Only a new, fully readable edition can replace the current edition.
    public func refresh() async throws -> Library? {
        guard !checking else { return nil }
        checking = true
        defer { checking = false }
        let header = try await fetch("current", 4096)
        let next = try Edition.decode(header)
        let installed = try open()
        guard next.edition > installed.edition else { return nil }
        var parts = [String: Data]()
        for (name, stamp) in next.files {
            try Task.checkCancellation()
            let builtIn = bundled.appendingPathComponent(name + ".json")
            for path in [blob(stamp), builtIn] {
                if let data = try? Data(contentsOf: path), Resource.digest(data) == stamp.sha256 {
                    parts[name] = data
                    break
                }
            }
            if parts[name] == nil { parts[name] = try await fetch(name, stamp.size) }
        }
        let library = try next.library(using: parts)
        guard installed.items.keys.allSatisfy({ library.items[$0] != nil }),
              installed.stamps.allSatisfy({ old in
                  library.stamp(for: old.seal)?.id == old.id &&
                  old.stops.allSatisfy { library.stamp(for: $0.text)?.id == old.id }
              }), installed.pictures.isEmpty || !library.pictures.isEmpty
        else { throw PackError.incomplete }
        for lines in library.strokes.values {
            try Task.checkCancellation()
            for path in lines { _ = try Brush.path(path) }
        }
        try FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
        for (name, stamp) in next.files { try parts[name]?.write(to: blob(stamp), options: .atomic) }
        try Task.checkCancellation()
        let old = try? Edition.decode(Data(contentsOf: current))
        try header.write(to: current, options: .atomic)
        let keep = Set(next.files.values.map(\.sha256))
        for stamp in old?.files.values.map({ $0 }) ?? [] where !keep.contains(stamp.sha256) {
            try? FileManager.default.removeItem(at: blob(stamp))
        }
        return library
    }
}
