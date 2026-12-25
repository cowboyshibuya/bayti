import Foundation
import SQLite3

/// The phone's own copy of the household, in SQLite.
/// `pending` counts edits the server hasn't confirmed; 0 means in sync.
final class LocalStore {
    struct Pending { let id: String; let body: Data; let version: Int }
    struct Failure: Error { let message: String }

    private var db: OpaquePointer?
    private let files: URL
    /// Raise when columns are added, so phones fetch everything again and fill them in.
    private static let schema = "3"
    private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    /// Pass ":memory:" for a throwaway store.
    init(path: String, files: URL = .temporaryDirectory.appending(path: UUID().uuidString)) throws {
        self.files = files
        guard sqlite3_open(path, &db) == SQLITE_OK else { throw failure }
        try run("PRAGMA journal_mode = WAL")
        try run("""
            CREATE TABLE IF NOT EXISTS record (
              kind TEXT NOT NULL, id TEXT NOT NULL, body BLOB NOT NULL, pending INTEGER NOT NULL DEFAULT 0,
              PRIMARY KEY (kind, id)) WITHOUT ROWID
            """)
        try run("CREATE TABLE IF NOT EXISTS meta (key TEXT PRIMARY KEY, value BLOB NOT NULL) WITHOUT ROWID")
        try run("CREATE TABLE IF NOT EXISTS file_job (id TEXT PRIMARY KEY, job TEXT NOT NULL) WITHOUT ROWID")
        if meta("schema") != Data(Self.schema.utf8) { cursor = 0; setMeta("schema", Data(Self.schema.utf8)) }
    }

    static func onDisk() throws -> LocalStore {
        let dir = URL.applicationSupportDirectory
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return try LocalStore(path: dir.appending(path: "bayti.sqlite").path, files: dir.appending(path: "Documents"))
    }

    isolated deinit { sqlite3_close(db) }

    // MARK: Records

    func rows(_ kind: String) -> [Data] {
        (try? query("SELECT body FROM record WHERE kind = ?", [kind]) { Self.blob($0, 0) }) ?? []
    }

    func ids(_ kind: String) -> Set<String> {
        Set((try? query("SELECT id FROM record WHERE kind = ?", [kind]) { String(cString: sqlite3_column_text($0, 0)) }) ?? [])
    }

    /// Drops rows the server no longer shows this person. Unsent edits are left for the server to judge.
    func forget(_ kind: String, _ ids: Set<String>) throws {
        try transaction { for id in ids { try run("DELETE FROM record WHERE kind = ? AND id = ? AND pending = 0", [kind, id]) } }
    }

    /// A change made on this phone.
    func edit(_ kind: String, id: UUID, body: Data) throws {
        try run("""
            INSERT INTO record (kind, id, body, pending) VALUES (?, ?, ?, 1)
            ON CONFLICT (kind, id) DO UPDATE SET body = excluded.body, pending = pending + 1
            """, [kind, id.uuidString.lowercased(), body])
    }

    /// Rows from the server. An unsent local edit wins until it has been pushed.
    func apply(_ kind: String, _ rows: [(id: String, body: Data)]) throws {
        try transaction {
            for row in rows {
                try run("""
                    INSERT INTO record (kind, id, body) VALUES (?, ?, ?)
                    ON CONFLICT (kind, id) DO UPDATE SET body = excluded.body WHERE pending = 0
                    """, [kind, row.id.lowercased(), row.body])
            }
        }
    }

    func pending(_ kind: String) throws -> [Pending] {
        try query("SELECT id, body, pending FROM record WHERE kind = ? AND pending > 0", [kind]) {
            Pending(id: String(cString: sqlite3_column_text($0, 0)), body: Self.blob($0, 1), version: Int(sqlite3_column_int64($0, 2)))
        }
    }

    var pendingCount: Int {
        (try? query("SELECT count(*) FROM record WHERE pending > 0") { Int(sqlite3_column_int64($0, 0)) })?.first ?? 0
    }

    /// Only clears the edit that was sent: one made while it was on its way stays pending.
    func confirm(_ kind: String, _ row: Pending) throws {
        try run("UPDATE record SET pending = 0 WHERE kind = ? AND id = ? AND pending = ?", [kind, row.id, row.version])
    }

    /// The server refused this row. Drop it and re-read everything to get the real version back.
    func discard(_ kind: String, _ row: Pending) throws {
        try run("DELETE FROM record WHERE kind = ? AND id = ?", [kind, row.id])
        cursor = 0
    }

    // MARK: Files

    enum FileJob: String { case upload, remove }

    func file(_ id: UUID) -> URL { files.appending(path: "\(id.uuidString.lowercased()).pdf") }
    func hasFile(_ id: UUID) -> Bool { FileManager.default.fileExists(atPath: file(id).path) }

    /// Unreadable while the phone is locked.
    func keepFile(_ id: UUID, _ data: Data) throws {
        try FileManager.default.createDirectory(at: files, withIntermediateDirectories: true)
        try data.write(to: file(id), options: [.atomic, .completeFileProtection])
    }
    func addFile(_ id: UUID, _ data: Data) throws {
        try keepFile(id, data)
        try setJob(id, .upload)
    }
    func removeFile(_ id: UUID) {
        try? FileManager.default.removeItem(at: file(id))
        try? setJob(id, .remove)
    }

    func files(to job: FileJob) -> [UUID] {
        ((try? query("SELECT id FROM file_job WHERE job = ?", [job.rawValue]) { String(cString: sqlite3_column_text($0, 0)) }) ?? [])
            .compactMap(UUID.init(uuidString:))
    }
    /// Only ends the job that was done: a document deleted while uploading still has to be removed.
    func finish(_ job: FileJob, _ id: UUID) {
        try? run("DELETE FROM file_job WHERE id = ? AND job = ?", [id.uuidString.lowercased(), job.rawValue])
    }
    private func setJob(_ id: UUID, _ job: FileJob) throws {
        try run("INSERT INTO file_job VALUES (?, ?) ON CONFLICT (id) DO UPDATE SET job = excluded.job", [id.uuidString.lowercased(), job.rawValue])
    }

    /// The server won't take this file, so its document can't be shared either.
    func discardFile(_ id: UUID) throws {
        try run("DELETE FROM file_job WHERE id = ?", [id.uuidString.lowercased()])
        try run("DELETE FROM record WHERE kind = ? AND id = ?", [Document.table, id.uuidString.lowercased()])
        try? FileManager.default.removeItem(at: file(id))
    }

    /// Drops files whose document someone else deleted.
    func pruneFiles(keeping ids: Set<UUID>) {
        let keep = ids.union(files(to: .upload))
        for url in (try? FileManager.default.contentsOfDirectory(at: files, includingPropertiesForKeys: nil)) ?? [] {
            if let id = UUID(uuidString: url.deletingPathExtension().lastPathComponent), !keep.contains(id) {
                try? FileManager.default.removeItem(at: url)
            }
        }
    }

    // MARK: Meta

    /// The household revision this phone has caught up to.
    var cursor: Int {
        get { meta("cursor").flatMap { Int(String(decoding: $0, as: UTF8.self)) } ?? 0 }
        set { setMeta("cursor", Data(String(newValue).utf8)) }
    }
    var household: HouseholdInfo? {
        get { meta("household").flatMap { try? JSONDecoder().decode(HouseholdInfo.self, from: $0) } }
        set { setMeta("household", newValue.flatMap { try? JSONEncoder().encode($0) }) }
    }
    var userId: UUID? {
        get { meta("user").flatMap { UUID(uuidString: String(decoding: $0, as: UTF8.self)) } }
        set { setMeta("user", newValue.map { Data($0.uuidString.utf8) }) }
    }

    func wipe() throws {
        try transaction { try run("DELETE FROM record"); try run("DELETE FROM meta"); try run("DELETE FROM file_job") }
        setMeta("schema", Data(Self.schema.utf8))
        try? FileManager.default.removeItem(at: files)
    }

    private func meta(_ key: String) -> Data? {
        (try? query("SELECT value FROM meta WHERE key = ?", [key]) { Self.blob($0, 0) })?.first
    }
    private func setMeta(_ key: String, _ value: Data?) {
        if let value { try? run("INSERT INTO meta VALUES (?, ?) ON CONFLICT (key) DO UPDATE SET value = excluded.value", [key, value]) }
        else { try? run("DELETE FROM meta WHERE key = ?", [key]) }
    }

    // MARK: SQLite

    private var failure: Failure { Failure(message: db.map { String(cString: sqlite3_errmsg($0)) } ?? "no database") }

    private func transaction(_ work: () throws -> Void) throws {
        try run("BEGIN")
        do { try work(); try run("COMMIT") } catch { try? run("ROLLBACK"); throw error }
    }

    private func run(_ sql: String, _ args: [Any] = []) throws { _ = try query(sql, args) { _ in } }

    private func query<T>(_ sql: String, _ args: [Any] = [], _ read: (OpaquePointer) -> T) throws -> [T] {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK, let statement else { throw failure }
        defer { sqlite3_finalize(statement) }
        for (i, arg) in args.enumerated() {
            let n = Int32(i + 1)
            switch arg {
            case let s as String: sqlite3_bind_text(statement, n, s, -1, Self.transient)
            case let v as Int: sqlite3_bind_int64(statement, n, Int64(v))
            case let d as Data: _ = d.withUnsafeBytes { sqlite3_bind_blob(statement, n, $0.baseAddress, Int32(d.count), Self.transient) }
            default: preconditionFailure("Unsupported SQL value")
            }
        }
        var out: [T] = []
        while true {
            switch sqlite3_step(statement) {
            case SQLITE_ROW: out.append(read(statement))
            case SQLITE_DONE: return out
            default: throw failure
            }
        }
    }

    private static func blob(_ s: OpaquePointer, _ column: Int32) -> Data {
        guard let p = sqlite3_column_blob(s, column) else { return Data() }
        return Data(bytes: p, count: Int(sqlite3_column_bytes(s, column)))
    }
}
