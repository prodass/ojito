import CryptoKit
import Foundation

public struct RecorderScript: Sendable {
    public let text: String
    public let hash: String

    public static let knownHashes: Set<String> = []

    private static let resource = Result {
        guard let url = Bundle.module.url(forResource: "recorder", withExtension: "sh") else {
            throw CollectorInvocation.ScriptError.missingResource
        }
        let text = try String(contentsOf: url, encoding: .utf8)
        let hash = SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
        return Self(text: text, hash: hash)
    }

    public static func load() throws -> Self { try resource.get() }
}
