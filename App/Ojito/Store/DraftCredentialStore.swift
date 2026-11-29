import Foundation
import OjitoCore

struct DraftCredentialStore: CredentialStore {
    let base: any CredentialStore
    let serverID: UUID
    let drafts: [CredentialKey.Kind: String]

    func set(_ secret: String, for key: CredentialKey) throws {}

    func get(_ key: CredentialKey) throws -> String? {
        guard key.serverID == serverID, let draft = drafts[key.kind] else { return try base.get(key) }
        return draft.isEmpty ? nil : draft
    }

    func delete(_ key: CredentialKey) throws {}
}
