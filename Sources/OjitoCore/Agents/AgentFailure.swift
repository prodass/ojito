import Foundation

public enum AgentFailure: Error, Equatable, Sendable, LocalizedError {
    public static let cancelledByUser = "Cancelaste la investigación."

    case serverNotEnabled
    case claudeNotFound
    case claudePathInvalid(String)
    case apiKeyDetected
    case notIsolated(String)
    case subscriptionLimit
    case cliError(subtype: String?, status: Int?, message: String?)
    case exited(code: Int32, detail: String?)
    case timedOut
    case outputTooLarge
    case launchFailed(String)
    case interrupted(String, steps: [OperatorStep])

    public var errorDescription: String? {
        switch self {
        case .serverNotEnabled:
            "El agente no está habilitado para este servidor. Activalo en Ajustes › Agente."
        case .claudeNotFound:
            "No encontré Claude Code en esta Mac. Instalalo desde code.claude.com, iniciá sesión con tu suscripción o elegí la ruta en Ajustes › Agente."
        case .claudePathInvalid(let path):
            "La ruta de Claude Code elegida en Ajustes › Agente no es un ejecutable (\(path)). Corregila o tocá «Detectar»."
        case .apiKeyDetected:
            "Detecté una API key; Ojito solo usa tu suscripción de Claude Code."
        case .notIsolated(let reason):
            "Frené el agente porque no arrancó aislado (\(reason))."
        case .subscriptionLimit:
            "Llegaste al límite de uso de tu suscripción de Claude. Probá de nuevo más tarde."
        case let .cliError(subtype, status, message):
            Self.join("Claude respondió con un error", [message, status.map { "HTTP \($0)" }, subtype])
        case let .exited(code, detail):
            Self.join("Claude Code terminó sin respuesta (código \(code))", [detail])
        case .timedOut:
            "El agente tardó demasiado y lo frené."
        case .outputTooLarge:
            "La respuesta del agente fue demasiado larga y la corté."
        case .launchFailed(let reason):
            "No pude ejecutar Claude Code: \(reason)"
        case .interrupted(let message, _):
            message
        }
    }

    private static func join(_ head: String, _ parts: [String?]) -> String {
        let details = parts.compactMap { $0 }.filter { !$0.isEmpty }
        return details.isEmpty ? "\(head)." : "\(head): \(details.joined(separator: " · "))."
    }
}
