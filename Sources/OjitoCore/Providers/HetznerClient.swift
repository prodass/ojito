import Foundation

public struct HetznerClient: ProviderClient {
    public let kind = ProviderKind.hetzner
    private let http: ProviderHTTP

    public init(
        token: String,
        transport: any HTTPTransport = URLSessionTransport(),
        now: @escaping @Sendable () -> Date = Date.init
    ) {
        http = ProviderHTTP(baseURL: URL(string: "https://api.hetzner.cloud/v1")!, token: token, transport: transport, now: now)
    }

    public func machineState(_ ref: ProviderRef) async throws -> ProviderMachineState {
        let server = try await http.get(Envelope.self, ["servers", ref.machineID]).server
        return ProviderMachineState(
            power: Self.power(from: server.status),
            planLabel: server.serverType.name,
            region: server.location.city ?? server.location.name,
            publicIPv4: server.publicNet.ipv4?.ip
        )
    }

    public func powerOn(_ ref: ProviderRef) async throws {
        try await action("poweron", ref)
    }

    public func powerOff(_ ref: ProviderRef) async throws {
        try await action("poweroff", ref)
    }

    public func reboot(_ ref: ProviderRef) async throws {
        try await action("reboot", ref)
    }

    static func power(from status: String) -> ProviderMachineState.Power {
        switch status {
        case "running": .running
        case "off": .off
        case "initializing", "starting": .starting
        case "stopping", "deleting": .stopping
        default: .unknown
        }
    }

    private func action(_ name: String, _ ref: ProviderRef) async throws {
        try await http.send(.post, ["servers", ref.machineID, "actions", name])
    }

    private struct Envelope: Decodable {
        let server: Server
    }

    private struct Server: Decodable {
        let status: String
        let serverType: ServerType
        let location: Location
        let publicNet: PublicNet

        enum CodingKeys: String, CodingKey {
            case status
            case serverType = "server_type"
            case location
            case publicNet = "public_net"
        }
    }

    private struct ServerType: Decodable {
        let name: String
    }

    private struct Location: Decodable {
        let name: String
        let city: String?
    }

    private struct PublicNet: Decodable {
        let ipv4: IPv4?
    }

    private struct IPv4: Decodable {
        let ip: String
    }
}
