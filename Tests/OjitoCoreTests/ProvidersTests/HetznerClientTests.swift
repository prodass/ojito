import Foundation
import Testing
@testable import OjitoCore

@Suite("HetznerClient")
struct HetznerClientTests {
    private let ref = ProviderRef(kind: .hetzner, machineID: "42")

    private func client(_ response: StubResponse) -> (HetznerClient, RecordingTransport) {
        let transport = RecordingTransport(response)
        return (HetznerClient(token: testToken, transport: transport), transport)
    }

    @Test func parseaEstadoPlanRegionEIPv4() async throws {
        let (client, transport) = client(try .fixture("hetzner-server"))

        let state = try await client.machineState(ref)

        #expect(state == ProviderMachineState(power: .running, planLabel: "cx32", region: "Nuremberg", publicIPv4: "203.0.113.10"))
        let sent = SentRequest(try #require(await transport.lastRequest))
        #expect(sent.method == "GET")
        #expect(sent.url == "https://api.hetzner.cloud/v1/servers/42")
        #expect(sent.authorization == "Bearer \(testToken)")
    }

    @Test func servidorSinIPv4PublicaYArrancando() async throws {
        let (client, _) = client(try .fixture("hetzner-server-no-ipv4"))

        let state = try await client.machineState(ref)

        #expect(state == ProviderMachineState(power: .starting, planLabel: "cx22", region: "Falkenstein", publicIPv4: nil))
    }

    @Test(arguments: [
        ("running", ProviderMachineState.Power.running),
        ("off", .off),
        ("initializing", .starting),
        ("starting", .starting),
        ("stopping", .stopping),
        ("deleting", .stopping),
        ("migrating", .unknown),
        ("rebuilding", .unknown),
        ("unknown", .unknown),
        ("algo-nuevo", .unknown),
    ])
    func mapeaCadaEstado(_ status: String, _ expected: ProviderMachineState.Power) {
        #expect(HetznerClient.power(from: status) == expected)
    }

    @Test(arguments: [
        ("poweron", PowerAction.powerOn),
        ("poweroff", .powerOff),
        ("reboot", .reboot),
    ])
    func cadaAccionArmaElRequest(_ endpoint: String, _ action: PowerAction) async throws {
        let (client, transport) = client(try .fixture("hetzner-action", status: 201))

        try await action.perform(on: client, ref)

        let sent = SentRequest(try #require(await transport.lastRequest))
        #expect(sent.method == "POST")
        #expect(sent.url == "https://api.hetzner.cloud/v1/servers/42/actions/\(endpoint)")
        #expect(sent.authorization == "Bearer \(testToken)")
        #expect(sent.jsonBody == nil)
    }

    @Test func unauthorized401() async throws {
        let (client, _) = client(try .fixture("hetzner-error-unauthorized", status: 401))

        await #expect(throws: ProviderError.unauthorized) { try await client.machineState(ref) }
    }

    @Test func rateLimitedLeeRateLimitResetContraElReloj() async throws {
        let now = Date(timeIntervalSince1970: 1_000)
        let transport = RecordingTransport(StubResponse(status: 429, headers: ["RateLimit-Reset": "1030"]))
        let client = HetznerClient(token: testToken, transport: transport, now: { now })

        await #expect(throws: ProviderError.rateLimited(retryAfter: 30)) { try await client.powerOn(ref) }
    }
}
