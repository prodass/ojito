import Foundation
import OjitoCore

struct MonitorPreferences: Codable, Equatable {
    static let defaultsKey = "monitorPreferences"

    var fastSeconds: Int
    var slowSeconds: Int
    var thresholds: Thresholds

    init(fastSeconds: Int = 2, slowSeconds: Int = 10, thresholds: Thresholds = .default) {
        self.fastSeconds = fastSeconds
        self.slowSeconds = slowSeconds
        self.thresholds = thresholds
    }

    static func load(from defaults: UserDefaults) -> MonitorPreferences {
        guard let data = defaults.data(forKey: defaultsKey),
              let stored = try? JSONDecoder().decode(MonitorPreferences.self, from: data) else { return MonitorPreferences() }
        return stored
    }

    func save(to defaults: UserDefaults) {
        guard let data = try? JSONEncoder().encode(self) else { return }
        defaults.set(data, forKey: Self.defaultsKey)
    }
}
