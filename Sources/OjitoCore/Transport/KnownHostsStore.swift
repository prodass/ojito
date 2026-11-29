import CryptoKit
import Foundation
import Synchronization

public final class KnownHostsStore: Sendable {
    public enum Verdict: Hashable, Sendable {
        case trustedOnFirstUse
        case matches
    }

    public static let fileName = "known_hosts.json"

    public let fileURL: URL
    private let lock = Mutex(())

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public static func inApplicationSupport() throws -> KnownHostsStore {
        KnownHostsStore(fileURL: try AppIdentity.applicationSupportDirectory().appending(path: fileName))
    }

    public func verify(host: String, port: Int, openSSHKey: String) throws -> Verdict {
        guard let fingerprint = Self.fingerprint(ofOpenSSHKey: openSSHKey) else {
            throw ActionError.permissionDenied("El servidor presentó una llave de host ilegible.")
        }
        let entry = Self.entry(host: host, port: port)
        return try lock.withLock { _ in
            var known = try load()
            if let expected = known[entry] {
                guard expected == fingerprint else {
                    throw HostKeyMismatchError(host: host, port: port, expected: expected, actual: fingerprint)
                }
                return .matches
            }
            known[entry] = fingerprint
            try save(known)
            return .trustedOnFirstUse
        }
    }

    public func forget(host: String, port: Int) throws {
        try lock.withLock { _ in
            var known = try load()
            guard known.removeValue(forKey: Self.entry(host: host, port: port)) != nil else { return }
            try save(known)
        }
    }

    static func fingerprint(ofOpenSSHKey key: String) -> String? {
        let fields = key.split(separator: " ")
        guard fields.count >= 2, let blob = Data(base64Encoded: String(fields[1])), !blob.isEmpty else { return nil }
        let digest = Data(SHA256.hash(data: blob)).base64EncodedString()
        return "SHA256:" + digest.replacingOccurrences(of: "=", with: "")
    }

    private static func entry(host: String, port: Int) -> String {
        "[\(host.lowercased())]:\(port)"
    }

    private func load() throws -> [String: String] {
        guard FileManager.default.fileExists(atPath: fileURL.path(percentEncoded: false)) else { return [:] }
        return try JSONDecoder().decode([String: String].self, from: Data(contentsOf: fileURL))
    }

    private func save(_ known: [String: String]) throws {
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(known).write(to: fileURL, options: .atomic)
    }
}
