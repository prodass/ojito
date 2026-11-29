import Foundation

public enum LogLevel: Int, CaseIterable, Comparable, Hashable, Sendable {
    case trace, debug, info, warn, error

    public static func < (lhs: LogLevel, rhs: LogLevel) -> Bool { lhs.rawValue < rhs.rawValue }

    init?(token: Substring) {
        switch token {
        case "TRACE": self = .trace
        case "DEBUG": self = .debug
        case "INFO": self = .info
        case "WARN", "WARNING": self = .warn
        case "ERROR", "FATAL": self = .error
        default: return nil
        }
    }
}

public struct LogEntry: Identifiable, Hashable, Sendable {
    public var id: Int
    public var level: LogLevel?
    public var text: String
    public var details: [String]

    public init(id: Int, level: LogLevel?, text: String, details: [String] = []) {
        self.id = id; self.level = level; self.text = text; self.details = details
    }

    public var lineCount: Int { 1 + details.count }
}

public enum LogParser {
    nonisolated(unsafe) private static let levelPatterns: [Regex<(Substring, Substring)>] = [
        #/^\d{4}-\d{2}-\d{2}[T ]\d{2}:\d{2}:\d{2}(?:[.,]\d+)?(?:Z|[+-]\d{2}:?\d{2})?\s+([A-Z]+)\b/#,
        #/^(?:\d{4}-\d{2}-\d{2}[T ])?\d{2}:\d{2}:\d{2}(?:[.,]\d+)?\s+\[[^\]]*\]\s+([A-Z]+)\b/#,
    ]
    nonisolated(unsafe) private static let ansi = #/\x1B\[[0-9;?]*[A-Za-z]/#
    nonisolated(unsafe) private static let exceptionHeader = #/^(?:[a-zA-Z_$][\w$]*\.)+[\w$]*(?:Exception|Error|Throwable)(?::\s|$)/#
    nonisolated(unsafe) private static let omittedFrames = #/^\s*\.\.\. \d+ (?:more|common frames omitted)$/#

    public static func stripANSI(_ line: String) -> String {
        guard line.contains("\u{1B}") else { return line }
        return line.replacing(ansi, with: "")
    }

    public static func level(of line: String) -> LogLevel? {
        for pattern in levelPatterns {
            if let match = line.prefixMatch(of: pattern), let level = LogLevel(token: match.output.1) {
                return level
            }
        }
        return nil
    }

    public static func isContinuation(_ line: String) -> Bool {
        guard let first = line.first else { return false }
        if first == " " || first == "\t" { return true }
        if line.hasPrefix("Caused by: ") || line.hasPrefix("Suppressed: ") { return true }
        return line.prefixMatch(of: exceptionHeader) != nil || line.wholeMatch(of: omittedFrames) != nil
    }
}

public struct LogBuffer: Sendable {
    public static let defaultCapacity = 2000

    public let capacity: Int
    public private(set) var entries: [LogEntry] = []
    public private(set) var lineCount = 0
    private var nextID = 0

    public init(capacity: Int = LogBuffer.defaultCapacity) {
        self.capacity = max(capacity, 1)
    }

    public mutating func append(_ lines: [String]) {
        for raw in lines {
            let line = LogParser.stripANSI(raw)
            let level = LogParser.level(of: line)
            if level == nil, LogParser.isContinuation(line), let last = entries.indices.last, entries[last].level != nil {
                guard entries[last].lineCount < capacity else { continue }
                entries[last].details.append(line)
            } else {
                entries.append(LogEntry(id: nextID, level: level, text: line))
                nextID += 1
            }
            lineCount += 1
        }
        trim()
    }

    public mutating func removeAll() {
        entries.removeAll()
        lineCount = 0
    }

    public func filtered(minimumLevel: LogLevel?, query: String) -> [LogEntry] {
        let needle = query.trimmingCharacters(in: .whitespaces)
        return entries.filter { entry in
            if let minimumLevel {
                guard let level = entry.level, level >= minimumLevel else { return false }
            }
            guard !needle.isEmpty else { return true }
            return entry.text.localizedStandardContains(needle) || entry.details.contains { $0.localizedStandardContains(needle) }
        }
    }

    private mutating func trim() {
        var dropped = 0
        while lineCount > capacity, dropped < entries.count - 1 {
            lineCount -= entries[dropped].lineCount
            dropped += 1
        }
        entries.removeFirst(dropped)
    }
}
