import Foundation

public struct AgentPreferences: Codable, Equatable, Sendable {
    public static let defaultsKey = "agentPreferences"

    public static let disclosureVersion = 3

    public var enabledServers: Set<UUID>
    public var claudePath: String?
    public var acceptedDisclosureVersion: Int
    public var allowsLogs: Bool
    public var autoApprovedServers: Set<UUID>

    public init(enabledServers: Set<UUID> = [], claudePath: String? = nil, acceptedDisclosure: Bool = false, allowsLogs: Bool = false,
                autoApprovedServers: Set<UUID> = []) {
        self.enabledServers = enabledServers
        self.claudePath = claudePath
        self.acceptedDisclosureVersion = acceptedDisclosure ? Self.disclosureVersion : 0
        self.allowsLogs = allowsLogs
        self.autoApprovedServers = autoApprovedServers
    }

    private enum CodingKeys: String, CodingKey {
        case enabledServers, claudePath, acceptedDisclosure, acceptedDisclosureVersion, allowsLogs, autoApprovedServers
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        enabledServers = try container.decodeIfPresent(Set<UUID>.self, forKey: .enabledServers) ?? []
        claudePath = try container.decodeIfPresent(String.self, forKey: .claudePath)
        let legacy = try container.decodeIfPresent(Bool.self, forKey: .acceptedDisclosure) ?? false
        acceptedDisclosureVersion = try container.decodeIfPresent(Int.self, forKey: .acceptedDisclosureVersion) ?? (legacy ? 1 : 0)
        allowsLogs = try container.decodeIfPresent(Bool.self, forKey: .allowsLogs) ?? false
        autoApprovedServers = try container.decodeIfPresent(Set<UUID>.self, forKey: .autoApprovedServers) ?? []
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(enabledServers, forKey: .enabledServers)
        try container.encodeIfPresent(claudePath, forKey: .claudePath)
        try container.encode(acceptedDisclosureVersion, forKey: .acceptedDisclosureVersion)
        try container.encode(allowsLogs, forKey: .allowsLogs)
        try container.encode(autoApprovedServers, forKey: .autoApprovedServers)
    }

    public var acceptedDisclosure: Bool {
        get { acceptedDisclosureVersion >= Self.disclosureVersion }
        set { acceptedDisclosureVersion = newValue ? Self.disclosureVersion : 0 }
    }

    public func isEnabled(_ serverID: UUID) -> Bool {
        enabledServers.contains(serverID)
    }

    public mutating func setEnabled(_ enabled: Bool, for serverID: UUID) {
        if enabled {
            enabledServers.insert(serverID)
        } else {
            enabledServers.remove(serverID)
            autoApprovedServers.remove(serverID)
        }
    }

    public func runsWithoutAsking(_ serverID: UUID) -> Bool {
        isEnabled(serverID) && autoApprovedServers.contains(serverID)
    }

    public mutating func setRunsWithoutAsking(_ enabled: Bool, for serverID: UUID) {
        if enabled, isEnabled(serverID) { autoApprovedServers.insert(serverID) } else { autoApprovedServers.remove(serverID) }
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
