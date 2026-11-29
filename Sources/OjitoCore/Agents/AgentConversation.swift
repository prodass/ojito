public struct AgentTurn: Equatable, Sendable {
    public var question: String
    public var answer: String

    public init(question: String, answer: String) {
        self.question = question
        self.answer = answer
    }
}

public enum AgentConversation {
    public static let turnLimit = 6
    static let answerLimit = 2_000

    public static func recent(_ turns: [AgentTurn], limit: Int = turnLimit) -> [AgentTurn] {
        Array(turns.suffix(limit))
    }

    public static func message(context: String, history: [AgentTurn], terminal: String?, question: String, server: ServerConfig) -> String {
        var sections = [context]
        let turns = recent(history)
        if !turns.isEmpty {
            let lines = turns.map { turn in
                "Pregunta: \(turn.question)\nRespuesta: \(OperatorToolbox.bounded(turn.answer, limit: answerLimit).text)"
            }
            sections.append(redact((["Conversación anterior en este panel:"] + lines).joined(separator: "\n\n"), server))
        }
        if let terminal, !terminal.isEmpty {
            sections.append(redact("Salida reciente de la terminal, filtrada:\n\(terminal)", server))
        }
        sections.append(redact("Pregunta del usuario: \(question.trimmingCharacters(in: .whitespacesAndNewlines))", server))
        return sections.joined(separator: "\n\n")
    }

    public static func summary(of answer: AgentAnswer) -> String {
        switch answer {
        case .text(let text):
            return text
        case .findings(let findings):
            return findings.map { finding in
                var parts = ["- \(finding.finding) (riesgo \(finding.risk.rawValue))"]
                if !finding.evidence.isEmpty { parts.append("Evidencia: \(finding.evidence)") }
                if !finding.action.isEmpty { parts.append("Acción: \(finding.action)") }
                if let command = finding.command { parts.append("Comando: \(command)") }
                return parts.joined(separator: ". ")
            }.joined(separator: "\n")
        }
    }

    private static func redact(_ text: String, _ server: ServerConfig) -> String {
        AgentContext.redact(text, for: server)
    }
}
