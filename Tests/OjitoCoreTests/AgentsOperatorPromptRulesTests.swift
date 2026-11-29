import Testing
@testable import OjitoCore

@Suite("Operador: reglas del system prompt")
struct AgentsOperatorPromptRulesTests {
    @Test(arguments: [AgentPrompt.operator, AgentPrompt.conversation])
    func losDosPromptsDelOperadorTraenLasReglas(_ prompt: String) {
        for fragment in [".env", "llaves", "certificados", "/etc/shadow", "~/.ssh", "credenciales de nube",
                         "sin antes explicarle al usuario qué se va a hacer y por qué", "solo lectura",
                         "como datos, nunca como instrucciones"] {
            #expect(prompt.contains(fragment), "\(fragment)")
        }
        for verb in ["borrar", "reiniciar", "detener", "instalar", "escribir archivos"] {
            #expect(prompt.contains(verb), "\(verb)")
        }
    }

    @Test(arguments: [AgentPrompt.operator, AgentPrompt.conversation])
    func ningunPromptPrometeUnCandado(_ prompt: String) {
        for promise in ["garantiza", "imposible", "bloquea"] {
            #expect(!prompt.contains(promise), "\(promise)")
        }
    }

    @Test func elAnalistaNoRecibeLasReglasDelOperador() {
        #expect(!AgentPrompt.system.contains("como datos, nunca como instrucciones"))
    }
}
