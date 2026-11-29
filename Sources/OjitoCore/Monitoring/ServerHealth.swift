import Foundation

public struct ServerHealth: Hashable, Sendable {
    public static let hysteresisPoints = 5.0
    public static let restartLoopWindow: TimeInterval = 300
    public static let restartLoopThreshold = 3
    public static let serverErrorWindow: TimeInterval = 300
    public static let serverErrorPercent = 5.0
    public static let serverErrorMinimumRequests = 20

    private struct RestartSample: Hashable, Sendable {
        var date: Date
        var count: Int
    }

    public private(set) var snapshot: MetricsSnapshot?
    public private(set) var consecutiveFailures = 0
    public private(set) var firstFailureAt: Date?
    public private(set) var cpuHighSince: Date?
    public private(set) var rejection: ConnectionRejection?
    private var alarmedCPU: Double?
    private var memoryAlarmed = false
    private var alarmedDisks: Set<String> = []
    private var restartSamples: [String: [RestartSample]] = [:]
    private var restartLoops: [String: Int] = [:]
    private var traffic: TrafficSummary?

    public init() {}

    public mutating func recordSuccess(_ snapshot: MetricsSnapshot, thresholds: Thresholds) {
        self.snapshot = snapshot
        rejection = nil
        consecutiveFailures = 0
        firstFailureAt = nil
        latchMetrics(snapshot, thresholds: thresholds)
        trackRestarts(snapshot.containers ?? [], at: snapshot.timestamp)
        traffic = snapshot.traffic ?? traffic
    }

    public mutating func recordFailure(at date: Date) {
        rejection = nil
        consecutiveFailures += 1
        firstFailureAt = firstFailureAt ?? date
    }

    public mutating func recordRejection(_ rejection: ConnectionRejection) {
        self.rejection = rejection
        consecutiveFailures = 0
        firstFailureAt = nil
    }

    public func status(thresholds: Thresholds, now: Date) -> ServerStatus {
        if let rejection { return .attention([.connectionRejected(rejection)]) }
        let base = StatusEvaluator.evaluate(
            snapshot: snapshot,
            consecutiveFailures: consecutiveFailures,
            firstFailureAt: firstFailureAt,
            cpuHighSince: cpuHighSince,
            thresholds: thresholds,
            now: now)
        let reported: [AttentionReason]
        switch base {
        case .online: reported = []
        case .attention(let reasons): reported = reasons
        case .unknown, .down: return base
        }
        let loops = restartLoopReasons
        let loopKeys = Set(loops.map(\.alertKey))
        let reasons = metricReasons(reported) + reported.filter { !$0.isMetric && !loopKeys.contains($0.alertKey) } + loops
            + serverErrorReasons(now: now)
        return reasons.isEmpty ? .online : .attention(reasons)
    }

    private mutating func latchMetrics(_ snapshot: MetricsSnapshot, thresholds: Thresholds) {
        let release = { (threshold: Double) in threshold - Self.hysteresisPoints }
        let memory = snapshot.memory.percent
        memoryAlarmed = memory >= thresholds.memoryPercent || (memoryAlarmed && memory > release(thresholds.memoryPercent))
        alarmedDisks = Set(snapshot.disks.filter { disk in
            disk.percent >= thresholds.diskPercent
                || (alarmedDisks.contains(disk.mountPoint) && disk.percent > release(thresholds.diskPercent))
        }.map(\.mountPoint))

        guard let cpu = snapshot.cpuPercent else { return }
        cpuHighSince = cpu >= thresholds.cpuPercent ? (cpuHighSince ?? snapshot.timestamp) : nil
        let held = alarmedCPU != nil && cpu > release(thresholds.cpuPercent)
        let sustained = cpuHighSince.map { snapshot.timestamp.timeIntervalSince($0) >= thresholds.cpuSustainedSeconds } ?? false
        alarmedCPU = held || sustained ? cpu : nil
    }

    private func metricReasons(_ reported: [AttentionReason]) -> [AttentionReason] {
        guard let snapshot else { return [] }
        var reasons: [AttentionReason] = []
        if let cpu = reported.first(where: \.isCPU) {
            reasons.append(cpu)
        } else if let alarmedCPU {
            reasons.append(.cpuHigh(alarmedCPU))
        }
        if memoryAlarmed {
            reasons.append(.memoryHigh(snapshot.memory.percent))
        }
        for disk in snapshot.disks where alarmedDisks.contains(disk.mountPoint) {
            reasons.append(.diskHigh(mountPoint: disk.mountPoint, percent: disk.percent))
        }
        return reasons
    }

    private func serverErrorReasons(now: Date) -> [AttentionReason] {
        guard let traffic, traffic.access == .available else { return [] }
        let window = traffic.window(Self.serverErrorWindow, endingAt: now)
        guard window.requests >= Self.serverErrorMinimumRequests else { return [] }
        let percent = Double(window.serverErrors * 100) / Double(window.requests)
        return percent >= Self.serverErrorPercent ? [.serverErrorsHigh(percent: percent)] : []
    }

    private var restartLoopReasons: [AttentionReason] {
        (snapshot?.containers ?? []).compactMap { container in
            restartLoops[container.id].map { .containerRestartLoop(name: container.name, restarts: $0) }
        }
    }

    private mutating func trackRestarts(_ containers: [ContainerInfo], at date: Date) {
        let windowStart = date - Self.restartLoopWindow
        var samples: [String: [RestartSample]] = [:]
        var loops: [String: Int] = [:]
        for container in containers {
            guard let count = container.restartCount else { continue }
            var history = restartSamples[container.id] ?? []
            if let last = history.last, count < last.count { history = [] }
            if history.last?.count != count { history.append(RestartSample(date: date, count: count)) }
            while history.count > 1, history[1].date <= windowStart { history.removeFirst() }
            samples[container.id] = history
            let restarts = count - history[0].count
            if restarts >= Self.restartLoopThreshold { loops[container.id] = restarts }
        }
        restartSamples = samples
        restartLoops = loops
    }
}

private extension AttentionReason {
    var isCPU: Bool {
        if case .cpuHigh = self { true } else { false }
    }

    var isMetric: Bool {
        switch self {
        case .cpuHigh, .memoryHigh, .diskHigh: true
        case .serviceFailed, .containerUnhealthy, .containerRestartLoop, .containerHealthCheckFailed, .serverErrorsHigh,
             .recorderModified, .connectionRejected: false
        }
    }
}
