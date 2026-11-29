import CryptoKit
import Foundation

public struct RecorderScript: Sendable {
    public let text: String
    public let hash: String

    public static let knownHashes: Set<String> = [
        "9c47b7fa9e95430f6572d964e9e1f62d4308ab9db2d35c93ddf9422f2d3c857e",
        "79413a0d34710ebc4f8ab9b03cadf9c2401dbef7e05c544865a478262f49fe0c",
        "382f4920066f43bc026987a592e2a0b822ec49e481692593c18f116524060502",
    ]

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
