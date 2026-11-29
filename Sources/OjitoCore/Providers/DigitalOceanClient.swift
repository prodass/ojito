import Foundation

public struct DigitalOceanClient: ProviderClient {
    public let kind = ProviderKind.digitalOcean
    private let http: ProviderHTTP

    public init(
        token: String,
        transport: any HTTPTransport = URLSessionTransport(),
        now: @escaping @Sendable () -> Date = Date.init
    ) {
        http = ProviderHTTP(baseURL: URL(string: "https://api.digitalocean.com/v2")!, token: token, transport: transport, now: now)
    }

    public func machineState(_ ref: ProviderRef) async throws -> ProviderMachineState {
        let droplet = try await http.get(Envelope.self, ["droplets", ref.machineID]).droplet
        return ProviderMachineState(
            power: Self.power(from: droplet.status),
            planLabel: droplet.sizeSlug,
            region: droplet.region.name ?? droplet.region.slug,
            publicIPv4: droplet.networks.v4.first { $0.type == "public" }?.ipAddress
        )
    }

    public func powerOn(_ ref: ProviderRef) async throws {
        try await action("power_on", ref)
    }

    public func powerOff(_ ref: ProviderRef) async throws {
        try await action("power_off", ref)
    }

    public func reboot(_ ref: ProviderRef) async throws {
        try await action("reboot", ref)
    }

    static func power(from status: String) -> ProviderMachineState.Power {
        switch status {
        case "active": .running
        case "off": .off
        case "new": .starting
        default: .unknown
        }
    }

    private func action(_ type: String, _ ref: ProviderRef) async throws {
        try await http.send(.post, ["droplets", ref.machineID, "actions"], json: ["type": type])
    }

    private struct Envelope: Decodable {
        let droplet: Droplet
    }

    private struct Droplet: Decodable {
        let status: String
        let sizeSlug: String
        let region: Region
        let networks: Networks

        enum CodingKeys: String, CodingKey {
            case status
            case sizeSlug = "size_slug"
            case region
            case networks
        }
    }

    private struct Region: Decodable {
        let slug: String
        let name: String?
    }

    private struct Networks: Decodable {
        let v4: [Address]
    }

    private struct Address: Decodable {
        let ipAddress: String
        let type: String

        enum CodingKeys: String, CodingKey {
            case ipAddress = "ip_address"
            case type
        }
    }
}
