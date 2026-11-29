import Foundation

public struct TrafficSummary: Hashable, Codable, Sendable {
    public enum Access: String, Codable, Sendable {
        case available, denied
    }

    public struct Minute: Hashable, Codable, Sendable {
        public var date: Date
        public var requests: Int
        public var serverErrors: Int

        public init(date: Date, requests: Int, serverErrors: Int) {
            self.date = date; self.requests = requests; self.serverErrors = serverErrors
        }
    }

    public struct StatusCounts: Hashable, Codable, Sendable {
        public var success: Int
        public var redirect: Int
        public var clientError: Int
        public var serverError: Int

        public init(success: Int = 0, redirect: Int = 0, clientError: Int = 0, serverError: Int = 0) {
            self.success = success; self.redirect = redirect; self.clientError = clientError; self.serverError = serverError
        }

        public var total: Int { success + redirect + clientError + serverError }
    }

    public struct Ranked: Hashable, Codable, Sendable {
        public var value: String
        public var count: Int

        public init(value: String, count: Int) {
            self.value = value; self.count = count
        }
    }

    public var access: Access
    public var minutes: [Minute]
    public var statuses: StatusCounts
    public var topPaths: [Ranked]
    public var topClients: [Ranked]
    public var bytesServed: UInt64

    public init(access: Access, minutes: [Minute] = [], statuses: StatusCounts = StatusCounts(), topPaths: [Ranked] = [],
                topClients: [Ranked] = [], bytesServed: UInt64 = 0) {
        self.access = access; self.minutes = minutes; self.statuses = statuses
        self.topPaths = topPaths; self.topClients = topClients; self.bytesServed = bytesServed
    }

    public static let denied = TrafficSummary(access: .denied)
    public static let staleAfter: TimeInterval = 60 * 60

    public var lastActivity: Date? { minutes.last?.date }

    public func isStale(at now: Date) -> Bool {
        guard let lastActivity else { return true }
        return now.timeIntervalSince(lastActivity) > Self.staleAfter
    }

    public func requestsPerMinute(at now: Date) -> Int {
        minutes.last { $0.date > now - 120 && $0.date <= now }?.requests ?? 0
    }

    public func window(_ seconds: TimeInterval, endingAt now: Date) -> (requests: Int, serverErrors: Int) {
        let start = now - seconds
        let recent = minutes.filter { $0.date > start - 60 && $0.date <= now }
        return (recent.reduce(0) { $0 + $1.requests }, recent.reduce(0) { $0 + $1.serverErrors })
    }
}
