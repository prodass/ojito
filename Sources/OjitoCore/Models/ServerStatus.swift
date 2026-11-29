import Foundation

public enum ServerStatus: Hashable, Sendable {
    case unknown
    case online
    case attention([AttentionReason])
    case down(since: Date)

    /// Orden de severidad para elegir el "peor estado" (ícono de la barra).
    public var severity: Int {
        switch self {
        case .online: 0
        case .unknown: 1
        case .attention: 2
        case .down: 3
        }
    }
}

public enum AttentionReason: Hashable, Sendable {
    case cpuHigh(Double)
    case memoryHigh(Double)
    case diskHigh(mountPoint: String, percent: Double)
    case serviceFailed(String)
    case containerUnhealthy(name: String, state: ContainerInfo.State)
    case containerRestartLoop(name: String, restarts: Int)
    case containerHealthCheckFailed(name: String)
    case serverErrorsHigh(percent: Double)
}

public struct Thresholds: Hashable, Codable, Sendable {
    public var cpuPercent: Double
    /// Tiempo que la CPU tiene que estar por encima del umbral para alertar.
    public var cpuSustainedSeconds: TimeInterval
    public var memoryPercent: Double
    public var diskPercent: Double
    /// Polls fallidos consecutivos para considerar caído el servidor.
    public var failuresUntilDown: Int

    public init(cpuPercent: Double = 90, cpuSustainedSeconds: TimeInterval = 120, memoryPercent: Double = 85, diskPercent: Double = 90, failuresUntilDown: Int = 3) {
        self.cpuPercent = cpuPercent
        self.cpuSustainedSeconds = cpuSustainedSeconds
        self.memoryPercent = memoryPercent
        self.diskPercent = diskPercent
        self.failuresUntilDown = failuresUntilDown
    }

    public static let `default` = Thresholds()
}

/// Lógica pura: decide el estado a partir de lo observado. La UI nunca decide el estado.
public enum StatusEvaluator {
    /// - Parameters:
    ///   - snapshot: último snapshot exitoso (o `nil` si nunca hubo uno).
    ///   - consecutiveFailures: polls fallidos seguidos desde el último éxito.
    ///   - firstFailureAt: momento del primer fallo de la racha actual.
    ///   - cpuHighSince: desde cuándo la CPU está por encima del umbral (lo lleva el store).
    public static func evaluate(
        snapshot: MetricsSnapshot?,
        consecutiveFailures: Int,
        firstFailureAt: Date?,
        cpuHighSince: Date?,
        thresholds: Thresholds = .default,
        now: Date = .now
    ) -> ServerStatus {
        if consecutiveFailures >= thresholds.failuresUntilDown {
            return .down(since: firstFailureAt ?? now)
        }
        guard let s = snapshot else { return .unknown }

        var reasons: [AttentionReason] = []
        if let cpu = s.cpuPercent, cpu >= thresholds.cpuPercent,
           let since = cpuHighSince, now.timeIntervalSince(since) >= thresholds.cpuSustainedSeconds {
            reasons.append(.cpuHigh(cpu))
        }
        if s.memory.percent >= thresholds.memoryPercent {
            reasons.append(.memoryHigh(s.memory.percent))
        }
        for d in s.disks where d.percent >= thresholds.diskPercent {
            reasons.append(.diskHigh(mountPoint: d.mountPoint, percent: d.percent))
        }
        for svc in s.services where svc.state == .failed {
            reasons.append(.serviceFailed(svc.name))
        }
        for c in s.containers ?? [] {
            if c.state == .restarting || c.state == .dead {
                reasons.append(.containerUnhealthy(name: c.name, state: c.state))
            } else if c.health == .unhealthy {
                reasons.append(.containerHealthCheckFailed(name: c.name))
            }
        }
        return reasons.isEmpty ? .online : .attention(reasons)
    }
}
