import Foundation
import os

public struct ConnectionEvent: Hashable, Sendable, Identifiable {
    public enum Kind: Hashable, Sendable {
        case connecting
        case connected
        case failed(String)
        case closed(String)

        public var text: String {
            switch self {
            case .connecting: "Conectando…"
            case .connected: "Conectado"
            case let .failed(reason): "Falló: \(reason)"
            case let .closed(reason): "Desconectado: \(reason)"
            }
        }
    }

    public let id: UUID
    public let date: Date
    public let kind: Kind

    public static func failureDescription(for error: any Error) -> String {
        switch error {
        case let ActionError.unreachable(detail), let ActionError.permissionDenied(detail), let ActionError.unsupported(detail),
             let ActionError.localCredentialUnavailable(detail): detail
        case ActionError.timeout: "No respondió a tiempo."
        case let ActionError.commandFailed(exitCode, _): "El collector terminó con código \(exitCode)."
        case is ParseError: "La salida del collector llegó incompleta."
        case ActionError.hostKeyChanged, is HostKeyMismatchError: "La llave del servidor cambió."
        default: "Sin conexión."
        }
    }
}

public actor ConnectionJournal {
    public static let fileName = "connections.log"

    private static let logger = Logger(subsystem: AppIdentity.bundleIdentifier, category: "journal")

    public nonisolated let fileURL: URL?
    private let capacity: Int
    private let maxFileBytes: Int
    private let now: @Sendable () -> Date
    private var events: [UUID: [ConnectionEvent]] = [:]

    public init(fileURL: URL?, capacity: Int = 200, maxFileBytes: Int = 1_000_000, now: @escaping @Sendable () -> Date = { Date() }) {
        self.fileURL = fileURL
        self.capacity = capacity
        self.maxFileBytes = maxFileBytes
        self.now = now
    }

    public static func inApplicationSupport() throws -> ConnectionJournal {
        ConnectionJournal(fileURL: try AppIdentity.applicationSupportDirectory().appending(path: fileName))
    }

    public func events(for serverID: UUID) -> [ConnectionEvent] {
        events[serverID] ?? []
    }

    public func record(_ kind: ConnectionEvent.Kind, for server: ServerConfig) {
        let event = ConnectionEvent(id: UUID(), date: now(), kind: kind)
        events[server.id, default: []].append(event)
        if let count = events[server.id]?.count, count > capacity {
            events[server.id]?.removeFirst(count - capacity)
        }
        write(kind.text, at: event.date, for: server)
    }

    public static let slowPoll: Duration = .seconds(1)

    public func recordPoll(_ sections: Set<MetricSection>, duration: Duration, failure: (any Error)? = nil, for server: ServerConfig) {
        guard failure != nil || duration >= Self.slowPoll else { return }
        let list = MetricSection.allCases.filter(sections.contains).map(\.rawValue).joined(separator: ",")
        let milliseconds = Int((duration / .milliseconds(1)).rounded())
        let text = failure.map { "Poll \(list) falló en \(milliseconds) ms: \(ConnectionEvent.failureDescription(for: $0))" }
            ?? "Poll \(list): \(milliseconds) ms"
        write(text, at: now(), for: server)
    }

    private func write(_ text: String, at date: Date, for server: ServerConfig) {
        guard let fileURL else { return }
        let fields = [
            date.formatted(.iso8601),
            server.name,
            "\(server.username)@\(server.host):\(server.port)",
            text,
        ]
        let line = fields.map(Self.singleLine).joined(separator: " ") + "\n"
        do {
            try append(line, to: fileURL)
        } catch {
            Self.logger.error("No se pudo escribir el registro de conexiones: \(error.localizedDescription, privacy: .public)")
        }
    }

    private static func singleLine(_ text: String) -> String {
        text.split(whereSeparator: \.isNewline).joined(separator: " ")
    }

    private func append(_ line: String, to url: URL) throws {
        let manager = FileManager.default
        let path = url.path(percentEncoded: false)
        if let size = try? manager.attributesOfItem(atPath: path)[.size] as? Int, size > maxFileBytes {
            let rotated = url.deletingLastPathComponent().appending(path: Self.fileName + ".1")
            try? manager.removeItem(at: rotated)
            try manager.moveItem(at: url, to: rotated)
        }
        if !manager.fileExists(atPath: path) {
            try manager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            manager.createFile(atPath: path, contents: nil, attributes: [.posixPermissions: 0o600])
        }
        let handle = try FileHandle(forWritingTo: url)
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(line.utf8))
    }
}
