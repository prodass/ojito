import Foundation

public protocol HTTPTransport: Sendable {
    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

public struct URLSessionTransport: HTTPTransport {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw ProviderError.decoding("La respuesta no es HTTP")
        }
        return (data, http)
    }
}

struct ProviderHTTP: Sendable {
    let baseURL: URL
    let token: String
    let transport: any HTTPTransport
    let now: @Sendable () -> Date

    enum Method: String {
        case get = "GET"
        case post = "POST"
    }

    @discardableResult
    func send(_ method: Method, _ path: [String], json body: [String: String]? = nil) async throws -> Data {
        let url = path.reduce(baseURL) { $0.appending(component: $1) }
        var request = URLRequest(url: url)
        request.httpMethod = method.rawValue
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONEncoder().encode(body)
        }

        let (data, response) = try await transport.data(for: request)
        switch response.statusCode {
        case 200..<300: return data
        case 401, 403: throw ProviderError.unauthorized
        case 404: throw ProviderError.notFound
        case 429: throw ProviderError.rateLimited(retryAfter: Self.retryAfter(from: response, now: now()))
        default: throw ProviderError.http(status: response.statusCode, body: String(decoding: data, as: UTF8.self))
        }
    }

    func get<T: Decodable>(_ type: T.Type, _ path: [String]) async throws -> T {
        let data = try await send(.get, path)
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            throw ProviderError.decoding(String(describing: error))
        }
    }

    static func retryAfter(from response: HTTPURLResponse, now: Date) -> TimeInterval? {
        if let seconds = header("Retry-After", in: response).flatMap(TimeInterval.init) {
            return seconds
        }
        if let reset = header("RateLimit-Reset", in: response).flatMap(TimeInterval.init) {
            return max(0, reset - now.timeIntervalSince1970)
        }
        return nil
    }

    private static func header(_ name: String, in response: HTTPURLResponse) -> String? {
        response.value(forHTTPHeaderField: name)?.trimmingCharacters(in: .whitespaces)
    }
}
