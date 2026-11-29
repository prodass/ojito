import Foundation

public struct VultrClient: ProviderClient {
    public let kind = ProviderKind.vultr
    private let http: ProviderHTTP

    public init(
        token: String,
        transport: any HTTPTransport = URLSessionTransport(),
        now: @escaping @Sendable () -> Date = Date.init
    ) {
        http = ProviderHTTP(baseURL: URL(string: "https://api.vultr.com/v2")!, token: token, transport: transport, now: now)
    }

    public func machineState(_ ref: ProviderRef) async throws -> ProviderMachineState {
        let instance = try await http.get(Envelope.self, ["instances", ref.machineID]).instance
        return ProviderMachineState(
            power: Self.power(status: instance.status, powerStatus: instance.powerStatus),
            planLabel: instance.plan,
            region: instance.region,
            publicIPv4: Self.assignedIP(instance.mainIP)
        )
    }

    public func powerOn(_ ref: ProviderRef) async throws {
        try await action("start", ref)
    }

    public func powerOff(_ ref: ProviderRef) async throws {
        try await action("halt", ref)
    }

    public func reboot(_ ref: ProviderRef) async throws {
        try await action("reboot", ref)
    }

    static func power(status: String, powerStatus: String) -> ProviderMachineState.Power {
        switch (status, powerStatus) {
        case ("pending", _): .starting
        case ("suspended", _): .off
        case ("active", "running"): .running
        case ("active", "stopped"): .off
        default: .unknown
        }
    }

    private static func assignedIP(_ ip: String) -> String? {
        ip.isEmpty || ip == "0.0.0.0" ? nil : ip
    }

    private func action(_ name: String, _ ref: ProviderRef) async throws {
        try await http.send(.post, ["instances", ref.machineID, name])
    }

    private struct Envelope: Decodable {
        let instance: Instance
    }

    private struct Instance: Decodable {
        let status: String
        let powerStatus: String
        let plan: String
        let region: String
        let mainIP: String

        enum CodingKeys: String, CodingKey {
            case status
            case powerStatus = "power_status"
            case plan
            case region
            case mainIP = "main_ip"
        }
    }
}
