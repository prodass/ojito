import Foundation

public struct ServerRepository: Sendable {
    public enum LoadError: Error, Equatable, Sendable {
        case unsupportedVersion(Int)
    }

    private struct Document: Codable {
        var version: Int
        var servers: [ServerConfig]
    }

    public static let fileName = "servers.json"
    static let currentVersion = 1

    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public static func inApplicationSupport() throws -> ServerRepository {
        ServerRepository(fileURL: try AppIdentity.applicationSupportDirectory().appending(path: fileName))
    }

    public func load() throws -> [ServerConfig] {
        guard FileManager.default.fileExists(atPath: fileURL.path(percentEncoded: false)) else { return [] }
        let document = try JSONDecoder().decode(Document.self, from: Data(contentsOf: fileURL))
        guard document.version <= Self.currentVersion else { throw LoadError.unsupportedVersion(document.version) }
        return document.servers
    }

    public func save(_ servers: [ServerConfig]) throws {
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(Document(version: Self.currentVersion, servers: servers)).write(to: fileURL, options: .atomic)
    }
}

extension CredentialStore {
    public func deleteSecrets(of serverID: UUID) throws {
        for kind in [CredentialKey.Kind.password, .privateKey, .passphrase, .providerToken] {
            try delete(CredentialKey(serverID: serverID, kind: kind))
        }
    }
}
