import Synchronization

public final class InMemoryCredentialStore: CredentialStore {
    private let secrets: Mutex<[CredentialKey: String]>

    public init(_ secrets: [CredentialKey: String] = [:]) {
        self.secrets = Mutex(secrets)
    }

    public func set(_ secret: String, for key: CredentialKey) throws {
        secrets.withLock { $0[key] = secret }
    }

    public func get(_ key: CredentialKey) throws -> String? {
        secrets.withLock { $0[key] }
    }

    public func delete(_ key: CredentialKey) throws {
        secrets.withLock { _ = $0.removeValue(forKey: key) }
    }
}
