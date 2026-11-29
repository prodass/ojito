import Foundation

extension ServerMonitor {
    public nonisolated static func credentialProviders(
        _ credentials: any CredentialStore,
        transport: any HTTPTransport = URLSessionTransport()
    ) -> ProviderLookup {
        { server in
            guard let kind = server.provider?.kind,
                  let token = try credentials.get(CredentialKey(serverID: server.id, kind: .providerToken)) else { return nil }
            return ProviderClientFactory.make(kind: kind, token: token, transport: transport)
        }
    }
}
