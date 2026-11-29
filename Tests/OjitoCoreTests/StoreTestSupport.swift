import Foundation
import Synchronization
import Testing
@testable import OjitoCore

actor ScriptedMetricsSource: MetricsSource {
    enum Step: Sendable {
        case ok(cpu: Double)
        case fail
        case error(ActionError)
        case snapshot(MetricsSnapshot)

        static let ok = Step.ok(cpu: 10)
    }

    private var queues: [UUID: [Step]] = [:]
    private var parked: [UUID: CheckedContinuation<Step?, Never>] = [:]
    private(set) var fetches: [(id: UUID, sections: Set<MetricSection>, userInitiated: Bool)] = []
    private(set) var forgotten: [UUID] = []
    private(set) var inFlight: [UUID: Int] = [:]
    private(set) var maxInFlight = 0
    private let clock: TestClock

    init(clock: TestClock) {
        self.clock = clock
    }

    func enqueue(_ steps: [Step], for id: UUID) {
        queues[id, default: []] += steps
        if let continuation = parked.removeValue(forKey: id) {
            continuation.resume(returning: queues[id]!.removeFirst())
        }
    }

    func isParked(_ id: UUID) -> Bool {
        parked[id] != nil && (queues[id] ?? []).isEmpty
    }

    func isParked(_ id: UUID, afterFetches count: Int) -> Bool {
        isParked(id) && fetchCount(id) == count
    }

    func areParked(_ ids: [UUID]) -> Bool {
        ids.allSatisfy(isParked)
    }

    func fetchCount(_ id: UUID) -> Int {
        fetches.count { $0.id == id }
    }

    func fetch(_ server: ServerConfig, sections: Set<MetricSection>, userInitiated: Bool) async throws -> MetricsSnapshot {
        fetches.append((server.id, sections, userInitiated))
        inFlight[server.id, default: 0] += 1
        maxInFlight = max(maxInFlight, inFlight[server.id, default: 0])
        defer { inFlight[server.id, default: 0] -= 1 }
        let step: Step?
        if var queue = queues[server.id], !queue.isEmpty {
            step = queue.removeFirst()
            queues[server.id] = queue
        } else {
            step = await park(server.id)
        }
        switch step {
        case .ok(let cpu):
            var snapshot = MetricsSnapshot.sample(server.id, at: clock.now, cpu: cpu)
            snapshot.sectionDates = Dictionary(uniqueKeysWithValues: sections.map { ($0, clock.now) })
            return snapshot
        case .fail: throw ActionError.timeout
        case .error(let error): throw error
        case .snapshot(let snapshot): return snapshot
        case nil: throw CancellationError()
        }
    }

    func forget(_ serverID: UUID) async {
        forgotten.append(serverID)
    }

    private func park(_ id: UUID) async -> Step? {
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                if Task.isCancelled {
                    continuation.resume(returning: nil)
                } else {
                    parked[id] = continuation
                }
            }
        } onCancel: {
            Task { await self.unpark(id) }
        }
    }

    private func unpark(_ id: UUID) {
        parked.removeValue(forKey: id)?.resume(returning: nil)
    }
}

extension PollCadences {
    static func uniform(_ every: Duration, retry: Duration? = nil, provider: Duration = .seconds(3_600)) -> PollCadences {
        let cadence = Cadence(focused: every, visible: every, hidden: every)
        return PollCadences(
            sections: Dictionary(uniqueKeysWithValues: MetricSection.allCases.map { ($0, cadence) }),
            provider: Cadence(focused: provider, visible: provider, hidden: provider),
            retry: retry ?? every)
    }
}

final class TestClock: Sendable {
    private let current: Mutex<Date>

    init(_ date: Date = Date(timeIntervalSince1970: 100_000)) {
        current = Mutex(date)
    }

    var now: Date { current.withLock { $0 } }

    func advance(by seconds: TimeInterval) {
        current.withLock { $0 += seconds }
    }
}

final class FakeProvider: ProviderClient {
    let kind = ProviderKind.hetzner
    private let power: Mutex<ProviderMachineState.Power>
    private let calls = Mutex<[String]>([])

    init(power: ProviderMachineState.Power) {
        self.power = Mutex(power)
    }

    var recorded: [String] { calls.withLock { $0 } }

    func setPower(_ value: ProviderMachineState.Power) {
        power.withLock { $0 = value }
    }

    func machineState(_ ref: ProviderRef) async throws -> ProviderMachineState {
        calls.withLock { $0.append("state:\(ref.machineID)") }
        return ProviderMachineState(power: power.withLock { $0 })
    }

    func powerOn(_ ref: ProviderRef) async throws {
        calls.withLock { $0.append("powerOn:\(ref.machineID)") }
    }

    func powerOff(_ ref: ProviderRef) async throws {}
    func reboot(_ ref: ProviderRef) async throws {}
}

struct TimedOut: Error, CustomStringConvertible {
    let description: String
}

@MainActor
func waitUntil(_ what: String, timeout: Duration = .seconds(3), _ condition: () async -> Bool) async throws {
    let deadline = ContinuousClock.now + timeout
    while !(await condition()) {
        guard ContinuousClock.now < deadline else { throw TimedOut(description: "Timeout esperando: \(what)") }
        try await Task.sleep(for: .milliseconds(5))
    }
}
