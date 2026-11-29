import Foundation

public enum InterestLevel: Hashable, Sendable {
    case immersive, focused, visible, hidden
}

public struct ServerInterest: Hashable, Sendable {
    public var level: InterestLevel
    public var visibleSections: Set<MetricSection>

    public init(level: InterestLevel, visibleSections: Set<MetricSection> = []) {
        self.level = level
        self.visibleSections = visibleSections
    }
}

public struct MonitorInterest: Hashable, Sendable {
    public var focusedServerID: UUID?
    public var visibleSections: Set<MetricSection>
    public var isAppVisible: Bool
    public var isImmersive: Bool

    public init(focusedServerID: UUID? = nil, visibleSections: Set<MetricSection> = [], isAppVisible: Bool = true, isImmersive: Bool = false) {
        self.focusedServerID = focusedServerID
        self.visibleSections = visibleSections
        self.isAppVisible = isAppVisible
        self.isImmersive = isImmersive
    }

    public static let `default` = MonitorInterest()

    public func focusing(_ id: UUID?, visibleSections: Set<MetricSection> = [], immersive: Bool = false) -> MonitorInterest {
        MonitorInterest(focusedServerID: id, visibleSections: id == nil ? [] : visibleSections, isAppVisible: isAppVisible,
                        isImmersive: id != nil && immersive)
    }

    public func server(_ id: UUID) -> ServerInterest {
        guard isAppVisible else { return ServerInterest(level: .hidden) }
        guard focusedServerID == id else { return ServerInterest(level: .visible) }
        return ServerInterest(level: isImmersive ? .immersive : .focused, visibleSections: visibleSections)
    }
}

public struct PollCadences: Hashable, Sendable {
    public struct Cadence: Hashable, Sendable {
        public var immersive: Duration?
        public var focused: Duration?
        public var visible: Duration?
        public var hidden: Duration?

        public init(immersive: Duration? = nil, focused: Duration?, visible: Duration?, hidden: Duration?) {
            self.immersive = immersive
            self.focused = focused
            self.visible = visible
            self.hidden = hidden
        }

        public subscript(level: InterestLevel) -> Duration? {
            switch level {
            case .immersive: immersive
            case .focused: focused
            case .visible: visible
            case .hidden: hidden
            }
        }
    }

    public static let onDemand: Set<MetricSection> = [.processes, .nginx]
    public static let oncePerConnection: Set<MetricSection> = [.os]
    public static let requirements: [MetricSection: MetricSection] = [.stats: .docker, .restarts: .docker]

    public var sections: [MetricSection: Cadence]
    public var provider: Cadence
    public var retry: Duration

    public init(sections: [MetricSection: Cadence], provider: Cadence, retry: Duration) {
        self.sections = sections
        self.provider = provider
        self.retry = retry
    }

    public static let `default` = PollCadences(
        sections: [
            .core: Cadence(immersive: .seconds(2), focused: .seconds(5), visible: .seconds(30), hidden: .seconds(60)),
            .disk: Cadence(focused: .seconds(60), visible: .seconds(300), hidden: .seconds(600)),
            .docker: Cadence(immersive: .seconds(10), focused: .seconds(10), visible: .seconds(60), hidden: .seconds(120)),
            .stats: Cadence(focused: .seconds(10), visible: nil, hidden: nil),
            .restarts: Cadence(focused: .seconds(120), visible: .seconds(300), hidden: .seconds(600)),
            .services: Cadence(focused: .seconds(30), visible: .seconds(60), hidden: .seconds(120)),
            .processes: Cadence(focused: .seconds(10), visible: nil, hidden: nil),
            .nginx: Cadence(focused: .seconds(60), visible: nil, hidden: nil),
            .recorder: Cadence(immersive: .seconds(120), focused: .seconds(120), visible: .seconds(120), hidden: .seconds(120)),
        ],
        provider: Cadence(immersive: .seconds(300), focused: .seconds(300), visible: .seconds(900), hidden: .seconds(1_800)),
        retry: .seconds(2))

    public func cadence(of section: MetricSection, for interest: ServerInterest) -> Duration? {
        if Self.onDemand.contains(section), interest.level != .focused || !interest.visibleSections.contains(section) {
            return nil
        }
        return sections[section]?[interest.level]
    }

    public func core(for level: InterestLevel) -> Duration {
        sections[.core]?[level] ?? retry
    }
}

public struct PollPlanner: Hashable, Sendable {
    public static let coalescingWindow: TimeInterval = 1

    public var cadences: PollCadences
    public private(set) var lastPolled: [MetricSection: Date] = [:]
    public private(set) var lastProviderPoll: Date?

    public init(cadences: PollCadences = .default) {
        self.cadences = cadences
    }

    public func due(at now: Date, for interest: ServerInterest) -> Set<MetricSection> {
        let dates = dueDates(for: interest)
        guard dates.values.contains(where: { $0 <= now }) else { return [] }
        let horizon = now + Self.coalescingWindow
        return withRequirements(Set(dates.filter { $0.value <= horizon }.keys))
    }

    public func everything(for interest: ServerInterest) -> Set<MetricSection> {
        withRequirements(Set(dueDates(for: interest).keys))
    }

    public func nextDue(for interest: ServerInterest, includingProvider: Bool = true) -> Date? {
        let sections = dueDates(for: interest).values.min()
        guard includingProvider, let provider = nextProviderDue(for: interest.level) else { return sections }
        return min(sections ?? provider, provider)
    }

    public func isProviderDue(at now: Date, for level: InterestLevel) -> Bool {
        nextProviderDue(for: level).map { $0 <= now } ?? false
    }

    public mutating func markPolled(_ sections: Set<MetricSection>, at date: Date, for interest: ServerInterest) {
        let aligned = sections.contains(.core) ? date : alignedWithCore(date, for: interest)
        for section in sections {
            let cadence = cadences.cadence(of: section, for: interest).map { $0 / .seconds(1) } ?? 0
            lastPolled[section] = aligned + cadence > date ? aligned : date
        }
    }

    public mutating func markProviderPolled(at date: Date) {
        lastProviderPoll = date
    }

    public mutating func invalidateProvider() {
        lastProviderPoll = nil
    }

    public mutating func resetConnection(refreshRecorder: Bool = false) {
        for section in PollCadences.oncePerConnection { lastPolled[section] = nil }
        if refreshRecorder { lastPolled[.recorder] = nil }
    }

    public mutating func markFailed(_ sections: Set<MetricSection>, at date: Date, for interest: ServerInterest) {
        resetConnection()
        if sections.contains(.recorder) { markPolled([.recorder], at: date, for: interest) }
    }

    public mutating func pullRestartsForward(for interest: ServerInterest) {
        guard let docker = dueDates(for: interest)[.docker], let cadence = cadences.cadence(of: .restarts, for: interest) else { return }
        lastPolled[.restarts] = docker - cadence / .seconds(1)
    }

    private func dueDates(for interest: ServerInterest) -> [MetricSection: Date] {
        var dates: [MetricSection: Date] = [:]
        for section in MetricSection.allCases {
            if PollCadences.oncePerConnection.contains(section) {
                if lastPolled[section] == nil { dates[section] = .distantPast }
            } else if let cadence = cadences.cadence(of: section, for: interest) {
                dates[section] = lastPolled[section].map { $0 + cadence / .seconds(1) } ?? .distantPast
            }
        }
        return dates
    }

    public func nextProviderDue(for level: InterestLevel) -> Date? {
        guard let cadence = cadences.provider[level] else { return nil }
        return lastProviderPoll.map { $0 + cadence / .seconds(1) } ?? .distantPast
    }

    private func withRequirements(_ sections: Set<MetricSection>) -> Set<MetricSection> {
        sections.union(sections.compactMap { PollCadences.requirements[$0] })
    }

    private func alignedWithCore(_ date: Date, for interest: ServerInterest) -> Date {
        guard let core = lastPolled[.core], date > core else { return date }
        let cadence = cadences.core(for: interest.level) / .seconds(1)
        let elapsed = date.timeIntervalSince(core)
        return core + (elapsed / cadence).rounded(.down) * cadence
    }
}
