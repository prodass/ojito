import Foundation

public enum OperatorRequest: Equatable, Sendable {
    public static let defaultLogLines = 100
    public static let maxLogLines = 200
    static let maxCommandLength = 2_000

    case containerLogs(name: String, lines: Int)
    case serviceLogs(name: String, lines: Int)
    case runCommand(String)

    public enum Tool: String, CaseIterable, Sendable {
        case containerLogs = "container_logs"
        case serviceLogs = "service_logs"
        case runCommand = "run_command"
    }

    public var tool: Tool {
        switch self {
        case .containerLogs: .containerLogs
        case .serviceLogs: .serviceLogs
        case .runCommand: .runCommand
        }
    }

    public var isLogs: Bool {
        tool != .runCommand
    }

    public var title: String {
        switch self {
        case .containerLogs: "Leer logs de un contenedor"
        case .serviceLogs: "Leer logs de un servicio"
        case .runCommand: "Ejecutar un comando"
        }
    }

    public var detail: String {
        switch self {
        case let .containerLogs(name, lines): "Últimas \(lines) líneas de logs del contenedor «\(name)»"
        case let .serviceLogs(name, lines): "Últimas \(lines) líneas del journal del servicio «\(name)»"
        case .runCommand(let command): command
        }
    }

    static func parse(tool name: String, input: [String: JSONValue]) -> OperatorRequest? {
        guard let tool = Tool(rawValue: name) else { return nil }
        switch tool {
        case .containerLogs, .serviceLogs:
            guard let target = input["name"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines), !target.isEmpty,
                  target.count <= 200, isVisible(target, allowingLineBreaks: false)
            else { return nil }
            let lines = min(max(input["lines"]?.intValue ?? defaultLogLines, 1), maxLogLines)
            return tool == .containerLogs ? .containerLogs(name: target, lines: lines) : .serviceLogs(name: target, lines: lines)
        case .runCommand:
            guard let command = input["command"]?.stringValue, !command.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  command.count <= maxCommandLength, isVisible(command, allowingLineBreaks: true)
            else { return nil }
            return .runCommand(command)
        }
    }
}

private let fillers: Set<Unicode.Scalar> = ["\u{115F}", "\u{1160}", "\u{2800}", "\u{3164}", "\u{FFA0}"]
private let maxBlankLines = 3

private func isVisible(_ text: String, allowingLineBreaks: Bool) -> Bool {
    let scalarsAreVisible = text.unicodeScalars.allSatisfy { scalar in
        if allowingLineBreaks, scalar == "\n" || scalar == "\t" { return true }
        if fillers.contains(scalar) { return false }
        switch scalar.properties.generalCategory {
        case .spaceSeparator: return scalar == " "
        case .control, .format, .lineSeparator, .paragraphSeparator, .surrogate, .privateUse, .unassigned: return false
        default: return true
        }
    }
    return scalarsAreVisible && !hasBlankRun(text)
}

private func hasBlankRun(_ text: String) -> Bool {
    var run = 0
    for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
        run = line.allSatisfy(\.isWhitespace) ? run + 1 : 0
        if run > maxBlankLines { return true }
    }
    return false
}

public struct OperatorApproval: Identifiable, Equatable, Sendable {
    public let id = UUID()
    public let serverName: String
    public let request: OperatorRequest

    public var title: String { request.title }
    public var detail: String { request.detail }
    public var lineCount: Int { detail.split(separator: "\n", omittingEmptySubsequences: false).count }
    public var characterCount: Int { detail.count }
}

public struct OperatorStep: Identifiable, Equatable, Sendable {
    public static let previewLimit = 2_000

    public let id = UUID()
    public let request: OperatorRequest
    public let output: String
    public let failed: Bool
}

public struct OperatorOutput: Equatable, Sendable {
    public var text: String
    public var exitCode: Int?

    public init(text: String, exitCode: Int?) {
        self.text = text
        self.exitCode = exitCode
    }
}

public struct OperatorReader: Sendable {
    public var snapshot: @Sendable () async -> String
    public var history: @Sendable () async -> String

    public init(snapshot: @escaping @Sendable () async -> String, history: @escaping @Sendable () async -> String) {
        self.snapshot = snapshot
        self.history = history
    }
}
