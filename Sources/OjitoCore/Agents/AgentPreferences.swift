import Foundation

public struct AgentPreferences: Codable, Equatable, Sendable {
    public static let defaultsKey = "agentPreferences"

    public var enabledServers: Set<UUID>
    public var claudePath: String?
    public var acceptedDisclosure: Bool

    public init(enabledServers: Set<UUID> = [], claudePath: String? = nil, acceptedDisclosure: Bool = false) {
        self.enabledServers = enabledServers
        self.claudePath = claudePath
        self.acceptedDisclosure = acceptedDisclosure
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        enabledServers = try container.decodeIfPresent(Set<UUID>.self, forKey: .enabledServers) ?? []
        claudePath = try container.decodeIfPresent(String.self, forKey: .claudePath)
        acceptedDisclosure = try container.decodeIfPresent(Bool.self, forKey: .acceptedDisclosure) ?? false
    }

    public func isEnabled(_ serverID: UUID) -> Bool {
        enabledServers.contains(serverID)
    }

    public mutating func setEnabled(_ enabled: Bool, for serverID: UUID) {
        if enabled { enabledServers.insert(serverID) } else { enabledServers.remove(serverID) }
    }

    public static func decoded(from data: Data?) -> AgentPreferences {
        guard let data, let stored = try? JSONDecoder().decode(AgentPreferences.self, from: data) else { return AgentPreferences() }
        return stored
    }

    public static func load(from defaults: UserDefaults) -> AgentPreferences {
        decoded(from: defaults.data(forKey: defaultsKey))
    }

    public func save(to defaults: UserDefaults) {
        guard let data = try? JSONEncoder().encode(self) else { return }
        defaults.set(data, forKey: Self.defaultsKey)
    }
}
