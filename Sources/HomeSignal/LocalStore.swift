import Foundation
import SQLite3

struct ProbeTarget: Identifiable, Codable, Hashable, Sendable {
    var id: String
    var name: String
    var host: String
    var createdAt: Date
}

struct ProbeSample: Identifiable, Codable, Hashable, Sendable {
    var id: String
    var deviceID: String
    var targetID: String
    var observedAt: Date
    var latencyMS: Double?
    var reachable: Bool

    enum CodingKeys: String, CodingKey {
        case id, deviceID = "deviceId", targetID = "targetId", observedAt, reachable, latencyMS = "latencyMs"
    }
}

struct SpeedSample: Identifiable, Codable, Hashable, Sendable {
    var id: String
    var observedAt: Date
    var downloadMbps: Double
    var uploadMbps: Double
    var idleLatencyMS: Double?
}

/// One local SQLite database is the source of truth on this Mac. Stable IDs and
/// Codable records leave room for an explicit sync layer without making the UI
/// depend on a cloud service.
final class LocalStore {
    // The store is owned by the main-actor monitor; SQLite is also opened in
    // FULLMUTEX mode. `deinit` is nonisolated, so the C handle must be marked
    // explicitly for the final close operation.
    nonisolated(unsafe) private var db: OpaquePointer?
    private let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    init() throws {
        let root = URL.applicationSupportDirectory.appending(path: "HomeSignal", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let url = root.appending(path: "network-history.sqlite")
        guard sqlite3_open_v2(url.path, &db, SQLITE_OPEN_CREATE | SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK else {
            throw failure("Open database")
        }
        try execute("PRAGMA journal_mode=WAL; PRAGMA synchronous=NORMAL;")
        try execute("""
            CREATE TABLE IF NOT EXISTS targets (
              id TEXT PRIMARY KEY, name TEXT NOT NULL, host TEXT NOT NULL, created_at REAL NOT NULL
            );
            CREATE TABLE IF NOT EXISTS samples (
              id TEXT PRIMARY KEY,
              device_id TEXT NOT NULL,
              target_id TEXT NOT NULL,
              observed_at REAL NOT NULL,
              latency_ms REAL,
              reachable INTEGER NOT NULL,
              UNIQUE(target_id, observed_at)
            );
            CREATE INDEX IF NOT EXISTS samples_time_idx ON samples(observed_at DESC);
            CREATE TABLE IF NOT EXISTS speed_samples (
              id TEXT PRIMARY KEY, observed_at REAL NOT NULL,
              download_mbps REAL NOT NULL, upload_mbps REAL NOT NULL, idle_latency_ms REAL
            );
            CREATE INDEX IF NOT EXISTS speed_samples_time_idx ON speed_samples(observed_at DESC);
            """)
        // Add the future-sync attribution field when opening a database made by
        // an earlier local-only build. Ignore the duplicate-column result on a
        // database that already has it.
        try? execute("ALTER TABLE samples ADD COLUMN device_id TEXT NOT NULL DEFAULT ''")
    }

    deinit { if let db { sqlite3_close(db) } }

    func targets() throws -> [ProbeTarget] {
        let statement = try prepare("SELECT id, name, host, created_at FROM targets ORDER BY created_at, name")
        defer { sqlite3_finalize(statement) }
        var result: [ProbeTarget] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            result.append(ProbeTarget(id: text(statement, 0), name: text(statement, 1), host: text(statement, 2),
                                      createdAt: Date(timeIntervalSince1970: sqlite3_column_double(statement, 3))))
        }
        return result
    }

    func addTarget(_ target: ProbeTarget) throws {
        let statement = try prepare("INSERT INTO targets(id,name,host,created_at) VALUES(?,?,?,?)")
        defer { sqlite3_finalize(statement) }
        bind(target.id, to: statement, at: 1); bind(target.name, to: statement, at: 2)
        bind(target.host, to: statement, at: 3); sqlite3_bind_double(statement, 4, Date().timeIntervalSince1970)
        try step(statement, action: "Add target")
    }

    func removeTarget(_ id: String) throws {
        try transaction {
            let samples = try prepare("DELETE FROM samples WHERE target_id=?")
            bind(id, to: samples, at: 1); try step(samples, action: "Delete target samples"); sqlite3_finalize(samples)
            let target = try prepare("DELETE FROM targets WHERE id=?")
            bind(id, to: target, at: 1); try step(target, action: "Delete target"); sqlite3_finalize(target)
        }
    }

    func save(_ sample: ProbeSample) throws {
        let statement = try prepare("INSERT OR REPLACE INTO samples(id,device_id,target_id,observed_at,latency_ms,reachable) VALUES(?,?,?,?,?,?)")
        defer { sqlite3_finalize(statement) }
        bind(sample.id, to: statement, at: 1); bind(sample.deviceID, to: statement, at: 2)
        bind(sample.targetID, to: statement, at: 3)
        sqlite3_bind_double(statement, 4, sample.observedAt.timeIntervalSince1970)
        if let latency = sample.latencyMS { sqlite3_bind_double(statement, 5, latency) } else { sqlite3_bind_null(statement, 5) }
        sqlite3_bind_int(statement, 6, sample.reachable ? 1 : 0)
        try step(statement, action: "Save sample")
        // Keep three months of ten-second samples; this bounds disk use while
        // retaining enough local history for meaningful comparisons.
        try execute("DELETE FROM samples WHERE observed_at < \(Date().addingTimeInterval(-90 * 24 * 60 * 60).timeIntervalSince1970)")
    }

    func save(_ sample: SpeedSample) throws {
        let statement = try prepare("INSERT OR REPLACE INTO speed_samples(id,observed_at,download_mbps,upload_mbps,idle_latency_ms) VALUES(?,?,?,?,?)")
        defer { sqlite3_finalize(statement) }
        bind(sample.id, to: statement, at: 1)
        sqlite3_bind_double(statement, 2, sample.observedAt.timeIntervalSince1970)
        sqlite3_bind_double(statement, 3, sample.downloadMbps)
        sqlite3_bind_double(statement, 4, sample.uploadMbps)
        if let latency = sample.idleLatencyMS { sqlite3_bind_double(statement, 5, latency) } else { sqlite3_bind_null(statement, 5) }
        try step(statement, action: "Save speed sample")
        try execute("DELETE FROM speed_samples WHERE observed_at < \(Date().addingTimeInterval(-90 * 24 * 60 * 60).timeIntervalSince1970)")
    }

    func speedSamples(limit: Int = 500) throws -> [SpeedSample] {
        let statement = try prepare("SELECT id,observed_at,download_mbps,upload_mbps,idle_latency_ms FROM speed_samples ORDER BY observed_at DESC LIMIT ?")
        defer { sqlite3_finalize(statement) }
        sqlite3_bind_int(statement, 1, Int32(limit))
        var result: [SpeedSample] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            result.append(SpeedSample(id: text(statement, 0), observedAt: Date(timeIntervalSince1970: sqlite3_column_double(statement, 1)),
                                      downloadMbps: sqlite3_column_double(statement, 2), uploadMbps: sqlite3_column_double(statement, 3),
                                      idleLatencyMS: sqlite3_column_type(statement, 4) == SQLITE_NULL ? nil : sqlite3_column_double(statement, 4)))
        }
        return result.reversed()
    }

    func samples(targetID: String? = nil, limit: Int = 600) throws -> [ProbeSample] {
        let statement: OpaquePointer
        if let targetID {
            statement = try prepare("SELECT id,device_id,target_id,observed_at,latency_ms,reachable FROM samples WHERE target_id=? ORDER BY observed_at DESC LIMIT ?")
            bind(targetID, to: statement, at: 1); sqlite3_bind_int(statement, 2, Int32(limit))
        } else {
            statement = try prepare("SELECT id,device_id,target_id,observed_at,latency_ms,reachable FROM samples ORDER BY observed_at DESC LIMIT ?")
            sqlite3_bind_int(statement, 1, Int32(limit))
        }
        defer { sqlite3_finalize(statement) }
        var result: [ProbeSample] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            result.append(ProbeSample(id: text(statement, 0), deviceID: text(statement, 1), targetID: text(statement, 2),
                                      observedAt: Date(timeIntervalSince1970: sqlite3_column_double(statement, 3)),
                                      latencyMS: sqlite3_column_type(statement, 4) == SQLITE_NULL ? nil : sqlite3_column_double(statement, 4),
                                      reachable: sqlite3_column_int(statement, 5) == 1))
        }
        return result.reversed()
    }

    private func execute(_ sql: String) throws {
        var error: UnsafeMutablePointer<CChar>?
        guard sqlite3_exec(db, sql, nil, nil, &error) == SQLITE_OK else {
            let details = error.map { String(cString: $0) } ?? message
            sqlite3_free(error)
            throw StoreError(details)
        }
    }

    private func prepare(_ sql: String) throws -> OpaquePointer {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK, let statement else { throw failure("Prepare query") }
        return statement
    }

    private func step(_ statement: OpaquePointer, action: String) throws {
        guard sqlite3_step(statement) == SQLITE_DONE else { throw failure(action) }
    }

    private func bind(_ value: String, to statement: OpaquePointer, at index: Int32) {
        sqlite3_bind_text(statement, index, value, -1, transient)
    }

    private func text(_ statement: OpaquePointer, _ column: Int32) -> String {
        guard let value = sqlite3_column_text(statement, column) else { return "" }
        let length = Int(sqlite3_column_bytes(statement, column))
        return String(decoding: UnsafeBufferPointer(start: value, count: length), as: UTF8.self)
    }

    private var message: String { db.map { String(cString: sqlite3_errmsg($0)) } ?? "Database is unavailable" }
    private func failure(_ action: String) -> StoreError { StoreError("\(action): \(message)") }
    private func transaction(_ work: () throws -> Void) throws {
        try execute("BEGIN IMMEDIATE")
        do { try work(); try execute("COMMIT") } catch { try? execute("ROLLBACK"); throw error }
    }
}

struct StoreError: LocalizedError {
    var errorDescription: String? { message }
    let message: String
    init(_ message: String) { self.message = message }
}
