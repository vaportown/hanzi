import Foundation
import SQLite3

/// One short SQLite transaction per action. No network waits, app launches,
/// file coordination callbacks or actor suspensions while the lock is held.
public struct PracticeStore: Sendable {
    public static let group = "group.town.vapor.hanzi.study"
    private let directory: URL
    private enum Failure: Error { case unavailable, corrupt }

    public init(directory: URL) { self.directory = directory }
    public static var shared: Self? {
        guard let folder = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) else {
            return nil
        }
        return PracticeStore(directory: folder.appendingPathComponent("Everyday", isDirectory: true))
    }

    private func connect<T>(_ body: (OpaquePointer) throws -> T) throws -> T {
        let fm = FileManager.default
        var folder = directory
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        var flags = URLResourceValues()
        flags.isExcludedFromBackup = true
        try folder.setResourceValues(flags)
        var db: OpaquePointer?
        let location = folder.appendingPathComponent("practice.db")
        var mode = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX
        #if os(iOS)
        mode |= SQLITE_OPEN_FILEPROTECTION_COMPLETEUNTILFIRSTUSERAUTHENTICATION
        #endif
        let status = sqlite3_open_v2(location.path, &db, mode, nil)
        defer { sqlite3_close(db) }
        guard status == SQLITE_OK, let db else { throw Failure.unavailable }
        sqlite3_busy_timeout(db, 750)
        try run(db, "CREATE TABLE IF NOT EXISTS ledger(id INTEGER PRIMARY KEY CHECK(id=1), record BLOB NOT NULL)")
        return try body(db)
    }

    private func run(_ db: OpaquePointer, _ sql: String) throws {
        guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else { throw Failure.unavailable }
    }

    private func load(_ db: OpaquePointer) throws -> PracticeLedger {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, "SELECT record FROM ledger WHERE id=1", -1, &statement, nil) == SQLITE_OK
        else { throw Failure.unavailable }
        defer { sqlite3_finalize(statement) }
        switch sqlite3_step(statement) {
        case SQLITE_DONE: return PracticeLedger()
        case SQLITE_ROW:
            let count = Int(sqlite3_column_bytes(statement, 0))
            guard (1...2_000_000).contains(count), let bytes = sqlite3_column_blob(statement, 0)
            else { throw Failure.corrupt }
            return try JSONDecoder().decode(PracticeLedger.self, from: Data(bytes: bytes, count: count))
        default: throw Failure.unavailable
        }
    }

    public func read() throws -> PracticeLedger { try connect(load) }

    @discardableResult public func update<T>(_ change: (inout PracticeLedger) throws -> T) throws -> T {
        try connect { db in
            try run(db, "BEGIN IMMEDIATE")
            do {
                var ledger = try load(db)
                let result = try change(&ledger)
                let data = try JSONEncoder().encode(ledger)
                guard data.count <= 2_000_000 else { throw Failure.corrupt }
                try data.withUnsafeBytes { raw in
                    var statement: OpaquePointer?
                    let sql = "INSERT OR REPLACE INTO ledger(id,record) VALUES(1,?)"
                    guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK
                    else { throw Failure.unavailable }
                    defer { sqlite3_finalize(statement) }
                    guard sqlite3_bind_blob(statement, 1, raw.baseAddress, Int32(raw.count), nil) == SQLITE_OK,
                          sqlite3_step(statement) == SQLITE_DONE else { throw Failure.unavailable }
                }
                try run(db, "COMMIT")
                return result
            } catch {
                try? run(db, "ROLLBACK")
                throw error
            }
        }
    }

    public func answer(_ id: UUID, _ outcome: PracticeResponse, at now: Date = .now) -> PracticeSave {
        do { return try update { $0.answer(id, outcome, now: now) } }
        catch { return .unavailable }
    }
}
