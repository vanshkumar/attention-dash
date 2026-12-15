import Foundation
import SQLite3

enum StorageError: LocalizedError {
    case database(String)
    case overlaps
    case invalidTime
    var errorDescription: String? {
        switch self {
        case .database(let reason): "Could not access local history. \(reason)"
        case .overlaps: "The session overlaps time that is already recorded."
        case .invalidTime: "The session has an invalid start or end time."
        }
    }
}

/// Accessed serially by the application model. Time bounds stay indexed and queryable.
final class Database {
    private let handle: OpaquePointer
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()
    private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    static func local() throws -> Database {
        let folder = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                appropriateFor: nil, create: true).appending(path: "Attention Dash")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        return try Database(path: folder.appending(path: "activity.sqlite3").path)
    }

    init(path: String = ":memory:") throws {
        var pointer: OpaquePointer?
        guard sqlite3_open(path, &pointer) == SQLITE_OK, let pointer else {
            sqlite3_close(pointer)
            throw StorageError.database("Check the Application Support folder.")
        }
        handle = pointer
        sqlite3_busy_timeout(handle, 1_000)
        try execute("""
            PRAGMA secure_delete=ON;
            CREATE TABLE IF NOT EXISTS sessions (
                id TEXT PRIMARY KEY, start REAL NOT NULL, end REAL NOT NULL, payload BLOB NOT NULL,
                has_title INTEGER NOT NULL, CHECK(end > start)
            );
            CREATE INDEX IF NOT EXISTS by_start ON sessions(start);
            CREATE INDEX IF NOT EXISTS by_end ON sessions(end);
            CREATE TABLE IF NOT EXISTS settings (id INTEGER PRIMARY KEY, payload BLOB NOT NULL);
            """)
    }

    deinit { sqlite3_close(handle) }

    private var error: StorageError { .database(String(cString: sqlite3_errmsg(handle))) }
    private func execute(_ sql: String) throws {
        guard sqlite3_exec(handle, sql, nil, nil, nil) == SQLITE_OK else { throw error }
    }

    private enum Value { case text(String), date(Date), bytes(Data), bool(Bool) }

    @discardableResult
    private func run(_ sql: String, _ values: [Value] = []) throws -> [Data] {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK else { throw error }
        defer { sqlite3_finalize(statement) }
        for (i, value) in values.enumerated() {
            let index = Int32(i + 1)
            let code: Int32
            switch value {
            case .text(let text): code = sqlite3_bind_text(statement, index, text, -1, Self.transient)
            case .date(let date): code = sqlite3_bind_double(statement, index, date.timeIntervalSinceReferenceDate)
            case .bool(let flag): code = sqlite3_bind_int(statement, index, flag ? 1 : 0)
            case .bytes(let data):
                code = data.withUnsafeBytes { sqlite3_bind_blob(statement, index, $0.baseAddress, Int32($0.count), Self.transient) }
            }
            guard code == SQLITE_OK else { throw error }
        }
        var rows = [Data]()
        while true {
            switch sqlite3_step(statement) {
            case SQLITE_ROW:
                guard let ptr = sqlite3_column_blob(statement, 0) else { throw error }
                rows.append(Data(bytes: ptr, count: Int(sqlite3_column_bytes(statement, 0))))
            case SQLITE_DONE: return rows
            default: throw error
            }
        }
    }

    func preferences() throws -> Preferences {
        guard let data = try run("SELECT payload FROM settings WHERE id=1").first else { return Preferences() }
        return try decoder.decode(Preferences.self, from: data)
    }

    func save(_ prefs: Preferences) throws {
        try run("INSERT OR REPLACE INTO settings VALUES(1,?)", [.bytes(try encoder.encode(prefs))])
    }

    func sessions(in range: DateInterval) throws -> [Session] {
        try run("SELECT payload FROM sessions WHERE start < ? AND end > ? ORDER BY start",
                [.date(range.end), .date(range.start)]).map { try decoder.decode(Session.self, from: $0) }
    }

    func session(_ id: UUID) throws -> Session? {
        try run("SELECT payload FROM sessions WHERE id=?", [.text(id.uuidString)]).first.map {
            try decoder.decode(Session.self, from: $0)
        }
    }

    func save(_ item: Session) throws {
        guard item.end > item.start else { throw StorageError.invalidTime }
        let conflicts = try run("SELECT id FROM sessions WHERE start < ? AND end > ? AND id != ? LIMIT 1",
                                [.date(item.end), .date(item.start), .text(item.id.uuidString)])
        guard conflicts.isEmpty else { throw StorageError.overlaps }
        try run("INSERT OR REPLACE INTO sessions VALUES(?,?,?,?,?)", [
            .text(item.id.uuidString), .date(item.start), .date(item.end),
            .bytes(try encoder.encode(item)), .bool(item.source.title != nil)
        ])
    }

    func delete(_ id: UUID) throws { try run("DELETE FROM sessions WHERE id=?", [.text(id.uuidString)]) }
    func clearHistory() throws { try execute("DELETE FROM sessions") }

    private func transaction(_ changes: () throws -> Void) throws {
        try execute("BEGIN IMMEDIATE")
        do {
            try changes()
            try execute("COMMIT")
        } catch {
            try? execute("ROLLBACK")
            throw error
        }
    }

    func expireTitles(before cutoff: Date, prefs: Preferences) throws {
        try transaction {
            let expired = try run("SELECT payload FROM sessions WHERE has_title=1 AND end <= ?", [.date(cutoff)])
            for data in expired {
                var session = try decoder.decode(Session.self, from: data)
                session.forgetTitle(prefs)
                try save(session)
            }
        }
    }
}
