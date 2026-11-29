import Foundation
import Testing
@testable import OjitoCore

@Suite("VultrClient")
struct VultrClientTests {
    private let ref = ProviderRef(kind: .vultr, machineID: "cb676a46-66fd-4dfb-b839-443f2e6c0b60")

    private func client(_ response: StubResponse) -> (VultrClient, RecordingTransport) {
        let transport = RecordingTransport(response)
        return (VultrClient(token: testToken, transport: transport), transport)
    }

    @Test func parseaEstadoPlanRegionEIPv4() async throws {
        let (client, transport) = client(try .fixture("vultr-instance"))

        let state = try await client.machineState(ref)

        #expect(state == ProviderMachineState(power: .running, planLabel: "vc2-1c-1gb", region: "ewr", publicIPv4: "203.0.113.30"))
        let sent = SentRequest(try #require(await transport.lastRequest))
        #expect(sent.method == "GET")
        #expect(sent.url == "https://api.vultr.com/v2/instances/\(ref.machineID)")
        #expect(sent.authorization == "Bearer \(testToken)")
    }

    @Test func instanciaPendienteSinIPAsignada() async throws {
        let (client, _) = client(try .fixture("vultr-instance-pending"))

        let state = try await client.machineState(ref)

        #expect(state == ProviderMachineState(power: .starting, planLabel: "vc2-1c-1gb", region: "ams", publicIPv4: nil))
    }

    @Test(arguments: [
        ("active", "running", ProviderMachineState.Power.running),
        ("active", "stopped", .off),
        ("pending", "stopped", .starting),
        ("suspended", "stopped", .off),
        ("resizing", "running", .unknown),
        ("active", "algo-nuevo", .unknown),
    ])
    func mapeaCadaEstado(_ status: String, _ powerStatus: String, _ expected: ProviderMachineState.Power) {
        #expect(VultrClient.power(status: status, powerStatus: powerStatus) == expected)
    }

    @Test(arguments: [
        ("start", PowerAction.powerOn),
        ("halt", .powerOff),
        ("reboot", .reboot),
    ])
    func cadaAccionArmaElRequest(_ endpoint: String, _ action: PowerAction) async throws {
        let (client, transport) = client(StubResponse(status: 204))

        try await action.perform(on: client, ref)

        let sent = SentRequest(try #require(await transport.lastRequest))
        #expect(sent.method == "POST")
        #expect(sent.url == "https://api.vultr.com/v2/instances/\(ref.machineID)/\(endpoint)")
        #expect(sent.authorization == "Bearer \(testToken)")
        #expect(sent.jsonBody == nil)
    }

    @Test func rateLimitedSinHeaderDejaRetryAfterNil() async throws {
        let (client, _) = client(try .fixture("vultr-error-rate-limited", status: 429))

        await #expect(throws: ProviderError.rateLimited(retryAfter: nil)) { try await client.machineState(ref) }
    }

    @Test func otroErrorEsHTTPConElCuerpo() async throws {
        let (client, _) = client(StubResponse(status: 500, body: Data("boom".utf8)))

        await #expect(throws: ProviderError.http(status: 500, body: "boom")) { try await client.reboot(ref) }
    }

    @Test func respuestaMalformadaEsDecoding() async throws {
        let (client, _) = client(StubResponse(status: 200, body: Data("{}".utf8)))

        await #expect {
            try await client.machineState(ref)
        } throws: { error in
            if case .decoding = error as? ProviderError { true } else { false }
        }
    }
}
