import Foundation

public struct MonitorPreferences: Codable, Equatable, Sendable {
    public static let defaultsKey = "monitorPreferences"

    public var thresholds: Thresholds

    public init(thresholds: Thresholds = .default) {
        self.thresholds = thresholds
    }

    public static func decoded(from data: Data?) -> MonitorPreferences {
        guard let data, let stored = try? JSONDecoder().decode(MonitorPreferences.self, from: data) else { return MonitorPreferences() }
        return stored
    }

    public static func load(from defaults: UserDefaults) -> MonitorPreferences {
        decoded(from: defaults.data(forKey: defaultsKey))
    }

    public func save(to defaults: UserDefaults) {
        guard let data = try? JSONEncoder().encode(self) else { return }
        defaults.set(data, forKey: Self.defaultsKey)
    }
}
