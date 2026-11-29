import Foundation
import Testing
@testable import OjitoCore

@Suite("DigitalOceanClient")
struct DigitalOceanClientTests {
    private let ref = ProviderRef(kind: .digitalOcean, machineID: "3164444")

    private func client(_ response: StubResponse) -> (DigitalOceanClient, RecordingTransport) {
        let transport = RecordingTransport(response)
        return (DigitalOceanClient(token: testToken, transport: transport), transport)
    }

    @Test func parseaEstadoPlanRegionEIPv4Publica() async throws {
        let (client, transport) = client(try .fixture("digitalocean-droplet"))

        let state = try await client.machineState(ref)

        #expect(state == ProviderMachineState(power: .running, planLabel: "s-1vcpu-2gb", region: "New York 3", publicIPv4: "198.51.100.20"))
        let sent = SentRequest(try #require(await transport.lastRequest))
        #expect(sent.method == "GET")
        #expect(sent.url == "https://api.digitalocean.com/v2/droplets/3164444")
        #expect(sent.authorization == "Bearer \(testToken)")
    }

    @Test(arguments: [
        ("active", ProviderMachineState.Power.running),
        ("off", .off),
        ("new", .starting),
        ("archive", .unknown),
        ("algo-nuevo", .unknown),
    ])
    func mapeaCadaEstado(_ status: String, _ expected: ProviderMachineState.Power) {
        #expect(DigitalOceanClient.power(from: status) == expected)
    }

    @Test(arguments: [
        ("power_on", PowerAction.powerOn),
        ("power_off", .powerOff),
        ("reboot", .reboot),
    ])
    func cadaAccionArmaElRequest(_ type: String, _ action: PowerAction) async throws {
        let (client, transport) = client(try .fixture("digitalocean-action", status: 201))

        try await action.perform(on: client, ref)

        let sent = SentRequest(try #require(await transport.lastRequest))
        #expect(sent.method == "POST")
        #expect(sent.url == "https://api.digitalocean.com/v2/droplets/3164444/actions")
        #expect(sent.authorization == "Bearer \(testToken)")
        #expect(sent.contentType == "application/json")
        #expect(sent.jsonBody == ["type": type])
    }

    @Test func notFound404() async throws {
        let (client, _) = client(try .fixture("digitalocean-error-not-found", status: 404))

        await #expect(throws: ProviderError.notFound) { try await client.machineState(ref) }
    }

    @Test func forbidden403EsUnauthorized() async throws {
        let (client, _) = client(StubResponse(status: 403))

        await #expect(throws: ProviderError.unauthorized) { try await client.reboot(ref) }
    }

    @Test func rateLimitedLeeRetryAfter() async throws {
        let (client, _) = client(StubResponse(status: 429, headers: ["Retry-After": "12"]))

        await #expect(throws: ProviderError.rateLimited(retryAfter: 12)) { try await client.powerOff(ref) }
    }
}
