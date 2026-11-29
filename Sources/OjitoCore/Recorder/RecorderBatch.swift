public enum RecorderHeader: Equatable, Sendable {
    case absent
    case installed(hash: String, cronEntries: Int, full: Bool, usedKiB: Int)

    public static func parse(_ line: String) -> Self? {
        if line == "absent" { return .absent }
        let parts = line.split(separator: " ", omittingEmptySubsequences: false)
        guard parts.count == 5, parts[0] == "H", let cron = Int(parts[2]), cron >= 0,
              let full = Int(parts[3]), (0...1).contains(full),
              let used = Int(parts[4]), used >= 0 else { return nil }
        return .installed(hash: String(parts[1]), cronEntries: cron, full: full == 1, usedKiB: used)
    }

    static func matchedCount(_ line: String) -> Int? {
        let parts = line.split(separator: " ")
        guard parts.count == 2, parts[0] == "R", let count = Int(parts[1]), count >= 0 else { return nil }
        return count
    }
}

public struct RecorderBatch: Equatable, Sendable {
    public let header: RecorderHeader
    public let lines: [RecorderLine]
    public let receivedCount: Int
    public let matchedCount: Int

    public var discardedCount: Int { receivedCount - lines.count }

    public static func parse(_ output: [String]) -> Self? {
        guard let first = output.first, let header = RecorderHeader.parse(first) else { return nil }
        if header == .absent {
            guard output.count == 1 else { return nil }
            return Self(header: header, lines: [], receivedCount: 0, matchedCount: 0)
        }
        guard output.count >= 2, let last = output.last, let matched = RecorderHeader.matchedCount(last) else { return nil }
        let samples = output.dropFirst().dropLast()
        return Self(header: header, lines: samples.compactMap(RecorderLine.parse), receivedCount: samples.count, matchedCount: matched)
    }
}
