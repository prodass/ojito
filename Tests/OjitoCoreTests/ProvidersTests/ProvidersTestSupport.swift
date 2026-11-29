import Foundation
import Testing
@testable import OjitoCore

struct StubResponse: Sendable {
    var status: Int
    var body: Data
    var headers: [String: String]

    init(status: Int = 200, body: Data = Data(), headers: [String: String] = [:]) {
        self.status = status
        self.body = body
        self.headers = headers
    }

    static func fixture(_ name: String, status: Int = 200, headers: [String: String] = [:]) throws -> StubResponse {
        StubResponse(status: status, body: try Fixture.data(name), headers: headers)
    }
}

enum Fixture {
    static func data(_ name: String) throws -> Data {
        let url = try #require(
            Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures/Providers")
        )
        return try Data(contentsOf: url)
    }
}

actor RecordingTransport: HTTPTransport {
    private let response: StubResponse
    private(set) var requests: [URLRequest] = []

    init(_ response: StubResponse) {
        self.response = response
    }

    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        requests.append(request)
        let http = HTTPURLResponse(
            url: request.url!,
            statusCode: response.status,
            httpVersion: "HTTP/1.1",
            headerFields: response.headers
        )!
        return (response.body, http)
    }

    var lastRequest: URLRequest? { requests.last }
}

struct SentRequest: Equatable {
    var method: String?
    var url: String?
    var authorization: String?
    var contentType: String?
    var jsonBody: [String: String]?

    init(_ request: URLRequest) {
        method = request.httpMethod
        url = request.url?.absoluteString
        authorization = request.value(forHTTPHeaderField: "Authorization")
        contentType = request.value(forHTTPHeaderField: "Content-Type")
        jsonBody = request.httpBody.flatMap { try? JSONDecoder().decode([String: String].self, from: $0) }
    }
}

let testToken = "test-token-not-real"

enum PowerAction: Sendable {
    case powerOn, powerOff, reboot

    func perform(on client: any ProviderClient, _ ref: ProviderRef) async throws {
        switch self {
        case .powerOn: try await client.powerOn(ref)
        case .powerOff: try await client.powerOff(ref)
        case .reboot: try await client.reboot(ref)
        }
    }
}
