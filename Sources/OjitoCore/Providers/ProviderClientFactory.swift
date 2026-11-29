import Foundation

public enum ProviderClientFactory {
    public static func make(
        kind: ProviderKind,
        token: String,
        transport: any HTTPTransport = URLSessionTransport()
    ) -> any ProviderClient {
        switch kind {
        case .hetzner: HetznerClient(token: token, transport: transport)
        case .digitalOcean: DigitalOceanClient(token: token, transport: transport)
        case .vultr: VultrClient(token: token, transport: transport)
        }
    }
}
