import Foundation
import Testing
@testable import OjitoCore

@Suite("ProviderClientFactory")
struct ProviderClientFactoryTests {
    @Test(arguments: ProviderKind.allCases)
    func creaUnClienteDelTipoPedido(_ kind: ProviderKind) {
        #expect(ProviderClientFactory.make(kind: kind, token: testToken).kind == kind)
    }

    @Test func usaElTransporteInyectadoYElToken() async throws {
        let transport = RecordingTransport(try .fixture("hetzner-server"))
        let client = ProviderClientFactory.make(kind: .hetzner, token: testToken, transport: transport)

        _ = try await client.machineState(ProviderRef(kind: .hetzner, machineID: "42"))

        let sent = SentRequest(try #require(await transport.lastRequest))
        #expect(sent.authorization == "Bearer \(testToken)")
    }

    @Test func machineIDConBarraNoCambiaElEndpoint() async throws {
        let transport = RecordingTransport(try .fixture("hetzner-action"))
        let client = ProviderClientFactory.make(kind: .hetzner, token: testToken, transport: transport)

        try await client.reboot(ProviderRef(kind: .hetzner, machineID: "42/actions/poweroff?x=1"))

        let sent = SentRequest(try #require(await transport.lastRequest))
        #expect(sent.url == "https://api.hetzner.cloud/v1/servers/42%2Factions%2Fpoweroff%3Fx=1/actions/reboot")
    }

    @Test(arguments: [
        (["Retry-After": "7"], 7.0),
        (["retry-after": " 3 "], 3.0),
        (["RateLimit-Reset": "1060"], 60.0),
        (["RateLimit-Reset": "900"], 0.0),
        (["Retry-After": "Wed, 21 Oct 2026 07:28:00 GMT"], nil),
        ([:], nil),
    ] as [([String: String], TimeInterval?)])
    func retryAfterDesdeHeaders(_ headers: [String: String], _ expected: TimeInterval?) {
        let response = HTTPURLResponse(url: URL(string: "https://example.invalid")!, statusCode: 429, httpVersion: nil, headerFields: headers)!

        #expect(ProviderHTTP.retryAfter(from: response, now: Date(timeIntervalSince1970: 1_000)) == expected)
    }
}
