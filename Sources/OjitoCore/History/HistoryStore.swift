import Darwin
import Foundation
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

    private let fileURL: URL?
    private let now: @Sendable () -> Date
    private var database: SQLiteDatabase?
    private var disabled: DisableReason?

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
        guard let directory = try? AppIdentity.applicationSupportDirectory() else { return HistoryStore() }
        return HistoryStore(fileURL: directory.appending(path: "history.sqlite"))
    }

    public var status: Status {
        openIfNeeded()
        return disabled.map(Status.disabled) ?? .ready
    }

    private func openIfNeeded() {
        guard disabled == nil, database == nil, let fileURL else { return }
        do {
            try Self.prepareFile(at: fileURL)
            let database = try SQLiteDatabase(path: fileURL.path(percentEncoded: false))
            let version = try database.rows("PRAGMA user_version") { sqlite3_column_int64($0, 0) }.first ?? 0
            guard (0...1).contains(version) else {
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
            if version == 0 { try Self.createSchema(database) }
            self.database = database
        } catch {
            disabled = (error as? SQLiteDatabase.Failure)?.invalidDatabase == true ? .invalidDatabase : .unavailable
        }
    }

    private static func createSchema(_ database: SQLiteDatabase) throws {
        try database.exec("PRAGMA auto_vacuum = INCREMENTAL")
        try database.transaction {
            try database.exec("""
                CREATE TABLE series (id INTEGER PRIMARY KEY, server TEXT NOT NULL, kind TEXT NOT NULL, subject TEXT NOT NULL DEFAULT '', UNIQUE (server, kind, subject));
                CREATE TABLE step (series INTEGER NOT NULL, bucket INTEGER NOT NULL, avg INTEGER NOT NULL, peak INTEGER NOT NULL, source INTEGER NOT NULL, PRIMARY KEY (series, bucket)) WITHOUT ROWID;
                CREATE TABLE tenMinute (series INTEGER NOT NULL, bucket INTEGER NOT NULL, avg INTEGER NOT NULL, peak INTEGER NOT NULL, source INTEGER NOT NULL, PRIMARY KEY (series, bucket)) WITHOUT ROWID;
                CREATE TABLE gap (server TEXT NOT NULL, start INTEGER NOT NULL, end INTEGER NOT NULL, reason INTEGER NOT NULL, PRIMARY KEY (server, start)) WITHOUT ROWID;
                PRAGMA user_version = 1;
                """)
        }
    }

    private static func prepareFile(at fileURL: URL) throws {
        let directory = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        let parent = open(directory.path(percentEncoded: false), O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard parent >= 0 else { throw POSIXError(.EACCES) }
        defer { close(parent) }
        try restrictPermissions(parent, type: S_IFDIR, mode: 0o700)

        let name = fileURL.lastPathComponent
        let flags = O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC
        var file = openat(parent, name, flags | O_CREAT | O_EXCL, 0o600)
        if file < 0, errno == EEXIST { file = openat(parent, name, flags) }
        guard file >= 0 else { throw POSIXError(.EACCES) }
        defer { close(file) }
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
