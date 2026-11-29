import Foundation

public enum RecorderStatus: Equatable, Sendable {
    case absent
    case installed(usedKiB: Int, lastSample: Date?)
    case outdated
    case modified
    case cronMissing
    case full
    case stale

    static func evaluate(_ header: RecorderHeader, currentHash: String?, knownHashes: Set<String>,
                         lastSample: Date?, observedSince: Date?, at date: Date) -> Self {
        guard case let .installed(hash, cronEntries, full, usedKiB) = header else { return .absent }
        guard hash == currentHash else { return knownHashes.contains(hash) ? .outdated : .modified }
        guard cronEntries.map({ $0 > 0 }) ?? true else { return .cronMissing }
        guard !full else { return .full }
        if let freshness = lastSample ?? observedSince, date.timeIntervalSince(freshness) > 600 { return .stale }
        return .installed(usedKiB: usedKiB, lastSample: lastSample)
    }
}
