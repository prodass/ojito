import Darwin
import Foundation
import os
import SQLite3

public actor HistoryStore {
    public enum Status: Equatable, Sendable {
        case ready
        case disabled(DisableReason)
    }

    public enum DisableReason: Equatable, Sendable {
        case unavailable
        case invalidDatabase
        case unsupportedVersion(Int64)
    }

    private struct Aggregate {
        var first: Int64
        var last: Int64
        var sum: Double
        var count = 1
        var peak: Double

        init(_ value: Double, at time: Int64) {
            first = time
            last = time
            sum = value
            peak = value
        }

        mutating func add(_ value: Double, at time: Int64) {
            first = min(first, time)
            last = max(last, time)
            sum += value
            count += 1
            peak = max(peak, value)
        }
    }

    private struct SeriesCursor {
        let id: Int64
        var bucket: Int64?
        var date: Int64?
    }

    private struct ServerBuffer {
        var bucket: Int64?
        var open: [SeriesKey: Aggregate] = [:]
        var closed: [SeriesKey: SeriesCursor] = [:]
        var failures: [Int64] = []
    }

    private static let heartbeat = SeriesKey(kind: .load)
    private static let stepSeconds: Int64 = 120
    private static let tenMinuteSeconds: Int64 = 600
    private static let recorderLast = "recorderLast"
    private static let logger = Logger(subsystem: AppIdentity.bundleIdentifier, category: "history")
    private let fileURL: URL?
    private let now: @Sendable () -> Date
    private var database: SQLiteDatabase?
    private var disabled: DisableReason? {
        didSet {
            guard let disabled, oldValue == nil else { return }
            Self.logger.error("El historial se deshabilitó: \(String(describing: disabled), privacy: .public)")
        }
    }
    private var servers: [UUID: ServerBuffer] = [:]
    private var forgotten: Set<UUID> = []
    private var pendingDeletes: Set<UUID> = []
    private var lastMaintenance: Date?

    public init(fileURL: URL, now: @escaping @Sendable () -> Date = { .now }) {
        self.fileURL = fileURL
        self.now = now
    }

    private init() {
        fileURL = nil
        now = { .now }
        disabled = .unavailable
    }

    public static func inApplicationSupport() -> HistoryStore {
        guard let directory = try? AppIdentity.applicationSupportDirectory() else {
            logger.error("El historial se deshabilitó: no hay carpeta de Application Support")
            return HistoryStore()
        }
        return HistoryStore(fileURL: directory.appending(path: "history.sqlite"))
    }

    public var status: Status {
        openIfNeeded()
        return disabled.map(Status.disabled) ?? .ready
    }

    public func record(_ snapshot: MetricsSnapshot, sections: Set<MetricSection>) {
        let server = snapshot.serverID
        guard status == .ready else { return }
        retryPendingDeletes()
        guard !forgotten.contains(server), let time = Self.seconds(snapshot.timestamp) else { return }
        defer { maintainIfDue() }
        if let latest = recorderCursor(server: server), time <= latest + Self.tenMinuteSeconds {
            servers[server]?.bucket = nil
            servers[server]?.open.removeAll(keepingCapacity: true)
            return
        }
        let bucket = time / Self.stepSeconds
        if let previous = servers[server]?.bucket, bucket != previous {
            guard bucket > previous, close(server, bucket: previous) else { return }
        }
        servers[server, default: ServerBuffer()].bucket = bucket
        for (key, value) in SeriesKey.samples(in: snapshot, sections: sections) where key.kind.encode(value) != nil {
            if servers[server]?.open[key] == nil {
                servers[server]?.open[key] = Aggregate(value, at: time)
            } else {
                servers[server]?.open[key]?.add(value, at: time)
            }
        }
    }

    public func recorderCursor(server: UUID) -> Int64? {
        guard !forgotten.contains(server) else { return nil }
        return access { database in
            try Self.readRecorderLast(server, in: database).flatMap(RecorderLine.timestamp(in:))
        } ?? nil
    }

    public func recordRecorder(_ lines: [RecorderLine], server: UUID) {
        guard status == .ready else { return }
        retryPendingDeletes()
        guard !lines.isEmpty, !forgotten.contains(server) else { return }
        defer { maintainIfDue() }
        var didImport = false
        let imported: Void? = access { database in
            try database.transaction {
                var previous = try Self.readRecorderLast(server, in: database).flatMap(RecorderLine.parse)
                var ids: [SeriesKey: Int64] = [:]
                var firstChanged: Int64?
                var lastChanged: Int64?
                var coveredFrom: Int64?
                for line in lines.sorted(by: { $0.timestamp < $1.timestamp }) {
                    guard previous.map({ line.timestamp > $0.timestamp }) ?? true else { continue }
                    let bucket = line.timestamp / Self.stepSeconds
                    if let old = previous {
                        coveredFrom = coveredFrom ?? old.timestamp
                        try Self.recordRecorderGap(from: old, to: line, server: server, in: database)
                        for (key, value) in RecorderSeries.samples(from: old, to: line, server: server) {
                            guard let encoded = key.kind.encode(value) else { continue }
                            let id = try ids[key] ?? Self.cursor(for: key, server: server, in: database).id
                            ids[key] = id
                            try Self.writeStep(series: id, bucket: bucket, avg: encoded, peak: encoded, source: 1, in: database)
                            firstChanged = firstChanged ?? bucket
                            lastChanged = bucket
                        }
                    }
                    try Self.writeProcesses(line.processes, server: server, bucket: bucket, in: database)
                    previous = line
                    didImport = true
                }
                guard didImport, let latest = previous else { return }
                try database.write("""
                    INSERT INTO cursor (server, name, value) VALUES (?1, ?2, ?3)
                    ON CONFLICT (server, name) DO UPDATE SET value = excluded.value
                    """, [.text(server.uuidString), .text(Self.recorderLast), .text(latest.text)])
                if let coveredFrom {
                    try Self.clearMacGaps(server, from: coveredFrom, through: latest.timestamp, in: database)
                }
                if let firstChanged, let lastChanged {
                    try Self.refreshCompactedWindows(server, from: firstChanged, through: lastChanged, at: now(), in: database)
                }
            }
        }
        if imported != nil, didImport { servers[server]?.closed.removeAll(keepingCapacity: true) }
    }

    public func noteUnreachable(server: UUID, at date: Date) {
        guard !forgotten.contains(server), status == .ready, let time = Self.seconds(date) else { return }
        guard servers[server]?.failures.last != time else { return }
        servers[server, default: ServerBuffer()].failures.removeAll { time - $0 > Int64(Range.days30.duration) }
        servers[server, default: ServerBuffer()].failures.append(time)
    }

    public func series(kind: Kind, server: UUID, subject: String = "", range: Range, now: Date = .now) -> [HistoryPoint] {
        guard !forgotten.contains(server) else { return [] }
        let annual = range == .year1
        let width = annual ? Self.tenMinuteSeconds : Self.stepSeconds
        guard let first = Self.firstBucket(now - range.duration, width: width),
              let last = Self.seconds(now).map({ $0 / width }) else { return [] }
        let factor = max(1, (last - first + 298) / 299)
        let table = annual ? "tenMinute" : "step"
        return access { database in
            try database.rows("""
                SELECT MIN(data.bucket), AVG(data.avg)
                FROM series JOIN \(table) AS data ON data.series = series.id
                WHERE server = ?1 AND kind = ?2 AND subject = ?3 AND data.bucket BETWEEN ?4 AND ?5
                GROUP BY data.bucket / ?6
                ORDER BY MIN(data.bucket)
                """, [.text(server.uuidString), .text(kind.rawValue), .text(subject), .integer(first), .integer(last), .integer(factor)]) {
                    HistoryPoint(date: Self.date(sqlite3_column_int64($0, 0) * width), value: kind.decode(sqlite3_column_double($0, 1)))
                }
        } ?? []
    }

    public func gaps(server: UUID, range: Range, now: Date = .now) -> [Gap] {
        guard !forgotten.contains(server), let oldest = Self.seconds(now - range.duration),
              let newest = Self.seconds(now) else { return [] }
        return access { database in
            try database.rows("""
                SELECT start, end, reason FROM gap WHERE server = ?1 AND start <= ?2 AND end >= ?3 ORDER BY start
                """, [.text(server.uuidString), .integer(newest), .integer(oldest)]) { row -> Gap? in
                    guard let reason = Gap.Reason(rawValue: sqlite3_column_int64(row, 2)) else { return nil }
                    return Gap(start: Self.date(sqlite3_column_int64(row, 0)), end: Self.date(sqlite3_column_int64(row, 1)), reason: reason)
                }.compactMap { $0 }
        } ?? []
    }

    public func recent(server: UUID, since: Date) -> [SeriesKey: [HistoryPoint]] {
        guard !forgotten.contains(server), let first = Self.firstBucket(since, width: Self.stepSeconds) else { return [:] }
        let kinds = Kind.preloaded.indices.map { "?\($0 + 3)" }.joined(separator: ", ")
        return access { database in
            let rows = try database.rows("""
                SELECT kind, subject, bucket, avg FROM series JOIN step ON step.series = series.id
                WHERE server = ?1 AND bucket >= ?2 AND kind IN (\(kinds)) ORDER BY series.id, bucket
                """, [.text(server.uuidString), .integer(first)] + Kind.preloaded.map { .text($0.rawValue) }) { row -> (SeriesKey, HistoryPoint)? in
                    guard let kind = Kind(rawValue: Self.text(row, at: 0)) else { return nil }
                    return (SeriesKey(kind: kind, subject: Self.text(row, at: 1)),
                            HistoryPoint(date: Self.date(sqlite3_column_int64(row, 2) * Self.stepSeconds),
                                         value: kind.decode(sqlite3_column_double(row, 3))))
                }
            var result: [SeriesKey: [HistoryPoint]] = [:]
            for (key, point) in rows.compactMap({ $0 }) { result[key, default: []].append(point) }
            return result
        } ?? [:]
    }

    public func forget(_ id: UUID) {
        guard status == .ready else { return }
        if forgotten.insert(id).inserted {
            servers[id] = nil
            pendingDeletes.insert(id)
        }
        if pendingDeletes.contains(id) { delete(id) }
    }

    private func retryPendingDeletes() {
        for id in pendingDeletes { delete(id) }
    }

    private func delete(_ id: UUID) {
        if access({ database in
            try database.transaction {
                let server: [SQLiteDatabase.Value] = [.text(id.uuidString)]
                try database.write("DELETE FROM step WHERE series IN (SELECT id FROM series WHERE server = ?1)", server)
                try database.write("DELETE FROM tenMinute WHERE series IN (SELECT id FROM series WHERE server = ?1)", server)
                try database.write("DELETE FROM gap WHERE server = ?1", server)
                try database.write("DELETE FROM processSample WHERE server = ?1", server)
                try database.write("DELETE FROM cursor WHERE server = ?1", server)
                try database.write("DELETE FROM series WHERE server = ?1", server)
            }
        }) != nil {
            pendingDeletes.remove(id)
        }
    }

    private func close(_ server: UUID, bucket: Int64) -> Bool {
        guard var buffer = servers[server], !buffer.open.isEmpty else { return true }
        let committed: Void? = access { database in
            try database.transaction {
                for (key, aggregate) in buffer.open {
                    guard let average = key.kind.encode(aggregate.sum / Double(aggregate.count)),
                          let peak = key.kind.encode(aggregate.peak) else { continue }
                    var cursor = try buffer.closed[key] ?? Self.cursor(for: key, server: server, in: database)
                    if let previous = cursor.bucket {
                        guard previous < bucket else { continue }
                        if key == Self.heartbeat, bucket - previous > 2 {
                            try Self.insertGap(server: server, previous: previous, bucket: bucket, since: cursor.date,
                                               until: aggregate.first, failures: buffer.failures, in: database)
                        }
                    }
                    try Self.writeStep(series: cursor.id, bucket: bucket, avg: average, peak: peak, source: 0, in: database)
                    cursor.bucket = bucket
                    cursor.date = aggregate.last
                    buffer.closed[key] = cursor
                }
            }
        }
        guard committed != nil else { return false }
        buffer.open.removeAll(keepingCapacity: true)
        servers[server] = buffer
        return true
    }

    private static func cursor(for key: SeriesKey, server: UUID, in database: SQLiteDatabase) throws -> SeriesCursor {
        let values: [SQLiteDatabase.Value] = [.text(server.uuidString), .text(key.kind.rawValue), .text(key.subject)]
        if let cursor = try database.rows("""
            SELECT id, (SELECT MAX(bucket) FROM step WHERE series = series.id)
            FROM series WHERE server = ?1 AND kind = ?2 AND subject = ?3
            """, values, row: { row in
                let bucket = sqlite3_column_type(row, 1) == SQLITE_NULL ? nil : sqlite3_column_int64(row, 1)
                return SeriesCursor(id: sqlite3_column_int64(row, 0), bucket: bucket, date: nil)
            }).first {
            return cursor
        }
        guard let id = try database.rows("""
            INSERT INTO series (server, kind, subject) VALUES (?1, ?2, ?3) RETURNING id
            """, values, row: { sqlite3_column_int64($0, 0) }).first else {
            throw SQLiteDatabase.Failure(code: SQLITE_ERROR, message: "No series id returned")
        }
        return SeriesCursor(id: id)
    }

    private static func writeStep(series: Int64, bucket: Int64, avg: Int64, peak: Int64, source: Int64,
                                  in database: SQLiteDatabase) throws {
        try database.write("""
            INSERT INTO step (series, bucket, avg, peak, source) VALUES (?1, ?2, ?3, ?4, ?5)
            ON CONFLICT (series, bucket) DO UPDATE SET avg = excluded.avg, peak = excluded.peak, source = excluded.source
            WHERE excluded.source >= step.source
            """, [.integer(series), .integer(bucket), .integer(avg), .integer(peak), .integer(source)])
    }

    private static func readRecorderLast(_ server: UUID, in database: SQLiteDatabase) throws -> String? {
        try database.rows("SELECT value FROM cursor WHERE server = ?1 AND name = ?2",
                          [.text(server.uuidString), .text(recorderLast)]) { text($0, at: 0) }.first
    }

    private static func writeProcesses(_ processes: [RecorderLine.Process], server: UUID, bucket: Int64,
                                       in database: SQLiteDatabase) throws {
        let key: [SQLiteDatabase.Value] = [.text(server.uuidString), .integer(bucket)]
        try database.write("DELETE FROM processSample WHERE server = ?1 AND bucket = ?2", key)
        for (rank, process) in processes.enumerated() {
            guard let cpu = process.cpu.flatMap(Int64.init(exactly:)),
                  let memory = process.memory.flatMap(Int64.init(exactly:)) else { continue }
            try database.write("""
                INSERT INTO processSample (server, bucket, rank, cpu, memory, user, command)
                VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7)
                """, key + [.integer(Int64(rank)), .integer(cpu), .integer(memory), .text(process.user), .text(process.command)])
        }
    }

    private static func recordRecorderGap(from old: RecorderLine, to new: RecorderLine, server: UUID,
                                          in database: SQLiteDatabase) throws {
        let oldBucket = old.timestamp / stepSeconds
        let bucket = new.timestamp / stepSeconds
        if bucket - oldBucket > 2 {
            try writeGap(server: server, start: (oldBucket + 1) * stepSeconds, end: bucket * stepSeconds,
                         reason: .recorderStopped, in: database)
        } else if let boot = old.bootTime, let nextBoot = new.bootTime, boot != nextBoot {
            try writeGap(server: server, start: old.timestamp, end: new.timestamp, reason: .recorderStopped, in: database)
        }
    }

    private static func clearMacGaps(_ server: UUID, from start: Int64, through end: Int64,
                                     in database: SQLiteDatabase) throws {
        let key = SQLiteDatabase.Value.text(server.uuidString)
        let covered = try database.rows("""
            SELECT start, end, reason FROM gap WHERE server = ?1 AND reason IN (?2, ?3) AND start < ?5 AND end > ?4
            """, [key, .integer(Gap.Reason.notMonitored.rawValue), .integer(Gap.Reason.unreachable.rawValue),
                  .integer(start), .integer(end)]) { row in
                (start: sqlite3_column_int64(row, 0), end: sqlite3_column_int64(row, 1),
                 reason: Gap.Reason(rawValue: sqlite3_column_int64(row, 2)))
            }
        for gap in covered {
            try database.write("DELETE FROM gap WHERE server = ?1 AND start = ?2", [key, .integer(gap.start)])
            guard let reason = gap.reason else { continue }
            if gap.start < start { try writeGap(server: server, start: gap.start, end: start, reason: reason, in: database) }
            if gap.end > end { try writeGap(server: server, start: end, end: gap.end, reason: reason, in: database) }
        }
    }

    private static func insertGap(server: UUID, previous: Int64, bucket: Int64, since: Int64?,
                                  until: Int64, failures: [Int64], in database: SQLiteDatabase) throws {
        let previousSample = since ?? previous * stepSeconds
        let unreachable = failures.contains { previousSample < $0 && $0 < until }
        let reason: Gap.Reason = unreachable ? .unreachable : .notMonitored
        try writeGap(server: server, start: (previous + 1) * stepSeconds, end: bucket * stepSeconds, reason: reason, in: database)
    }

    private static func writeGap(server: UUID, start: Int64, end: Int64, reason: Gap.Reason, in database: SQLiteDatabase) throws {
        try database.write("""
            INSERT INTO gap (server, start, end, reason) VALUES (?1, ?2, ?3, ?4)
            ON CONFLICT (server, start) DO UPDATE SET end = MAX(end, excluded.end), reason = MAX(reason, excluded.reason)
            """, [.text(server.uuidString), .integer(start), .integer(end), .integer(reason.rawValue)])
    }

    private func access<T>(_ operation: (SQLiteDatabase) throws -> T) -> T? {
        openIfNeeded()
        guard let database else { return nil }
        do {
            return try operation(database)
        } catch let error as SQLiteDatabase.Failure where error.invalidDatabase {
            Self.logger.error("Falló una operación del historial: \(Self.describe(error), privacy: .public)")
            disabled = .invalidDatabase
            self.database = nil
            servers.removeAll()
            forgotten.removeAll()
            pendingDeletes.removeAll()
            return nil
        } catch {
            Self.logger.error("Falló una operación del historial: \(Self.describe(error), privacy: .public)")
            return nil
        }
    }

    private static func describe(_ error: any Error) -> String {
        switch error {
        case let failure as SQLiteDatabase.Failure: "SQLite \(failure.code)"
        case let posix as POSIXError: "POSIX \(posix.code.rawValue)"
        default: String(describing: type(of: error))
        }
    }

    private static func seconds(_ date: Date) -> Int64? {
        Int64(exactly: date.timeIntervalSince1970.rounded(.down))
    }

    private static func firstBucket(_ date: Date, width: Int64) -> Int64? {
        Int64(exactly: (date.timeIntervalSince1970 / Double(width)).rounded(.up))
    }

    private static func date(_ seconds: Int64) -> Date { Date(timeIntervalSince1970: Double(seconds)) }

    private static func text(_ row: OpaquePointer, at index: Int32) -> String {
        guard let bytes = sqlite3_column_text(row, index) else { return "" }
        let buffer = UnsafeBufferPointer(start: bytes, count: Int(sqlite3_column_bytes(row, index)))
        return String(decoding: buffer, as: UTF8.self)
    }

    private func maintainIfDue() {
        let date = now()
        guard let lastMaintenance, date.timeIntervalSince(lastMaintenance) >= 3600 else { return }
        retryPendingDeletes()
        guard let orphans = access({ try Self.maintain($0, at: date) }) else { return }
        self.lastMaintenance = date
        guard !orphans.isEmpty else { return }
        for (server, buffer) in servers {
            servers[server]?.closed = buffer.closed.filter { !orphans.contains($0.value.id) }
        }
    }

    @discardableResult
    private static func maintain(_ database: SQLiteDatabase, at date: Date) throws -> Set<Int64> {
        guard let lastOpen = seconds(date).map({ $0 / tenMinuteSeconds }),
              let oldestStep = firstBucket(date - Range.days30.duration, width: stepSeconds),
              let oldestFullWindow = firstBucket(date - Range.days30.duration, width: tenMinuteSeconds),
              let oldestRollup = firstBucket(date - Range.year1.duration, width: tenMinuteSeconds),
              let oldestGap = firstBucket(date - Range.year1.duration, width: 1),
              let oldestCursor = firstBucket(date - Range.days30.duration, width: 1) else { return [] }
        let stepsPerWindow = tenMinuteSeconds / stepSeconds
        var orphans: Set<Int64> = []
        try database.transaction {
            try database.write("""
                \(rollupSelection)
                WHERE data.series = catalog.id
                  AND data.bucket >= COALESCE((SELECT MAX(bucket) FROM tenMinute WHERE series = catalog.id) * ?1, ?2)
                  AND data.bucket < ?3
                  AND (data.bucket >= ?4 OR NOT EXISTS (
                      SELECT 1 FROM tenMinute WHERE series = data.series AND bucket = data.bucket / ?1
                  ))
                GROUP BY data.series, data.bucket / ?1
                """, [.integer(stepsPerWindow), .integer(.min), .integer(lastOpen * stepsPerWindow),
                      .integer(oldestFullWindow * stepsPerWindow)])
            let series = try database.rows("SELECT id FROM series") { sqlite3_column_int64($0, 0) }
            for id in series {
                try database.write("DELETE FROM step WHERE series = ?1 AND bucket < ?2", [.integer(id), .integer(oldestStep)])
                try database.write("DELETE FROM tenMinute WHERE series = ?1 AND bucket < ?2", [.integer(id), .integer(oldestRollup)])
            }
            orphans = try Set(database.rows("""
                DELETE FROM series
                WHERE NOT EXISTS (SELECT 1 FROM step WHERE step.series = series.id)
                  AND NOT EXISTS (SELECT 1 FROM tenMinute WHERE tenMinute.series = series.id)
                RETURNING id
                """) { sqlite3_column_int64($0, 0) })
            try database.write("DELETE FROM gap WHERE end < ?1", [.integer(oldestGap)])
            try database.write("""
                DELETE FROM processSample WHERE server IN (SELECT DISTINCT server FROM processSample) AND bucket < ?1
                """, [.integer(oldestStep)])
            let recorders = try database.rows("SELECT server, value FROM cursor WHERE name = ?1", [.text(recorderLast)]) {
                (text($0, at: 0), RecorderLine.timestamp(in: text($0, at: 1)))
            }
            for (server, time) in recorders where (time ?? .min) < oldestCursor {
                try database.write("DELETE FROM cursor WHERE server = ?1 AND name = ?2", [.text(server), .text(recorderLast)])
            }
        }
        try database.exec("PRAGMA incremental_vacuum")
        return orphans
    }

    private static let rollupSelection = """
        INSERT OR REPLACE INTO tenMinute (series, bucket, avg, peak, source)
        SELECT data.series, data.bucket / ?1,
               CAST(ROUND(COALESCE(AVG(data.avg) FILTER (WHERE data.source = 1), AVG(data.avg))) AS INTEGER),
               COALESCE(MAX(data.peak) FILTER (WHERE data.source = 1), MAX(data.peak)), MAX(data.source)
        FROM series AS catalog CROSS JOIN step AS data
        """

    private static func refreshCompactedWindows(_ server: UUID, from first: Int64, through last: Int64, at date: Date,
                                                in database: SQLiteDatabase) throws {
        guard let oldestFullWindow = firstBucket(date - Range.days30.duration, width: tenMinuteSeconds) else { return }
        let width = tenMinuteSeconds / stepSeconds
        let lower = max(oldestFullWindow, first / width) * width
        let upper = (last / width + 1) * width
        guard lower < upper else { return }
        try database.write("""
            \(rollupSelection)
            WHERE data.series = catalog.id AND catalog.server = ?2
              AND data.bucket >= ?3 AND data.bucket < ?4
              AND data.bucket / ?1 <= (SELECT MAX(bucket) FROM tenMinute WHERE series = catalog.id)
            GROUP BY data.series, data.bucket / ?1
            """, [.integer(width), .text(server.uuidString), .integer(lower), .integer(upper)])
    }

    private func openIfNeeded() {
        guard disabled == nil, database == nil, let fileURL else { return }
        do {
            try Self.prepareFile(at: fileURL)
            let database = try SQLiteDatabase(path: fileURL.path(percentEncoded: false))
            let version = try database.rows("PRAGMA user_version") { sqlite3_column_int64($0, 0) }.first ?? 0
            guard (0...2).contains(version) else {
                disabled = .unsupportedVersion(version)
                return
            }
            if version == 0 {
                let empty = try database.rows("SELECT 1 FROM sqlite_schema LIMIT 1") { _ in false }.isEmpty
                guard empty else {
                    disabled = .invalidDatabase
                    return
                }
            }
            let journal = try database.rows("PRAGMA journal_mode") { String(cString: sqlite3_column_text($0, 0)) }.first
            guard journal == "delete" else {
                disabled = .invalidDatabase
                return
            }
            try database.exec("PRAGMA synchronous = NORMAL")
            if version < 2 { try Self.migrateSchema(database, from: version) }
            let date = now()
            try Self.maintain(database, at: date)
            lastMaintenance = date
            self.database = database
        } catch {
            Self.logger.error("No se pudo abrir el historial: \(Self.describe(error), privacy: .public)")
            disabled = (error as? SQLiteDatabase.Failure)?.invalidDatabase == true ? .invalidDatabase : .unavailable
        }
    }

    private static func migrateSchema(_ database: SQLiteDatabase, from version: Int64) throws {
        if version == 0 { try database.exec("PRAGMA auto_vacuum = INCREMENTAL") }
        try database.transaction {
            if version == 0 {
                try database.exec("""
                    CREATE TABLE series (id INTEGER PRIMARY KEY, server TEXT NOT NULL, kind TEXT NOT NULL, subject TEXT NOT NULL DEFAULT '', UNIQUE (server, kind, subject));
                    CREATE TABLE step (series INTEGER NOT NULL, bucket INTEGER NOT NULL, avg INTEGER NOT NULL, peak INTEGER NOT NULL, source INTEGER NOT NULL, PRIMARY KEY (series, bucket)) WITHOUT ROWID;
                    CREATE TABLE tenMinute (series INTEGER NOT NULL, bucket INTEGER NOT NULL, avg INTEGER NOT NULL, peak INTEGER NOT NULL, source INTEGER NOT NULL, PRIMARY KEY (series, bucket)) WITHOUT ROWID;
                    CREATE TABLE gap (server TEXT NOT NULL, start INTEGER NOT NULL, end INTEGER NOT NULL, reason INTEGER NOT NULL, PRIMARY KEY (server, start)) WITHOUT ROWID;
                    """)
            }
            try database.exec("""
                CREATE TABLE cursor (server TEXT NOT NULL, name TEXT NOT NULL, value TEXT NOT NULL, PRIMARY KEY (server, name)) WITHOUT ROWID;
                CREATE TABLE processSample (server TEXT NOT NULL, bucket INTEGER NOT NULL, rank INTEGER NOT NULL, cpu INTEGER NOT NULL, memory INTEGER NOT NULL, user TEXT NOT NULL, command TEXT NOT NULL, PRIMARY KEY (server, bucket, rank)) WITHOUT ROWID;
                PRAGMA user_version = 2;
                """)
        }
    }

    private static func prepareFile(at fileURL: URL) throws {
        let directory = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        let parent = open(directory.path(percentEncoded: false), O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard parent >= 0 else { throw POSIXError(.EACCES) }
        defer { Darwin.close(parent) }
        try restrictPermissions(parent, type: S_IFDIR, mode: 0o700)

        let name = fileURL.lastPathComponent
        let flags = O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC
        var file = openat(parent, name, flags | O_CREAT | O_EXCL, 0o600)
        if file < 0, errno == EEXIST { file = openat(parent, name, flags) }
        guard file >= 0 else { throw POSIXError(.EACCES) }
        defer { Darwin.close(file) }
        try restrictPermissions(file, type: S_IFREG, mode: 0o600)
    }

    private static func restrictPermissions(_ descriptor: Int32, type: mode_t, mode: mode_t) throws {
        var info = stat()
        guard fstat(descriptor, &info) == 0, info.st_mode & S_IFMT == type, info.st_uid == geteuid() else {
            throw POSIXError(.EACCES)
        }
        if info.st_mode & 0o7777 != mode, fchmod(descriptor, mode) != 0 { throw POSIXError(.EACCES) }
    }
}
