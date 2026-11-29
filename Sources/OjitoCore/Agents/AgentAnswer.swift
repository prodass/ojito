import Foundation

public enum AgentRisk: String, Sendable, Equatable {
    case low, medium, high
}

public struct AgentFinding: Equatable, Sendable, Decodable {
    public var finding: String
    public var evidence: String
    public var action: String
    public var risk: AgentRisk
    public var command: String?

    public init(finding: String, evidence: String, action: String, risk: AgentRisk, command: String? = nil) {
        self.finding = finding
        self.evidence = evidence
        self.action = action
        self.risk = risk
        self.command = command
    }

    private enum CodingKeys: String, CodingKey {
        case finding, evidence, action, risk, command
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        finding = try container.decode(String.self, forKey: .finding)
        evidence = try container.decodeIfPresent(String.self, forKey: .evidence) ?? ""
        action = try container.decodeIfPresent(String.self, forKey: .action) ?? ""
        let rawRisk = try container.decodeIfPresent(String.self, forKey: .risk)?.lowercased() ?? ""
        risk = AgentRisk(rawValue: rawRisk) ?? .medium
        let rawCommand = try? container.decodeIfPresent(String.self, forKey: .command)
        command = rawCommand.flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 }
    }
}

public enum AgentAnswer: Equatable, Sendable {
    case findings([AgentFinding])
    case text(String)

    private struct Report: Decodable {
        let findings: [AgentFinding]
    }

    public static func parse(_ text: String) -> AgentAnswer {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let start = trimmed.firstIndex(of: "{"), let end = trimmed.lastIndex(of: "}"), start < end,
              let report = try? JSONDecoder().decode(Report.self, from: Data(trimmed[start...end].utf8)),
              !report.findings.isEmpty
        else { return .text(trimmed) }
        return .findings(report.findings)
    }
}
