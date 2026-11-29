import Foundation

public struct RecorderQuery: Equatable, Sendable {
    public let since: Int64
    public let limit: Int
    public let checksCron: Bool

    static let pollLimit = 30
    static let catchUpLimit = 720
    static let catchUpTimeout: Duration = .seconds(20)

    public init(since: Int64 = 0, limit: Int = 30, checksCron: Bool = false) {
        self.since = max(0, min(253_402_300_799, since))
        self.limit = max(0, limit)
        self.checksCron = checksCron
    }

    var utcDay: String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        let parts = calendar.dateComponents([.year, .month, .day], from: Date(timeIntervalSince1970: Double(since)))
        return String(format: "%04d%02d%02d", parts.year ?? 1970, parts.month ?? 1, parts.day ?? 1)
    }
}
